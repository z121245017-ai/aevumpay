#!/usr/bin/env node
import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT_DIR = path.resolve(__dirname, '..');
const WEB_DIR = path.join(ROOT_DIR, 'web');
const OUT_DIR = path.join(ROOT_DIR, 'docs', 'frames');
mkdirSync(OUT_DIR, { recursive: true });

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function findChrome() {
  const home = process.env.HOME || '';
  for (const p of [
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Chromium.app/Contents/MacOS/Chromium',
    path.join(home, 'Library/Caches/ms-playwright/chromium-1217/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing'),
  ]) {
    if (existsSync(p)) return p;
  }
  throw new Error('Chrome binary not found');
}

async function waitForHttp(url, timeoutMs = 15000) {
  const end = Date.now() + timeoutMs;
  while (Date.now() < end) {
    try {
      const r = await fetch(url);
      if (r.ok) return;
    } catch {}
    await sleep(200);
  }
  throw new Error('Timeout waiting for ' + url);
}

class CDP {
  constructor(wsUrl) { this.wsUrl = wsUrl; this.id = 1; this.pending = new Map(); this.listeners = new Map(); }
  async connect() {
    this.ws = new WebSocket(this.wsUrl);
    await new Promise((res, rej) => { this.ws.addEventListener('open', res, { once: true }); this.ws.addEventListener('error', rej, { once: true }); });
    this.ws.addEventListener('message', (e) => {
      const m = JSON.parse(String(e.data));
      if (m.id && this.pending.has(m.id)) {
        const { res, rej } = this.pending.get(m.id); this.pending.delete(m.id);
        m.error ? rej(new Error(m.error.message)) : res(m.result);
      } else if (m.method && this.listeners.has(m.method)) {
        for (const fn of this.listeners.get(m.method)) fn(m.params);
      }
    });
  }
  on(m, fn) { if (!this.listeners.has(m)) this.listeners.set(m, []); this.listeners.get(m).push(fn); }
  send(method, params = {}) {
    const id = this.id++;
    return new Promise((res, rej) => { this.pending.set(id, { res, rej }); this.ws.send(JSON.stringify({ id, method, params })); });
  }
  async eval(expr) {
    const r = await this.send('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.text);
    return r.result?.value;
  }
  async shot(file) {
    const { data } = await this.send('Page.captureScreenshot', { format: 'png' });
    writeFileSync(file, Buffer.from(data, 'base64'));
  }
  close() { try { this.ws?.close(); } catch {} }
}

async function clickByText(cdp, sub) {
  const ok = await cdp.eval(`(() => {
    const btn = Array.from(document.querySelectorAll('button')).find(b => (b.textContent || '').includes(${JSON.stringify(sub)}));
    if (!btn) return false;
    btn.click();
    return true;
  })()`);
  if (!ok) throw new Error('Button not found: ' + sub);
  await sleep(350);
}

async function main() {
  const port = 5189;
  const debugPort = 9444;
  const url = `http://127.0.0.1:${port}/`;
  const preview = spawn(process.execPath, [path.join(WEB_DIR, 'node_modules/vite/bin/vite.js'), 'preview', '--port', String(port), '--host', '127.0.0.1', '--strictPort'], { cwd: WEB_DIR, stdio: 'ignore' });
  let chrome = null; let cdp = null;
  try {
    await waitForHttp(url);
    chrome = spawn(findChrome(), ['--headless=new', '--disable-gpu', '--no-sandbox', `--remote-debugging-port=${debugPort}`, '--window-size=1440,900', 'about:blank'], { stdio: 'ignore' });
    await waitForHttp(`http://127.0.0.1:${debugPort}/json/list`);
    const targets = await (await fetch(`http://127.0.0.1:${debugPort}/json/list`)).json();
    const page = targets.find(t => t.type === 'page' && t.webSocketDebuggerUrl);
    cdp = new CDP(page.webSocketDebuggerUrl);
    await cdp.connect();
    const errs = [];
    cdp.on('Runtime.exceptionThrown', p => errs.push(p.exceptionDetails?.text || 'exception'));
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    await cdp.send('Emulation.setDeviceMetricsOverride', { width: 1440, height: 900, deviceScaleFactor: 1, mobile: false });
    await cdp.send('Page.navigate', { url });
    await sleep(3200); // wait for live QDay Aevum 44005 RPC sync

    const state = await cdp.eval(`(() => ({
      text: document.body.innerText.slice(0, 600),
      overflowX: document.documentElement.scrollWidth - document.documentElement.clientWidth
    }))()`);
    await cdp.shot(path.join(OUT_DIR, '01-checkout-live.png'));

    await clickByText(cdp, 'Sign & Settle Gasless Invoice');
    await cdp.shot(path.join(OUT_DIR, '02-settled-gasless.png'));

    await clickByText(cdp, '2. Milestone Escrow');
    await clickByText(cdp, 'Release Next Milestone');
    await cdp.shot(path.join(OUT_DIR, '03-milestone-escrow.png'));

    await clickByText(cdp, '3. Bounded AI-Agent Vouchers');
    await clickByText(cdp, 'Redeem Signed Agent Voucher');
    await clickByText(cdp, 'Test Per-Tx Cap');
    await clickByText(cdp, 'Test Rogue Merchant');
    await cdp.shot(path.join(OUT_DIR, '04-agent-vouchers-guardrails.png'));

    console.log(JSON.stringify({ status: errs.length === 0 ? 'PASS' : 'FAIL', errors: errs, overflowX: state.overflowX, headerSnippet: state.text.slice(0, 260) }, null, 2));
    if (errs.length > 0) process.exit(1);
  } finally {
    cdp?.close();
    chrome?.kill('SIGTERM');
    preview?.kill('SIGTERM');
  }
}
main().catch(e => { console.error(e); process.exit(1); });
