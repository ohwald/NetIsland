// NetIsland site copy. English is the default; Chinese is opt-in via the
// header button. The strings below are static, authored constants — no user
// input ever reaches innerHTML here.
//
// The dictionaries must cover every `data-i18n` / `data-i18n-alt` key in
// index.html, plus `title`, `desc` and `toggle`. tools/check-i18n.js
// asserts that completeness.

(function () {
  'use strict';

  var EN = {
    'meta.title': 'NetIsland: Network Speed in the macOS Dynamic Island',
    'meta.description': 'Live download and upload speeds in the macOS Dynamic Island or menu bar. One click opens a 60-second speed chart, VPN routing status, and the apps or domains using your bandwidth. Free and open source.',

    'skip': 'Skip to content',
    'nav_modes': 'Display styles',
    'nav_features': 'Features',
    'nav_workbench': 'Live demo',
    'nav_install': 'Download',

    'hero_line1': 'Network speed',
    'hero_line2': 'in the macOS Dynamic Island.',
    'hero_context': 'See live download and upload speeds in the macOS Dynamic Island or menu bar without flickering digits. Click to open a 60-second speed chart, VPN routing status, and which apps or domains are using your bandwidth.',
    'hero_cta': 'Download for macOS',
    'hero_source': 'GitHub',
    'hero_req': 'Free &amp; open source (MIT) · macOS 26+ · Dynamic Island on macOS 27.3+',

    'pop_down_label': 'Download',
    'pop_up_label': 'Upload',
    'hero_vpn_badge': 'Split · 38% VPN',
    'lg_down': 'Down',
    'lg_up': 'Up',
    'hero_peak': 'Peak 24.0 MB/s',
    'axis_now': 'Now',
    'pop_conns_k': 'Connections',
    'hero_split_meta': '38% utun · 62% direct',
    'lens_geo': 'Route / Geo',
    'lens_apps': 'Apps',
    'lens_domains': 'Domains',
    'lens_protocols': 'Protocols',
    'pop_total': 'Since boot',
    'cadence_live': '3 s preview · Pause',

    'c_n1k': 'Every second',
    'c_n1': 'Decimals flicker nonstop',
    'c_n2k': 'Changing width',
    'c_n2': 'Nearby menu-bar icons keep shifting',
    'c_n3k': 'Cluttered bar',
    'c_n3': 'Duplicate readouts fight for space',
    'p2_second': '<strong>Typical network monitors</strong> constantly draw your eye to the top of the screen while you work.',
    'c_r1k': 'Fixed layout',
    'c_r1v': 'Fixed width that never pushes icons',
    'c_r2k': '3-second cadence',
    'c_r2v': 'Dynamic Island numbers wait 3 s between changes and never roll',
    'c_r3k': 'Clean menu bar',
    'c_r3v': 'One active display style, never two',
    'p2_context': '<strong>NetIsland on macOS 27.3 (live screenshot):</strong> readable at a glance, still when traffic holds flat, and responsive the moment your connection changes.',

    'p3_heading': 'Works on every Mac. Choose where it lives.',
    'p3_sub': 'Switch between four display styles at any time. Picking one automatically turns off the others so you never get duplicate numbers.',
    'mode_reset': 'Reset to default',
    'm_pill_t': 'Dynamic Island',
    'm_pill_d': 'Native macOS 27.3 capsule with live popover',
    'm_left_t': 'Left of notch',
    'm_left_d': 'Keeps speeds clear of crowded menu icons',
    'm_flank_t': 'Notch flanks',
    'm_flank_d': 'Download left, upload right on 14″ &amp; 16″ MacBooks',
    'm_icon_t': 'Menu bar icon',
    'm_icon_d': 'Compact readout beside Wi-Fi and Battery',

    'p4_title': 'Know why your internet feels slow in one click.',
    'p4_context': 'A raw speed number only tells half the story. Open NetIsland to see speed trends over the last minute, whether your VPN is full or split-tunnel, and which app is using your connection right now.',
    'sp1_t': '60-second upload &amp; download trends',
    'sp1_d': 'Watch download and upload speeds side by side with peak scale, so you can tell right away if a video call is choking on upload saturation or a temporary drop.',
    'sp2_t': 'Full VPN, split tunnel, or 5G hotspot',
    'sp2_d': 'See whether all traffic is going through your VPN (100%), split between proxy and direct, or running on a metered personal hotspot before a large download burns through your data.',
    'sp3_t': 'Top apps, domains &amp; protocols',
    'sp3_d': 'Spot a runaway cloud sync, browser tab, or background update in seconds, with no Activity Monitor or terminal commands needed.',

    'p5_heading': 'Built for your network. Nothing else.',
    'p5_lead': 'No CPU thermometers, RAM dials, or fan widgets. Every feature stays focused on your connection.',
    's_lat_t': 'Speed history, ping &amp; connections',
    's_lat_d': 'Full-width 60-second download and upload graph in KB/s, MB/s, or Mbps, paired with the active connection count, and with ping latency once you choose a probe target.',
    's_cad_t': 'A readout that holds still',
    's_cad_d': 'On the Dynamic Island a speed waits 3 s between changes, while going offline or a jump from KB/s to MB/s shows at once. The other display styles follow the interval you pick: 1, 3, or 5 s.',
    's_vpn_t': 'VPN routing status',
    's_vpn_d': 'Clearly labels Full VPN (100%), Split tunnel (exact VPN vs. direct share for Clash, Surge, Tailscale, or WireGuard), or Direct.',
    's_bearer_t': 'Wi-Fi, Ethernet &amp; 5G hotspot alerts',
    's_bearer_d': 'Automatically recognizes your active connection type and flags metered personal hotspots.',
    's_lens_t': 'Traffic breakdown tabs',
    's_lens_d': 'Switch with one click between <strong>Route / Geo</strong>, <strong>Apps</strong>, <strong>Domains</strong>, and <strong>Protocols</strong> (HTTP/3, TLS, DNS). The breakdown is sampled locally on your Mac.',
    's_totals_t': 'Session totals &amp; safe reset',
    's_totals_d': 'Tracks cumulative download and upload since boot, with an inline confirmation step so a stray click never wipes your totals.',
    's_usage_t': 'Usage history &amp; billing cycle',
    's_usage_d': 'Daily, weekly, and monthly download and upload totals, kept in one small file on your Mac, with the month starting on the day you choose.',
    's_alert_t': 'Local alerts',
    's_alert_d': 'Turn on a notification for a dropped connection, a VPN that disconnects, or a public IP change (only when that feature is on). macOS shows it from your Mac. Nothing is pushed from a server.',
    's_peek_t': 'Peek before you click',
    's_peek_d': 'Rest the pointer on the notch to see one line: your download speed, and your region when that feature is on. Click to open the card. Move away and it retracts.',
    's_ip_t': 'Public IP &amp; region (optional)',
    's_ip_d': 'Off by default. Turn it on to fetch your public IPv4/IPv6 and region over HTTPS from an endpoint you configure. Results stay in memory only, never written to disk, with click-to-copy.',
    's_out_t': 'Private by default',
    's_out_d': 'Zero third-party network requests by default: live speeds, totals, VPN split, and per-app breakdown stay on your Mac. Optional lookups stay off until enabled: bring your own <code>.mmdb</code> file or HTTPS endpoint.',

    'p6_heading': 'Polite to your Mac and battery',
    'p6_intro': 'See how NetIsland behaves during everyday macOS moments:',
    'e_full_t': 'Fullscreen video',
    'e_crowd_t': 'Crowded menu bar',
    'e_sleep_t': 'Sleep &amp; wake',
    'e_off_t': 'Going offline',

    'wb_title': 'Try the popover live',
    'wb_sub': 'Switch between common network situations to see how the capsule, 60-second chart, and VPN badge respond.',
    'wb_scene_label': 'Network scenario (interactive sample)',
    'sc_wifi': 'Wi-Fi browsing',
    'sc_vpn': 'Full VPN download',
    'sc_5g': '5G hotspot',
    'sc_off': 'Offline',
    'wb_cap_label': 'Menu bar capsule',
    'reset_btn': 'Reset totals',

    'p8_chosen_k': 'Selected display style',
    'p8_change': 'Change display style',
    'p8_heading': 'Download free, or build from source',
    'p8_p1': 'Releases ship a Developer ID signed, Apple notarized zip (<code>NetIsland-&lt;version&gt;.zip</code>). Unzip it, drag <strong>NetIsland.app</strong> into <strong>Applications</strong>, and open it directly with no Gatekeeper workaround.',
    'p8_p2': 'Prefer building locally? Clone the repo and run <code>./build.sh --open</code>. Accessibility is optional and never requested at launch: menu bar icon dodging (on by default) and overflow hiding use it to read icon positions. Grant it from Settings, or switch those features off.',
    'p8_download': 'Download latest .zip',
    'p8_github': 'Source on GitHub',
    'copy_cmd': 'Copy'
  };

  var ZH = {
    'meta.title': 'NetIsland：菜单栏灵动岛里的 macOS 网速',
    'meta.description': '在 macOS 灵动岛或菜单栏常驻显示实时上下行速度。一次点击打开 60 秒速度曲线、VPN 路由状态，以及占用带宽的应用或域名。免费开源。',

    'skip': '跳到正文',
    'nav_modes': '显示样式',
    'nav_features': '功能',
    'nav_workbench': '实时演示',
    'nav_install': '下载',

    'hero_line1': '网络速度',
    'hero_line2': '常驻 macOS 灵动岛。',
    'hero_context': '在 macOS 灵动岛或菜单栏查看实时上下行速度，数字不再闪烁。点击打开 60 秒速度曲线、VPN 路由状态，以及正在占用带宽的应用或域名。',
    'hero_cta': '下载 macOS 版',
    'hero_source': 'GitHub',
    'hero_req': '免费开源（MIT）· macOS 26+ · macOS 27.3+ 支持灵动岛',

    'pop_down_label': '下载',
    'pop_up_label': '上传',
    'hero_vpn_badge': '分流 · 38% VPN',
    'lg_down': '下行',
    'lg_up': '上行',
    'hero_peak': '峰值 24.0 MB/s',
    'axis_now': '现在',
    'pop_conns_k': '连接数',
    'hero_split_meta': '38% utun · 62% 直连',
    'lens_geo': '路由 / 归属',
    'lens_apps': '应用',
    'lens_domains': '域名',
    'lens_protocols': '协议',
    'pop_total': '本次开机',
    'cadence_live': '3 秒预览 · 暂停',

    'c_n1k': '每秒刷新',
    'c_n1': '小数位不停地跳动',
    'c_n2k': '宽度变化',
    'c_n2': '旁边的菜单栏图标不断被挤动',
    'c_n3k': '菜单栏拥挤',
    'c_n3': '重复的读数互相抢位置',
    'p2_second': '<strong>常见的网速监控</strong>在你工作时不断把视线引向屏幕顶部。',
    'c_r1k': '布局稳定',
    'c_r1v': '宽度固定，不会挤动其他图标',
    'c_r2k': '安静更新',
    'c_r2v': '灵动岛上的数字每 3 秒才变一次，不会滚动',
    'c_r3k': '菜单栏干净',
    'c_r3v': '同一时刻只有一种显示样式',
    'p2_context': '<strong>NetIsland 在 macOS 27.3 上的实拍截图：</strong>一眼可读，稳定时安静，网络变化时立即响应。',

    'p3_heading': '每一台 Mac 都能用。由你决定它住在哪里。',
    'p3_sub': '四种显示样式随时切换，选中一种会自动关闭其他样式，不会出现重复数字。',
    'mode_reset': '恢复默认',
    'm_pill_t': '灵动岛',
    'm_pill_d': 'macOS 27.3 原生胶囊，带实时弹窗',
    'm_left_t': '刘海左侧',
    'm_left_d': '在图标拥挤时也保持速度可见',
    'm_flank_t': '刘海两侧',
    'm_flank_d': '14″ 与 16″ MacBook 上下载居左、上传居右',
    'm_icon_t': '菜单栏图标',
    'm_icon_d': '在 Wi-Fi 与电池旁显示紧凑读数',

    'p4_title': '一次点击，知道网络为什么慢。',
    'p4_context': '单纯的速度数字只讲了一半的故事。打开 NetIsland 看最近一分钟的速度趋势、VPN 是全局还是分流，以及此刻是哪个应用在占用连接。',
    'sp1_t': '60 秒上下行趋势',
    'sp1_d': '并排查看上下行速度与峰值刻度，视频通话卡顿时立刻看出是不是上行饱和，或只是临时掉速。',
    'sp2_t': '全局 VPN、分流，还是 5G 热点',
    'sp2_d': '看清流量是全部走 VPN（100%）、在代理与直连之间分流，还是正跑在按流量计费的热点上，大文件下载前尤其有用。',
    'sp3_t': '应用、域名与协议排行',
    'sp3_d': '几秒内找出失控的云同步、浏览器标签或后台更新，不需要活动监视器或终端命令。',

    'p5_heading': '只关注你的网络，别无其他。',
    'p5_lead': '没有 CPU 温度计、内存表盘或风扇小部件，每个功能都只围绕你的连接。',
    's_lat_t': '速度历史、延迟与连接数',
    's_lat_d': '全宽 60 秒上下行曲线，单位可选 KB/s、MB/s 或 Mbps，配合活跃连接数；选定探测目标后还会显示延迟。',
    's_cad_t': '数字停得住',
    's_cad_d': '灵动岛上一个速度要隔 3 秒才变一次，掉线或从 KB/s 跳到 MB/s 则立即更新。其他显示样式跟随你选的间隔：1、3 或 5 秒。',
    's_vpn_t': 'VPN 路由状态',
    's_vpn_d': '清楚标注全局 VPN（100%）、分流（Clash、Surge、Tailscale 或 WireGuard 的精确 VPN/直连占比）或直连。',
    's_bearer_t': 'Wi-Fi、以太网与 5G 热点提醒',
    's_bearer_d': '自动识别当前连接类型，并对按流量计费的个人热点给出提示。',
    's_lens_t': '流量拆解标签页',
    's_lens_d': '在弹窗内一键切换<strong>路由 / 归属</strong>、<strong>应用</strong>、<strong>域名</strong>与<strong>协议</strong>（HTTP/3、TLS、DNS）。拆解数据完全在本机采样。',
    's_totals_t': '累计流量与安全重置',
    's_totals_d': '记录本次开机以来的上下行累计流量，重置前有确认步骤，误触不会清零。',
    's_usage_t': '用量统计与账单周期',
    's_usage_d': '按天、按周、按月统计上下行流量，存在 Mac 上的一个小文件里，每月从你指定的那天开始计算。',
    's_alert_t': '本地通知',
    's_alert_d': '可开启断网与 VPN 掉线通知；公网 IP 变化通知仅在该功能开启时可用。通知由 macOS 在你的 Mac 上发出，没有任何服务器推送。',
    's_peek_t': '先看一眼，再点开',
    's_peek_d': '把鼠标停在刘海上，会滑出一行：当前下载速度，以及开启该功能时的归属地。点击打开卡片，移开鼠标自动收起。',
    's_ip_t': '公网 IP 与归属地（可选）',
    's_ip_d': '默认关闭。开启后通过你自行配置的 HTTPS 接口查询公网 IPv4/IPv6 与归属地；结果仅存于内存，不写盘，点击即可复制。',
    's_out_t': '默认保护隐私',
    's_out_d': '默认零第三方网络请求：实时速度、累计流量、VPN 分流与按应用的流量拆解全部留在你的 Mac 上。可选查询默认全部关闭，且不绑定任何单一服务商，可自带 <code>.mmdb</code> 文件或自选 HTTPS 接口。',

    'p6_heading': '对 Mac 与电池都友好',
    'p6_intro': '看看 NetIsland 在日常 macOS 场景中的表现：',
    'e_full_t': '全屏视频',
    'e_crowd_t': '菜单栏拥挤',
    'e_sleep_t': '睡眠与唤醒',
    'e_off_t': '离线',

    'wb_title': '实时体验弹窗',
    'wb_sub': '切换常见网络场景，观察胶囊、60 秒曲线与 VPN 标记的响应。',
    'wb_scene_label': '网络场景（交互示例）',
    'sc_wifi': 'Wi-Fi 浏览',
    'sc_vpn': '全局 VPN 下载',
    'sc_5g': '5G 热点',
    'sc_off': '离线',
    'wb_cap_label': '菜单栏胶囊',
    'reset_btn': '重置累计',

    'p8_chosen_k': '已选显示样式',
    'p8_change': '更换显示样式',
    'p8_heading': '免费下载，或从源码构建',
    'p8_p1': 'Release 提供使用 Developer ID 签名并经 Apple 公证的压缩包（<code>NetIsland-&lt;版本&gt;.zip</code>）。解压后把 <strong>NetIsland.app</strong> 拖入<strong>「应用程序」</strong>即可直接打开，无需任何 Gatekeeper 绕过操作。',
    'p8_p2': '更愿意本地构建？克隆仓库并运行 <code>./build.sh --open</code>。辅助功能权限是可选的，应用启动时绝不会请求：菜单栏图标避让（默认开启）与溢出隐藏用它读取图标位置。你可以在设置里授权，或者关掉这两项功能。',
    'p8_download': '下载最新 .zip',
    'p8_github': 'GitHub 源码',
    'copy_cmd': '复制'
  };

  var DICT = { en: EN, zh: ZH };

  // The spec illustrations carry a drawn menu bar, so the Chinese page gets
  // the Chinese-menu-bar variants (shots/zh/, drawn by the same script).
  var SRC = {
    en: {
      'img.showcase1': 'shots/island-compact.png',
      'img.showcase2': 'shots/island-expanded.png',
      'img.showcase3': 'shots/menubar-activity.png'
    },
    zh: {
      'img.showcase1': 'shots/zh/island-compact.png',
      'img.showcase2': 'shots/zh/island-expanded.png',
      'img.showcase3': 'shots/zh/menubar-activity.png'
    }
  };

  function apply(lang) {
    var d = DICT[lang] || EN;
    var isZh = lang === 'zh';
    document.documentElement.lang = isZh ? 'zh-CN' : 'en';
    document.title = d['meta.title'];
    var meta = document.querySelector('meta[name="description"]');
    if (meta) meta.setAttribute('content', d['meta.description']);

    document.querySelectorAll('[data-i18n]').forEach(function (el) {
      var v = d[el.getAttribute('data-i18n')];
      if (v !== undefined) el.innerHTML = v;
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
