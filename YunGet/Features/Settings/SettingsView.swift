import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var settings = SettingsStore.shared
    @ObservedObject private var accounts = AccountStore.shared
    @ObservedObject private var logs = LogStore.shared

    @State private var showConnections = false
    @State private var showConcurrent = false
    @State private var showTheme = false
    @State private var showLog = false
    @State private var showImporter = false
    @State private var toast: String?
    @State private var alertMessage: String?

    var body: some View {
        let c = ThemeColors(scheme: scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("设置")
                    .pageTitleStyle(c)
                    .padding(.top, 28)

                sectionTitle(c, "下载")
                VStack(spacing: 0) {
                    row(c, icon: "slider.horizontal.3", title: "下载线程数", subtitle: "当前 \(settings.connections) 线程（分片并发）") {
                        showConnections = true
                    }
                    divider(c)
                    row(c, icon: "square.stack.3d.up", title: "同时下载任务数", subtitle: "当前最多 \(settings.maxConcurrentTasks) 个任务同时下载") {
                        showConcurrent = true
                    }
                    divider(c)
                    toggleRow(c, icon: "doc.text.magnifyingglass", title: "显示设置说明", subtitle: "在设置项下方显示辅助解释", isOn: $settings.showDescriptions)
                    divider(c)
                    toggleRow(c, icon: "doc.on.clipboard", title: "剪贴板监听", subtitle: "复制分享链接后自动填入解析页（需手动粘贴授权）", isOn: $settings.clipboardWatch)
                }
                .cardStyle(c)
                .padding(.top, 10)

                sectionTitle(c, "外观")
                VStack(spacing: 0) {
                    row(c, icon: "circle.lefthalf.filled", title: "主题模式", subtitle: settings.themeMode.label) {
                        showTheme = true
                    }
                }
                .cardStyle(c)
                .padding(.top, 10)

                sectionTitle(c, "通用")
                VStack(spacing: 0) {
                    row(c, icon: "doc.text", title: "导出日志", subtitle: "导出崩溃日志与应用信息，便于排查问题") {
                        showLog = true
                    }
                    divider(c)
                    row(c, icon: "trash", title: "清空已完成任务", subtitle: "已完成 \(DownloadManager.shared.completedCount) 个任务") {
                        DownloadManager.shared.clearCompleted()
                        showToast("已清空已完成任务")
                    }
                }
                .cardStyle(c)
                .padding(.top, 10)

                sectionTitle(c, "网盘认证")
                VStack(spacing: 0) {
                    row(c, icon: "square.and.arrow.up", title: "导出网盘认证", subtitle: "打包已登录的网盘认证信息为 JSON 文件（下载目录）") {
                        exportAccounts()
                    }
                    divider(c)
                    row(c, icon: "square.and.arrow.down", title: "导入网盘认证", subtitle: "从 JSON 文件恢复网盘认证信息") {
                        showImporter = true
                    }
                }
                .cardStyle(c)
                .padding(.top, 10)

                sectionTitle(c, "关于")
                VStack(spacing: 0) {
                    row(c, icon: "info.circle", title: "版本", subtitle: "云取 YunGet \(appVersion)（Build \(buildNumber)）", showChevron: false) {}
                    divider(c)
                    row(c, icon: "doc.badge.gearshape", title: "开源协议", subtitle: "GNU AGPL-3.0", showChevron: false) {}
                    divider(c)
                    row(c, icon: "globe", title: "项目主页", subtitle: "github.com/jiayuxuan123/YunGet", showChevron: false) {}
                }
                .cardStyle(c)
                .padding(.top, 10)

                Text("本应用为 YunGet（云取）iOS 移植版，基于上游开源项目（AGPL-3.0）重写。所有解析与下载均在本机完成，不经过任何中转服务器。")
                    .font(.system(size: 12))
                    .foregroundStyle(c.onSurfaceVariant)
                    .padding(.top, 16)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .background(c.background.ignoresSafeArea())
        .sheet(isPresented: $showConnections) { connectionsSheet(c) }
        .sheet(isPresented: $showConcurrent) { concurrentSheet(c) }
        .sheet(isPresented: $showTheme) { themeSheet(c) }
        .sheet(isPresented: $showLog) { logSheet(c) }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            handleImport(result)
        }
        .overlay(alignment: .bottom) {
            if let toast = toast {
                ToastView(text: toast, colors: c)
                    .padding(.bottom, 96)
            }
        }
        .alert("提示", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("好", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.8.13"
    }

    private var buildNumber: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "123"
    }

    // MARK: - 行组件

    private func sectionTitle(_ c: ThemeColors, _ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(c.onSurfaceVariant)
            .padding(.top, 22)
            .padding(.horizontal, 4)
    }

    private func divider(_ c: ThemeColors) -> some View {
        Divider()
            .overlay(c.outlineVariant.opacity(0.5))
            .padding(.leading, 64)
    }

    private func row(_ c: ThemeColors, icon: String, title: String, subtitle: String?, showChevron: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(c.onSurfaceVariant)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(c.onSurface)
                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(c.onSurfaceVariant)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(c.onSurfaceVariant.opacity(0.8))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(showChevron)
    }

    private func toggleRow(_ c: ThemeColors, icon: String, title: String, subtitle: String?, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(c.onSurfaceVariant)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(c.onSurface)
                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(c.onSurfaceVariant)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(c.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - 弹窗

    private func connectionsSheet(_ c: ThemeColors) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("下载线程数")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(c.onSurface)
            Text("当前 \(settings.connections) 线程（分片并发）")
                .font(.system(size: 14))
                .foregroundStyle(c.onSurfaceVariant)
            Slider(
                value: Binding(
                    get: { Double(settings.connections) },
                    set: { settings.connections = Int($0.rounded()) }
                ),
                in: 1...64,
                step: 1
            )
            .tint(c.primary)
            HStack {
                Text("1")
                    .font(.system(size: 12))
                    .foregroundStyle(c.onSurfaceVariant)
                Spacer()
                Text("\(settings.connections)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(c.primary)
                Spacer()
                Text("64")
                    .font(.system(size: 12))
                    .foregroundStyle(c.onSurfaceVariant)
            }
            Text("并发越高不一定越快：网盘服务端可能限流，建议 8–32 之间调整。新任务生效，已开始的任务保持原线程数。")
                .font(.system(size: 12))
                .foregroundStyle(c.onSurfaceVariant)
            Spacer()
            Button("完成") { showConnections = false }
                .buttonStyle(PrimaryButtonStyle(colors: c))
        }
        .padding(22)
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
        .background(c.surfaceContainerLowest)
    }

    private func concurrentSheet(_ c: ThemeColors) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("同时下载任务数")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(c.onSurface)
            Text("当前最多 \(settings.maxConcurrentTasks) 个任务同时下载")
                .font(.system(size: 14))
                .foregroundStyle(c.onSurfaceVariant)
            HStack(spacing: 14) {
                ForEach(1...8, id: \.self) { n in
                    Button {
                        settings.maxConcurrentTasks = n
                    } label: {
                        Text("\(n)")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(settings.maxConcurrentTasks == n ? c.onPrimary : c.onSurface)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(settings.maxConcurrentTasks == n ? c.primary : c.surfaceContainerHigh)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("超出上限的任务会排队，等前面的任务完成后自动开始。")
                .font(.system(size: 12))
                .foregroundStyle(c.onSurfaceVariant)
            Spacer()
            Button("完成") { showConcurrent = false }
                .buttonStyle(PrimaryButtonStyle(colors: c))
        }
        .padding(22)
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.visible)
        .background(c.surfaceContainerLowest)
    }

    private func themeSheet(_ c: ThemeColors) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("主题模式")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(c.onSurface)
            ForEach(ThemeMode.allCases) { mode in
                Button {
                    settings.themeMode = mode
                    showTheme = false
                } label: {
                    HStack {
                        Text(mode.label)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(c.onSurface)
                        Spacer()
                        if settings.themeMode == mode {
                            Image(systemName: "checkmark")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(c.primary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(c.surfaceContainerHigh)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(22)
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.visible)
        .background(c.surfaceContainerLowest)
    }

    private func logSheet(_ c: ThemeColors) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("运行日志")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(c.onSurface)
                Spacer()
                Button("关闭") { showLog = false }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(c.primary)
            }
            ScrollView {
                Text(logs.exportText().isEmpty ? "暂无日志" : logs.exportText())
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(c.onSurface)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(c.surfaceContainerHigh)
            )
            HStack(spacing: 12) {
                Button {
                    UIPasteboard.general.string = logs.exportText()
                    showToast("日志已复制")
                } label: {
                    Text("复制日志")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(c.onSurface)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Capsule().fill(c.surfaceContainerHigh))
                }
                .buttonStyle(.plain)
                Button {
                    exportLog()
                } label: {
                    Text("导出到文件")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(c.onPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Capsule().fill(c.primary))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(22)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .background(c.surfaceContainerLowest)
    }

    // MARK: - 导出导入

    private func exportLog() {
        let text = logs.exportText()
        let url = YunGetPaths.documentsDirectory.appendingPathComponent("yunget-log.txt")
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            showLog = false
            showToast("已导出到「文件」App 的 云取/yunget-log.txt")
        } catch {
            alertMessage = "导出日志失败：\(error.localizedDescription)"
        }
    }

    private func exportAccounts() {
        guard let data = accounts.exportBackupData() else {
            showToast("没有可导出的网盘认证")
            return
        }
        let url = YunGetPaths.documentsDirectory.appendingPathComponent("yunget-accounts.json")
        do {
            try data.write(to: url, options: .atomic)
            LogStore.shared.log("已导出网盘认证（\(accounts.accounts.count) 个平台）", tag: "account")
            showToast("已导出到「文件」App 的 云取/yunget-accounts.json")
        } catch {
            alertMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let count = try accounts.importBackupData(data)
                showToast(count > 0 ? "已导入 \(count) 个平台的网盘认证" : "文件里没有可导入的认证信息")
            } catch {
                alertMessage = "导入失败：\(error.localizedDescription)"
            }
        case .failure(let error):
            alertMessage = "导入失败：\(error.localizedDescription)"
        }
    }

    private func showToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation(.easeIn(duration: 0.2)) {
                if toast == text { toast = nil }
            }
        }
    }
}
