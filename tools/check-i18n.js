#!/usr/bin/env node
// Exercises site/i18n.js with a minimal DOM mock. No browser, no deps.
// Asserts that every `data-i18n` / `data-i18n-alt` key in site/index.html is
// covered (non-empty) in BOTH the en and zh dictionaries, plus the `title`,
// `desc` and `toggle` entries.
// Usage: node tools/check-i18n.js
const fs = require('fs');
const vm = require('vm');
const path = require('path');
const root = path.join(__dirname, '..', 'site');
const code = fs.readFileSync(path.join(root, 'i18n.js'), 'utf8');
const html = fs.readFileSync(path.join(root, 'index.html'), 'utf8');

const textKeys = new Set();
const altKeys = new Set();
for (const m of html.matchAll(/data-i18n="([^"]+)"/g)) textKeys.add(m[1]);
for (const m of html.matchAll(/data-i18n-alt="([^"]+)"/g)) altKeys.add(m[1]);

function makeEnv(saved) {
  const els = [];
  for (const key of textKeys) {
    els.push({
      key, alt: false, innerHTML: '', _text: '',
      get textContent() { return this._text; },
      set textContent(v) { this._text = v; },
      attrs: {},
      setAttribute(k, v) { this.attrs[k] = v; },
      getAttribute() { return this.key; },
    });
  }
  for (const key of altKeys) {
    els.push({ key, alt: true, innerHTML: '', attrs: {}, setAttribute(k, v) { this.attrs[k] = v; }, getAttribute() { return this.key; } });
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
    querySelector: sel => (sel === '.skip-link' ? { textContent: '' } : meta),
    querySelectorAll: sel => sel.includes('data-i18n-alt') ? els.filter(e => e.alt) : els.filter(e => !e.alt),
    getElementById: () => btn,
  };
  const store = {};
  const localStorage = {
    getItem: k => (k in store ? store[k] : saved),
    setItem: (k, v) => { store[k] = v; },
  };
  vm.runInNewContext(code, { document, localStorage });
  return { document, btn, els, meta };
}

function value(env, key) {
  const e = env.els.find(x => x.key === key);
  if (!e) return null;
  return e.alt ? e.attrs.alt : (e._text || e.innerHTML);
}

let failed = 0;
function assert(name, cond, extra) {
  console.log(`${cond ? 'PASS' : 'FAIL'} ${name}${cond ? '' : ' — ' + (extra || '')}`);
  if (!cond) failed++;
}

// Default is English, with no saved preference.
const a = makeEnv(null);
assert('defaults to en', a.document.documentElement.lang === 'en', a.document.documentElement.lang);
assert('English nav label', value(a, 'nav_features') === 'Features', value(a, 'nav_features'));
assert('English title', /network speed in the macOS dynamic island/i.test(a.document.title), a.document.title);
assert('English meta description', /dynamic island/i.test(a.meta.content || ''), a.meta.content);
assert('toggle offers Chinese', a.btn.textContent === '中文', a.btn.textContent);
assert('skip link translated', /skip/i.test(value(a, 'skip') || ''), value(a, 'skip'));

// One click switches to Chinese.
a.btn.click();
assert('switches to zh-CN', a.document.documentElement.lang === 'zh-CN', a.document.documentElement.lang);
assert('Chinese nav label', value(a, 'nav_features') === '功能', value(a, 'nav_features'));
assert('Chinese title', /灵动岛|刘海/.test(a.document.title), a.document.title);
assert('Chinese meta description', /灵动岛|刘海/.test(a.meta.content || ''), a.meta.content);
assert('toggle offers English', a.btn.textContent === 'English', a.btn.textContent);

// A second click returns to English.
a.btn.click();
assert('switches back to en', a.document.documentElement.lang === 'en', a.document.documentElement.lang);
assert('English nav label restored', value(a, 'nav_features') === 'Features', value(a, 'nav_features'));

// A saved preference is restored, but never inferred from the browser.
const b = makeEnv('zh');
assert('saved zh is restored', b.document.documentElement.lang === 'zh-CN', b.document.documentElement.lang);
assert('saved zh shows Chinese hero', value(b, 'hero_line1') === '网络速度', value(b, 'hero_line1'));

// Completeness: every HTML key must resolve to non-empty copy in BOTH languages.
const en = makeEnv(null);
const zh = makeEnv('zh');
for (const dict of [['en', en], ['zh', zh]]) {
  const [lang, env] = dict;
  const missing = [];
  for (const key of textKeys) {
    const v = value(env, key);
    if (typeof v !== 'string' || v.length === 0) missing.push(key);
  }
  for (const key of altKeys) {
    const v = value(env, key);
    if (typeof v !== 'string' || v.length === 0) missing.push(key + ' (alt)');
  }
  assert(`all ${textKeys.size} data-i18n + ${altKeys.size} data-i18n-alt keys present in ${lang}`,
    missing.length === 0, `${missing.length} missing: ${missing.join(', ')}`);
}

// The extra entries required beyond the HTML keys.
assert('title/desc/toggle present in en', typeof en.document.title === 'string' && en.document.title.length > 0 && (en.meta.content || '').length > 0 && en.btn.textContent.length > 0);

console.log(failed ? `\n${failed} failed` : '\nall i18n checks passed');
process.exit(failed ? 1 : 0);
