// Records design/ledger-mockup.html as the GIFs the README shows.
//
//   node design/record_gif.mjs
//
// The page is played in headless Chrome on a clock this script turns by hand:
// its timers and its CSS animations are stopped and stepped a fifteenth of a
// second at a time (a frame), so every frame is taken at an exact moment of the
// animation however slow the screenshots are. ffmpeg turns the frames into a
// GIF.
// Needs Chrome, ffmpeg and Node 22 or newer; nothing to install from npm.

import { spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const OUT = resolve(HERE, '..', '.github', 'images');
const PAGE = pathToFileURL(join(HERE, 'ledger-mockup.html')).href;

const FPS = 15;
const SCALE = 1.25;     // device pixels per CSS pixel
const WIDTH = 452;      // the 372 leaf and 40 of the game behind it each side
const MARGIN = 32;      // above the first leaf and below the last

// seconds is how much of the roll is played; the last frame is held for `hold`
// before the GIF starts again.
const SCENES = [
	{ file: 'party.gif', options: { group: 'party', cols: 3, reveal: 'live' }, seconds: 9.4, hold: 1.5 },
	{ file: 'raid.gif', options: { group: 'raid', cols: 5, reveal: 'live' }, seconds: 11.6, hold: 1.5 },
];

const CHROME = [
	process.env.CHROME,
	'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
	'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
	'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
	'/usr/bin/google-chrome',
	'/usr/bin/chromium',
].find(path => path && existsSync(path));
if (!CHROME) throw new Error('Chrome not found; set CHROME to its path');

// Only the board on the game behind it: no heading, no switches.
const STYLE = `
	h1, .lede, .controls, .hint { display: none !important; }
	body { min-height: 0 !important; }
	.page { max-width: none !important; margin: 0 !important; padding: 0 !important; }
	.stage { width: ${WIDTH}px; min-height: 0 !important; padding: ${MARGIN}px 40px !important; border-radius: 0 !important; }
`;

const sleep = ms => new Promise(done => setTimeout(done, ms));

async function connect(port) {
	let target;
	for (let i = 0; i < 100 && !target; i++) {
		try {
			const pages = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
			target = pages.find(page => page.type === 'page');
		} catch { /* not up yet */ }
		if (!target) await sleep(100);
	}
	if (!target) throw new Error('Chrome did not start');

	const socket = new WebSocket(target.webSocketDebuggerUrl);
	await new Promise((ok, fail) => { socket.onopen = ok; socket.onerror = fail; });

	let id = 0;
	const waiting = new Map();
	const listeners = new Map();
	socket.onmessage = event => {
		const message = JSON.parse(event.data);
		if (message.id) {
			const { ok, fail } = waiting.get(message.id);
			waiting.delete(message.id);
			if (message.error) fail(new Error(message.error.message)); else ok(message.result);
		} else if (listeners.has(message.method)) {
			const once = listeners.get(message.method);
			listeners.delete(message.method);
			once(message.params);
		}
	};
	return {
		send: (method, params = {}) => new Promise((ok, fail) => {
			waiting.set(++id, { ok, fail });
			socket.send(JSON.stringify({ id, method, params }));
		}),
		once: method => new Promise(ok => listeners.set(method, ok)),
		close: () => socket.close(),
	};
}

async function evaluate(cdp, expression) {
	const { result, exceptionDetails } = await cdp.send('Runtime.evaluate', {
		expression, awaitPromise: true, returnByValue: true,
	});
	if (exceptionDetails) throw new Error(exceptionDetails.text + ': ' + expression);
	return result.value;
}

// Put into the page before the roll starts. Time then passes only when tick()
// is called: due timers fire in order, and every CSS animation and transition
// is held still and moved on by the same amount. One started during a tick is
// caught at the end of it, so it begins at most one frame late.
const CLOCK = `(() => {
	// The page started a roll on the real clock as it loaded. Its timers are
	// still the browser's, so clearing one of those has to reach the browser;
	// ours are numbered far above any it has handed out.
	const real = { timeout: window.clearTimeout.bind(window), interval: window.clearInterval.bind(window) };
	let now = 0, seq = 1e9;
	const jobs = new Map();
	window.setTimeout = (fn, ms = 0) => { jobs.set(++seq, { at: now + ms, fn }); return seq; };
	window.setInterval = (fn, ms) => { jobs.set(++seq, { at: now + ms, fn, every: ms }); return seq; };
	window.clearTimeout = id => { if (!jobs.delete(id)) real.timeout(id); };
	window.clearInterval = id => { if (!jobs.delete(id)) real.interval(id); };

	const held = new WeakSet();
	window.tick = ms => {
		const target = now + ms;
		for (;;) {
			let due = null, dueId = 0;
			for (const [id, job] of jobs) if (job.at <= target && (!due || job.at < due.at)) { due = job; dueId = id; }
			if (!due) break;
			now = due.at;
			if (due.every) due.at += due.every; else jobs.delete(dueId);
			due.fn();
		}
		now = target;

		for (const motion of document.getAnimations()) {
			if (!held.has(motion)) {
				held.add(motion);
				motion.pause();
				motion.currentTime = 0;
				continue;
			}
			if (motion.playState === 'finished') continue;
			const at = Number(motion.currentTime || 0) + ms;
			if (at >= motion.effect.getComputedTiming().endTime) motion.finish(); else motion.currentTime = at;
		}
		return document.getElementById('board').getBoundingClientRect().height;
	};
})()`;

// Load the page, wait for its fonts, and take over its clock.
async function load(cdp) {
	const loaded = cdp.once('Page.loadEventFired');
	await cdp.send('Page.navigate', { url: PAGE });
	await loaded;
	await evaluate(cdp, `
		document.head.append(Object.assign(document.createElement('style'), { textContent: ${JSON.stringify(STYLE)} }));
		document.fonts.ready.then(() => true)`);
	await evaluate(cdp, CLOCK + '; true');
}

// Start the roll from nothing. The page's own run() clears the board first.
async function start(cdp, scene, stageHeight) {
	await evaluate(cdp, `
		document.querySelector('.stage').style.height = ${JSON.stringify(stageHeight ? stageHeight + 'px' : '')};
		Object.assign(opts, ${JSON.stringify(scene.options)}); run(); true`);
}

async function record(cdp, scene, frames) {
	const step = 1000 / FPS;
	const count = Math.round(scene.seconds * FPS);

	// Once through to find how tall the board gets, so the picture is exactly
	// as tall as it needs to be and no leaf arrives below the bottom edge.
	await start(cdp, scene);
	let tallest = 0;
	for (let i = 0; i < count; i++) tallest = Math.max(tallest, await evaluate(cdp, `tick(${step})`));
	const height = Math.ceil(tallest) + MARGIN * 2;
	console.log(scene.file, 'is', WIDTH, 'x', height, '-', count, 'frames to take');

	await start(cdp, scene, height);
	for (let i = 0; i < count; i++) {
		await evaluate(cdp, `tick(${step})`);
		const { data } = await cdp.send('Page.captureScreenshot', {
			format: 'png',
			clip: { x: 0, y: 0, width: WIDTH, height, scale: 1 },
		});
		writeFileSync(join(frames, String(i).padStart(4, '0') + '.png'), Buffer.from(data, 'base64'));
	}
	return count;
}

function encode(frames, scene, count) {
	// The last frame is repeated to hold the finished leaf before the loop.
	const hold = `tpad=stop_mode=clone:stop_duration=${scene.hold}`;
	const palette = 'palettegen=max_colors=128:stats_mode=diff';
	const use = 'paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle';
	const made = spawnSync('ffmpeg', [
		'-y', '-nostdin', '-loglevel', 'error', '-framerate', String(FPS), '-i', join(frames, '%04d.png'),
		'-frames:v', String(count + Math.round(scene.hold * FPS)),
		'-filter_complex', `[0:v]${hold},split[a][b];[a]${palette}[p];[b][p]${use}`,
		'-loop', '0', join(OUT, scene.file),
	], { stdio: 'inherit' });
	if (made.status !== 0) throw new Error('ffmpeg failed on ' + scene.file);
}

const profile = mkdtempSync(join(tmpdir(), 'ledger-chrome-'));
const port = 9300 + Math.floor(Math.random() * 500);
const chrome = spawn(CHROME, [
	'--headless=new', `--remote-debugging-port=${port}`, `--user-data-dir=${profile}`,
	'--hide-scrollbars', '--no-first-run', '--force-color-profile=srgb', 'about:blank',
], { stdio: 'ignore' });

try {
	const cdp = await connect(port);
	await cdp.send('Page.enable');
	await cdp.send('Emulation.setDeviceMetricsOverride', {
		width: WIDTH, height: 900, deviceScaleFactor: SCALE, mobile: false,
	});
	mkdirSync(OUT, { recursive: true });
	await load(cdp);

	for (const scene of SCENES) {
		const frames = mkdtempSync(join(tmpdir(), 'ledger-frames-'));
		const count = await record(cdp, scene, frames);
		encode(frames, scene, count);
		if (process.env.KEEP_FRAMES) console.log(scene.file, 'frames kept in', frames);
		else rmSync(frames, { recursive: true, force: true });
		console.log('wrote', scene.file, `(${count} frames)`);
	}
	cdp.close();
} finally {
	chrome.kill();
	await sleep(300);
	rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
}
