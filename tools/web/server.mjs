// Serves build/web/ on this machine for the checks. Like GitHub Pages it sends no special headers, so the checks also
// prove that the service worker supplies them. `inject` is a script put in front of the page; `heard` gets what it posts to /log.
import { createServer } from 'node:http';
import { createReadStream, readFileSync, statSync } from 'node:fs';
import { extname, join, normalize } from 'node:path';

const root = new URL('../../build/web/', import.meta.url).pathname;
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.json': 'application/json', '.png': 'image/png' };

export async function serve({ inject = '', heard = () => {} } = {}) {
	const server = createServer((ask, answer) => {
		const path = normalize(decodeURIComponent(new URL(ask.url, 'http://x').pathname));
		if (path === '/log') {
			let text = '';
			ask.on('data', (part) => { text += part; }).on('end', () => { answer.writeHead(204).end(); heard(text); });
			return;
		}
		const file = join(root, path === '/' ? 'index.html' : path);
		const type = { 'Content-Type': TYPES[extname(file)] || 'application/octet-stream' };
		try {
			if (inject && file.endsWith('index.html')) {
				answer.writeHead(200, type).end(readFileSync(file, 'utf8').replace('<head>', `<head><script>${inject}</script>`));
				return;
			}
			answer.writeHead(200, { ...type, 'Content-Length': statSync(file).size });
			createReadStream(file).pipe(answer);
		} catch {
			answer.writeHead(404).end();
		}
	}).listen(0, '127.0.0.1');
	await new Promise((done) => server.once('listening', done));
	return server;
}
