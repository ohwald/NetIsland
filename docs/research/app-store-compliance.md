# App Store 合规分析（NetIsland 上架评估）

Research for NetIsland. Done 2026-12-19.
[V] verified in a source or this repo's code/tests, [K] from knowledge, [U] unverified, test first.

Question: 现有功能哪些是上架必须的、哪些上架后不被允许。
Decision it informs: 是否/如何走 MAS 分发，Developer ID 路线的取舍。

## 结论速览

- **上架必须补的**：App Sandbox（当前无沙箱——无沙箱二进制不允许上架 MAS）、
  付费开发者计划会员（$99/年，个人可开通）、隐私政策 + App Privacy 标签
  （GeoIP 上报 IP）、AX 用途的审核说明材料。
- **审核风险点**：AX 读取其他 App UI（图标避让）技术上允许（沙箱 + 用户授权，
  有先例）但需以菜单栏辅助定位申报；`IslandModel.start()` 的
  `.idleSystemSleepDisabled` 会阻止系统休眠——审核风险 + 电池问题，建议改为
  仅 `.userInitiated`。
- **不受影响的**：NSPanel 岛/胶囊、点击穿透、Carbon 全局热键、NWPathMonitor、
  sysctl 采样、CGWindowList（只读 bounds）、Live Activity pill、widget 扩展
  （已沙箱）、私有 API 零使用。
- **Developer ID + 公证不是上架要求**——那是直接分发路线。且商店签名满足
  chronod 的信任门禁：**下拉完整卡片（S-040 PARKED）在 MAS 构建上自然解锁**。

## 逐功能判定

| 功能 | 机制 | MAS 判定 |
| --- | --- | --- |
| 刘海定位 | `NSScreen.safeAreaInsets` + `CGWindowListCopyWindowInfo`（只读 bounds/layer/number，无 kCGWindowName） | 允许，零权限 [V WindowList.swift] |
| 1 Hz 采样 | sysctl `NET_RT_IFLIST2` | 沙箱内允许——本仓库已实测：沙箱构建读计数器 10/10 PASS [V S-001 note, docs/research/platform.md] |
| 图标避让 | AX 读 MenuBarAgent/状态图标几何（只读，无 PerformAction/SetAttributeValue/AXObserver） | 沙箱 + 用户授权下技术上允许；审核需以菜单栏辅助定位申报 [U] 审核结果未知，先例存在 |
| 全局热键 ⌥⌘N | Carbon `RegisterEventHotKey` | 沙箱内允许 [K] |
| GeoIP 公网 IP | 自有 API fetch | 需 `network.client` entitlement + 隐私政策 + Privacy 标签 [K] |
| NSPanel 岛/胶囊 + 点击穿透 | `.statusBar` level + `canJoinAllSpaces` + hitTest nil | 允许（浮岛类 MAS 应用有先例）[K] |
| 系统岛 Live Activity pill + widget 扩展 | ActivityKit + 已沙箱 appex | 允许；商店签名满足 chronod 信任门禁 → 下拉完整卡片在 MAS 构建解锁 [U] 待上架实测 |
| 防休眠 | `beginActivity` | 已解决 (2026-12-19)：`.idleSystemSleepDisabled` 已移除，仅保留 `.userInitiated`（防 App Nap）；全屏时采样暂停（空间切换观察器唤醒，S-041）[V code] |
| 私有 API | 无（CGS window hijacking 已明确放弃，见 STORIES "Dropped"） | — |

## 上架前置清单

1. App Sandbox entitlement + 全功能沙箱验证（计数器 ✓ 已测；CoreWLAN、AX、
   GeoIP 待验证）。
2. 付费开发者计划会员（$99/年，个人可开通——同 Developer ID 路线的成本）。
3. 隐私政策页面 + App Privacy 标签（IP 属于设备标识符类数据）。
4. App Review 说明：AX 只读几何的辅助用途声明。
5. 移除 `.idleSystemSleepDisabled`（或改为可选项）。
6. Developer ID + 公证：**不需要**（仅直接分发需要）。

## 与 Developer ID 路线的关系

- MAS 路线：商店签名满足 chronod 信任门禁 → 下拉完整卡片（S-040 PARKED）
  自然解锁；免公证；分发走商店审核。
- Developer ID 路线：免审核直发，但需公证 + chronod 门禁实测（positive
  controls 均为 Developer ID + 公证）。
- 两路线共用同一笔会员费。当前代码对两条路线都就绪，差别只在签名与分发方式。

## Open questions

- [U] AX 在沙箱内读 MenuBarAgent 的实测（沙箱构建 + 授权后跑 selftest 的
  icon-run 检查即可验证）。
- [U] CoreWLAN `interfaces()` 在沙箱内的行为。
- [U] App Review 对「菜单栏图标几何避让」的口径（先例存在，结果未知）。
- [U] chronod 信任门禁对 MAS 签名的实际行为（上架构建实测）。
