// Opens the built web version in the real Safari of Apple's iPhone simulator and lets it play the first hole by itself.
// Usage, on a Mac with Xcode: node tools/web/check_iphone.mjs <out-dir> [seconds]. Look at the pictures.
// The simulator has no gyroscope and can't be tapped from here, so a script in the page stands in for both. It draws on
// the Mac, so its frame rate says nothing about a phone; the memory Safari uses is real.
import { execFileSync } from 'node:child_process';
import { mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { serve } from './server.mjs';

const [out = 'build/iphone-check', limit = '420'] = process.argv.slice(2);
mkdirSync(out, { recursive: true });
const run = (...args) => execFileSync(args[0], args.slice(1), { encoding: 'utf8', timeout: 240000, maxBuffer: 1 << 26 });

const inject = `
const tell = (text) => navigator.sendBeacon('/log', String(text).slice(0, 2000));
for (const kind of ['log', 'warn', 'error']) { const say = console[kind].bind(console); console[kind] = (...all) => { say(...all); tell(all.join(' ')); }; }
addEventListener('error', (e) => tell('PAGE ERROR ' + e.message));
addEventListener('unhandledrejection', (e) => tell('PAGE ERROR ' + e.reason));
if (window.DeviceMotionEvent) DeviceMotionEvent.requestPermission = async () => 'granted';
setInterval(() => {
	const e = new Event('devicemotion');
	Object.defineProperties(e, { timeStamp: { value: performance.now() }, rotationRate: { value: { alpha: 0, beta: 0, gamma: 0 } } });
	dispatchEvent(e);
}, 100);
addEventListener('load', () => {
	tell('PAGE isolated ' + crossOriginIsolated + ', ' + innerWidth + 'x' + innerHeight + ', ' + navigator.userAgent);
	if (crossOriginIsolated) setTimeout(() => document.getElementById('go').click(), 3000);
});`;

const phones = Object.entries(JSON.parse(run('xcrun', 'simctl', 'list', 'devices', 'available', '-j')).devices)
	.filter(([system]) => system.includes('iOS'))
	.sort(([a], [b]) => a.localeCompare(b, 'en', { numeric: true }))
	.flatMap(([system, all]) => all.filter((d) => /^iPhone \d+( Pro)?$/.test(d.name)).map((d) => ({ ...d, system })));
const phone = phones.at(-1);
if (!phone) throw new Error('No iPhone simulator here');
console.log(`${phone.name}, ${phone.system.split('.').pop()}`);
run('xcrun', 'simctl', 'bootstatus', phone.udid, '-b');

const started = Date.now();
const seconds = () => Math.round((Date.now() - started) / 1000);
const reached = [], faults = [], seen = new Set();
const picture = (n) => { try { run('xcrun', 'simctl', 'io', phone.udid, 'screenshot', '--type=jpeg', join(out, `${n}.jpg`)); } catch (e) { faults.push(`no picture ${n}: ${e.message}`); } };

let most = 0;
/** Memory of the simulator's page processes, in MB. The biggest one is the game's. */
const memory = setInterval(() => {
	const sizes = run('ps', '-axo', 'rss=,command=').split('\n').filter((l) => /WebKit\.WebContent/.test(l)).map((l) => parseInt(l, 10) / 1024);
	most = Math.max(most, ...sizes);
}, 5000);

const holed = await new Promise((done) => {
	serve({
		inject,
		heard(text) {
			if (/SCRIPT ERROR|SHADER ERROR|ERROR:|PAGE ERROR/.test(text)) faults.push(text);
			if (seen.has(text)) return;
			seen.add(text);
			console.log(seconds(), text.slice(0, 600));
			const mark = text.match(/AUTOPLAY (\w+)/);
			if (!mark) return;
			reached.push(mark[1]);
			picture(`${reached.length}-${mark[1]}`);
			if (mark[1] === 'holed') done(true);
		},
	}).then((server) => run('xcrun', 'simctl', 'openurl', phone.udid, `http://localhost:${server.address().port}/?check`));
	setTimeout(() => done(false), Number(limit) * 1000);
});
clearInterval(memory);
picture('9-last');
console.log(`reached: ${reached.join(', ')}; most memory ${Math.round(most)} MB; ${faults.length} faults`);
console.log(faults.slice(0, 10).join('\n'));
console.log(holed && !faults.length ? 'IPHONE CHECK PASSED' : 'IPHONE CHECK FAILED');
process.exit(holed && !faults.length ? 0 : 1);
