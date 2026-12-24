#!/usr/bin/env node
'use strict';
/*
 * tools/check.js — 零依赖结构校验 (node tools/check.js)
 *
 * 校验 index.html + three.min.js 的以下不变量:
 *   [1] SYNTAX      每个内联 <script> 块经 vm.Script 编译(不执行)通过
 *   [2a] ASSETS     所有 <script src>/<link href>/<img src> 均为相对/内联引用且文件存在
 *   [2b] NETWORK    内联脚本无代码级 fetch(/XMLHttpRequest/import(/require(/new Worker(/sendBeacon
 *   [3] THREE PIN   three.min.js REVISION === "128" 且 ./three.min.js 恰被引用一次
 *   [4] LINE ENDINGS index.html / three.min.js 无 CRLF (.gitattributes 钉死 LF)
 *   [5] GUARDS      回归守卫: 代码上下文 flatShading:/.flatShading= 为 0;
 *                   block#2 含 function collide(dt); uplink: upState 存在且
 *                   drawTacticalHUD 体内无残留 D.link === 比较
 *
 * 退出码: 任一 FAIL -> 1, 否则 0 (WARN 不致失败)。
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '..');
const HTML_PATH = path.join(ROOT, 'index.html');
const THREE_PATH = path.join(ROOT, 'three.min.js');

// ---- 词法状态 ----
const CODE = 0, LC = 1, BC = 2, SQ = 3, DQ = 4, TPL = 5, REGEX = 6;
const REGEX_KEYWORDS = new Set(['return', 'typeof', 'instanceof', 'new', 'delete', 'void', 'case', 'do', 'else', 'yield', 'await']);

function getPrevWord(s, i) {
  let j = i - 1;
  while (j >= 0 && /\s/.test(s[j])) j--;
  const end = j;
  while (j >= 0 && /[A-Za-z0-9_$]/.test(s[j])) j--;
  return s.slice(j + 1, end + 1);
}
function isRegexStart(prevSig, s, i) {
  if (prevSig === '' || prevSig === '\n') return true;
  if ('([{,;:=!&|?+-*%~^<>'.includes(prevSig)) return true;
  if (/[A-Za-z0-9_$]/.test(prevSig)) return REGEX_KEYWORDS.has(getPrevWord(s, i));
  return false; // 之后为 ) ] 数字 等 -> 除法
}

// 单遍扫描, 返回每字符词法状态 (Uint8Array)。用于区分 代码/注释/字符串/正则。
function computeStates(s) {
  const n = s.length;
  const st = new Uint8Array(n); // 默认 CODE
  const stack = [{ ret: 'code', top: true, brace: 0 }];
  let mode = 'code';
  let prevSig = '';
  let i = 0;
  while (i < n) {
    const c = s[i];
    if (mode === 'lc') {
      st[i] = LC;
      if (c === '\n') mode = 'code';
      i++; continue;
    }
    if (mode === 'bc') {
      st[i] = BC;
      if (c === '*' && s[i + 1] === '/') { st[i + 1] = BC; i += 2; mode = 'code'; prevSig = '/'; continue; }
      i++; continue;
    }
    if (mode === 'sq' || mode === 'dq') {
      const q = mode === 'sq' ? "'" : '"';
      const state = mode === 'sq' ? SQ : DQ;
      st[i] = state;
      if (c === '\\') { st[i + 1] = state; i += 2; continue; }
      if (c === q) { i++; mode = 'code'; prevSig = q; continue; }
      i++; continue;
    }
    if (mode === 'tpl') {
      st[i] = TPL;
      if (c === '\\') { st[i + 1] = TPL; i += 2; continue; }
      if (c === '`') { i++; mode = 'code'; prevSig = '`'; continue; }
      if (c === '$' && s[i + 1] === '{') {
        st[i] = TPL; st[i + 1] = TPL; i += 2;
        stack.push({ ret: 'tpl', top: false, brace: 0 }); mode = 'code'; prevSig = '{'; continue;
      }
      i++; continue;
    }
    // mode === 'code'
    if (c === ' ' || c === '\t' || c === '\r' || c === '\n') { if (c === '\n') prevSig = '\n'; i++; continue; }
    if (c === '/') {
      const d = s[i + 1];
      if (d === '/') { mode = 'lc'; st[i] = LC; i++; continue; }
      if (d === '*') { mode = 'bc'; st[i] = BC; st[i + 1] = BC; i += 2; continue; }
      if (isRegexStart(prevSig, s, i)) {
        let j = i + 1, inClass = false;
        st[i] = REGEX;
        while (j < n) {
          st[j] = REGEX;
          const rc = s[j];
          if (rc === '\\') { st[j + 1] = REGEX; j += 2; continue; }
          if (inClass) { if (rc === ']') inClass = false; }
          else { if (rc === '[') inClass = true; else if (rc === '/') break; }
          j++;
        }
        if (j < n) st[j] = REGEX;
        i = j + 1; mode = 'code'; prevSig = '/'; continue;
      }
      st[i] = CODE; prevSig = '/'; i++; continue; // 除法
    }
    if (c === "'") { mode = 'sq'; st[i] = SQ; prevSig = "'"; i++; continue; }
    if (c === '"') { mode = 'dq'; st[i] = DQ; prevSig = '"'; i++; continue; }
    if (c === '`') { mode = 'tpl'; st[i] = TPL; prevSig = '`'; i++; continue; }
    if (c === '{') { stack[stack.length - 1].brace++; st[i] = CODE; prevSig = '{'; i++; continue; }
    if (c === '}') {
      const f = stack[stack.length - 1];
      if (f.brace > 0) { f.brace--; st[i] = CODE; prevSig = '}'; i++; continue; }
      if (!f.top) { stack.pop(); mode = 'tpl'; st[i] = TPL; prevSig = '}'; i++; continue; }
      st[i] = CODE; prevSig = '}'; i++; continue; // 顶层 }
    }
    st[i] = CODE;
    prevSig = c;
    i++;
  }
  return st;
}

// ---- 工具 ----
function read(f) { return fs.readFileSync(f, 'utf8'); }
function classifyUrl(u) {
  if (!u) return { kind: 'empty' };
  const t = u.trim();
  if (/^data:/i.test(t)) return { kind: 'inline-data' };
  if (/^(blob:|about:)/i.test(t)) return { kind: 'inline' };
  if (t.startsWith('#')) return { kind: 'fragment' };
  if (t.startsWith('//')) return { kind: 'external', why: 'protocol-relative' };
  if (/^https?:\/\//i.test(t)) return { kind: 'external', why: t.split('/')[0] + ':' };
  if (/^[a-z][a-z0-9+.-]*:/i.test(t)) return { kind: 'external', why: t.split(':')[0] + ':' };
  return { kind: 'relative' };
}

const html = read(HTML_PATH);
const htmlLines = html.split('\n');
// 前缀换行计数, 便于 O(1) 求某字符索引所在 HTML 行号 (1-based)
const nlPrefix = new Int32Array(html.length + 1);
for (let i = 0; i < html.length; i++) nlPrefix[i + 1] = nlPrefix[i] + (html[i] === '\n' ? 1 : 0);
const lineOf = (idx) => nlPrefix[idx] + 1;

// 提取所有 <script> 块 (含带 src 的), 记录内容起始的 HTML 索引/行号。
const scriptRe = /<script\b([^>]*)>([\s\S]*?)<\/script>/gi;
const blocks = [];
let m;
while ((m = scriptRe.exec(html)) !== null) {
  const whole = m[0];
  const openEnd = whole.indexOf('>') + 1;         // <script ...> 结束位置(相对 whole)
  const contentStart = m.index + openEnd;          // 内容在 html 中的绝对索引
  const attrs = m[1] || '';
  const srcMatch = attrs.match(/\bsrc\s*=\s*("([^"]*)"|'([^']*)')/i);
  blocks.push({
    attrs,
    src: srcMatch ? (srcMatch[2] !== undefined ? srcMatch[2] : srcMatch[3]) : null,
    content: m[2],
    contentStart,
    contentStartLine: lineOf(contentStart),
    contentEndLine: lineOf(contentStart + m[2].length),
    htmlStartLine: lineOf(m.index),
  });
}
const inlineBlocks = blocks.filter(b => b.src === null);

// 去除全部 <script> 块后扫描 <link>/<img> (避免误匹配 JS 字符串里的标签样文本)
const htmlNoScripts = html.replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '');

// ============================ 检查 ============================
const results = []; // {id, label, status, detail}
function record(id, label, status, detail) { results.push({ id, label, status, detail: detail || '' }); }

// ---- [1] SYNTAX ----
{
  const lines = [];
  let fails = 0;
  for (let k = 0; k < inlineBlocks.length; k++) {
    const b = inlineBlocks[k];
    let status = 'PASS', err = '';
    try {
      new vm.Script(b.content, { filename: `index.html:inline#${k + 1}` });
    } catch (e) {
      status = 'FAIL'; fails++;
      err = (e && e.message) ? e.message.split('\n')[0] : String(e);
      const lm = /:(\d+)/.exec((e && e.stack) ? e.stack.split('\n')[0] : '');
      if (lm) err += ` @block-line ${lm[1]}`;
    }
    lines.push(`    block#${k + 1} html L${b.contentStartLine}-${b.contentEndLine}  ${status}${err ? '  ' + err : ''}`);
  }
  record('1', `SYNTAX  (${inlineBlocks.length} inline <script> blocks)`, fails ? 'FAIL' : 'PASS', lines.join('\n'));
}

// ---- [2a] ASSETS ----
{
  const refs = []; // {tag, url, htmlLine}
  // script src (块开头标签所在 HTML 行)
  for (const b of blocks) {
    if (b.src != null) refs.push({ tag: 'script src', url: b.src, htmlLine: b.htmlStartLine });
  }
  // link href / img src (在非 script 区域)
  const linkRe = /<link\b[^>]*>/gi; let lm2;
  while ((lm2 = linkRe.exec(htmlNoScripts)) !== null) {
    const am = lm2[0].match(/\bhref\s*=\s*(?:"([^"]*)"|'([^']*)')/i);
    if (am) {
      const url = am[1] !== undefined ? am[1] : am[2];
      // 行号: 在原始 html 中定位该 link 标签起始
      const pos = html.indexOf(lm2[0]);
      refs.push({ tag: 'link href', url, htmlLine: pos >= 0 ? lineOf(pos) : -1 });
    }
  }
  const imgRe = /<img\b[^>]*>/gi; let im;
  while ((im = imgRe.exec(htmlNoScripts)) !== null) {
    const am = im[0].match(/\bsrc\s*=\s*(?:"([^"]*)"|'([^']*)')/i);
    if (am) {
      const url = am[1] !== undefined ? am[1] : am[2];
      const pos = html.indexOf(im[0]);
      refs.push({ tag: 'img src', url, htmlLine: pos >= 0 ? lineOf(pos) : -1 });
    }
  }

  const lines = [];
  let fails = 0;
  for (const r of refs) {
    const c = classifyUrl(r.url);
    let status = 'PASS', note = '';
    if (c.kind === 'external') { status = 'FAIL'; fails++; note = `external (${c.why})`; }
    else if (c.kind === 'relative') {
      const clean = r.url.split(/[?#]/)[0];
      const abs = path.resolve(ROOT, clean);
      if (fs.existsSync(abs)) { note = 'relative, exists'; }
      else { status = 'FAIL'; fails++; note = `relative but MISSING on disk: ${clean}`; }
    } else { note = c.kind; } // inline-data / inline / fragment / empty -> 非外部请求
    const disp = r.url.length > 48 ? r.url.slice(0, 45) + '...' : r.url;
    lines.push(`    ${r.tag} @L${r.htmlLine}  ${status}  "${disp}"${note ? '  [' + note + ']' : ''}`);
  }
  if (refs.length === 0) lines.push('    (no external-able asset refs found)');
  record('2a', `ASSETS  (${refs.length} script-src/link-href/img-src refs)`, fails ? 'FAIL' : 'PASS', lines.join('\n'));
}

// ---- [2b] NETWORK ----
{
  const PATTERNS = [
    { name: 'fetch(', re: /(?<![A-Za-z0-9_$])fetch\s*\(/g },
    { name: 'XMLHttpRequest', re: /\bXMLHttpRequest\b/g },
    { name: 'import(', re: /(?<![A-Za-z0-9_$])import\s*\(/g },
    { name: 'require(', re: /(?<![A-Za-z0-9_$])require\s*\(/g },
    { name: 'new Worker(', re: /new\s+Worker\s*\(/g },
    { name: 'navigator.sendBeacon', re: /navigator\s*\.\s*sendBeacon/g },
  ];
  const hits = []; // {name, htmlLine, col, kind, quote}
  for (const b of inlineBlocks) {
    const st = computeStates(b.content);
    for (const p of PATTERNS) {
      p.re.lastIndex = 0;
      let mm;
      while ((mm = p.re.exec(b.content)) !== null) {
        const X = mm.index;
        const state = st[X];
        let kind;
        if (state === LC || state === BC) kind = 'comment';
        else if (state === SQ || state === DQ || state === TPL) kind = 'string';
        else if (state === REGEX) kind = 'ambiguous';
        else kind = 'code';
        const absIdx = b.contentStart + X;
        const htmlLine = lineOf(absIdx);
        const lineText = (htmlLines[htmlLine - 1] || '').trim();
        const quote = lineText.length > 72 ? lineText.slice(0, 70) + '…' : lineText;
        hits.push({ name: p.name, htmlLine, kind, quote });
      }
    }
  }
  // 去重 (同一行同一 pattern 可能因多行注释重复) — 保留但按行聚合显示
  const codeHits = hits.filter(h => h.kind === 'code');
  const ambHits = hits.filter(h => h.kind === 'ambiguous');
  const okHits = hits.filter(h => h.kind === 'comment' || h.kind === 'string');

  const lines = [];
  for (const h of hits) {
    const mark = h.kind === 'code' ? 'FAIL' : h.kind === 'ambiguous' ? 'WARN' : 'OK';
    lines.push(`    ${h.name} @html L${h.htmlLine}  [${h.kind}] ${mark}  ${h.quote}`);
  }
  if (hits.length === 0) lines.push('    (no fetch/XHR/import/require/Worker/sendBeacon occurrences)');
  let status = 'PASS';
  if (codeHits.length) status = 'FAIL';
  else if (ambHits.length) status = 'WARN';
  record('2b', `NETWORK  (${codeHits.length} code, ${ambHits.length} ambiguous, ${okHits.length} comment/string)`, status, lines.join('\n'));
}

// ---- [3] THREE PIN ----
{
  const lines = [];
  let status = 'PASS';
  const threeExists = fs.existsSync(THREE_PATH);
  if (!threeExists) {
    lines.push('    three.min.js MISSING');
    record('3', 'THREE PIN', 'FAIL', lines.join('\n'));
  } else {
    const src = read(THREE_PATH);
    let rev = null, how = '';
    let dm = /REVISION\s*=\s*["'](\d+)["']/.exec(src);
    if (dm) { rev = dm[1]; how = 'direct'; }
    if (!rev) {
      const vm2 = /REVISION\s*=\s*([A-Za-z_$][\w$]*)/.exec(src);
      if (vm2) {
        const v = vm2[1].replace(/\$/g, '\\$');
        const re2 = new RegExp('(?:const|var|let)\\s+' + v + '\\s*=\\s*["\'](\\d+)["\']');
        const m2 = re2.exec(src);
        if (m2) { rev = m2[1]; how = `via ${vm2[1]}`; }
        else {
          const re3 = new RegExp('\\b' + v + '\\s*=\\s*["\'](\\d+)["\']');
          const m3 = re3.exec(src);
          if (m3) { rev = m3[1]; how = `via ${vm2[1]}(fallback)`; }
        }
      }
    }
    if (rev === '128') lines.push(`    REVISION = "${rev}" (${how})  PASS`);
    else { lines.push(`    REVISION = ${rev === null ? '(not found)' : '"' + rev + '"'} (${how}) expected "128"  FAIL`); status = 'FAIL'; }

    // ./three.min.js 引用次数
    const refRe = /<script\b[^>]*\bsrc\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>/gi;
    let cnt = 0, exact = 0, rm;
    const allSrcs = [];
    while ((rm = refRe.exec(html)) !== null) {
      const u = rm[1] !== undefined ? rm[1] : rm[2];
      allSrcs.push(u);
      if (/three\.min\.js/.test(u)) cnt++;
      if (u === './three.min.js') exact++;
    }
    if (exact === 1 && cnt === 1) lines.push(`    ./three.min.js referenced exactly once  PASS`);
    else { lines.push(`    ./three.min.js refs: total-three=${cnt} exact="./three.min.js"=${exact} (all srcs: ${allSrcs.join(', ')})  FAIL`); status = 'FAIL'; }
    record('3', 'THREE PIN', status, lines.join('\n'));
  }
}

// ---- [4] LINE ENDINGS ----
{
  const lines = [];
  let status = 'PASS';
  for (const [label, f] of [['index.html', HTML_PATH], ['three.min.js', THREE_PATH]]) {
    const buf = fs.readFileSync(f);
    let crlf = 0;
    for (let i = 0; i + 1 < buf.length; i++) if (buf[i] === 0x0d && buf[i + 1] === 0x0a) crlf++;
    const loneCR = (buf.filter(b => b === 0x0d).length) - crlf;
    if (crlf === 0 && loneCR === 0) lines.push(`    ${label}: CRLF=0 loneCR=0  PASS`);
    else { lines.push(`    ${label}: CRLF=${crlf} loneCR=${loneCR}  FAIL`); status = 'FAIL'; }
  }
  record('4', 'LINE ENDINGS (LF pinned by .gitattributes)', status, lines.join('\n'));
}

// ---- [5] GUARDS (复用 2b 的词法状态机; 注释/字符串命中不计) ----
{
  const lines = [];
  let fails = 0;
  const blockStates = inlineBlocks.map((b) => computeStates(b.content));
  function codeHits(re) {
    const where = [];
    inlineBlocks.forEach((b, bi) => {
      const st = blockStates[bi];
      re.lastIndex = 0;
      let m;
      while ((m = re.exec(b.content)) !== null) {
        if (st[m.index] === CODE) where.push(lineOf(b.contentStart + m.index));
      }
    });
    return where;
  }
  // 5a 代码上下文中 flatShading: (构造) 与 .flatShading = (赋值) 均为 0
  const fsCtor = codeHits(/flatShading\s*:/g);
  const fsAssign = codeHits(/\.flatShading\s*=/g);
  const g5a = fsCtor.length === 0 && fsAssign.length === 0;
  lines.push(`    5a flatShading ctor/assign in code context: ${fsCtor.length + fsAssign.length}` +
    (g5a ? '  PASS' : `  FAIL @L${fsCtor.concat(fsAssign).join(',L')}`));
  if (!g5a) fails++;
  // 5b block#2 含 function collide(dt)
  const b2 = inlineBlocks[1];
  let collideAt = -1;
  if (b2) {
    const st2 = blockStates[1];
    const re = /function\s+collide\s*\(\s*dt\s*\)/g;
    let m;
    while ((m = re.exec(b2.content)) !== null) {
      if (st2[m.index] === CODE) { collideAt = lineOf(b2.contentStart + m.index); break; }
    }
  }
  const g5b = collideAt > 0;
  lines.push(`    5b function collide(dt) in block#2: ${g5b ? '@html L' + collideAt + '  PASS' : 'ABSENT  FAIL'}`);
  if (!g5b) fails++;
  // 5c uplink: upState 存在, 且 drawTacticalHUD 体内无 D.link === (大括号配对定界, 仅计 CODE 状态)
  const upAt = codeHits(/uplink\s*:\s*upState/g);
  let hudRange = null;
  if (b2) {
    const st2 = blockStates[1];
    const md = /function\s+drawTacticalHUD\s*\([^)]*\)\s*\{/.exec(b2.content);
    if (md) {
      const open = md.index + md[0].length - 1;
      let depth = 0, end = -1;
      for (let j = open; j < b2.content.length; j++) {
        if (st2[j] !== CODE) continue;
        if (b2.content[j] === '{') depth++;
        else if (b2.content[j] === '}') { depth--; if (depth === 0) { end = j; break; } }
      }
      if (end > 0) hudRange = [open, end];
    }
  }
  let linkCmp = [];
  if (hudRange) {
    const st2 = blockStates[1];
    const seg = b2.content.slice(hudRange[0], hudRange[1] + 1);
    const segStates = st2.slice(hudRange[0], hudRange[1] + 1);
    const reL = /D\.link\s*===/g;
    let m;
    while ((m = reL.exec(seg)) !== null) {
      if (segStates[m.index] === CODE) linkCmp.push(lineOf(b2.contentStart + hudRange[0] + m.index));
    }
  }
  const g5c = upAt.length > 0 && hudRange !== null && linkCmp.length === 0;
  lines.push(`    5c uplink:upState ${upAt.length ? '@L' + upAt.join(',L') : 'ABSENT'};` +
    ` D.link=== in drawTacticalHUD: ${linkCmp.length}${hudRange ? '' : ' (HUD fn not found)'}  ${g5c ? 'PASS' : 'FAIL'}`);
  if (!g5c) fails++;
  record('5', 'GUARDS (flatShading/collide/uplink)', fails ? 'FAIL' : 'PASS', lines.join('\n'));
}

// ============================ 输出 ============================
console.log('yukikaze tools/check.js — structural verification (zero deps)');
let anyFail = false, anyWarn = false;
const summary = [];
for (const r of results) {
  if (r.status === 'FAIL') anyFail = true;
  if (r.status === 'WARN') anyWarn = true;
  summary.push(`${r.id === '2a' || r.id === '2b' ? r.id : '[' + r.id + ']'} ${r.status}`);
  console.log(`\n[${r.id}] ${r.label}: ${r.status}`);
  if (r.detail) console.log(r.detail);
}
console.log(`\nSUMMARY: ${summary.join('  |  ')}`);
console.log(`RESULT: ${anyFail ? 'FAIL' : (anyWarn ? 'PASS (with warnings)' : 'PASS')}  (exit ${anyFail ? 1 : 0})`);
process.exit(anyFail ? 1 : 0);
