#!/usr/bin/env node
// Static design and copy checks for the NetIsland site. No dependencies.
//
// FAIL = countable, with no exceptions that matter -> exit 1 (CI gate).
// WARN = needs judgement -> printed, exit 0.
//
// Sources of the rules: the humanizer, humanizer-zh, stop-slop and
// anti-ui-slop skills (installed locally via skills-lock.json). Conflicts
// are resolved at the top of each rule below. The English and Chinese
// banned-word lists are inlined from MIT-licensed skills:
//   humanizer (MIT, Copyright (c) 2025 Siqi Chen), stop-slop, humanizer-zh.
// The unlicensed skills (shuorenhua, design-taste-frontend,
// frontend-ui-engineering) are used as review procedures or through their
// own scripts only; no text is copied from them here.
//
// Usage:
//   node tools/check-site.js           run all checks
//   node tools/check-site.js --export  write the four copy corpora to a
//                                      temp dir and print the paths
//   node tools/check-site.js --skills  additionally run the skills' own
//                                      scripts (copy-lint, count-finish)
//                                      against the exports; advisory only

const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const { execFileSync } = require('child_process');

const root = path.join(__dirname, '..');
const site = path.join(root, 'site');
const args = process.argv.slice(2);
const wantExport = args.includes('--export');
const wantSkills = args.includes('--skills');

// --- load the site -----------------------------------------------------------
const html = fs.readFileSync(path.join(site, 'index.html'), 'utf8');
const css = fs.readFileSync(path.join(site, 'style.css'), 'utf8');

// i18n.js defines EN/ZH inside an IIFE; evaluate it twice with a hook that
// captures them via a patched Function is fragile, so parse the object
// literals directly instead. The file format is stable and lint-checked
// by node --check in CI.
function parseDicts() {
  const src = fs.readFileSync(path.join(site, 'i18n.js'), 'utf8');
  function grab(name) {
    const start = src.indexOf(`var ${name} = {`);
    if (start < 0) throw new Error(`cannot find ${name} in i18n.js`);
    let i = src.indexOf('{', start), depth = 0, inStr = null;
    for (; i < src.length; i++) {
      const c = src[i];
      if (inStr) {
        if (c === '\\') i++;
        else if (c === inStr) inStr = null;
        continue;
      }
      if (c === '\'' || c === '"' || c === '`') inStr = c;
      else if (c === '{') depth++;
      else if (c === '}') { depth--; if (depth === 0) break; }
    }
    const body = src.slice(src.indexOf('{', start), i + 1);
    return vm.runInNewContext(`(${body})`);
  }
  return { EN: grab('EN'), ZH: grab('ZH') };
}

const { EN, ZH } = parseDicts();

// --- helpers -----------------------------------------------------------------
const stripTags = s => s.replace(/<[^>]+>/g, ' ');
const norm = s => stripTags(s).replace(/&#63743;/g, ' ').replace(/\s+/g, ' ').trim();
const stripMarkdown = s => s
  .replace(/```[\s\S]*?```/g, ' ')
  .replace(/`[^`]*`/g, ' ')
  .replace(/!\[[^\]]*\]\([^)]*\)/g, ' ');
const enCorpus = () => Object.entries(EN).filter(([k]) => !k.startsWith('alt.')).map(([, v]) => norm(v)).join('\n');
const zhCorpus = () => Object.entries(ZH).filter(([k]) => !k.startsWith('alt.')).map(([, v]) => stripTags(v).replace(/\s+/g, ' ').trim()).join('\n');
const readmeEn = () => fs.readFileSync(path.join(root, 'README.md'), 'utf8');
const readmeZh = () => fs.readFileSync(path.join(root, 'README.zh-CN.md'), 'utf8');

let failed = 0, warned = 0;
const fail = (name, detail) => { console.log(`FAIL ${name}${detail ? ' — ' + detail : ''}`); failed++; };
const warn = (name, detail) => { console.log(`WARN ${name}${detail ? ' — ' + detail : ''}`); warned++; };
const pass = name => console.log(`PASS ${name}`);
const check = (name, cond, detail) => cond ? pass(name) : fail(name, detail);

// --- 1. i18n alignment -------------------------------------------------------
const i18nSrc = fs.readFileSync(path.join(site, 'i18n.js'), 'utf8');
const pageKeys = [...html.matchAll(/data-i18n(?:-alt)?="([^"]+)"/g)].map(m => m[1]);
const srcKeys = [...html.matchAll(/data-i18n-src="([^"]+)"/g)].map(m => m[1]);
const enKeys = new Set([...Object.keys(EN), 'meta.title', 'meta.description']);
const zhKeys = new Set([...Object.keys(ZH), 'meta.title', 'meta.description']);
check('every page string has an English entry', pageKeys.every(k => enKeys.has(k)),
  pageKeys.filter(k => !enKeys.has(k)).join(', '));
check('every page string has a Chinese entry', pageKeys.every(k => zhKeys.has(k)),
  pageKeys.filter(k => !zhKeys.has(k)).join(', '));
const usedKeys = new Set([...pageKeys, 'meta.title', 'meta.description']);
const unused = [...enKeys].filter(k => !usedKeys.has(k));
check('no unused dictionary keys', unused.length === 0, unused.join(', '));

// Swap-able illustration sources: declared per language and present on disk.
{
  const grabTable = name => {
    const start = i18nSrc.indexOf(`${name} = {`);
    if (start < 0) return null;
    let i = i18nSrc.indexOf('{', start), depth = 0, inStr = null;
    for (; i < i18nSrc.length; i++) {
      const c = i18nSrc[i];
      if (inStr) { if (c === '\\') i++; else if (c === inStr) inStr = null; continue; }
      if (c === '\'' || c === '"' || c === '`') inStr = c;
      else if (c === '{') depth++;
      else if (c === '}') { depth--; if (depth === 0) break; }
    }
    return vm.runInNewContext(`(${i18nSrc.slice(i18nSrc.indexOf('{', start), i + 1)})`);
  };
  const SRC = grabTable('SRC');
  const enSrc = SRC && SRC.en, zhSrc = SRC && SRC.zh;
  const declared = srcKeys.length === 0
    || (!!enSrc && !!zhSrc && srcKeys.every(k => k in enSrc) && srcKeys.every(k => k in zhSrc));
  check('illustration swap table covers every data-i18n-src', declared,
    `page keys: ${srcKeys.join(', ')}`);
  const missing = [];
  if (enSrc) for (const k of srcKeys) if (!fs.existsSync(path.join(site, enSrc[k]))) missing.push(enSrc[k]);
  if (zhSrc) for (const k of srcKeys) if (!fs.existsSync(path.join(site, zhSrc[k]))) missing.push(zhSrc[k]);
  check('swapped illustration files exist', missing.length === 0, missing.join(', '));
}

// --- 2. English is the default ----------------------------------------------
check('HTML defaults to lang="en"', /<html lang="en">/.test(html));
check('script starts in English', /var lang = 'en'/.test(i18nSrc));
check('language is opt-in, not inferred from the browser',
  i18nSrc.includes("localStorage.getItem('ni-lang')") && !i18nSrc.includes('navigator.language'));
check('language toggle and script are wired in', /id="lang-toggle"/.test(html) && i18nSrc.includes("getElementById('lang-toggle')"));
check('page loads i18n.js before app.js',
  /<script src="i18n\.js" defer><\/script>\s*<script src="app\.js" defer><\/script>/.test(html));
// The page has one dictionary. A second one in app.js went stale while
// every check here passed, because the checks only read i18n.js.
const appSrc = fs.readFileSync(path.join(site, 'app.js'), 'utf8');
check('app.js has no page dictionary of its own', !/el\.innerHTML\s*=\s*ZH\[/.test(appSrc));

// Default HTML text must match the English dictionary exactly.
function defaultText(key) {
  const open = new RegExp(`<\\w+[^>]*data-i18n="${key}"[^>]*>`);
  const m = html.match(open);
  if (!m) return null;
  const tag = m[0].match(/^<(\w+)/)[1];
  let depth = 1, i = m.index + m[0].length;
  const re = new RegExp(`<(/?)${tag}\\b[^>]*?(/?)>`, 'g');
  re.lastIndex = i;
  for (let t; (t = re.exec(html));) {
    if (t[2] === '/') continue;          // self-closing
    depth += t[1] === '' ? 1 : -1;
    if (depth === 0) return html.slice(i, t.index);
  }
  return null;
}
function defaultAlt(key) {
  const m = html.match(new RegExp(`<img[^>]*data-i18n-alt="${key}"[^>]*>`));
  if (!m) return null;
  const a = m[0].match(/\salt="([^"]*)"/);
  return a ? a[1] : null;
}
{
  const drift = [];
  for (const key of pageKeys) {
    if (!EN[key]) continue;
    const got = key.startsWith('alt.') ? defaultAlt(key) : defaultText(key);
    if (got === null || norm(got) !== norm(EN[key])) drift.push(key);
  }
  check('default HTML text matches the English dictionary', drift.length === 0, drift.join(', '));
}

// No Chinese in the default HTML except the language toggle.
const htmlNoToggle = html.replace(/<button\b[^>]*id="lang-toggle"[\s\S]*?<\/button>/, '');
const hanHits = [...htmlNoToggle.matchAll(/\p{Script=Han}+/gu)].map(m => m[0]);
check('no Chinese hard-coded in the default HTML', hanHits.length === 0, hanHits.join(' ').slice(0, 80));

// --- 3. copy rules (four corpora) -------------------------------------------
// Em dash: zero, in both languages (humanizer §8, stop-slop; stricter than
// copy-lint's budget of 2 on purpose).
const corpora = {
  'site EN dict': enCorpus(),
  'site ZH dict': zhCorpus(),
  'README.md': stripMarkdown(readmeEn()),
  'README.zh-CN.md': stripMarkdown(readmeZh()),
};
{
  const emHits = Object.entries(corpora).filter(([, t]) => t.includes('—') || t.includes('－'));
  check('no em dashes in any corpus', emHits.length === 0,
    emHits.map(([n]) => n).join(', '));
}

// English banned vocabulary. Inlined from humanizer §12/§13/§16 (MIT) and
// stop-slop; word-bounded, case-insensitive. Numbered-rule verdicts:
// prose only, code and URLs already stripped.
const EN_BANNED = [
  'delve', 'tapestry', 'testament', 'realm', 'embark', 'beacon', 'multifaceted',
  'paradigm', 'myriad', 'plethora', 'meticulous', 'intricate', 'interplay',
  'garner', 'boasts', 'elevate', 'unlock', 'unleash', 'empower', 'harness',
  'supercharge', 'turbocharge', 'seamless', 'effortless', 'cutting-edge',
  'revolutionary', 'transformative', 'holistic', 'next-level', 'next-generation',
  'world-class', 'best-in-class', 'game-changer', 'game-changing',
  'state-of-the-art', 'bespoke', 'synergy', 'leverage', 'reimagine', 'robust',
  'nestled', 'unparalleled', 'unrivalled', 'crucial', 'pivotal', 'showcase',
  'furthermore', 'moreover', 'additionally',
];
{
  const hits = [];
  for (const w of EN_BANNED) {
    const re = new RegExp(`\\b${w.replace(/-/g, '[- ]')}\\b`, 'i');
    for (const [n, t] of Object.entries(corpora)) if (re.test(t)) hits.push(`${n}: ${w}`);
  }
  check('no banned English vocabulary', hits.length === 0, hits.join(', '));
}

// Virtue words: qualities the product cannot verify about itself
// (humanizer §12/§16, copy-lint copy-virtue; verdict: zero, literal uses
// such as "a quiet room" do not occur here).
const EN_VIRTUE = ['honest', 'calm', 'quiet', 'simply', 'thoughtful', 'careful', 'intentional', 'steady', 'dependable'];
{
  const hits = [];
  for (const w of EN_VIRTUE) {
    const re = new RegExp(`\\b${w}\\w*\\b`, 'i');
    for (const [n, t] of Object.entries(corpora)) if (re.test(t)) hits.push(`${n}: ${w}`);
  }
  check('no unverifiable virtue words (EN)', hits.length === 0, hits.join(', '));
}

// Chinese packaging words (humanizer-zh, shuorenhua; MIT-sourced lists only,
// plus patterns observed in review). Substring match; CJK needs no boundaries.
const ZH_BANNED = ['赋能', '至关重要', '深入探讨', '值得注意的是', '总而言之', '彰显', '标志着新时代',
  '完美融合', '极致', '革命性', '颠覆', '前所未有', '静默', '自动安静', '无需妥协'];
{
  const hits = [];
  for (const w of ZH_BANNED) {
    for (const [n, t] of Object.entries(corpora)) if (t.includes(w)) hits.push(`${n}: ${w}`);
  }
  check('no banned Chinese vocabulary', hits.length === 0, hits.join(', '));
}

// Exclamation marks in prose (stop-slop; the `![` and `!==` false positives
// are already stripped with markdown images and code).
{
  const hits = Object.entries(corpora).filter(([, t]) => t.includes('!'));
  check('no exclamation marks in prose', hits.length === 0, hits.map(([n]) => n).join(', '));
}

// Bold-only pseudo-headings in the READMEs (humanizer §19; verdict: zero —
// real headings use ####).
{
  const hits = [];
  for (const [n, raw] of [['README.md', readmeEn()], ['README.zh-CN.md', readmeZh()]]) {
    const lines = raw.split('\n').filter(l => /^\*\*[^*]+\*\*$/.test(l.trim()));
    if (lines.length) hits.push(`${n}: ${lines.length}`);
  }
  check('no bold-only pseudo-headings', hits.length === 0, hits.join(', '));
}

// WARN-level: needs judgement.
{
  const triadRe = /\b[\w-]+, [\w-]+,? and [\w-]+/g;
  const counts = Object.entries(corpora).map(([n, t]) => [n, (t.match(triadRe) || []).length]);
  const total = counts.reduce((a, [, c]) => a + c, 0);
  if (total > 12) warn('many three-item lists', counts.map(([n, c]) => `${n}=${c}`).join(', '));
  else console.log(`INFO three-item lists: ${total} (factual lists are fine; adjacent ones are not)`);
  const frames = Object.entries(corpora).map(([n, t]) => [n, (t.match(/, not | rather than | instead of /gi) || []).length]);
  const over = frames.filter(([, c]) => c > 2);
  if (over.length) warn('contrast frames over budget (per corpus)', over.map(([n, c]) => `${n}=${c} of 2`).join(', '));
  else console.log(`INFO contrast frames: ${frames.map(([n, c]) => `${n}=${c}`).join(', ')} (budget 2 each)`);
  const longSentences = Object.entries(corpora).map(([n, t]) => [n, t.split(/(?<=[.。；;!?！？])\s*/).filter(s => s.trim().split(/\s+/).length > 45).length]);
  const long = longSentences.filter(([, c]) => c > 0);
  if (long.length) warn('sentences over 45 words', long.map(([n, c]) => `${n}=${c}`).join(', '));
}

// --- 4. CSS rules ------------------------------------------------------------
// Tokens only: every colour literal lives in :root (two blocks). The mock
// palette is declared once because the drawn screen is dark in both schemes.
{
  const stripped = css
    .replace(/:root\s*\{[\s\S]*?\n\}/g, ' ')
    .replace(/@media \(prefers-color-scheme: light\)\s*\{\s*:root\s*\{[\s\S]*?\n\}\s*\n\}/g, ' ');
  const raw = stripped.match(/#[0-9a-fA-F]{3,8}\b|\brgba?\(|\bhsl\(|transparent|currentcolor/gi) || [];
  const bad = raw.filter(m => !/^(transparent|currentcolor)$/i.test(m));
  check('no raw colour values outside :root', bad.length === 0, `${bad.length} literal(s)`);
}
// Accent stays one hue family (the dark and light values are two shades of
// one accent, not two accents).
{
  const accents = [...css.matchAll(/--accent:\s*(#[0-9a-fA-F]{6})/g)].map(m => m[1]);
  const hue = hex => {
    const n = parseInt(hex.slice(1), 16);
    const r = (n >> 16) & 255, g = (n >> 8) & 255, b = n & 255;
    const max = Math.max(r, g, b), min = Math.min(r, g, b);
    if (max === min) return 0;
    let h = 60 * (([r, g, b].indexOf(max) === 0 ? (g - b) / (max - min) : [r, g, b].indexOf(max) === 1 ? (b - r) / (max - min) + 2 : (r - g) / (max - min) + 4));
    return Math.round(((h + 360) % 360) / 15) * 15;
  };
  const families = new Set(accents.map(hue));
  check('one accent hue family', families.size <= 1, [...families].join(', '));
}
// Radii come from the token scale only.
{
  const bad = [...css.matchAll(/border-radius:\s*([^;]+);/g)]
    .map(m => m[1].trim())
    .filter(v => !v.startsWith('var(--radius-'));
  check('corner radii stay on the token scale', bad.length === 0, bad.join(', '));
}
// Gradients: only the drawn desktop wallpaper.
{
  const allowed = new Set(['.screen']);
  const bad = [];
  for (const m of css.matchAll(/([^{}]+)\{[^{}]*\}/g)) {
    if (m[0].includes('gradient(') && !allowed.has(m[1].trim())) bad.push(m[1].trim());
  }
  check('gradients only in the wallpaper', bad.length === 0, bad.join(', '));
}
// Glass: the sticky header is the one deliberate surface.
check('at most one glass surface', (css.match(/backdrop-filter/g) || []).length <= 1);
// No three-equal-column text grid (anti-ui-slop; the feature list is a
// definition list, the shot grid is two columns).
check('no three-equal-column text grid', !css.includes('repeat(3, 1fr)'));
// Focus and motion.
check('focus-visible ring exists', css.includes(':focus-visible'));
check('no outline suppression', !/outline:\s*(none|0)/.test(css));
check('reduced-motion block exists', css.includes('prefers-reduced-motion'));

// --- 5. HTML structure and a11y ---------------------------------------------
{
  const seq = [...html.matchAll(/<h([1-6])[\s>]/g)].map(m => +m[1]);
  const h1 = seq.filter(l => l === 1).length;
  check('exactly one h1', h1 === 1, String(h1));
  let jump = false;
  for (let i = 1; i < seq.length; i++) if (seq[i] > seq[i - 1] + 1) jump = true;
  check('no heading level jumps', !jump, seq.join('>'));
}
{
  const imgs = [...html.matchAll(/<img\b[^>]*>/g)];
  const noAlt = imgs.filter(m => !/\salt=/.test(m[0]));
  check('every image has alt text', noAlt.length === 0, `${noAlt.length} missing`);
}
check('skip link exists', /class="skip-link"/.test(html));
{
  const m = html.match(/<button\b[^>]*id="lang-toggle"[^>]*aria-label="([^"]*)"[^>]*>([^<]*)</);
  check('toggle accessible name includes its visible label', !!m && m[1].includes(m[2].trim()), m && `${m[1]} vs ${m[2]}`);
}

// --- 6. README consistency ---------------------------------------------------
check('README.md links to the Chinese README', readmeEn().includes('README.zh-CN.md'));
check('README opens in English', !/\p{Script=Han}/u.test(readmeEn().split('\n').slice(0, 4).join('\n')));
{
  const ok = /NetIsland\.zip|\.zip/.test(EN['p8_download'] || '')
    && readmeEn().includes('.zip')
    && readmeZh().includes('.zip');
  check('README and site both document .zip releases', ok);
}

// --- 7. export / skills cross-check ------------------------------------------
function writeExports() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'netisland-copy-'));
  const put = (name, text) => fs.writeFileSync(path.join(dir, name), text);
  put('en.txt', enCorpus());
  put('zh.txt', zhCorpus());
  put('readme-en.txt', stripMarkdown(readmeEn()));
  put('readme-zh.txt', stripMarkdown(readmeZh()));
  return dir;
}
if (wantExport) console.log('exports: ' + writeExports());

if (wantSkills) {
  const skillsDir = path.join(root, '.agents', 'skills');
  if (!fs.existsSync(skillsDir)) {
    console.log('SKILLS not installed locally; skipped');
  } else {
    const dir = writeExports();
    const files = ['en.txt', 'zh.txt', 'readme-en.txt', 'readme-zh.txt'].map(f => path.join(dir, f));
    console.log('--- copy-lint (advisory) ---');
    try {
      execFileSync('node',
        [path.join(skillsDir, 'design-taste-frontend', 'scripts', 'copy-lint.mjs'), site, ...files, '--kind', 'software'],
        { stdio: 'inherit' });
    } catch (e) { console.log('copy-lint exited non-zero (advisory)'); }
    console.log('--- count-finish (advisory) ---');
    try {
      execFileSync('node',
        [path.join(skillsDir, 'anti-ui-slop', 'scripts', 'count-finish.mjs'),
         '--radius', '6,12,20,999', path.join(site, 'style.css'), path.join(site, 'index.html')],
        { stdio: 'inherit' });
    } catch (e) { console.log('count-finish exited non-zero (advisory)'); }
  }
}

console.log(failed ? `\n${failed} failed, ${warned} warned` : `\nall checks passed${warned ? ` (${warned} warned)` : ''}`);
process.exit(failed ? 1 : 0);
