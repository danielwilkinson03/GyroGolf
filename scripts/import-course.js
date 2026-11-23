#!/usr/bin/env node
// CLI wrapper around shared/importer.js.
//
//   node scripts/import-course.js --name "Old Course" --near 56.3433,-2.8030 --id st-andrews-old
//   node scripts/import-course.js --osm way/123456789 --id my-course
//
// Output: courses/<id>.json (or --out <file>).

import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { PNG } from 'pngjs';
import { importCourse } from '../shared/importer.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const UA = 'GyroGolf/0.2 (golf game course importer)';

export const nodeDeps = (log = console.log) => ({
  log,
  overpassUrl: process.env.OVERPASS_URL,
  tileUrl: process.env.TERRAIN_TILES,
  nominatimUrl: process.env.NOMINATIM_URL,
  async fetchText(url) {
    const res = await fetch(url, { headers: { 'user-agent': UA } });
    if (!res.ok) { const e = new Error(`HTTP ${res.status}`); e.status = res.status; throw e; }
    return res.text();
  },
  async fetchBytes(url) {
    const res = await fetch(url, { headers: { 'user-agent': UA } });
    if (!res.ok) { const e = new Error(`HTTP ${res.status} for ${url}`); e.status = res.status; throw e; }
    return new Uint8Array(await res.arrayBuffer());
  },
  async decodePng(bytes) {
    return PNG.sync.read(Buffer.from(bytes));
  },
  yield: () => new Promise((r) => setImmediate(r)),
});

function parseArgs(argv) {
  const out = {};
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const k = a.slice(2);
      out[k] = argv[i + 1] && !argv[i + 1].startsWith('--') ? argv[++i] : true;
    }
  }
  return out;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = parseArgs(process.argv);
  if (!args.id || (!args.osm && !args.near)) {
    console.log('Usage: import-course.js --id <slug> (--osm way/123 | --near lat,lon [--name "Course name"]) [--cell 3] [--stimp 10] [--out file]');
    process.exit(1);
  }
  try {
    const course = await importCourse(args, nodeDeps());
    const file = args.out ? path.resolve(String(args.out)) : path.join(__dirname, '..', 'courses', `${course.id}.json`);
    await fs.writeFile(file, JSON.stringify(course));
    console.log(`Wrote ${file}`);
  } catch (e) {
    console.error(e.message);
    process.exit(1);
  }
}
