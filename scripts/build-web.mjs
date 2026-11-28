#!/usr/bin/env node
// Bundles the web code for the Android apps:
//   build/web/tv/     -> TV app assets   (display + shared logic + bundled demo course)
//   build/web/phone/  -> phone app assets (controller + swing detector, and the game for hosting)
// The browser/Node-server version keeps using the unbundled ES modules in public/.

import * as esbuild from 'esbuild';
import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { courseMeta } from '../shared/course.js';

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const OUT = path.join(ROOT, 'build', 'web');

// Resolve the server-style absolute imports (/shared/…, /common/…) and swap in the Android platform layer.
const resolvePlugin = {
  name: 'gyrogolf-resolve',
  setup(build) {
    build.onResolve({ filter: /^\/(shared|common)\// }, (args) => {
      const [, dir, rest] = args.path.match(/^\/(shared|common)\/(.*)$/);
      return { path: path.join(ROOT, dir === 'shared' ? 'shared' : 'public/common', rest) };
    });
    build.onResolve({ filter: /^\.\/platform\.js$/ }, (args) => ({ path: path.join(args.resolveDir, 'platform-android.js') }));
  },
};

async function bundle(entry, outfile) {
  await esbuild.build({
    entryPoints: [path.join(ROOT, entry)],
    outfile,
    bundle: true,
    format: 'iife',
    target: ['chrome80'],
    minify: true,
    sourcemap: false,
    legalComments: 'none',
    plugins: [resolvePlugin],
    logLevel: 'warning',
  });
}

async function page(srcDir, outDir, bundleName) {
  await fs.mkdir(outDir, { recursive: true });
  let html = await fs.readFile(path.join(ROOT, srcDir, 'index.html'), 'utf8');
  html = html.replace(/\s*<script type="importmap">[\s\S]*?<\/script>/, '');
  html = html.replace(/<script type="module" src="\.\/[\w-]+\.js"><\/script>/, `<script src="./${bundleName}"></script>`);
  await fs.writeFile(path.join(outDir, 'index.html'), html);
  await fs.copyFile(path.join(ROOT, srcDir, 'style.css'), path.join(outDir, 'style.css'));
}

// Usage: build-web.mjs [tv|phone|core]  (default: tv + phone)
//   core -> godot/core/ : the headless game core the phone-only Godot app runs (+ bundled courses)
const targets = process.argv[2] ? [process.argv[2]] : ['tv', 'phone'];
const tv = path.join(OUT, 'tv');
const phone = path.join(OUT, 'phone');

/** The game page + bundled courses: the TV app runs it, and so does a phone hosting the game. */
async function game(dir) {
  await page('public/display', path.join(dir, 'display'), 'display.js');
  await bundle('public/display/main.js', path.join(dir, 'display', 'display.js'));
  await fs.mkdir(path.join(dir, 'courses'), { recursive: true });
  const metas = [];
  for (const f of (await fs.readdir(path.join(ROOT, 'courses'))).filter((f) => f.endsWith('.json'))) {
    const data = JSON.parse(await fs.readFile(path.join(ROOT, 'courses', f), 'utf8'));
    await fs.writeFile(path.join(dir, 'courses', `${data.id}.json`), JSON.stringify(data));
    metas.push(courseMeta(data));
  }
  await fs.writeFile(path.join(dir, 'courses', 'index.json'), JSON.stringify(metas));
}

if (targets.includes('tv')) {
await fs.rm(tv, { recursive: true, force: true });
await game(tv);
}

if (targets.includes('phone')) {
await fs.rm(phone, { recursive: true, force: true });
await game(phone);
await page('public/controller', path.join(phone, 'controller'), 'controller.js');
await bundle('public/controller/controller.js', path.join(phone, 'controller', 'controller.js'));
}

if (targets.includes('core')) {
  const dir = path.join(ROOT, 'godot', 'core');
  await fs.rm(dir, { recursive: true, force: true });
  await fs.mkdir(dir, { recursive: true });
  let html = await fs.readFile(path.join(ROOT, 'public/core/index.html'), 'utf8');
  await fs.writeFile(path.join(dir, 'index.html'), html.replace('<script type="module" src="./android.js"></script>', '<script src="./core.js"></script>'));
  await bundle('public/core/android.js', path.join(dir, 'core.js'));
  await fs.mkdir(path.join(dir, 'courses'), { recursive: true });
  const metas = [];
  for (const f of (await fs.readdir(path.join(ROOT, 'courses'))).filter((f) => f.endsWith('.json'))) {
    const data = JSON.parse(await fs.readFile(path.join(ROOT, 'courses', f), 'utf8'));
    await fs.writeFile(path.join(dir, 'courses', `${data.id}.json`), JSON.stringify(data));
    metas.push(courseMeta(data));
  }
  await fs.writeFile(path.join(dir, 'courses', 'index.json'), JSON.stringify(metas));
}

for (const d of targets.filter((t) => t !== 'core').map((t) => path.join(OUT, t))) {
  const files = await fs.readdir(d, { recursive: true });
  console.log(`${path.relative(ROOT, d)}: ${files.filter((f) => f.includes('.')).join(', ')}`);
}
