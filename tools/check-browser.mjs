#!/usr/bin/env node
// Browser checks for the NetIsland site: real layout, real toggle.
// Drives headless Chrome over CDP with the WebSocket client built into
// Node 22. No dependencies.
//
// Checks (all FAIL -> exit 1):
//   1440x900 and 390x844, light and dark, English and Chinese:
//     - no horizontal overflow
//     - visible interactive elements are at least 24px in both dimensions
//   once: Tab reaches the skip link; prefers-reduced-motion is honoured.
//
// --axe additionally runs axe-core (pinned, vendored in tools/vendor/,
// MPL-2.0, see tools/vendor/LICENSE.axe-core.txt) against the served page.

import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { mkdtempSync } from 'node:fs';
import { join, extname, dirname } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';

const siteDir = new URL('../site/', import.meta.url).pathname;
const axeSource = await readFile(join(dirname(fileURLToPath(import.meta.url)), 'vendor', 'axe.min.js'), 'utf8');
const CHROME = process.env.CHROME_BIN || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const SIZES = [[1440, 900], [390, 844]];

// --- static server -----------------------------------------------------------
const MIME = { '.html': 'text/html', '.css': 'text/css', '.js': 'text/javascript', '.svg': 'image/svg+xml', '.png': 'image/png' };
const server = createServer(async (req, res) => {
  try {
    const url = new URL(req.url, 'http://x');
    let p = url.pathname === '/' ? 'index.html' : url.pathname.replace(/^\//, '');
    const body = await readFile(join(siteDir, p));
    res.writeHead(200, { 'content-type': MIME[extname(p)] || 'application/octet-stream' });
    res.end(body);
  } catch {
    res.writeHead(404); res.end('not found');
  }
});
await new Promise(r => server.listen(0, '127.0.0.1', r));
const base = `http://127.0.0.1:${server.address().port}`;
console.log(`serving ${siteDir} at ${base}`);

// --- chrome + CDP ------------------------------------------------------------
const userDataDir = mkdtempSync(join(tmpdir(), 'ni-chrome-'));
const chrome = spawn(CHROME, [
  '--headless=new', '--remote-debugging-port=0', '--user-data-dir=' + userDataDir,
  '--no-first-run', '--no-default-browser-check', '--disable-gpu',
  // Chrome >= 158 fails to initialise its own child-process sandbox inside
  // nested-sandbox environments, which leaves every page target dead; the
  // renderer sandbox is not doing useful work for a throwaway profile.
  '--no-sandbox',
  // Chrome >= 111 silently drops DevTools websocket traffic whose Origin
  // header is not whitelisted; the built-in client always sends one.
  '--remote-allow-origins=*', 'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'] });

const wsUrl = await new Promise((resolve, reject) => {
  let buf = '';
  const timer = setTimeout(() => reject(new Error('chrome did not report a DevTools socket')), 15000);
  chrome.stderr.on('data', d => {
    buf += d.toString();
    const m = buf.match(/ws:\/\/[^\s]+/);
    if (m) { clearTimeout(timer); resolve(m[0]); }
  });
  chrome.on('exit', () => { clearTimeout(timer); reject(new Error('chrome exited early:\n' + buf)); });
});

// Open a tab and connect straight to its target-level socket: browser-level
// attach with flattened sessions proved flaky on current Chrome builds.
const debugPort = new URL(wsUrl).port;
const tab = await (await fetch(`http://127.0.0.1:${debugPort}/json/new?about:blank`, { method: 'PUT' })).json();
const ws = new WebSocket(tab.webSocketDebuggerUrl);
await new Promise((r, j) => { ws.onopen = r; ws.onerror = j; });

let nextId = 1;
const pending = new Map();
const eventWaiters = [];
ws.onmessage = e => {
  const msg = JSON.parse(e.data);
  if (msg.id && pending.has(msg.id)) {
    const { resolve, reject } = pending.get(msg.id);
    pending.delete(msg.id);
    msg.error ? reject(new Error(msg.error.message)) : resolve(msg.result);
  } else if (msg.method) {
    for (let i = eventWaiters.length - 1; i >= 0; i--) {
      const w = eventWaiters[i];
      if (w.method === msg.method) {
        eventWaiters.splice(i, 1);
        w.resolve(msg.params);
      }
    }
  }
};
function send(method, params = {}) {
  const id = nextId++;
  return new Promise((resolve, reject) => {
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
}
function waitEvent(method, timeout = 15000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`timeout waiting for ${method}`)), timeout);
    eventWaiters.push({ method, resolve: p => { clearTimeout(timer); resolve(p); } });
  });
}
const sleep = ms => new Promise(r => setTimeout(r, ms));

await send('Page.enable');

async function goto(url, { fresh = false } = {}) {
  if (fresh) {
    const loaded0 = waitEvent('Page.loadEventFired');
    await send('Page.navigate', { url });
    await loaded0;
    await evalJs(`try { localStorage.clear() } catch (e) {}`);
  }
  const loaded = waitEvent('Page.loadEventFired');
  await send('Page.navigate', { url });
  await loaded;
  await sleep(120); // let i18n.js settle
}
async function evalJs(expression) {
  const r = await send('Runtime.evaluate', { expression, returnByValue: true });
  if (r.exceptionDetails) throw new Error(r.exceptionDetails.text + ' ' + JSON.stringify(r.exceptionDetails.exception?.description || ''));
  return r.result.value;
}
async function setViewport(width, height) {
  await send('Emulation.setDeviceMetricsOverride',
    { width, height, deviceScaleFactor: 1, mobile: width < 500 });
}
let scheme = 'dark';
async function setScheme(value) {
  scheme = value;
  await send('Emulation.setEmulatedMedia',
    { features: [{ name: 'prefers-color-scheme', value }] });
}

const OVERFLOW_JS = `(() => {
  const d = document.documentElement;
  return { inner: window.innerWidth, scroll: Math.max(d.scrollWidth, document.body.scrollWidth) };
})()`;
const TAP_JS = `(() => {
  const bad = [];
  for (const el of document.querySelectorAll('a, button')) {
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) continue;
    if (r.right < 0 || r.bottom < 0 || r.left >= window.innerWidth) continue;
    if (r.width < 24 || r.height < 24) {
      const href = el.getAttribute('href');
      bad.push((el.id ? '#' + el.id : el.tagName.toLowerCase() + (href ? '[' + href + ']' : '')) + ' ' + Math.round(r.width) + 'x' + Math.round(r.height));
    }
  }
  return bad;
})()`;
// menu.js sets the fold up only for a nav whose direct children are all links.
const FOLD_JS = `(() => {
  const nav = document.querySelector('nav[data-ts-menu]');
  const trigger = nav.querySelector('.ts-fold');
  if (!trigger) return { ran: false };
  const visible = [...nav.querySelectorAll('a:not([rel~=home])')].filter((a) => a.getBoundingClientRect().width > 0).length;
  return { ran: true, shown: !trigger.hidden, visible };
})()`;

let failed = 0;
const fail = (name, detail) => { console.log(`FAIL ${name}${detail ? ' — ' + detail : ''}`); failed++; };
const pass = name => console.log(`PASS ${name}`);
const check = (name, cond, detail) => cond ? pass(name) : fail(name, detail);

for (const [width, height] of SIZES) {
  for (const s of ['dark', 'light']) {
    await setViewport(width, height);
    await setScheme(s);
    await goto(base + '/', { fresh: true });
    const label = `${width}x${height} ${s}`;

    let v = await evalJs(OVERFLOW_JS);
    check(`${label} en: no horizontal overflow`, v.scroll <= v.inner, `scrollWidth ${v.scroll} > ${v.inner}`);
    let tap = await evalJs(TAP_JS);
    check(`${label} en: tap targets >= 24px`, tap.length === 0, tap.join(', '));

    await evalJs(`document.getElementById('lang-toggle').click()`);
    await sleep(80);
    const zhText = await evalJs(`document.querySelector('[data-i18n="nav_features"]').textContent`);
    check(`${label} zh: toggle switches to Chinese`, zhText === '功能', zhText);
    const zhInstall = await evalJs(`document.querySelector('[data-i18n="p8_gh_p"]').textContent`);
    check(`${label} zh: install copy describes the notarized zip`, /Apple 公证/.test(zhInstall) && !/暂未做/.test(zhInstall), zhInstall.slice(0, 48));
    const zhDownload = await evalJs(`document.querySelector('[data-i18n="p8_download"]').textContent`);
    check(`${label} zh: download button names a zip`, /\.zip/.test(zhDownload) && !/DMG/i.test(zhDownload), zhDownload);
    v = await evalJs(OVERFLOW_JS);
    check(`${label} zh: no horizontal overflow`, v.scroll <= v.inner, `scrollWidth ${v.scroll} > ${v.inner}`);
    tap = await evalJs(TAP_JS);
    check(`${label} zh: tap targets >= 24px`, tap.length === 0, tap.join(', '));
    const fold = await evalJs(FOLD_JS);
    const wantFold = width <= 480;
    check(`${label} zh: nav ${wantFold ? 'links fold behind Menu' : 'links stay in the bar'}`,
      fold.ran && fold.shown === wantFold && fold.visible === (wantFold ? 0 : 4),
      fold.ran ? `Menu ${fold.shown ? 'shown' : 'hidden'}, ${fold.visible} links visible` : 'menu.js did not set the fold up');
  }
}

// Tab reaches the skip link first.
{
  await setViewport(1440, 900);
  await goto(base + '/', { fresh: true });
  await send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Tab', code: 'Tab', windowsVirtualKeyCode: 9 });
  await send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Tab', code: 'Tab', windowsVirtualKeyCode: 9 });
  await sleep(80);
  const active = await evalJs(`(() => { const el = document.activeElement;
    return el ? (el.className || el.tagName) : 'none'; })()`);
  check('Tab reaches the skip link', String(active).includes('skip-link'), String(active));
}

// prefers-reduced-motion is honoured.
{
  await send('Emulation.setEmulatedMedia',
    { features: [{ name: 'prefers-reduced-motion', value: 'reduce' }] });
  await goto(base + '/');
  const ok = await evalJs(`matchMedia('(prefers-reduced-motion: reduce)').matches
    && getComputedStyle(document.documentElement)['scroll-behavior'] === 'auto'`);
  check('reduced motion: smooth scrolling is disabled', !!ok);
  await send('Emulation.setEmulatedMedia', { features: [] });
}

// axe-core, pinned and vendored.
if (process.argv.includes('--axe')) {
  console.log('--- axe-core (default page, dark) ---');
  await setViewport(1440, 900);
  await goto(base + '/', { fresh: true });
  const r = await send('Runtime.evaluate', {
    expression: `(async () => {
      ${axeSource}
      const res = await axe.run(document);
      return res.violations.map(v => ({ id: v.id, impact: v.impact, help: v.help, nodes: v.nodes.map(n => n.target.join(' ')) }));
    })()`,
    returnByValue: true,
    awaitPromise: true,
  });
  if (r.exceptionDetails) fail('axe-core failed to run', r.exceptionDetails.text);
  else {
    const v = r.result.value;
    check('axe-core: no violations', v.length === 0, v.map(x => `${x.id} (${x.impact}) on ${x.nodes.join(', ')}`).join('; '));
  }
}

ws.close();
chrome.kill();
server.close();
console.log(failed ? `\n${failed} failed` : '\nall browser checks passed');
process.exit(failed ? 1 : 0);
