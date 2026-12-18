import Foundation

/// 分享链接识别器：从链接或整段分享文案中提取 share_id、提取码与平台。
/// 对应安卓端 `core/.../ShareLinkParser.kt`，正则保持 1:1。
enum ShareLinkParser {
    private static func rx(_ pattern: String, _ options: NSRegularExpression.Options = [.caseInsensitive]) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            fatalError("Invalid regex \(pattern): \(error)")
        }
    }

    private static let urlRegex = rx(#"https?://[^\s\u4e00-\u9fff<>"]+"#)
    private static let bareUrlRegex = rx(#"(?:pan\.quark\.cn|drive\.uc\.cn|pan\.xunlei\.com|pan\.baidu\.com|yun\.139\.com|(?:[a-z0-9-]+\.)*123(?:pan|\d+)\.(?:com|cn)|115(?:cdn|rc)?\.com|www\.guangyapan\.com|guangyapan\.com|(?:[a-z0-9-]+\.)*ilanzou\.(?:com|net|org|cn)|(?:[a-z0-9-]+\.)*(?:lanzou[a-z0-9-]*|lan[zs]o[ux]|lanzn)\.(?:com|net|org|cn)|(?:[a-z0-9-]+\.)*feiji(?:pan|x)\.com|(?:[a-z0-9-]+\.)*(?:ctfile\.(?:com|net|cc|cn)|545c\.com|400gb\.com|pipipan\.com))/[^\s\u4e00-\u9fff<>"]+"#)
    private static let obfuscatedDeleteRegex = rx(#"(?<=[A-Za-z0-9:/._?#&=%-])(?:删|%e5%88%a0)(?=[A-Za-z0-9:/._?#&=%-])"#)

    private static let quarkShareIdRegex = rx(#"pan\.quark\.cn/s/([A-Za-z0-9]+)"#)
    private static let ucShareIdRegex = rx(#"drive\.uc\.cn/s/([A-Za-z0-9]+)"#)
    private static let xunleiShareIdRegex = rx(#"pan\.xunlei\.com/s/([A-Za-z0-9_-]+)"#)
    private static let baiduShareIdRegex = rx(#"pan\.baidu\.com/s/([A-Za-z0-9_-]+)"#)
    private static let baiduSurlQueryRegex = rx(#"pan\.baidu\.com/[^?\s]*[?&]surl=([A-Za-z0-9_-]+)"#)
    private static let c139ShareIdRegex = rx(#"yun\.139\.com/(?:shareweb/.*?/w/i/|m/i\?|w/|shareweb/#/w/i/)([A-Za-z0-9_-]+)|yun\.139\.com/[^?\s]*[?&]linkID=([A-Za-z0-9_-]+)"#)
    private static let pan123ShareIdRegex = rx(#"(?:^|[/.])123(?:pan|\d+)\.(?:com|cn)/s/([A-Za-z0-9_-]+)"#)
    private static let pan123ShareSubRegex = rx(#"123(?:pan|\d+)\.(?:com|cn)/123pan/([A-Za-z0-9_-]+)"#)
    private static let pan123SrrRegex = rx(#"123(?:pan|\d+)\.(?:com|cn)/[^?\s]*[?&]sk=([A-Za-z0-9_-]+)"#)
    private static let pan115ShareIdRegex = rx(#"115(?:cdn|rc)?\.com/s/([A-Za-z0-9]+)"#)
    private static let pan115CommandRegex = rx(#"115(?:cdn|rc)?\.com/(sw[A-Za-z0-9]{8,})-([A-Za-z0-9]{4,8})"#)
    private static let pwdIn115UrlRegex = rx(#"[?&]password=([A-Za-z0-9]+)"#)
    private static let guangyaShareIdRegex = rx(#"guangyapan\.com/s/([A-Za-z0-9_-]+)"#)
    private static let ilanzouShareIdRegex = rx(#"(?:^|[/.])ilanzou\.(?:com|net|org|cn)/s/([A-Za-z0-9_-]+)"#)
    private static let lanzouShareIdRegex = rx(#"(?:^|[/.])(?:lanzou[a-z0-9-]*|lan[zs]o[ux]|lanzn)\.(?:com|net|org|cn)/([A-Za-z0-9_-]+)"#)
    private static let pwdInLanzouUrlRegex = rx(#"[?&](?:pwd|pass|passcode|password)=([A-Za-z0-9]+)"#)
    private static let pwdInUrlRegex = rx(#"[?&#](?:pwd|passcode|password)=([A-Za-z0-9]+)"#)
    private static let pwdInTextRegex = rx(#"(?:提取码|访问码|密码)[：:\s]*([A-Za-z0-9]{4,8})"#)
    private static let feijipanShareRegex = rx(#"(?:^|[/.])feiji(?:pan|x)\.com/(?:#/)?s/([A-Za-z0-9]{4,64})"#)
    private static let feijipanCodeRegex = rx(#"[?&](?:code|pwd|password|passcode)=([A-Za-z0-9]{4})"#)
    private static let fragment4CodeRegex = rx(#"#([A-Za-z0-9]{4,6})$"#)
    private static let ctfileShareRegex = rx(#"(?:^|[/.])(?:ctfile\.(?:com|net|cc|cn)|545c\.com|400gb\.com|pipipan\.com)/(?:f|file)/([A-Za-z0-9]+(?:[-_][A-Za-z0-9]+)*)"#)
    private static let ctfileCodeRegex = rx(#"[?&](?:p|pwd|password|passcode)=([A-Za-z0-9]{4,8})"#)
    private static let baiduFragmentPathRegex = rx(#"(?:^|[#?&/])path=([^&#]+)"#)

    private static let trailingTrimSet = CharacterSet(charactersIn: "。，,；;)]}\"'`")

    private static func firstGroup(_ regex: NSRegularExpression, in text: String, group: Int = 1) -> String? {
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
        guard group < match.numberOfRanges else { return nil }
        let range = match.range(at: group)
        guard range.location != NSNotFound else { return nil }
        return ns.substring(with: range)
    }

    private static func firstMatchText(_ regex: NSRegularExpression, in text: String) -> String? {
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: match.range)
    }

    /// 清理防和谐“删”字混淆与 Markdown 转义协议。
    static func sanitizeInput(_ raw: String) -> String {
        var s = raw.trimmed
            .replacingOccurrences(of: "https\\://", with: "https://")
            .replacingOccurrences(of: "http\\://", with: "http://")
        for _ in 0..<4 {
            let ns = s as NSString
            let next = obfuscatedDeleteRegex.stringByReplacingMatches(in: s, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
            if next == s { break }
            s = next
        }
        return s
    }

    static func parse(_ text: String) -> ParsedShare? {
        let cleaned = sanitizeInput(text)
        let lower = cleaned.lowercased()
        if lower.contains("magnet:?"), let range = cleaned.range(of: "magnet:?") {
            let magnet = String(cleaned[range.lowerBound...])
            return ParsedShare(shareId: magnet, pwd: nil, platform: .magnet, initialDir: nil)
        }
        var rawUrl = firstMatchText(urlRegex, in: cleaned)
        if rawUrl == nil, let bare = firstMatchText(bareUrlRegex, in: cleaned) {
            rawUrl = "https://" + bare
        }
        guard var url = rawUrl else { return nil }
        if let bracket = url.range(of: "](") {
            url = String(url[..<bracket.lowerBound])
        }
        url = url.trimmingCharacters(in: trailingTrimSet)
        if url.isEmpty { return nil }

        guard var parsed = parseURL(url, cleaned) else { return nil }
        parsed.rawUrl = url
        return parsed
    }

    private static func parseURL(_ url: String, _ cleaned: String) -> ParsedShare? {
        let textPwd = firstGroup(pwdInTextRegex, in: cleaned)

        if let sid = firstGroup(quarkShareIdRegex, in: url) {
            let pwd = firstGroup(pwdInUrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: sid, pwd: pwd, platform: .quark)
        }
        if let sid = firstGroup(ucShareIdRegex, in: url) {
            let pwd = firstGroup(pwdInUrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: sid, pwd: pwd, platform: .uc)
        }
        if let sid = firstGroup(xunleiShareIdRegex, in: url) {
            let pwd = firstGroup(pwdInUrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: sid, pwd: pwd, platform: .xunlei)
        }
        if let sid = firstGroup(baiduShareIdRegex, in: url) {
            let surl = (sid.hasPrefix("1") && sid.count > 1) ? String(sid.dropFirst()) : sid
            let pwd = firstGroup(pwdInUrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: surl, pwd: pwd, platform: .baidu, initialDir: extractBaiduShareInitialDir(url))
        }
        if let sid = firstGroup(baiduSurlQueryRegex, in: url) {
            let surl = (sid.hasPrefix("1") && sid.count > 22) ? String(sid.dropFirst()) : sid
            let pwd = firstGroup(pwdInUrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: surl, pwd: pwd, platform: .baidu, initialDir: extractBaiduShareInitialDir(url))
        }
        if let m = c139Match(url) {
            let pwd = firstGroup(pwdInUrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: m, pwd: pwd, platform: .c139)
        }
        if let sid = firstGroup(pan123ShareIdRegex, in: url) ?? firstGroup(pan123ShareSubRegex, in: url) ?? firstGroup(pan123SrrRegex, in: url) {
            let pwd = firstGroup(pwdInUrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: sid, pwd: pwd, platform: .pan123)
        }
        if let sid = firstGroup(pan115ShareIdRegex, in: url) {
            let pwd = firstGroup(pwdIn115UrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: sid, pwd: pwd, platform: .pan115)
        }
        if let cmd = pan115Command(url) {
            return ParsedShare(shareId: cmd.0, pwd: cmd.1, platform: .pan115)
        }
        if let sid = firstGroup(guangyaShareIdRegex, in: url) {
            let pwd = firstGroup(pwdInUrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: sid, pwd: pwd, platform: .guangya)
        }
        if let sid = firstGroup(feijipanShareRegex, in: url) {
            let fragmentCode = firstGroup(fragment4CodeRegex, in: url).flatMap { $0.count == 4 ? $0 : nil }
            let pwd = firstGroup(feijipanCodeRegex, in: url) ?? fragmentCode ?? textPwd
            return ParsedShare(shareId: sid, pwd: pwd, platform: .feijipan)
        }
        if let id = firstGroup(ctfileShareRegex, in: url) {
            let fragmentCode = firstGroup(fragment4CodeRegex, in: url)
            let pwd = firstGroup(ctfileCodeRegex, in: url) ?? fragmentCode ?? textPwd
            return ParsedShare(shareId: "f/\(id)", pwd: pwd, platform: .ctfile)
        }
        if let sid = firstGroup(ilanzouShareIdRegex, in: url) {
            let pwd = firstGroup(pwdInLanzouUrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: sid, pwd: pwd, platform: .ilanzou)
        }
        if let sid = firstGroup(lanzouShareIdRegex, in: url) {
            let pwd = firstGroup(pwdInLanzouUrlRegex, in: url) ?? textPwd
            return ParsedShare(shareId: sid, pwd: pwd, platform: .lanzou)
        }
        if let host = URL(string: url)?.host?.lowercased(), host.contains("github.com") || host.contains("githubusercontent.com") || host == "github.io" {
            return ParsedShare(shareId: url, pwd: nil, platform: .github)
        }
        return nil
    }

    private static func c139Match(_ url: String) -> String? {
        let ns = url as NSString
        guard let match = c139ShareIdRegex.firstMatch(in: url, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
        for group in 1..<match.numberOfRanges {
            let range = match.range(at: group)
            if range.location != NSNotFound {
                let value = ns.substring(with: range)
                if !value.isEmpty { return value }
            }
        }
        return nil
    }

    private static func pan115Command(_ url: String) -> (String, String)? {
        let ns = url as NSString
        guard let match = pan115CommandRegex.firstMatch(in: url, options: [], range: NSRange(location: 0, length: ns.length)), match.numberOfRanges >= 3 else { return nil }
        let a = ns.substring(with: match.range(at: 1))
        let b = ns.substring(with: match.range(at: 2))
        return (a, b)
    }

    /// 提取百度分享链接 `#list/path=%2F...` 中的初始子目录。
    static func extractBaiduShareInitialDir(_ url: String) -> String? {
        guard let hashIndex = url.firstIndex(of: "#") else { return nil }
        let fragment = String(url[url.index(after: hashIndex)...])
        guard !fragment.isEmpty, let raw = firstGroup(baiduFragmentPathRegex, in: fragment) else { return nil }
        let decoded = (raw.removingPercentEncoding ?? raw).trimmed
        if decoded.isEmpty || decoded == "/" { return nil }
        let normalized = decoded.hasPrefix("/") ? decoded : "/" + decoded
        let trimmed = normalized.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.isEmpty ? nil : normalized
    }

    /// 不是网盘分享链接时，判断是否为可直接下载的 HTTP(S) 链接。
    static func directURL(from text: String) -> URL? {
        let cleaned = sanitizeInput(text)
        var candidate = firstMatchText(urlRegex, in: cleaned) ?? cleaned
        if let bracket = candidate.range(of: "](") {
            candidate = String(candidate[..<bracket.lowerBound])
        }
        candidate = candidate.trimmingCharacters(in: trailingTrimSet)
        guard let url = URL(string: candidate), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }
}
