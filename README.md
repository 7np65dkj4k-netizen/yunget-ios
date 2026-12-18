# 云取 YunGet · iOS 移植版

将安卓原生应用 **云取 YunGet**（v2.8.13，包名 `com.yunget.app`，Kotlin + Jetpack Compose）移植到 iOS 的 SwiftUI 原生工程。
上游项目：[jiayuxuan123/YunGet](https://github.com/jiayuxuan123/YunGet)（AGPL-3.0，源自 [CYQawa/YunX](https://github.com/CYQawa/YunX)）。

## 当前进度

| 模块 | 状态 |
|---|---|
| XcodeGen 工程 + GitHub Actions 未签名 IPA | ✅ |
| 四 Tab 界面（解析 / 网盘 / 下载 / 设置，Material 3 风格） | ✅ |
| 分享链接识别（13 个网盘 + 直链 + GitHub + 磁力，正则 1:1 移植） | ✅ |
| 多线程分段下载（Range 分片、断点续传、暂停/继续/重试、速度/ETA） | ✅ |
| 任务持久化、文件名去重、下载目录（文件 App 可见） | ✅ |
| 直链 / GitHub 下载 | ✅ |
| 网盘登录（应用内 WKWebView + Cookie 抓取，Keychain 保存） | ✅ 框架已通 |
| 网盘认证 JSON 导出/导入、日志导出、线程数/并发/主题设置 | ✅ |
| 蓝奏云解析（匿名分享：文件/文件夹/提取码/直链探测） | ✅ 已移植，待真机验证 |
| 蓝奏优享解析 | 🚧 待移植 |
| 夸克 / UC / 迅雷 / 百度 / 123 / 139 / 115 / 广雅 / 小飞机 / 城通解析 | 🚧 待移植 |
| 网盘文件浏览、转存、容量 | 🚧 待移植 |
| JS 插件引擎（TurboDL 插件 ABI，JavaScriptCore） | 🚧 待移植 |
| 视频解析（B 站/微博/抖音等）、HLS/BT/磁力 | 🚧 待移植 |

## 构建

推送到 `main` 后 GitHub Actions（macos-latest）自动执行：

1. `brew install xcodegen`
2. `xcodegen generate`
3. `xcodebuild -project YunGet.xcodeproj -scheme YunGet -configuration Release -sdk iphoneos CODE_SIGNING_ALLOWED=NO build`
4. 打包 `YunGet-2.8.13-unsigned.ipa` 并上传 artifact

本地需要 macOS + Xcode + XcodeGen。

## 安装

与 PassVault 相同：下载 Actions 里的未签名 IPA，用 Sideloadly 配合免费 Apple ID 自签安装（7 天有效，最多 3 个 App）。

## 说明

- 所有解析、登录态与下载都在本机完成，不经过任何中转服务器。
- 网盘 Cookie 保存在 Keychain（`AfterFirstUnlockThisDeviceOnly`）。
- 下载文件保存在 App 的 `Documents/Downloads`，可通过「文件」App → 我的 iPhone → 云取 访问。
- 本工程遵循 GNU AGPL-3.0，见 `LICENSE` 与 `NOTICE`。
