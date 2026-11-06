# NetIsland

MacBook 刘海区的常驻网速监控：收起态一眼看到上传/下载速度和所在城市，点击展开完整网络详情。给每天想知道"现在网速多少、走的哪个网络"的 Mac 用户。

## Replaces
菜单栏 Stats 网速模块的一瞥习惯（本机已装 `eu.exelban.Stats`）— decided by the agent from research；刘海位还避开菜单栏空间不足时图标被静默隐藏的问题。

## Main jobs
1. 刘海收起态常驻显示：`↑x.x ↓x.x` 自动 MB/s + 城市+国家，等宽数字，空闲时安静。
2. 点击展开详情卡片：实时上下行曲线（约 60s 窗口）、每接口一行明细（类型/IP/速度）、本次开机累计流量、公网+私网 IPv4/IPv6（点击复制）。
3. 换网自动刷新地区（geo-IP，按网络缓存）；全屏自动隐藏；无刘海屏回退为浮动胶囊。

## Data
- `InterfaceSample`: timestamp, interface bsd name, bytesIn, bytesOut（sysctl NET_RT_IFLIST2 增量）
- `Interface`: name, type (Wi-Fi/Ethernet/VPN), IPv4/IPv6
- `Region`: city, countryCode, publicIP, updatedAt（geo-IP 缓存）
- `SessionTotals`: bytesIn, bytesOut（开机累计）

## Shape
刘海岛：无边框 NSWindow 贴顶居中（`safeAreaInsets` 检测刘海，`canJoinAllSpaces`），点击展开 300–360pt 卡片；macOS 26 or later。本机数据，离线时只显速度不显地区。无账号。**地区功能需要联网**（geo-IP HTTPS 服务，按网络缓存，具体服务在 scaffold 时探针选定）。

## System hooks
全局快捷键：展开/收起详情卡片；无刘海屏的浮动胶囊回退。其余无。

## Reference
NotchNook / Atoll（刘海几何 185×32 / 220×38pt、展开 spring 动画 width 0.35s）；Stats / OtterStat（网速文本与下拉布局）。参考链接见 docs/research/design.md。

## Look
黑色刘海岛形（品类惯例，NotchShape 凹耳圆角）；展开卡片内原生 SwiftUI 控件；系统强调色画曲线和高亮 — 用户已选。

## Not in version one
- 每进程流量排行（v2）
- Wi-Fi SSID/信号强度（需定位授权弹窗，v2）
- 日/周/月历史图表与用量重置
- 阈值/IP 变更通知
- 延迟/连通性检测（ICMP/HTTP）
- 单位设置项（v1 固定自动 MB/s）
- Shortcuts/CLI 支持、付费授权

Reviewed 2026-11-06 (S-023): all four reference-panel extras — latency/Jitter,
SSID/RSSI, a connection-history heatmap, and per-process ranking — are
confirmed to stay in v2. All are reachable on macOS 27.2 (ICMP/HTTP RTT and
`nettop` need no permission; SSID/RSSI needs Location Services), but keeping
the v1 boundary avoids a permission prompt, a persistent store and a wider
data surface. macOS 27.3 supplies none of them, so this is a scope decision,
not an OS-version dependency.

## Tests to run first（研究中的 [U] 项，scaffold 后探针验证）
1. 沙盒 App 读 `NET_RT_IFLIST2`：字节增量正确、观察 1 KiB 粒度与 4 GiB 截断是否出现在本机系统版本。
2. 窗口层级 `.statusBar` vs `.mainMenuWindow`：全屏空间与多显示器上是否正确显示。
3. geo-IP 服务在本网络可达（本机装有 Clash Verge，代理可能影响结果）。
