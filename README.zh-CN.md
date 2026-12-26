# NetIsland

[English](README.md) · [官网](https://ohwald.github.io/NetIsland/)

显示在 Mac 灵动岛里的网速监控。点击胶囊查看 60 秒速度曲线、VPN 路由状态，以及正在占用带宽的应用或域名。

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

- macOS 27.3 或更高版本
- 带刘海的 MacBook（无刘海屏会自动回退为浮动胶囊）
- 从源码构建需要 Xcode 26+ / Swift 6.2（`xcrun actool` 用于生成应用图标）

## 安装

1. 从 [Releases](https://github.com/ohwald/NetIsland/releases/latest) 下载带版本号的压缩包（`NetIsland-<版本>.zip`）并解压。
2. 把 `NetIsland.app` 拖进 `Applications`（或 `~/Applications`）直接打开即可。Release 均使用 Developer ID 证书签名并经 Apple 公证，Gatekeeper 不会拦截首次启动，无需「右键打开」或 `xattr` 等绕过操作。发布包由 `tools/release.sh` 产出，未经 Apple 公证的构建会被它拒绝。

### 本地构建

`build.sh` 优先使用 Developer ID 证书签名，找不到时回退 ad-hoc 签名。如果你经常重新构建，先运行一次 `tools/make_signing_identity.sh` 生成本地稳定签名身份：macOS 把辅助功能等 TCC 授权与应用的代码签名绑定，签名稳定后无需每次构建后重新授权。

## 功能

- 灵动岛（macOS 27.3+ 的默认样式）：菜单栏原生胶囊显示实时上下行速度。点击查看 60 秒速度曲线、VPN 路由状态、连接数，以及按应用、域名、协议的流量拆解。
- 也可以显示在刘海旁：`↑x.x ↓x.x` 自动单位，等宽数字；低于 1 KB/s 时数字变暗。
- 点击展开详情卡片：约 60 秒实时上下行曲线、每接口明细（类型/IP/速度）、本次开机累计流量、公网与私网 IPv4/IPv6（点击复制）、一键重置累计。
- 快捷键 `⌥⌘N` 展开/收起，`⌘,` 打开设置。
- 设置项：速度显示口径（全部接口 / 分接口 / 跟随活跃接口）、刘海屏或主屏胶囊、强调色与深浅外观、菜单栏图标避让。
- 换网自动刷新地区（联网时）、全屏自动隐藏、多显示器手动选屏、屏幕变化自动重排。

## 权限与隐私

默认零第三方网络请求。实时速度、累计流量、VPN 分流与按应用/协议的流量拆解全部在本机计算；应用不需要账号、不做统计上报，软件包没有第三方依赖。

- **网速与累计流量**：`sysctl NET_RT_IFLIST2` 与 `getifaddrs` 读取本机网络接口计数与地址。
- **网络诊断**：本机调用 `nettop` 采样，按应用/域名/协议的流量占比完全在本机计算，与任何外部请求完全解耦，自身不访问网络。
- **公网 IP 与归属地（可选，默认关闭）**：开启后通过你自行配置的 HTTPS 接口（非固定服务商）查询公网 IPv4/IPv6 与归属地；结果按当前网络仅缓存在内存中，不写盘，离线时不发起请求。
- **对端 IP 国家拆解（可选，默认关闭）**：为远端对端 IP 解析国家归属，可使用你自带的本地 `.mmdb` 数据库文件（完全离线），或你自行配置的 HTTPS 接口。会话临时建立，结果仅缓存在内存中。
- **反向 DNS（可选，默认关闭）**：通过本机 DNS 解析器查询远端 IP 的 PTR 记录。
- **延迟探测（可选，默认关闭）**：向你自行配置的 `host:port` 目标发起 TCP 握手测量 RTT，不发送任何用户数据。
- **检查更新（可选，仅直发版）**：向项目自身的发布主机 `github.com`（`.../releases/latest/download/latest.json`）发起不带参数、不带设备标识的 HTTPS GET（自动检查每天最多一次，也可手动 ⌘U 触发），清单经编译进应用的 Ed25519 签名校验，更新包必须与你正在运行的副本出自同一签名开发者，下载更新时从同一站点拉取 zip。应用不上报任何更新统计；GitHub 会按其隐私政策记录标准 Web 访问日志（含 IP 地址）。关闭自动检查即可避免此类请求。
- **App Store 版**：不包含自更新器和网络诊断采集器（更新由 App Store 提供，网速仅来自本地接口计数）。诊断压缩包导出与 GitHub 反馈链接均由你手动触发；设置内提供隐私政策链接与 MIT 许可证全文查看。
- **窗口位置**：`CGWindowListCopyWindowInfo` 只读取窗口 bounds / layer / number，不读取标题或内容。
- **用量记录**：本地一个文件，每天一行（日期与收发字节数），不含地址、网络名称或应用名称。
- **通知（可选）**：仅当你在设置里开启某项提醒时才请求；通知在本地生成，不经过任何推送服务器。
- **定位服务（可选）**：仅当你开启「Wi-Fi 信号详情」并主动要求显示网络名称时才请求；应用只请求授权，绝不读取你的位置。
- **辅助功能**：应用启动时绝不请求。菜单栏图标避让（默认开启）与溢出隐藏用它读取菜单栏图标的位置（frame）；可在设置中授权，或关闭这两项功能。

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
