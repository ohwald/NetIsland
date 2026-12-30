(() => {
  'use strict';

  // Page copy lives in i18n.js, which also owns the language toggle and runs
  // before this script. The drawn demos below read the demo and edge tables
  // (NI_COPY) from there and carry no copy of their own.
  const COPY = (typeof NI_COPY !== 'undefined' && NI_COPY)
    ? NI_COPY
    : { demo: { en: {}, zh: {} }, edges: { en: {}, zh: {} } };
  const $ = (id) => document.getElementById(id);
  const setNum = (id, v) => { const el = $(id); if (el) el.textContent = v; };
  const setPath = (id, d) => { const el = $(id); if (el) el.setAttribute('d', d); };

  let lang = document.documentElement.lang === 'zh-CN' ? 'zh' : 'en';

  // --- Hero: the drawn capsule and card tick through documentation values.
  // The paths match the tick values; units follow SpeedFormat's automatic
  // units (M/K compact, MB/s, KB/s expanded).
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

  let tick = 0;
  function renderTick() {
    const t = HERO_TICKS[tick % HERO_TICKS.length];
    tick += 1;
    setNum('inline-down', t.down); setNum('inline-down-u', t.downU);
    setNum('inline-up', t.up); setNum('inline-up-u', t.upU);
    setNum('stage-down', t.down); setNum('stage-down-u', t.downU);
    setNum('stage-up', t.up); setNum('stage-up-u', t.upU);
    setNum('pop-down', t.down); setNum('pop-down-u', t.fullDownU);
    setNum('pop-up', t.up); setNum('pop-up-u', t.fullUpU);
    setPath('hero-line-down', t.downPath);
    setPath('hero-fill-down', `${t.downPath} L308 76 L0 76 Z`);
    setPath('hero-line-up', t.upPath);
    setPath('hero-fill-up', `${t.upPath} L308 76 L0 76 Z`);
  }

  const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  let heroTimer = null;
  function syncHeroTicker() {
    if (heroTimer) { clearInterval(heroTimer); heroTimer = null; }
    if (reducedMotion.matches) return;  // hold one still frame
    renderTick();
    heroTimer = setInterval(renderTick, 3000);
  }
  reducedMotion.addEventListener?.('change', syncHeroTicker);

  // --- Everyday macOS tabs
  let currentEdge = 'fullscreen';
  function renderEdge() {
    const [title, desc] = COPY.edges[lang][currentEdge];
    const panel = $('edge-panel');
    panel.replaceChildren();
    const cause = document.createElement('p');
    cause.className = 'edge-cause';
    const strong = document.createElement('strong');
    strong.textContent = title;
    cause.appendChild(strong);
    const fix = document.createElement('p');
    fix.className = 'edge-fix';
    fix.textContent = desc;
    panel.append(cause, fix);
    document.querySelectorAll('[data-edge]').forEach((btn) => {
      const on = btn.dataset.edge === currentEdge;
      btn.classList.toggle('is-active', on);
      btn.setAttribute('aria-selected', String(on));
    });
  }

  // --- Live demo: scenario drives the capsule, the notice word, and the card
  let currentScenario = 'wifi';
  let totalsZeroed = false;

  function renderResetBox(confirming) {
    const box = $('wb-reset-box');
    const labels = lang === 'en'
      ? ['Reset totals', 'Confirm', 'Cancel']
      : ['清零', '确认清零', '取消'];
    box.replaceChildren();
    if (!confirming) {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'inline-action';
      btn.id = 'wb-reset-btn';
      btn.textContent = labels[0];
      box.appendChild(btn);
      btn.addEventListener('click', () => renderResetBox(true));
      return;
    }
    const confirm = document.createElement('button');
    confirm.type = 'button';
    confirm.className = 'inline-action is-danger';
    confirm.id = 'wb-confirm-reset';
    confirm.textContent = labels[1];
    const cancel = document.createElement('button');
    cancel.type = 'button';
    cancel.className = 'inline-action';
    cancel.id = 'wb-cancel-reset';
    cancel.textContent = labels[2];
    box.append(confirm, cancel);
    confirm.addEventListener('click', () => {
      totalsZeroed = true;
      renderWorkbench();
      renderResetBox(false);
    });
    cancel.addEventListener('click', () => renderResetBox(false));
  }

  function renderWorkbench() {
    const s = COPY.demo[lang][currentScenario];

    // The capsule: speeds, or the Offline word.
    const hasSpeeds = !!s.cap;
    $('wb-cap-down-wrap').hidden = !hasSpeeds;
    $('wb-cap-up-wrap').hidden = !hasSpeeds;
    const wordEl = $('wb-cap-word');
    wordEl.hidden = !s.word;
    if (s.word) wordEl.textContent = s.word;
    if (hasSpeeds) {
      setNum('wb-cap-down', s.cap[0]); setNum('wb-cap-down-u', s.cap[1]);
      setNum('wb-cap-up', s.cap[2]); setNum('wb-cap-up-u', s.cap[3]);
    }

    // The notice word beside the capsule (hotspot).
    const noticeEl = $('wb-word');
    noticeEl.hidden = !s.notice;
    if (s.notice) noticeEl.querySelector('.notice-word').textContent = s.notice;

    // The card.
    setNum('wb-down', s.down[0]); setNum('wb-down-u', s.down[1]);
    setNum('wb-up', s.up[0]); setNum('wb-up-u', s.up[1]);
    $('wb-bearer').textContent = s.bearer;
    $('wb-region').hidden = !s.region;
    if (s.region) $('wb-region').textContent = s.region;
    $('wb-bearer').classList.toggle('is-warn', currentScenario === 'hotspot');
    $('wb-peak').textContent = s.peak;
    setPath('wb-line-down', s.downPath);
    setPath('wb-fill-down', `${s.downPath} L308 76 L0 76 Z`);
    setPath('wb-line-up', s.upPath);
    setPath('wb-fill-up', `${s.upPath} L308 76 L0 76 Z`);

    const totals = totalsZeroed
      ? (lang === 'en' ? '↓ 0.0 KB · ↑ 0.0 KB' : '↓ 0.0 KB · ↑ 0.0 KB')
      : s.totals;
    $('wb-totals').textContent = totals;

    $('wb-route').textContent = s.route || '';
    $('wb-wifichip').textContent = s.chip || '';
    $('wb-route-row').hidden = !s.route;

    $('wb-note').textContent = s.note;

    document.querySelectorAll('[data-scenario]').forEach((btn) => {
      const on = btn.dataset.scenario === currentScenario;
      btn.classList.toggle('is-active', on);
      btn.setAttribute('aria-pressed', String(on));
    });
  }

  function renderDemos() {
    renderEdge();
    renderWorkbench();
    renderResetBox(false);
  }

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

  $('lang-toggle').addEventListener('click', () => {
    // i18n.js switched the page first: its listener was added before this one.
    lang = document.documentElement.lang === 'zh-CN' ? 'zh' : 'en';
    renderDemos();
  });

  const copyBtn = $('copy-cmd-btn');
  if (copyBtn) {
    copyBtn.addEventListener('click', () => {
      const cmd = $('build-cmd').textContent;
      navigator.clipboard?.writeText(cmd).catch(() => {});
      copyBtn.textContent = lang === 'en' ? 'Copied' : '已复制';
      setTimeout(() => {
        copyBtn.textContent = lang === 'en' ? 'Copy' : '复制';
      }, 1500);
    });
  }

  syncHeroTicker();
  renderDemos();
})();
