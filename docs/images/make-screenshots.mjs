// Remakes the README's display screenshots (docs/images/display-*.png) from
// the mockups in docs/mockups/. Run it after changing one of those screens:
//
//   node docs/images/make-screenshots.mjs
//
// Needs Node 22 or later (for its built-in WebSocket) and Google Chrome. Set
// CHROME to Chrome's path if it isn't in /Applications. No npm packages.
import { spawn } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const images = dirname(fileURLToPath(import.meta.url));
const mockups = join(images, '..', 'mockups');

// mockup, the state to pick (a button's selector, or its exact text), the
// display's element, and the image to write.
const shots = [
  ['summary-screen', 'button[data-preset="calm"]', '#screen', 'display-summary-healthy.png'],
  ['summary-screen', 'button[data-preset="warn"]', '#screen', 'display-summary-ahead-warm.png'],
  ['system-screen', 'button[data-preset="calm"]', '#screen', 'display-system-calm.png'],
  ['system-screen', 'button[data-preset="warm"]', '#screen', 'display-system-busy-swapping.png'],
  ['codex-screen', 'Paid · on pace', '.screen', 'display-codex-paid.png'],
  ['codex-screen', 'Free · 30-day', '.screen', 'display-codex-free.png'],
];

const chromePath = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const profile = mkdtempSync(join(tmpdir(), 'aimeter-shots-'));
const chrome = spawn(chromePath, [
  '--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`,
  '--hide-scrollbars', '--window-size=1300,1300', 'about:blank',
], { stdio: 'ignore' });
const sleep = ms => new Promise(r => setTimeout(r, ms));

try {
  // Chrome writes the port it chose here.
  let port;
  for (let i = 0; i < 100 && !port; i++) {
    try { port = readFileSync(join(profile, 'DevToolsActivePort'), 'utf8').split('\n')[0]; } catch { await sleep(100); }
  }
  if (!port) throw new Error(`Chrome didn't start (${chromePath}); set CHROME to its path`);
  const target = (await (await fetch(`http://127.0.0.1:${port}/json/list`)).json()).find(t => t.type === 'page');

  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
  let nextId = 0;
  const waiting = new Map(), events = [];
  ws.onmessage = ({ data }) => {
    const msg = JSON.parse(data);
    if (msg.id && waiting.has(msg.id)) {
      const { resolve, reject } = waiting.get(msg.id);
      waiting.delete(msg.id);
      msg.error ? reject(new Error(msg.error.message)) : resolve(msg.result);
    } else if (msg.method) events.push(msg.method);
  };
  const send = (method, params = {}) => new Promise((resolve, reject) => {
    const id = ++nextId;
    waiting.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
  const run = async expression => {
    const { result, exceptionDetails } = await send('Runtime.evaluate', { expression, returnByValue: true });
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
    return result.value;
  };

  await send('Page.enable');
  // The same "random" graphs every run, so unchanged screens make identical files.
  await send('Page.addScriptToEvaluateOnNewDocument', { source: `{
    let seed = 1;
    Math.random = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  }` });
  await send('Emulation.setDeviceMetricsOverride', { width: 1300, height: 1300, deviceScaleFactor: 1, mobile: false });
  for (const [mockup, pick, element, out] of shots) {
    events.length = 0;
    await send('Page.navigate', { url: 'file://' + join(mockups, mockup + '.html') });
    for (let i = 0; i < 100 && !events.includes('Page.loadEventFired'); i++) await sleep(50);
    const button = pick.startsWith('button')
      ? `document.querySelector(${JSON.stringify(pick)})`
      : `[...document.querySelectorAll('button')].find(b => b.textContent.trim() === ${JSON.stringify(pick)})`;
    await run(`(() => { const b = ${button}; if (!b) throw new Error('no button ${pick.replace(/'/g, '')} in ${mockup}'); b.click(); })()`);
    await sleep(400);  // the mockups animate their bars
    const clip = await run(`(() => {
      const el = document.querySelector(${JSON.stringify(element)});
      if (!el) throw new Error('no ${element} in ${mockup}');
      el.scrollIntoView();
      const r = el.getBoundingClientRect();
      return { x: r.x + scrollX, y: r.y + scrollY, width: r.width, height: r.height, scale: 1 };
    })()`);
    const { data } = await send('Page.captureScreenshot', { format: 'png', clip, captureBeyondViewport: true });
    writeFileSync(join(images, out), Buffer.from(data, 'base64'));
    console.log(`${out}  ${Math.round(clip.width)}×${Math.round(clip.height)}`);
  }
  ws.close();
} finally {
  chrome.kill();
  await sleep(300);
  rmSync(profile, { recursive: true, force: true });
}
