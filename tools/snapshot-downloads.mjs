#!/usr/bin/env node
// Snapshots GitHub Releases asset download_count values into a daily CSV.
// GitHub only exposes cumulative counters ("downloads ever"), so trends come
// from writing the counters down once a day. No user data is involved: these
// are public repository counters from the GitHub REST API.

import fs from 'node:fs';
import path from 'node:path';

function argValue(flag, fallback) {
  const i = process.argv.indexOf(flag);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
}

const repo = argValue('--repo', process.env.GITHUB_REPOSITORY || 'ohwald/NetIsland');
const outPath = argValue('--out', 'stats/downloads.csv');
const date = argValue('--date', new Date().toISOString().slice(0, 10));
const token = process.env.GITHUB_TOKEN || process.env.GH_TOKEN || '';

if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) {
  console.error(`Invalid --date "${date}" (expected YYYY-MM-DD)`);
  process.exit(1);
}

function csvCell(value) {
  const s = String(value);
  return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

async function listReleases() {
  const headers = {
    Accept: 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'netisland-release-stats',
  };
  if (token) headers.Authorization = `Bearer ${token}`;

  const releases = [];
  let url = `https://api.github.com/repos/${repo}/releases?per_page=100`;
  while (url) {
    const res = await fetch(url, { headers });
    if (!res.ok) {
      throw new Error(`GitHub API ${res.status} ${res.statusText} for ${url}`);
    }
    const batch = await res.json();
    releases.push(...batch);
    const link = res.headers.get('link') || '';
    const next = link.split(',').find((p) => p.includes('rel="next"'));
    url = next ? next.match(/<([^>]+)>/)?.[1] || null : null;
  }
  return releases;
}

const header = 'date,tag,asset,download_count';
const releases = await listReleases();

let kept = [];
if (fs.existsSync(outPath)) {
  const lines = fs.readFileSync(outPath, 'utf8').split('\n').filter((l) => l.trim() !== '');
  kept = lines.filter((line, i) => {
    if (i === 0 && line === header) return false;
    // Date is the first CSV column and never quoted.
    return !line.startsWith(`${date},`);
  });
}

const added = [];
for (const release of releases) {
  for (const asset of release.assets || []) {
    added.push([date, release.tag_name, asset.name, asset.download_count].map(csvCell).join(','));
  }
}

const output = [header, ...kept, ...added].join('\n') + '\n';
fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, output);
console.log(`Snapshot ${date}: recorded ${added.length} assets from ${releases.length} releases in ${repo} -> ${outPath}`);
