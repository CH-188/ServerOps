# ServerOps · 纯 SSH 服务器观测 App

不装 Agent、不接第三方云，所有数据只在 iPhone 和你的服务器之间流动。

## 目录结构

```
serverops-ios/
├─ project.yml                 # XcodeGen 工程描述（推荐）
├─ ServerOps/
│  ├─ App/                     # 入口、全局状态
│  ├─ Core/                    # 模型、健康分、钥匙串、本地采样存储
│  ├─ SSH/                     # SSH 传输层（Citadel）+ 演示会话
│  ├─ Collect/                 # 指标 / 服务 / 进程 / 端口 / Nginx / 日志 / 文件
│  ├─ Background/              # 15 分钟后台刷新 + 本地通知
│  ├─ UI/                      # 概览 / 应用 / 运维 / 设置
│  ├─ Info.plist
│  └─ PrivacyInfo.xcprivacy
└─ docs/
   ├─ 上架清单.md
   └─ 隐私政策.md
```

## 构建（需要一台 Mac + Xcode 15 以上）

方式一：XcodeGen（推荐，工程文件不入库）

```bash
brew install xcodegen
cd serverops-ios
xcodegen generate
open ServerOps.xcodeproj
```

方式二：手动

1. Xcode 新建 iOS App，名称 `ServerOps`，Interface 选 SwiftUI，最低版本 iOS 17。
2. 把 `ServerOps/` 下所有 `.swift` 拖进工程（勾选 Copy items if needed），并把 `PrivacyInfo.xcprivacy`、`Assets.xcassets` 一起加进去。
3. File → Add Package Dependencies：
   - `https://github.com/orlandos-nl/Citadel`（from 0.9.2）
   - `https://github.com/apple/swift-crypto`（from 3.0.0）
4. 用工程里的 `Info.plist` 覆盖默认的（关键是 `BGTaskSchedulerPermittedIdentifiers`、`UIBackgroundModes`、`NSLocalNetworkUsageDescription`）。
5. 选自己的 Team，真机运行。

## 出 IPA（自签 / 上架）

- 有 Mac：`TEAM_ID=XXXX bash scripts/build-ipa.sh`，直接产出 `build/ipa/ServerOps.ipa`。
- 没 Mac：仓库自带的 `.github/workflows/ios-ipa.yml`，GitHub Actions 一键出**未签名 IPA**，再用 Sideloadly / AltStore 用你自己的 Apple ID 自签。
- 详细步骤与坑：`docs/出IPA的三种方式.md`。

## 上手前必须改的 3 处 ID

| 位置 | 现状 | 说明 |
| --- | --- | --- |
| `project.yml` → `PRODUCT_BUNDLE_IDENTIFIER` | `com.example.serverops` | 换成你自己的 |
| `Info.plist` → `BGTaskSchedulerPermittedIdentifiers` | `com.example.serverops.refresh` | 与下一行必须一致 |
| `BackgroundRefresher.identifier` | `com.example.serverops.refresh` | 同上 |

钥匙串 service 名（`Core/Store.swift` 里的 `com.example.serverops`）建议一起改，避免和其它 App 撞。

## 功能对照

| 需求 | 实现 |
| --- | --- |
| 纯 SSH 直连，不装 Agent | `SSH/CitadelSession.swift`，只开一条 TCP 到 22 端口 |
| 概览：健康分 + CPU/内存/负载/磁盘 | `HealthScore.swift` 五条扣分规则可解释；`MetricCollector` 一次往返读 `/proc` |
| 历史采样存本地 | `SampleStore` 按服务器分文件，672 条（≈7 天），不上传 |
| 应用：systemd + Docker 混管 | `ServiceCollector` 合并两类，顶部「44 / 82 运行中」 |
| 运维：进程/端口/Nginx/日志/终端/文件 | `Collect/Ops.swift` + `UI/OpsView.swift` |
| 15 分钟后台巡检 + 推送 | `BackgroundRefresher`（BGAppRefreshTask）+ 本地通知，30 分钟同项去重 |
| 符合上架标准 | 见 `docs/上架清单.md`：演示模式、隐私清单、后台用途说明、加密申报 |

## 已知限制（如实写在这里，别到审核时才踩）

1. **15 分钟不是保证值。** iOS 的后台刷新由系统调度，常见是几十分钟到几小时一次；想严格 15 分钟必须在服务端推送，这与「不接第三方云」冲突。App 文案里统一写「约 15 分钟」。
2. **后台只在「已连接过的服务器」上巡检**，且需要用户允许通知。
3. **私钥目前只支持 Ed25519**（`Curve25519.Signing.PrivateKey(sshEd25519:)`）。RSA 私钥需要转成 Ed25519 或后续补适配。
4. **主机指纹暂为 acceptAnything**。上架版建议加 TOFU（首次记录指纹、之后比对）——这是安全加分项，也是同类 App 的标配。
5. **文件管理走 SSH exec**（`ls` / `base64`），不是 SFTP 子系统；功能等价，单文件建议 ≤10 MB。
6. **代码没有在 Xcode 里编译过**：生成环境没有 macOS。首次打开大概率要处理 1–2 处 Citadel 版本 API 差异（集中在 `CitadelSession.swift` 一个文件），以及 SwiftTerm 没有引入（终端是命令式，不是全屏 PTY）。

## 演示模式

首次启动会自动创建「演示服务器」，里面是 82 个服务（44 运行中、3 失败）、12 个容器、假日志和假端口。审核员没有你的服务器，这是过审的关键：审核备注里直接写「点左上角选择『演示服务器』即可体验全部功能」。
