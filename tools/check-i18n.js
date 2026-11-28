#!/usr/bin/env node
// Exercises site/i18n.js with a minimal DOM mock. No browser, no deps.
// Usage: node tools/check-i18n.js
const fs = require('fs');
const vm = require('vm');
const path = require('path');
const root = path.join(__dirname, '..', 'site');
const code = fs.readFileSync(path.join(root, 'i18n.js'), 'utf8');
const html = fs.readFileSync(path.join(root, 'index.html'), 'utf8');

function makeEnv(saved) {
  const els = [];
  for (const m of html.matchAll(/data-i18n(?:-alt)?="([^"]+)"/g)) {
    els.push({
      key: m[1],
      alt: m[0].includes('data-i18n-alt'),
      innerHTML: '',
      attrs: {},
      setAttribute(k, v) { this.attrs[k] = v; },
      getAttribute() { return this.key; },
    });
  }
  const btn = {
    textContent: '',
    attrs: {},
    setAttribute(k, v) { this.attrs[k] = v; },
    addEventListener(_ev, fn) { this.click = fn; },
  };
  const meta = { setAttribute(k, v) { this[k] = v; } };
  const document = {
    documentElement: { lang: 'en' },
    title: '',
    querySelector: () => meta,
    querySelectorAll: sel => sel.includes('data-i18n-alt') ? els.filter(e => e.alt) : els.filter(e => !e.alt),
    getElementById: () => btn,
  };
  const store = {};
  const localStorage = {
    getItem: k => (k in store ? store[k] : saved),
    setItem: (k, v) => { store[k] = v; },
  };
  vm.runInNewContext(code, { document, localStorage });
  return { document, btn, els, meta, store };
}

function text(env, key) {
  const e = env.els.find(x => x.key === key);
  return e ? e.innerHTML : null;
}

let failed = 0;
function assert(name, cond, extra) {
  console.log(`${cond ? 'PASS' : 'FAIL'} ${name}${cond ? '' : ' — ' + extra}`);
  if (!cond) failed++;
}

// Default is English, with no saved preference.
const a = makeEnv(null);
assert('defaults to en', a.document.documentElement.lang === 'en', a.document.documentElement.lang);
assert('English nav label', text(a, 'nav.features') === 'Features', text(a, 'nav.features'));
assert('English title', /network speed in the notch/.test(a.document.title), a.document.title);
assert('toggle offers Chinese', a.btn.textContent === '中文', a.btn.textContent);

// One click switches to Chinese.
a.btn.click();
assert('switches to zh-CN', a.document.documentElement.lang === 'zh-CN', a.document.documentElement.lang);
assert('Chinese nav label', text(a, 'nav.features') === '功能', text(a, 'nav.features'));
assert('Chinese title', /刘海/.test(a.document.title), a.document.title);
assert('toggle offers English', a.btn.textContent === 'English', a.btn.textContent);
assert('alt text translated', a.els.find(e => e.key === 'alt.showcase1').attrs.alt.includes('灵动岛'));

// A second click returns to English.
a.btn.click();
assert('switches back to en', a.document.documentElement.lang === 'en', a.document.documentElement.lang);
assert('English nav label restored', text(a, 'nav.features') === 'Features', text(a, 'nav.features'));

// A saved preference is restored, but never inferred from the browser.
const b = makeEnv('zh');
assert('saved zh is restored', b.document.documentElement.lang === 'zh-CN', b.document.documentElement.lang);
assert('saved zh shows Chinese', text(b, 'hero.h1').includes('刘海'), text(b, 'hero.h1'));

console.log(failed ? `\n${failed} failed` : '\nall i18n checks passed');
process.exit(failed ? 1 : 0);
