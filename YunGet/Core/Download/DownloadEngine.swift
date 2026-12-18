import Foundation

enum DownloadError: LocalizedError {
    case badURL
    case http(Int)
    case cancelled
    case paused
    case io(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "下载链接无效"
        case .http(let code): return "下载服务器返回 HTTP \(code)"
        case .cancelled: return "已取消"
        case .paused: return "已暂停"
        case .io(let s): return "写入文件失败：\(s)"
        }
    }
}

struct SegmentState: Codable {
    var start: Int64
    var end: Int64
    var written: Int64
    var done: Bool
}

struct DownloadSidecar: Codable {
    var url: String
    var totalBytes: Int64
    var supportsRange: Bool
    var segments: [SegmentState]
}

/// 多线程分段下载器：Range 分片、按偏移直写、断点续传（.ygdl 侧车文件）。
final class SegmentedDownloader: NSObject, URLSessionDataDelegate {
    private let url: URL
    private let headers: [String: String]
    private let destination: URL
    private let stateURL: URL
    private let connectionCount: Int
    private let delegateQueue: OperationQueue

    private var session: URLSession!
    private var fileHandle: FileHandle?
    private var segments: [SegmentState] = []
    private var totalBytes: Int64 = 0
    private var supportsRange = false
    private var taskToSegment: [Int: Int] = [:]
    private var isPaused = false
    private var isCancelled = false
    private var finished = false
    private var lastReport = Date.distantPast

    private let onProgress: ((Int64, Int64) -> Void)?
    private let onFinish: ((Result<Void, Error>) -> Void)?

    init(
        url: URL,
        headers: [String: String],
        destination: URL,
        connectionCount: Int,
        onProgress: ((Int64, Int64) -> Void)?,
        onFinish: ((Result<Void, Error>) -> Void)?
    ) {
        self.url = url
        self.headers = headers
        self.destination = destination
        self.stateURL = destination.appendingPathExtension("ygdl")
        self.connectionCount = max(1, connectionCount)
        self.onProgress = onProgress
        self.onFinish = onFinish
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "com.yunget.download.delegate"
        self.delegateQueue = queue
        super.init()

        let config = URLSessionConfiguration.ephemeral
        config.httpMaximumConnectionsPerHost = max(1, connectionCount)
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 7 * 24 * 3600
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = true
        config.httpCookieStorage = .shared
        config.httpCookieAcceptPolicy = .always
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
    }

    func start() {
        Task.detached(priority: .utility) { [weak self] in
            guard let self = self else { return }
            do {
                try await self.prepare()
                self.beginTransfers()
            } catch {
                self.finish(.failure(error))
            }
        }
    }

    func pause() {
        guard !finished else { return }
        isPaused = true
        finished = true
        session.invalidateAndCancel()
        try? fileHandle?.synchronize()
        try? fileHandle?.close()
        fileHandle = nil
        saveSidecar()
        onFinish?(.failure(DownloadError.paused))
    }

    func cancel() {
        isCancelled = true
        finished = true
        session.invalidateAndCancel()
        try? fileHandle?.close()
        fileHandle = nil
        try? FileManager.default.removeItem(at: destination)
        try? FileManager.default.removeItem(at: stateURL)
        onFinish?(.failure(DownloadError.cancelled))
    }

    // MARK: - 准备

    private func prepare() async throws {
        let fm = FileManager.default
        try? fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: stateURL),
           let sidecar = try? JSONDecoder().decode(DownloadSidecar.self, from: data),
           sidecar.url == url.absoluteString,
           fm.fileExists(atPath: destination.path),
           sidecar.segments.contains(where: { !$0.done }) {
            totalBytes = sidecar.totalBytes
            supportsRange = sidecar.supportsRange
            segments = sidecar.segments
            // 未知长度的单流任务无法安全续传，从头开始
            if segments.count == 1 && segments[0].end < 0 && segments[0].written > 0 {
                segments[0].written = 0
                try? fm.removeItem(at: destination)
                fm.createFile(atPath: destination.path, contents: nil)
            }
        } else {
            try? fm.removeItem(at: stateURL)
            try? fm.removeItem(at: destination)
            fm.createFile(atPath: destination.path, contents: nil)
            let probe = await probeRemote()
            totalBytes = probe.size
            supportsRange = probe.range
            segments = makeSegments(total: totalBytes, supportsRange: supportsRange)
        }

        if !fm.fileExists(atPath: destination.path) {
            fm.createFile(atPath: destination.path, contents: nil)
        }
        fileHandle = try FileHandle(forWritingTo: destination)
    }

    private func probeRemote() async -> (size: Int64, range: Bool) {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 20
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        if request.value(forHTTPHeaderField: "User-Agent") == nil {
            request.setValue(HTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
        }
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return (0, false)
            }
            let length = Int64(http.value(forHTTPHeaderField: "Content-Length") ?? "") ?? 0
            let accept = (http.value(forHTTPHeaderField: "Accept-Ranges") ?? "").lowercased()
            let range = accept.contains("bytes") && length > 0
            return (max(0, length), range)
        } catch {
            return (0, false)
        }
    }

    private func makeSegments(total: Int64, supportsRange: Bool) -> [SegmentState] {
        if supportsRange && total > 1_048_576 && connectionCount > 1 {
            let count = min(connectionCount, Int(max(1, total / (256 * 1024))))
            var result: [SegmentState] = []
            let base = total / Int64(count)
            var start: Int64 = 0
            for i in 0..<count {
                let end = (i == count - 1) ? total - 1 : start + base - 1
                result.append(SegmentState(start: start, end: end, written: 0, done: false))
                start = end + 1
            }
            return result
        }
        return [SegmentState(start: 0, end: total > 0 ? total - 1 : -1, written: 0, done: false)]
    }

    private func beginTransfers() {
        if segments.allSatisfy({ $0.done }) {
            finish(.success(()))
            return
        }
        for (index, seg) in segments.enumerated() where !seg.done {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = 30
            request.cachePolicy = .reloadIgnoringLocalCacheData
            for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
            if request.value(forHTTPHeaderField: "User-Agent") == nil {
                request.setValue(HTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
            }
            if seg.end >= 0 {
                let from = seg.start + seg.written
                request.setValue("bytes=\(from)-\(seg.end)", forHTTPHeaderField: "Range")
            } else if seg.written > 0 {
                request.setValue("bytes=\(seg.written)-", forHTTPHeaderField: "Range")
            }
            let task = session.dataTask(with: request)
            taskToSegment[task.taskIdentifier] = index
            task.resume()
        }
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            finish(.failure(DownloadError.http(0)))
            return
        }
        guard (200..<300).contains(http.statusCode) else {
            completionHandler(.cancel)
            finish(.failure(DownloadError.http(http.statusCode)))
            return
        }
        if segments.count > 1 && supportsRange && http.statusCode != 206 {
            completionHandler(.cancel)
            finish(.failure(DownloadError.http(http.statusCode)))
            return
        }
        if totalBytes <= 0, let len = Int64(http.value(forHTTPHeaderField: "Content-Length") ?? ""), len > 0 {
            totalBytes = len
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let index = taskToSegment[dataTask.taskIdentifier] else { return }
        guard !isPaused, !isCancelled, !finished else { return }
        var seg = segments[index]
        do {
            let offset = UInt64(max(0, seg.start + seg.written))
            try fileHandle?.seek(toOffset: offset)
            try fileHandle?.write(contentsOf: data)
        } catch {
            finish(.failure(DownloadError.io(error.localizedDescription)))
            return
        }
        seg.written += Int64(data.count)
        if seg.end >= 0 {
            seg.written = min(seg.written, seg.end - seg.start + 1)
        }
        segments[index] = seg
        let now = Date()
        if now.timeIntervalSince(lastReport) >= 0.2 {
            lastReport = now
            reportProgress()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let index = taskToSegment[task.taskIdentifier] else { return }
        taskToSegment.removeValue(forKey: task.taskIdentifier)
        if let error = error {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
            finish(.failure(error))
            return
        }
        var seg = segments[index]
        if seg.end >= 0 {
            seg.written = seg.end - seg.start + 1
        }
        seg.done = true
        segments[index] = seg
        reportProgress()
        if segments.allSatisfy({ $0.done }) {
            finish(.success(()))
        }
    }

    // MARK: - 内部

    private func reportProgress() {
        let written = segments.reduce(Int64(0)) { $0 + $1.written }
        let total = totalBytes > 0 ? totalBytes : written
        onProgress?(written, total)
    }

    private func saveSidecar() {
        let sidecar = DownloadSidecar(url: url.absoluteString, totalBytes: totalBytes, supportsRange: supportsRange, segments: segments)
        if let data = try? JSONEncoder().encode(sidecar) {
            try? data.write(to: stateURL, options: .atomic)
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        guard !finished else { return }
        finished = true
        session.invalidateAndCancel()
        try? fileHandle?.synchronize()
        try? fileHandle?.close()
        fileHandle = nil
        switch result {
        case .success:
            try? FileManager.default.removeItem(at: stateURL)
        case .failure:
            if !isCancelled && !isPaused {
                saveSidecar()
            }
        }
        onFinish?(result)
    }
}
