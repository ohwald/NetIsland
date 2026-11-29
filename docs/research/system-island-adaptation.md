# 系统灵动岛（Live Activities）适配策略

Research for NetIsland. Done 2026-11-30.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

Question: 如何开始适配 macOS 27.3 的系统 Live Activities / 真·灵动岛。
Decision it informs: 验证顺序、双轨架构取舍、脚手架补齐清单。
前置研究：`dynamic-island.md`（设计语言与脚手架由来）。

## 本机现状（2026-11-30 实测）

- macOS 27.2.1 (26B131)；Xcode 27.3 beta (27C5020n)，SDK 27.3。
  build.sh 探针通过，overlay 已编译进 app，`.appex` 已组装并签名。[V tested]
- **pluginkit 枚举不到我们的扩展**：`pluginkit -m -A -p com.apple.widgetkit-extension`
  列出 tailscale、WPS 等第三方 widget 扩展，但没有
  `com.nux.netisland.activity`。系统从未发现该扩展。[V tested]
  候选原因：Widget 类型标了 `@available(macOS 27.3)` 而宿主是 27.2；
  或手工 `-emit-library -bundle` 组装缺 `@main` 入口 /
  `NSExtensionPrincipalClass`（README 步骤 5 的备选）。[U]
- Settings 的 `systemIsland` Toggle 只写 UserDefaults，无 onChange 调
  `SystemIslandHook.activate/deactivate` —— 开关要重启才生效。[V code]
- NSPanel 岛与系统岛无互斥：两者同开会双重显示（README 已知取舍，未实现）。[V code]
- `publishSystemIsland()` 每秒无条件调 `activity.update`，未做 change-only 去重。[V code]

## Findings

### 平台与时间线
- macOS 27.3 dev beta1 2026-11-03、beta2 26C5047e 2026-11-16；正式版预计
  12 月。beta2 已含完整宿主，现在即可真机验证，不必等正式版。
  [V](https://developer.apple.com/news/releases/)
- 呈现规则（官方支持页，2026-11-16 更新）：多数 Mac = 菜单栏 compact
  pill（图标左侧小椭圆），空间不足折成双 chevron；带 Dynamic Island 的
  MacBook（OLED MBP）自动渲染进真岛，同一套 API。外接显示器一律菜单栏。
  [V](https://support.apple.com/en-us/120684)
- 用户可在 系统设置 > 菜单栏 > Live Activities 按 app 关闭；Control-click
  可 Hide 单个活动。dismissal 部分归系统。[V](同上)
- 27.3 之前第三方 Mac 请求无宿主（本仓库 2026-11-05 已实测）；菜单栏里
  第三方 pill 来自 iPhone Mirroring，不是 Mac API。**不要降低 27.3 门禁。**
  [V tested + V](https://developer.apple.com/documentation/ActivityKit)
- beta2 已知问题：用 CoreGraphics 投递输入事件的 app，其 Live Activity
  可能显示异常 (192728601)。[V](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes)

### API 与限制
- 生命周期与 iOS 同源：`Activity.request/update/end`；前台才能 request，
  后台可 update/end。[V](https://developer.apple.com/videos/play/tech-talks/111467)
- `ActivityConfiguration` 首闭包 = 菜单栏视图；`dynamicIsland:` 闭包仅岛机
  硬件消费。两套都要实现（脚手架已两套齐全）。[V](同上)
- 硬限制：单活动 ≤ 8h（结束后保留 ≤ 4h）；数据 ≤ 4KB；widget UI 进程无
  网络 —— 采样必须留在 app 进程（现架构正好如此）。
  [V](https://macpip.com/blog/live-activities-mac-menu-bar-app-makers)
- 本地 update 的节流预算：官方 budget 只定义于 APNs push；Mac 本地 1 Hz
  是否被节流无文档。[U] 必测。
- 点击 = widgetURL 深链开 app；长按展开；expanded 内 AppIntent 按钮可用。
  菜单栏 pill 的点击/悬停细节 [U]。[V](TT 111467)
- 非 App Store / 自签 appex 能否被系统托管：零公开实测，文档未提门槛。
  [U] 最大风险，只能 beta 自测。

## Decisions

1. **双轨并存，NSPanel 岛仍是主表面**。系统 LA 有 8h 上限、节流未知、
   27.3 门禁；NSPanel 覆盖 26.0+ 全部机型且承载卡片/图表/复制等全部交互。
   系统岛是 `systemIsland` 开关下的增强，不是替代。macpip 也警告菜单栏
   app 双入口重复 —— 开关打开时应隐藏 NSPanel 收起态（互斥）。
2. **不等 12 月正式版**：在测试卷/备用机装 27.3 beta2 (26C5047e) 即可让
   `Activity.request` 首次实跑。主开发机保持 27.2.1。
3. **验证顺序**（每步都是下一步的前提）：
   ① pluginkit 枚举到扩展（今天本机就可迭代：补 `@main` WidgetBundle 或
   `NSExtensionPrincipalClass`，对照 tailscale 的 appex 结构）→
   ② beta 机上 request 成功、菜单栏 pill 渲染 → ③ 点击/展开行为 →
   ④ 1 Hz 更新的 Energy 影响（ActivityMonitor / `powermetrics`）→
   ⑤ OLED MBP 真岛渲染与 Siri/镜像活动让位（需硬件，最后）。
4. **8h 上限对策**：常驻监控需在到期前 end + re-request（app 侧计时器），
   或接受活动消失由 NSPanel 兜底。先实测 request 超限抛错行为再定。[U]
5. **签名策略**：先试现有本地自签 identity；若系统拒绝托管，换 Apple
   Development 证书再测；这是路线是否可行的分水岭。[U]
6. **代码补齐**（不依赖 beta，现在就能做）：
   - Settings Toggle 加 onChange → activate/deactivate，即开即生效；
   - `publishSystemIsland()` change-only 去重（值不变不调 update）；
   - systemIsland 开启时隐藏 NSPanel 收起态（互斥）；
   - 扩展入口修复（决策 3 ①）。

## Open questions
- [U] 自签 appex 托管：beta 机 pluginkit + request 实测（决策 5）。
- [U] Mac 本地 1 Hz update 节流：beta 机观察 pill 是否掉帧/冻结。
- [U] 8h 到期行为与无缝 re-request：beta 机把时长缩短模拟或等 8h。
- [U] 真岛（OLED MBP）上第三方活动与系统内容的让位优先级：需硬件。
- [U] `NSSupportsLiveActivities` 在 Mac 是否必需（已加，无害；键文档仍只标 iOS）。