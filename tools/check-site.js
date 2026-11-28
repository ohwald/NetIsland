#!/usr/bin/env node
// Static checks for the NetIsland site. No dependencies.
// Usage: node tools/check-site.js
//
// FAIL findings break the build. WARN findings are design debt: they are
// listed here so they can be worked down rather than rediscovered by eye.
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const site = path.join(root, 'site');
const html = fs.readFileSync(path.join(site, 'index.html'), 'utf8');
const css = fs.readFileSync(path.join(site, 'style.css'), 'utf8');
const js = fs.readFileSync(path.join(site, 'i18n.js'), 'utf8');
const readme = fs.readFileSync(path.join(root, 'README.md'), 'utf8');

const results = [];
const add = (level, name, detail) => results.push({ level, name, detail });
const ok = (name, detail) => add('PASS', name, detail || '');
const warn = (name, detail) => add('WARN', name, detail || '');
const fail = (name, detail) => add('FAIL', name, detail || '');

// --- 1. i18n coverage ----------------------------------------------------
const htmlKeys = new Set(
  [...html.matchAll(/data-i18n(?:-alt)?="([^"]+)"/g)].map(m => m[1])
);
const dictKeys = block =>
  new Set([...block.matchAll(/^\s*'([^']+)':/gm)].map(m => m[1]));
const enBlock = js.split('var EN = {')[1].split('var ZH = {')[0];
const zhBlock = js.split('var ZH = {')[1].split('var DICT')[0];
const en = dictKeys(enBlock);
const zh = dictKeys(zhBlock);
const missingEn = [...htmlKeys].filter(k => !en.has(k));
const missingZh = [...htmlKeys].filter(k => !zh.has(k));
missingEn.length ? fail('Every page string has an English entry', missingEn.join(', '))
                  : ok('Every page string has an English entry', `${htmlKeys.size} keys`);
missingZh.length ? fail('Every page string has a Chinese entry', missingZh.join(', '))
                  : ok('Every page string has a Chinese entry', `${htmlKeys.size} keys`);

const used = new Set([...htmlKeys, 'meta.title', 'meta.description']);
const orphanEn = [...en].filter(k => !used.has(k));
const orphanZh = [...zh].filter(k => !used.has(k));
orphanEn.concat(orphanZh).length
  ? warn('No unused dictionary keys', [...new Set(orphanEn.concat(orphanZh))].join(', '))
  : ok('No unused dictionary keys');

// --- 2. English is the default ------------------------------------------
/<html lang="en">/.test(html)
  ? ok('HTML defaults to lang="en"')
  : fail('HTML defaults to lang="en"');
/var lang = 'en'/.test(js)
  ? ok('Script starts in English')
  : fail('Script starts in English');
/localStorage\.getItem\('ni-lang'\)/.test(js) && !/navigator\.language|navigator\.languages/.test(js)
  ? ok('Language is opt-in, not inferred from the browser')
  : fail('Language is opt-in, not inferred from the browser');
/id="lang-toggle"/.test(html) && /i18n\.js/.test(html)
  ? ok('Language toggle and script are wired in')
  : fail('Language toggle and script are wired in');
/zh-CN/.test(html) === false
  ? ok('No Chinese hard-coded in the default HTML')
  : warn('No Chinese hard-coded in the default HTML', 'found zh-CN in HTML');

// --- 3. README language pair ---------------------------------------------
const hasZhReadme = fs.existsSync(path.join(root, 'README.zh-CN.md'));
/\[.*中文.*\]\(README\.zh-CN\.md\)/.test(readme) && hasZhReadme
  ? ok('README.md links to the Chinese README')
  : fail('README.md links to the Chinese README');
/^# NetIsland/m.test(readme) && !/[\u4e00-\u9fff]/.test(readme.split('\n').slice(1, 4).join('\n'))
  ? ok('README opens in English')
  : warn('README opens in English');

// --- 4. Copy tells (structural, not just a word blacklist) ----------------
const banned = [
  'seamless', 'unlock', 'supercharge', 'elevate your', 'harness the power',
  'delve', 'pivotal', 'tapestry', 'testament', 'game-changer',
  'in today’s fast-paced', 'in today\'s fast-paced',
  '值得注意的是', '综上所述', '不可或缺', '赋能', '一站式', '极致', '无缝'
];
const hits = banned.filter(w =>
  (html + js + readme).toLowerCase().includes(w.toLowerCase())
);
hits.length ? warn('No AI filler vocabulary', hits.join(', '))
            : ok('No AI filler vocabulary');

const triads = (js.match(/·[^']*·[^']*·/g) || []).length;
triads ? warn('No three-part marketing triads', `${triads} occurrences`)
       : ok('No three-part marketing triads');

// --- 5. UI slop count (mechanical, per anti-ui-slop) ----------------------
const accentHues = new Set(
  [...css.matchAll(/--accent:\s*(#[0-9a-fA-F]{3,8})/g)].map(m => m[1].toLowerCase())
);
accentHues.size <= 1
  ? ok('One accent colour', [...accentHues].join(', ') || 'none')
  : warn('One accent colour', `${accentHues.size}: ${[...accentHues].join(', ')}`);

const gradients = (css.match(/gradient\(/g) || []).length;
gradients === 0 ? ok('No decorative gradients')
                : warn('No decorative gradients', `${gradients} gradient declarations`);

/grid-template-columns:\s*repeat\(3,\s*1fr\)/.test(css)
  ? warn('No three-equal-column feature grid')
  : ok('No three-equal-column feature grid');

const radii = new Set(
  [...css.matchAll(/border-radius:\s*(\d+)px/g)].map(m => Number(m[1]))
);
const bigRadii = [...radii].filter(r => r >= 16);
bigRadii.length ? warn('Corner radii stay on a small scale', bigRadii.sort((a, b) => a - b).join(', ') + 'px')
                 : ok('Corner radii stay on a small scale');

/@media/.test(css) ? ok('Responsive breakpoints exist')
                   : fail('Responsive breakpoints exist');

// --- 6. Image alt coverage ------------------------------------------------
const imgs = [...html.matchAll(/<img\b[^>]*>/g)].map(m => m[0]);
const noAlt = imgs.filter(t => !/\balt=/.test(t));
noAlt.length ? fail('Every image has alt text', `${noAlt.length} missing`)
             : ok('Every image has alt text', `${imgs.length} images`);

// --- Report --------------------------------------------------------------
const counts = { PASS: 0, WARN: 0, FAIL: 0 };
for (const r of results) {
  counts[r.level]++;
  console.log(`[${r.level}] ${r.name}${r.detail ? ' — ' + r.detail : ''}`);
}
console.log(`\n${counts.PASS} passed, ${counts.WARN} warnings, ${counts.FAIL} failed`);
if (counts.FAIL) process.exit(1);
