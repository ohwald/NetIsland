// NetIsland site copy. English is the default; Chinese is opt-in via the
// header button. The strings below are static, authored constants — no user
// input ever reaches innerHTML here.

(function () {
  'use strict';

  var EN = {
    'meta.title': 'NetIsland: network speed in the notch',
    'meta.description': 'A small macOS 26+ app that keeps upload and download speeds in the MacBook notch. Click to open a full network card. Free and open source.',

    'nav.features': 'Features',
    'nav.screenshots': 'Screenshots',
    'nav.install': 'Install',
    'nav.privacy': 'Privacy',
    'nav.github': 'GitHub',

    'hero.eyebrow': 'For macOS 26 and later',
    'hero.h1': 'Your network speed,<br>up in the notch.',
    'hero.lede': 'NetIsland keeps upload and download speeds in the MacBook notch, with your current region beside them. Click once for a full card with a live graph, per-interface detail and totals.',
    'hero.download': 'Download NetIsland 0.1 (.dmg)',
    'hero.source': 'View source',
    'hero.hint': 'Requires macOS 26.0 or later. Self-signed build, not notarized.',
    'hero.bar.left': '<span class="apple">&#63743;</span> Finder　File　Edit　View',
    'hero.bar.right': '100%　Sat 11:28',
    'hero.region': 'Hong Kong, HK',
    'hero.card.head': 'Network',
    'hero.card.badge': 'Wi-Fi',
    'hero.row1': 'Wi-Fi · en0',
    'hero.row1.value': '192.0.2.24',
    'hero.row2': 'Since boot',
    'hero.row2.value': '2.41 GB ↓ / 386 MB ↑',

    'showcase.h2': 'Drawn to the macOS 27.3 Dynamic Island spec',
    'showcase.lede': 'A pure black capsule sits centred in the menu bar with the camera hole offset to the right. Speeds flank the sensor; a tap expands a top-anchored card. On Macs without a Dynamic Island, the Live Activity sits at the right of the menu bar.',
    'showcase.cap1': 'Compact: speeds flank the sensor; the units are shortened',
    'showcase.cap2': 'Expanded: the top edge stays anchored; the graph and detail open below the camera',
    'showcase.cap3': 'Macs without a Dynamic Island: the Live Activity sits at the right of the menu bar',
    'showcase.note': "Spec illustrations, not system captures. They follow Apple's support documentation and the macOS 27.3 Dynamic Island visual spec (Tech Talk 111467, HIG). The capsule is pure black with no stroke, centred with a gap below the top edge; the camera hole sits off centre, the menu bar stays continuous, and the expanded card gets a soft shadow. This machine runs macOS 27.2.1; system Live Activities need 27.3 or later. Speeds, region and addresses are examples.",

    'features.h2': 'What it shows',
    'f1.h3': 'Collapsed',
    'f1.p': 'Upload and download speeds in tabular figures, plus your region. Below 1 KB/s of traffic the digits dim.',
    'f2.h3': 'Detail card',
    'f2.p': 'A 60-second graph, per-interface speeds and IPs, totals since boot, and public and private IPv4/IPv6. Click an address to copy it.',
    'f3.h3': 'Keyboard',
    'f3.p': '<kbd>⌥</kbd><kbd>⌘</kbd><kbd>N</kbd> expands or collapses. <kbd>⌘</kbd><kbd>,</kbd> opens Settings. The accent colour follows your system setting.',
    'f4.h3': 'Displays',
    'f4.p': 'Pins to the notch on a MacBook, falls back to a floating capsule on a notchless screen. Hides in full screen; you pick the display.',
    'f5.h3': 'Menu bar',
    'f5.p': 'Optional: reads the position of menu bar icons so the speeds step aside when the icon row expands.',
    'f6.h3': 'System island',
    'f6.p': 'On macOS 27.3 and later you can hand the speeds to a system Live Activity, with its own springs and margins.',

    'screenshots.h2': 'Screenshots',
    'screenshots.lede': 'Captures use RFC 5737 / 3849 documentation addresses. No real IP, MAC address or location appears in them.',
    'strip.h3': 'Collapsed state',
    'strip.p': 'The black island sits at the top of the screen with the live speeds and region; below 1 KB/s the digits dim.',
    'shot1.h3': 'Detail card',
    'shot1.p': 'One frame of the app: the graph, the interface rows with addresses, and the totals. Addresses copy on click.',
    'shot2.h3': 'Settings · Light',
    'shot2.p': 'Menu bar dodging, speed source, display choice, accent and speed colours.',
    'shot3.h3': 'Settings · Dark',
    'shot3.p': 'Follows the system appearance, with the standard native controls.',

    'install.h2': 'Install',
    'install.step1': 'Download <code>NetIsland-0.1.dmg</code> from <a href="https://github.com/ohwald/NetIsland/releases/latest">Releases</a>.',
    'install.step2': 'Open the dmg and drag <strong>NetIsland.app</strong> into <strong>Applications</strong>.',
    'install.step3': 'If Gatekeeper blocks the first launch, follow the note on the right once.',
    'install.buildnote': 'Or build from source: <code>git clone</code> then <code>./build.sh</code>, which installs to <code>~/Applications/NetIsland.app</code>. See the README.',
    'install.callout.h3': 'About Gatekeeper',
    'install.callout.p1': 'NetIsland is free. The dmg is signed with a local self-signed certificate; it has no Developer ID signature and has not been notarized, so macOS reports that it cannot verify the developer.',
    'install.callout.p2': 'Right-click the app in Finder, choose <strong>Open</strong>, then confirm <strong>Open</strong> once. After that it launches normally. Or run:',

    'privacy.h2': 'Privacy',
    'privacy.lede': 'Speeds are computed on this Mac. The app needs no account and sends no analytics, and the package has no third-party dependencies.',
    'privacy.li1': '<strong>Speeds and totals</strong>: read from <code>sysctl NET_RT_IFLIST2</code> and <code>getifaddrs</code> on this Mac\'s interfaces.',
    'privacy.li2': '<strong>Region and public IP</strong>: one parameter-free HTTPS GET to <code>https://ipwho.is/</code> while online. The result is cached in memory, keyed by network; it is never written to disk, and offline no request is made.',
    'privacy.li3': '<strong>Windows</strong>: <code>CGWindowListCopyWindowInfo</code> reads bounds, layer and number. It does not read titles or content.',
    'privacy.li4': '<strong>Accessibility</strong>: requested only if you turn on menu bar icon dodging, and used only to read icon frames.',

    'footer': 'NetIsland · MIT · <a href="https://github.com/ohwald/NetIsland">GitHub</a> · <a href="https://github.com/ohwald/NetIsland/releases/latest">Download</a>',

    'a11y.skip': 'Skip to content',

    'alt.showcase1': 'Dynamic Island compact state: downlink 4.6 MB/s and uplink 1.2 MB/s flanking the camera hole in a pure black capsule',
    'alt.showcase2': 'Dynamic Island expanded state: a black card with app name, region, live graph and speeds',
    'alt.showcase3': 'A Mac without a Dynamic Island: the Live Activity appears as a small dark pill at the right of the menu bar',
    'alt.strip': 'Collapsed state: the black island showing live speeds and region',
    'alt.card': 'Detail card: live graph, per-interface rows, totals and addresses',
    'alt.settings.light': 'Settings window in light mode',
    'alt.settings.dark': 'Settings window in dark mode'
  };

  var ZH = {
    'meta.title': 'NetIsland: MacBook 刘海区的网速监控',
    'meta.description': '刘海区常驻显示上传/下载速度与所在地区，点击展开完整网络卡片。开源、免费。',

    'nav.features': '功能',
    'nav.screenshots': '截图',
    'nav.install': '安装',
    'nav.privacy': '隐私',
    'nav.github': 'GitHub',

    'hero.eyebrow': 'macOS 26 及以上',
    'hero.h1': 'MacBook 刘海里的<br>上下行网速',
    'hero.lede': '把上传/下载速度和所在地区常驻在 MacBook 的刘海区。点击展开完整网络卡片：实时曲线、每接口明细、累计流量。',
    'hero.download': '下载 NetIsland 0.1 (.dmg)',
    'hero.source': '查看源码',
    'hero.hint': '需要 macOS 26.0 或更高版本。自签名构建，未公证。',
    'hero.bar.left': '<span class="apple">&#63743;</span> Finder　文件　编辑　显示',
    'hero.bar.right': '100%　周六 11:28',
    'hero.region': '香港 HK',
    'hero.card.head': '网络详情',
    'hero.card.badge': 'Wi-Fi',
    'hero.row1': 'Wi-Fi · en0',
    'hero.row1.value': '192.0.2.24',
    'hero.row2': '本次开机',
    'hero.row2.value': '2.41 GB ↓ / 386 MB ↑',

    'showcase.h2': '按 macOS 27.3 灵动岛规格呈现',
    'showcase.lede': '纯黑胶囊严格居中悬浮在菜单栏内，摄像头开孔偏右，上下行速度分列两侧；轻点展开为顶边锚定的黑色卡片。没有灵动岛的 Mac，实时活动则落在菜单栏右侧。',
    'showcase.cap1': '灵动岛 · compact 态：速度分列传感器两侧，单位缩短',
    'showcase.cap2': '灵动岛 · 展开态：顶边锚定，曲线与明细在摄像头下方展开，带柔和投影',
    'showcase.cap3': '没有灵动岛的 Mac / 外接显示器 · 实时活动落在菜单栏右侧',
    'showcase.note': '规格示意图，不是系统实拍。依据 Apple 支持文档与 macOS 27.3 灵动岛视觉规格（Tech Talk 111467、HIG）绘制。胶囊为纯黑无描边、与屏幕居中、顶部留间隙；摄像头开孔偏右，菜单栏保持连续，展开态带柔和投影。本机为 macOS 27.2.1，系统 Live Activity 需 27.3+ 才激活。速度、地区与地址均为示例数据。',

    'features.h2': '界面上有什么',
    'f1.h3': '收起态',
    'f1.p': '等宽数字显示实时上下行速度与所在地区；低于 1 KB/s 时数字变暗。',
    'f2.h3': '详情卡片',
    'f2.p': '约 60 秒实时曲线、每接口速度与 IP、开机累计流量、公网与私网 IPv4/IPv6，点击 IP 即可复制。',
    'f3.h3': '键盘',
    'f3.p': '<kbd>⌥</kbd><kbd>⌘</kbd><kbd>N</kbd> 展开收起，<kbd>⌘</kbd><kbd>,</kbd> 打开设置；强调色跟随系统。',
    'f4.h3': '显示器',
    'f4.p': '刘海屏贴顶居中，无刘海屏回退为浮动胶囊；全屏自动隐藏，多显示器可手动选屏。',
    'f5.h3': '菜单栏',
    'f5.p': '可选读取菜单栏图标位置，在图标撑开或展开时让出空间，避免速度被遮住。',
    'f6.h3': '系统灵动岛',
    'f6.p': 'macOS 27.3+ 可选把速度交给系统 Live Activity 渲染，使用系统原生的动画与边距。',

    'screenshots.h2': '截图',
    'screenshots.lede': '截图使用 RFC 5737 / 3849 文档保留地址，不含任何真实 IP、MAC 或位置。',
    'strip.h3': '收起态',
    'strip.p': '黑色岛贴顶常驻，等宽数字显示实时速度与地区；低于 1 KB/s 时数字变暗，点击展开详情。',
    'shot1.h3': '详情卡片',
    'shot1.p': '画面里是实时曲线、接口行与地址、累计流量；地址点击即复制。',
    'shot2.h3': '设置 · 浅色',
    'shot2.p': '菜单栏避让、速度口径、显示器、强调色与速度配色。',
    'shot3.h3': '设置 · 深色',
    'shot3.p': '跟随系统深浅外观，使用系统原生控件。',

    'install.h2': '安装',
    'install.step1': '从 <a href="https://github.com/ohwald/NetIsland/releases/latest">Releases</a> 下载 <code>NetIsland-0.1.dmg</code>。',
    'install.step2': '打开 dmg，把 <strong>NetIsland.app</strong> 拖进 <strong>Applications</strong>。',
    'install.step3': '首次打开若被 Gatekeeper 拦截，按右边处理一次即可。',
    'install.buildnote': '也可以从源码构建：<code>git clone</code> 后运行 <code>./build.sh</code>，应用会安装到 <code>~/Applications/NetIsland.app</code>。详见仓库 README。',
    'install.callout.h3': '关于 Gatekeeper',
    'install.callout.p1': '本项目免费分发，dmg 使用本机自签名证书，没有 Developer ID 签名，也未做公证，macOS 会提示「无法验证开发者」。',
    'install.callout.p2': '在 Finder 里 <strong>右键点击应用 → 打开 → 再点「打开」</strong>，之后就能正常双击启动。或者执行：',

    'privacy.h2': '隐私',
    'privacy.lede': '网速在本机计算。应用不需要账号、也不做统计上报，软件包没有第三方依赖。',
    'privacy.li1': '<strong>网速与累计流量</strong>：通过 <code>sysctl NET_RT_IFLIST2</code> 和 <code>getifaddrs</code> 读取本机接口计数与地址。',
    'privacy.li2': '<strong>地区与公网 IP</strong>：联网时向 <code>https://ipwho.is/</code> 发一次无参数 HTTPS GET；结果按网络缓存在内存中，不写盘，离线时不发起请求。',
    'privacy.li3': '<strong>窗口信息</strong>：<code>CGWindowListCopyWindowInfo</code> 只读取窗口 bounds / layer / number，不读取标题或内容。',
    'privacy.li4': '<strong>辅助功能</strong>：仅当你开启「菜单栏图标避让」时才请求，用于读取菜单栏图标的位置。',

    'footer': 'NetIsland · MIT · <a href="https://github.com/ohwald/NetIsland">GitHub</a> · <a href="https://github.com/ohwald/NetIsland/releases/latest">下载</a>',

    'a11y.skip': '跳到正文',

    'alt.showcase1': '灵动岛 compact 态：纯黑胶囊中，下行 4.6 MB/s 与上行 1.2 MB/s 分列摄像头开孔两侧',
    'alt.showcase2': '灵动岛展开态：黑色圆角卡片显示应用名、地区、实时曲线与上下行速度',
    'alt.showcase3': '普通 Mac 菜单栏：实时活动显示为右侧的一枚深色小胶囊，排在状态图标左边',
    'alt.strip': '刘海收起态：黑色岛显示实时下行/上行速度与所在地区',
    'alt.card': '详情卡片：实时曲线、每接口明细、累计流量、公网与私网地址',
    'alt.settings.light': '浅色模式设置窗口',
    'alt.settings.dark': '深色模式设置窗口'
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
    if (skip && d['a11y.skip'] !== undefined) skip.textContent = d['a11y.skip'];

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
