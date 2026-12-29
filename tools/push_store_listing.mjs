#!/usr/bin/env node
// Pushes the store listing to App Store Connect: the copy in
// tools/store_listing.json, then the screenshots tools/make_store_shots.mjs
// rendered. Goes through tools/asc.mjs (the key on this Mac). Re-running
// puts the new screenshots first in each locale's desktop set and deletes
// the ones they replace.
//
//   node tools/push_store_listing.mjs [--dry-run] [--no-shots] [--shots <dir>]
//     --dry-run  check the copy, show the version and the sets it would write to
//     --no-shots  the copy only
//     --shots     where the screenshots are (default .release/store/shots)
//
// A version takes metadata while it is waiting for review; the pusher
// refuses any other state it cannot write to.

import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const listing = JSON.parse(readFileSync(join(root, 'tools/store_listing.json'), 'utf8'));
const args = process.argv.slice(2);
const option = (name) => args.includes(name) ? args[args.indexOf(name) + 1] : undefined;
const dryRun = args.includes('--dry-run');
const shotsDir = resolve(root, option('--shots') || '.release/store/shots');
const withShots = !args.includes('--no-shots') && !dryRun;

// App Store Connect's limits. Keywords are bytes: a Chinese character is three.
const CHARACTERS = { name: 30, subtitle: 30, promotionalText: 170, whatsNew: 4000, description: 4000 };
const KEYWORD_BYTES = 100;
const EDITABLE = ['PREPARE_FOR_SUBMISSION', 'WAITING_FOR_REVIEW', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'INVALID_BINARY'];

// --- the API, through tools/asc.mjs ---------------------------------------------
function asc(method, route, body) {
  const argv = [join(root, 'tools/asc.mjs'), method, route];
  if (body !== undefined) argv.push(JSON.stringify(body));
  let out;
  try {
    out = execFileSync(process.execPath, argv, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 16 << 20 });
  } catch (error) {
    process.stderr.write(error.stderr ?? ''); // what Apple said
    throw error;
  }
  return out.trim() === '' ? null : JSON.parse(out); // 204 No Content
}
const sleep = (ms) => new Promise(r => setTimeout(r, ms));
const quote = (s) => s === null || s === undefined ? '(none)' : JSON.stringify(s);

function checkCopy() {
  for (const [locale, l] of Object.entries(listing.locales)) {
    for (const [field, max] of Object.entries(CHARACTERS)) {
      const n = (field === 'description' ? l.description.join('\n') : l[field]).length;
      if (n > max) throw new Error(`${locale} ${field}: ${n} characters, the limit is ${max}`);
      console.log(`${locale.padEnd(7)} ${field.padEnd(16)} ${String(n).padStart(4)} / ${max}`);
    }
    const bytes = Buffer.byteLength(l.keywords, 'utf8');
    if (bytes > KEYWORD_BYTES) throw new Error(`${locale} keywords: ${bytes} bytes, the limit is ${KEYWORD_BYTES}`);
    console.log(`${locale.padEnd(7)} keywords         ${String(bytes).padStart(4)} / ${KEYWORD_BYTES} bytes`);
  }
}

function findVersion(app) {
  const versions = asc('GET', `/v1/apps/${app.id}/appStoreVersions`).data;
  const editable = versions.filter(v => EDITABLE.includes(v.attributes.appStoreState));
  if (editable.length === 0) {
    throw new Error(`no editable version: ${versions.map(v => `${v.attributes.versionString} is ${v.attributes.appStoreState}`).join(', ')}`);
  }
  editable.sort((a, b) => b.attributes.versionString.localeCompare(a.attributes.versionString, undefined, { numeric: true }));
  return editable[0];
}

function localization(collection, locale, parentType, parentId) {
  const found = collection.find(l => l.attributes.locale === locale);
  if (found) return found;
  return asc('POST', `/v1/${parentType}Localizations`, {
    data: { type: `${parentType}Localizations`, attributes: { locale }, relationships: { [parentType]: { data: { type: parentType, id: parentId } } } },
  }).data;
}

// Writes one field at a time so a refusal names the field, and keeps going:
// a version takes some fields while it waits for review and not others.
const refused = [];
function patch(type, id, attributes, current, dry) {
  for (const [field, value] of Object.entries(attributes)) {
    const before = current?.[field] ?? null;
    if (before === value) { console.log(`  ${field}: unchanged`); continue; }
    console.log(`  ${field}: ${quote(before)} -> ${quote(value)}`);
    if (dry) continue;
    try {
      asc('PATCH', `/v1/${type}/${id}`, { data: { type, id, attributes: { [field]: value } } });
    } catch (error) {
      const detail = error.stderr?.toString().match(/"detail":\s*"([^"]+)"/)?.[1];
      console.log(`  ${field}: refused${detail ? ` — ${detail}` : ''}`);
      refused.push(`${id} ${field}`);
    }
  }
}

function screenshotFiles(locale) {
  const dir = join(shotsDir, locale);
  if (!existsSync(dir)) return [];
  return readdirSync(dir).filter(f => f.endsWith('.jpg')).sort().map(file => ({ file, body: readFileSync(join(dir, file)) }));
}

function desktopSet(versionLocalizationId) {
  const sets = asc('GET', `/v1/appStoreVersionLocalizations/${versionLocalizationId}/appScreenshotSets`).data;
  const found = sets.find(s => s.attributes.screenshotDisplayType === 'APP_DESKTOP');
  if (found) return found;
  return asc('POST', '/v1/appScreenshotSets', {
    data: {
      type: 'appScreenshotSets',
      relationships: {
        appScreenshotSetType: { data: { type: 'appScreenshotSetTypes', id: 'APP_DESKTOP' } },
        appStoreVersionLocalization: { data: { type: 'appStoreVersionLocalizations', id: versionLocalizationId } },
      },
    },
  }).data;
}

// A chunk's headers come as an object (`requestHeaders`) or as name/value
// pairs (`headers`), depending on the API version.
function chunkHeaders(op) {
  const headers = op.requestHeaders ?? op.headers ?? [];
  return Array.isArray(headers) ? Object.fromEntries(headers.map(h => [h.name ?? h.key, h.value])) : headers;
}

async function upload(set, { file, body }) {
  // Reserve, upload the chunks, commit, wait: the order App Store Connect wants.
  const reserved = asc('POST', '/v1/appScreenshots', {
    data: { type: 'appScreenshots', attributes: { fileName: file, fileSize: body.length }, relationships: { appScreenshotSet: { data: { type: 'appScreenshotSets', id: set.id } } } },
  }).data;
  try {
    for (const op of reserved.attributes.uploadOperations) {
      const response = await fetch(op.url, { method: op.method, headers: chunkHeaders(op), body: body.subarray(op.offset, op.offset + op.length) });
      if (!response.ok) throw new Error(`${file}: chunk at ${op.offset} refused with ${response.status}`);
    }
    const checksum = createHash('md5').update(body).digest('base64');
    asc('PATCH', `/v1/appScreenshots/${reserved.id}`, { data: { type: 'appScreenshots', id: reserved.id, attributes: { uploaded: true, sourceFileChecksum: checksum } } });
    for (let i = 0; i < 40; i++) {
      const state = asc('GET', `/v1/appScreenshots/${reserved.id}`).data.attributes.assetDeliveryState.state;
      if (state === 'COMPLETE') return reserved.id;
      if (state === 'FAILED') throw new Error(`${file}: App Store Connect could not process it`);
      await sleep(3000);
    }
    throw new Error(`${file}: still processing after two minutes`);
  } catch (error) {
    // A reservation that did not finish would sit in the set as awaiting upload.
    try { asc('DELETE', `/v1/appScreenshots/${reserved.id}`); } catch {}
    throw error;
  }
}

async function screenshots(locale, versionLocalizationId) {
  const files = screenshotFiles(locale);
  if (files.length === 0) { console.log(`  no screenshots in ${join(shotsDir, locale)}; the set is left alone`); return; }
  const set = desktopSet(versionLocalizationId);
  const existing = asc('GET', `/v1/appScreenshotSets/${set.id}/appScreenshots`).data;
  console.log(`  desktop set ${set.id}: ${existing.length} screenshot(s) now, ${files.length} in ${join(shotsDir, locale)}`);
  const keep = [];
  for (const f of files) {
    // App Store Connect keeps the commit's checksum as hex; the same file is not uploaded twice.
    const checksum = createHash('md5').update(f.body).digest('hex');
    const same = existing.find(s => s.attributes.fileName === f.file && s.attributes.sourceFileChecksum === checksum && s.attributes.assetDeliveryState.state === 'COMPLETE');
    if (same) { keep.push({ type: 'appScreenshots', id: same.id }); console.log(`  ${f.file}: already in the set`); continue; }
    process.stdout.write(`  ${f.file} (${f.body.length} bytes) ... `);
    keep.push({ type: 'appScreenshots', id: await upload(set, f) });
    console.log('uploaded');
  }
  const fresh = asc('GET', `/v1/appScreenshotSets/${set.id}/appScreenshots`).data;
  const old = fresh.filter(s => !keep.some(k => k.id === s.id));
  // The set itself takes no update (only CREATE, DELETE, GET_INSTANCE); its
  // relationship does. The files go first, in their order, so a refusal to
  // delete an old one leaves it at the end.
  const order = [...keep, ...old.map(o => ({ type: 'appScreenshots', id: o.id }))];
  try {
    asc('PATCH', `/v1/appScreenshotSets/${set.id}/relationships/appScreenshots`, { data: order });
  } catch {
    console.log('  the set kept its order (the relationship takes no update either)');
  }
  for (const o of old) {
    try {
      asc('DELETE', `/v1/appScreenshots/${o.id}`);
      console.log(`  deleted ${o.attributes.fileName}`);
    } catch {
      console.log(`  could not delete ${o.attributes.fileName} (${o.id}); it is last in the set`);
    }
  }
}

async function main() {
  checkCopy();
  const app = asc('GET', `/v1/apps?filter[bundleId]=${listing.bundleId}`).data[0];
  if (!app) throw new Error(`no app with bundle id ${listing.bundleId}`);
  const version = findVersion(app);
  console.log(`\n${app.attributes.name} (${app.id}): version ${version.attributes.versionString} is ${version.attributes.appStoreState}${dryRun ? ' — dry run, nothing is written' : ''}`);
  const appInfo = asc('GET', `/v1/apps/${app.id}/appInfos`).data[0];
  for (const [locale, l] of Object.entries(listing.locales)) {
    console.log(`\n${locale}`);
    const versionLocalization = localization(asc('GET', `/v1/appStoreVersions/${version.id}/appStoreVersionLocalizations`).data, locale, 'appStoreVersion', version.id);
    patch('appStoreVersionLocalizations', versionLocalization.id, { description: l.description.join('\n'), keywords: l.keywords, promotionalText: l.promotionalText, whatsNew: l.whatsNew }, versionLocalization.attributes, dryRun);
    const appInfoLocalization = localization(asc('GET', `/v1/appInfos/${appInfo.id}/appInfoLocalizations`).data, locale, 'appInfo', appInfo.id);
    patch('appInfoLocalizations', appInfoLocalization.id, { name: l.name, subtitle: l.subtitle }, appInfoLocalization.attributes, dryRun);
    if (dryRun || !withShots) {
      const set = asc('GET', `/v1/appStoreVersionLocalizations/${versionLocalization.id}/appScreenshotSets`).data.find(s => s.attributes.screenshotDisplayType === 'APP_DESKTOP');
      const now = set ? asc('GET', `/v1/appScreenshotSets/${set.id}/appScreenshots`).data.map(s => s.attributes.fileName) : [];
      console.log(`  screenshots: ${screenshotFiles(locale).map(f => f.file).join(', ') || '(none)'} -> ${join(shotsDir, locale)} (now: ${now.join(', ') || 'none'})${dryRun ? '' : ', not pushed (--no-shots)'}`);
    } else {
      await screenshots(locale, versionLocalization.id);
    }
  }
  if (refused.length > 0) throw new Error(`${refused.length} field(s) refused by App Store Connect: ${refused.join(', ')}`);
  if (!dryRun) console.log('\nDone. The product page shows the new copy and screenshots once App Store Connect has processed them.');
}

try {
  await main();
} catch (error) {
  console.error(`\n${error.message}`);
  process.exit(1);
}
