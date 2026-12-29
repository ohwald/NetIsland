# NetIsland

[English](README.md) · [官网](https://ohwald.github.io/NetIsland/)

显示在 Mac 菜单栏里的网速监控，以系统实时活动胶囊呈现。点击胶囊打开面板：最近一分钟的速度曲线、流量拆解、每个接口的地址与速度、你的用量与地址，以及应用的设置和退出。

## 界面一览

截图使用 RFC 5737 / 3849 文档保留地址，不含任何真实 IP、MAC 或位置。

#### 灵动岛 · compact 态

![灵动岛 compact 态：纯黑胶囊中速度分列摄像头开孔两侧](site/shots/zh/island-compact.png)

#### 灵动岛 · 展开态

![灵动岛展开态：黑色卡片显示应用名、地区与实时曲线](site/shots/zh/island-expanded.png)

#### 没有灵动岛的 Mac · 菜单栏实时活动

![普通 Mac 菜单栏：右侧的深色实时活动小胶囊](site/shots/zh/menubar-activity.png)

> 以上三张为规格示意图，依据 Apple 支持文档与 macOS 27.3 灵动岛视觉规格（Tech Talk 111467、HIG）绘制，并非系统实拍。胶囊为纯黑无描边、与屏幕居中、顶部留间隙；摄像头开孔偏右，菜单栏保持连续，展开态带柔和投影。速度、地区与地址均为示例数据。

#### 胶囊面板

| 一般情况 | App Store 版 | 全部内容同时出现 |
| :---: | :---: | :---: |
| ![胶囊面板：速度、曲线、接口、用量、地址](site/shots/zh/panel.png) | ![胶囊面板：没有流量拆解页签](site/shots/zh/panel-route.png) | ![胶囊面板：六个接口、延迟与 Wi-Fi 详情](site/shots/zh/panel-full.png) |

> 由应用按固定的示例状态自行绘制。面板是系统自己的弹出层，任何应用都无法截取，真实表面由系统绘制。左图是一台连着 Wi-Fi 的 Mac 平时看到的样子，高 690 pt；中图是 App Store 版，没有按应用的流量拆解，也就没有页签；右图是六个接口、公网地址、延迟、连接数和 Wi-Fi 详情同时出现的样子。想自己画一遍：`SNAPSHOT_LANG=zh-Hans APP_SNAPSHOT_PAGES=panel tools/snap.sh`。

#### 设置（浅色 / 深色）

| 浅色 | 深色 |
| :---: | :---: |
| ![浅色设置](site/shots/settings-light.png) | ![深色设置](site/shots/settings-dark.png) |

## 系统要求

- macOS 27.3 或更高版本
- 从源码构建需要 Xcode 27.3 / Swift 6.2（`xcrun actool` 用于生成应用图标，SDK 需带 Mac 实时活动 API）

## 安装

1. 从 [Releases](https://github.com/ohwald/NetIsland/releases/latest) 下载带版本号的压缩包（`NetIsland-<版本>.zip`）并解压。
2. 把 `NetIsland.app` 拖进 `Applications`（或 `~/Applications`）直接打开即可。Release 均使用 Developer ID 证书签名并经 Apple 公证，Gatekeeper 不会拦截首次启动，无需「右键打开」或 `xattr` 等绕过操作。发布包由 `tools/release.sh` 产出，未经 Apple 公证的构建会被它拒绝。

### 本地构建

`build.sh` 优先使用 Developer ID 证书签名，找不到时回退 ad-hoc 签名。如果你经常重新构建，先运行一次 `tools/make_signing_identity.sh` 生成本地稳定签名身份：macOS 把定位等 TCC 授权与应用的代码签名绑定，签名稳定后无需每次构建后重新授权。

### 更新

应用每天至多自动检查一次 GitHub Releases 上的签名更新，也可以用 **检查更新**（⌘U）。任何更新在安装前都要用编译进应用的 Ed25519 公钥校验签名，且必须与你正在运行的副本出自同一签名开发者：不用 Sparkle，没有任何统计上报；详见 `docs/RELEASE.md`。

发布包由 `tools/release.sh` 产出，未经 Apple 公证的构建会被它拒绝，所以 Releases 页面上的每个压缩包都能直接打开。

## 功能

- **胶囊**：菜单栏里的实时上下行速度，是一个系统实时活动，自动单位、等宽数字。断网时显示 **离线**。网络发生变化后的三秒内改报变化：*已恢复*、新的网络类型、计量网络上的橙色 **热点**、VPN 断开，或 Wi-Fi 的新名称（后两项默认关闭）。
- **面板**（点击胶囊）：上下行速度与最近一分钟的峰值；网络与归属地；60 秒曲线；按路由、应用、域名、协议的流量拆解；每个接口一行，列出地址和当前速度；本次流量与清零；今日、本周、本月用量；IPv4、IPv6、公网和 MAC 地址（点击即可拷贝），以及开启后的 Wi-Fi 信号。最底下是 **设置** 和 **退出**，因为胶囊自己没有菜单。
- 它一直在：系统会在 8 小时后结束实时活动，NetIsland 提前 15 分钟换一颗新的；系统弄丢了它，它会回来。电脑睡眠时系统不接受申请，所以你回来唤醒或解锁的那一刻，它会立刻再申请一次。如果你连续两次移除它，它就不再自动出现，可在「设置 › 显示」里重新显示。
- `⌘,` 打开设置。在访达或聚焦搜索里再次打开 NetIsland，也会打开设置。
- 设置：速率单位、刷新间隔、胶囊通报哪些变化、强调色与深浅外观、登录时启动、本地通知，以及下面列出的可选网络服务。
- 换网自动刷新归属地。全屏应用盖住胶囊所在的屏幕时暂停采样，睡眠之后也从暂停处重新开始。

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
- **窗口位置**：`CGWindowListCopyWindowInfo` 只读取窗口 bounds / layer / number，用来判断全屏应用是否盖住了胶囊；不读取标题或内容。
- **用量记录**：本地一个文件，每天一行（日期与收发字节数），不含地址、网络名称或应用名称。
- **通知（可选）**：仅当你在设置里开启某项提醒时才请求；通知在本地生成，不经过任何推送服务器。
- **定位服务（可选）**：仅当你开启 Wi-Fi 网络名称时才请求，无论是在信号详情里，还是在胶囊的「Wi-Fi 名称变化」提醒里。没有它，macOS 不会把 Wi-Fi 名称交给任何应用。应用只请求授权，绝不读取你的位置。
- **辅助功能**：从不请求。应用不读取任何其他应用的界面。

## 从源码构建

```sh
git clone https://github.com/ohwald/NetIsland.git
cd NetIsland
./build.sh          # 构建并安装到 ~/Applications/NetIsland.app
./build.sh --open   # 安装后重启应用
```

`build.sh` 用 `swift build -c release` 编译，组装 `.app`（图标由 `tools/make_icon.sh` 从 `Icon/AppIcon.icon` 自动生成），把胶囊的扩展也构建进去，并做本地代码签名。设置 `SIGN_IDENTITY` 可指定签名证书；未指定时自动探测，找不到则用 ad-hoc 签名。

打 dmg：

```sh
tools/make_dmg.sh   # 产出 dist/NetIsland-<版本>.dmg
```

## 开发

```sh
swift test --disable-sandbox --scratch-path ~/Library/Developer/NetIsland/test-build
tools/selftest.sh             # 应用的真实功能，在一份密闭副本上运行
tools/check-strings.sh        # 两份词条表的键一致
tools/grid-lint.sh            # 间距落在网格上
SNAPSHOT_LANG=zh-Hans APP_SNAPSHOT_PAGES=panel tools/snap.sh   # 离屏绘制面板
node tools/check-site.js       # 网站文案与设计规则检查
node tools/check-i18n.js       # 语言切换
node tools/check-browser.mjs   # 布局、点击目标、减少动态（--axe 加跑 axe-core）
```

`NetIslandKit` 是纯逻辑层（不依赖 SwiftUI / AppKit），单测覆盖流量增量、格式化、胶囊的提醒规则、续期时间表和载荷预算；`NetIsland` 是应用层，`Sources/NetIsland/ActivityPanel/` 是胶囊的面板，同一份源码既编进应用也编进扩展。`ActivityKit/` 驱动系统胶囊，`build.sh` 只在 SDK 带 Mac 实时活动 API 时才把它编进来，没有它的二进制会拒绝运行。其余见 `ARCHITECTURE.md`。

## 许可

[MIT](LICENSE) © 2026 ohwald
