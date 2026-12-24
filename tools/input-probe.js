#!/usr/bin/env node
'use strict';
/*
 * tools/input-probe.js — 零依赖输入探针 (Node 内置 WebSocket 直谈 CDP)
 *
 * 针对 INPUT 审计 backlog S0-S6 的场景断言工具。复用 smoke.js 的
 * 静态服务器/浏览器阶梯/CDP 模式, 但驱动方式不同: 用 CDP
 * Input.dispatchKeyEvent / Input.dispatchMouseEvent 合成键鼠事件,
 * 断言游戏全局状态 (state/MODE/pod/FL/wingCmd/joy/... 均为顶层 var,
 * 经 window 可读)。
 *
 * 场景:
 *   S0  CDP 经验验证: autoRepeat/repeat 参数是否使页面 e.repeat===true;
 *       dispatchMouseEvent 的 movementX/movementY 是否透传 (pointer lock 用)。
 *   S1  重复键守卫生: 每键 1×keyDown(repeat:false)+3×keyDown(repeat:true)+keyUp,
 *       断言目标 toggle 恰好触发 1 次 (函数 spy 计数 / 属性 setter 计数)。
 *       期望修复前 FAIL (每键触发 4 次)。
 *   S2  吊舱变焦范围: KeyV 入吊舱, KeyZ×20 → pod.fov 应钳制 24 (文档 24~45);
 *       KeyX×30 → 应钳制 45。修复前 Z/X 钳 22..32 → FAIL。
 *   S3  标题屏按键泄漏: 标题态 dispatch KeyV/KeyN/Digit4/Digit5 → startGame,
 *       断言 pod.on===false, FL.assist===false, wingCmd.mode==='follow'。
 *       注: c3a628a 已在 resetGame 清理 pod/wingCmd, 此项可能部分通过;
 *       FL.assist 未清理 → 仍应 FAIL。附加对照: 开局后 KeyV 生效。
 *   S4  toMenu 键盘重启: 进 FAF → Esc 暂停 → btnQuit → toMenu;
 *       断言 MODE==='title' (修复前 'faf' → FAIL), 标题态 KeyF 不改 mouseAim,
 *       Enter 能重新开局 (state==='playing')。
 *   S5  blur/visibilitychange 清键: 置 joy/abHeld/keys/fireHeld/flareHeld,
 *       派发 blur (及 hidden 态 visibilitychange), 断言全部清零。
 *       修复前 joy/abHeld 不清 → FAIL。
 *   S6 灵敏度钳制: localStorage inkraid_opts sens=99 → 重载 → gameOpts.sens
 *       应钳到 2.5 (修复前 99 → FAIL)。
 *
 * CLI: node tools/input-probe.js [--scenario S1,S2] [--start] [--keep-open]
 *   --scenario  逗号分隔过滤 (默认全部; S0 总在最前)
 *   --start     调试用: 启动后点击 btnStart 进入游玩即停 (不跑场景)
 *   --keep-open 结束时不关浏览器/服务器 (调试)
 * 退出码: 所选场景全过 → 0, 否则 1。stdout 每场景一行 JSON + 末行 summary。
 * 环境变量: PROBE_TIMEOUT_MS (单场景, 默认 45000) PROBE_BOOT_MS (默认 30000)
 */
const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawn, execSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..');
const SCRATCH = fs.mkdtempSync(path.join(os.tmpdir(), 'yukikaze-probe-'));
const NOTE = (...a) => process.stderr.write(a.join(' ') + '\n');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const SCENARIO_TIMEOUT = Number(process.env.PROBE_TIMEOUT_MS || 45000);
const BOOT_TIMEOUT = Number(process.env.PROBE_BOOT_MS || 30000);

// ---------- 1. 静态服务器 (与 smoke.js 同模式) ----------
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

// ---------- 2. 浏览器定位与启动 (与 smoke.js 同阶梯 + linux --no-sandbox) ----------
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
    let opened = false;
    ws.addEventListener('open', () => { opened = true; resolve(api); });
    ws.addEventListener('error', () => reject(new Error('websocket error connecting to ' + wsUrl)));
    ws.addEventListener('close', (e) => { if (ws.readyState >= 2 && pending.size === 0 && !opened) reject(new Error('websocket closed before open: ' + (e.reason || ''))); });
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

// ---------- 4. 键码表 (code → key/vk) ----------
const VK = {
  Space: 32, Tab: 9, Backquote: 192, Enter: 13, Escape: 27,
  ArrowUp: 38, ArrowDown: 40, ArrowLeft: 37, ArrowRight: 39,
  ShiftLeft: 160, ShiftRight: 161, ControlLeft: 162, ControlRight: 163,
  AltLeft: 164, AltRight: 165,
};
const KEY_NAME = { Space: ' ', Tab: 'Tab', Backquote: '`', Enter: 'Enter', Escape: 'Escape' };
function keyInfo(code) {
  if (VK[code] !== undefined) return { key: KEY_NAME[code] || code, vk: VK[code] };
  const m = /^Key([A-Z])$/.exec(code);
  if (m) return { key: m[1].toLowerCase(), vk: m[1].charCodeAt(0) };
  const d = /^Digit(\d)$/.exec(code);
  if (d) return { key: d[1], vk: 48 + Number(d[1]) };
  const n = /^Numpad(\d)$/.exec(code);
  if (n) return { key: n[1], vk: 96 + Number(n[1]) };
  return { key: code, vk: 0 };
}

// ---------- 5. 会话封装 ----------
function makeSession(cdp, sessionId, url) {
  const S = (method, params) => cdp.send(method, params, sessionId);

  async function evalExpr(expression) {
    const r = await S('Runtime.evaluate', { expression, returnByValue: true });
    if (r.exceptionDetails) {
      const d = r.exceptionDetails;
      const ex = d.exception ? (d.exception.description || d.exception.value) : '';
      return { __error: String(d.description || d.text || ex || 'unknown').slice(0, 300) + (ex ? ' | ' + String(ex).slice(0, 200) : '') };
    }
    return r.result ? r.result.value : undefined;
  }
  async function waitFor(expr, timeout, what) {
    const t0 = Date.now();
    for (;;) {
      const v = await evalExpr(expr);
      if (v === true) return true;
      if (v && v.__error) throw new Error('waitFor ' + (what || expr) + ' error: ' + v.__error);
      if (Date.now() - t0 > timeout) throw new Error('waitFor timeout (' + (timeout / 1000) + 's): ' + (what || expr));
      await sleep(200);
    }
  }
  async function freshPage() {
    await S('Page.navigate', { url });
    await waitFor('!!(window.state!==undefined && window.MODE!==undefined && !!document.querySelector("canvas") && window.state==="menu")',
      BOOT_TIMEOUT, 'boot to title');
  }
  async function waitState(s, timeout) {
    await waitFor('window.state===' + JSON.stringify(s), timeout || 15000, 'state===' + s);
  }
  async function clickBtn(id) {
    const r = await evalExpr('(function(){var b=document.getElementById(' + JSON.stringify(id) + ');if(!b)return "missing";b.click();return "clicked";})()');
    if (r !== 'clicked') throw new Error('clickBtn ' + id + ': ' + r);
    await sleep(120);
  }

  // --- 键事件原语 ---
  async function keyDown(code, opts) {
    opts = opts || {};
    const ki = keyInfo(code);
    await S('Input.dispatchKeyEvent', {
      type: opts.type || 'keyDown',
      code, key: ki.key,
      windowsVirtualKeyCode: ki.vk, nativeVirtualKeyCode: ki.vk,
      autoRepeat: !!opts.repeat,
      repeat: !!opts.repeat,          // 双写: 经验验证哪个参数生效 (S0)
      modifiers: opts.modifiers || 0,
    });
  }
  async function keyUp(code) { await keyDown(code, { type: 'keyUp' }); }
  // 一次"按住": 1×fresh + N×repeat + keyUp
  async function tapHold(code, repeats) {
    await keyDown(code, { repeat: false });
    for (let i = 0; i < (repeats === undefined ? 3 : repeats); i++) { await keyDown(code, { repeat: true }); await sleep(12); }
    await keyUp(code);
    await sleep(15);
  }
  async function tap(code) { await keyDown(code, { repeat: false }); await keyUp(code); await sleep(15); }

  // --- 鼠标事件原语 ---
  async function mouse(type, opts) {
    opts = opts || {};
    await S('Input.dispatchMouseEvent', {
      type,
      x: opts.x === undefined ? 640 : opts.x,
      y: opts.y === undefined ? 400 : opts.y,
      button: opts.button || 'none',
      buttons: opts.buttons || 0,
      clickCount: opts.clickCount || 0,
      modifiers: opts.modifiers || 0,
      ...(opts.movementX !== undefined ? { movementX: opts.movementX } : {}),
      ...(opts.movementY !== undefined ? { movementY: opts.movementY } : {}),
    });
  }

  // evaluate 合成 mousemove: CDP dispatchMouseEvent 的 movementX/Y 在本环境不透传
  // (S0 实测), 页面 mouse-look 读 e.movementX → 用 MouseEvent 构造器兜底 (isTrusted=false,
  // 游戏处理器不检查 isTrusted)。
  async function mouseMoveEval(movementX, movementY) {
    const r = await evalExpr('(function(){window.dispatchEvent(new MouseEvent("mousemove",{movementX:' + movementX +
      ',movementY:' + movementY + ',bubbles:true}));return "ok";})()');
    if (r && r.__error) throw new Error('mouseMoveEval: ' + r.__error);
  }

  // --- 状态读取 ---
  const STATE_EXPR = '(function(){return {' +
    'state:window.state,MODE:window.MODE,' +
    'hudVisible:window.hudVisible,' +
    'pod:{on:!!(window.pod&&window.pod.on),cam:!!(window.pod&&window.pod.cam),fov:window.pod&&window.pod.fov},' +
    'plLocked:window.plLocked,mouseAim:{on:!!(window.mouseAim&&window.mouseAim.on)},' +
    'keys:{KeyW:!!(window.keys&&window.keys.KeyW),ShiftLeft:!!(window.keys&&window.keys.ShiftLeft)},' +
    'fireHeld:window.fireHeld,flareHeld:window.flareHeld,abHeld:window.abHeld,' +
    'joy:{id:(window.joy&&window.joy.id===undefined)?null:window.joy&&window.joy.id,dx:window.joy&&window.joy.dx,dy:window.joy&&window.joy.dy},' +
    'FL:{assist:!!(window.FL&&window.FL.assist)},' +
    'wingCmd:{mode:window.wingCmd&&window.wingCmd.mode},' +
    'gameOpts:{sens:window.gameOpts&&window.gameOpts.sens,invertY:window.gameOpts?window.gameOpts.invertY:null},' +
    'rescueT:window.rescueT,' +
    'mslTarget:window.mslTarget?(window.mslTarget.type||"obj"):null' +
    '};})()';
  async function readState() {
    const v = await evalExpr(STATE_EXPR);
    if (v && v.__error) throw new Error('readState: ' + v.__error);
    return v;
  }

  // --- 函数 spy (计数 window 上的全局函数调用) ---
  async function installSpies(names) {
    const r = await evalExpr('(function(){window.__spy=window.__spy||{};window.__spyOrig=window.__spyOrig||{};' +
      'var names=' + JSON.stringify(names) + ';' +
      'names.forEach(function(n){if(!(n in window.__spyOrig))window.__spyOrig[n]=window[n];' +
      'window.__spy[n]=0;window[n]=function(){window.__spy[n]++;return window.__spyOrig[n].apply(this,arguments);};});' +
      'return "ok";})()');
    if (r !== 'ok') throw new Error('installSpies: ' + r);
  }
  async function readSpies() {
    const v = await evalExpr('JSON.parse(JSON.stringify(window.__spy||{}))');
    return v && !v.__error ? v : {};
  }
  async function restoreSpies() {
    await evalExpr('(function(){for(var n in window.__spyOrig){window[n]=window.__spyOrig[n];}window.__spyOrig={};return "ok";})()');
  }

  // --- 属性 setter 计数 (window 全局 var 或对象属性) ---
  async function countPropSet(objName, prop) {
    const r = await evalExpr('(function(){var o=' + objName + ';' +
      'if(o.__cntProp===' + JSON.stringify(prop) + ')return o.__cnt;' +
      'var v=o[' + JSON.stringify(prop) + '],n=0;o.__cntProp=' + JSON.stringify(prop) + ';o.__cnt=0;' +
      'Object.defineProperty(o,' + JSON.stringify(prop) + ',{configurable:true,enumerable:true,' +
      'get:function(){return v;},set:function(x){v=x;n++;o.__cnt=n;}});return 0;})()');
    if (r && r.__error) throw new Error('countPropSet ' + objName + '.' + prop + ': ' + r.__error);
    return 0; // 基线已装好; 后续用 readPropCount
  }
  async function readPropCount(objName, prop) {
    const v = await evalExpr('(' + objName + '.__cnt||0)');
    return (typeof v === 'number' && !v.__error) ? v : 0;
  }
  async function restoreProp(objName, prop) {
    await evalExpr('(function(){var o=' + objName + ';var d=Object.getOwnPropertyDescriptor(o,' + JSON.stringify(prop) + ');' +
      'if(d&&d.set){var v=d.get?d.get():o.__cur;Object.defineProperty(o,' + JSON.stringify(prop) + ',{configurable:true,enumerable:true,writable:true,value:v});}return "ok";})()');
  }

  return { S, evalExpr, waitFor, freshPage, waitState, clickBtn, keyDown, keyUp, tapHold, tap, mouse, mouseMoveEval, readState, installSpies, readSpies, restoreSpies, countPropSet, readPropCount, restoreProp };
}

// ---------- 6. 场景 ----------
const SCENARIOS = {
  // CDP 经验验证: e.repeat 透传 + movementX/Y 透传
  async S0(sess) {
    const failures = [];
    const observed = {};
    await sess.evalExpr('(function(){window.__kd=null;window.__mm=null;' +
      'window.addEventListener("keydown",function(e){window.__kd={code:e.code,repeat:e.repeat,isTrusted:e.isTrusted};},true);' +
      'window.addEventListener("mousemove",function(e){window.__mm={x:e.movementX,y:e.movementY};},true);' +
      'return "ok";})()');
    // 先试 autoRepeat:true (mouse/keyDown 原语已双写 repeat+autoRepeat)
    await sess.keyDown('KeyH', { repeat: true });
    await sess.keyUp('KeyH');
    observed.afterAutoRepeatParam = await sess.evalExpr('window.__kd');
    // 再试仅 repeat 参数 (单独发送验证哪个生效)
    await sess.evalExpr('window.__kd=null;"ok"');
    const ki = keyInfo('KeyH');
    await sess.S('Input.dispatchKeyEvent', { type: 'keyDown', code: 'KeyH', key: ki.key, windowsVirtualKeyCode: ki.vk, nativeVirtualKeyCode: ki.vk, repeat: true });
    await sess.S('Input.dispatchKeyEvent', { type: 'keyUp', code: 'KeyH', key: ki.key, windowsVirtualKeyCode: ki.vk, nativeVirtualKeyCode: ki.vk });
    observed.afterRepeatParamOnly = await sess.evalExpr('window.__kd');
    // movementX/Y 透传: (a) CDP dispatchMouseEvent; (b) evaluate 合成 MouseEvent 兜底
    await sess.evalExpr('window.__mm=null;"ok"');
    await sess.mouse('mouseMoved', { x: 640, y: 400, movementX: 123, movementY: -45 });
    observed.movementCdp = await sess.evalExpr('window.__mm');
    await sess.evalExpr('window.__mm=null;"ok"');
    await sess.evalExpr('(function(){window.dispatchEvent(new MouseEvent("mousemove",{movementX:123,movementY:-45,bubbles:true}));return "ok";})()');
    observed.movementSynthetic = await sess.evalExpr('window.__mm');
    const repOk = !!(observed.afterAutoRepeatParam && observed.afterAutoRepeatParam.repeat === true) ||
      !!(observed.afterRepeatParamOnly && observed.afterRepeatParamOnly.repeat === true);
    observed.repeatPropagates = repOk;
    observed.repeatParamName = (observed.afterAutoRepeatParam && observed.afterAutoRepeatParam.repeat === true) ? 'autoRepeat' :
      (observed.afterRepeatParamOnly && observed.afterRepeatParamOnly.repeat === true) ? 'repeat' : 'none';
    observed.movementCdpWorks = !!(observed.movementCdp && observed.movementCdp.x === 123);
    observed.movementSyntheticWorks = !!(observed.movementSynthetic && observed.movementSynthetic.x === 123);
    if (!repOk) failures.push('CDP repeat 参数未使 e.repeat===true (autoRepeat/repeat 均试过): ' + JSON.stringify(observed));
    if (!observed.movementSyntheticWorks) failures.push('合成 MouseEvent 也未透传 movementX: ' + JSON.stringify(observed.movementSynthetic));
    return { failures, observed };
  },

  // 重复键守卫: 每键 1 fresh + 3 repeat, 断言 toggle 恰好 1 次。
  // 计数手段: (a) 函数 spy (window 赋值替换 — 页面全局 var 均 configurable:false,
  //   defineProperty 不可用, S0 阶段实测); (b) KeyH/KeyN 为内联 toggle 无函数可 spy,
  //   改用 addTextP 消息过滤计数 (HUD 显示/隐藏、辅助回正/自由专家姿态)。
  async S1(sess) {
    const failures = [];
    await sess.clickBtn('btnStart');
    await sess.waitState('playing');
    // 玩家长时间无输入会被 JAM 击坠 → state='over' 吞掉后续分支（S1 首跑 KeyX 0 次的噪声源）。
    // inv>0 阻断全部伤害路径（hurtPlayer/bullet/missile/collide 均检 inv）；dt 衰减下覆盖整个场景。
    await sess.evalExpr('(function(){player.inv=1e6;player.hp=player.hpMax;player.shield=player.shieldMax;return "ok";})()');
    const spies = ['togglePhotoCam', 'toggleObsCam', 'togglePod', 'tgtCamToggle', 'cycleLock',
      'dkSummon', 'autorunToggle', 'b4Toggle', 'yukiToggle', 'togglePause', 'addTextP'];
    await sess.installSpies(spies);
    await sess.evalExpr('(function(){window.__textSpy={hud:0,assist:0};' +
      'var o=window.__spyOrig?window.__spyOrig.addTextP:window.addTextP;' +
      'window.__textOrig=o;' +
      'window.addTextP=function(a){try{var s=String(a==null?"":a);' +
      'if(s.indexOf("HUD 显示")===0||s.indexOf("HUD 隐藏")===0)window.__textSpy.hud++;' +
      'else if(s.indexOf("辅助回正")===0||s.indexOf("自由专家姿态")===0)window.__textSpy.assist++;' +
      '}catch(e){}return o.apply(this,arguments);};return "ok";})()');
    const readTextSpy = async () => (await sess.evalExpr('JSON.parse(JSON.stringify(window.__textSpy||{}))')) || {};
    // 子测试: [code, spy 函数名 | text 键]
    const cases = [
      ['KeyH', 'text:hud'],
      ['KeyP', 'spy:togglePhotoCam'],
      ['KeyO', 'spy:toggleObsCam'],
      ['KeyV', 'spy:togglePod'],
      ['KeyN', 'text:assist'],
      ['KeyT', 'spy:tgtCamToggle'],
      ['Tab', 'spy:cycleLock'],
      ['Backquote', 'spy:dkSummon'],
      ['KeyG', 'spy:autorunToggle'],
      ['KeyB', 'spy:b4Toggle'],
      ['KeyX', 'spy:yukiToggle'],
      ['Escape', 'spy:togglePause'],
    ];
    for (const [code, kind] of cases) {
      const [t, target] = kind.split(':');
      let before, after;
      if (t === 'spy') before = (await sess.readSpies())[target] || 0;
      else before = (await readTextSpy())[target] || 0;
      // KeyX 双重身份：吊舱缩小时 (pod.cam 时) 被变焦分支吞掉，否则才是雪风 yukiToggle。
      // 前面 KeyV/KeyT/KeyG 子测试会把 pod.cam 置位（自动驾驶亦可开吊舱）→ 测量前归零。
      if (code === 'KeyX') await sess.evalExpr('(function(){pod.on=false;pod.cam=false;return "ok";})()');
      await sess.tapHold(code, 3);
      if (t === 'spy') after = (await sess.readSpies())[target] || 0;
      else after = (await readTextSpy())[target] || 0;
      const delta = after - before;
      if (delta !== 1) failures.push(code + ' (' + kind + '): 触发 ' + delta + ' 次, 期望恰好 1 次 (e.repeat 守卫缺失?)');
      await sleep(30);
    }
    // Escape 子测试可能把状态打到 paused → 归位
    const st = await sess.readState();
    if (st.state !== 'playing') { await sess.tap('Escape'); await sess.waitState('playing'); }
    await sess.evalExpr('(function(){if(window.__textOrig)window.addTextP=window.__textOrig;return "ok";})()');
    await sess.restoreSpies();
    return { failures };
  },

  // 吊舱变焦范围: Z/X 应钳 24..45 (文档+滚轮一致)
  async S2(sess) {
    const failures = [];
    await sess.clickBtn('btnStart');
    await sess.waitState('playing');
    await sess.evalExpr('(function(){player.inv=1e6;return "ok";})()');
    await sess.tap('KeyV');                       // 入吊舱: pod.on/cam=true, fov=28
    let st = await sess.readState();
    if (!st.pod.cam) failures.push('前置: KeyV 后 pod.cam=' + st.pod.cam + ' (期望 true)');
    const fov0 = st.pod.fov;
    for (let i = 0; i < 20; i++) { await sess.keyDown('KeyZ', { repeat: false }); await sess.keyUp('KeyZ'); }
    await sleep(30);
    st = await sess.readState();
    const fovZ = st.pod.fov;
    if (fovZ !== 24) failures.push('KeyZ×20 (自 fov=' + fov0 + '): pod.fov=' + fovZ + ', 期望钳制 24 (文档 24~45)');
    for (let i = 0; i < 30; i++) { await sess.keyDown('KeyX', { repeat: false }); await sess.keyUp('KeyX'); }
    await sleep(30);
    st = await sess.readState();
    const fovX = st.pod.fov;
    if (fovX !== 45) failures.push('KeyX×30 (自 fov=' + fovZ + '): pod.fov=' + fovX + ', 期望钳制 45');
    return { failures, observed: { fov0, fovZ, fovX } };
  },

  // 标题屏按键泄漏: 标题态 toggle 键不得漏进对局 (或 resetGame 兜底清理)
  async S3(sess) {
    const failures = [];
    // 此时应为全新标题 (freshPage 后)
    let st = await sess.readState();
    if (st.state !== 'menu') failures.push('前置: state=' + st.state + ' (期望 menu)');
    const baseAssist = st.FL.assist, baseWing = st.wingCmd.mode, basePod = st.pod.on;
    await sess.tap('KeyV');
    await sess.tap('KeyN');
    await sess.tap('Digit4');
    await sess.tap('Digit5');
    const mid = await sess.readState();
    NOTE('S3 title-state after taps: pod.on=' + mid.pod.on + ' FL.assist=' + mid.FL.assist + ' wingCmd=' + mid.wingCmd.mode);
    await sess.clickBtn('btnStart');
    await sess.waitState('playing');
    st = await sess.readState();
    if (st.pod.on !== false) failures.push('开局后 pod.on=' + st.pod.on + ' (期望 false; 标题 KeyV 泄漏)');
    if (st.FL.assist !== baseAssist) failures.push('开局后 FL.assist=' + st.FL.assist + ' (期望保持 ' + baseAssist + '; 标题 KeyN 泄漏)');
    if (st.wingCmd.mode !== baseWing) failures.push('开局后 wingCmd.mode=' + st.wingCmd.mode + ' (期望 ' + baseWing + '; 标题 Digit4/5 泄漏)');
    // 对照: 对局中按键确实生效
    await sess.tap('KeyV');
    st = await sess.readState();
    if (st.pod.on !== true) failures.push('对照失败: 对局中 KeyV 未开启吊舱 (pod.on=' + st.pod.on + ') — 按键通路本身异常');
    return { failures, observed: { baseAssist, baseWing, basePod, mid: { pod: mid.pod.on, assist: mid.FL.assist, wing: mid.wingCmd.mode } } };
  },

  // toMenu 后 MODE 复位 + 标题键盘重启
  async S4(sess) {
    const failures = [];
    const hasFaf = await sess.evalExpr('!!document.getElementById("btnFaf")');
    if (hasFaf !== true) { failures.push('前置: 标题无 #btnFaf'); return { failures }; }
    await sess.clickBtn('btnFaf');
    await sess.waitState('playing');
    let st = await sess.readState();
    if (st.MODE !== 'faf') failures.push('前置: 进 FAF 后 MODE=' + st.MODE + ' (期望 faf)');
    await sess.tap('Escape');                     // 暂停
    await sess.waitState('paused');
    await sess.clickBtn('btnQuit');               // toMenu
    await sleep(200);
    st = await sess.readState();
    if (st.state !== 'menu') failures.push('toMenu 后 state=' + st.state + ' (期望 menu)');
    if (st.MODE !== 'title') failures.push('toMenu 后 MODE=' + st.MODE + ' (期望 title; toMenu 未复位 MODE)');
    // 标题态 KeyF 不应改 mouseAim (修复前 FAF 分支无 state 守卫)
    const aim0 = st.mouseAim.on;
    await sess.tap('KeyF');
    st = await sess.readState();
    if (st.mouseAim.on !== aim0) failures.push('标题态 KeyF 把 mouseAim.on 从 ' + aim0 + ' 改到 ' + st.mouseAim.on + ' (期望不变)');
    // Enter 键盘重启
    await sess.tap('Enter');
    await sleep(300);
    st = await sess.readState();
    if (st.state !== 'playing') failures.push('标题态 Enter 后 state=' + st.state + ' (期望 playing; MODE 泄漏阻断键盘重启?)');
    return { failures };
  },

  // blur / visibilitychange 清键完整性 (joy + abHeld)
  async S5(sess) {
    const failures = [];
    await sess.clickBtn('btnStart');
    await sess.waitState('playing');
    const setup = '(function(){joy.id=7;joy.bx=100;joy.by=100;joy.dx=0.5;joy.dy=-0.3;' +
      'abHeld=true;keys["KeyW"]=true;keys["ShiftLeft"]=true;fireHeld=true;flareHeld=true;return "ok";})()';
    // --- blur ---
    await sess.evalExpr(setup);
    await sess.evalExpr('window.dispatchEvent(new Event("blur"));"ok"');
    let st = await sess.readState();
    const chk = (cond, msg) => { if (!cond) failures.push(msg); };
    chk(st.joy.id === null, 'blur 后 joy.id=' + st.joy.id + ' (期望 null)');
    chk(st.joy.dx === 0 && st.joy.dy === 0, 'blur 后 joy.dx/dy=' + st.joy.dx + '/' + st.joy.dy + ' (期望 0/0)');
    chk(st.abHeld === false, 'blur 后 abHeld=' + st.abHeld + ' (期望 false)');
    chk(!st.keys.KeyW && !st.keys.ShiftLeft, 'blur 后 keys 未清 (KeyW=' + st.keys.KeyW + ')');
    chk(st.fireHeld === false && st.flareHeld === false, 'blur 后 fireHeld/flareHeld 未清');
    // --- visibilitychange (hidden=true) ---
    await sess.evalExpr(setup);
    await sess.evalExpr('(function(){Object.defineProperty(document,"hidden",{configurable:true,get:function(){return true;}});' +
      'document.dispatchEvent(new Event("visibilitychange"));' +
      'Object.defineProperty(document,"hidden",{configurable:true,get:function(){return false;}});return "ok";})()');
    st = await sess.readState();
    chk(st.joy.id === null, 'visibilitychange(hidden) 后 joy.id=' + st.joy.id + ' (期望 null)');
    chk(st.abHeld === false, 'visibilitychange(hidden) 后 abHeld=' + st.abHeld + ' (期望 false)');
    return { failures };
  },

  // 灵敏度持久化钳制
  async S6(sess, url) {
    const failures = [];
    await sess.evalExpr('(function(){localStorage.setItem("inkraid_opts",JSON.stringify({sens:99,vol:0.6,diff:"normal",hud:true}));return "ok";})()');
    await sess.S('Page.navigate', { url });
    await sess.waitFor('!!(window.gameOpts!==undefined && !!document.querySelector("canvas"))', BOOT_TIMEOUT, 'boot after reload');
    const st = await sess.readState();
    const sens = st.gameOpts.sens;
    if (sens !== 2.5) failures.push('localStorage sens=99 重载后 gameOpts.sens=' + sens + ' (期望钳制 2.5)');
    // 下限侧
    await sess.evalExpr('(function(){localStorage.setItem("inkraid_opts",JSON.stringify({sens:0.01,vol:0.6,diff:"normal",hud:true}));return "ok";})()');
    await sess.S('Page.navigate', { url });
    await sess.waitFor('!!(window.gameOpts!==undefined && !!document.querySelector("canvas"))', BOOT_TIMEOUT, 'boot after reload 2');
    const st2 = await sess.readState();
    if (st2.gameOpts.sens !== 0.5) failures.push('localStorage sens=0.01 重载后 gameOpts.sens=' + st2.gameOpts.sens + ' (期望钳制 0.5)');
    return { failures };
  },
};

// ---------- 7. 主流程 ----------
(async () => {
  const args = process.argv.slice(2);
  const keepOpen = args.includes('--keep-open');
  let filter = null;
  const si = args.findIndex((a) => a === '--scenario');
  if (si >= 0) filter = (args[si + 1] || '').split(',').map((s) => s.trim().toUpperCase()).filter(Boolean);
  else {
    const eq = args.find((a) => a.startsWith('--scenario='));
    if (eq) filter = eq.slice('--scenario='.length).split(',').map((s) => s.trim().toUpperCase()).filter(Boolean);
  }
  const startOnly = args.includes('--start');

  const t0 = Date.now();
  const guard = setTimeout(() => { console.log(JSON.stringify({ fatal: 'global timeout', ms: Date.now() - t0 })); process.exit(1); }, 300000);

  const { server, port } = await serve();
  const url = `http://127.0.0.1:${port}/index.html`;
  const browser = findBrowser();
  if (!browser) { console.log(JSON.stringify({ fatal: 'no browser found (tried Edge/Chrome paths)' })); process.exit(1); }
  NOTE('browser: ' + browser);

  let result = null, usedFlags = null, cdp = null, proc = null, sessionId = null;
  for (let i = 0; i < ATTEMPTS.length; i++) {
    const flags = ATTEMPTS[i];
    NOTE(`attempt ${i + 1}/${ATTEMPTS.length}: ${flags.join(' ')}`);
    try {
      const l = await launch(browser, flags);
      proc = l.proc;
      cdp = await connect(l.wsUrl);
      const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank' });
      const att = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
      sessionId = att.sessionId;
      const sess = makeSession(cdp, sessionId, url);
      await sess.S('Runtime.enable'); await sess.S('Page.enable');
      await sess.freshPage();
      result = { sess, flags };
      break;
    } catch (e) {
      NOTE(`attempt ${i + 1} failed: ${e.message}`);
      try { if (cdp) await cdp.send('Browser.close').catch(() => {}); } catch { /* noop */ }
      result = null;
    }
  }
  if (!result) { console.log(JSON.stringify({ fatal: 'all launch attempts failed' })); clearTimeout(guard); process.exit(1); }
  const sess = result.sess;
  NOTE('booted: ' + result.flags.join(' '));

  if (startOnly) {
    await sess.clickBtn('btnStart');
    await sess.waitState('playing');
    NOTE('--start: playing; state dumped');
    console.log(JSON.stringify({ start: true, state: await sess.readState() }));
  } else {
    const order = ['S0', 'S1', 'S2', 'S3', 'S4', 'S5', 'S6'];
    const selected = filter && filter.length ? order.filter((s) => filter.includes(s)) : order;
    if (!selected.length) { console.log(JSON.stringify({ fatal: 'no valid scenarios; known: ' + order.join(',') })); process.exit(1); }
    let allPass = true;
    for (const name of selected) {
      const fn = SCENARIOS[name];
      const tS = Date.now();
      let out;
      try {
        if (name !== 'S6') await sess.freshPage();   // S6 自行管理导航
        const r = await Promise.race([
          fn(sess, url),
          sleep(SCENARIO_TIMEOUT).then(() => { throw new Error('scenario timeout ' + SCENARIO_TIMEOUT + 'ms'); }),
        ]);
        out = { name, pass: r.failures.length === 0, failures: r.failures, observed: r.observed || null };
      } catch (e) {
        out = { name, pass: false, failures: ['EXCEPTION: ' + e.message], observed: null };
      }
      out.durationMs = Date.now() - tS;
      allPass = allPass && out.pass;
      console.log(JSON.stringify(out));
    }
    console.log(JSON.stringify({ summary: true, allPass, durationMs: Date.now() - t0 }));
    clearTimeout(guard);
    if (keepOpen) { NOTE('--keep-open: browser+server left running'); }
    else {
      try { await cdp.send('Browser.close'); } catch { /* noop */ }
      cdp.close(); server.close();
      await sleep(200);
      if (proc && !proc.killed) proc.kill();
    }
    process.exit(allPass ? 0 : 1);
  }

  if (!keepOpen) {
    try { await cdp.send('Browser.close'); } catch { /* noop */ }
    cdp.close(); server.close();
    await sleep(200);
    if (proc && !proc.killed) proc.kill();
  }
  clearTimeout(guard);
  process.exit(0);
})().catch((e) => {
  console.log(JSON.stringify({ fatal: e.message }));
  process.exit(1);
});
