# 上架前逐项核对

## 一、提交物料

- [ ] Bundle ID（与 `project.yml` 一致，且在 App Store Connect 里创建）
- [ ] 1024×1024 图标（工程里已带一版，可替换）
- [ ] 6.9 寸截图 3–10 张（1320×2868），可以用你自己的「App 商店截图生成器」做
- [ ] 隐私政策 URL（`docs/隐私政策.md` 传到你自己的站点或 Notion 公开页）
- [ ] 支持 URL（可指向同一个站点）
- [ ] 一句话描述 + 关键词 + 分类：Developer Tools / Utilities

## 二、App Store Connect 必填项

1. **加密合规**：`ITSAppUsesNonExemptEncryption = NO`。
   理由：只使用 SSH 标准加密算法，没有自研加密。若审核追问，按「Mass market encryption, Category 5 Part 2 Note 4」解释。
2. **后台模式**：只申请 `fetch`（BGAppRefreshTask），不要勾 `processing` 或 `location`。
3. **隐私清单**：`PrivacyInfo.xcprivacy` 声明「不跟踪、不采集」，只声明 UserDefaults 与文件时间戳两类 API 用途。
4. **App 隐私问卷**：全部选「不收集数据」。本 App 没有任何分析 SDK、崩溃 SDK、广告 SDK。

## 三、审核备注（直接复制到 App Review Information）

> ServerOps 是一个纯 SSH 的服务器监控工具，不包含任何自有账号体系，也不会把数据传到任何服务器。
> 审核体验请使用内置的「演示服务器」：首次启动即自动选中，可查看概览、应用、运维全部页面（终端与文件管理也已提供演示数据）。
> 如果你想连真实服务器：在「设置」里添加任意一台 Linux 主机，需 systemd；Docker 可选。
> 后台刷新使用 BGAppRefreshTask，仅用于定时采集指标与本地提醒，不申请定位或其他后台权限。

## 四、容易拒的点与应对

| 风险 | 说明 | 应对 |
| --- | --- | --- |
| 2.1 无法体验 | 审核员没有服务器 | 演示模式 + 上面备注 |
| 4.2 功能太薄 | 只有只读展示 | 已有终端、文件、服务管理，属「工具类」正常范畴 |
| 2.5.4 后台滥用 | 后台常驻 | 只声明 fetch，且在设置页写明「由系统调度」 |
| 5.1.1 隐私政策 | 必须可访问 | 上线隐私政策页 |
| 5.1.2 数据用途 | 存服务器凭证 | 说明：仅存本机钥匙串，不上传、不共享 |
| 加密出口 | SSH 属加密通信 | 按第二节处理 |

## 五、同类参考

App Store 上已有 Termius、ServerCat、Prompt 等 SSH / 服务器监控类 App，说明品类本身合规。它们的共同点：本地保存凭证、内置演示或说明文档、隐私政策齐全、后台用途写得保守。

## 六、上线后建议

1. 先 TestFlight 内测 2 周，重点看后台刷新是否在你自己的机器上触发（可在设置页加一个「上次后台刷新时间」展示，当前版本只记 `lastRefresh`）。
2. 主机指纹 TOFU、RSA 私钥、SFTP 子系统，按 README 的「已知限制」逐条补。
