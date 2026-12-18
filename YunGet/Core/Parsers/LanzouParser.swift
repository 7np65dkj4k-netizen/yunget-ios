import Foundation

struct LanzouFolderParams {
    var lx: String
    var fid: String
    var t: String
    var k: String
}

struct LanzouSharePage {
    var shareUrl: String
    var baseUrl: String
    var title: String
    var isFolder: Bool
    var needsPwd: Bool
    var iframeUrl: String?
    var fileId: String?
    var folderParams: LanzouFolderParams?
    var html: String
    var singleFile: ShareFile?
    var pwd: String?
}

private enum FolderPageAction {
    case next
    case done
    case retryWithoutPwd
    case retryLater
    case failPwd
    case failBusy
    case failOther
}

/// 蓝奏云分享解析（匿名）：分享页 → iframe → ajaxm/ajaxfile 取参数 → HEAD 探测直链。
/// 对应安卓端 `core/.../LanzouApi.kt` 的匿名分享链路。
final class LanzouParser: ShareParser {
    let platform: SharePlatform = .lanzou

    private static let filePrefix = "f:"
    private static let folderPrefix = "d:"
    private static let rootFolderId = "-1"
    private static let maxFolderPages = 500

    private var pageCache: [String: LanzouSharePage] = [:]

    // MARK: - ShareParser

    func resolve(share: ParsedShare) async throws -> ResolvedShare {
        let rawURL = share.rawUrl ?? "https://pan.lanzoui.com/\(share.shareId)"
        let page = try await resolveShare(shareUrl: rawURL, pwd: share.pwd)
        pageCache[share.shareId] = page
        if page.needsPwd && (share.pwd ?? "").trimmedOrNil == nil {
            throw ParserError.message("此蓝奏分享需要提取码，请填写后重新解析")
        }
        let files: [ShareFile]
        if page.isFolder {
            files = try await listShareFolder(page: page, pwd: share.pwd, dirFid: "")
        } else {
            files = page.singleFile.map { [$0] } ?? []
        }
        return ResolvedShare(
            platform: .lanzou,
            share: share,
            title: page.title,
            files: files,
            isSingleFile: !page.isFolder,
            needsPassword: page.needsPwd
        )
    }

    func listFolder(share: ParsedShare, dirFid: String) async throws -> [ShareFile] {
        let page = try await cachedPage(share)
        return try await listShareFolder(page: page, pwd: share.pwd, dirFid: dirFid)
    }

    func downloadLink(share: ParsedShare, file: ShareFile) async throws -> DownloadLink {
        let page = try await cachedPage(share)
        return try await getShareDownloadLink(page: page, file: file, pwd: share.pwd)
    }

    private func cachedPage(_ share: ParsedShare) async throws -> LanzouSharePage {
        if let page = pageCache[share.shareId] { return page }
        let rawURL = share.rawUrl ?? "https://pan.lanzoui.com/\(share.shareId)"
        let page = try await resolveShare(shareUrl: rawURL, pwd: share.pwd)
        pageCache[share.shareId] = page
        return page
    }

    // MARK: - 分享页解析

    private func resolveShare(shareUrl: String, pwd: String?) async throws -> LanzouSharePage {
        let normalized = normalizeShareUrl(shareUrl)
        var html = try await fetchPageFollowingLanzou(normalized)
        if isExpiredOrMissingSharePage(html) {
            throw ParserError.message("该蓝奏分享链接已失效或文件已被取消分享")
        }
        let pwdTrimmed = pwd?.trimmedOrNil
        if let pwd = pwdTrimmed, isLockedSharePage(html) {
            if let unlocked = try? await unlockSharePage(shareUrl: normalized, pwd: pwd) {
                html = unlocked
            }
            if isExpiredOrMissingSharePage(html) {
                throw ParserError.message("该蓝奏分享链接已失效或文件已被取消分享")
            }
        }
        guard let uri = URL(string: normalized), let scheme = uri.scheme, let host = uri.host else {
            throw ParserError.message("蓝奏分享链接无效")
        }
        let origin = "\(scheme)://\(host)"
        var title = extractTitle(html)
        var needsPwd = isLockedSharePage(html)
        let shareKey = uri.pathComponents.last ?? shareUrl
        let isFolder = html.contains("filemoreajax") || html.contains("class=\"filemore\"")
            || html.contains("file_more") || shareKey.hasPrefix("b")
        let iframeUrl = rxFirst(#"<iframe[^>]+src=["']([^"']+)["']"#, in: html).map { absolutize(base: origin, target: $0) }
        let fileId = rxFirst(#"(?:ajaxm|ajaxfile)\.php\?file=(\d+)"#, in: html)
            ?? rxFirst(#"name=["']file["']\s+value=["'](\d+)["']"#, in: html)
            ?? rxFirst(#"file=(\d+)"#, in: html)
        let folderParams = isFolder ? folderParamsOf(html, fallbackFid: shareKey) : nil
        let shareId = shareKey.isEmpty ? shareUrl : shareKey
        var displaySize: Int64 = 0
        if let sizeMatch = rxMatch(#"(?:文件大小|大小)\s*[:：]\s*([\d.]+)\s*([KMGT]?)(?:i?B)?"#, in: html) {
            displaySize = parseDisplaySize("\(sizeMatch.0) \(sizeMatch.1)")
        }
        var singleFile: ShareFile? = isFolder ? nil : ShareFile(fid: shareId, fname: title, fsize: displaySize, isdir: false)

        if !isFolder, needsPwd, let pwd = pwdTrimmed, let current = singleFile {
            let prelim = LanzouSharePage(
                shareUrl: normalized,
                baseUrl: origin,
                title: title.isEmpty ? "蓝奏分享" : title,
                isFolder: false,
                needsPwd: true,
                iframeUrl: iframeUrl,
                fileId: fileId,
                folderParams: nil,
                html: html,
                singleFile: current,
                pwd: pwd
            )
            do {
                let link = try await getShareDownloadLink(page: prelim, file: current, pwd: pwd)
                if !link.filename.isEmpty { title = link.filename }
                if link.size > 0 { displaySize = link.size }
                singleFile = ShareFile(fid: shareId, fname: title.isEmpty ? current.fname : title, fsize: displaySize, isdir: false)
                needsPwd = false
            } catch {
                let msg = error.localizedDescription
                if msg.contains("提取码") || msg.contains("密码") || msg.contains("失效") || msg.contains("不存在") || msg.contains("取消") || msg.contains("删除") {
                    throw error
                }
            }
        }

        return LanzouSharePage(
            shareUrl: normalized,
            baseUrl: origin,
            title: title.isEmpty ? "蓝奏分享" : title,
            isFolder: isFolder,
            needsPwd: needsPwd,
            iframeUrl: iframeUrl,
            fileId: fileId,
            folderParams: folderParams,
            html: html,
            singleFile: singleFile,
            pwd: pwdTrimmed
        )
    }

    private func isExpiredOrMissingSharePage(_ html: String) -> Bool {
        html.contains("文件取消分享了") || html.contains("来晚啦") || html.contains("该链接已失效")
            || html.contains("文件不存在") || html.contains("分享已取消")
    }

    private func isLockedSharePage(_ html: String) -> Bool {
        html.contains("请输入密码") || html.contains("id=\"pwbox\"")
            || html.contains("input_password") || html.contains("密码不正确")
    }

    // MARK: - 文件夹分页

    private func listShareFolder(page: LanzouSharePage, pwd: String?, dirFid: String) async throws -> [ShareFile] {
        let root = dirFid.isEmpty || dirFid == LanzouParser.rootFolderId
        let baseHtml: String
        if root {
            baseHtml = page.html
        } else {
            let key = dirFid.hasPrefix(LanzouParser.folderPrefix) ? String(dirFid.dropFirst(2)) : dirFid
            baseHtml = try await fetchPageFollowingLanzou("\(page.baseUrl)/\(key.trimmed)")
        }
        let params: LanzouFolderParams
        if root, let p = page.folderParams {
            params = p
        } else if let p = folderParamsOf(baseHtml, fallbackFid: "") {
            params = p
        } else {
            throw ParserError.message("蓝奏分享分页异常，请重试")
        }

        var all: [ShareFile] = parseSubFolders(baseHtml)
        var seen = Set(all.map { $0.fid })
        var pwdToSend = pwd ?? ""
        let hadUserPwd = !(pwd ?? "").trimmed.isEmpty
        var rateLimitRetries = 0
        var pg = 1

        while pg <= LanzouParser.maxFolderPages {
            var json: [String: Any]? = nil
            var attempt = 0
            while attempt <= 2 {
                do {
                    let body = try await formPostRaw(
                        url: "\(page.baseUrl)/filemoreajax.php",
                        fields: [
                            ("lx", params.lx),
                            ("fid", params.fid),
                            ("t", params.t),
                            ("k", params.k),
                            ("pwd", pwdToSend),
                            ("pg", String(pg)),
                        ],
                        referer: page.shareUrl,
                        origin: page.baseUrl,
                        cookie: nil
                    )
                    json = JSONUtil.object(body)
                    break
                } catch {
                    attempt += 1
                    if attempt > 2 { throw ParserError.message("蓝奏请求过于频繁，请稍后再试") }
                    try? await Task.sleep(nanoseconds: 300_000_000)
                }
            }
            guard let body = json else { break }
            let zt = jsonInt(body, "zt")

            switch folderPageAction(zt: zt, firstPageDone: pg > 1, pwdPresent: !pwdToSend.isEmpty) {
            case .next:
                break
            case .done:
                return all
            case .retryWithoutPwd:
                pwdToSend = ""
                continue
            case .retryLater:
                rateLimitRetries += 1
                if rateLimitRetries > 2 { throw ParserError.message("蓝奏请求过于频繁，请稍后再试") }
                try? await Task.sleep(nanoseconds: 800_000_000)
                continue
            case .failPwd:
                if hadUserPwd {
                    throw ParserError.message("蓝奏提取码错误，请检查后重新解析")
                }
                let serverInfo = body.strOrEmpty("info").trimmed
                if !serverInfo.isEmpty && !serverInfo.contains("密码") && !serverInfo.contains("提取码") {
                    throw ParserError.message(serverInfo)
                }
                throw ParserError.message("该分享需要提取码，请填写后重试")
            case .failBusy:
                throw ParserError.message("蓝奏请求过于频繁，请稍后再试")
            case .failOther:
                throw ParserError.message("蓝奏解析失败，请确认分享链接和提取码后重试")
            }

            let items = body.array("text") ?? []
            if items.isEmpty { break }
            var added = 0
            for item in items {
                let id = item.strOrEmpty("id")
                if id.isEmpty || seen.contains(id) { continue }
                seen.insert(id)
                all.append(ShareFile(
                    fid: id,
                    fname: firstNonBlank(item.strOrEmpty("name_all"), item.strOrEmpty("name")),
                    fsize: parseDisplaySize(item.strOrEmpty("size")),
                    isdir: false,
                    modifyTime: item.str("time")
                ))
                added += 1
            }
            if added == 0 { throw ParserError.message("蓝奏分页重复，请重新打开目录") }
            pg += 1
        }
        return all
    }

    private func folderPageAction(zt: Int, firstPageDone: Bool, pwdPresent: Bool) -> FolderPageAction {
        switch zt {
        case 1: return .next
        case 2: return .done
        case 3:
            if pwdPresent { return .retryWithoutPwd }
            return firstPageDone ? .done : .failPwd
        case 4:
            return firstPageDone ? .done : .retryLater
        default:
            return firstPageDone ? .done : .failOther
        }
    }

    // MARK: - 取下载直链

    private func getShareDownloadLink(page: LanzouSharePage, file: ShareFile, pwd: String?) async throws -> DownloadLink {
        let origin = page.baseUrl
        let withPwd = !(pwd ?? "").trimmed.isEmpty

        let childPageUrl: String?
        if page.isFolder {
            let key = file.fid.hasPrefix(LanzouParser.filePrefix) ? String(file.fid.dropFirst(2)) : file.fid
            childPageUrl = key.trimmed.isEmpty ? nil : "\(origin)/\(key.trimmed)"
        } else {
            childPageUrl = nil
        }

        var entryHtml: String
        let entryUrl: String
        if let child = childPageUrl {
            entryHtml = try await fetchPageFollowingLanzou(child)
            entryUrl = child
        } else {
            entryHtml = page.html
            entryUrl = page.shareUrl
        }
        if withPwd, let pwd = pwd, isLockedSharePage(entryHtml) {
            if let unlocked = try? await unlockSharePage(shareUrl: entryUrl, pwd: pwd) {
                entryHtml = unlocked
            }
        }

        var html = entryHtml
        let iframe: String?
        if childPageUrl != nil {
            iframe = iframeSrc(entryHtml, origin: origin)
        } else {
            iframe = page.iframeUrl
        }
        if let iframe = iframe {
            let iframeHost = URL(string: iframe)?.host?.lowercased()
            let entryHost = URL(string: entryUrl)?.host?.lowercased()
            if let ih = iframeHost, let eh = entryHost, ih == eh {
                html = try await fetchPage(url: iframe, referer: entryUrl, cookie: nil)
            } else if iframeHost != nil && entryHost != nil {
                throw ParserError.message("蓝奏下载页面地址异常，请检查分享链接")
            }
        }

        let fileId = rxFirst(#"(?:ajaxm|ajaxfile)\.php\?file=(\d+)"#, in: html)
            ?? rxFirst(#"\b(?:f_id|fid)\s*=\s*['"]?(\d+)['"]?"#, in: html)
            ?? rxFirst(#"file=(\d+)"#, in: html)
            ?? page.fileId
        let ajaxUrl = resolveAjaxUrl(html: html, origin: origin, fileId: fileId ?? "", withPwd: withPwd)

        let sendPwd = withPwd && iframe == nil
        var fields: [(String, String)] = []
        let declared = dataObject(stripNotes(html)) ?? dataObject(html)
        if let declared = declared {
            let overrides: Set<String> = sendPwd ? ["p", "kd"] : []
            for (key, value) in declared where !overrides.contains(key) {
                fields.append((key, value))
            }
            if sendPwd {
                fields.append(("p", pwd ?? ""))
                fields.append(("kd", "1"))
            }
        } else {
            guard let sign = jsParam(html, "wp_sign") ?? jsParam(html, "sign") ?? inputValue(html, "sign") else {
                throw ParserError.message("蓝奏分享页缺少下载参数，请重新解析")
            }
            fields.append(("action", "downprocess"))
            fields.append(("sign", sign))
            if sendPwd {
                fields.append(("p", pwd ?? ""))
                fields.append(("kd", "1"))
            } else {
                let key = jsParam(html, "ajaxdata") ?? jsParam(html, "websignkey") ?? inputValue(html, "websignkey") ?? ""
                fields.append(("signs", jsParam(html, "signs") ?? key))
                fields.append(("websignkey", key))
                fields.append(("websign", jsParam(html, "websign") ?? ""))
                fields.append(("kd", jsParam(html, "kdns") ?? "1"))
                fields.append(("ves", "1"))
            }
        }

        let ajaxJson = try await formPost(url: ajaxUrl, fields: fields, referer: iframe ?? entryUrl, origin: origin, cookie: nil)
        try validateAjax(ajaxJson, sentPwd: sendPwd)
        let dom = ajaxJson.strOrEmpty("dom")
        let rel = ajaxJson.strOrEmpty("url")
        if dom.isEmpty || rel.isEmpty || rel.hasPrefix("/") || rel.contains("://") {
            throw ParserError.message("蓝奏解析失败，请确认分享链接和提取码后重试")
        }
        guard let domURL = URL(string: dom), let domScheme = domURL.scheme, let domHost = domURL.host else {
            throw ParserError.message("蓝奏解析失败，请确认分享链接和提取码后重试")
        }
        let jump = "\(domScheme)://\(domHost)/file/\(rel)"
        let probe = try await probeAndVerify(jump: jump, shareOrigin: origin)
        let resolvedName = pickBestLanzouFileName(
            file.fname,
            probe.name,
            ajaxJson.str("inf"),
            extractTitle(entryHtml)
        )
        return DownloadLink(
            url: probe.url,
            filename: resolvedName.isEmpty ? file.fname : resolvedName,
            size: probe.size,
            headers: [:],
            expiryNote: "下载直链已生成（有效期约 15-30 分钟）"
        )
    }

    private func validateAjax(_ json: [String: Any], sentPwd: Bool) throws {
        if jsonInt(json, "zt") == 1 { return }
        let inf = json.strOrEmpty("inf")
        if inf.contains("密码") || inf.contains("提取码") {
            throw ParserError.message(sentPwd ? "蓝奏提取码错误，请检查后重新解析" : "该分享需要提取码，请填写后重试")
        }
        if inf.contains("不存在") || inf.contains("取消") || inf.contains("过期") || inf.contains("删除") {
            throw ParserError.message("蓝奏文件已取消分享或不存在")
        }
        if inf.contains("频繁") || inf.contains("次数") || inf.contains("稍后") {
            throw ParserError.message("蓝奏请求过于频繁，请稍后再试")
        }
        throw ParserError.message("蓝奏解析失败，请确认分享链接和提取码后重试")
    }

    private func probeAndVerify(jump: String, shareOrigin: String) async throws -> (url: String, size: Int64, name: String?) {
        var url = jump
        if let host = URL(string: jump)?.host {
            setCookie(host: host, name: "down_ip", value: "1")
        }
        var confirmedHosts = Set<String>()
        var challenges = Set<String>()
        var guardSeen = Set<String>()
        var detectedName: String?

        for _ in 0..<8 {
            guard let u = URL(string: url), let host = u.host, let scheme = u.scheme else {
                throw ParserError.message("蓝奏下载地址暂时不可用，请稍后重试")
            }
            if detectedName == nil, let name = extractFilenameFromUrl(url) { detectedName = name }
            let cookie = mergedCookie(host: host, extra: "down_ip=1")
            let guardKey = "\(url)|\(cookie)"
            if guardSeen.contains(guardKey) {
                throw ParserError.message("蓝奏下载地址循环跳转，请重新解析")
            }
            guardSeen.insert(guardKey)

            let resp = try await headRequest(url: url, shareOrigin: shareOrigin)
            if let cdName = extractFilenameFromContentDisposition(resp.header("Content-Disposition")) {
                detectedName = cdName
            }
            let code = resp.status

            if (300..<400).contains(code) {
                guard let loc = resp.header("Location") else {
                    throw ParserError.message("蓝奏下载地址暂时不可用，请稍后重试")
                }
                url = absolutize(base: "\(scheme)://\(host)", target: loc)
                if detectedName == nil, let name = extractFilenameFromUrl(url) { detectedName = name }
                continue
            }

            if code == 200 || code == 206 {
                var size: Int64 = 0
                if let total = contentRangeTotal(resp) {
                    size = total
                } else if code == 200, let cl = Int64(resp.header("Content-Length") ?? "") {
                    size = cl
                }
                let contentType = (resp.header("Content-Type") ?? "").lowercased()
                if contentType.contains("text/html") {
                    let body = try await httpGetText(url: url, referer: shareOrigin)
                    if let challenge = lanzouChallengeCookie(body) {
                        if challenges.contains(host) {
                            throw ParserError.message("蓝奏需要进一步验证，请在分享页完成验证后重试")
                        }
                        challenges.insert(host)
                        setCookie(host: host, name: "acw_sc__v2", value: challenge)
                        continue
                    }
                    if body.contains("验证并下载") {
                        if confirmedHosts.insert(host).inserted {
                            if let verified = try? await submitVerify(nodeUrl: url, html: body, shareOrigin: shareOrigin) {
                                url = verified
                                continue
                            }
                        }
                        throw ParserError.message("蓝奏需要进一步验证，请在分享页完成验证后重试")
                    }
                    throw ParserError.message("蓝奏返回的是验证页面，未创建下载任务，请在分享页完成验证后重试")
                }
                if size <= 0, let fallback = try? await rangeProbe(url: url, shareOrigin: shareOrigin), fallback.size > 0 {
                    return (url, fallback.size, detectedName ?? fallback.name ?? extractFilenameFromUrl(url))
                }
                return (url, size, detectedName ?? extractFilenameFromUrl(url))
            }

            if code == 403 || code == 404 || code == 410 {
                throw ParserError.message("蓝奏下载地址已失效，请稍后重新解析")
            }
            if code == 429 {
                throw ParserError.message("蓝奏下载请求过于频繁，请稍后再试")
            }
            if let fallback = try? await rangeProbe(url: url, shareOrigin: shareOrigin), fallback.size > 0 {
                return (url, fallback.size, detectedName ?? fallback.name ?? extractFilenameFromUrl(url))
            }
            throw ParserError.message("蓝奏下载地址暂时不可用，请稍后重试")
        }
        throw ParserError.message("蓝奏下载地址暂时不可用，请稍后重试")
    }

    private func submitVerify(nodeUrl: String, html: String, shareOrigin: String) async throws -> String? {
        guard let u = URL(string: nodeUrl), let scheme = u.scheme, let host = u.host else { return nil }
        let dataBodies = rxAll(#"data\s*:\s*\{([^{}]*(?:\{[^{}]*\}[^{}]*)*)\}"#, in: html, options: [.caseInsensitive, .dotMatchesLineSeparators])
        let dataMatch = dataBodies.first { $0.contains("'file'") || $0.contains("\"file\"") }
        let file = dataMatch.flatMap { rxFirst(#"['"]?file['"]?\s*:\s*['"]([^'"]+)['"]"#, in: $0) }
            ?? rxFirst(#"name=["']file["'][^>]*value=["']([^"']+)["']"#, in: html)
        guard let file = file else { return nil }
        let sign = dataMatch.flatMap { rxFirst(#"['"]?sign['"]?\s*:\s*['"]([^'"]+)['"]"#, in: $0) }
            ?? jsVar(html, "sign")
            ?? inputValue(html, "sign")
        guard let sign = sign else { return nil }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        let ajaxUrl = "\(scheme)://\(host)/ajax.php"
        let json = try await formPost(
            url: ajaxUrl,
            fields: [("file", file), ("el", "2"), ("sign", sign)],
            referer: nodeUrl,
            origin: "\(scheme)://\(host)",
            cookie: nil
        )
        let zt = jsonInt(json, "zt")
        let url = json.strOrEmpty("url")
        if zt != 1 || url.isEmpty {
            throw ParserError.message(url.isEmpty ? "蓝奏需要进一步验证，请在分享页完成验证后重试" : url)
        }
        if url == "?SignError" {
            throw ParserError.message("蓝奏下载验证已过期，请重新解析")
        }
        return url
    }

    // MARK: - 网络请求

    private func fetchPageFollowingLanzou(_ url: String) async throws -> String {
        var current = url
        var challenged = Set<String>()
        for _ in 0..<8 {
            guard let host = URL(string: current)?.host else {
                throw ParserError.message("蓝奏分享链接无效")
            }
            var headers = ["Referer": current]
            let cookie = cookieHeader(host: host)
            if !cookie.isEmpty { headers["Cookie"] = cookie }
            let resp = try await HTTPClient.shared.sendNoRedirect(current, method: "GET", headers: headers)
            let code = resp.status
            if (300..<400).contains(code) {
                guard let loc = resp.header("Location") else {
                    throw ParserError.message("蓝奏页面跳转次数过多，请重新解析")
                }
                let next = absolutize(base: current, target: loc)
                guard let nextHost = URL(string: next)?.host, LanzouParser.isLanzouHost(nextHost) else {
                    throw ParserError.message("蓝奏分享链接无效")
                }
                current = next
                continue
            }
            if code == 429 {
                throw ParserError.message("蓝奏请求过于频繁，请稍后再试")
            }
            let body = resp.text
            if body.count > 2_000_000 {
                throw ParserError.message("蓝奏分享页面过大或异常")
            }
            if let challenge = lanzouChallengeCookie(body) {
                if challenged.contains(host) {
                    throw ParserError.message("蓝奏需要进一步验证，请在分享页完成验证后重试")
                }
                challenged.insert(host)
                setCookie(host: host, name: "acw_sc__v2", value: challenge)
                continue
            }
            if body.contains("文件已取消") || body.contains("不存在") {
                throw ParserError.message("蓝奏文件已取消分享或不存在")
            }
            if body.contains("请求过于频繁") || body.contains("稍后再试") {
                throw ParserError.message("蓝奏请求过于频繁，请稍后再试")
            }
            return body
        }
        throw ParserError.message("蓝奏页面跳转次数过多，请重新解析")
    }

    private func fetchPage(url: String, referer: String?, cookie: String?) async throws -> String {
        let host = URL(string: url)?.host ?? ""
        var headers = ["Referer": referer ?? url]
        let merged = mergedCookie(host: host, extra: cookie)
        if !merged.isEmpty { headers["Cookie"] = merged }
        let resp = try await HTTPClient.shared.send(url, method: "GET", headers: headers)
        if !(200..<300).contains(resp.status) {
            throw ParserError.message("蓝奏文件已取消分享或不存在")
        }
        return resp.text
    }

    private func unlockSharePage(shareUrl: String, pwd: String) async throws -> String? {
        var current = shareUrl
        for _ in 0..<4 {
            guard let u = URL(string: current), let scheme = u.scheme, let host = u.host else { return nil }
            let origin = "\(scheme)://\(host)"
            var headers = ["Referer": shareUrl, "Origin": origin]
            let cookie = cookieHeader(host: host)
            if !cookie.isEmpty { headers["Cookie"] = cookie }
            let resp = try await HTTPClient.shared.postFormNoRedirect(current, fields: [("pwd", pwd)], headers: headers)
            if (300..<400).contains(resp.status) {
                guard let loc = resp.header("Location") else { return nil }
                current = absolutize(base: current, target: loc)
                continue
            }
            let html = resp.text
            return isLockedSharePage(html) ? nil : html
        }
        return nil
    }

    private func httpGetText(url: String, referer: String?) async throws -> String {
        let host = URL(string: url)?.host ?? ""
        var headers: [String: String] = [:]
        if let referer = referer { headers["Referer"] = referer }
        let cookie = mergedCookie(host: host, extra: "down_ip=1")
        if !cookie.isEmpty { headers["Cookie"] = cookie }
        let resp = try await HTTPClient.shared.send(url, method: "GET", headers: headers)
        return resp.text
    }

    private func headRequest(url: String, shareOrigin: String) async throws -> HTTPResponse {
        let host = URL(string: url)?.host ?? ""
        var headers = ["Referer": "\(shareOrigin)/"]
        let cookie = mergedCookie(host: host, extra: "down_ip=1")
        if !cookie.isEmpty { headers["Cookie"] = cookie }
        return try await HTTPClient.shared.sendNoRedirect(url, method: "HEAD", headers: headers)
    }

    private func rangeProbe(url: String, shareOrigin: String) async throws -> (size: Int64, name: String?) {
        let host = URL(string: url)?.host ?? ""
        var headers = ["Referer": "\(shareOrigin)/", "Range": "bytes=0-8191"]
        let cookie = mergedCookie(host: host, extra: "down_ip=1")
        if !cookie.isEmpty { headers["Cookie"] = cookie }
        let resp = try await HTTPClient.shared.sendNoRedirect(url, method: "GET", headers: headers)
        let size = contentRangeTotal(resp) ?? 0
        let name = extractFilenameFromContentDisposition(resp.header("Content-Disposition"))
        return (size, name)
    }

    private func formPost(url: String, fields: [(String, String)], referer: String, origin: String, cookie: String?) async throws -> [String: Any] {
        let body = try await formPostRaw(url: url, fields: fields, referer: referer, origin: origin, cookie: cookie)
        guard let json = JSONUtil.object(body) else {
            if body.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
                throw ParserError.message("蓝奏返回了验证页面，请稍后重试或在分享页完成验证")
            }
            throw ParserError.message("蓝奏解析服务响应异常，请稍后重试")
        }
        return json
    }

    private func formPostRaw(url: String, fields: [(String, String)], referer: String, origin: String, cookie: String?) async throws -> String {
        func once(_ target: String) async throws -> HTTPResponse {
            let host = URL(string: target)?.host ?? ""
            var headers = ["Referer": referer, "Origin": origin, "X-Requested-With": "XMLHttpRequest"]
            let merged = mergedCookie(host: host, extra: cookie)
            if !merged.isEmpty { headers["Cookie"] = merged }
            return try await HTTPClient.shared.postFormNoRedirect(target, fields: fields, headers: headers)
        }
        var resp = try await once(url)
        if let alt = LanzouParser.ajaxFallbackUrl(url), [404, 405, 407].contains(resp.status) {
            resp = try await once(alt)
        }
        if resp.status == 429 {
            throw ParserError.message("蓝奏请求过于频繁，请稍后再试")
        }
        let body = resp.text
        if body.count > 4_000_000 {
            throw ParserError.message("蓝奏解析服务返回内容过大，请稍后重试")
        }
        if !(200..<300).contains(resp.status) {
            throw ParserError.message("蓝奏解析服务响应异常（HTTP \(resp.status)），请稍后重试")
        }
        return body
    }

    // MARK: - Cookie

    private func setCookie(host: String, name: String, value: String) {
        guard !host.isEmpty else { return }
        let props: [HTTPCookiePropertyKey: Any] = [
            .domain: host,
            .path: "/",
            .name: name,
            .value: value,
            .expires: Date().addingTimeInterval(6 * 3600),
        ]
        if let cookie = HTTPCookie(properties: props) {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    private func cookieHeader(host: String) -> String {
        guard let url = URL(string: "https://\(host)/") else { return "" }
        let lowerHost = host.lowercased()
        let cookies = (HTTPCookieStorage.shared.cookies(for: url) ?? []).filter { cookie in
            let d = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return !d.isEmpty && (d == lowerHost || lowerHost.hasSuffix("." + d))
        }
        return cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    private func mergedCookie(host: String, extra: String?) -> String {
        [cookieHeader(host: host), extra?.trimmedOrNil]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "; ")
    }

    // MARK: - 文本解析辅助

    private func contentRangeTotal(_ resp: HTTPResponse) -> Int64? {
        guard let cr = resp.header("Content-Range") else { return nil }
        guard let last = cr.split(separator: "/").last else { return nil }
        return Int64(last.trimmingCharacters(in: .whitespaces))
    }

    private func normalizeShareUrl(_ url: String) -> String {
        var u = url.trimmed
        if u.lowercased().hasPrefix("http://") {
            u = "https://" + u.dropFirst("http://".count)
        }
        if let hash = u.firstIndex(of: "#") {
            u = String(u[..<hash])
        }
        while u.hasSuffix("/") { u.removeLast() }
        return u
    }

    private static func isLanzouHost(_ host: String) -> Bool {
        let pattern = #"^(?:[a-z0-9-]+\.)*(?:lanzou[a-z]?|lan[zs]o[ux]|lanzn)\.(?:com|net|org|cn)$"#
        return host.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func ajaxFallbackUrl(_ url: String) -> String? {
        guard let range = url.range(of: #"/ajaxfiles?\.php"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return url.replacingCharacters(in: range, with: "/ajaxm.php")
    }

    private func resolveAjaxUrl(html: String, origin: String, fileId: String, withPwd: Bool) -> String {
        let candidate = jsVar(html, "domain1").flatMap { $0.contains("/ajax") ? $0 : nil }
            ?? jsVar(html, "domain2").flatMap { $0.contains("/ajax") ? $0 : nil }
            ?? rxFirst(#"https?://[^'"\s]+/(?:ajaxm|ajaxfiles?)\.php\?file=\d+"#, in: html)
            ?? findAjaxPath(html).map { absolutize(base: origin, target: $0) }
        if let candidate = candidate, !candidate.isEmpty { return candidate }
        return "\(origin)/ajaxm.php?file=\(fileId)"
    }

    private func findAjaxPath(_ html: String) -> String? {
        rxFirst(#"(/ajax(?:m|files?)\.php(?:\?file=\d+\b)?)"#, in: html)
    }

    private func iframeSrc(_ html: String, origin: String) -> String? {
        rxFirst(#"<iframe[^>]+src=["']([^"']+)["']"#, in: html).map { absolutize(base: origin, target: $0) }
    }

    private func absolutize(base: String, target: String) -> String {
        if target.hasPrefix("http://") || target.hasPrefix("https://") { return target }
        guard let u = URL(string: base), let scheme = u.scheme, let host = u.host else { return target }
        let root = "\(scheme)://\(host)"
        if target.hasPrefix("//") { return "\(scheme):\(target)" }
        if target.hasPrefix("/") { return root + target }
        return "\(root)/\(target)"
    }

    private func inputValue(_ html: String, _ name: String) -> String? {
        let esc = NSRegularExpression.escapedPattern(for: name)
        return rxFirst("<input[^>]*name=[\"']\(esc)[\"'][^>]*value=[\"']([^\"']*)[\"']", in: html)
            ?? rxFirst("<input[^>]*value=[\"']([^\"']*)[\"'][^>]*name=[\"']\(esc)[\"']", in: html)
    }

    private func jsVar(_ html: String, _ name: String) -> String? {
        let esc = NSRegularExpression.escapedPattern(for: name)
        return rxFirst("(?:(?:var|let|const)\\s+)?\(esc)\\s*=\\s*['\"]([^'\"]*)['\"]", in: html)
    }

    private func jsVarValue(_ html: String, _ name: String) -> String? {
        let esc = NSRegularExpression.escapedPattern(for: name)
        let pattern = "var\\s+\(esc)\\s*=\\s*(?:'([^']*)'|\"([^\"]*)\"|([^;\\s]+))\\s*;"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = html as NSString
        var result: String? = nil
        for match in regex.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length)) {
            for group in 1..<min(4, match.numberOfRanges) {
                let range = match.range(at: group)
                if range.location != NSNotFound {
                    let value = ns.substring(with: range)
                    if !value.isEmpty {
                        result = value
                        break
                    }
                }
            }
        }
        return result
    }

    private func jsParam(_ html: String, _ key: String) -> String? {
        let esc = NSRegularExpression.escapedPattern(for: key)
        let pattern = "['\"]\(esc)['\"]\\s*:\\s*(?:'([^']*)'|\"([^\"]*)\"|([^,}\\s]+))"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = html as NSString
        var quoted: String? = nil
        for match in regex.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length)) {
            for group in 1..<min(4, match.numberOfRanges) {
                let range = match.range(at: group)
                if range.location != NSNotFound, range.length > 0 {
                    quoted = ns.substring(with: range)
                    break
                }
            }
        }
        if let quoted = quoted {
            let bare = quoted.trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
            if !bare.isEmpty && !bare.allSatisfy({ $0.isNumber }) {
                return jsVarValue(html, bare) ?? jsVar(html, bare) ?? bare
            }
            return bare
        }
        return jsVar(html, key)
    }

    private func dataObject(_ html: String) -> [String: String]? {
        let bodies = rxAll(#"data[:\s]+(\{[^}]+\})"#, in: html)
        guard let body = bodies.max(by: { $0.count < $1.count }) else { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"['"]([^'"]+)['"]\s*:\s*('?[^' },]*)"#, options: []) else { return nil }
        let ns = body as NSString
        var out: [String: String] = [:]
        for match in regex.matches(in: body, options: [], range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: match.range(at: 1))
            if key.isEmpty { continue }
            let raw = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
            let value: String
            if raw.isEmpty {
                value = ""
            } else if raw.contains("'") || raw.contains("\"") {
                value = raw.trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
            } else if raw.allSatisfy({ $0.isNumber }) {
                value = raw
            } else {
                value = jsVarValue(html, raw) ?? jsVar(html, raw) ?? raw
            }
            out[key] = value
        }
        return out.isEmpty ? nil : out
    }

    private func stripNotes(_ html: String) -> String {
        var text = html
        if let regex = try? NSRegularExpression(pattern: "<!--.*?-->", options: [.dotMatchesLineSeparators]) {
            let ns = text as NSString
            text = regex.stringByReplacingMatches(in: text, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "\n")
        }
        if let regex = try? NSRegularExpression(pattern: "/\\*.*?\\*/", options: [.dotMatchesLineSeparators]) {
            let ns = text as NSString
            text = regex.stringByReplacingMatches(in: text, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "\n")
        }
        var out = ""
        out.reserveCapacity(text.count)
        var quote: Character = "\0"
        var escaped = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if quote != "\0" {
                out.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == quote || ch == "\n" {
                    quote = "\0"
                }
                i += 1
                continue
            }
            if ch == "'" || ch == "\"" {
                quote = ch
                out.append(ch)
                i += 1
                continue
            }
            if ch == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                while i < chars.count && chars[i] != "\n" { i += 1 }
                continue
            }
            out.append(ch)
            i += 1
        }
        return out
    }

    private func parseSubFolders(_ html: String) -> [ShareFile] {
        let pattern = #"(?i)(?:folderlink|mbxfolder).+?href="/([^"]+)"[^>]*>\s*(.+?)<"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let ns = html as NSString
        var seen = Set<String>()
        var out: [ShareFile] = []
        for match in regex.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length)) {
            var fid = ns.substring(with: match.range(at: 1)).trimmed
            if fid.hasPrefix("/") { fid.removeFirst() }
            let name = ns.substring(with: match.range(at: 2)).trimmed
            if fid.isEmpty || seen.contains(fid) { continue }
            seen.insert(fid)
            out.append(ShareFile(fid: fid, fname: name.isEmpty ? fid : name, fsize: 0, isdir: true))
        }
        return out
    }

    private func folderParamsOf(_ html: String, fallbackFid: String) -> LanzouFolderParams? {
        let lx = jsParam(html, "lx") ?? "2"
        let fid = jsParam(html, "fid") ?? fallbackFid
        guard let t = jsParam(html, "t"), let k = jsParam(html, "k"), !fid.isEmpty, !t.isEmpty, !k.isEmpty else { return nil }
        return LanzouFolderParams(lx: lx, fid: fid, t: t, k: k)
    }

    private func extractTitle(_ html: String) -> String {
        let candidates: [String?] = [
            rxFirst(#"<div[^>]+class=["']b["'][^>]*>([^<]+)<"#, in: html),
            rxFirst(#"<div[^>]+style=["'][^"']*font-size:\s*30px[^"']*["'][^>]*>([^<]+)<"#, in: html),
            rxFirst(#"<div[^>]+class=["']md["'][^>]*>([^<]+)<"#, in: html),
            rxFirst(#"id=["']filenajax["'][^>]*>([^<]+)<"#, in: html),
            rxFirst(#"class=["']filethetext["'][^>]*>([^<]+)<"#, in: html),
            rxFirst(#"class=["']n["']>([^<]+)<"#, in: html, options: []),
            rxFirst(#"var\s+filename\s*=\s*['"]([^'"]+)['"]"#, in: html, options: []),
            rxFirst(#"<title>([^<]*)</title>"#, in: html)?.replacingOccurrences(of: " - 蓝奏云", with: "").replacingOccurrences(of: "蓝奏云", with: ""),
        ]
        for raw in candidates {
            guard let raw = raw else { continue }
            let clean = decodeBasicHtmlEntities(raw).trimmed
            if !isGenericLanzouName(clean) { return clean }
        }
        return ""
    }

    private func pickBestLanzouFileName(_ candidates: String?...) -> String {
        let cleaned = candidates.compactMap { raw -> String? in
            guard let raw = raw else { return nil }
            let value = decodeBasicHtmlEntities(raw).trimmed
            return value.isEmpty ? nil : value
        }
        if let best = cleaned.first(where: { !isGenericLanzouName($0) && $0.contains(".") }) { return best }
        if let best = cleaned.first(where: { !isGenericLanzouName($0) }) { return best }
        return cleaned.first ?? ""
    }

    private func isGenericLanzouName(_ name: String) -> Bool {
        let t = name.trimmed
        if t.isEmpty { return true }
        let lower = t.lowercased()
        let stem = lower.split(separator: ".").first.map(String.init) ?? lower
        if t.contains("密码") || t.contains("提取码") { return true }
        let generic: Set<String> = ["文件", "文件下载", "蓝奏云", "蓝奏分享", "蓝奏云分享", "file", "download", "0", "1", "null", "undefined"]
        return generic.contains(lower) || ["文件", "文件下载", "file"].contains(stem)
    }

    private func decodeBasicHtmlEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private func extractFilenameFromContentDisposition(_ header: String?) -> String? {
        guard let header = header, !header.isEmpty else { return nil }
        if let encoded = rxFirst(#"filename\*\s*=\s*(?:UTF-8|utf-8)?''([^;]+)"#, in: header) {
            let cleaned = encoded.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if let decoded = cleaned.removingPercentEncoding?.trimmed, !decoded.isEmpty, !isGenericLanzouName(decoded) {
                return decoded
            }
        }
        if let quoted = rxFirst(#"filename\s*=\s*"([^"]+)""#, in: header) {
            let clean = quoted.trimmed
            let decoded = (clean.removingPercentEncoding ?? clean).trimmed
            if !decoded.isEmpty, !isGenericLanzouName(decoded) { return decoded }
        }
        if let bare = rxFirst(#"filename\s*=\s*([^;\s]+)"#, in: header) {
            let clean = bare.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            let decoded = (clean.removingPercentEncoding ?? clean).trimmed
            if !decoded.isEmpty, !isGenericLanzouName(decoded) { return decoded }
        }
        return nil
    }

    private func extractFilenameFromUrl(_ url: String) -> String? {
        guard let fn = rxFirst(#"[?&]fn=([^&#]+)"#, in: url) else { return nil }
        guard let decoded = fn.removingPercentEncoding?.trimmed, !decoded.isEmpty, !isGenericLanzouName(decoded) else { return nil }
        return decoded
    }

    private func lanzouChallengeCookie(_ source: String) -> String? {
        guard let arg1 = rxFirst(#"\barg1\s*=\s*'([0-9A-Fa-f]{40})'"#, in: source) else { return nil }
        return acwScV2(arg1)
    }

    private func acwScV2(_ arg1: String) -> String {
        let pos = [15, 35, 29, 24, 33, 16, 1, 38, 10, 9, 19, 31, 40, 27, 22, 23, 25, 13, 6, 11,
                   39, 18, 20, 8, 14, 21, 32, 26, 2, 30, 7, 4, 17, 5, 3, 28, 34, 37, 12, 36]
        let mask = "3000176000856006061501533003690027800375"
        let chars = Array(arg1)
        var q = [Character](repeating: "0", count: pos.count)
        for (x, ch) in chars.enumerated() {
            for (z, p) in pos.enumerated() where p == x + 1 {
                q[z] = ch
            }
        }
        let u = String(q)
        let uChars = Array(u)
        let mChars = Array(mask)
        var out = ""
        var i = 0
        while i + 2 <= uChars.count && i + 2 <= mChars.count {
            let a = Int(String(uChars[i..<(i + 2)]), radix: 16) ?? 0
            let b = Int(String(mChars[i..<(i + 2)]), radix: 16) ?? 0
            out += String(format: "%02x", a ^ b)
            i += 2
        }
        return out
    }

    private func parseDisplaySize(_ text: String) -> Int64 {
        let t = text.trimmed
        if t.isEmpty { return 0 }
        guard let match = rxMatch(#"([\d.]+)\s*([KMGT]?)"#, in: t) else { return 0 }
        guard let value = Double(match.0) else { return 0 }
        let factor: Double
        switch match.1.uppercased() {
        case "K": factor = 1024
        case "M": factor = 1024 * 1024
        case "G": factor = 1024 * 1024 * 1024
        case "T": factor = 1024 * 1024 * 1024 * 1024
        default: factor = 1
        }
        return Int64(value * factor)
    }

    private func firstNonBlank(_ values: String...) -> String {
        for value in values where !value.trimmed.isEmpty {
            return value.trimmed
        }
        return ""
    }

    private func jsonInt(_ json: [String: Any], _ key: String) -> Int {
        if let n = json[key] as? NSNumber { return n.intValue }
        if let s = json[key] as? String { return Int(s) ?? 0 }
        return 0
    }

    // MARK: - 正则工具

    private func rxFirst(_ pattern: String, in text: String, group: Int = 1, options: NSRegularExpression.Options = [.caseInsensitive]) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)), group < match.numberOfRanges else { return nil }
        let range = match.range(at: group)
        guard range.location != NSNotFound else { return nil }
        return ns.substring(with: range)
    }

    private func rxAll(_ pattern: String, in text: String, group: Int = 1, options: NSRegularExpression.Options = [.caseInsensitive]) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let ns = text as NSString
        var out: [String] = []
        for match in regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) {
            if group < match.numberOfRanges {
                let range = match.range(at: group)
                if range.location != NSNotFound {
                    out.append(ns.substring(with: range))
                }
            }
        }
        return out
    }

    private func rxMatch(_ pattern: String, in text: String) -> (String, String)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)), match.numberOfRanges >= 3 else { return nil }
        let r1 = match.range(at: 1)
        let r2 = match.range(at: 2)
        guard r1.location != NSNotFound, r2.location != NSNotFound else { return nil }
        return (ns.substring(with: r1), ns.substring(with: r2))
    }
}
