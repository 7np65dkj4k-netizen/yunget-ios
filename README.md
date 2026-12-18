# 云取 YunGet · iOS 版

将安卓应用 **云取 YunGet**（v2.8.13，包名 `com.yunget.app`）完整移植到 iOS。

- 上游项目：[jiayuxuan123/YunGet](https://github.com/jiayuxuan123/YunGet)（AGPL-3.0，源自 [CYQawa/YunX](https://github.com/CYQawa/YunX)）
- 构建方式：直接编译上游官方 Go 客户端 `yunget-mygo`（与 Windows 端同源、功能完整），通过 **MyGo** 原生 UI 框架（Metal 渲染）生成 iOS 原生应用，不经过 WebView 套壳。

## 功能（与安卓版一致）

| 模块 | 说明 |
|---|---|
| 17 个网盘解析 | 夸克 / UC / 迅雷 / 百度 / 阿里云盘 / 123 / 139 / 115 / 天翼 / 微云 / 联通沃盘 / PikPak / 小飞机 / 城通 / 光鸭 / 蓝奏云 / 蓝奏云优享 |
| 其它来源 | HTTP/HTTPS 直链、HLS/DASH、BT/磁力、GitHub 仓库文件 |
| 视频解析 | B 站、微博、抖音、小红书、快手、Pixiv 等 |
| 网盘能力 | 网页登录抓 Cookie、目录浏览、取直链、转存/移动/容量等驱动操作、认证导入导出 |
| 下载引擎 | 多线程分段下载、断点续传、暂停/继续/重试、并发任务队列、速度/ETA、完成校验 |
| 插件 | JS 插件引擎（`__turbodlCall` / `__turbodlRegister` / `__turbodlLog` ABI）与插件市场 |
| 界面 | 解析 / 网盘 / 下载 / 设置 四 Tab（Material 3 移动界面 1:1 还原）+ 全部子页面、弹层 |
| iOS 液态玻璃 | 悬浮玻璃底栏、玻璃卡片、玻璃提示条、玻璃交互按钮（MyGo Liquid Glass 着色器，Metal 渲染） |

## 构建

推送到 `main` 后 GitHub Actions（`macos-15-intel`）自动执行：

1. 拉取上游 `jiayuxuan123/YunGet`（固定提交）与 `egoist/mygo`（`v1.0.0-beta.4`）
2. 应用 `ci/patch_mygo_ios.py`：
   - 允许 `MYGO_IOS_UNSIGNED=1` 输出未签名 IPA；
   - iOS 宿主改用 ObjC 协议 shim 调用 `callAsyncJavaScript:arguments:inFrame:inContentWorld:completionHandler:`，去掉对 `libswiftWebKit.dylib` 的强链接（iOS 17/18 运行时与模拟器均不携带该库，否则启动即在 dyld 阶段闪退）
3. 应用 `ci/patches/yunget-ios-liquid-glass.patch`：iOS 液态玻璃适配（悬浮玻璃底栏/玻璃卡片/玻璃提示条）+ iOS 数据目录（`Library/Application Support/YunGet`）与默认下载目录（`Documents/Downloads`）
4. 写入 iOS 配置（显示名「云取」、`com.yunget.app`、最低 iOS 17.0、文件共享、`yunget://` URL Scheme）
5. `mygo build -platform ios` 生成 `YunGet-2.8.13-unsigned.ipa`（arm64，未签名），并用 `otool -L` 校验未链接 `libswiftWebKit.dylib`

产物：Actions artifact `YunGet-ios-ipa`（`YunGet-2.8.13-unsigned.ipa` + `sha256.txt` + `linked.txt`）。

另有独立工作流 `iOS Simulator Smoke Test`（手动触发）：构建 `ios/simulator` 版，安装到 iPhone 模拟器并启动，等待首帧渲染（模拟器上 Metal 着色器首次编译约 40 秒）后截图，同时导出 `Documents/yunget-boot.log`、进程存活状态与系统日志。

### 当前已验证产物

- 文件：`YunGet-2.8.13-unsigned.ipa`（10,468,993 字节）
- SHA-256：`116c3a1b5f983385adeddaf6161206655a0a96adca1b1292ad1ea8f96ae73997`
- 模拟器（iPhone / iOS 18.5）冒烟通过：进程存活，启动日志显示数据目录/下载目录/下载引擎/插件仓库/窗口创建正常，首帧渲染出「云取」解析页与悬浮液态玻璃底栏（解析 / 网盘 / 下载 / 设置）。
- 依赖库校验：`otool -L` 无 `libswiftWebKit.dylib`，仅依赖系统框架与 Swift 标准库。

## 安装

下载未签名 IPA，用 Sideloadly 配合免费 Apple ID 自签安装（7 天有效，最多 3 个 App）。需 iOS 17.0 及以上。

## 说明

- 所有解析、登录态与下载都在本机完成，不经过中转服务器。
- 下载文件保存在 App 沙盒内，可通过「文件」App → 我的 iPhone → 云取 访问（已开启 `UIFileSharingEnabled`）。
- 本工程遵循 GNU AGPL-3.0，见 `LICENSE` 与 `NOTICE`。
- 目录中的 `YunGet/` SwiftUI 工程为早期原型，已不再作为发布构建。
