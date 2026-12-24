#!/usr/bin/env node
'use strict';
/*
 * tools/smoke.js — 零依赖无头浏览器冒烟测试 (Node 内置 WebSocket 直谈 CDP)
 *
 * 流程: 静态服务仓库根 -> 启动 Edge/Chrome(--headless=new, --remote-debugging-port=0)
 *   -> 解析 stderr 的 DevTools ws URL -> Target.createTarget + attachToTarget(flatten)
 *   -> Runtime/Log/Page.enable -> Page.navigate -> 等待 ~10s 启动
 *   -> 采集 consoleAPICalled/exceptionThrown/Log.entryAdded -> Runtime.evaluate 断言
 *   -> Page.captureScreenshot 存 Temp scratch -> 输出单行 JSON 摘要。
 *
 * WebGL 软件渲染回退: 依次尝试多组 flag (--disable-gpu+swiftshader -> --use-angle=swiftshader -> 裸 headless),
 * 渲染器未初始化则自动换下一组; 也可 --flags="--headless=new --use-angle=swiftshader" 手工指定(单次)。
 *
 * 退出码: 断言全过且零异常 -> 0, 否则 1。stdout 只输出 JSON, 进度写 stderr。
 * 环境变量: SMOKE_WAIT_MS(默认10000) SMOKE_TIMEOUT_MS(默认60000)
 *   SMOKE_MODE=title|gameplay(默认 title; gameplay 在标题断言后点击首个模式按钮
 *   进入游玩 ~6s, 断言零新增异常 + 单 rAF 不变量(window.AUDIT.raf 键数===1,
 *   AUDIT 未暴露时回退: canvas 数不变 + 零异常 + 截图非纯色), 并追加 gameplay.png
 */
const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawn, execSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..');
const SCRATCH = fs.mkdtempSync(path.join(os.tmpdir(), 'yukikaze-smoke-'));
const SHOT = path.join(SCRATCH, 'screenshot.png');
const WAIT_MS = Number(process.env.SMOKE_WAIT_MS || 10000);
const TIMEOUT_MS = Number(process.env.SMOKE_TIMEOUT_MS || 60000);
const MODE = String(process.env.SMOKE_MODE || 'title').toLowerCase();
const GAMEPLAY_WAIT_MS = Number(process.env.SMOKE_GAMEPLAY_WAIT_MS || 6000);
const NOTE = (...a) => process.stderr.write(a.join(' ') + '\n');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---------- 1. 静态服务器 (仓库根, 127.0.0.1 随机端口) ----------
const MIME = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8',
  '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg', '.gif': 'image/gif', '.webp': 'image/webp',
  '.ico': 'image/x-icon', '.svg': 'image/svg+xml', '.woff': 'font/woff',
  '.woff2': 'font/woff2', '.ttf': 'font/ttf', '.md': 'text/markdown; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
};
function serve() {
  return new Promise((resolve) => {
    const server = http.createServer((req, res) => {
      let p = decodeURIComponent((req.url || '/').split('?')[0]);
      if (p === '/') p = '/index.html';
      const file = path.normalize(path.join(ROOT, p));
      if (!file.startsWith(ROOT)) { res.writeHead(403); res.end(); return; }
      fs.readFile(file, (err, buf) => {
        if (err) { res.writeHead(404, { 'Content-Type': 'text/plain' }); res.end('404'); return; }
        res.writeHead(200, {
          'Content-Type': MIME[path.extname(file).toLowerCase()] || 'application/octet-stream',
          'Content-Length': buf.length,
        });
        res.end(buf);
      });
    });
    server.listen(0, '127.0.0.1', () => resolve({ server, port: server.address().port }));
  });
}

// ---------- 2. 浏览器定位与启动 ----------
const CANDIDATES = [
  'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
  'C:/Program Files/Microsoft/Edge/Application/msedge.exe',
  'C:/Program Files/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Google/Chrome/Application/chrome.exe',
  path.join(process.env.LOCALAPPDATA || os.tmpdir(), 'Google/Chrome/Application/chrome.exe'),
];
function findBrowser() {
  if (process.platform === 'linux') {
    for (const name of ['google-chrome', 'google-chrome-stable', 'chromium-browser', 'chromium']) {
      try {
        const p = execSync('command -v ' + name, { stdio: ['ignore', 'pipe', 'ignore'], encoding: 'utf8' }).trim();
        if (p && fs.existsSync(p)) return p;
      } catch { /* 不在 PATH */ }
    }
    for (const p of ['/usr/bin/google-chrome', '/usr/bin/google-chrome-stable',
      '/usr/bin/chromium-browser', '/usr/bin/chromium', '/snap/bin/chromium']) {
      if (fs.existsSync(p)) return p;
    }
  }
  // Windows 阶梯作为回退 (linux 上这些路径通常不存在)
  return CANDIDATES.find((f) => f && fs.existsSync(f)) || null;
}

const BASE_ARGS = [
  '--remote-debugging-port=0', '--remote-allow-origins=*', '--no-first-run',
  '--no-default-browser-check', '--mute-audio', '--window-size=1280,800', '--hide-scrollbars',
  ...(process.platform === 'linux' ? ['--no-sandbox'] : []),
];
const ATTEMPTS = [
  ['--headless=new', '--disable-gpu', '--enable-unsafe-swiftshader'],
  ['--headless=new', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
  ['--headless=new'],
];

function launch(browser, flags) {
  return new Promise((resolve, reject) => {
    const profile = path.join(SCRATCH, 'profile-' + Date.now());
    const proc = spawn(browser, [...flags, ...BASE_ARGS, '--user-data-dir=' + profile],
      { stdio: ['ignore', 'pipe', 'pipe'] });
    let buf = '';
    const done = (fn, arg) => { clearTimeout(t); fn(arg); };
    const t = setTimeout(() => done(reject, new Error('no DevTools line within 20s; stderr tail: ' + buf.slice(-400))), 20000);
    proc.stderr.on('data', (d) => {
      buf += d;
      const m = /DevTools listening on (ws:\/\/\S+)/.exec(buf);
      if (m) done(resolve, { proc, wsUrl: m[1], profile });
    });
    proc.on('exit', (c) => done(reject, new Error('browser exited early code=' + c + '; stderr tail: ' + buf.slice(-400))));
  });
}

// ---------- 3. CDP over 内置 WebSocket ----------
function connect(wsUrl) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(wsUrl);
    const pending = new Map();
    const listeners = [];
    let seq = 0;
    ws.addEventListener('open', () => resolve(api));
    ws.addEventListener('error', () => reject(new Error('websocket error connecting to ' + wsUrl)));
    ws.addEventListener('close', (e) => { if (ws.readyState >= 2 && pending.size === 0 && !opened) reject(new Error('websocket closed before open: ' + (e.reason || ''))); });
    let opened = false;
    ws.addEventListener('open', () => { opened = true; });
    ws.addEventListener('message', (ev) => {
      let m; try { m = JSON.parse(typeof ev.data === 'string' ? ev.data : String(ev.data)); } catch { return; }
      if (m.id !== undefined && pending.has(m.id)) {
        const { res, rej } = pending.get(m.id); pending.delete(m.id);
        if (m.error) rej(new Error((m.error.message || 'cdp error') + (m.method ? ' [' + m.method + ']' : '')));
        else res(m.result);
      } else if (m.method) {
        for (const fn of listeners) { try { fn(m); } catch { /* listener error */ } }
      }
    });
    const api = {
      ws,
      send(method, params, sessionId) {
        return new Promise((res, rej) => {
          const id = ++seq;
          pending.set(id, { res, rej });
          ws.send(JSON.stringify(sessionId ? { id, method, params: params || {}, sessionId } : { id, method, params: params || {} }));
        });
      },
      on(fn) { listeners.push(fn); },
      close() { try { ws.close(); } catch { /* noop */ } },
    };
  });
}

function argText(a) {
  if (!a) return '';
  if (a.value !== undefined && a.value !== null) return String(a.value);
  if (a.description) return String(a.description);
  if (a.preview && a.preview.properties) return '[object]';
  return a.type || '';
}

// ---------- 4. 单次浏览器会话 ----------
async function runAttempt(browser, flags, url) {
  const { proc, wsUrl } = await launch(browser, flags);
  const cdp = await connect(wsUrl);
  const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank' });
  const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
  const S = (method, params) => cdp.send(method, params, sessionId);

  const consoleCalls = [], exceptions = [], logErrors = [];
  cdp.on((m) => {
    if (m.sessionId !== sessionId) return;
    if (m.method === 'Runtime.consoleAPICalled') {
      consoleCalls.push({ type: m.params.type, text: (m.params.args || []).map(argText).join(' ').slice(0, 120) });
    } else if (m.method === 'Runtime.exceptionThrown') {
      const d = m.params.exceptionDetails || {};
      const cf = d.stackTrace && d.stackTrace.callFrames && d.stackTrace.callFrames[0];
      exceptions.push({
        description: (d.description || d.text || '').split('\n')[0].slice(0, 200),
        frame: cf ? `${cf.functionName || '<anonymous>'} @ ${String(cf.url || '').split('/').pop()}:${cf.lineNumber}` : '',
      });
    } else if (m.method === 'Log.entryAdded' && m.params.entry && m.params.entry.level === 'error') {
      logErrors.push({ source: m.params.entry.source, text: (m.params.entry.text || '').slice(0, 160) });
    }
  });

  await S('Runtime.enable'); await S('Log.enable'); await S('Page.enable');
  await S('Page.navigate', { url });
  await sleep(WAIT_MS);

  const expr = `(function(){var c=document.querySelector('canvas');` +
    `var gl=c?!!(c.getContext('webgl2')||c.getContext('webgl')):false;` +
    `var T=window.THREE||null;` +
    `return {canvasExists:!!c,canvasCount:document.querySelectorAll('canvas').length,` +
    `webglContext:gl,threeR128:!!(T&&T.REVISION==='128'),revision:T?String(T.REVISION):null,` +
    `title:document.title};})()`;
  const ev = await S('Runtime.evaluate', { expression: expr, returnByValue: true });
  const asserts = (ev.result && ev.result.value) || {};

  let shot = null;
  try {
    const cap = await S('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync(SHOT, Buffer.from(cap.data, 'base64'));
    shot = SHOT;
  } catch (e) { NOTE('screenshot failed: ' + e.message); }

  // ---- gameplay 阶段 (SMOKE_MODE=gameplay): 点击首个模式按钮 -> 游玩 -> 不变量断言 ----
  let gameplay = null;
  if (MODE === 'gameplay') {
    const exTitle = exceptions.length;
    const clickEv = await S('Runtime.evaluate', {
      expression: `(function(){var b=document.getElementById('btnStart');` +
        `if(!b)b=document.querySelectorAll('button')[0];` +
        `if(!b)return{ok:false};b.click();return{ok:true,id:b.id||''};})()`,
      returnByValue: true,
    });
    const click = (clickEv.result && clickEv.result.value) || {};
    NOTE(`gameplay: clicked id=${click.id || '(first button)'} ok=${click.ok}`);
    await sleep(GAMEPLAY_WAIT_MS);
    const ev2 = await S('Runtime.evaluate', {
      expression: `(function(){var A=window.AUDIT||null;var c=document.querySelectorAll('canvas');` +
        `return{canvasCount:c.length,rafExposed:!!(A&&A.raf),` +
        `rafKeys:(A&&A.raf)?Object.keys(A.raf).length:-1};})()`,
      returnByValue: true,
    });
    const g = (ev2.result && ev2.result.value) || {};
    const exceptionsNew = exceptions.slice(exTitle);
    let shot2 = null, nonUniform = null;
    try {
      const cap2 = await S('Page.captureScreenshot', { format: 'png' });
      const buf = Buffer.from(cap2.data, 'base64');
      const p2 = path.join(SCRATCH, 'gameplay.png');
      fs.writeFileSync(p2, buf);
      shot2 = p2;
      nonUniform = buf.length > 20000; // 启发式: 纯色 PNG 压缩后极小
    } catch (e) { NOTE('gameplay screenshot failed: ' + e.message); }
    const canvasUnchanged = g.canvasCount === (asserts.canvasCount || 0);
    const rafInvariant = g.rafExposed
      ? g.rafKeys === 1
      : (canvasUnchanged && exceptionsNew.length === 0 && nonUniform === true);
    gameplay = {
      clicked: click,
      canvasCount: g.canvasCount,
      canvasCountUnchanged: canvasUnchanged,
      rafExposed: !!g.rafExposed,
      rafKeys: g.rafKeys,
      rafInvariant,
      screenshotNonUniform: nonUniform,
      exceptionsNew: exceptionsNew.map((e) => (e.description + ' ' + e.frame).slice(0, 200)).slice(0, 5),
      screenshot: shot2,
    };
    NOTE(`gameplay: canvas=${g.canvasCount} rafKeys=${g.rafKeys} exposed=${g.rafExposed} newExceptions=${exceptionsNew.length}`);
  }

  try { await cdp.send('Browser.close'); } catch { /* noop */ }
  cdp.close();
  await sleep(300);
  if (!proc.killed) proc.kill();
  return { asserts, consoleCalls, exceptions, logErrors, shot, gameplay };
}

// ---------- 5. 主流程 ----------
(async () => {
  const t0 = Date.now();
  const guard = setTimeout(() => {
    console.log(JSON.stringify({ fatal: 'timeout', ms: TIMEOUT_MS }));
    process.exit(1);
  }, TIMEOUT_MS);

  const { server, port } = await serve();
  const url = `http://127.0.0.1:${port}/index.html`;
  if (MODE !== 'title' && MODE !== 'gameplay') {
    console.log(JSON.stringify({ fatal: 'SMOKE_MODE must be "title" or "gameplay"' }));
    process.exit(1);
  }
  const browser = findBrowser();
  if (!browser) { console.log(JSON.stringify({ fatal: 'no browser found (tried Edge/Chrome paths)' })); process.exit(1); }
  NOTE('browser: ' + browser);

  const fi = process.argv.indexOf('--flags');
  const attempts = fi >= 0 && process.argv[fi + 1] ? [process.argv[fi + 1].split(/\s+/).filter(Boolean)] : ATTEMPTS;

  let result = null, usedFlags = null, attemptIndex = -1;
  for (let i = 0; i < attempts.length; i++) {
    attemptIndex = i; usedFlags = attempts[i];
    NOTE(`attempt ${i + 1}/${attempts.length}: ${usedFlags.join(' ')}`);
    try {
      result = await runAttempt(browser, usedFlags, url);
    } catch (e) {
      NOTE(`attempt ${i + 1} failed: ${e.message}`);
      result = null;
      continue;
    }
    const a = result.asserts || {};
    const rendererOk = a.canvasExists && (a.webglContext || a.threeR128);
    if (rendererOk) break;
    NOTE(`attempt ${i + 1}: renderer not initialized (canvas=${a.canvasExists} webgl=${a.webglContext} three=${a.threeR128}); retrying`);
  }

  server.close();
  if (!result) {
    console.log(JSON.stringify({ fatal: 'all attempts failed', durationMs: Date.now() - t0 }));
    process.exit(1);
  }

  const a = result.asserts;
  const warns = result.consoleCalls.filter((c) => c.type === 'warning');
  const threeWarnings = warns.filter((c) => /THREE\./.test(c.text));
  const flatShading = threeWarnings.filter((c) => /flatShading/.test(c.text));
  const consoleErrors = result.consoleCalls.filter((c) => c.type === 'error');
  const titleNonEmpty = String(a.title || '').length > 0;
  const webglOk = !!(a.webglContext || a.threeR128);
  const gameplayPass = result.gameplay
    ? (result.gameplay.exceptionsNew.length === 0 && result.gameplay.rafInvariant)
    : true;
  const pass = !!a.canvasExists && webglOk && titleNonEmpty &&
    result.exceptions.length === 0 && gameplayPass;

  const summary = {
    mode: MODE,
    finalPhase: MODE === 'gameplay' ? 'gameplay' : 'title',
    gameplay: result.gameplay,
    canvasCount: a.canvasCount || 0,
    threeRevision: a.revision || null,
    consoleErrorCount: consoleErrors.length,
    threeWarningCount: threeWarnings.length,
    flatShadingWarningCount: flatShading.length,
    logErrorCount: result.logErrors.length,
    exceptions: result.exceptions,
    samples: {
      threeWarnings: threeWarnings.slice(0, 2).map((w) => w.text),
      consoleErrors: consoleErrors.slice(0, 3).map((e) => e.text),
      logErrors: result.logErrors.slice(0, 3).map((e) => e.text),
    },
    screenshot: result.shot,
    asserts: { canvasExists: !!a.canvasExists, webgl: webglOk, threeR128: !!a.threeR128, titleNonEmpty },
    attempt: { index: attemptIndex, browser, flags: usedFlags },
    durationMs: Date.now() - t0,
  };
  console.log(JSON.stringify(summary));
  clearTimeout(guard);
  process.exit(pass ? 0 : 1);
})().catch((e) => {
  console.log(JSON.stringify({ fatal: e.message }));
  process.exit(1);
});
