// Tests how the web page repairs the times of motion samples: node tools/web/test_motion.mjs
// Real recordings are sent through it the way a browser delivers them, late and in bunches when a frame is slow.
import { readFileSync, readdirSync } from 'node:fs';

const at = (path) => new URL(path, import.meta.url);
const page = readFileSync(at('../../game/platform/web/shell.html'), 'utf8');
const code = page.slice(page.indexOf('// ---- Motion'), page.indexOf('// ---- What web_phone.gd calls'));
const make = (isIphone) => new Function('isIphone', 'addEventListener', 'DeviceMotionEvent', code + '; return motion;')(isIphone, () => {}, undefined);
let failed = 0;
const check = (ok, what) => { if (!ok) { failed++; console.log('FAIL', what); } };

const STEP = 1000 / 60;
/** Samples at an even 60 a second. busy: how long each frame blocks the page. lost: samples that never arrive. */
function deliver(rows, busy, lost = () => false) {
	const motion = make(true);
	motion.on = true;
	const truth = [];
	let free = 0, next = rows[0][0], frame = rows[0][0], n = 0;
	for (const row of rows) {
		if (row[0] < next) continue;
		const t = next;
		next += STEP;
		if (lost(n++)) continue;
		while (frame + 1000 / 60 <= t) { frame += Math.max(1000 / 60, busy(frame)); }
		// Nothing is delivered while a frame is being drawn; afterwards everything that waited comes at once.
		const blockedUntil = frame - (1000 / 60 - Math.min(1000 / 60, busy(frame)));
		free = Math.max(free + 0.05, t, blockedUntil > t ? blockedUntil : t);
		truth.push(t);
		motion.heard({ timeStamp: free, rotationRate: { alpha: row[1], beta: row[2], gamma: row[3] }, acceleration: { x: 0, y: 0, z: 0 }, accelerationIncludingGravity: { x: 0, y: 0, z: -9.8 } });
	}
	const times = [];
	for (let i = 0; i < motion.ready.length; i += 7) times.push(motion.ready[i]);
	return { times, truth, ready: motion.ready };
}

const folder = at('../../test/fixtures/swings/');
for (const file of readdirSync(folder).filter((f) => f.endsWith('.json'))) {
	const rows = JSON.parse(readFileSync(new URL(file, folder)));
	for (const [name, ms, busy] of [['smooth', 1, () => 8], ['30 frames a second', 3, () => 33], ['stutters', 3, (t) => (Math.floor(t / 400) % 2 ? 70 : 10)]]) {
		const { times, truth } = deliver(rows, busy);
		check(times.length > truth.length - 8, `${file} ${name}: every sample arrives`);
		let worst = 0;
		times.forEach((t, i) => { worst = Math.max(worst, Math.abs(t - truth[i])); });
		check(worst <= ms, `${file} ${name}: times are off by up to ${worst.toFixed(1)} ms`);
		check(times.every((t, i) => !i || t > times[i - 1]), `${file} ${name}: times go up`);
	}
}
{
	const rows = JSON.parse(readFileSync(new URL('full-3-pixel9pro.json', folder)));
	const { times, truth } = deliver(rows, () => 8, (n) => n % 100 === 50);
	check(Math.max(...times.map((t, i) => Math.abs(t - truth[i]))) <= 1, 'a lost sample leaves a gap and shifts nothing');
}
{
	// Flat on a table: an iPhone reads -9.8 on z, Android +9.8. Pushed upward, both must read more.
	const flat = { rotationRate: { alpha: 180, beta: 0, gamma: 0 }, acceleration: { x: 0, y: 0, z: 1 }, timeStamp: 1 };
	const iphone = make(true), android = make(false);
	for (const m of [iphone, android]) m.on = true;
	for (let i = 0; i < 8; i++) {
		iphone.heard({ ...flat, timeStamp: i * STEP, accelerationIncludingGravity: { x: 0, y: 0, z: -8.8 } });
		android.heard({ ...flat, timeStamp: i * STEP, accelerationIncludingGravity: { x: 0, y: 0, z: 10.8 } });
	}
	check(Math.abs(iphone.ready[6] - 10.8) < 1e-9 && Math.abs(android.ready[6] - 10.8) < 1e-9, 'acceleration as on Android');
	check(Math.abs(iphone.ready[1] - Math.PI) < 1e-9, 'radians a second');
}
console.log(failed ? `${failed} FAILED` : 'MOTION TESTS PASSED');
process.exit(failed ? 1 : 0);
