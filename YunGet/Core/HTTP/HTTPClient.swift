import Foundation

struct HTTPResponse {
    let data: Data
    let status: Int
    let headers: [String: String]
    let url: URL?

    var text: String { String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self) }
    var ok: Bool { (200..<300).contains(status) }

    func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

enum HTTPError: LocalizedError {
    case invalidURL(String)
    case transport(String)
    case status(Int, String?)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let s): return "链接格式不正确：\(s)"
        case .transport(let s): return "网络请求失败：\(s)"
        case .status(let code, let body):
            if let body = body, !body.isEmpty {
                return "服务器返回 HTTP \(code)：\(body.prefix(120))"
            }
            return "服务器返回 HTTP \(code)"
        case .decoding(let s): return "响应解析失败：\(s)"
        }
    }
}

/// 统一 HTTP 客户端：共享 Cookie 存储（与网页登录 WKWebView 互通）、异步/等待封装。
final class HTTPClient {
    static let shared = HTTPClient()

    static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = .shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        config.httpAdditionalHeaders = ["Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8"]
        session = URLSession(configuration: config)
    }

    func send(
        _ url: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval = 30
    ) async throws -> HTTPResponse {
        guard let parsed = URL(string: url), let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw HTTPError.invalidURL(url)
        }
        var request = URLRequest(url: parsed)
        request.httpMethod = method
        request.timeoutInterval = timeout
        if request.value(forHTTPHeaderField: "User-Agent") == nil {
            request.setValue(HTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
        }
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let body = body {
            request.httpBody = body
        }
        do {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            var headerMap: [String: String] = [:]
            if let http = http {
                for (key, value) in http.allHeaderFields {
                    headerMap["\(key)"] = "\(value)"
                }
            }
            return HTTPResponse(data: data, status: http?.statusCode ?? 0, headers: headerMap, url: response.url)
        } catch let error as HTTPError {
            throw error
        } catch {
            throw HTTPError.transport(error.localizedDescription)
        }
    }

    func get(_ url: String, headers: [String: String] = [:], timeout: TimeInterval = 30) async throws -> HTTPResponse {
        try await send(url, method: "GET", headers: headers, timeout: timeout)
    }

    func postForm(_ url: String, fields: [(String, String)], headers: [String: String] = [:], timeout: TimeInterval = 30) async throws -> HTTPResponse {
        var comps = URLComponents()
        comps.queryItems = fields.map { URLQueryItem(name: $0.0, value: $0.1) }
        let body = Data((comps.percentEncodedQuery ?? "").utf8)
        var h = headers
        h["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        return try await send(url, method: "POST", headers: h, body: body, timeout: timeout)
    }

    func postJSON(_ url: String, json: [String: Any], headers: [String: String] = [:], timeout: TimeInterval = 30) async throws -> HTTPResponse {
        let data = try JSONSerialization.data(withJSONObject: json, options: [])
        var h = headers
        h["Content-Type"] = "application/json; charset=utf-8"
        return try await send(url, method: "POST", headers: h, body: data, timeout: timeout)
    }

    func head(_ url: String, headers: [String: String] = [:], timeout: TimeInterval = 20) async throws -> HTTPResponse {
        try await send(url, method: "HEAD", headers: headers, timeout: timeout)
    }

    /// 不跟随重定向的请求（需要手动处理 3xx 与 Location 时使用，如蓝奏云）。
    func sendNoRedirect(
        _ url: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval = 30
    ) async throws -> HTTPResponse {
        guard let parsed = URL(string: url), let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw HTTPError.invalidURL(url)
        }
        var request = URLRequest(url: parsed)
        request.httpMethod = method
        request.timeoutInterval = timeout
        if request.value(forHTTPHeaderField: "User-Agent") == nil {
            request.setValue(HTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
        }
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let body = body {
            request.httpBody = body
        }
        do {
            let (data, response) = try await noRedirectSession.data(for: request)
            let http = response as? HTTPURLResponse
            var headerMap: [String: String] = [:]
            if let http = http {
                for (key, value) in http.allHeaderFields {
                    headerMap["\(key)"] = "\(value)"
                }
            }
            return HTTPResponse(data: data, status: http?.statusCode ?? 0, headers: headerMap, url: response.url)
        } catch {
            throw HTTPError.transport(error.localizedDescription)
        }
    }

    func postFormNoRedirect(_ url: String, fields: [(String, String)], headers: [String: String] = [:], timeout: TimeInterval = 30) async throws -> HTTPResponse {
        var comps = URLComponents()
        comps.queryItems = fields.map { URLQueryItem(name: $0.0, value: $0.1) }
        let body = Data((comps.percentEncodedQuery ?? "").utf8)
        var h = headers
        h["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        return try await sendNoRedirect(url, method: "POST", headers: h, body: body, timeout: timeout)
    }

    private lazy var noRedirectSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = .shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        config.httpAdditionalHeaders = ["Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8"]
        return URLSession(configuration: config, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }()
}

final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

// MARK: - JSON 便捷读取

extension Dictionary where Key == String, Value == Any {
    func str(_ key: String) -> String? {
        if let v = self[key] as? String { return v }
        if let v = self[key] as? NSNumber { return v.stringValue }
        return nil
    }

    func strOrEmpty(_ key: String) -> String {
        str(key) ?? ""
    }

    func int64(_ key: String) -> Int64? {
        if let v = self[key] as? NSNumber { return v.int64Value }
        if let v = self[key] as? String { return Int64(v) }
        return nil
    }

    func int(_ key: String) -> Int? {
        if let v = self[key] as? NSNumber { return v.intValue }
        if let v = self[key] as? String { return Int(v) }
        return nil
    }

    func bool(_ key: String) -> Bool? {
        if let v = self[key] as? Bool { return v }
        if let v = self[key] as? NSNumber { return v.boolValue }
        if let v = self[key] as? String { return v == "true" || v == "1" }
        return nil
    }

    func dict(_ key: String) -> [String: Any]? {
        self[key] as? [String: Any]
    }

    func array(_ key: String) -> [[String: Any]]? {
        self[key] as? [[String: Any]]
    }
}

enum JSONUtil {
    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
    }

    static func object(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8) else { return nil }
        return object(data)
    }
}
