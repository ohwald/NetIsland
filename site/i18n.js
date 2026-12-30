// NetIsland site copy. English is the default; Chinese is opt-in via the
// header button. The strings below are static, authored constants — no user
// input ever reaches innerHTML here.
//
// The dictionaries must cover every `data-i18n` / `data-i18n-alt` key in
// index.html, plus `title`, `desc` and `toggle`. tools/check-i18n.js
// asserts that completeness, and tools/check-site.js asserts that every
// dictionary key is used by the page. The demo scenario copy and the
// everyday-macOS sentences are rendered by app.js, so they live in the
// DEMO and EDGES tables here (not in EN/ZH, which hold page text only).

(function () {
  'use strict';

  var EN = {
    'meta.title': 'NetIsland: Network Speed in the macOS Dynamic Island',
    'meta.description': 'Live download and upload speeds in the MacBook Dynamic Island, or as a Live Activity capsule in the menu bar on every other Mac. Click the capsule for the 60-second chart, each interface, and your usage. Free on the Mac App Store.',

    'skip': 'Skip to content',
    'nav_features': 'Features',
    'nav_demo': 'Live demo',
    'nav_install': 'Download',

    'hero_line1': 'Network speed',
    'hero_line2': 'in the MacBook Dynamic Island.',
    'hero_context': 'Native to the MacBook Dynamic Island and macOS Live Activities: glanceable download and upload speeds in the island, or a Live Activity capsule in the menu bar on every other Mac. Click the capsule for the 60-second chart, each interface\'s speed, and today\'s, this week\'s and this month\'s usage.',
    'hero_cta': 'Download on the Mac App Store',
    'hero_source': 'GitHub',
    'hero_req': 'Free on the Mac App Store · Open source (MIT) · macOS 27.3 or later',

    'card_down': 'Download',
    'card_up': 'Upload',
    'card_peak': 'Peak 19.4 MB/s',
    'card_session': 'This session',
    'card_bearer': 'Wi-Fi · Example-WiFi',
    'card_region': 'Springfield · US',
    'card_route': 'Direct',
    'card_wifichip': 'Wi-Fi · 5 GHz',
    'lg_down': 'Down',
    'lg_up': 'Up',
    'axis_now': 'Now',
    'mb_app': 'Finder',
    'mb_file': 'File',
    'mb_edit': 'Edit',
    'mb_view': 'View',

    'n2_heading': 'The network changes, the capsule says so for three seconds.',
    'n2_intro': 'When your network changes, the capsule swaps its speeds for a word, then goes back to the numbers.',
    'n_word_rec': 'Recovered',
    'n_desc_rec': 'The connection came back.',
    'n_word_hot': 'Hotspot',
    'n_desc_hot': 'The new network is a metered personal hotspot.',
    'n_word_vpn': 'VPN Dropped',
    'n_desc_vpn': 'The VPN tunnel went away.',
    'n2_defaults': 'Recovered and Hotspot are on by default; VPN Dropped is off by default. A Wi-Fi network name change is its own notice, also off by default.',
    'n2_menubar': 'On a Mac without a Dynamic Island, the same capsule runs as a Live Activity in the menu bar.',
    'alt.menubar': 'Live macOS 27.3 menu bar screenshot showing NetIsland\'s black capsule reading ↓ 21 K ↑ 42 K beside system controls',

    'c_n1k': 'Every second',
    'c_n1': 'Decimals flicker nonstop',
    'c_n2k': 'Changing width',
    'c_n2': 'Nearby menu-bar icons keep shifting',
    'c_n3k': 'Cluttered bar',
    'c_n3': 'Duplicate readouts fight for space',
    'p2_second': '<strong>Typical network monitors</strong> constantly draw your eye to the top of the screen while you work.',
    'c_r1k': 'Fixed width',
    'c_r1v': 'Tabular figures in a fixed width, so nothing next to it moves',
    'c_r2k': 'Interval',
    'c_r2v': 'Digits change once per refresh interval: 1, 3, or 5 s, the pace you pick in Settings',
    'c_r3k': 'One readout',
    'c_r3v': 'One capsule, one set of numbers, never two',
    'p2_context': '<strong>NetIsland on macOS 27.3 (live screenshot):</strong> readable at a glance, still while traffic holds flat, and responsive the moment your connection changes.',
    'alt.pill': 'Live macOS 27.3 menu bar screenshot showing NetIsland\'s black capsule reading ↓ 21 K ↑ 42 K beside system controls',

    'p4_heading': 'Click the capsule for everything else.',
    'p4_intro': 'Download and upload with the minute\'s peak, the network and its region, and the 60-second chart. This session\'s traffic with a reset, today\'s, this week\'s and this month\'s usage, and your IPv4, IPv6, public and MAC addresses (click one to copy). The GitHub build adds traffic breakdowns by route, app, domain and protocol.',
    'p4_cap1': 'A typical Mac.',
    'p4_cap2': 'The App Store build: no per-app breakdown.',
    'p4_cap3': 'The GitHub build with every section at once.',
    'alt.panel1': 'The capsule\'s panel: download and upload with the minute\'s peak, the 60-second chart, interfaces, usage and addresses',
    'alt.panel2': 'The panel in the App Store build: the same sections without the breakdown tabs',
    'alt.panel3': 'The panel in the GitHub build: six interfaces, latency probe and Wi-Fi details',

    'p5_heading': 'Built for your network. Nothing else.',
    'p5_lead': 'No CPU thermometers, RAM dials, or fan widgets. Every feature stays focused on your connection.',
    'f_capsule_t': 'The capsule',
    'f_capsule_d': 'Live upload and download in automatic units with tabular figures, fixed width. Offline while the network is down. After a network change it says the news for three seconds: Recovered, the new network\'s kind (Wi-Fi, Ethernet, or an orange Hotspot on a metered one), VPN Dropped, or a Wi-Fi network\'s new name.',
    'f_panel_t': 'The panel',
    'f_panel_d': 'Click the capsule: download and upload with the minute\'s peak, the network and its region, the 60-second chart, and a row per interface with its address and what it carries. It also shows this session\'s traffic with a reset, today\'s, this week\'s and this month\'s usage, your IPv4, IPv6, public and MAC addresses (click one to copy), and the Wi-Fi signal when it is on.',
    'f_stays_t': 'It stays',
    'f_stays_d': 'The capsule is replaced a quarter of an hour before the system\'s eight-hour limit ends it, and comes back when the system loses it. After sleep it is asked for again the moment you return. Remove it twice in a row and it stays away until Settings &gt; Display brings it back. Sampling pauses while a fullscreen app covers the capsule\'s display, and after a sleep.',
    'f_settings_t': 'Settings',
    'f_settings_d': 'Speed unit, refresh interval (1, 3, or 5 s), which changes the capsule announces, accent and appearance, launch at login, local notifications, and the optional network services.',
    'f_privacy_t': 'Private by default',
    'f_privacy_d': 'Zero third-party requests by default, no account, no analytics. Accessibility is never requested. Location Services is asked for only if you turn on the Wi-Fi network name; the app never reads your location. Usage history is one local file with one row per day.',
    'f_editions_t': 'Two editions',
    'f_editions_d': 'The Mac App Store build is sandboxed and updates from the App Store; it has no self-updater and no network diagnostics sampler. The GitHub release is a Developer ID signed, Apple notarized zip. It adds the breakdowns from a local nettop sample, which stay on by default. It also adds the optional services public IP and region, peer IP country, reverse DNS, and a latency probe, which are off by default. Its self-updater checks at most once a day, and every update is verified against an Ed25519 signature compiled into the app.',

    'p6_heading': 'Everyday macOS behavior',
    'p6_intro': 'What NetIsland does during everyday macOS moments:',
    'e_full_t': 'Fullscreen video',
    'e_crowd_t': 'Crowded menu bar',
    'e_sleep_t': 'Sleep and wake',
    'e_off_t': 'Going offline',

    'wb_title': 'Try the capsule live',
    'wb_sub': 'Pick a common network situation to see the capsule and the expanded island respond.',
    'wb_scene_label': 'Network scenario (interactive sample)',
    'sc_wifi': 'Wi-Fi browsing',
    'sc_vpn': 'Full VPN download',
    'sc_hotspot': '5G hotspot',
    'sc_off': 'Offline',
    'wb_cap_label': 'The capsule (interactive sample)',

    'p8_heading': 'Download NetIsland',
    'p8_store_note': 'The Mac App Store edition is the primary download: free, sandboxed, and updated through the App Store.',
    'p8_gh_h': 'GitHub release',
    'p8_gh_p': 'A Developer ID signed, Apple notarized zip that opens with no Gatekeeper workaround. It adds a self-updater, checked at most once a day or with Check for Updates (⌘U); every update is verified against an Ed25519 signature compiled into the app. It also adds the traffic breakdowns by route, app, domain and protocol from a local nettop sample, which stay on by default, and the optional network services: public IP and region, peer IP country, reverse DNS, and a latency probe. Those optional services are off by default.',
    'p8_download': 'Download latest .zip',
    'p8_build_h': 'Build from source',
    'p8_build_p': 'Clone the repository and run <code>./build.sh</code>; it builds, signs, and installs <code>NetIsland.app</code> into <code>~/Applications</code>.',
    'p8_editions': 'Both editions show the same capsule and panel. The store build is sandboxed with no self-updater and no network diagnostics sampler; the GitHub build adds the breakdowns, which stay on by default, and the optional services, which are off by default.',
    'copy_cmd': 'Copy',

    'footer_privacy': 'Privacy'
  };

  var ZH = {
    'meta.title': 'NetIsland：MacBook 灵动岛里的网速',
    'meta.description': '实时上下行网速常驻 MacBook 灵动岛；没有灵动岛的 Mac 上则以菜单栏实时活动胶囊运行。轻点胶囊查看 60 秒曲线、每个接口的速度与用量。Mac App Store 免费。',

    'skip': '跳到正文',
    'nav_features': '功能',
    'nav_demo': '实时演示',
    'nav_install': '下载',

    'hero_line1': '网络速度',
    'hero_line2': '常驻 MacBook 灵动岛。',
    'hero_context': '原生适配 MacBook 灵动岛与 macOS 实时活动：灵动岛中一眼可读的上下行速度；在其他 Mac 上则是菜单栏里的实时活动胶囊。轻点胶囊查看 60 秒曲线、每个接口的速度，以及今日、本周与本月的用量。',
    'hero_cta': '在 Mac App Store 下载',
    'hero_source': 'GitHub',
    'hero_req': 'Mac App Store 免费 · 开源（MIT）· 需要 macOS 27.3 或更高版本',

    'card_down': '下载',
    'card_up': '上传',
    'card_peak': '峰值 19.4 MB/s',
    'card_session': '本次',
    'card_bearer': 'Wi-Fi · Example-WiFi',
    'card_region': 'Springfield · US',
    'card_route': '直连',
    'card_wifichip': 'Wi-Fi · 5 GHz',
    'lg_down': '下行',
    'lg_up': '上行',
    'axis_now': '现在',
    'mb_app': '访达',
    'mb_file': '文件',
    'mb_edit': '编辑',
    'mb_view': '显示',

    'n2_heading': '网络一变，胶囊先说三秒。',
    'n2_intro': '网络变化时，胶囊会用一个词代替速度，三秒后回到数字。',
    'n_word_rec': '已恢复',
    'n_desc_rec': '网络恢复了连接。',
    'n_word_hot': '5G 热点',
    'n_desc_hot': '新网络是按流量计费的个人热点。',
    'n_word_vpn': 'VPN 已断开',
    'n_desc_vpn': 'VPN 隧道断开了。',
    'n2_defaults': '「已恢复」与「5G 热点」默认开启；「VPN 已断开」默认关闭。Wi-Fi 网络名称变更是另一条提醒，同样默认关闭。',
    'n2_menubar': '在没有灵动岛的 Mac 上，同一颗胶囊以菜单栏实时活动的形式运行。',
    'alt.menubar': 'macOS 27.3 菜单栏实拍：NetIsland 黑色胶囊显示 ↓ 21 K ↑ 42 K，位于系统图标旁',

    'c_n1k': '每秒刷新',
    'c_n1': '小数位不停地跳动',
    'c_n2k': '宽度变化',
    'c_n2': '旁边的菜单栏图标不断被挤动',
    'c_n3k': '菜单栏拥挤',
    'c_n3': '重复的读数互相抢位置',
    'p2_second': '<strong>常见的网速监控</strong>在你工作时不断把视线引向屏幕顶部。',
    'c_r1k': '宽度固定',
    'c_r1v': '等宽数字加固定宽度，不会挤动旁边的图标',
    'c_r2k': '刷新间隔',
    'c_r2v': '数字按你选的刷新间隔更新：1、3 或 5 秒，在设置里选择',
    'c_r3k': '只有一个读数',
    'c_r3v': '一颗胶囊、一组数字，绝无重复',
    'p2_context': '<strong>NetIsland 在 macOS 27.3 上的实拍截图：</strong>一眼可读，流量平稳时保持不变，网络变化时立即响应。',
    'alt.pill': 'macOS 27.3 菜单栏实拍：NetIsland 黑色胶囊显示 ↓ 21 K ↑ 42 K，位于系统图标旁',

    'p4_heading': '轻点胶囊，其余一目了然。',
    'p4_intro': '下载与上传速度、本分钟峰值、网络与归属地，以及 60 秒曲线。本次流量的清零按钮、今日、本周与本月的用量，以及 IPv4、IPv6、公网与 MAC 地址（点击即复制）。GitHub 版还提供按路由、应用、域名与协议的流量拆解。',
    'p4_cap1': '一台常见的 Mac。',
    'p4_cap2': 'App Store 版：没有按应用拆解。',
    'p4_cap3': 'GitHub 版的全部版块。',
    'alt.panel1': '胶囊面板：下载与上传速度、分钟峰值、60 秒曲线、接口、用量与地址',
    'alt.panel2': 'App Store 版面板：相同版块，没有拆解页签',
    'alt.panel3': 'GitHub 版面板：六个接口、延迟探测与 Wi-Fi 详情',

    'p5_heading': '只关注你的网络，别无其他。',
    'p5_lead': '没有 CPU 温度计、内存表盘或风扇小部件，每个功能都只围绕你的连接。',
    'f_capsule_t': '胶囊',
    'f_capsule_d': '实时上下行速度，自动单位、等宽数字、固定宽度。断网时显示已离线。网络变化后用三秒说出消息：已恢复、新网络的类型（Wi-Fi、以太网，或计费热点上的橙色 5G 热点）、VPN 已断开，或 Wi-Fi 的新名称。',
    'f_panel_t': '面板',
    'f_panel_d': '轻点胶囊：下载与上传速度及分钟峰值、网络与归属地、60 秒曲线、每个接口一行并显示地址与当前状态、本次流量与清零、今日、本周与本月的用量，以及 IPv4、IPv6、公网与 MAC 地址（点击即复制）；开启时还有 Wi-Fi 信号。',
    'f_stays_t': '持续在位',
    'f_stays_d': '胶囊会在系统八小时时限结束前一刻钟被替换，系统收回后也会重新出现。睡眠唤醒回来的第一时间会重新请求。连续两次手动移除后它会保持隐藏，直到在设置的显示页重新打开。全屏应用盖住胶囊显示时采样暂停，睡眠后同样暂停。',
    'f_settings_t': '设置',
    'f_settings_d': '速度单位、刷新间隔（1、3 或 5 秒）、胶囊播报哪些变化、强调色与外观、登录时启动、本地通知，以及可选的网络服务。',
    'f_privacy_t': '默认保护隐私',
    'f_privacy_d': '默认零第三方请求，无账号、无分析。绝不请求辅助功能。只有开启 Wi-Fi 网络名称时才会请求定位服务；应用绝不读取你的位置。用量记录是本机一个每天一行的文件。',
    'f_editions_t': '两个版本',
    'f_editions_d': 'Mac App Store 版经过沙盒约束，通过 App Store 更新；没有自更新器，也没有网络诊断采样器。GitHub 版是 Developer ID 签名、经 Apple 公证的 zip：额外提供流量拆解（本地 nettop 采样，默认开启），以及可选服务：公网 IP 与归属地、对端 IP 国家、反向 DNS、延迟探测。这些可选服务默认关闭。自更新器至多每天检查一次，每次更新都会用编译进应用的 Ed25519 签名校验。',

    'p6_heading': '日常 macOS 场景',
    'p6_intro': 'NetIsland 在日常 macOS 场景中的表现：',
    'e_full_t': '全屏视频',
    'e_crowd_t': '菜单栏拥挤',
    'e_sleep_t': '睡眠与唤醒',
    'e_off_t': '离线',

    'wb_title': '实时体验胶囊',
    'wb_sub': '切换常见网络场景，观察胶囊与展开后的灵动岛如何变化。',
    'wb_scene_label': '网络场景（交互示例）',
    'sc_wifi': 'Wi-Fi 浏览',
    'sc_vpn': '全局 VPN 下载',
    'sc_hotspot': '5G 热点',
    'sc_off': '离线',
    'wb_cap_label': '胶囊（交互示例）',

    'p8_heading': '下载 NetIsland',
    'p8_store_note': 'Mac App Store 版是主要下载渠道：免费、沙盒约束、通过 App Store 更新。',
    'p8_gh_h': 'GitHub 版',
    'p8_gh_p': 'Developer ID 签名、经 Apple 公证的 zip，无需任何 Gatekeeper 绕过操作即可打开。它额外提供自更新器（至多每天自动检查一次，也可用「检查更新」（⌘U）手动触发；每次更新都会用编译进应用的 Ed25519 签名校验）、按路由、应用、域名与协议的流量拆解（本地 nettop 采样，默认开启），以及可选网络服务：公网 IP 与归属地、对端 IP 国家、反向 DNS、延迟探测。这些可选服务默认关闭。',
    'p8_download': '下载最新 .zip',
    'p8_build_h': '从源码构建',
    'p8_build_p': '克隆仓库并运行 <code>./build.sh</code>；它会构建、签名并把 <code>NetIsland.app</code> 安装到 <code>~/Applications</code>。',
    'p8_editions': '两个版本的胶囊与面板完全一致。商店版经过沙盒约束，没有自更新器与网络诊断采样器；GitHub 版额外提供流量拆解（默认开启）与可选服务。这些可选服务默认关闭。',
    'copy_cmd': '复制',

    'footer_privacy': '隐私'
  };

  // Sentences for the drawn demos. app.js reads NI_COPY; the values are
  // documentation samples, the same numbers as the README captures.
  var DEMO = {
    en: {
      wifi: {
        cap: ['18.6', 'M', '3.1', 'K'],
        down: ['18.6', 'MB/s'], up: ['3.1', 'KB/s'],
        bearer: 'Wi-Fi · Example-WiFi', region: 'Springfield · US',
        peak: 'Peak 19.4 MB/s', totals: '↓ 2.4 GB · ↑ 860 MB',
        route: 'Direct', chip: 'Wi-Fi · 5 GHz', notice: null, word: null,
        downPath: 'M0 68 L24 58 L48 50 L72 55 L96 36 L120 27 L144 33 L168 19 L192 23 L216 15 L240 21 L264 12 L288 17 L308 14',
        upPath: 'M0 73 L24 70 L48 72 L72 64 L96 67 L120 59 L144 63 L168 55 L192 60 L216 53 L240 57 L264 51 L288 55 L308 53',
        note: 'Wi-Fi browsing: the capsule holds both speeds, and the expanded island adds the minute\'s peak, the network and this session\'s totals.'
      },
      vpn: {
        cap: ['64', 'M', '4.2', 'M'],
        down: ['64.3', 'MB/s'], up: ['4.2', 'MB/s'],
        bearer: 'Ethernet', region: 'Amsterdam · NL',
        peak: 'Peak 72.5 MB/s', totals: '↓ 18.2 GB · ↑ 2.4 GB',
        route: 'Full VPN · 100%', chip: 'Ethernet', notice: null, word: null,
        downPath: 'M0 46 L24 30 L48 16 L72 14 L96 11 L120 15 L144 9 L168 12 L192 8 L216 11 L240 10 L264 13 L288 9 L308 11',
        upPath: 'M0 64 L24 58 L48 52 L72 54 L96 47 L120 49 L144 45 L168 48 L192 43 L216 46 L240 44 L264 47 L288 42 L308 45',
        note: 'Everything rides the tunnel: the route chip reads Full VPN · 100%, with no double counting.'
      },
      hotspot: {
        cap: ['6.8', 'M', '820', 'K'],
        down: ['6.8', 'MB/s'], up: ['820', 'KB/s'],
        bearer: 'Hotspot · Metered', region: 'Springfield · US',
        peak: 'Peak 9.4 MB/s', totals: '↓ 312 MB · ↑ 48 MB',
        route: 'Direct', chip: 'Hotspot · 5 GHz', notice: 'Hotspot', word: null,
        downPath: 'M0 58 L24 50 L48 44 L72 56 L96 36 L120 42 L144 30 L168 38 L192 26 L216 33 L240 28 L264 35 L288 24 L308 29',
        upPath: 'M0 66 L24 62 L48 59 L72 64 L96 54 L120 58 L144 50 L168 55 L192 48 L216 53 L240 50 L264 56 L288 49 L308 52',
        note: 'On a metered hotspot the capsule says Hotspot in orange for three seconds, then goes back to the numbers.'
      },
      offline: {
        cap: null,
        down: ['0.0', 'KB/s'], up: ['0.0', 'KB/s'],
        bearer: 'Offline', region: null,
        peak: 'Peak 0.0 KB/s', totals: '↓ 2.4 GB · ↑ 860 MB',
        route: null, chip: null, notice: null, word: 'Offline',
        downPath: 'M0 70 L308 70',
        upPath: 'M0 71 L308 71',
        note: 'The network is down: the capsule says Offline instead of freezing the old speeds.'
      },
    },
    zh: {
      wifi: {
        cap: ['18.6', 'M', '3.1', 'K'],
        down: ['18.6', 'MB/s'], up: ['3.1', 'KB/s'],
        bearer: 'Wi-Fi · Example-WiFi', region: 'Springfield · US',
        peak: '峰值 19.4 MB/s', totals: '↓ 2.4 GB · ↑ 860 MB',
        route: '直连', chip: 'Wi-Fi · 5 GHz', notice: null, word: null,
        downPath: 'M0 68 L24 58 L48 50 L72 55 L96 36 L120 27 L144 33 L168 19 L192 23 L216 15 L240 21 L264 12 L288 17 L308 14',
        upPath: 'M0 73 L24 70 L48 72 L72 64 L96 67 L120 59 L144 63 L168 55 L192 60 L216 53 L240 57 L264 51 L288 55 L308 53',
        note: 'Wi-Fi 浏览：胶囊显示两个速度，展开后的灵动岛还有分钟峰值、网络与本次流量。'
      },
      vpn: {
        cap: ['64', 'M', '4.2', 'M'],
        down: ['64.3', 'MB/s'], up: ['4.2', 'MB/s'],
        bearer: '以太网', region: 'Amsterdam · NL',
        peak: '峰值 72.5 MB/s', totals: '↓ 18.2 GB · ↑ 2.4 GB',
        route: '全局 VPN · 100%', chip: '以太网', notice: null, word: null,
        downPath: 'M0 46 L24 30 L48 16 L72 14 L96 11 L120 15 L144 9 L168 12 L192 8 L216 11 L240 10 L264 13 L288 9 L308 11',
        upPath: 'M0 64 L24 58 L48 52 L72 54 L96 47 L120 49 L144 45 L168 48 L192 43 L216 46 L240 44 L264 47 L288 42 L308 45',
        note: '全部流量都走隧道：路由标记显示全局 VPN · 100%，不会重复计数。'
      },
      hotspot: {
        cap: ['6.8', 'M', '820', 'K'],
        down: ['6.8', 'MB/s'], up: ['820', 'KB/s'],
        bearer: '热点 · 计费', region: 'Springfield · US',
        peak: '峰值 9.4 MB/s', totals: '↓ 312 MB · ↑ 48 MB',
        route: '直连', chip: '热点 · 5 GHz', notice: '5G 热点', word: null,
        downPath: 'M0 58 L24 50 L48 44 L72 56 L96 36 L120 42 L144 30 L168 38 L192 26 L216 33 L240 28 L264 35 L288 24 L308 29',
        upPath: 'M0 66 L24 62 L48 59 L72 64 L96 54 L120 58 L144 50 L168 55 L192 48 L216 53 L240 50 L264 56 L288 49 L308 52',
        note: '切到计费热点后，胶囊会以橙色显示「5G 热点」三秒，然后回到数字。'
      },
      offline: {
        cap: null,
        down: ['0.0', 'KB/s'], up: ['0.0', 'KB/s'],
        bearer: '已离线', region: null,
        peak: '峰值 0.0 KB/s', totals: '↓ 2.4 GB · ↑ 860 MB',
        route: null, chip: null, notice: null, word: '已离线',
        downPath: 'M0 70 L308 70',
        upPath: 'M0 71 L308 71',
        note: '网络断开：胶囊显示已离线，不会停留在断开前的旧数字上。'
      },
    },
  };

  var EDGES = {
    en: {
      fullscreen: [
        'Fullscreen video or a presentation',
        'Sampling pauses while a fullscreen app covers the capsule\'s display, and resumes when you leave fullscreen.',
      ],
      crowded: [
        'A menu bar packed with icons',
        'The capsule is a system Live Activity: macOS places it and keeps it in the bar. The app reads no icon positions and never asks for Accessibility.',
      ],
      sleep: [
        'Lid closed, or away overnight',
        'macOS refuses a capsule asked for while the Mac is asleep, so NetIsland asks for it again the moment you return. Sampling pauses after a sleep and picks up with live speeds.',
      ],
      offline: [
        'Wi-Fi drops, or you switch networks',
        'The capsule says Offline instead of freezing the old speeds, and goes back to the numbers when the network returns.',
      ],
    },
    zh: {
      fullscreen: [
        '全屏看视频或做演示时',
        '全屏应用盖住胶囊显示期间采样暂停，退出全屏后恢复。',
      ],
      crowded: [
        '菜单栏图标挤满时',
        '胶囊是系统实时活动：位置由 macOS 安排，始终在菜单栏内。应用不读取图标位置，绝不请求辅助功能。',
      ],
      sleep: [
        '合盖休眠或过夜离开时',
        'macOS 不接受 Mac 睡眠期间发出的胶囊请求，所以唤醒回来的第一时间 NetIsland 会重新请求。睡眠后采样暂停，醒来后随实时速度一起恢复。',
      ],
      offline: [
        'Wi-Fi 断开或切换网络时',
        '胶囊显示已离线，不会把旧速度冻在屏幕上，网络恢复后回到数字。',
      ],
    },
  };

  // The spec illustrations carry drawn or captured menu bars, so the Chinese
  // page gets the Chinese variants (shots/zh/).
  var SRC = {
    en: {
      'img.panel1': 'shots/panel.png',
      'img.panel2': 'shots/panel-route.png',
      'img.panel3': 'shots/panel-full.png'
    },
    zh: {
      'img.panel1': 'shots/zh/panel.png',
      'img.panel2': 'shots/zh/panel-route.png',
      'img.panel3': 'shots/zh/panel-full.png'
    }
  };

  // app.js reads the demo copy from here; EN/ZH stay page text only.
  var NI_COPY = { demo: DEMO, edges: EDGES };
  if (typeof window !== 'undefined') window.NI_COPY = NI_COPY;

  var DICT = { en: EN, zh: ZH };

  function apply(lang) {
    var d = DICT[lang] || EN;
    var isZh = lang === 'zh';
    document.documentElement.lang = isZh ? 'zh-CN' : 'en';
    document.title = d['meta.title'];
    var meta = document.querySelector('meta[name="description"]');
    if (meta) meta.setAttribute('content', d['meta.description']);

    document.querySelectorAll('[data-i18n]').forEach(function (el) {
      var v = d[el.getAttribute('data-i18n')];
      if (v === undefined) return;
      // Static catalog strings only; use textContent unless markup is required.
      if (v.indexOf('<') === -1) el.textContent = v;
      else el.innerHTML = v;
    });
    document.querySelectorAll('[data-i18n-alt]').forEach(function (el) {
      var v = d[el.getAttribute('data-i18n-alt')];
      if (v !== undefined) el.setAttribute('alt', v);
    });
    var src = SRC[lang] || SRC.en;
    document.querySelectorAll('[data-i18n-src]').forEach(function (el) {
      var v = src[el.getAttribute('data-i18n-src')];
      if (v !== undefined) el.setAttribute('src', v);
    });

    var skip = document.querySelector('.skip-link');
    if (skip && d['skip'] !== undefined) skip.textContent = d['skip'];

    var btn = document.getElementById('lang-toggle');
    if (btn) {
      btn.textContent = isZh ? 'English' : '中文';
      // The accessible name includes the visible label.
      btn.setAttribute('aria-label', isZh ? 'Switch language: English' : 'Switch language: 中文');
    }
    try { localStorage.setItem('ni-lang', isZh ? 'zh' : 'en'); } catch (e) {}
  }

  var lang = 'en';  // English is always the default; never infer from the browser.
  try {
    if (localStorage.getItem('ni-lang') === 'zh') lang = 'zh';
  } catch (e) {}
  apply(lang);

  var btn = document.getElementById('lang-toggle');
  if (btn) {
    btn.addEventListener('click', function () {
      apply(document.documentElement.lang === 'zh-CN' ? 'en' : 'zh');
    });
  }
})();
