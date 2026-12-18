import Foundation

enum ParserError: LocalizedError {
    case unsupported(String)
    case needPassword
    case wrongPassword
    case message(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let s): return s
        case .needPassword: return "该分享需要提取码，请填写后重试"
        case .wrongPassword: return "提取码错误，请检查后重试"
        case .message(let s): return s
        }
    }
}

protocol ShareParser {
    var platform: SharePlatform { get }
    func resolve(share: ParsedShare) async throws -> ResolvedShare
    func listFolder(share: ParsedShare, dirFid: String) async throws -> [ShareFile]
    func downloadLink(share: ParsedShare, file: ShareFile) async throws -> DownloadLink
}

extension ShareParser {
    func listFolder(share: ParsedShare, dirFid: String) async throws -> [ShareFile] {
        throw ParserError.unsupported("该平台暂不支持浏览子目录")
    }
}

final class ParserRegistry {
    static let shared = ParserRegistry()

    private var parsers: [SharePlatform: ShareParser] = [:]

    private init() {
        register(DirectParser())
        register(GitHubParser())
        register(LanzouParser())
        // 其余网盘解析器按移植进度逐个注册。
    }

    func register(_ parser: ShareParser) {
        parsers[parser.platform] = parser
    }

    func parser(for platform: SharePlatform) -> ShareParser? {
        parsers[platform]
    }

    func isSupported(_ platform: SharePlatform) -> Bool {
        parsers[platform] != nil
    }

    func resolve(share: ParsedShare, pwd: String?) async throws -> ResolvedShare {
        var target = share
        if let input = pwd?.trimmedOrNil {
            target.pwd = input
        }
        guard let parser = parsers[target.platform] else {
            throw ParserError.unsupported("「\(target.platform.displayName)」解析器正在移植中，暂未支持")
        }
        return try await parser.resolve(share: target)
    }

    func listFolder(platform: SharePlatform, share: ParsedShare, dirFid: String) async throws -> [ShareFile] {
        guard let parser = parsers[platform] else {
            throw ParserError.unsupported("「\(platform.displayName)」解析器正在移植中，暂未支持")
        }
        return try await parser.listFolder(share: share, dirFid: dirFid)
    }

    func downloadLink(platform: SharePlatform, share: ParsedShare, file: ShareFile) async throws -> DownloadLink {
        guard let parser = parsers[platform] else {
            throw ParserError.unsupported("「\(platform.displayName)」解析器正在移植中，暂未支持")
        }
        return try await parser.downloadLink(share: share, file: file)
    }
}

/// 直链与 GitHub 链接：单文件直接下载。
final class DirectParser: ShareParser {
    let platform: SharePlatform = .direct

    func resolve(share: ParsedShare) async throws -> ResolvedShare {
        guard let url = URL(string: share.shareId) else { throw ParserError.message("链接格式不正确") }
        let link = try await DirectParser.probe(url: url)
        let file = ShareFile(fid: share.shareId, fname: link.filename, fsize: link.size, isdir: false)
        return ResolvedShare(platform: .direct, share: share, title: link.filename, files: [file], isSingleFile: true)
    }

    func listFolder(share: ParsedShare, dirFid: String) async throws -> [ShareFile] {
        throw ParserError.unsupported("直链不支持浏览目录")
    }

    func downloadLink(share: ParsedShare, file: ShareFile) async throws -> DownloadLink {
        guard let url = URL(string: file.fid) else { throw ParserError.message("链接格式不正确") }
        return try await DirectParser.probe(url: url, fallbackName: file.fname)
    }

    static func probe(url: URL, fallbackName: String? = nil, headers: [String: String] = [:]) async throws -> DownloadLink {
        var size: Int64 = 0
        var name = fallbackName ?? url.lastPathComponent
        var finalURL = url.absoluteString
        if let resp = try? await HTTPClient.shared.head(url.absoluteString, headers: headers) {
            if let len = resp.header("Content-Length"), let value = Int64(len), value > 0 {
                size = value
            }
            if let disposition = resp.header("Content-Disposition"), let decoded = filenameFromDisposition(disposition) {
                name = decoded
            }
        }
        name = name.removingPercentEncoding ?? name
        name = sanitizeFileName(name)
        if name.isEmpty || name == "/" {
            name = "download_\(Int(Date().timeIntervalSince1970))"
        }
        return DownloadLink(url: finalURL, filename: name, size: size, headers: headers, expiryNote: nil)
    }

    static func filenameFromDisposition(_ value: String) -> String? {
        if let range = value.range(of: "filename*=", options: .caseInsensitive) {
            let rest = value[range.upperBound...]
            let part = rest.split(separator: ";").first.map(String.init) ?? ""
            if let idx = part.range(of: "''") {
                let encoded = String(part[idx.upperBound...])
                return encoded.removingPercentEncoding ?? encoded
            }
            return part.removingPercentEncoding ?? part
        }
        if let range = value.range(of: "filename=", options: .caseInsensitive) {
            let rest = value[range.upperBound...]
            var part = rest.split(separator: ";").first.map(String.init) ?? ""
            part = part.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            return part
        }
        return nil
    }

    static func sanitizeFileName(_ raw: String) -> String {
        var name = raw.trimmed
        for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", "\n", "\r", "\t"] {
            name = name.replacingOccurrences(of: ch, with: "_")
        }
        if name.count > 180 {
            name = String(name.prefix(180))
        }
        return name
    }
}

final class GitHubParser: ShareParser {
    let platform: SharePlatform = .github

    func resolve(share: ParsedShare) async throws -> ResolvedShare {
        guard let url = URL(string: share.shareId) else { throw ParserError.message("链接格式不正确") }
        let link = try await DirectParser.probe(url: url)
        let file = ShareFile(fid: url.absoluteString, fname: link.filename, fsize: link.size, isdir: false)
        return ResolvedShare(platform: .github, share: share, title: link.filename, files: [file], isSingleFile: true)
    }

    func listFolder(share: ParsedShare, dirFid: String) async throws -> [ShareFile] {
        throw ParserError.unsupported("GitHub 目录浏览将在后续版本支持")
    }

    func downloadLink(share: ParsedShare, file: ShareFile) async throws -> DownloadLink {
        guard let url = URL(string: file.fid) else { throw ParserError.message("链接格式不正确") }
        return try await DirectParser.probe(url: url, fallbackName: file.fname)
    }
}
