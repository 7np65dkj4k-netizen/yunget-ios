import SwiftUI

struct DownloadsView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var downloads = DownloadManager.shared

    var body: some View {
        let c = ThemeColors(scheme: scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text("下载")
                        .pageTitleStyle(c)
                    if downloads.activeCount > 0 || downloads.tasks.contains(where: { $0.status == .paused }) {
                        Button {
                            if downloads.tasks.contains(where: { $0.status == .downloading }) {
                                downloads.pauseAll()
                            } else {
                                downloads.resumeAll()
                            }
                        } label: {
                            Text(downloads.tasks.contains(where: { $0.status == .downloading }) ? "全部暂停" : "全部继续")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(c.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(c.primary.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 28)

                if downloads.tasks.isEmpty {
                    emptyView(c)
                        .padding(.top, 80)
                } else {
                    LazyVStack(spacing: 14) {
                        ForEach(downloads.tasks) { task in
                            DownloadTaskCard(task: task, colors: c)
                        }
                    }
                    .padding(.top, 20)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .background(c.background.ignoresSafeArea())
    }

    private func emptyView(_ c: ThemeColors) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(c.onSurfaceVariant.opacity(0.7))
            Text("还没有下载任务")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(c.onSurface)
            Text("在「解析」页粘贴分享链接，解析后即可开始下载")
                .font(.system(size: 13))
                .foregroundStyle(c.onSurfaceVariant)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
    }
}

struct DownloadTaskCard: View {
    let task: DownloadTask
    let colors: ThemeColors
    @ObservedObject private var downloads = DownloadManager.shared

    private var c: ThemeColors { colors }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(c.surfaceContainerHigh)
                        .frame(width: 44, height: 44)
                    Image(systemName: task.status == .completed ? "checkmark.circle.fill" : "doc.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(task.status == .completed ? c.primary : c.onSurfaceVariant)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(task.fileName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(c.onSurface)
                        .lineLimit(2)
                    Text(statusLine)
                        .font(.system(size: 12))
                        .foregroundStyle(task.status == .failed ? c.error : c.onSurfaceVariant)
                        .lineLimit(2)
                }

                Spacer(minLength: 6)

                controlButton
            }

            if task.status == .downloading || task.status == .paused || task.status == .failed {
                VStack(alignment: .leading, spacing: 10) {
                    Text(infoLine)
                        .font(.system(size: 12))
                        .foregroundStyle(c.onSurfaceVariant)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(c.surfaceVariant)
                            Capsule()
                                .fill(task.status == .failed ? c.error : c.primary)
                                .frame(width: max(0, geo.size.width * CGFloat(task.progress)))
                        }
                    }
                    .frame(height: 6)

                    HStack(spacing: 8) {
                        Text("已下载 \(Fmt.bytes(task.downloadedBytes)) / \(task.totalBytes > 0 ? Fmt.bytes(task.totalBytes) : "未知") · \(Int(task.progress * 100))%")
                            .font(.system(size: 12))
                            .foregroundStyle(c.onSurfaceVariant)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        Button {
                            downloads.delete(task.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(c.error)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if task.status == .completed {
                HStack(spacing: 8) {
                    Text("已完成 · \(Fmt.bytes(task.totalBytes)) · 已保存到「文件」App 的 云取/Downloads")
                        .font(.system(size: 12))
                        .foregroundStyle(c.onSurfaceVariant)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button {
                        downloads.delete(task.id)
                    } label: {
                        Label("删除", systemImage: "trash")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(c.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .cardStyle(c)
    }

    private var statusLine: String {
        switch task.status {
        case .downloading:
            if task.totalBytes > 0 {
                return "下载中 · \(Fmt.bytes(task.downloadedBytes)) / \(Fmt.bytes(task.totalBytes))"
            }
            return "下载中 · \(Fmt.bytes(task.downloadedBytes))"
        case .queued:
            return "排队中 · 等待空闲下载槽"
        case .paused:
            return "已暂停 · \(Fmt.bytes(task.downloadedBytes))\(task.totalBytes > 0 ? " / \(Fmt.bytes(task.totalBytes))" : "")"
        case .completed:
            return "已完成"
        case .failed:
            return task.error ?? "下载失败"
        }
    }

    private var infoLine: String {
        switch task.status {
        case .downloading:
            let remaining = max(0, task.totalBytes - task.downloadedBytes)
            return "\(Fmt.speed(task.speed)) · 剩余 \(Fmt.eta(remainingBytes: remaining, speed: task.speed)) · \(task.connections) 线程"
        case .paused:
            return "已暂停 · \(task.connections) 线程分片"
        case .failed:
            return "点击右侧按钮重试"
        default:
            return ""
        }
    }

    @ViewBuilder
    private var controlButton: some View {
        switch task.status {
        case .downloading:
            Button {
                downloads.pause(task.id)
            } label: {
                Image(systemName: "pause.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(c.primary)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(c.primary.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("暂停")
        case .paused, .queued:
            Button {
                downloads.resume(task.id)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(c.primary)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(c.primary.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("继续")
        case .failed:
            Button {
                downloads.retry(task.id)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(c.primary)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(c.primary.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("重试")
        case .completed:
            EmptyView()
        }
    }
}
