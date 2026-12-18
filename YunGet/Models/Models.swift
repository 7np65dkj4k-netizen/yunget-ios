import Foundation

// MARK: - 平台

enum SharePlatform: String, Codable, CaseIterable, Identifiable {
    case quark, uc, xunlei, baidu, c139, pan123, pan115, guangya, ilanzou, lanzou
    case feijipan, ctfile, github, direct, magnet

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .quark: return "夸克网盘"
        case .uc: return "UC 网盘"
        case .xunlei: return "迅雷网盘"
        case .baidu: return "百度网盘"
        case .c139: return "139 网盘"
        case .pan123: return "123 云盘"
        case .pan115: return "115 网盘"
        case .guangya: return "光鸭云盘"
        case .ilanzou: return "蓝奏云优享版"
        case .lanzou: return "蓝奏云"
        case .feijipan: return "小飞机网盘"
        case .ctfile: return "城通网盘"
        case .github: return "GitHub"
        case .direct: return "直链下载"
        case .magnet: return "磁力链接"
        }
    }

    var shortName: String {
        switch self {
        case .quark: return "夸克"
        case .uc: return "UC"
        case .xunlei: return "迅雷"
        case .baidu: return "百度"
        case .c139: return "139"
        case .pan123: return "123"
        case .pan115: return "115"
        case .guangya: return "光鸭"
        case .ilanzou: return "蓝奏优享"
        case .lanzou: return "蓝奏"
        case .feijipan: return "小飞机"
        case .ctfile: return "城通"
        case .github: return "GitHub"
        case .direct: return "直链"
        case .magnet: return "磁力"
        }
    }

    var symbol: String {
        switch self {
        case .quark: return "circle.hexagongrid.fill"
        case .uc: return "squirrel.fill"
        case .xunlei: return "bird.fill"
        case .baidu: return "pawprint.fill"
        case .c139: return "phone.fill"
        case .pan123: return "number.circle.fill"
        case .pan115: return "externaldrive.fill"
        case .guangya: return "duck.fill"
        case .ilanzou: return "shippingbox.fill"
        case .lanzou: return "shippingbox"
        case .feijipan: return "airplane"
        case .ctfile: return "folder.fill"
        case .github: return "chevron.left.forwardslash.chevron.right"
        case .direct: return "link"
        case .magnet: return "dot.radiowaves.left.and.right"
        }
    }

    /// 网盘登录页地址（用于应用内网页登录抓取 Cookie）。
    var loginURL: String? {
        switch self {
        case .quark: return "https://pan.quark.cn/"
        case .uc: return "https://drive.uc.cn/"
        case .xunlei: return "https://pan.xunlei.com/"
        case .baidu: return "https://pan.baidu.com/"
        case .c139: return "https://yun.139.com/"
        case .pan123: return "https://www.123pan.com/"
        case .pan115: return "https://115.com/"
        case .guangya: return "https://www.guangyapan.com/"
        case .ilanzou: return "https://www.ilanzou.com/"
        case .lanzou: return "https://www.lanzou.com/"
        case .feijipan: return "https://www.feijipan.com/"
        case .ctfile: return "https://www.ctfile.com/"
        default: return nil
        }
    }

    var cookieDomain: String? {
        switch self {
        case .quark: return "quark.cn"
        case .uc: return "uc.cn"
        case .xunlei: return "xunlei.com"
        case .baidu: return "baidu.com"
        case .c139: return "139.com"
        case .pan123: return "123pan.com"
        case .pan115: return "115.com"
        case .guangya: return "guangyapan.com"
        case .ilanzou: return "ilanzou.com"
        case .lanzou: return "lanzou.com"
        case .feijipan: return "feijipan.com"
        case .ctfile: return "ctfile.com"
        default: return nil
        }
    }

    /// 需要登录态的网盘平台。
    static var loginPlatforms: [SharePlatform] {
        [.quark, .uc, .xunlei, .baidu, .c139, .pan123, .pan115, .guangya, .ilanzou, .lanzou, .feijipan, .ctfile]
    }
}

// MARK: - 分享解析

struct ParsedShare: Codable, Equatable {
    var shareId: String
    var pwd: String?
    var platform: SharePlatform
    var initialDir: String?
    var rawUrl: String? = nil
}

struct ShareFile: Codable, Identifiable, Equatable, Hashable {
    var fid: String
    var fname: String
    var fsize: Int64
    var isdir: Bool
    var pdirFid: String
    var fidToken: String
    var modifyTime: String?

    var id: String { fid }

    init(fid: String, fname: String, fsize: Int64, isdir: Bool, pdirFid: String = "", fidToken: String = "", modifyTime: String? = nil) {
        self.fid = fid
        self.fname = fname
        self.fsize = fsize
        self.isdir = isdir
        self.pdirFid = pdirFid
        self.fidToken = fidToken
        self.modifyTime = modifyTime
    }
}

struct DownloadLink: Codable, Equatable {
    var url: String
    var filename: String
    var size: Int64
    var headers: [String: String]
    var expiryNote: String?

    init(url: String, filename: String, size: Int64 = 0, headers: [String: String] = [:], expiryNote: String? = "下载直链已生成（有效期约 15-30 分钟）") {
        self.url = url
        self.filename = filename
        self.size = size
        self.headers = headers
        self.expiryNote = expiryNote
    }
}

struct ResolvedShare: Equatable {
    var platform: SharePlatform
    var share: ParsedShare
    var title: String
    var files: [ShareFile]
    var isSingleFile: Bool
    var needsPassword: Bool = false
}

// MARK: - 下载任务

enum DownloadStatus: String, Codable {
    case queued
    case downloading
    case paused
    case completed
    case failed

    var label: String {
        switch self {
        case .queued: return "排队中"
        case .downloading: return "下载中"
        case .paused: return "已暂停"
        case .completed: return "已完成"
        case .failed: return "下载失败"
        }
    }
}

struct DownloadTask: Codable, Identifiable, Equatable {
    var id: UUID
    var url: String
    var fileName: String
    var totalBytes: Int64
    var downloadedBytes: Int64
    var status: DownloadStatus
    var connections: Int
    var headers: [String: String]
    var createdAt: Date
    var completedAt: Date?
    var error: String?
    var platform: String?
    var sourceUrl: String?
    var speed: Double = 0

    init(id: UUID = UUID(), url: String, fileName: String, totalBytes: Int64 = 0, downloadedBytes: Int64 = 0, status: DownloadStatus = .queued, connections: Int = 16, headers: [String: String] = [:], createdAt: Date = Date(), completedAt: Date? = nil, error: String? = nil, platform: String? = nil, sourceUrl: String? = nil) {
        self.id = id
        self.url = url
        self.fileName = fileName
        self.totalBytes = totalBytes
        self.downloadedBytes = downloadedBytes
        self.status = status
        self.connections = connections
        self.headers = headers
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.error = error
        self.platform = platform
        self.sourceUrl = sourceUrl
    }

    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(downloadedBytes) / Double(totalBytes)))
    }

    var destinationURL: URL {
        YunGetPaths.downloadsDirectory.appendingPathComponent(fileName)
    }
}

// MARK: - 路径

enum YunGetPaths {
    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var downloadsDirectory: URL {
        let dir = documentsDirectory.appendingPathComponent("Downloads", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("YunGet", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static var logsDirectory: URL {
        let dir = supportDirectory.appendingPathComponent("Logs", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
}

// MARK: - 格式化工具

enum Fmt {
    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        return f
    }()

    static func bytes(_ value: Int64) -> String {
        if value <= 0 { return "0 KB" }
        return byteFormatter.string(fromByteCount: value)
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond > 0 else { return "0 KB/s" }
        return "\(byteFormatter.string(fromByteCount: Int64(bytesPerSecond)))/s"
    }

    static func eta(remainingBytes: Int64, speed: Double) -> String {
        guard speed > 1, remainingBytes > 0 else { return "--" }
        let seconds = Int(Double(remainingBytes) / speed)
        if seconds < 60 { return "\(seconds) 秒" }
        if seconds < 3600 { return "\(seconds / 60) 分 \(seconds % 60) 秒" }
        return "\(seconds / 3600) 小时 \((seconds % 3600) / 60) 分"
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedOrNil: String? {
        let t = trimmed
        return t.isEmpty ? nil : t
    }
}
