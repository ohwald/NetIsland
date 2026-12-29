#!/usr/bin/env node
// Renders the Mac App Store screenshots: three 16:10 captures per locale
// (2880x1800, JPEG, no alpha), drawn off screen by headless Chrome over CDP
// with the WebSocket client built into Node 22. No dependencies.
//
//   node tools/make_store_shots.mjs [out-dir]    default .release/store/shots/
//
// Each capture shows only what the sandboxed edition has (no Apps, Domains
// or Protocols tabs) and uses RFC 5737 / 3849 addresses, like the site's
// captures. tools/push_store_listing.mjs uploads what this writes.
//
//   1-island    the compact, expanded and minimal Dynamic Island
//   2-notices   the capsule's notices, and the menu bar on other Macs
//   3-panel     the panel that opens under the capsule

import { spawn } from 'node:child_process';
import { mkdirSync, mkdtempSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';

const CHROME = process.env.CHROME_BIN || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const OUT = process.argv[2] || '.release/store/shots';
const WIDTH = 1440, HEIGHT = 900, SCALE = 2; // 2880x1800: a size App Store Connect takes
const LOCALES = ['en-US', 'zh-Hans'];
const SLIDES = ['1-island', '2-notices', '3-panel'];

// --- chrome + CDP (the same client as tools/check-browser.mjs) -----------------
const userDataDir = mkdtempSync(join(tmpdir(), 'ni-chrome-'));
const chrome = spawn(CHROME, [
  '--headless=new', '--remote-debugging-port=0', '--user-data-dir=' + userDataDir,
  '--no-first-run', '--no-default-browser-check', '--disable-gpu', '--no-sandbox',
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
const port = new URL(wsUrl).port;
const tab = await (await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: 'PUT' })).json();
const ws = new WebSocket(tab.webSocketDebuggerUrl);
await new Promise((r, j) => { ws.onopen = r; ws.onerror = j; });

let nextId = 1;
const pending = new Map();
ws.onmessage = e => {
  const msg = JSON.parse(e.data);
  if (!msg.id || !pending.has(msg.id)) return;
  const { resolve, reject } = pending.get(msg.id);
  pending.delete(msg.id);
  msg.error ? reject(new Error(msg.error.message)) : resolve(msg.result);
};
function send(method, params = {}) {
  const id = nextId++;
  return new Promise((resolve, reject) => {
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
}

// --- the pages ------------------------------------------------------------------
const CSS = `
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  width: ${WIDTH}px; height: ${HEIGHT}px; overflow: hidden;
  font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "SF Pro Text", "PingFang SC", "Helvetica Neue", sans-serif;
  -webkit-font-smoothing: antialiased; text-rendering: optimizeLegibility;
  color: #F5F5F7; background: #06080E;
}
.canvas {
  position: relative; width: ${WIDTH}px; height: ${HEIGHT}px; overflow: hidden; line-height: 1.3;
  background:
    radial-gradient(1100px 680px at 50% 0%, rgba(36, 98, 214, 0.24), transparent 68%),
    radial-gradient(760px 540px at 18% 92%, rgba(20, 128, 134, 0.14), transparent 64%),
    radial-gradient(700px 520px at 84% 88%, rgba(44, 72, 186, 0.16), transparent 62%),
    linear-gradient(180deg, #090D16 0%, #06080F 55%, #05070C 100%);
  display: flex; flex-direction: column; align-items: center; padding: 48px 72px 36px;
}
.canvas::before {
  content: ""; position: absolute; inset: 0; pointer-events: none;
  background-image: radial-gradient(rgba(255,255,255,0.03) 1px, transparent 1px);
  background-size: 28px 28px;
  mask-image: linear-gradient(180deg, rgba(0,0,0,0.45) 0%, transparent 45%);
}
.header { position: relative; z-index: 2; text-align: center; max-width: 1120px; margin-bottom: 28px; }
.eyebrow {
  display: inline-flex; align-items: center; gap: 8px; padding: 6px 14px; border-radius: 999px;
  background: rgba(255,255,255,0.07); border: 1px solid rgba(255,255,255,0.12);
  font-size: 13px; font-weight: 600; letter-spacing: 0.04em; color: rgba(245,245,247,0.84); margin-bottom: 16px;
}
.eyebrow-dot { width: 7px; height: 7px; border-radius: 50%; background: #0A84FF; box-shadow: 0 0 10px rgba(10,132,255,0.8); }
.h1 { font-size: 50px; font-weight: 700; letter-spacing: -0.026em; line-height: 1.16; color: #FFFFFF; margin-bottom: 14px; }
.sub { font-size: 20px; font-weight: 400; line-height: 1.45; color: rgba(235, 238, 245, 0.68); letter-spacing: -0.01em; }
.tnum { font-variant-numeric: tabular-nums; font-feature-settings: "tnum" 1; }

/* 1: the OLED MacBook's Dynamic Island */
.macbook-stage { position: relative; z-index: 2; width: 1260px; display: flex; flex-direction: column; align-items: center; }
.macbook-bezel {
  position: relative; width: 1260px; height: 590px; border-radius: 30px 30px 18px 18px; padding: 12px 12px 0 12px;
  background: linear-gradient(180deg, #2B2E36 0%, #16181E 12%, #0C0D11 100%);
  box-shadow: 0 40px 90px rgba(0,0,0,0.72), 0 0 0 1px rgba(255,255,255,0.14), inset 0 1px 0 rgba(255,255,255,0.22);
}
.macbook-screen {
  position: relative; width: 100%; height: 100%; border-radius: 20px 20px 8px 8px; overflow: hidden;
  background:
    radial-gradient(640px 380px at 26% 78%, rgba(18, 128, 168, 0.42), transparent 65%),
    radial-gradient(720px 440px at 78% 70%, rgba(28, 86, 214, 0.46), transparent 62%),
    radial-gradient(520px 340px at 52% 28%, rgba(62, 46, 152, 0.34), transparent 68%),
    linear-gradient(165deg, #0D1528 0%, #091122 45%, #070C18 100%);
  box-shadow: inset 0 0 0 1px rgba(255,255,255,0.06);
}
.wallpaper-waves { position: absolute; inset: 0; width: 100%; height: 100%; opacity: 0.78; }
.macos-menubar {
  position: relative; z-index: 4; height: 44px; padding: 0 26px; display: flex; align-items: center; justify-content: space-between;
  background: rgba(14, 18, 30, 0.38); backdrop-filter: blur(24px); border-bottom: 1px solid rgba(255,255,255,0.05);
  font-size: 15px; font-weight: 500; color: rgba(255,255,255,0.92);
}
.mb-left, .mb-right { display: flex; align-items: center; gap: 18px; }
.mb-app { font-weight: 700; }
.mb-item { opacity: 0.88; }
.mb-icons { display: flex; align-items: center; gap: 14px; opacity: 0.9; }
/* Pure black, no stroke, a gap below the top edge: Apple's spec for the capsule. */
.di-compact {
  position: absolute; top: 7px; left: 50%; transform: translateX(-50%); z-index: 10;
  height: 36px; padding: 0 16px; border-radius: 999px; background: #000000;
  display: flex; align-items: center; gap: 14px; box-shadow: 0 6px 18px rgba(0, 0, 0, 0.45);
}
.di-slot { display: flex; align-items: baseline; gap: 3px; min-width: 72px; font-size: 14px; font-weight: 600; color: #FFFFFF; }
.di-slot.left { justify-content: flex-end; }
.di-slot.right { justify-content: flex-start; }
.di-arrow-down { color: #0A84FF; font-size: 12px; font-weight: 700; }
.di-arrow-up { color: #5AD8A6; font-size: 12px; font-weight: 700; }
.di-unit-short { font-size: 12px; font-weight: 600; color: rgba(255,255,255,0.58); }
.camera-lens {
  position: relative; width: 14px; height: 14px; border-radius: 50%; flex-shrink: 0;
  background: radial-gradient(circle at 38% 35%, #2B3B66 0%, #10172B 48%, #04060B 100%);
  box-shadow: inset 0 0 0 1.5px rgba(80, 112, 190, 0.25);
}
.camera-lens::after { content: ""; position: absolute; top: 3.5px; left: 3.5px; width: 3.5px; height: 3.5px; border-radius: 50%; background: rgba(130, 175, 255, 0.45); }
.stage-tag {
  position: absolute; z-index: 8; display: inline-flex; align-items: center; gap: 8px; padding: 6px 13px; border-radius: 999px;
  background: rgba(12, 16, 26, 0.72); border: 1px solid rgba(255, 255, 255, 0.14);
  font-size: 12.5px; font-weight: 600; color: rgba(255,255,255,0.88); backdrop-filter: blur(12px);
}
.stage-tag-dot { width: 6px; height: 6px; border-radius: 50%; background: #0A84FF; }
.di-expanded-wrap { position: relative; z-index: 6; margin-top: 50px; display: flex; flex-direction: column; align-items: center; }
.di-expanded-label { display: inline-flex; align-items: center; gap: 8px; margin-bottom: 14px; font-size: 13px; font-weight: 600; color: rgba(255,255,255,0.68); letter-spacing: 0.02em; }
.di-expanded {
  position: relative; width: 680px; border-radius: 44px; background: #000000; padding: 20px 24px 22px;
  box-shadow: 0 32px 72px rgba(0, 0, 0, 0.72), 0 0 0 1px rgba(255, 255, 255, 0.14);
}
.di-exp-top { position: relative; display: flex; align-items: center; justify-content: space-between; padding: 6px 8px 16px; }
.di-exp-camera { position: absolute; top: -4px; left: 50%; transform: translateX(-50%); }
.di-exp-cluster { display: flex; flex-direction: column; gap: 3px; }
.di-exp-cluster.right { align-items: flex-end; }
.di-exp-speed { display: flex; align-items: baseline; gap: 6px; }
.di-exp-val { font-size: 32px; font-weight: 700; letter-spacing: -0.025em; color: #FFFFFF; }
.di-exp-val.up { font-size: 26px; font-weight: 600; }
.di-exp-unit { font-size: 14px; font-weight: 600; color: rgba(255,255,255,0.55); }
.di-exp-cap { font-size: 12px; font-weight: 500; color: rgba(255,255,255,0.45); }
.di-exp-center { display: flex; flex-direction: column; align-items: center; margin-top: 14px; }
.bearer-pill {
  display: inline-flex; align-items: center; gap: 6px; padding: 5px 12px; border-radius: 999px;
  background: rgba(255,255,255,0.10); font-size: 12.5px; font-weight: 600; color: rgba(255,255,255,0.88);
}
.di-exp-inset { border-radius: 26px; background: rgba(255,255,255,0.075); padding: 14px 16px 14px; display: flex; flex-direction: column; gap: 12px; }
.graph-box { border-radius: 14px; background: rgba(255,255,255,0.055); padding: 12px 14px; }
.di-exp-meta { display: flex; align-items: center; justify-content: space-between; padding: 0 4px; font-size: 13px; color: rgba(255,255,255,0.58); }
.di-exp-meta strong { color: #FFFFFF; font-weight: 600; }
.di-exp-route { display: flex; align-items: center; justify-content: space-between; padding: 10px 14px; border-radius: 14px; background: rgba(255,255,255,0.05); font-size: 12.5px; color: rgba(255,255,255,0.72); }
.route-pills { display: flex; align-items: center; gap: 10px; }
.route-badge { display: inline-flex; align-items: center; gap: 5px; padding: 3px 9px; border-radius: 999px; background: rgba(10,132,255,0.18); color: #64B5FF; font-weight: 600; font-size: 12px; }
.di-minimal-card { position: absolute; right: 36px; top: 68px; z-index: 8; display: flex; flex-direction: column; align-items: flex-end; gap: 8px; }
.di-minimal-row { display: flex; align-items: center; gap: 8px; }
.di-minimal-pill {
  height: 36px; padding: 0 11px; border-radius: 999px; background: #000000; border: 1px solid rgba(255,255,255,0.14);
  display: inline-flex; align-items: center; gap: 3px; font-size: 13px; font-weight: 700; color: #FFFFFF; box-shadow: 0 10px 26px rgba(0,0,0,0.45);
}
.di-minimal-other {
  height: 36px; width: 96px; border-radius: 999px; background: #000000; border: 1px solid rgba(255,255,255,0.10);
  display: inline-flex; align-items: center; justify-content: space-between; padding: 0 12px; box-shadow: 0 10px 26px rgba(0,0,0,0.45);
}
.di-minimal-caption { font-size: 12px; color: rgba(255,255,255,0.62); text-align: right; }
.slide1-footer { margin-top: 18px; display: flex; align-items: center; justify-content: center; gap: 26px; font-size: 14px; font-weight: 500; color: rgba(255,255,255,0.72); }
.f-check { display: inline-flex; align-items: center; gap: 8px; }
.f-check-icon { width: 18px; height: 18px; border-radius: 50%; background: rgba(10, 132, 255, 0.22); color: #5AC8FA; display: inline-flex; align-items: center; justify-content: center; font-size: 11px; font-weight: 700; }

/* 2: notices, and the menu bar on Macs without an island */
.slide2-body { position: relative; z-index: 2; width: 1240px; display: flex; flex-direction: column; gap: 24px; }
.s2-panel { border-radius: 26px; background: rgba(255,255,255,0.045); border: 1px solid rgba(255,255,255,0.10); padding: 24px 32px; box-shadow: 0 24px 60px rgba(0,0,0,0.36); }
.s2-section-head { display: flex; align-items: center; justify-content: space-between; margin-bottom: 20px; }
.s2-label { display: inline-flex; align-items: center; gap: 10px; font-size: 16px; font-weight: 600; color: #FFFFFF; }
.s2-tag { font-size: 12.5px; font-weight: 600; padding: 4px 11px; border-radius: 999px; background: rgba(10,132,255,0.16); color: #6BB8FF; }
.s2-tag.green { background: rgba(90,216,166,0.15); color: #5AD8A6; }
.notices-grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 22px; }
.notice-card {
  border-radius: 20px; background: linear-gradient(180deg, rgba(16, 22, 36, 0.92) 0%, rgba(10, 14, 24, 0.96) 100%);
  border: 1px solid rgba(255,255,255,0.09); padding: 18px 20px; display: flex; flex-direction: column; align-items: center; text-align: center;
}
.notice-menubar-mock {
  width: 100%; height: 54px; border-radius: 12px; margin-bottom: 16px;
  background: radial-gradient(240px 70px at 50% 0%, rgba(42, 86, 178, 0.28), transparent 72%), rgba(22, 28, 44, 0.72);
  border: 1px solid rgba(255,255,255,0.06); display: flex; align-items: center; justify-content: center;
}
.di-notice-pill { height: 36px; padding: 0 15px; border-radius: 999px; background: #000000; display: inline-flex; align-items: center; gap: 12px; box-shadow: 0 8px 22px rgba(0,0,0,0.55), 0 0 0 1px rgba(255,255,255,0.12); }
.notice-sym { font-size: 14px; font-weight: 700; display: inline-flex; align-items: center; justify-content: center; width: 18px; }
.notice-sym.warn { color: #FF9F0A; }
.notice-sym.ok { color: #FFFFFF; }
.notice-word { font-size: 13.5px; font-weight: 600; white-space: nowrap; }
.notice-word.warn { color: #FF9F0A; }
.notice-word.ok { color: #FFFFFF; }
.notice-title { font-size: 17px; font-weight: 650; color: #FFFFFF; margin-bottom: 6px; }
.notice-desc { font-size: 13.5px; line-height: 1.45; color: rgba(255,255,255,0.58); }
.menubar-demo-frame {
  border-radius: 16px; overflow: hidden; border: 1px solid rgba(255,255,255,0.12);
  background: radial-gradient(500px 160px at 70% 100%, rgba(16, 118, 224, 0.25), transparent 72%), linear-gradient(180deg, #10182B 0%, #0A101E 100%);
}
.menubar-live-strip { height: 48px; padding: 0 22px; background: rgba(15, 19, 30, 0.72); border-bottom: 1px solid rgba(255,255,255,0.07); display: flex; align-items: center; justify-content: space-between; font-size: 14px; color: rgba(255,255,255,0.9); }
.mb-live-capsule { height: 28px; padding: 0 12px; border-radius: 999px; background: #000000; border: 1px solid rgba(255,255,255,0.16); display: inline-flex; align-items: center; gap: 10px; font-size: 13px; font-weight: 600; color: #FFFFFF; box-shadow: 0 4px 12px rgba(0,0,0,0.4); }
.mb-live-sep { width: 1px; height: 12px; background: rgba(255,255,255,0.18); }
.s2-compat-foot { padding: 18px 24px; display: flex; align-items: center; justify-content: space-between; gap: 20px; }
.compat-item { display: flex; align-items: center; gap: 10px; font-size: 14px; color: rgba(255,255,255,0.78); }
.compat-dot { width: 8px; height: 8px; border-radius: 50%; background: #5AD8A6; }

/* 3: the panel */
.slide3-body { position: relative; z-index: 2; width: 1260px; display: grid; grid-template-columns: 540px 1fr; gap: 54px; align-items: start; height: 620px; }
.s3-callouts { display: flex; flex-direction: column; gap: 22px; padding-top: 44px; }
.callout-card { border-radius: 20px; padding: 20px 24px; background: rgba(255,255,255,0.048); border: 1px solid rgba(255,255,255,0.10); display: flex; align-items: flex-start; gap: 16px; }
.callout-icon { width: 42px; height: 42px; border-radius: 12px; background: rgba(10,132,255,0.16); border: 1px solid rgba(10,132,255,0.32); color: #5AC8FA; display: flex; align-items: center; justify-content: center; flex-shrink: 0; }
.callout-icon.green { background: rgba(90,216,166,0.14); border-color: rgba(90,216,166,0.30); color: #5AD8A6; }
.callout-icon.amber { background: rgba(255,159,10,0.14); border-color: rgba(255,159,10,0.30); color: #FFB340; }
.callout-title { font-size: 18px; font-weight: 650; color: #FFFFFF; margin-bottom: 6px; }
.callout-desc { font-size: 14.5px; line-height: 1.5; color: rgba(255,255,255,0.62); }
.s3-desktop-stage {
  position: relative; height: 620px; border-radius: 24px; overflow: hidden; border: 1px solid rgba(255,255,255,0.14);
  background:
    radial-gradient(500px 360px at 20% 85%, rgba(16, 134, 152, 0.34), transparent 65%),
    radial-gradient(480px 360px at 82% 35%, rgba(28, 92, 224, 0.38), transparent 65%),
    linear-gradient(160deg, #0D1629 0%, #080E1B 100%);
  box-shadow: 0 32px 80px rgba(0,0,0,0.62); display: flex; flex-direction: column;
}
.s3-menubar { height: 36px; padding: 0 18px; background: rgba(14, 18, 28, 0.64); border-bottom: 1px solid rgba(255,255,255,0.08); display: flex; align-items: center; justify-content: flex-end; gap: 14px; font-size: 12.5px; color: rgba(255,255,255,0.88); }
.s3-panel-anchor { flex: 1; display: flex; justify-content: center; align-items: flex-start; padding-top: 8px; }
/* The panel's own tokens (Sources/NetIsland/ActivityPanel/PanelTokens.swift). */
.capsule-panel {
  width: 396px; border-radius: 20px; background: rgba(20, 23, 30, 0.90); backdrop-filter: blur(30px);
  border: 1px solid rgba(255,255,255,0.14); padding: 16px; box-shadow: 0 24px 56px rgba(0,0,0,0.65);
  display: flex; flex-direction: column; gap: 8px;
}
.cp-header { display: flex; align-items: flex-start; justify-content: space-between; }
.cp-down { display: flex; align-items: baseline; gap: 6px; }
.cp-down-arrow { color: #0A84FF; font-size: 20px; font-weight: 700; }
.cp-down-val { font-size: 32px; font-weight: 700; letter-spacing: -0.025em; line-height: 1; }
.cp-down-unit { font-size: 14px; font-weight: 600; color: rgba(255,255,255,0.55); }
.cp-up-col { display: flex; flex-direction: column; align-items: flex-end; gap: 2px; }
.cp-up { display: flex; align-items: baseline; gap: 5px; }
.cp-up-arrow { color: #5AD8A6; font-size: 13px; font-weight: 700; }
.cp-up-val { font-size: 17px; font-weight: 600; }
.cp-up-unit { font-size: 12px; color: rgba(255,255,255,0.55); }
.cp-peak { font-size: 11px; color: rgba(255,255,255,0.52); }
.cp-chips { display: flex; gap: 7px; }
.cp-chip { display: inline-flex; align-items: center; gap: 5px; padding: 4px 10px; border-radius: 999px; background: rgba(255,255,255,0.08); font-size: 11.5px; font-weight: 500; color: rgba(255,255,255,0.72); }
.cp-graph { border-radius: 11px; background: rgba(255,255,255,0.06); padding: 8px 10px; }
.cp-sec-title { font-size: 11.5px; font-weight: 500; color: rgba(255,255,255,0.52); margin-bottom: 5px; }
.cp-card { border-radius: 11px; background: rgba(255,255,255,0.06); overflow: hidden; }
.cp-iface-row { padding: 8px 11px; display: flex; align-items: center; justify-content: space-between; }
.cp-iface-row + .cp-iface-row { border-top: 1px solid rgba(255,255,255,0.08); }
.cp-iface-name { font-size: 12.5px; font-weight: 600; color: #FFFFFF; }
.cp-iface-ip { font-size: 11px; color: rgba(255,255,255,0.48); margin-top: 1px; }
.cp-iface-rates { text-align: right; font-size: 11.5px; line-height: 1.35; }
.cp-idle { font-size: 11.5px; color: rgba(255,255,255,0.45); }
.cp-session { display: flex; align-items: center; justify-content: space-between; font-size: 12px; color: rgba(255,255,255,0.65); padding: 0 2px; }
.cp-session strong { color: #FFFFFF; font-weight: 600; }
.cp-reset-btn { display: inline-flex; align-items: center; gap: 5px; padding: 4px 10px; border-radius: 999px; background: rgba(255,255,255,0.12); font-size: 11.5px; font-weight: 600; color: #FFFFFF; }
.cp-usage-grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 7px; }
.cp-tile { border-radius: 10px; background: rgba(255,255,255,0.06); padding: 8px 10px; }
.cp-tile-k { font-size: 10.5px; color: rgba(255,255,255,0.52); margin-bottom: 3px; }
.cp-tile-v { font-size: 14px; font-weight: 700; color: #FFFFFF; margin-bottom: 6px; }
.cp-tile-bar { height: 3.5px; border-radius: 999px; background: rgba(255,255,255,0.12); overflow: hidden; }
.cp-tile-fill { height: 100%; border-radius: 999px; background: #0A84FF; }
.cp-addr-row { padding: 6.5px 11px; display: flex; align-items: center; justify-content: space-between; font-size: 11.5px; }
.cp-addr-row + .cp-addr-row { border-top: 1px solid rgba(255,255,255,0.07); }
.cp-addr-left { display: flex; align-items: center; gap: 10px; }
.cp-addr-k { width: 34px; color: rgba(255,255,255,0.48); font-weight: 500; }
.cp-addr-v { color: rgba(255,255,255,0.92); font-weight: 500; }
.cp-copy-ic { color: rgba(255,255,255,0.42); display: inline-flex; }
.cp-footer { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; margin-top: 2px; }
.cp-foot-btn { height: 30px; border-radius: 999px; background: rgba(255,255,255,0.12); display: flex; align-items: center; justify-content: center; gap: 6px; font-size: 12px; font-weight: 600; color: rgba(255,255,255,0.92); }
`;

// SF Symbols, drawn: the captures cannot load the app's symbol catalogue.
const ICON = {
  apple: '<svg width="13" height="15" viewBox="0 0 14 17" fill="currentColor"><path d="M11.6 9.0c0-1.9 1.5-2.8 1.6-2.9-.9-1.3-2.2-1.4-2.7-1.5-1.1-.1-2.2.7-2.8.7-.6 0-1.5-.7-2.4-.7-1.3 0-2.4.7-3.1 1.9-1.3 2.3-.3 5.7.9 7.5.6.9 1.4 1.9 2.4 1.9.9 0 1.3-.6 2.5-.6 1.1 0 1.5.6 2.5.6 1 0 1.7-.9 2.3-1.8.7-1 1-2.1 1-2.1-.1 0-2.2-.8-2.2-3zM9.8 3.3c.5-.6.9-1.5.8-2.3-.8 0-1.7.5-2.2 1.1-.5.5-.9 1.4-.8 2.3.9.1 1.7-.4 2.2-1.1z"/></svg>',
  wifi: '<svg width="15" height="12" viewBox="0 0 16 12" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><path d="M1.5 4.2a9.5 9.5 0 0 1 13 0"/><path d="M4.2 6.9a5.8 5.8 0 0 1 7.6 0"/><circle cx="8" cy="10" r="1.1" fill="currentColor" stroke="none"/></svg>',
  wifiSmall: '<svg width="13" height="10" viewBox="0 0 16 12" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><path d="M1.5 4.2a9.5 9.5 0 0 1 13 0"/><path d="M4.2 6.9a5.8 5.8 0 0 1 7.6 0"/><circle cx="8" cy="10" r="1.1" fill="currentColor" stroke="none"/></svg>',
  globe: '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4"><circle cx="8" cy="8" r="6.2"/><ellipse cx="8" cy="8" rx="2.9" ry="6.2"/><line x1="2" y1="8" x2="14" y2="8"/></svg>',
  battery: '<svg width="22" height="12" viewBox="0 0 24 12" fill="none"><rect x="1" y="1.5" width="19" height="9" rx="2.2" stroke="currentColor" stroke-width="1.3" opacity="0.85"/><rect x="3" y="3.5" width="13.5" height="5" rx="1" fill="currentColor"/><path d="M21.5 4.2v3.6" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" opacity="0.7"/></svg>',
  controlCenter: '<svg width="15" height="13" viewBox="0 0 16 14" fill="none" stroke="currentColor" stroke-width="1.3"><rect x="1" y="1" width="14" height="5" rx="2.5"/><circle cx="4" cy="3.5" r="1.5" fill="currentColor"/><rect x="1" y="8" width="14" height="5" rx="2.5"/><circle cx="12" cy="10.5" r="1.5" fill="currentColor"/></svg>',
  copy: '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><rect x="5.5" y="5.5" width="8" height="8" rx="1.6"/><path d="M10.5 5.5V3.9A1.4 1.4 0 0 0 9.1 2.5H3.9A1.4 1.4 0 0 0 2.5 3.9v5.2a1.4 1.4 0 0 0 1.4 1.4h1.6"/></svg>',
  gear: '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4"><circle cx="8" cy="8" r="2.4"/><path d="M8 1.8v1.6M8 12.6v1.6M1.8 8h1.6M12.6 8h1.6M3.6 3.6l1.1 1.1M11.3 11.3l1.1 1.1M12.4 3.6l-1.1 1.1M4.7 11.3l-1.1 1.1" stroke-linecap="round"/></svg>',
  power: '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"><path d="M8 2.4v5.2"/><path d="M4.6 4.4a5.2 5.2 0 1 0 6.8 0"/></svg>',
  reset: '<svg width="11" height="11" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M3 8a5 5 0 1 0 1.4-3.5L2.5 6.4"/><path d="M2.5 3v3.4h3.4"/></svg>',
  warning: '<svg width="14" height="14" viewBox="0 0 16 16" fill="currentColor"><path d="M7.14 2.2a1 1 0 0 1 1.72 0l5.6 9.6A1 1 0 0 1 13.6 13.3H2.4a1 1 0 0 1-.86-1.5l5.6-9.6ZM8 5.6a.8.8 0 0 0-.8.8v2.7a.8.8 0 1 0 1.6 0V6.4A.8.8 0 0 0 8 5.6Zm0 6.2a.95.95 0 1 0 0-1.9.95.95 0 0 0 0 1.9Z"/></svg>',
  checkmark: '<svg width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M3.2 8.4l3.2 3.2 6.4-6.8"/></svg>',
  pulse: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polyline points="22 12 18 12 15 20 9 4 6 12 2 12"/></svg>',
  servers: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="6" rx="2"/><rect x="3" y="14" width="18" height="6" rx="2"/><circle cx="7" cy="7" r="1" fill="currentColor"/><circle cx="7" cy="17" r="1" fill="currentColor"/></svg>',
  shield: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="M9 12l2 2 4-4"/></svg>',
  music: '<svg width="14" height="14" viewBox="0 0 16 16" fill="#FF375F"><circle cx="8" cy="8" r="5" opacity="0.25"/><path d="M6.5 5.2l4.8 2.8-4.8 2.8V5.2z"/></svg>',
  levels: '<svg width="16" height="10" viewBox="0 0 18 10" fill="#FF375F"><rect x="1" y="3" width="2" height="4" rx="1"/><rect x="5" y="1" width="2" height="8" rx="1"/><rect x="9" y="2" width="2" height="6" rx="1"/><rect x="13" y="4" width="2" height="3" rx="1"/></svg>',
};

const WALLPAPER = `
<svg class="wallpaper-waves" viewBox="0 0 1236 636" preserveAspectRatio="none" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="w1" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#1E62E8" stop-opacity="0.34"/>
      <stop offset="55%" stop-color="#12A4B4" stop-opacity="0.18"/>
      <stop offset="100%" stop-color="#0B1325" stop-opacity="0"/>
    </linearGradient>
    <linearGradient id="w2" x1="1" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="#4A38D4" stop-opacity="0.28"/>
      <stop offset="60%" stop-color="#0A84FF" stop-opacity="0.15"/>
      <stop offset="100%" stop-color="#091020" stop-opacity="0"/>
    </linearGradient>
  </defs>
  <path d="M-40,460 C190,320 380,510 640,370 C900,230 1060,380 1280,280 L1280,680 L-40,680 Z" fill="url(#w1)"/>
  <path d="M-40,560 C230,430 500,570 790,430 C980,335 1110,390 1280,350 L1280,680 L-40,680 Z" fill="url(#w2)"/>
</svg>`;

// The minute's curve, download in the accent and upload in green (PanelHues).
const graphLarge = (now) => `
<svg viewBox="0 0 580 76" width="100%" height="76" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="dlFill" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="#0A84FF" stop-opacity="0.34"/>
      <stop offset="100%" stop-color="#0A84FF" stop-opacity="0.0"/>
    </linearGradient>
  </defs>
  <line x1="0" y1="19" x2="580" y2="19" stroke="rgba(255,255,255,0.08)" stroke-width="1"/>
  <line x1="0" y1="42" x2="580" y2="42" stroke="rgba(255,255,255,0.08)" stroke-width="1"/>
  <line x1="0" y1="65" x2="580" y2="65" stroke="rgba(255,255,255,0.08)" stroke-width="1"/>
  <path d="M0,48 C34,42 52,26 88,24 C124,22 146,35 182,38 C218,41 244,18 282,14 C320,10 344,29 382,25 C420,21 446,12 482,16 C518,20 546,32 566,26 L566,76 L0,76 Z" fill="url(#dlFill)"/>
  <path d="M0,48 C34,42 52,26 88,24 C124,22 146,35 182,38 C218,41 244,18 282,14 C320,10 344,29 382,25 C420,21 446,12 482,16 C518,20 546,32 566,26" fill="none" stroke="#0A84FF" stroke-width="2.6" stroke-linecap="round"/>
  <path d="M0,66 C48,65 86,62 134,63 C182,64 226,57 278,59 C330,61 372,56 424,58 C476,60 526,58 580,59" fill="none" stroke="#5AD8A6" stroke-width="2.0" stroke-linecap="round"/>
  <circle cx="566" cy="26" r="7.5" fill="#0A84FF" opacity="0.22"/>
  <circle cx="566" cy="26" r="3.6" fill="#0A84FF"/>
  <text x="580" y="74" text-anchor="end" font-size="10" font-weight="600" fill="rgba(255,255,255,0.45)" font-family="-apple-system,BlinkMacSystemFont,sans-serif">${now}</text>
</svg>`;

const GRAPH_PANEL = `
<svg viewBox="0 0 344 48" width="100%" height="48" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="pDl" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="#0A84FF" stop-opacity="0.32"/>
      <stop offset="100%" stop-color="#0A84FF" stop-opacity="0.0"/>
    </linearGradient>
  </defs>
  <line x1="0" y1="16" x2="344" y2="16" stroke="rgba(255,255,255,0.08)" stroke-width="1"/>
  <line x1="0" y1="34" x2="344" y2="34" stroke="rgba(255,255,255,0.08)" stroke-width="1"/>
  <path d="M0,31 C28,24 44,14 72,16 C100,18 118,28 148,26 C178,24 198,9 226,11 C254,13 276,22 302,16 C322,12 332,14 344,13 L344,48 L0,48 Z" fill="url(#pDl)"/>
  <path d="M0,31 C28,24 44,14 72,16 C100,18 118,28 148,26 C178,24 198,9 226,11 C254,13 276,22 302,16 C322,12 332,14 344,13" fill="none" stroke="#0A84FF" stroke-width="2.1" stroke-linecap="round"/>
  <path d="M0,41 C40,40 82,38 124,39 C166,40 212,36 256,38 C296,39 322,37 344,38" fill="none" stroke="#5AD8A6" stroke-width="1.6" stroke-linecap="round"/>
</svg>`;

// The words of the captures. Network names, speeds, regions and addresses
// are examples; the addresses are RFC 5737 / 3849 documentation ones.
const COPY = {
  'zh-Hans': {
    mb_app: '访达', mb_items: ['文件', '编辑', '显示', '前往', '窗口'], mb_time: '周二 09:41',
    s1_eyebrow: 'MACBOOK 灵动岛 · 原生实时活动',
    s1_h1: '原生融入 MacBook 灵动岛',
    s1_sub: '专为 macOS 实时活动打造 · 摄像头两侧等宽常显网速，轻点展开 60 秒趋势曲线',
    s1_tag_compact: '紧凑态 · 贴顶居中不挤图标',
    s1_tag_expanded: '展开态 · 实时 60 秒曲线与路由状态',
    s1_dl_cap: '下载', s1_ul_cap: '上传', s1_peak: '峰值 19.4 MB/s', axis_now: '现在',
    s1_route_left: '直连 · 无重复计数', s1_route_badge: 'Wi-Fi · 5 GHz',
    s1_min_cap: '多活动共享 · 自动缩为极简胶囊',
    s1_f1: '固定等宽数字，不闪不跳', s1_f2: '无需辅助功能与录屏权限', s1_f3: '系统级融合，没有悬浮窗',
    s2_eyebrow: '即时胶囊提醒 · 全系 MAC 适配',
    s2_h1: '网络状态变化，灵动岛即时提醒',
    s2_sub: 'VPN 掉线、切换计费热点或网络恢复时轻声告知 · 无论是否有灵动岛均原生支持',
    s2_top_title: '配备灵动岛的 MacBook Pro · 原生胶囊提醒', s2_top_tag: '实时活动提醒',
    s2_n1_word: 'VPN 已断开', s2_n1_t: 'VPN 掉线预警', s2_n1_d: '隧道断开瞬间在灵动岛弹出橙色提醒，避免误走直连',
    s2_n2_word: '5G 热点', s2_n2_t: '计费热点识别', s2_n2_d: '切至个人热点立即标注，大文件下载前心里有数',
    s2_n3_word: '已恢复', s2_n3_t: '断网重连确认', s2_n3_d: '网络恢复第一时间安静提示，数秒后自动回归网速',
    s2_bot_title: '其他 Mac 机型与外接显示器 · 系统菜单栏实时活动', s2_bot_tag: '同样原生支持',
    s2_c1: '自动适配菜单栏胶囊，无需额外配置', s2_c2: '全天候系统级自动续期，常驻不掉线', s2_c3: '支持自动单位、固定单位与 Mbps 切换',
    s3_eyebrow: '一键展开面板 · 隐私纯净沙盒',
    s3_h1: '点开胶囊，看全完整网络状态',
    s3_sub: '60 秒曲线、多接口速率、周期流量账本与一键拷贝 IP · 零账号、零遥测',
    s3_c1_t: '60 秒双色趋势与分钟峰值', s3_c1_d: '上下行曲线同屏对照，视频会议卡顿或下载掉速，一眼分清瓶颈。',
    s3_c2_t: '多接口分列与账单周期用量', s3_c2_d: 'Wi-Fi、以太网与 VPN 隧道独立呈现、总量智能去重；支持自定义每月重置日。',
    s3_c3_t: '一键拷贝地址 · 100% 本地隐私', s3_c3_d: 'IPv4、IPv6 与公网 IP 轻点即复制。App Store 纯净沙盒版，数据绝不离开你的 Mac。',
    p_peak: '峰值 19.4 MB/s', p_ifaces: '接口', p_idle: '闲置', p_session: '本次', p_reset: '清零', p_usage: '用量',
    p_today: '今日', p_week: '本周', p_month: '本月', p_addrs: '地址', p_pub: '公网', p_settings: '设置…', p_quit: '退出 NetIsland',
  },
  'en-US': {
    mb_app: 'Finder', mb_items: ['File', 'Edit', 'View', 'Go', 'Window'], mb_time: 'Tue 9:41 AM',
    s1_eyebrow: 'MACBOOK DYNAMIC ISLAND · LIVE ACTIVITIES',
    s1_h1: 'Native to the MacBook Dynamic Island',
    s1_sub: 'Built with macOS Live Activities. Calm speeds beside the camera—tap to expand 60-second trends.',
    s1_tag_compact: 'Compact · Centered beside the camera',
    s1_tag_expanded: 'Expanded · 60-second graph & live totals',
    s1_dl_cap: 'Download', s1_ul_cap: 'Upload', s1_peak: 'Peak 19.4 MB/s', axis_now: 'Now',
    s1_route_left: 'Direct · VPN-aware totals', s1_route_badge: 'Wi-Fi · 5 GHz',
    s1_min_cap: 'Minimal · Shares space gracefully',
    s1_f1: 'Fixed-width tabular digits, zero jitter', s1_f2: 'No Accessibility or Screen Recording needed', s1_f3: 'System-level, with no floating window',
    s2_eyebrow: 'SMART NOTICES · EVERY MAC SUPPORTED',
    s2_h1: 'Instant Network Notices. Every Mac.',
    s2_sub: 'Catch dropped VPNs, metered hotspots, and recoveries at a glance—in the Dynamic Island or menu bar.',
    s2_top_title: 'MacBook Pro with Dynamic Island · Instant Capsule Notices', s2_top_tag: 'Live Activity Alerts',
    s2_n1_word: 'VPN Dropped', s2_n1_t: 'VPN Disconnect Alert', s2_n1_d: 'An instant amber notice appears the moment your tunnel drops.',
    s2_n2_word: '5G Hotspot', s2_n2_t: 'Metered Hotspot Flag', s2_n2_d: 'Spots personal hotspots right away before large downloads burn data.',
    s2_n3_word: 'Recovered', s2_n3_t: 'Back-Online Confirmation', s2_n3_d: 'Quietly confirms reconnection, then returns to live speeds.',
    s2_bot_title: 'Other Macs & External Displays · Native Menu Bar Live Activity', s2_bot_tag: 'Seamlessly Adaptive',
    s2_c1: 'Renders as a native menu bar capsule with zero setup', s2_c2: 'All-day background renewal with minimal energy impact', s2_c3: 'Switch between Auto, Fixed units, or Mbps anytime',
    s3_eyebrow: 'ONE-CLICK PANEL · PRIVATE & SANDBOXED',
    s3_h1: 'One Click for the Full Picture',
    s3_sub: '60-second trends, per-interface speeds, usage history, and click-to-copy IPs—zero telemetry.',
    s3_c1_t: '60-Second Dual Graph & Peak', s3_c1_d: 'Compare download and upload trends side by side to spot throttling or upload saturation immediately.',
    s3_c2_t: 'Interfaces & Billing-Cycle Usage', s3_c2_d: 'Wi-Fi, Ethernet, and VPN tunnels listed clearly without double counting, plus custom monthly reset dates.',
    s3_c3_t: 'Click-to-Copy IPs · Built for Privacy', s3_c3_d: 'Copy IPv4, IPv6, or public IP in one click. Fully sandboxed App Store edition—no accounts, no tracking.',
    p_peak: 'Peak 19.4 MB/s', p_ifaces: 'Interfaces', p_idle: 'Idle', p_session: 'This session', p_reset: 'Reset', p_usage: 'Usage',
    p_today: 'Today', p_week: 'This Week', p_month: 'This Month', p_addrs: 'Addresses', p_pub: 'Public', p_settings: 'Settings…', p_quit: 'Quit NetIsland',
  },
};

// The menu bar's two ends: the Apple menu and the app's menus, and whatever
// sits at the right (the system's icons, a Live Activity, the clock).
const menuBarLeft = (c) => `<div class="mb-left">${ICON.apple}<span class="mb-app">${c.mb_app}</span>${c.mb_items.map(i => `<span class="mb-item">${i}</span>`).join('')}</div>`;
const systemIcons = (time) => `<div class="mb-icons">${ICON.wifi}${ICON.battery}${ICON.controlCenter}</div><span class="tnum">${time}</span>`;
const menuBar = (c, right) => `<div class="macos-menubar">${menuBarLeft(c)}<div class="mb-right">${right}</div></div>`;
const liveCapsule = (small = '') => `
  <div class="mb-live-capsule tnum"${small ? ' style="height:24px;font-size:11.5px;padding:0 10px;gap:8px;"' : ''}>
    <span><span class="di-arrow-down"${small ? ' style="font-size:10.5px;"' : ''}>↓</span> 18.6<span class="di-unit-short"${small ? ' style="font-size:10.5px;"' : ''}>M</span></span>
    <span class="mb-live-sep"></span>
    <span><span class="di-arrow-up"${small ? ' style="font-size:10.5px;"' : ''}>↑</span> 3.1<span class="di-unit-short"${small ? ' style="font-size:10.5px;"' : ''}>K</span></span>
  </div>`;
const header = (c, n) => `
  <div class="header">
    <div class="eyebrow"><span class="eyebrow-dot"></span>${c[`s${n}_eyebrow`]}</div>
    <h1 class="h1">${c[`s${n}_h1`]}</h1>
    <p class="sub">${c[`s${n}_sub`]}</p>
  </div>`;

const island = (c) => `
<div class="canvas">
  ${header(c, 1)}
  <div class="macbook-stage">
    <div class="macbook-bezel"><div class="macbook-screen">
      ${WALLPAPER}
      ${menuBar(c, systemIcons(c.mb_time))}
      <div class="di-compact tnum">
        <div class="di-slot left"><span class="di-arrow-down">↓</span><span>18.6</span><span class="di-unit-short">M</span></div>
        <div class="camera-lens"></div>
        <div class="di-slot right"><span class="di-arrow-up">↑</span><span>3.1</span><span class="di-unit-short">K</span></div>
      </div>
      <div class="stage-tag" style="top: 60px; left: 40px;"><span class="stage-tag-dot"></span><span>${c.s1_tag_compact}</span></div>
      <div class="di-minimal-card">
        <div class="di-minimal-row">
          <div class="di-minimal-other">${ICON.music}<div class="camera-lens" style="width:12px;height:12px;"></div>${ICON.levels}</div>
          <div class="di-minimal-pill tnum"><span style="color:#0A84FF;font-size:11px;">↓</span><span>19</span><span style="font-size:11px;color:rgba(255,255,255,0.55)">M</span></div>
        </div>
        <div class="di-minimal-caption">${c.s1_min_cap}</div>
      </div>
      <div class="di-expanded-wrap">
        <div class="di-expanded-label"><span class="stage-tag-dot" style="background:#5AD8A6;"></span><span>${c.s1_tag_expanded}</span></div>
        <div class="di-expanded">
          <div class="di-exp-top">
            <div class="di-exp-cluster">
              <div class="di-exp-speed tnum"><span style="color:#0A84FF;font-size:22px;font-weight:700;">↓</span><span class="di-exp-val">18.6</span><span class="di-exp-unit">MB/s</span></div>
              <span class="di-exp-cap">${c.s1_dl_cap}</span>
            </div>
            <div class="di-exp-camera"><div class="camera-lens" style="width:15px;height:15px;"></div></div>
            <div class="di-exp-center"><div class="bearer-pill">${ICON.wifiSmall}<span>Example-WiFi</span></div></div>
            <div class="di-exp-cluster right">
              <div class="di-exp-speed tnum"><span style="color:#5AD8A6;font-size:18px;font-weight:700;">↑</span><span class="di-exp-val up">3.1</span><span class="di-exp-unit">KB/s</span></div>
              <span class="di-exp-cap">${c.s1_ul_cap}</span>
            </div>
          </div>
          <div class="di-exp-inset">
            <div class="graph-box">${graphLarge(c.axis_now)}</div>
            <div class="di-exp-meta tnum"><span>${c.s1_peak}</span><strong>↓ 2.4 GB &nbsp; ↑ 860 MB</strong></div>
            <div class="di-exp-route">
              <span>${c.s1_route_left}</span>
              <div class="route-pills"><span class="route-badge">${c.s1_route_badge}</span><span style="color:rgba(255,255,255,0.52)">Springfield · US</span></div>
            </div>
          </div>
        </div>
      </div>
    </div></div>
  </div>
  <div class="slide1-footer">
    <span class="f-check"><span class="f-check-icon">✓</span>${c.s1_f1}</span>
    <span class="f-check"><span class="f-check-icon">✓</span>${c.s1_f2}</span>
    <span class="f-check"><span class="f-check-icon">✓</span>${c.s1_f3}</span>
  </div>
</div>`;

const noticeCard = (c, n, sym, cls) => `
  <div class="notice-card">
    <div class="notice-menubar-mock"><div class="di-notice-pill"><span class="notice-sym ${cls}">${sym}</span><div class="camera-lens"></div><span class="notice-word ${cls}">${c[`s2_n${n}_word`]}</span></div></div>
    <div class="notice-title">${c[`s2_n${n}_t`]}</div>
    <div class="notice-desc">${c[`s2_n${n}_d`]}</div>
  </div>`;

const notices = (c) => `
<div class="canvas">
  ${header(c, 2)}
  <div class="slide2-body">
    <div class="s2-panel">
      <div class="s2-section-head"><div class="s2-label">${c.s2_top_title}</div><span class="s2-tag">${c.s2_top_tag}</span></div>
      <div class="notices-grid">${noticeCard(c, 1, ICON.warning, 'warn')}${noticeCard(c, 2, ICON.warning, 'warn')}${noticeCard(c, 3, ICON.checkmark, 'ok')}</div>
    </div>
    <div class="s2-panel" style="padding-bottom: 24px;">
      <div class="s2-section-head" style="margin-bottom: 18px;"><div class="s2-label">${c.s2_bot_title}</div><span class="s2-tag green">${c.s2_bot_tag}</span></div>
      <div class="menubar-demo-frame">
        <div class="menubar-live-strip">${menuBarLeft(c)}<div class="mb-right">${liveCapsule()}${systemIcons(c.mb_time)}</div></div>
        <div class="s2-compat-foot">
          <div class="compat-item"><span class="compat-dot"></span><span>${c.s2_c1}</span></div>
          <div class="compat-item"><span class="compat-dot"></span><span>${c.s2_c2}</span></div>
          <div class="compat-item"><span class="compat-dot"></span><span>${c.s2_c3}</span></div>
        </div>
      </div>
    </div>
  </div>
</div>`;

const callout = (icon, cls, title, text) => `
  <div class="callout-card"><div class="callout-icon ${cls}">${icon}</div><div><div class="callout-title">${title}</div><div class="callout-desc">${text}</div></div></div>`;

const panel = (c) => `
<div class="canvas">
  <div class="header" style="margin-bottom: 26px;">
    <div class="eyebrow"><span class="eyebrow-dot"></span>${c.s3_eyebrow}</div>
    <h1 class="h1">${c.s3_h1}</h1>
    <p class="sub">${c.s3_sub}</p>
  </div>
  <div class="slide3-body">
    <div class="s3-callouts">
      ${callout(ICON.pulse, '', c.s3_c1_t, c.s3_c1_d)}
      ${callout(ICON.servers, 'amber', c.s3_c2_t, c.s3_c2_d)}
      ${callout(ICON.shield, 'green', c.s3_c3_t, c.s3_c3_d)}
    </div>
    <div class="s3-desktop-stage">
      <div class="s3-menubar">${liveCapsule('small')}${ICON.wifiSmall}${ICON.battery}<span class="tnum">${c.mb_time}</span></div>
      <div class="s3-panel-anchor">
        <div class="capsule-panel">
          <div class="cp-header tnum">
            <div class="cp-down"><span class="cp-down-arrow">↓</span><span class="cp-down-val">18.6</span><span class="cp-down-unit">MB/s</span></div>
            <div class="cp-up-col"><div class="cp-up"><span class="cp-up-arrow">↑</span><span class="cp-up-val">3.1</span><span class="cp-up-unit">KB/s</span></div><div class="cp-peak">${c.p_peak}</div></div>
          </div>
          <div class="cp-chips">
            <span class="cp-chip">${ICON.wifiSmall}<span>Wi-Fi · Example-WiFi</span></span>
            <span class="cp-chip">${ICON.globe}<span>Springfield · US</span></span>
          </div>
          <div class="cp-graph">${GRAPH_PANEL}</div>
          <div>
            <div class="cp-sec-title">${c.p_ifaces}</div>
            <div class="cp-card">
              <div class="cp-iface-row">
                <div><div class="cp-iface-name">en0 · Wi-Fi</div><div class="cp-iface-ip tnum">192.0.2.10</div></div>
                <div class="cp-iface-rates tnum"><div><span style="color:#0A84FF;">↓</span> <strong>18.6</strong> <span style="color:rgba(255,255,255,0.5)">MB/s</span></div><div><span style="color:#5AD8A6;">↑</span> <strong>3.1</strong> <span style="color:rgba(255,255,255,0.5)">KB/s</span></div></div>
              </div>
              <div class="cp-iface-row">
                <div><div class="cp-iface-name">utun5 · VPN</div><div class="cp-iface-ip tnum">2001:db8:34:5678::1</div></div>
                <div class="cp-idle">${c.p_idle}</div>
              </div>
            </div>
          </div>
          <div class="cp-session tnum"><span>${c.p_session} &nbsp;↓ <strong>2.4 GB</strong> &nbsp;↑ <strong>860 MB</strong></span><span class="cp-reset-btn">${ICON.reset}<span>${c.p_reset}</span></span></div>
          <div>
            <div class="cp-sec-title">${c.p_usage}</div>
            <div class="cp-usage-grid tnum">
              <div class="cp-tile"><div class="cp-tile-k">${c.p_today}</div><div class="cp-tile-v">1.8 GB</div><div class="cp-tile-bar"><div class="cp-tile-fill" style="width:32%"></div></div></div>
              <div class="cp-tile"><div class="cp-tile-k">${c.p_week}</div><div class="cp-tile-v">9.6 GB</div><div class="cp-tile-bar"><div class="cp-tile-fill" style="width:54%"></div></div></div>
              <div class="cp-tile"><div class="cp-tile-k">${c.p_month}</div><div class="cp-tile-v">32.4 GB</div><div class="cp-tile-bar"><div class="cp-tile-fill" style="width:76%"></div></div></div>
            </div>
          </div>
          <div>
            <div class="cp-sec-title">${c.p_addrs}</div>
            <div class="cp-card tnum">
              <div class="cp-addr-row"><div class="cp-addr-left"><span class="cp-addr-k">IPv4</span><span class="cp-addr-v">192.0.2.10</span></div><span class="cp-copy-ic">${ICON.copy}</span></div>
              <div class="cp-addr-row"><div class="cp-addr-left"><span class="cp-addr-k">IPv6</span><span class="cp-addr-v">2001:db8:34:5678::1</span></div><span class="cp-copy-ic">${ICON.copy}</span></div>
              <div class="cp-addr-row"><div class="cp-addr-left"><span class="cp-addr-k">${c.p_pub}</span><span class="cp-addr-v">203.0.113.9</span></div><span class="cp-copy-ic">${ICON.copy}</span></div>
            </div>
          </div>
          <div class="cp-footer"><div class="cp-foot-btn">${ICON.gear}<span>${c.p_settings}</span></div><div class="cp-foot-btn">${ICON.power}<span>${c.p_quit}</span></div></div>
        </div>
      </div>
    </div>
  </div>
</div>`;

const SLIDE = { '1-island': island, '2-notices': notices, '3-panel': panel };
const page = (locale, name) => `<!DOCTYPE html>
<html lang="${locale === 'zh-Hans' ? 'zh-CN' : 'en'}"><head><meta charset="utf-8"><style>${CSS}</style></head>
<body>${SLIDE[name](COPY[locale])}</body></html>`;

// --- render -----------------------------------------------------------------------
/** A baseline JPEG's SOFn marker holds its size; App Store Connect refuses anything but a few. */
function jpegSize(buf) {
  for (let i = 2; i < buf.length;) {
    if (buf[i] !== 0xFF) break;
    const marker = buf[i + 1];
    if (marker >= 0xC0 && marker <= 0xCF && marker !== 0xC4 && marker !== 0xC8 && marker !== 0xCC) return [buf.readUInt16BE(i + 7), buf.readUInt16BE(i + 5)];
    i += 2 + buf.readUInt16BE(i + 2);
  }
  throw new Error('not a JPEG');
}

await send('Page.enable');
await send('Emulation.setDeviceMetricsOverride', { width: WIDTH, height: HEIGHT, deviceScaleFactor: SCALE, mobile: false });
const { frameTree } = await send('Page.getFrameTree');
for (const locale of LOCALES) {
  const dir = join(OUT, locale);
  mkdirSync(dir, { recursive: true });
  for (const name of SLIDES) {
    await send('Page.setDocumentContent', { frameId: frameTree.frame.id, html: page(locale, name) });
    // Two frames after the fonts: the system fonts are local, but layout follows them.
    await send('Runtime.evaluate', { expression: 'document.fonts.ready.then(() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r))))', awaitPromise: true });
    const { data } = await send('Page.captureScreenshot', { format: 'jpeg', quality: 95 });
    const jpeg = Buffer.from(data, 'base64');
    const [w, h] = jpegSize(jpeg);
    if (w !== WIDTH * SCALE || h !== HEIGHT * SCALE) throw new Error(`${locale}/${name}.jpg is ${w}x${h}, not ${WIDTH * SCALE}x${HEIGHT * SCALE}`);
    writeFileSync(join(dir, `${name}.jpg`), jpeg);
    console.log(`${dir}/${name}.jpg  ${w}x${h}`);
  }
}
ws.close();
chrome.kill();
