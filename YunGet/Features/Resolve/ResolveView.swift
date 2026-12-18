import SwiftUI
import Combine
import UIKit

struct FolderLevel: Identifiable {
    let id = UUID()
    var fid: String
    var title: String
    var files: [ShareFile]
}

struct LinkSheetData: Identifiable {
    let id = UUID()
    var link: DownloadLink
    var file: ShareFile
    var platform: SharePlatform
}

struct ResolveView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var settings = SettingsStore.shared
    @ObservedObject private var bus = DeepLinkBus.shared
    @FocusState private var linkFocused: Bool

    @State private var input = ""
    @State private var pwd = ""
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var resolved: ResolvedShare?
    @State private var levels: [FolderLevel] = []
    @State private var folderLoading = false
    @State private var linkLoadingFileId: String?
    @State private var sheet: LinkSheetData?
    @State private var didAddDownload = false
    @State private var toast: String?

    private var canParse: Bool {
        !input.trimmed.isEmpty
    }

    private var currentFiles: [ShareFile] {
        if let last = levels.last { return last.files }
        return resolved?.files ?? []
    }

    var body: some View {
        let c = ThemeColors(scheme: scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("解析")
                    .pageTitleStyle(c)
                    .padding(.top, 28)

                Text("粘贴分享链接，一键解析分享内容")
                    .font(.system(size: 14))
                    .foregroundStyle(c.onSurfaceVariant)
                    .padding(.top, 12)

                inputCard(c)
                    .padding(.top, 18)

                pwdField(c)
                    .padding(.top, 12)

                Button {
                    runParse()
                } label: {
                    if loading {
                        ProgressView()
                            .tint(c.onPrimary)
                    } else {
                        Text("开始解析")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(colors: c, enabled: canParse && !loading))
                .disabled(!canParse || loading)
                .padding(.top, 16)

                if let errorMessage = errorMessage {
                    errorBanner(c, errorMessage)
                        .padding(.top, 16)
                }

                if let resolved = resolved {
                    resultSection(c, resolved)
                        .padding(.top, 24)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .background(c.background.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .sheet(item: $sheet, onDismiss: {
            if didAddDownload {
                didAddDownload = false
                showToast("已加入下载列表")
            }
        }) { data in
            LinkSheetView(data: data, onStart: { item in
                DownloadManager.shared.addDownload(
                    url: item.link.url,
                    fileName: item.link.filename,
                    headers: item.link.headers,
                    totalBytes: item.link.size,
                    platform: item.platform
                )
                didAddDownload = true
            })
        }
        .overlay(alignment: .bottom) {
            if let toast = toast {
                ToastView(text: toast, colors: c)
                    .padding(.bottom, 96)
            }
        }
        .onReceive(bus.$pendingText) { text in
            guard let text = text?.trimmedOrNil else { return }
            input = text
            bus.pendingText = nil
            if settings.autoResolveOnPaste {
                runParse()
            }
        }
    }

    // MARK: - 输入区

    private func inputCard(_ c: ThemeColors) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "link")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(c.onSurface)
                .padding(.top, 2)
            ZStack(alignment: .topLeading) {
                if input.isEmpty {
                    Text("例如：https://pan.quark.cn/s/xxxx")
                        .font(.system(size: 15))
                        .foregroundStyle(c.onSurfaceVariant)
                        .padding(.top, 1)
                }
                TextField("", text: $input, axis: .vertical)
                    .lineLimit(2...5)
                    .font(.system(size: 15))
                    .foregroundStyle(c.onSurface)
                    .focused($linkFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
            }
            if !input.isEmpty {
                Button {
                    input = ""
                    errorMessage = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(c.onSurfaceVariant)
                }
                .buttonStyle(.plain)
                .padding(.top, 1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(minHeight: 104, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(c.outline.opacity(0.55), lineWidth: 1)
        )
    }

    private func pwdField(_ c: ThemeColors) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "key")
                .font(.system(size: 16))
                .foregroundStyle(c.onSurfaceVariant)
            TextField("提取码（可选）", text: $pwd)
                .font(.system(size: 15))
                .foregroundStyle(c.onSurface)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(c.outline.opacity(0.55), lineWidth: 1)
        )
    }

    private func errorBanner(_ c: ThemeColors, _ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(c.error)
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(c.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(c.errorContainer.opacity(0.7))
        )
    }

    // MARK: - 结果区

    @ViewBuilder
    private func resultSection(_ c: ThemeColors, _ resolved: ResolvedShare) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if !levels.isEmpty {
                    Button {
                        levels.removeLast()
                    } label: {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(c.onSurface)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(c.surfaceContainerHigh))
                    }
                    .buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(levels.last?.title ?? resolved.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(c.onSurface)
                        .lineLimit(1)
                    Text("共 \(currentFiles.count) 项 · \(resolved.platform.displayName)")
                        .font(.system(size: 12))
                        .foregroundStyle(c.onSurfaceVariant)
                }
                Spacer()
            }

            if !levels.isEmpty || resolved.isSingleFile == false {
                Text(breadcrumb(resolved))
                    .font(.system(size: 12))
                    .foregroundStyle(c.onSurfaceVariant)
                    .lineLimit(1)
            }

            if folderLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在读取目录…")
                        .font(.system(size: 13))
                        .foregroundStyle(c.onSurfaceVariant)
                }
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
            } else if currentFiles.isEmpty {
                Text("这个目录里没有文件")
                    .font(.system(size: 14))
                    .foregroundStyle(c.onSurfaceVariant)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 0) {
                    ForEach(currentFiles.indices, id: \.self) { index in
                        let file = currentFiles[index]
                        fileRow(c, file, resolved)
                        if index < currentFiles.count - 1 {
                            Divider()
                                .overlay(c.outlineVariant.opacity(0.5))
                                .padding(.leading, 64)
                        }
                    }
                }
                .cardStyle(c)
            }
        }
    }

    private func breadcrumb(_ resolved: ResolvedShare) -> String {
        var parts: [String] = [resolved.platform.shortName]
        parts.append(resolved.title)
        parts.append(contentsOf: levels.map { $0.title })
        return parts.joined(separator: "  ›  ")
    }

    private func fileRow(_ c: ThemeColors, _ file: ShareFile, _ resolved: ResolvedShare) -> some View {
        Button {
            open(file, resolved)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(file.isdir ? c.primaryContainer : c.surfaceContainerHigh)
                        .frame(width: 40, height: 40)
                    Image(systemName: file.isdir ? "folder.fill" : iconFor(file.fname))
                        .font(.system(size: 17))
                        .foregroundStyle(file.isdir ? c.onPrimaryContainer : c.onSurfaceVariant)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(file.fname)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(c.onSurface)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(file.isdir ? "文件夹" : Fmt.bytes(file.fsize))
                        .font(.system(size: 12))
                        .foregroundStyle(c.onSurfaceVariant)
                }
                Spacer(minLength: 8)
                if linkLoadingFileId == file.fid {
                    ProgressView()
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: file.isdir ? "chevron.right" : "arrow.down.circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(file.isdir ? c.onSurfaceVariant : c.primary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(linkLoadingFileId != nil || folderLoading)
    }

    private func iconFor(_ name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "apk", "exe", "msi", "dmg", "ipa", "deb": return "shippingbox.fill"
        case "zip", "rar", "7z", "tar", "gz": return "doc.zipper"
        case "mp4", "mkv", "avi", "mov", "flv", "ts", "webm": return "play.rectangle.fill"
        case "mp3", "flac", "wav", "aac", "m4a": return "music.note"
        case "jpg", "jpeg", "png", "gif", "webp", "bmp", "heic": return "photo.fill"
        case "pdf": return "doc.richtext.fill"
        case "txt", "md", "json", "xml", "log": return "doc.text.fill"
        default: return "doc.fill"
        }
    }

    // MARK: - 逻辑

    private func runParse() {
        let text = input.trimmed
        guard !text.isEmpty, !loading else { return }
        linkFocused = false
        errorMessage = nil
        resolved = nil
        levels = []
        folderLoading = false
        linkLoadingFileId = nil
        loading = true

        let pwdInput = pwd.trimmedOrNil
        Task {
            do {
                if let share = ShareLinkParser.parse(text) {
                    let result = try await ParserRegistry.shared.resolve(share: share, pwd: pwdInput)
                    await MainActor.run {
                        resolved = result
                        levels = []
                        loading = false
                        if result.isSingleFile, let file = result.files.first {
                            requestLink(file, result)
                        }
                    }
                } else if let url = ShareLinkParser.directURL(from: text) {
                    let link = try await DirectParser.probe(url: url)
                    await MainActor.run {
                        loading = false
                        let file = ShareFile(fid: url.absoluteString, fname: link.filename, fsize: link.size, isdir: false)
                        let share = ParsedShare(shareId: url.absoluteString, pwd: nil, platform: .direct, initialDir: nil)
                        resolved = ResolvedShare(platform: .direct, share: share, title: link.filename, files: [file], isSingleFile: true)
                        sheet = LinkSheetData(link: link, file: file, platform: .direct)
                    }
                } else {
                    throw ParserError.message("无法识别这个链接，请检查是否为受支持的网盘分享链接或直链")
                }
            } catch {
                await MainActor.run {
                    loading = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func open(_ file: ShareFile, _ resolved: ResolvedShare) {
        if file.isdir {
            guard !folderLoading else { return }
            folderLoading = true
            errorMessage = nil
            Task {
                do {
                    let files = try await ParserRegistry.shared.listFolder(platform: resolved.platform, share: resolved.share, dirFid: file.fid)
                    await MainActor.run {
                        levels.append(FolderLevel(fid: file.fid, title: file.fname, files: files))
                        folderLoading = false
                    }
                } catch {
                    await MainActor.run {
                        folderLoading = false
                        errorMessage = error.localizedDescription
                    }
                }
            }
        } else {
            requestLink(file, resolved)
        }
    }

    private func requestLink(_ file: ShareFile, _ resolved: ResolvedShare) {
        guard linkLoadingFileId == nil else { return }
        linkLoadingFileId = file.fid
        errorMessage = nil
        Task {
            do {
                let link = try await ParserRegistry.shared.downloadLink(platform: resolved.platform, share: resolved.share, file: file)
                await MainActor.run {
                    linkLoadingFileId = nil
                    sheet = LinkSheetData(link: link, file: file, platform: resolved.platform)
                }
            } catch {
                await MainActor.run {
                    linkLoadingFileId = nil
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func showToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation(.easeIn(duration: 0.2)) {
                if toast == text { toast = nil }
            }
        }
    }
}

// MARK: - 直链弹窗

struct LinkSheetView: View {
    let data: LinkSheetData
    let onStart: (LinkSheetData) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var copied = false

    var body: some View {
        let c = ThemeColors(scheme: scheme)
        VStack(alignment: .leading, spacing: 14) {
            Text(data.file.fname)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(c.onSurface)
                .lineLimit(2)

            if let note = data.link.expiryNote {
                Text(note)
                    .font(.system(size: 13))
                    .foregroundStyle(c.onSurfaceVariant)
            }

            ScrollView {
                Text(data.link.url)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(c.onSurface)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .frame(maxHeight: 120)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(c.surfaceContainerHigh)
            )

            Button {
                UIPasteboard.general.string = data.link.url
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
            } label: {
                Label(copied ? "已复制直链" : "复制直链", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(c.primary)
            }
            .buttonStyle(.plain)

            Text("点击「开始下载」将分片多线程下载并保存到「文件」App 的 云取/Downloads 目录")
                .font(.system(size: 13))
                .foregroundStyle(c.onSurfaceVariant)

            Spacer(minLength: 0)

            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Text("关闭")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(c.onSurfaceVariant)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Capsule().fill(c.surfaceContainerHigh))
                }
                .buttonStyle(.plain)

                Button {
                    onStart(data)
                    dismiss()
                } label: {
                    Label("开始下载", systemImage: "arrow.down.to.line")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(c.onPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Capsule().fill(c.primary))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(22)
        .presentationDetents([.height(440)])
        .presentationDragIndicator(.visible)
        .background(c.surfaceContainerLowest)
    }
}
