import SwiftUI
import WebKit

struct DrivesView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var accounts = AccountStore.shared
    @State private var loginPlatform: SharePlatform?

    var body: some View {
        let c = ThemeColors(scheme: scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("网盘")
                    .pageTitleStyle(c)
                    .padding(.top, 28)

                Text("登录网盘账号后可浏览网盘文件、转存与下载")
                    .font(.system(size: 14))
                    .foregroundStyle(c.onSurfaceVariant)
                    .padding(.top, 12)

                VStack(spacing: 0) {
                    ForEach(SharePlatform.loginPlatforms.indices, id: \.self) { index in
                        let platform = SharePlatform.loginPlatforms[index]
                        platformRow(c, platform)
                        if index < SharePlatform.loginPlatforms.count - 1 {
                            Divider()
                                .overlay(c.outlineVariant.opacity(0.5))
                                .padding(.leading, 68)
                        }
                    }
                }
                .cardStyle(c)
                .padding(.top, 18)

                Text("登录状态仅保存在本机（Keychain 加密），不会上传到任何服务器。登录后 Cookie 会自动用于解析与取直链。")
                    .font(.system(size: 12))
                    .foregroundStyle(c.onSurfaceVariant)
                    .padding(.top, 12)
                    .padding(.horizontal, 4)

                Text("提示：夸克、UC、百度等网盘首次使用需要在下方网页登录中完成账号登录（部分平台还需扫码），登录成功后点右上角「完成」即可保存登录态。")
                    .font(.system(size: 12))
                    .foregroundStyle(c.onSurfaceVariant)
                    .padding(.top, 8)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .background(c.background.ignoresSafeArea())
        .sheet(item: $loginPlatform) { platform in
            WebLoginView(platform: platform)
        }
    }

    private func platformRow(_ c: ThemeColors, _ platform: SharePlatform) -> some View {
        let loggedIn = accounts.isLoggedIn(platform)
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(c.primaryContainer)
                    .frame(width: 40, height: 40)
                Image(systemName: platform.symbol)
                    .font(.system(size: 17))
                    .foregroundStyle(c.onPrimaryContainer)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(platform.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(c.onSurface)
                Text(loggedIn ? "已登录\(accounts.account(for: platform)?.nickname.map { " · \($0)" } ?? "")" : "未登录")
                    .font(.system(size: 12))
                    .foregroundStyle(loggedIn ? c.primary : c.onSurfaceVariant)
            }
            Spacer(minLength: 6)
            if loggedIn {
                Button {
                    accounts.remove(platform)
                } label: {
                    Text("退出")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(c.onSurfaceVariant)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(c.surfaceContainerHigh))
                }
                .buttonStyle(.plain)
            }
            Button {
                loginPlatform = platform
            } label: {
                Text(loggedIn ? "重新登录" : "登录")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(c.onPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(c.primary))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

// MARK: - 应用内网页登录

struct WebLoginView: View {
    let platform: SharePlatform

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var accounts = AccountStore.shared

    @State private var progress: Double = 0
    @State private var capturing = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                WebView(urlString: platform.loginURL ?? "about:blank", progress: $progress)
                if progress > 0 && progress < 1 {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                }
            }
            .navigationTitle("\(platform.displayName) 登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(capturing ? "读取中…" : "完成") { captureCookies() }
                        .disabled(capturing)
                }
            }
            .alert("提示", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("好", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func captureCookies() {
        capturing = true
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
            let domain = (platform.cookieDomain ?? "").lowercased()
            let matched = cookies.filter { cookie in
                let d = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return !domain.isEmpty && (d == domain || d.hasSuffix("." + domain) || domain.hasSuffix("." + d))
            }
            let header = matched.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            DispatchQueue.main.async {
                capturing = false
                if header.isEmpty {
                    errorMessage = "还没有读取到 \(platform.displayName) 的登录 Cookie，请确认已经登录成功后再点「完成」。"
                } else {
                    accounts.setCookie(header, for: platform)
                    for cookie in matched {
                        HTTPCookieStorage.shared.setCookie(cookie)
                    }
                    LogStore.shared.log("已保存 \(platform.displayName) 登录态（\(matched.count) 个 Cookie）", tag: "account")
                    dismiss()
                }
            }
        }
    }
}

struct WebView: UIViewRepresentable {
    let urlString: String
    @Binding var progress: Double

    func makeCoordinator() -> Coordinator {
        Coordinator(progress: $progress)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        var progress: Binding<Double>

        init(progress: Binding<Double>) {
            self.progress = progress
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            progress.wrappedValue = 0.15
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            progress.wrappedValue = 1.0
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            progress.wrappedValue = 1.0
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            progress.wrappedValue = 1.0
        }
    }
}
