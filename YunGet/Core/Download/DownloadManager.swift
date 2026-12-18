import Foundation
import Combine

/// 下载任务管理器：队列调度、并发上限、进度/速度、暂停/继续/删除、任务持久化。
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    @Published private(set) var tasks: [DownloadTask] = []

    private var runners: [UUID: SegmentedDownloader] = [:]
    private var samples: [UUID: (bytes: Int64, time: Date)] = [:]
    private let storeURL: URL = YunGetPaths.supportDirectory.appendingPathComponent("tasks.json")
    private var speedTimer: Timer?
    private var lastSave = Date.distantPast

    private init() {
        load()
        speedTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tickSpeeds()
        }
    }

    // MARK: - 查询

    var activeCount: Int {
        tasks.filter { $0.status == .downloading || $0.status == .queued }.count
    }

    var completedCount: Int {
        tasks.filter { $0.status == .completed }.count
    }

    func task(_ id: UUID) -> DownloadTask? {
        tasks.first { $0.id == id }
    }

    // MARK: - 操作

    @discardableResult
    func addDownload(
        url: String,
        fileName: String,
        headers: [String: String] = [:],
        totalBytes: Int64 = 0,
        platform: SharePlatform? = nil,
        sourceUrl: String? = nil
    ) -> DownloadTask {
        let safeName = uniqueFileName(DownloadManager.sanitizeFileName(fileName))
        let task = DownloadTask(
            url: url,
            fileName: safeName,
            totalBytes: max(0, totalBytes),
            connections: SettingsStore.shared.connections,
            headers: headers,
            platform: platform?.rawValue,
            sourceUrl: sourceUrl
        )
        tasks.insert(task, at: 0)
        save()
        start(task.id)
        return task
    }

    func start(_ id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        guard tasks[idx].status != .completed, runners[id] == nil else { return }

        let active = tasks.filter { $0.status == .downloading }.count
        if active >= SettingsStore.shared.maxConcurrentTasks {
            tasks[idx].status = .queued
            save()
            return
        }

        guard let url = URL(string: tasks[idx].url) else {
            tasks[idx].status = .failed
            tasks[idx].error = "下载链接无效"
            save()
            return
        }

        tasks[idx].status = .downloading
        tasks[idx].error = nil
        if tasks[idx].connections <= 0 {
            tasks[idx].connections = SettingsStore.shared.connections
        }
        let destination = tasks[idx].destinationURL
        let headers = tasks[idx].headers
        let connections = tasks[idx].connections
        save()

        let runner = SegmentedDownloader(
            url: url,
            headers: headers,
            destination: destination,
            connectionCount: connections,
            onProgress: { [weak self] written, total in
                DispatchQueue.main.async {
                    self?.handleProgress(id: id, written: written, total: total)
                }
            },
            onFinish: { [weak self] result in
                DispatchQueue.main.async {
                    self?.handleFinish(id: id, result: result)
                }
            }
        )
        runners[id] = runner
        samples[id] = (tasks[idx].downloadedBytes, Date())
        runner.start()
    }

    func pause(_ id: UUID) {
        if let runner = runners[id] {
            runner.pause()
            return
        }
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        if tasks[idx].status == .queued || tasks[idx].status == .downloading {
            tasks[idx].status = .paused
            tasks[idx].speed = 0
            save()
        }
    }

    func resume(_ id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        guard tasks[idx].status == .paused || tasks[idx].status == .failed else { return }
        tasks[idx].error = nil
        start(id)
    }

    func retry(_ id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].downloadedBytes = 0
        tasks[idx].status = .queued
        tasks[idx].error = nil
        try? FileManager.default.removeItem(at: tasks[idx].destinationURL)
        try? FileManager.default.removeItem(at: tasks[idx].destinationURL.appendingPathExtension("ygdl"))
        save()
        start(id)
    }

    func pauseAll() {
        for task in tasks where task.status == .downloading {
            pause(task.id)
        }
    }

    func resumeAll() {
        for task in tasks where task.status == .paused {
            resume(task.id)
        }
    }

    /// 删除任务：未完成的同时删除半成品；已完成保留已下载文件。
    func delete(_ id: UUID) {
        if let runner = runners[id] {
            runner.cancel()
            return
        }
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        let task = tasks[idx]
        if task.status != .completed {
            try? FileManager.default.removeItem(at: task.destinationURL)
            try? FileManager.default.removeItem(at: task.destinationURL.appendingPathExtension("ygdl"))
        }
        tasks.remove(at: idx)
        save()
        startNextQueued()
    }

    func clearCompleted() {
        let completed = tasks.filter { $0.status == .completed }
        guard !completed.isEmpty else { return }
        tasks.removeAll { $0.status == .completed }
        save()
    }

    // MARK: - 回调处理

    private func handleProgress(id: UUID, written: Int64, total: Int64) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].downloadedBytes = max(tasks[idx].downloadedBytes, written)
        if total > 0 {
            tasks[idx].totalBytes = total
        }
        let now = Date()
        if let sample = samples[id] {
            let dt = now.timeIntervalSince(sample.time)
            if dt >= 0.4 {
                let delta = Double(max(0, written - sample.bytes))
                let instant = delta / dt
                let old = tasks[idx].speed
                tasks[idx].speed = old <= 0 ? instant : old * 0.6 + instant * 0.4
                samples[id] = (written, now)
            }
        } else {
            samples[id] = (written, now)
        }
        if now.timeIntervalSince(lastSave) >= 3 {
            lastSave = now
            save()
        }
    }

    private func handleFinish(id: UUID, result: Result<Void, Error>) {
        runners.removeValue(forKey: id)
        samples.removeValue(forKey: id)
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }

        switch result {
        case .success:
            tasks[idx].status = .completed
            tasks[idx].speed = 0
            if tasks[idx].totalBytes > 0 {
                tasks[idx].downloadedBytes = tasks[idx].totalBytes
            } else {
                tasks[idx].totalBytes = tasks[idx].downloadedBytes
            }
            tasks[idx].completedAt = Date()
            tasks[idx].error = nil
            LogStore.shared.log("下载完成: \(tasks[idx].fileName)", tag: "download")
        case .failure(let error):
            if let de = error as? DownloadError {
                switch de {
                case .paused:
                    tasks[idx].status = .paused
                    tasks[idx].speed = 0
                case .cancelled:
                    tasks.remove(at: idx)
                default:
                    tasks[idx].status = .failed
                    tasks[idx].speed = 0
                    tasks[idx].error = error.localizedDescription
                    LogStore.shared.log("下载失败: \(tasks[idx].fileName) - \(error.localizedDescription)", tag: "download")
                }
            } else {
                tasks[idx].status = .failed
                tasks[idx].speed = 0
                tasks[idx].error = error.localizedDescription
                LogStore.shared.log("下载失败: \(tasks[idx].fileName) - \(error.localizedDescription)", tag: "download")
            }
        }
        save()
        startNextQueued()
    }

    private func startNextQueued() {
        let limit = SettingsStore.shared.maxConcurrentTasks
        for task in tasks where task.status == .queued {
            let active = tasks.filter { $0.status == .downloading }.count
            if active >= limit { break }
            start(task.id)
        }
    }

    private func tickSpeeds() {
        let now = Date()
        var changed = false
        for idx in tasks.indices where tasks[idx].status == .downloading {
            let id = tasks[idx].id
            if let sample = samples[id], now.timeIntervalSince(sample.time) > 2.5, tasks[idx].speed != 0 {
                tasks[idx].speed = 0
                changed = true
            }
        }
        if changed { objectWillChange.send() }
    }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([DownloadTask].self, from: data) else { return }
        tasks = decoded.map { task in
            var t = task
            if t.status == .downloading || t.status == .queued {
                t.status = .paused
            }
            t.speed = 0
            return t
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(tasks) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }

    // MARK: - 文件名

    static func sanitizeFileName(_ raw: String) -> String {
        var name = raw.trimmed
        for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", "\n", "\r", "\t"] {
            name = name.replacingOccurrences(of: ch, with: "_")
        }
        if name.isEmpty { name = "download" }
        if name.count > 180 { name = String(name.prefix(180)) }
        return name
    }

    private func uniqueFileName(_ name: String) -> String {
        let fm = FileManager.default
        let dir = YunGetPaths.downloadsDirectory
        func exists(_ candidate: String) -> Bool {
            fm.fileExists(atPath: dir.appendingPathComponent(candidate).path)
                || tasks.contains { $0.fileName == candidate && $0.status != .completed }
        }
        if !exists(name) { return name }
        let ns = name as NSString
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension
        var i = 1
        while true {
            let candidate = ext.isEmpty ? "\(base) (\(i))" : "\(base) (\(i)).\(ext)"
            if !exists(candidate) { return candidate }
            i += 1
        }
    }
}
