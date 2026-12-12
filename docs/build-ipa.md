# 拿到 IPA 的三条路（都能自签）

先说结论：**IPA 里那一坨 arm64 可执行文件必须由 Xcode 编译出来**，不是压缩一下就能得到。签名可以你自己做，但「先有包」这一步绕不过 macOS 工具链。下面三条路按「你手上有啥」选。

---

## A. 你有（或能借到）一台 Mac —— 最快，10 分钟

```bash
brew install xcodegen
cd serverops-ios
TEAM_ID=你的10位TeamID METHOD=development bash scripts/build-ipa.sh
```

产物：`build/ipa/ServerOps.ipa`，签名已经打好了，直接 AirDrop / 文件传到手机装。

- `METHOD=development`：真机调试，设备要连过这台 Mac
- `METHOD=ad-hoc`：需要先在开发者后台登记设备 UDID
- `METHOD=app-store`：只用于上传 App Store Connect

只想自己用、又不想登录开发者账号？把 `DEVELOPMENT_TEAM` 换成你免费 Apple ID 的 Team ID（Xcode 登录 Apple ID 后自动生成），同样能出 development 包，7 天有效。

---

## B. 你没有 Mac —— GitHub Actions 出「未签名 IPA」，然后你自己签

这一条就是为你现在的情况准备的，全程不用 Mac。

1. 把 `serverops-ios` 整个目录推到一个 GitHub 仓库（public / private 都行，private 免费额度足够：macOS 按 10 倍计时，约 200 分钟/月，这个工程一次编译 8–12 分钟）。
2. 打开仓库 **Actions → Build unsigned IPA → Run workflow**。
3. 等十来分钟，进这次 run 的页面底部，下载 **ServerOps-unsigned-ipa** 这个 artifact，解压得到 `ServerOps-unsigned.ipa`。
4. 在你自己的 Windows 电脑上装 **Sideloadly**（免费），数据线连 iPhone：
   - 拖入 IPA → 填 Apple ID → Start
   - 它会自动替换 Bundle ID、给 App 和 Frameworks 重新签名
5. iPhone：设置 → 通用 → VPN 与设备管理 → 信任你的开发者证书，然后打开 App。

**自签的硬限制（苹果定的，改不了）**

| 项目 | 免费 Apple ID | 付费开发者（$99/年） |
| --- | --- | --- |
| 有效期 | 7 天，到期重签 | 1 年 |
| 同时安装 | 最多 3 个自签 App | 100 台设备 |
| 推送 | 无（本 App 只用本地通知，不受影响） | 有 |

自签包只在自己设备上用，不能上架、不能发给别人。

---

## C. 想「像正常 App 一样装」——TestFlight（$99/年）

1. 注册 Apple Developer Program（个人 688 元/年）。
2. App Store Connect 建 App，Bundle ID 用 `com.你的.serverops`。
3. 在 Actions 里加一步上传（需要 App Store Connect API Key），或者用 Mac 的 `xcodebuild -exportArchive` + Transporter。
4. 传到 TestFlight，手机上装 TestFlight → 接受邀请 → 安装，有效期 90 天，可续。

这是唯一「不用电脑、不用数据线、点一下就装」的方式，也是最终上架的必经之路。

---

## 常见坑

1. **自签后打不开/闪退**：多半是 Frameworks 没重新签。Sideloadly 勾上 "Sign all frameworks / dylibs"；AltStore 默认会处理。
2. **BGTaskScheduler 报错**：`Info.plist` 里的 identifier 和 `BackgroundRefresher.identifier` 必须完全一致，自签改 Bundle ID 不影响它。
3. **连不上自己的服务器**：首次会弹「本地网络」权限，拒绝后连局域网 IP 会一直超时，去设置里打开。
4. **签名后通知不弹**：第一次进 App 要允许通知；免费签名到期重装后权限会重置。
5. **CI 编译失败**：99% 是 Citadel 版本 API 差异，报错会直接指向 `ServerOps/SSH/CitadelSession.swift`，按提示改 1–2 行即可。
