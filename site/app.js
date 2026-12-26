(() => {
  'use strict';

  const HERO_LENSES = {
    en: {
      geo: [
        ['Frankfurt DE · utun4', 38, false],
        ['Direct · Local ISP', 47, true],
        ['Amsterdam NL · CDN', 15, false],
      ],
      apps: [
        ['Xcode / swiftpm', 54, false],
        ['Safari', 28, true],
        ['Tailscale / utun', 18, false],
      ],
      domains: [
        ['objects.githubusercontent.com', 52, false],
        ['swcdn.apple.com', 31, true],
        ['1.1.1.1 · DoH', 17, false],
      ],
      protocols: [
        ['HTTPS / TLS 1.3 · H2', 64, false],
        ['QUIC / HTTP/3', 29, true],
        ['DNS / DoH', 7, false],
      ],
    },
    zh: {
      geo: [
        ['法兰克福 DE · utun4', 38, false],
        ['直连 · 本地运营商', 47, true],
        ['阿姆斯特丹 NL · CDN', 15, false],
      ],
      apps: [
        ['Xcode / swiftpm', 54, false],
        ['Safari', 28, true],
        ['Tailscale / utun', 18, false],
      ],
      domains: [
        ['objects.githubusercontent.com', 52, false],
        ['swcdn.apple.com', 31, true],
        ['1.1.1.1 · DoH', 17, false],
      ],
      protocols: [
        ['HTTPS / TLS 1.3 · H2', 64, false],
        ['QUIC / HTTP/3', 29, true],
        ['DNS / DoH', 7, false],
      ],
    },
  };

  const MODES = {
    en: {
      systemPill: {
        name: 'Dynamic Island',
        silenced: 'Default on macOS 27.3+ — native capsule in the menu bar with live dropdown. Other styles stay off.',
        req: 'Requires macOS 27.3+ · Shortcut ⌥⌘N',
      },
      leftOfNotch: {
        name: 'Left of notch',
        silenced: 'Places both speeds on the left side of the camera notch so crowded status icons stay untouched.',
        req: 'macOS 26+ MacBooks with a notch · Shortcut ⌥⌘N',
      },
      notchFlanks: {
        name: 'Notch flanks',
        silenced: 'Download on the left of the notch, upload on the right. Automatically switches to a compact top pill on external displays.',
        req: 'All macOS 26+ Macs (14″, 16″, and external monitors) · Shortcut ⌥⌘N',
      },
      menuBarIcons: {
        name: 'Menu bar icon',
        silenced: 'Compact two-line readout sitting neatly beside Wi-Fi and Battery—ideal if you prefer the classic status bar.',
        req: 'All macOS 26+ Macs · Shortcut ⌥⌘N',
      },
    },
    zh: {
      systemPill: {
        name: '灵动岛胶囊',
        silenced: 'macOS 27.3+ 默认样式，原生胶囊配合下拉网络面板，其他样式自动关闭不重复。',
        req: '需要 macOS 27.3+ · 快捷键 ⌥⌘N',
      },
      leftOfNotch: {
        name: '刘海左侧',
        silenced: '把上传和下载集中在刘海左边，右侧图标再多也不会互相遮挡。',
        req: '支持 macOS 26+ 刘海屏 MacBook · 快捷键 ⌥⌘N',
      },
      notchFlanks: {
        name: '刘海左右',
        silenced: '下载在左、上传在右，自动适配 14″ 和 16″ 刘海；外接显示器自动改用贴顶小胶囊。',
        req: '支持 macOS 26+ 全系 Mac 与外接屏 · 快捷键 ⌥⌘N',
      },
      menuBarIcons: {
        name: '菜单栏图标',
        silenced: '排在 Wi-Fi 和电池旁的紧凑双行读数，适合习惯传统菜单栏风格的用户。',
        req: '支持 macOS 26+ 全系 Mac · 快捷键 ⌥⌘N',
      },
    },
  };

  const EDGES = {
    en: {
      fullscreen: [
        'When watching fullscreen video or presenting',
        'NetIsland pauses sampling automatically to save battery and resumes as soon as you exit fullscreen or dismiss a screenshot overlay.',
      ],
      crowded: [
        'When your menu bar is packed with icons',
        'Speeds automatically tuck clear of overflowing status icons and long app menus like Xcode so nothing gets covered.',
      ],
      sleep: [
        'When you close the lid or leave your Mac overnight',
        'NetIsland never blocks Mac sleep. When you wake your Mac, live speeds and the Dynamic Island capsule come right back.',
      ],
      offline: [
        'When Wi-Fi drops or you switch networks',
        'Shows Offline right away instead of freezing old speeds on screen, and picks up immediately once you reconnect.',
      ],
    },
    zh: {
      fullscreen: [
        '全屏看视频或放演示文稿时',
        '自动暂停后台采样省电；退出全屏或收起截图工具后立刻恢复实时网速。',
      ],
      crowded: [
        '菜单栏图标挤满或当前应用菜单很长时',
        '自动避开右侧图标与长菜单（如 Xcode），不遮挡任何菜单选项。',
      ],
      sleep: [
        '合盖休眠或过夜唤醒时',
        '绝不阻止 Mac 正常休眠；打开盖子唤醒后，实时网速与灵动岛胶囊自动恢复。',
      ],
      offline: [
        '断网或切换网络时',
        '立刻显示“已离线”，不会把旧网速冻在屏幕上误导判断，重新联网后秒级恢复。',
      ],
    },
  };

  const SCENARIOS = {
    wifi: {
      capDown: '18.6', capDownU: 'M', capUp: '3.1', capUpU: 'K',
      down: '18.6', downU: 'MB/s', up: '3.1', upU: 'KB/s',
      iface: { en: 'en0 · 192.168.1.24', zh: 'en0 · 192.168.1.24' },
      ip: { en: 'Public 203.0.113.42 · DE', zh: '公网 203.0.113.42 · DE' },
      bearer: { en: 'Wi-Fi', zh: 'Wi-Fi' },
      vpn: { en: 'Split · 38% VPN', zh: '分流 · VPN 38%' }, vpnWarn: false,
      peak: { en: 'Peak 24.0 MB/s', zh: '峰值 24.0 MB/s' },
      downPath: 'M0 64 L24 54 L48 48 L72 52 L96 34 L120 26 L144 32 L168 18 L192 22 L216 14 L240 20 L264 11 L288 16 L308 13',
      upPath: 'M0 69 L24 66 L48 68 L72 60 L96 63 L120 55 L144 59 L168 51 L192 56 L216 49 L240 53 L264 47 L288 51 L308 49',
      rtt: '18 ms', conns: '42',
      state: { en: '38% utun · 62% direct', zh: '38% 走隧道 · 62% 直连' },
      note: {
        en: 'Calm 3-second updates with separate units for download (M) and upload (K).',
        zh: '每 3 秒平稳更新，下载（M）与上传（K）各自显示单位。',
      },
      totals: { down: '4.8 GB', up: '612 MB' },
      lenses: {
        en: {
          geo: [['Frankfurt DE · utun4', 38, false], ['Direct · Local ISP', 47, true], ['Amsterdam NL · CDN', 15, false]],
          apps: [['Xcode / swiftpm', 54, false], ['Safari', 28, true], ['Tailscale', 18, false]],
          domains: [['objects.githubusercontent.com', 52, false], ['swcdn.apple.com', 31, true], ['1.1.1.1 · DoH', 17, false]],
          protocols: [['HTTPS / TLS 1.3 · H2', 64, false], ['QUIC / HTTP/3', 29, true], ['DNS / DoH', 7, false]],
        },
        zh: {
          geo: [['法兰克福 DE · utun4', 38, false], ['直连 · 本地运营商', 47, true], ['阿姆斯特丹 NL · CDN', 15, false]],
          apps: [['Xcode / swiftpm', 54, false], ['Safari', 28, true], ['Tailscale', 18, false]],
          domains: [['objects.githubusercontent.com', 52, false], ['swcdn.apple.com', 31, true], ['1.1.1.1 · DoH', 17, false]],
          protocols: [['HTTPS / TLS 1.3 · H2', 64, false], ['QUIC / HTTP/3', 29, true], ['DNS / DoH', 7, false]],
        },
      },
    },
    vpn: {
      capDown: '64', capDownU: 'M', capUp: '4.2', capUpU: 'M',
      down: '64.3', downU: 'MB/s', up: '4.2', upU: 'MB/s',
      iface: { en: 'utun4 · 10.8.0.12', zh: 'utun4 · 10.8.0.12' },
      ip: { en: 'Public 198.51.100.7 · NL', zh: '公网 198.51.100.7 · NL' },
      bearer: { en: 'Ethernet', zh: '有线以太网' },
      vpn: { en: 'Full VPN · 100%', zh: '全局 VPN · 100%' }, vpnWarn: false,
      peak: { en: 'Peak 72.5 MB/s', zh: '峰值 72.5 MB/s' },
      downPath: 'M0 46 L24 30 L48 16 L72 14 L96 11 L120 15 L144 9 L168 12 L192 8 L216 11 L240 10 L264 13 L288 9 L308 11',
      upPath: 'M0 64 L24 58 L48 52 L72 54 L96 47 L120 49 L144 45 L168 48 L192 43 L216 46 L240 44 L264 47 L288 42 L308 45',
      rtt: '41 ms', conns: '68',
      state: { en: '100% via utun4', zh: '100% 经 utun4 隧道' },
      note: {
        en: 'Full VPN download: capsule stays compact at 64 M while the popover shows 64.3 MB/s and 100% VPN routing.',
        zh: '全局 VPN 下载：顶部胶囊保持简洁显示 64 M，展开面板可看 64.3 MB/s 与 100% 隧道路由。',
      },
      totals: { down: '18.2 GB', up: '2.4 GB' },
      lenses: {
        en: {
          geo: [['Amsterdam NL · utun4', 100, false]],
          apps: [['Docker / pull', 66, false], ['Git / ssh', 21, true], ['Browser', 13, false]],
          domains: [['registry-1.docker.io', 66, false], ['github.com', 21, true], ['pypi.org', 13, false]],
          protocols: [['HTTPS / TLS 1.3 · H2', 71, false], ['WireGuard / UDP', 22, true], ['SSH', 7, false]],
        },
        zh: {
          geo: [['阿姆斯特丹 NL · utun4', 100, false]],
          apps: [['Docker / pull', 66, false], ['Git / ssh', 21, true], ['Browser', 13, false]],
          domains: [['registry-1.docker.io', 66, false], ['github.com', 21, true], ['pypi.org', 13, false]],
          protocols: [['HTTPS / TLS 1.3 · H2', 71, false], ['WireGuard / UDP', 22, true], ['SSH', 7, false]],
        },
      },
    },
    hotspot: {
      capDown: '6.8', capDownU: 'M', capUp: '820', capUpU: 'K',
      down: '6.8', downU: 'MB/s', up: '820.4', upU: 'KB/s',
      iface: { en: 'en0 · iPhone 5G', zh: 'en0 · iPhone 5G' },
      ip: { en: 'Public 192.0.2.91 · US', zh: '公网 192.0.2.91 · US' },
      bearer: { en: '5G Hotspot · Metered', zh: '5G 热点 · 计费' },
      vpn: { en: 'Direct', zh: '直连' }, vpnWarn: true,
      peak: { en: 'Peak 9.4 MB/s', zh: '峰值 9.4 MB/s' },
      downPath: 'M0 58 L24 50 L48 44 L72 56 L96 36 L120 42 L144 30 L168 38 L192 26 L216 33 L240 28 L264 35 L288 24 L308 29',
      upPath: 'M0 66 L24 62 L48 59 L72 64 L96 54 L120 58 L144 50 L168 55 L192 48 L216 53 L240 50 L264 56 L288 49 L308 52',
      rtt: '34 ms', conns: '19',
      state: { en: 'Metered · Direct', zh: '计费热点 · 直连' },
      note: {
        en: 'Spots your iPhone 5G hotspot automatically so background downloads do not surprise your data plan.',
        zh: '自动识别 iPhone 5G 个人热点并标出计费提醒，防止后台跑流量。',
      },
      totals: { down: '312 MB', up: '48 MB' },
      lenses: {
        en: {
          geo: [['Direct · 5G Cellular', 100, true]],
          apps: [['Slack / Mail', 44, false], ['Terminal / ssh', 35, true], ['Safari', 21, false]],
          domains: [['slack-edge.com', 44, false], ['api.github.com', 35, true], ['apple.com', 21, false]],
          protocols: [['QUIC / HTTP/3', 51, true], ['HTTPS / TLS 1.3', 42, false], ['DNS', 7, false]],
        },
        zh: {
          geo: [['直连 · 5G 蜂窝', 100, true]],
          apps: [['Slack / Mail', 44, false], ['Terminal / ssh', 35, true], ['Safari', 21, false]],
          domains: [['slack-edge.com', 44, false], ['api.github.com', 35, true], ['apple.com', 21, false]],
          protocols: [['QUIC / HTTP/3', 51, true], ['HTTPS / TLS 1.3', 42, false], ['DNS', 7, false]],
        },
      },
    },
    offline: {
      capDown: '0', capDownU: 'K', capUp: '0', capUpU: 'K',
      down: '0.0', downU: 'KB/s', up: '0.0', upU: 'KB/s',
      iface: { en: 'No active interface', zh: '无活跃接口' },
      ip: { en: 'Public —', zh: '公网 —' },
      bearer: { en: 'Offline', zh: '已离线' },
      vpn: { en: 'No route', zh: '无路由' }, vpnWarn: true,
      peak: { en: 'Peak 0.0 KB/s', zh: '峰值 0.0 KB/s' },
      downPath: 'M0 70 L308 70',
      upPath: 'M0 71 L308 71',
      rtt: '—', conns: '0',
      state: { en: 'Offline', zh: '网络断开' },
      note: {
        en: 'Marks Offline immediately when the connection drops instead of freezing old speeds.',
        zh: '断网立刻提示已离线，不会停留在断开前的旧数字上。',
      },
      totals: { down: '4.8 GB', up: '612 MB' },
      lenses: {
        en: {
          geo: [['No active route', 0, false]],
          apps: [['Waiting for network', 0, false]],
          domains: [['No active DNS lookups', 0, false]],
          protocols: [['No active sockets', 0, false]],
        },
        zh: {
          geo: [['无活跃路由', 0, false]],
          apps: [['等待网络恢复', 0, false]],
          domains: [['无活跃解析', 0, false]],
          protocols: [['无活跃连接', 0, false]],
        },
      },
    },
  };

  // Page copy lives in i18n.js, which also owns the language toggle and runs
  // before this script. The demos below only read the language.
  let lang = document.documentElement.lang === 'zh-CN' ? 'zh' : 'en';
  let currentHeroLens = 'geo';
  let currentMode = 'systemPill';
  let currentEdge = 'fullscreen';
  let currentScenario = 'wifi';
  let currentWbLens = 'geo';
  let totalsZeroed = false;

  function renderShares(ul, rows) {
    ul.innerHTML = rows
      .map(([name, pct, alt]) => {
        const w = Math.max(0, Math.min(100, pct));
        return `<li>
          <span class="share-name">${name}</span>
          <span class="share-track"><span class="share-bar${alt ? ' is-alt' : ''}" style="width:${w}%"></span></span>
          <span class="share-pct">${pct}%</span>
        </li>`;
      })
      .join('');
  }

  function renderHeroLens() {
    const rows = HERO_LENSES[lang][currentHeroLens];
    renderShares(document.getElementById('hero-shares'), rows);
    document.querySelectorAll('[data-hero-lens]').forEach((btn) => {
      const on = btn.dataset.heroLens === currentHeroLens;
      btn.classList.toggle('is-active', on);
      btn.setAttribute('aria-selected', String(on));
    });
  }

  function renderMode() {
    const stage = document.getElementById('mode-stage');
    stage.dataset.mode = currentMode;
    const info = MODES[lang][currentMode];
    document.getElementById('mode-active-name').textContent = info.name;
    document.getElementById('mode-silenced-note').textContent = info.silenced;
    document.getElementById('chosen-mode-name').textContent = info.name;
    document.getElementById('chosen-mode-req').textContent = info.req;
    document.querySelectorAll('[data-pick-mode]').forEach((btn) => {
      const on = btn.dataset.pickMode === currentMode;
      btn.classList.toggle('is-selected', on);
      btn.setAttribute('aria-pressed', String(on));
    });
  }

  function renderEdge() {
    const [title, desc] = EDGES[lang][currentEdge];
    const panel = document.getElementById('edge-panel');
    panel.innerHTML = `<p class="edge-cause"><strong>${title}</strong></p>
      <p class="edge-fix">${desc}</p>`;
    document.querySelectorAll('[data-edge]').forEach((btn) => {
      const on = btn.dataset.edge === currentEdge;
      btn.classList.toggle('is-active', on);
      btn.setAttribute('aria-selected', String(on));
    });
  }

  function renderResetBox(confirming) {
    const box = document.getElementById('wb-reset-box');
    if (!confirming) {
      box.innerHTML = `<button type="button" class="inline-action" id="wb-reset-btn">${lang === 'en' ? 'Reset totals' : '重置累计'}</button>`;
      document.getElementById('wb-reset-btn').addEventListener('click', () => renderResetBox(true));
      return;
    }
    box.innerHTML = `
      <button type="button" class="inline-action is-danger" id="wb-confirm-reset">${lang === 'en' ? 'Confirm' : '确认清零'}</button>
      <button type="button" class="inline-action" id="wb-cancel-reset">${lang === 'en' ? 'Cancel' : '取消'}</button>
    `;
    document.getElementById('wb-confirm-reset').addEventListener('click', () => {
      totalsZeroed = true;
      renderWorkbench();
      renderResetBox(false);
    });
    document.getElementById('wb-cancel-reset').addEventListener('click', () => renderResetBox(false));
  }

  function renderWorkbench() {
    const s = SCENARIOS[currentScenario];
    document.getElementById('wb-cap-down').textContent = s.capDown;
    document.getElementById('wb-cap-down-u').textContent = s.capDownU;
    document.getElementById('wb-cap-up').textContent = s.capUp;
    document.getElementById('wb-cap-up-u').textContent = s.capUpU;

    document.getElementById('wb-down').textContent = s.down;
    document.getElementById('wb-down-u').textContent = s.downU;
    document.getElementById('wb-up').textContent = s.up;
    document.getElementById('wb-up-u').textContent = s.upU;
    document.getElementById('wb-iface').textContent = s.iface[lang];
    document.getElementById('wb-ip').textContent = s.ip[lang];
    document.getElementById('wb-bearer').textContent = s.bearer[lang];
    const vpnEl = document.getElementById('wb-vpn');
    vpnEl.textContent = s.vpn[lang];
    vpnEl.classList.toggle('is-warn', s.vpnWarn);

    document.getElementById('wb-peak').textContent = s.peak[lang];
    document.getElementById('wb-line-down').setAttribute('d', s.downPath);
    document.getElementById('wb-fill-down').setAttribute('d', `${s.downPath} L308 72 L0 72 Z`);
    document.getElementById('wb-line-up').setAttribute('d', s.upPath);
    document.getElementById('wb-fill-up').setAttribute('d', `${s.upPath} L308 72 L0 72 Z`);

    document.getElementById('wb-rtt').textContent = s.rtt;
    document.getElementById('wb-conns').textContent = s.conns;
    document.getElementById('wb-state-text').textContent = s.state[lang];
    document.getElementById('wb-cadence-note').textContent = s.note[lang];

    const bootLabel = lang === 'en' ? 'Since boot' : '本次开机';
    const dTotal = totalsZeroed ? '0.0 KB' : s.totals.down;
    const uTotal = totalsZeroed ? '0.0 KB' : s.totals.up;
    document.getElementById('wb-totals').innerHTML = `<span class="dim">${bootLabel}</span> <span class="nowrap">↓ ${dTotal}</span> · <span class="nowrap">↑ ${uTotal}</span>`;

    renderShares(document.getElementById('wb-shares'), s.lenses[lang][currentWbLens]);

    document.querySelectorAll('[data-scenario]').forEach((btn) => {
      const on = btn.dataset.scenario === currentScenario;
      btn.classList.toggle('is-active', on);
      btn.setAttribute('aria-pressed', String(on));
    });
    document.querySelectorAll('[data-wb-lens]').forEach((btn) => {
      const on = btn.dataset.wbLens === currentWbLens;
      btn.classList.toggle('is-active', on);
      btn.setAttribute('aria-selected', String(on));
    });
  }

  function renderDemos() {
    renderHeroLens();
    renderMode();
    renderEdge();
    renderWorkbench();
    renderResetBox(false);
  }

  document.querySelectorAll('[data-hero-lens]').forEach((btn) => {
    btn.addEventListener('click', () => {
      currentHeroLens = btn.dataset.heroLens;
      renderHeroLens();
    });
  });

  document.querySelectorAll('[data-pick-mode]').forEach((btn) => {
    btn.addEventListener('click', () => {
      currentMode = btn.dataset.pickMode;
      renderMode();
    });
  });

  document.getElementById('mode-reset').addEventListener('click', () => {
    currentMode = 'systemPill';
    renderMode();
  });

  document.querySelectorAll('[data-edge]').forEach((btn) => {
    btn.addEventListener('click', () => {
      currentEdge = btn.dataset.edge;
      renderEdge();
    });
  });

  document.querySelectorAll('[data-scenario]').forEach((btn) => {
    btn.addEventListener('click', () => {
      currentScenario = btn.dataset.scenario;
      totalsZeroed = false;
      renderWorkbench();
      renderResetBox(false);
    });
  });

  document.querySelectorAll('[data-wb-lens]').forEach((btn) => {
    btn.addEventListener('click', () => {
      currentWbLens = btn.dataset.wbLens;
      renderWorkbench();
    });
  });

  document.getElementById('lang-toggle').addEventListener('click', () => {
    // i18n.js switched the page first: its listener was added before this one.
    lang = document.documentElement.lang === 'zh-CN' ? 'zh' : 'en';
    renderDemos();
    syncCadenceControl();
  });

  // Calm 3-second perpetual micro-interaction on the inline hero capsule & popover
  const HERO_TICKS = [
    {
      down: '18.6', downU: 'M', fullDownU: 'MB/s',
      up: '3.1', upU: 'K', fullUpU: 'KB/s',
      downPath: 'M0 68 L14 60 L28 52 L42 57 L56 38 L70 28 L84 35 L98 22 L112 27 L126 14 L140 18 L154 31 L168 21 L182 11 L196 16 L210 9 L224 18 L238 14 L252 7 L266 15 L280 12 L294 18 L308 14',
      upPath: 'M0 73 L28 69 L56 71 L84 62 L112 65 L140 56 L168 61 L196 53 L224 58 L252 50 L280 55 L308 52',
    },
    {
      down: '21', downU: 'M', fullDownU: 'MB/s',
      up: '4.4', upU: 'K', fullUpU: 'KB/s',
      downPath: 'M0 60 L14 52 L28 57 L42 38 L56 28 L70 35 L84 22 L98 27 L112 14 L126 18 L140 31 L154 21 L168 11 L182 16 L196 9 L210 18 L224 14 L238 7 L252 15 L266 12 L280 18 L294 14 L308 10',
      upPath: 'M0 69 L28 71 L56 62 L84 65 L112 56 L140 61 L168 53 L196 58 L224 50 L252 55 L280 52 L308 47',
    },
    {
      down: '16', downU: 'M', fullDownU: 'MB/s',
      up: '2.8', upU: 'K', fullUpU: 'KB/s',
      downPath: 'M0 52 L14 57 L28 38 L42 28 L56 35 L70 22 L84 27 L98 14 L112 18 L126 31 L140 21 L154 11 L168 16 L182 9 L196 18 L210 14 L224 7 L238 15 L252 12 L266 18 L280 14 L294 10 L308 20',
      upPath: 'M0 71 L28 62 L56 65 L84 56 L112 61 L140 53 L168 58 L196 50 L224 55 L252 52 L280 47 L308 55',
    },
  ];
  let heroTickIdx = 0;
  let cadenceRunning = !window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  let cadenceTimer = null;

  function applyHeroTick(t) {
    ['inline-down', 'stage-down', 'pop-down'].forEach((id) => {
      const el = document.getElementById(id);
      if (el) el.textContent = t.down;
    });
    ['inline-down-u', 'stage-down-u'].forEach((id) => {
      const el = document.getElementById(id);
      if (el) el.textContent = t.downU;
    });
    const pdu = document.getElementById('pop-down-u');
    if (pdu) pdu.textContent = t.fullDownU;

    ['inline-up', 'stage-up', 'pop-up'].forEach((id) => {
      const el = document.getElementById(id);
      if (el) el.textContent = t.up;
    });
    ['inline-up-u', 'stage-up-u'].forEach((id) => {
      const el = document.getElementById(id);
      if (el) el.textContent = t.upU;
    });
    const puu = document.getElementById('pop-up-u');
    if (puu) puu.textContent = t.fullUpU;

    const ld = document.getElementById('hero-line-down');
    const fd = document.getElementById('hero-fill-down');
    const lu = document.getElementById('hero-line-up');
    const fu = document.getElementById('hero-fill-up');
    if (ld) ld.setAttribute('d', t.downPath);
    if (fd) fd.setAttribute('d', `${t.downPath} L308 76 L0 76 Z`);
    if (lu) lu.setAttribute('d', t.upPath);
    if (fu) fu.setAttribute('d', `${t.upPath} L308 76 L0 76 Z`);
  }

  function syncCadenceControl() {
    const btn = document.getElementById('cadence-toggle');
    const pill = document.getElementById('inline-hero-pill');
    if (pill) pill.classList.toggle('is-paused', !cadenceRunning);
    if (btn) {
      btn.setAttribute('aria-pressed', String(cadenceRunning));
      btn.textContent = cadenceRunning
        ? (lang === 'en' ? '3 s sample · Pause' : '3 秒示例 · 暂停')
        : (lang === 'en' ? '3 s sample · Resume' : '3 秒示例 · 继续');
    }
    if (cadenceTimer) { clearInterval(cadenceTimer); cadenceTimer = null; }
    if (cadenceRunning) {
      cadenceTimer = setInterval(() => {
        heroTickIdx = (heroTickIdx + 1) % HERO_TICKS.length;
        applyHeroTick(HERO_TICKS[heroTickIdx]);
      }, 3000);
    }
  }

  const cadenceBtn = document.getElementById('cadence-toggle');
  if (cadenceBtn) {
    cadenceBtn.addEventListener('click', () => {
      cadenceRunning = !cadenceRunning;
      syncCadenceControl();
    });
  }

  const copyBtn = document.getElementById('copy-cmd-btn');
  if (copyBtn) {
    copyBtn.addEventListener('click', () => {
      const cmd = document.getElementById('xattr-cmd').textContent;
      navigator.clipboard?.writeText(cmd).catch(() => {});
      copyBtn.textContent = lang === 'en' ? 'Copied' : '已复制';
      setTimeout(() => {
        copyBtn.textContent = lang === 'en' ? 'Copy' : '复制';
      }, 1500);
    });
  }

  renderHeroLens();
  renderMode();
  renderEdge();
  renderWorkbench();
  renderResetBox(false);
  syncCadenceControl();
})();
