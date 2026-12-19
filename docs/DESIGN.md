# Design plan

NetIsland design per mac-design. Done 2026-11-03. Tokens: `design/DESIGN-SYSTEM.md`.

## Archetype
Overlay notch island (one always-on borderless surface pinned top-center) + a Settings window.
No sidebar, no document window. The toolbar/sidebar rules apply to Settings only.

## Information architecture
Two states, no navigation:
1. **Flanks** (collapsed): ↓download left of the notch, ↑upload right —
   native menu-bar ink, the notch itself never painted over. Hovering
   materializes the black wing leftward to open the 56 pt region slot
   beside ↓ (the hardware notch itself stays clear).
2. **Card** (expanded, click): graph, interface rows, region, public IP,
   totals.
No pages, at most one level.

## Command map
| Action | Surface | Shortcut |
| --- | --- | --- |
| Expand / collapse card | click island, click again | global ⌥⌘N |
| Collapse card | Escape (island window key monitor) | Esc |
| Quit | Dock menu + App menu | ⌘Q |
| Settings | App menu | ⌘, |

No other menus in v1: the island is not a menu-bar extra; there is no status item menu.

## Empty states
- Island before first poll: island does not render yet (no placeholder flash).
- Card graph < 60 s: partial curve, never a blank card.
- Region unknown / offline: region omitted, speeds stay.
- No non-hidden interfaces: one quiet row "No active interfaces".

## Feeling
**Calm glance.** The flanks are silent native text: no animation, one 1 Hz
value change with a numeric roll only. Hover materializes the island as a
width wipe out of the notch (spring, response 0.3). The card pull-out is
the signature animated moment (spring response 0.4, damping 0.82, staged
content bloom); collapse retracts as one piece in 0.35 s. The graph flows
continuously while the card is open. No loops or pulses in the collapsed
state, nothing that costs battery.

## System island (Live Activities) — S-038, decided 2026-11-30

背景：macOS 27.3 起系统原生托管第三方 Live Activities —— 多数 Mac 显示为
菜单栏 pill，OLED MacBook Pro 渲染进真·灵动岛（系统弹簧、系统边距）。
我们的 NSPanel 岛是同一视觉语言的自绘实现。调研与证据：
`docs/research/system-island-adaptation.md`（含来源链接与本机实测）。

### 决策 1：双轨并存，NSPanel 岛仍是主表面
- 判断依据：系统 Live Activity 有硬限制 —— 单活动 ≤ 8h、数据 ≤ 4KB、
  widget 进程无网络、宿主门禁 macOS 27.3；而本 app 支持 26.0+，卡片承载
  图表/明细/复制等全部交互，系统 compact/expanded 放不下。
- 取舍：接受"两套渲染代码"的维护成本，换取全机型覆盖与完整交互；
  系统岛是增强（Settings 开关，默认关），不是替代。不做"到期自动
  re-request 保活"——8h 后活动消失由 NSPanel 兜底更符合"calm glance"，
  保活等 beta 实测 request 行为后再议。

### 决策 2：一个读数，绝不同时两个
- 背景：macpip 的开发者忠告 —— 菜单栏 app 自家读数旁再挂系统 pill 是
  重复入口。
- 实现：开关打开时收起态双翼渲染空（`systemIslandActive`），且整个
  panel 对鼠标透明（`passThroughAll`）—— 系统 pill 和其背后的图标保持
  可点。展开卡片永远收回鼠标：卡片是系统岛没有的能力，⌥⌘N 与
  Settings/Quit 入口不丢。
- 取舍：不 orderOut 整个 panel —— 那会连卡片、热键展开、快照一起丢；
  渲染空 + 点击穿透保留全部既有能力，代价只是多一个状态位。

### 决策 3：开关即开即生效
- 背景：原实现只写 UserDefaults，重启才生效 —— 违反 Craft（即时响应）。
- 实现：Toggle onChange → seam activate/deactivate + model 状态位；
  启动时从 store 恢复。seam 的 activate 不再读 store（避免读到旧值）。

### 决策 4：change-only 更新
- 判断依据：HIG "只在内容真正变化时更新"；品类第一卸载原因是常驻
  动画/耗电。1 Hz 采样不变，但相同 payload 不跨 seam、不触发 widget
  重绘。Mac 本地 update 节流无文档 [U]，beta 实测 Energy 后再定是否
  进一步降频。

### 决策 5：扩展入口走系统正门
- 背景：手工组装的 .appex（Mach-O bundle，无 _main）从未被 pluginkit
  发现（本机实测；对照 Tailscale 已注册扩展：MH_EXECUTE + LC_MAIN）。
- 实现：`@main WidgetBundle` + `-emit-executable` 链接 +
  `NSExtensionPrincipalClass` 兜底 + `LSMinimumSystemVersion 27.3`。
- 取舍：保留 build.sh 手工组装（无 Xcode 工程是本仓库的约定），不引入
  xcodebuild；若 beta 实测系统仍拒绝托管自签扩展，再评估 Apple
  Development 证书（见调研的分水岭测试）。

### 不做（明确出界）与系统岛内容边界
- 不降低 27.3 运行时门禁（27.2 菜单栏的第三方 pill 来自 iPhone
  Mirroring，Mac API 确实 27.3 才有）。
- **不复用 596 pt 的 NSPanel 详情卡片**做系统岛 expanded：系统岛是 84–160 pt
  动态高度的速览表面（44 pt 外圆角、环绕摄像头、无 32 pt 额头、至多 1 个交互控件、
  不暴露公网 IP / MAC 等敏感地址）。
- **单位按方向拆开**（`downValue`/`downUnit` + `upValue`/`upUnit`）：compact 用
  HIG 建议的短单位（`↓ 18.6M` | `↑ 3.1K`）保持左右等宽贴紧摄像头；expanded 用完整
  分向单位（`↓ 18.6 MB/s` / `↑ 3.1 KB/s`）。
- **Expanded 聚焦纯网络情报（4 组可切换视图 + 连接数 + 内联重置确认）**（见 `design/screens/liveActivity.elyx`）：
  不放 CPU/内存等无关系统指标；`.center` 标明链路媒介（`Wi-Fi` / `Ethernet` /
  `5G Hotspot` 计费告警 + `VPN` 标识），底部同心内嵌区（30 pt 圆角）上排常驻 60 s
  速率折线 + 延迟与**活跃连接数**（`24 ms · 48 conn` / `18–31 ms ±3`）+ `Reset` 控件，
  下排按单维度呈现（严格守住 160 pt 高度上限），支持 4 种网络占比视图切换：
  1. **VPN 分流 & 区域占比**：`VPN · utun4` 分流占比 + 最近访问 IP 区域分段条；
  2. **按应用流量占比**：Top 应用流量分段占比条（如 `Chrome 48%` / `Xcode 29%`）；
  3. **按域名流量占比**：Top 域名流量分段占比条（支持锁屏隐藏敏感域名）；
  4. **访问协议占比**：`QUIC / H3`、`TLS / H2`、`DNS / Other` 分段占比条；
  点击 `Reset` 后下排就地变形为 **“是否重新开始统计？”**（`Cancel` / `Reset`）内联
  确认，不弹模态窗、不遮挡实时网速；深度明细/复制/设置/退出留在 NSPanel 卡片。
