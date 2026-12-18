import Foundation

/// 简易日志仓库：内存环形缓冲 + 落盘文件，供设置页“导出日志”使用。
final class LogStore: ObservableObject {
    static let shared = LogStore()

    @Published private(set) var lines: [String] = []

    private let queue = DispatchQueue(label: "com.yunget.log")
    private let maxLines = 800
    private let fileURL: URL = YunGetPaths.logsDirectory.appendingPathComponent("yunget.log")

    private init() {
        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            lines = text.split(separator: "\n").suffix(maxLines).map(String.init)
        }
    }

    func log(_ message: String, tag: String = "app") {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm:ss.SSS"
        let line = "[\(formatter.string(from: Date()))] [\(tag)] \(message)"
        DispatchQueue.main.async {
            self.lines.append(line)
            if self.lines.count > self.maxLines {
                self.lines.removeFirst(self.lines.count - self.maxLines)
            }
        }
        queue.async { [fileURL] in
            let data = Data((line + "\n").utf8)
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            } else {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }

    func exportText() -> String {
        lines.joined(separator: "\n")
    }
}

/// 深链 / 分享文本总线：其他页面收到链接后交给解析页。
final class DeepLinkBus: ObservableObject {
    static let shared = DeepLinkBus()
    @Published var pendingText: String?
    private init() {}
}
