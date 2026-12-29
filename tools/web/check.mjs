// Opens the built web version in a browser the way a new player would and plays the first hole by itself.
// Usage: node tools/web/check.mjs <out-dir> [chromium|webkit] [seconds]. Needs Playwright. Look at the pictures.
// The little server sends no special headers, like GitHub Pages, so this also proves the service worker supplies them.
import { createRequire } from 'node:module';
import { createServer } from 'node:http';
import { createReadStream, mkdirSync, statSync } from 'node:fs';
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

const started = Date.now();
const seconds = () => ((Date.now() - started) / 1000).toFixed(1);
const args = name === 'chromium' ? ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] : [];
const browser = await playwright[name].launch({ args });
const page = await browser.newPage({ viewport: { width: 852, height: 393 }, deviceScaleFactor: 1, hasTouch: true });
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
		if (mark === 'holed') done(true);
	};
	setTimeout(() => done(false), Number(limit) * 1000);
});
await page.goto(`http://127.0.0.1:${server.address().port}/?check`);
await page.waitForFunction(() => globalThis.crossOriginIsolated, null, { timeout: 30000 });
await page.waitForTimeout(500);
await picture('1-start');
await page.click('#go');
await page.click('#without', { timeout: 10000 });
const holed = await finished;
await picture('9-last');
const memory = await page.evaluate(() => (performance.memory ? Math.round(performance.memory.usedJSHeapSize / 1048576) : null));
await browser.close();
server.close();
console.log(`reached: ${reached.join(', ')}; page memory ${memory} MB; ${faults.length} faults`);
if (!holed || faults.length) {
	console.log(faults.slice(0, 10).join('\n'));
	console.log('WEB CHECK FAILED');
	process.exit(1);
}
console.log('WEB CHECK PASSED');
