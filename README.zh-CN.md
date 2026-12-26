# NetIsland

[English](README.md) · [官网](https://ohwald.github.io/NetIsland/)

MacBook 刘海区的常驻网速监控。收起态一眼看到上传/下载速度和所在地区，点击展开完整网络详情。

## 界面一览

截图使用 RFC 5737 / 3849 文档保留地址，不含任何真实 IP、MAC 或位置。

#### 灵动岛 · compact 态

![灵动岛 compact 态：纯黑胶囊中速度分列摄像头开孔两侧](site/shots/zh/island-compact.png)

#### 灵动岛 · 展开态

![灵动岛展开态：黑色卡片显示应用名、地区与实时曲线](site/shots/zh/island-expanded.png)

#### 没有灵动岛的 Mac · 菜单栏实时活动

![普通 Mac 菜单栏：右侧的深色实时活动小胶囊](site/shots/zh/menubar-activity.png)

> 以上三张为规格示意图，依据 Apple 支持文档与 macOS 27.3 灵动岛视觉规格（Tech Talk 111467、HIG）绘制。胶囊为纯黑无描边、与屏幕居中、顶部留间隙；摄像头开孔偏右，菜单栏保持连续，展开态带柔和投影。本机为 macOS 27.2.1，系统 Live Activity 需 27.3+ 才激活，因此不是系统实拍；速度、地区与地址均为示例数据。

#### 收起态（app 真实渲染）

![刘海收起态：黑色岛显示实时速度与地区](site/shots/island.png)

#### 详情卡片

![详情卡片：实时曲线、接口明细、累计流量与地址](site/shots/card.png)

#### 设置（浅色 / 深色）

| 浅色 | 深色 |
| :---: | :---: |
| ![浅色设置](site/shots/settings-light.png) | ![深色设置](site/shots/settings-dark.png) |

## 系统要求

- macOS 26.0 或更高版本
- 带刘海的 MacBook（无刘海屏会自动回退为浮动胶囊）
- 从源码构建需要 Xcode 26+ / Swift 6.2（`xcrun actool` 用于生成应用图标）

## 安装（dmg）

1. 从 [Releases](https://github.com/ohwald/NetIsland/releases/latest) 下载 `NetIsland-0.1.dmg`。
2. 打开 dmg，把 `NetIsland.app` 拖进 `Applications`。
3. 首次打开若被 Gatekeeper 拦截，按下方说明处理一次。

### 关于签名

本项目的 dmg 使用本机自签名证书打包，没有 Developer ID 签名，也未做公证，macOS 会提示「无法打开，因为无法验证开发者」。两种处理方式：

- 在 Finder 中**右键点击** `NetIsland.app` → **打开** → 在弹窗里再点「打开」（只需一次）；
- 或在终端执行 `xattr -cr /Applications/NetIsland.app`。

之后即可正常双击启动。这是免费分发的 macOS 应用的常见限制；若需要双击即装，需要 Apple Developer 账号做签名与公证。

## 功能

- 刘海收起态常驻：`↑x.x ↓x.x` 自动单位 + 地区，等宽数字；低于 1 KB/s 时数字变暗。
- 点击展开详情卡片：约 60 秒实时上下行曲线、每接口明细（类型/IP/速度）、本次开机累计流量、公网与私网 IPv4/IPv6（点击复制）、一键重置累计。
- 快捷键 `⌥⌘N` 展开/收起，`⌘,` 打开设置。
- 设置项：速度显示口径（全部接口 / 分接口 / 跟随活跃接口）、刘海屏或主屏胶囊、强调色与深浅外观、菜单栏图标避让。
- 换网自动刷新地区（联网时）、全屏自动隐藏、多显示器手动选屏、屏幕变化自动重排。
- macOS 27.3+ 可选把速度显示到系统灵动岛（Live Activity）。

## 权限与隐私

网速在本机计算。应用不需要账号、也不做统计上报，软件包没有第三方依赖。

- **网速与累计流量**：`sysctl NET_RT_IFLIST2` 与 `getifaddrs` 读取本机网络接口计数与地址。
- **地区与公网 IP**：联网时向 `https://ipwho.is/` 发起一次无参数的 HTTPS GET；结果按当前网络缓存在内存中，不写盘，失败或离线时不发起请求。
- **后台网络诊断（可选，仅直发版）**：开启时（GitHub 版默认开启，可在「设置 → 通用 → 后台网络诊断」关闭）每 5 秒在本机调用 `nettop` 计算按应用/协议/域名的流量占比；向 `1.1.1.1:443`（不可用时回退 `223.5.5.5:443`）发起 TCP 握手测量延迟（不发送用户数据）；并向 `https://ipwho.is/<对端IP>` 查询最活跃远端 IP 的国家归属（每轮最多查询 4 个新 IP，仅缓存在内存中）。关闭该开关会立即停止 nettop 轮询、延迟测试和对端 IP 查询。App Store 版不编译这部分代码。
- **检查更新（仅直发版）**：向 `github.com`（`.../releases/latest/download/latest.json`）发起不带参数、不带设备标识的 HTTPS GET（自动检查每天最多一次，也可手动 ⌘U 触发），下载更新时从同一站点拉取 zip。应用不上报任何更新统计；GitHub 会按其隐私政策记录标准 Web 访问日志（含 IP 地址）。关闭自动检查即可避免此类请求。
- **App Store 版**：不包含自更新器和后台网络诊断采集器（更新由 App Store 提供，网速仅来自本地接口计数）。诊断压缩包导出与 GitHub 反馈链接均由你手动触发；设置内提供隐私政策链接与 MIT 许可证全文查看。
- **窗口位置**：`CGWindowListCopyWindowInfo` 只读取窗口 bounds / layer / number，不读取标题或内容。
- **辅助功能**：仅在开启「菜单栏图标避让」时才请求，用于读取菜单栏图标的位置（frame）。

## 从源码构建

```sh
git clone https://github.com/ohwald/NetIsland.git
cd NetIsland
./build.sh          # 构建并安装到 ~/Applications/NetIsland.app
./build.sh --open   # 安装后重启应用
```

`build.sh` 用 `swift build -c release` 编译，组装 `.app`（图标由 `tools/make_icon.sh` 从 `Icon/AppIcon.icon` 自动生成），并做本地代码签名。设置 `SIGN_IDENTITY` 可指定签名证书；未指定时自动探测，找不到则用 ad-hoc 签名。

打 dmg：

```sh
tools/make_dmg.sh   # 产出 dist/NetIsland-<版本>.dmg
```

## 开发

```sh
swift test --disable-sandbox --scratch-path ~/Library/Developer/NetIsland/test-build
tools/selftest.sh
node tools/check-site.js       # 网站文案与设计规则检查
node tools/check-i18n.js       # 语言切换
node tools/check-browser.mjs   # 布局、点击目标、减少动态（--axe 加跑 axe-core）
```

`NetIslandKit` 是纯逻辑层（不依赖 SwiftUI / AppKit），单测覆盖流量增量、格式化、几何与菜单栏避让判定；`NetIsland` 是应用层。`ActivityKit/` 是 macOS 27.3+ 系统灵动岛的可选 overlay，由 `build.sh` 探测 SDK 后决定是否编入，详见该目录 README。

## 许可

[MIT](LICENSE) © 2026 ohwald
