// Opens the built web version in a browser the way a new player would and plays the first hole by itself.
// Usage: node tools/web/check.mjs <out-dir> [chromium|webkit] [seconds]. Needs Playwright. Look at the pictures.
// It pretends to be an iPhone: the first shot is a real recorded swing, sent as the browser's own motion events.
// The little server sends no special headers, like GitHub Pages, so this also proves the service worker supplies them.
import { createRequire } from 'node:module';
import { createServer } from 'node:http';
import { createReadStream, mkdirSync, readFileSync, statSync } from 'node:fs';
import { extname, join, normalize } from 'node:path';

const require = createRequire(import.meta.url);
const playwright = require('playwright');
const [out = 'build/web-check', name = 'chromium', limit = '240'] = process.argv.slice(2);
const root = new URL('../../build/web/', import.meta.url).pathname;
mkdirSync(out, { recursive: true });

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.json': 'application/json', '.png': 'image/png' };
const server = createServer((ask, answer) => {
	const path = normalize(decodeURIComponent(new URL(ask.url, 'http://x').pathname));
	const file = join(root, path === '/' ? 'index.html' : path);
	try {
		answer.writeHead(200, { 'Content-Type': TYPES[extname(file)] || 'application/octet-stream', 'Content-Length': statSync(file).size });
		createReadStream(file).pipe(answer);
	} catch {
		answer.writeHead(404).end();
	}
}).listen(0, '127.0.0.1');
await new Promise((done) => server.once('listening', done));

// Smaller than a phone, because these machines draw on the processor.
const FLAT = { width: 640, height: 296 };
const started = Date.now();
const seconds = () => ((Date.now() - started) / 1000).toFixed(1);
const args = name === 'chromium' ? ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] : [];
const browser = await playwright[name].launch({ args });
const page = await browser.newPage({ viewport: { ...FLAT }, deviceScaleFactor: 1, hasTouch: true });
await page.addInitScript(() => {
	Object.defineProperty(Navigator.prototype, 'standalone', { value: true, configurable: true });
	DeviceMotionEvent.requestPermission = async () => 'granted';
	window.sendMotion = (t, x, y, z) => {
		const e = new Event('devicemotion');
		Object.defineProperties(e, {
			timeStamp: { value: t }, rotationRate: { value: { alpha: x, beta: y, gamma: z } },
			acceleration: { value: { x: 0, y: 0, z: 0 } }, accelerationIncludingGravity: { value: { x: 0, y: 9.8, z: 0 } }, // top edge down, as an iPhone tells it
		});
		window.dispatchEvent(e);
	};
	window.idle = setInterval(() => window.sendMotion(performance.now(), 0, 0, 0), 100);
});
const recording = JSON.parse(readFileSync(new URL('../../test/fixtures/swings/full-3-pixel9pro-b5.json', import.meta.url)));
async function swing() {
	const box = await page.locator('#canvas').boundingBox();
	await page.touchscreen.tap(box.width * 0.92, box.height * 0.91);      // the Swing button
	await page.waitForTimeout(3000);
	// An upright page, as when the phone tips over during a swing.
	await page.setViewportSize({ width: FLAT.height, height: FLAT.width });
	await page.evaluate((rows) => {
		clearInterval(window.idle);
		let next = rows[0][0], i = 0;
		// In small portions, so the game stops listening after the first of the recording's three swings.
		const feed = setInterval(() => {
			for (let sent = 0; sent < 6; i++) {
				if (i >= rows.length) return clearInterval(feed);
				const r = rows[i];
				if (r[0] < next) continue;
				next += 1000 / 60;
				sent++;
				window.sendMotion(r[0], r[1] * 180 / Math.PI, r[2] * 180 / Math.PI, r[3] * 180 / Math.PI);
			}
		}, 100);
	}, recording);
	await picture('3b-upright-during-swing');
	await page.setViewportSize({ ...FLAT });
}
const seen = new Set();
const faults = [];
let stage = () => {};
page.on('console', (m) => {
	const text = m.text();
	if (/GL Driver Message|AudioContext/.test(text)) return;
	if (/SCRIPT ERROR|SHADER ERROR|ERROR:/.test(text)) faults.push(text);
	if (seen.has(text)) return;
	seen.add(text);
	console.log(seconds(), text.slice(0, 600));
	const mark = text.match(/AUTOPLAY (\w+)/);
	if (mark) stage(mark[1]);
});
page.on('pageerror', (e) => { faults.push(String(e)); console.log(seconds(), 'PAGE ERROR', e.message); });
const picture = (n) => page.screenshot({ path: join(out, `${n}.png`), timeout: 60000 }).catch((e) => faults.push(`no picture ${n}: ${e.message}`));

const reached = [];
const finished = new Promise((done) => {
	stage = async (mark) => {
		reached.push(mark);
		await picture(`${reached.length + 1}-${mark}`);
		if (mark === 'tee') swing().catch((e) => faults.push(String(e)));
		if (mark === 'holed') done(true);
	};
	setTimeout(() => done(false), Number(limit) * 1000);
});
await page.goto(`http://127.0.0.1:${server.address().port}/?check`);
await page.waitForFunction(() => globalThis.crossOriginIsolated, null, { timeout: 30000 });
await page.waitForTimeout(500);
await picture('1-start');
await page.click('#go');
const holed = await finished;
await picture('9-last');
const memory = await page.evaluate(() => (performance.memory ? Math.round(performance.memory.usedJSHeapSize / 1048576) : null));
// Files the browser really kept, by asking after the page has closed and opened again.
await page.reload();
const kept = await page.evaluate(async () => {
	const names = [];
	for (const { name } of await indexedDB.databases()) {
		const db = await new Promise((done) => { const ask = indexedDB.open(name); ask.onsuccess = () => done(ask.result); });
		for (const store of db.objectStoreNames) {
			const ask = db.transaction(store).objectStore(store).getAllKeys();
			names.push(...await new Promise((done) => { ask.onsuccess = () => done(ask.result); }));
		}
	}
	return names.filter((n) => /GyroGolf\//.test(n) && !/shader_cache|logs/.test(n)).map((n) => n.split('GyroGolf/')[1]);
});
console.log(`kept after closing the page: ${kept.join(', ') || 'nothing'}`);
if (!kept.some((n) => /\.dat$/.test(n)) || kept.some((n) => /\.(new|part)$/.test(n))) faults.push('saved files were not kept');

await browser.close();
server.close();
console.log(`reached: ${reached.join(', ')}; page memory ${memory} MB; ${faults.length} faults`);
const felt = [...seen].map((text) => text.match(/\[motion\] (\d+) samples/)).find(Boolean);
if (!felt || felt[1] < 60 || felt[1] > 600) faults.push(`the game did not feel the recorded swing (${felt ? felt[1] : 0} samples)`);
if (!holed || faults.length) {
	console.log(faults.slice(0, 10).join('\n'));
	console.log('WEB CHECK FAILED');
	process.exit(1);
}
console.log('WEB CHECK PASSED');
