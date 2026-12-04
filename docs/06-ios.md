# 06 · iOS 客户端规划

## 0. 前提：没有 Mac

开发机是 Windows，没有本地 Xcode。所有 iOS 编译、签名、上传都在 **GitHub Actions 的 macOS runner** 上完成，产物发到 **TestFlight**，在 iPhone 真机上测试。

由此带来的设计约束：

| 约束 | 对策 |
|---|---|
| 不能用 Xcode 打开、编辑工程 | 不提交 `.xcodeproj`；用 **XcodeGen** 的 `project.yml`（纯文本）描述工程，CI 里再生成 |
| 不能本地跑 SwiftUI 预览和模拟器 | UI 尽量“薄”；CI 在模拟器上跑快照测试，把截图作为产物上传（M3 加） |
| 每轮“改代码 → 手机上看到”需要 15–40 分钟 | 业务逻辑放进纯 Swift Package，在 Linux CI（便宜、快）上跑单测；只有需要看真机效果时才出 TestFlight 包 |
| 私有仓库的 macOS 分钟按 10 倍计费 | macOS 任务只在打 tag 或手动触发时运行；日常推送只跑 Linux 上的单测 |

## 1. 工程结构

```
ios/
├── project.yml                  XcodeGen 工程定义（唯一的“工程文件”）
├── App/
│   ├── Sources/                 App target：SwiftUI 视图、页面、App 入口
│   └── Resources/
│       └── Assets.xcassets      App 图标、颜色
├── Packages/
│   └── OfferboundKit/           纯 Swift 包，不依赖 UIKit / SwiftUI / AVFoundation
│       ├── Package.swift
│       ├── Sources/OfferboundCore/
│       │   ├── Models/          Track、知识点、题目、评分标准等内容模型
│       │   ├── Mastery/         掌握度计算（EMA、状态划分、衰减）
│       │   └── Interview/       面试会话状态机
│       └── Tests/OfferboundCoreTests/
└── ExportOptions.plist          上传 App Store Connect 的导出配置
```

以后按需拆出的包（M2/M3 期间加，不提前建）：

| 包 | 内容 | 能否在 Linux 上测试 |
|---|---|---|
| `OfferboundCore` | 模型、掌握度、状态机 | 能 |
| `OfferboundAPI` | REST 客户端、WebSocket 消息编解码、DTO | 能（网络层用协议隔离，测试注入假实现） |
| `OfferboundAudio` | AVAudioEngine 录音（16kHz PCM）、流式播放、音频会话中断处理 | 不能，只在 App target 或 iOS 专属包里 |

原则：**能放进 Core / API 的逻辑，就不要写在 View 里。** View 只负责展示和转发用户操作。

## 2. 架构

- Swift 6（严格并发检查）+ SwiftUI，最低 iOS 18（用 `Tab` API）。iOS 26 上用 Liquid Glass：只给控件用真玻璃（角色胶囊、Start 按钮、系统 Tab Bar），内容卡片用 material + 亮边，用 `#available(iOS 26, *)` 判断，低版本回退到 `ultraThinMaterial`。
- 状态管理：`@Observable` 的 ViewModel / Store，按功能划分（`HomeModel`、`PracticeModel`、`InterviewModel`）。
- 依赖注入：在 App 入口组装一个 `AppEnvironment`（API 客户端、音频服务、存储），通过 SwiftUI `Environment` 往下传；测试和预览时替换为 mock。
- 导航：`NavigationStack` + 类型化路由（`enum Route: Hashable`）；顶层 `TabView`：首页 / 学习 / 练习 / 我的。
- 本地数据：SwiftData 缓存内容和练习记录；内容以服务端为准，客户端只读缓存。
- 后端没就绪时：`OfferboundCore` 里放一套内置示例内容（从 `/content` 的 YAML 转成 JSON 打进 App），UI 可以先跑起来。

## 3. 语音层（重点风险）

- `AVAudioSession`：类别 `.playAndRecord`，选项 `.defaultToSpeaker` + `.allowBluetoothA2DP`；处理来电中断、拔耳机、切换路由。
- 采集：`AVAudioEngine` 的 input tap → 转换为 16kHz、16-bit 单声道 PCM → 按 100ms 分帧，通过 WebSocket 发送。
- 播放：`AVAudioPlayerNode` 按顺序排队播放 TTS 分片，边收边播。
- 免手持（默认）：开麦后持续上传音频帧；服务端做轮次判断，判定说完时下发 `turn_end`；用户点 ✓ 时 App 立即发 `audio_end`。面试官说话时 App 保持收音并开启回声消除（voice processing），检测到用户开口立即停止播放并发 `barge_in`。
- 按住说话（设置里的备选）：按下发 `audio_start`，松开发 `audio_end`；按住时间少于 300ms 视为误触，丢弃。
- **以上全部只能在真机上验证**，所以 M0 就要出一个最小 TestFlight 包，专门测录音、播放和延迟。

## 4. CI / 发布流程

### 4.1 一个 workflow，三个 job（`.github/workflows/ios.yml`）

| Job | 触发 | Runner | 做什么 |
|---|---|---|---|
| `core` | 每次改动 `ios/**` | Linux（`swift:6.0` 镜像） | `swift test` OfferboundCore |
| `build` | 每次改动 `ios/**` | `xcode-27` | XcodeGen 生成工程 → 模拟器编译（不签名） |
| `testflight` | 手动 Run workflow，或推送 `ios-v*` tag | `xcode-27` | archive → 云端自动签名 → 上传 TestFlight |

Build 号使用 `github.run_number`，保证每次递增；版本号（`MARKETING_VERSION`）写在 `project.yml` 里。

### 4.2 签名方式：云端自动签名

不在本地生成证书。CI 用 App Store Connect API Key 调用 `xcodebuild -allowProvisioningUpdates`，由 Apple 云端管理分发证书和描述文件；`-exportArchive` 配合 `destination: upload` 直接上传到 App Store Connect。

### 4.3 一次性设置清单（全部在网页上完成）

1. **developer.apple.com → Identifiers**：注册一个明确的 Bundle ID（例如 `com.<你的名字>.offerbound`）。工程里不写死，CI 用 `OFFERBOUND_BUNDLE_ID` secret 传进去。
2. **App Store Connect → 我的 App**：用这个 Bundle ID 新建 App 记录（名称可以先填 Offerbound）。
3. **App Store Connect → 用户和访问 → 集成 → App Store Connect API**：新建一个 **Admin** 权限的 Key（云端签名需要 Admin），下载 `.p8` 文件（只能下载一次）。**已有 Key（比如 watch-buddy 用的那个）可以直接复用**，它对整个账号有效。
4. 记下 **Team ID**（developer.apple.com → Membership）。
5. **GitHub 仓库 → Settings → Secrets and variables → Actions**，添加：

| Secret | 值 |
|---|---|
| `ASC_KEY_ID` | API Key 的 Key ID |
| `ASC_ISSUER_ID` | Issuer ID（API Key 页面顶部） |
| `ASC_KEY_P8_BASE64` | `.p8` 文件做 base64 后的内容 |
| `APPLE_TEAM_ID` | Team ID |
| `OFFERBOUND_BUNDLE_ID` | 第 1 步注册的 Bundle ID |

6. **TestFlight → 内部测试**：建一个内部测试组，把自己加进去；iPhone 上装 TestFlight App。

### 4.4 日常迭代

```
改 Core 逻辑 → push → Linux CI 跑单测（约 2–3 分钟）
要在手机上看 → git tag ios-v0.1.0-3 && git push --tags → macOS CI 出包（约 10–15 分钟）
             → App Store Connect 处理（约 5–30 分钟）→ TestFlight 推送更新 → 真机测试
```

## 5. iOS 里程碑拆分

| 阶段 | 内容 | 真机验证点 |
|---|---|---|
| **I0 · 打通流水线**（本周） | 骨架 App + Core 包 + 两个 workflow；第一个 TestFlight 包装到手机上 | 能安装、能打开 |
| **I1 · 语音原型**（对应 M0） | 免手持录音（先用端侧 VAD 简单断句）→ 直连一家 STT/LLM/TTS（临时用测试 Key，经由开发用代理，不把 Key 打进包）→ 播放回复；屏幕上显示各环节耗时 | 录音质量、播放、首字延迟、回声消除、打断、中断处理 |
| **I2 · 内容浏览** | Onboarding（选方向 / 级别 / 面试日期）、技能树、知识卡片；使用内置示例内容 | 导航、排版、深色模式 |
| **I3 · 单题练习** | 语音或文字作答 → AI 追问 → 评分结果；接入后端 REST | 端到端练习闭环 |
| **I4 · 模拟面试** | 全屏面试页、计时、进度、WebSocket 实时链路、报告页 | 15 分钟完整面试，稳定不掉线 |
| **I5 · 掌握度与订阅** | 掌握度面板、下一步推荐、RevenueCat 订阅、免费额度 | 沙盒购买 |
| **I6 · 上架准备** | Sign in with Apple、账号删除、隐私告知、Sentry / PostHog、商店素材 | 审核前检查 |

## 6. 风险

| 风险 | 应对 |
|---|---|
| 没有模拟器，UI 问题发现得晚 | I2 起在 CI 加快照测试，产出各页面截图 |
| macOS 分钟数不够用 | 只在 tag 时出包；不够时考虑 Xcode Cloud（开发者账号每月含 25 小时）或付费分钟 |
| 云端签名失败难排查 | 第一个包只包含最少代码，先单独打通签名 |
| 音频问题只能在真机复现 | I1 的原型里加一个调试面板：显示音频路由、采样率、各环节耗时，并能导出日志 |
