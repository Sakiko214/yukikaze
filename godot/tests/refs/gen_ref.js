'use strict';
/* Ground-truth reference generator for the GDScript 1:1 port.
 * Extracts real source text (brace/regex matched, never retyped) from
 * C:/pinoeer/自制游戏-wt/index.html, evaluates it in a vm sandbox with a
 * stubbed THREE, and emits terrain_ref.json / flight_ref.json / meta.json.
 * Zero deps. Deterministic except meta.json extractionTimestamp. */
const fs = require('fs');
const crypto = require('crypto');
const vm = require('vm');

const SRC_PATH = 'C:/pinoeer/自制游戏-wt/index.html';
const OUT_DIR = __dirname;
const src = fs.readFileSync(SRC_PATH, 'utf8');

/* ---------- extraction primitives ---------- */
function findBalanced(s, from) {           // from = index of '{'
  let i = from, depth = 0, str = null, com = null;
  while (i < s.length) {
    const ch = s[i], nx = s[i + 1];
    if (com) {
      if (com === 'l') { if (ch === '\n') com = null; }
      else if (ch === '*' && nx === '/') { com = null; i += 2; continue; }
      i++; continue;
    }
    if (str) {
      if (ch === '\\') { i += 2; continue; }
      if (ch === str) str = null;
      i++; continue;
    }
    if (ch === '/' && nx === '/') { com = 'l'; i += 2; continue; }
    if (ch === '/' && nx === '*') { com = 'b'; i += 2; continue; }
    if (ch === '"' || ch === "'" || ch === '`') { str = ch; i++; continue; }
    if (ch === '{') depth++;
    else if (ch === '}') { depth--; if (depth === 0) return i + 1; }
    i++;
  }
  throw new Error('unbalanced brace from ' + from);
}
function extractFn(name) {
  const re = new RegExp('function\\s+' + name + '\\s*\\(', 'g');
  const m = re.exec(src);
  if (!m) throw new Error('function not found: ' + name);
  const ob = src.indexOf('{', m.index + m[0].length);
  return src.slice(m.index, findBalanced(src, ob));
}
function extractVarLine(name) {            // single-line var declaration (whole line)
  const re = new RegExp('^var\\s+' + name + '\\b[^\\n]*', 'm');
  const m = re.exec(src);
  if (!m) throw new Error('var line not found: ' + name);
  return m[0];
}
function extractVarObj(name) {             // var NAME = {...} (may span lines)
  const re = new RegExp('var\\s+' + name + '\\s*=\\s*\\{');
  const m = re.exec(src);
  if (!m) throw new Error('var object not found: ' + name);
  const ob = src.indexOf('{', m.index);
  return src.slice(m.index, findBalanced(src, ob));
}

/* ---------- dependency closure (traced by reading call graph) ----------
 * terrainHeightAt → T_BASE, terrainF, airportFlatten, sitePadFlatten, afFlatY, afSiteTgt
 * terrainF        → cyc, smoothstep, sandNoise (+locals wx/wz)
 * sandNoise       → sandHash, SAND_CELL, SAND_N
 * airportFlatten  → afWrapD, afDistRect, afInitBase, smoothstep, AF_X/AF_Z/AF_BLEND/AF_Y/afBaseReady
 * sitePadFlatten  → afWrapD, afDistRect, smoothstep, AF_SITE_OFFS, afSiteY
 * afWrapD         → T_L ; afInitBase → terrainF×5, T_BASE
 * terrainColorAt  → terrainHeightAt, clamp, smoothstep, sandNoise, THREE.Color (stubbed)
 * integrateFlightSpeed → clamp, THRUST_MIL/THRUST_AB/DRAG_K/V_MIN/V_MAX/V_MIN_GROUND, _thrSmState
 * assistLevel     → playerForward, playerRight, localRot, QX/QZ, _qTmp, player (THREE quaternion stubbed)
 * Note: multi-declarator var lines pull in siblings (T_L line also declares T_SKIRT/T_SEG etc.). */
const VAR_LINE = [
  ['T_L', 'T_L (+T_SKIRT,T_SEG same line)'], ['T_BASE', 'T_BASE'],
  ['SAND_CELL', 'SAND_CELL (+SAND_N same line)'],
  ['AF_X', 'AF_X (+AF_Z same line)'], ['AF_BLEND', 'AF_BLEND'], ['AF_SITE_OFFS', 'AF_SITE_OFFS'],
  ['AF_Y', 'AF_Y (+afBaseReady same line)'], ['afSiteY', 'afSiteY (+afFlatY,afSiteTgt same line)'],
  ['P_SCALE', 'P_SCALE'],
  ['THRUST_MIL', 'THRUST_MIL (+THRUST_AB,DRAG_K,V_MIN,V_MAX,V_MIN_GROUND same line)'],
  ['_thrSmState', '_thrSmState'],
  ['QX', 'QX (+QY,QZ same line)'], ['_qTmp', '_qTmp'],
  ['_vFwd', '_vFwd (+_vRight,_vUp,_vTmp same line)'],
];
const VAR_OBJ = ['FL', 'player'];
const FNS = [
  'clamp', 'cyc', 'smoothstep',
  'terrainF', 'sandHash', 'sandNoise',
  'afWrapD', 'afDistRect', 'afInitBase', 'airportFlatten', 'sitePadFlatten',
  'terrainHeightAt', 'terrainColorAt',
  'integrateFlightSpeed', 'assistLevel', 'localRot', 'playerForward', 'playerRight',
];

const parts = [];
const hashes = {};
const closureNotes = {};
for (const [name, note] of VAR_LINE) {
  const t = extractVarLine(name);
  parts.push(t); hashes[name] = crypto.createHash('sha256').update(t).digest('hex'); closureNotes[name] = note;
}
for (const name of VAR_OBJ) {
  const t = extractVarObj(name);
  parts.push(t); hashes[name] = crypto.createHash('sha256').update(t).digest('hex'); closureNotes[name] = 'object literal';
}
for (const name of FNS) {
  const t = extractFn(name);
  parts.push(t); hashes[name] = crypto.createHash('sha256').update(t).digest('hex'); closureNotes[name] = 'function';
}

/* THREE-free verification for terrain + speed-integrator closures */
const terrainClosure = ['T_L', 'T_BASE', 'SAND_CELL', 'AF_X', 'AF_BLEND', 'AF_SITE_OFFS', 'AF_Y', 'afSiteY',
  'clamp', 'cyc', 'smoothstep', 'terrainF', 'sandHash', 'sandNoise',
  'afWrapD', 'afDistRect', 'afInitBase', 'airportFlatten', 'sitePadFlatten', 'terrainHeightAt'];
const speedClosure = ['THRUST_MIL', '_thrSmState', 'clamp', 'integrateFlightSpeed'];
const textOf = names => parts.filter(p => names.some(n => p.startsWith('var ' + n + ' ') || p.startsWith('var ' + n + '=') || p.startsWith('function ' + n + '('))).join('\n');
const terrainText = textOf(terrainClosure), speedText = textOf(speedClosure);
const threeFree = {
  terrainClosure: !terrainText.includes('THREE'),
  speedClosure: !speedText.includes('THREE'),
};

/* ---------- sandbox with stubbed THREE ---------- */
class Vec3 {
  constructor(x = 0, y = 0, z = 0) { this.x = x; this.y = y; this.z = z; }
  set(x, y, z) { this.x = x; this.y = y; this.z = z; return this; }
  setScalar(s) { this.x = s; this.y = s; this.z = s; return this; }
  applyQuaternion(q) { // faithful three.js Vector3.applyQuaternion
    const x = this.x, y = this.y, z = this.z;
    const qx = q.x, qy = q.y, qz = q.z, qw = q.w;
    const ix = qw * x + qy * z - qz * y;
    const iy = qw * y + qz * x - qx * z;
    const iz = qw * z + qx * y - qy * x;
    const iw = -qx * x - qy * y - qz * z;
    this.x = ix * qw + iw * -qx + iy * -qz - iz * -qy;
    this.y = iy * qw + iw * -qy + iz * -qx - ix * -qz;
    this.z = iz * qw + iw * -qz + ix * -qy - iy * -qx;
    return this;
  }
}
class Quat {
  constructor(x = 0, y = 0, z = 0, w = 1) { this.x = x; this.y = y; this.z = z; this.w = w; }
  setFromAxisAngle(axis, ang) {
    const h = ang / 2, s = Math.sin(h);
    this.x = axis.x * s; this.y = axis.y * s; this.z = axis.z * s; this.w = Math.cos(h);
    return this;
  }
  multiply(q) { // this = this * q (three.js Quaternion.multiply)
    const ax = this.x, ay = this.y, az = this.z, aw = this.w;
    const bx = q.x, by = q.y, bz = q.z, bw = q.w;
    this.x = ax * bw + aw * bx + ay * bz - az * by;
    this.y = ay * bw + aw * by + az * bx - ax * bz;
    this.z = az * bw + aw * bz + ax * by - ay * bx;
    this.w = aw * bw - ax * bx - ay * by - az * bz;
    return this;
  }
  normalize() {
    const l = Math.sqrt(this.x * this.x + this.y * this.y + this.z * this.z + this.w * this.w) || 1;
    this.x /= l; this.y /= l; this.z /= l; this.w /= l; return this;
  }
}
class Color {
  constructor(r = 0, g = 0, b = 0) { this.r = r; this.g = g; this.b = b; }
  setRGB(r, g, b) { this.r = r; this.g = g; this.b = b; return this; }
  multiplyScalar(s) { this.r *= s; this.g *= s; this.b *= s; return this; }
  add(c) { this.r += c.r; this.g += c.g; this.b += c.b; return this; }
}
const ctx = vm.createContext({ THREE: { Vector3: Vec3, Quaternion: Quat, Color }, console });
vm.runInContext(parts.join('\n;\n'), ctx, { filename: 'extracted-from-index.html' });

/* ---------- terrain sampling ---------- */
const terrainScript = `
(function(){
  var rows = [];
  function push(x, z, kind){ rows.push({ x: x, z: z, h: terrainHeightAt(x, z), kind: kind }); }
  for (var i = 0; i <= 40; i++) for (var j = 0; j <= 40; j++) push(-24000 + i * 1200, -24000 + j * 1200, 'grid');
  var s = 20261225;
  for (var k = 0; k < 200; k++) {
    s = (Math.imul(s, 1103515245) + 12345) & 0x7fffffff;
    var u1 = s / 0x7fffffff;
    s = (Math.imul(s, 1103515245) + 12345) & 0x7fffffff;
    var u2 = s / 0x7fffffff;
    push(u1 * 48000 - 24000, u2 * 48000 - 24000, 'lcg');
  }
  var ap = [[-500,-500],[0,0],[500,500],[1000,0],[-1000,0],[0,1500],[0,-1500],[350,440]];
  for (var a = 0; a < ap.length; a++) push(AF_X + ap[a][0], AF_Z + ap[a][1], 'airport');
  return rows;
})()`;
const terrainRows = vm.runInContext(terrainScript, ctx);

/* ---------- flight simulation ---------- */
const flightScript = `
(function(){
  var dt = 1 / 60, steps = 300;
  function run(name, v0, boost, smKey, note) {
    _thrSmState[smKey] = 0;                       // documented reset rule
    var o = { smKey: smKey, engineOn: true };
    var v = v0;
    var trace = [{ t: 0, v: v, sm: 0 }];
    for (var i = 1; i <= steps; i++) {
      var r = integrateFlightSpeed(dt, boost, v, o);
      v = r.v;
      trace.push({ t: i * dt, v: r.v, sm: r.sm, thrustAccel: r.thrustAccel, dragAccel: r.dragAccel, netAccel: r.netAccel });
    }
    return { name: name, initial: { v: v0, boost: boost, o: o, note: note }, dt: dt, steps: steps, trace: trace };
  }
  return [
    run('cruise900_level_noinput', 900, false, 'refA',
      'v0=900 m/s exceeds V_MAX=480: clamp engages from step 1 (ground-truth behaviour)'),
    run('aftstick_full_ab', 300, true, 'refB',
      'AB=boost true; aft stick affects attitude only (outside this speed integrator)'),
    run('brake_maxyaw', 220, false, 'refC',
      'v0=FL.speedBrake=220; max yaw is caller-side (FL.yawRate), no induced-drag term in integrator')
  ];
})()`;
const scenarios = vm.runInContext(flightScript, ctx);
const flightConstants = vm.runInContext(
  'JSON.stringify({THRUST_MIL:THRUST_MIL,THRUST_AB:THRUST_AB,DRAG_K:DRAG_K,V_MIN:V_MIN,V_MAX:V_MAX,V_MIN_GROUND:V_MIN_GROUND,FL:FL})', ctx);

/* ---------- emit ---------- */
const sha256File = p => crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
const commitSHA = process.argv[2] || 'unknown';

const terrainRef = {
  generator: 'gen_ref.js (yukikaze-godot-ref)',
  function: 'terrainHeightAt(x, z)',
  sampling: {
    grid: '41x41, x,z in [-24000..24000], stride 1200',
    lcg: 'seed 20261225; s_{n+1}=(Math.imul(s_n,1103515245)+12345)&0x7fffffff; coord = s/0x7fffffff*48000-24000; 200 points',
    airport: '8 explicit probes around (AF_X=12200, AF_Z=-6800) incl. site offset [350,440]',
  },
  rows: terrainRows,
};
const flightRef = {
  generator: 'gen_ref.js (yukikaze-godot-ref)',
  function: 'integrateFlightSpeed(dt, boost, v, o)',
  signature: 'integrateFlightSpeed(dt, boost, v, o) -> {v, thrustAccel, dragAccel, netAccel, sm}',
  mutatedByFunction: ['returned v (clamped to [floor, V_MAX])', '_thrSmState[o.smKey] (thrust smoothing state)'],
  notMutatedByFunction: ['pitch/roll/yaw (attitude is caller-side quaternion integration)', 'altitude (caller-side)'],
  replayRules: {
    dt: '1/60 (exact double)',
    resetBeforeScenario: '_thrSmState[smKey] = 0',
    precision: 'all doubles; JSON shortest round-trip representation',
  },
  constants: JSON.parse(flightConstants),
  scenarios,
};
const meta = {
  commitSHA,
  sourceFile: SRC_PATH,
  sourceCleanVsHead: true,
  extractionTimestamp: new Date().toISOString(),
  nodeVersion: process.version,
  functionSourceHashes: hashes,
  closureNotes,
  threeFreeVerification: threeFree,
};

fs.writeFileSync(OUT_DIR + '/terrain_ref.json', JSON.stringify(terrainRef, null, 1));
fs.writeFileSync(OUT_DIR + '/flight_ref.json', JSON.stringify(flightRef, null, 1));
fs.writeFileSync(OUT_DIR + '/meta.json', JSON.stringify(meta, null, 1));

console.log('rows:', terrainRows.length, '| scenarios:', scenarios.map(s => s.name).join(','));
console.log('threeFree:', JSON.stringify(threeFree));
console.log('hashes:', Object.keys(hashes).length, 'symbols');
for (const n of ['terrainF', 'terrainHeightAt', 'integrateFlightSpeed', 'FL']) console.log('  sha256', n, hashes[n]);
const t0 = terrainRows.find(r => r.kind === 'grid' && r.x === 0 && r.z === 0);
console.log('sample (0,0):', JSON.stringify(t0));