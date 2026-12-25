'use strict';
/* Strict parity-reference generator #4 for the GDScript 1:1 port (enemy AI steering/state).
 * Extracts real source text (brace/regex matched, never retyped) from
 * C:/pinoeer/自制游戏/index.html (read-only Three.js original), evaluates in a vm sandbox
 * with stubs, and emits enemy_ref.json / meta4.json into this directory.
 * Zero deps. Deterministic (seeded LCG + fixed dt); meta4.json carries extraction timestamps.
 *
 * CLOSURE (traced by reading the call graph of aiUpdate):
 *   aiUpdate + aiAim + aiSetState + aiChooseManeuver + aiStartManeuver + execManeuverBody +
 *   aiDropFlares + aiPatrolPoint + aiPickFoe + effMask + facRadarAlive + clamp;
 *   var lines AI_Y_MIN..AI_TURN_R_HARD, aiDebug, aiRadioCd, _qT/_eulT/_vA1.._vA3/_vTmpJ, C palette.
 *   Loop-level law (updateJAM: lockT missile events, dying/tutorial skips) is OUT of trace scope
 *   (port keeps it in enemy_manager/spawn_system parity target); driver calls aiUpdate directly.
 * STUBS: THREE minimal (Vector3/Quaternion full quaternion math used by the port law);
 *   Math.random + rand → seeded LCG (single stream, recorded in meta4);
 *   terrainHeightAt → constant per scenario (500); player/enemies/friendlies/missiles synthetic;
 *   removeAiFx/updateAiFx/fxSpawn/boomFx/scene/sfx/addText3D/addTextP/radio → no-op recorders;
 *   eBullets/combatStats/wrapState → inert containers; effMask/facRadarAlive extracted live.
 * DEVIATIONS DOCUMENTED (meta4.json): port ai_update returns intent arrays (fire/missile/flare)
 *   instead of pushing to global missiles — trace compares state/pos/vel/heading/target only;
 *   e.high dead flag (never assigned upstream) defaults false both sides; turnToward dead code.
 */
const fs = require('fs');
const crypto = require('crypto');
const vm = require('vm');

const SRC_PATH = 'C:/pinoeer/自制游戏/index.html';
const OUT_DIR = __dirname;
const src = fs.readFileSync(SRC_PATH, 'utf8');
const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');

/* ---------- extraction primitives (same discipline as gen_ref2.js) ---------- */
function findBalanced(s, from) {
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
function extractVarLine(name) {
  const re = new RegExp('^(?:var|const|let)\\s+' + name + '\\b[^\\n]*', 'm');
  const m = re.exec(src);
  if (!m) return null;
  return m[0];
}
function extractVarObj(name) {
  const re = new RegExp('(?:var|const)\\s+' + name + '\\s*=\\s*\\{');
  const m = re.exec(src);
  if (!m) return null;
  const ob = src.indexOf('{', m.index);
  return src.slice(m.index, findBalanced(src, ob));
}

const FN_NAMES = ['aiUpdate', 'aiAim', 'aiSetState', 'aiChooseManeuver', 'aiStartManeuver',
  'aiDropFlares', 'aiPatrolPoint', 'aiPickFoe', 'effMask', 'facRadarAlive',
  'clamp', 'aiRadio', 'maskOf', 'aglOf', 'smoothstep', 'terrainLOS'];
const OBJ_NAMES = ['MNV_INFO', 'aiMnvCount', 'FL'];
const extracted = {};
for (const n of FN_NAMES) { try { extracted[n] = extractFn(n); } catch (e) { extracted[n] = null; } }
const VAR_NAMES = ['AI_Y_MIN', 'AI_Y_MAX', 'AI_R_MAX', 'AI_SCALE', 'AI_SPD', 'AI_SPD_FAST',
  'AI_TURN', 'AI_TURN_Q', 'AI_TURN_EVADE', 'AI_W_MIN', 'AI_W_MAX', 'AI_TURN_R', 'AI_TURN_R_HARD',
  'aiRadioCd', 'TAU', 'THRUST_MIL', 'THRUST_AB', 'DRAG_K', 'V_MIN', 'V_MAX', 'AI_SCALE_X'];
const varLines = [];
for (const n of VAR_NAMES) { const l = extractVarLine(n); if (l) varLines.push(l); }
const cPal = extractVarObj('C');
if (!cPal) throw new Error('C palette not found');
const extractedObjs = {};
for (const n of OBJ_NAMES) { try { extractedObjs[n] = extractVarObj(n); } catch (e) { extractedObjs[n] = null; } }

/* ---------- minimal THREE stub (quaternion math kept live) ---------- */
const THREE_STUB = `
class V3 {
  constructor(x, y, z) { this.x = x || 0; this.y = y || 0; this.z = z || 0; }
  set(x, y, z) { this.x = x; this.y = y; this.z = z; return this; }
  setScalar(s) { this.x = s; this.y = s; this.z = s; return this; }
  copy(v) { this.x = v.x; this.y = v.y; this.z = v.z; return this; }
  clone() { return new V3(this.x, this.y, this.z); }
  add(v) { this.x += v.x; this.y += v.y; this.z += v.z; return this; }
  sub(v) { this.x -= v.x; this.y -= v.y; this.z -= v.z; return this; }
  subVectors(a, b) { this.x = a.x - b.x; this.y = a.y - b.y; this.z = a.z - b.z; return this; }
  addVectors(a, b) { this.x = a.x + b.x; this.y = a.y + b.y; this.z = a.z + b.z; return this; }
  multiplyScalar(s) { this.x *= s; this.y *= s; this.z *= s; return this; }
  dot(v) { return this.x * v.x + this.y * v.y + this.z * v.z; }
  cross(v) {
    const x = this.y * v.z - this.z * v.y, y = this.z * v.x - this.x * v.z,
      z = this.x * v.y - this.y * v.x;
    this.x = x; this.y = y; this.z = z; return this;
  }
  crossVectors(a, b) {
    const x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x;
    this.x = x; this.y = y; this.z = z; return this;
  }
  length() { return Math.sqrt(this.dot(this)); }
  lengthSq() { return this.dot(this); }
  normalize() { const l = this.length() || 1; this.x /= l; this.y /= l; this.z /= l; return this; }
  distanceTo(v) { return Math.sqrt((this.x - v.x) ** 2 + (this.y - v.y) ** 2 + (this.z - v.z) ** 2); }
  applyAxisAngle(axis, angle) {
    const c = Math.cos(angle), s2 = Math.sin(angle);
    const dot = axis.dot(this);
    const cx = axis.y * this.z - axis.z * this.y;
    const cy = axis.z * this.x - axis.x * this.z;
    const cz = axis.x * this.y - axis.y * this.x;
    this.x = this.x * c + cx * s2 + axis.x * dot * (1 - c);
    this.y = this.y * c + cy * s2 + axis.y * dot * (1 - c);
    this.z = this.z * c + cz * s2 + axis.z * dot * (1 - c);
    return this;
  }
  applyQuaternion(q) {
    const { x: qx, y: qy, z: qz, w: qw } = q;
    const ix = qw * this.x + qy * this.z - qz * this.y;
    const iy = qw * this.y + qz * this.x - qx * this.z;
    const iz = qw * this.z + qx * this.y - qy * this.x;
    const iw = -qx * this.x - qy * this.y - qz * this.z;
    this.x = ix * qw + iw * -qx + iy * -qz - iz * -qy;
    this.y = iy * qw + iw * -qy + iz * -qx - ix * -qz;
    this.z = iz * qw + iw * -qz + ix * -qy - iy * -qx;
    return this;
  }
}
class Quat {
  constructor(x, y, z, w) { this.x = x || 0; this.y = y || 0; this.z = z || 0; this.w = w === undefined ? 1 : w; }
  set(x, y, z, w) { this.x = x; this.y = y; this.z = z; this.w = w; return this; }
  copy(q) { this.x = q.x; this.y = q.y; this.z = q.z; this.w = q.w; return this; }
  clone() { return new Quat(this.x, this.y, this.z, this.w); }
  identity() { this.x = 0; this.y = 0; this.z = 0; this.w = 1; return this; }
  setFromEuler(e) {
    const c1 = Math.cos(e.x / 2), c2 = Math.cos(e.y / 2), c3 = Math.cos(e.z / 2);
    const s1 = Math.sin(e.x / 2), s2 = Math.sin(e.y / 2), s3 = Math.sin(e.z / 2);
    if (e.order === 'YXZ') {
      this.set(s1 * c2 * c3 + c1 * s2 * s3, c1 * s2 * c3 - s1 * c2 * s3,
        c1 * c2 * s3 + s1 * s2 * c3, c1 * c2 * c3 - s1 * s2 * s3);
    } else {
      this.set(s1 * c2 * c3 - c1 * s2 * s3, c1 * s2 * c3 + s1 * c2 * s3,
        c1 * c2 * s3 - s1 * s2 * c3, c1 * c2 * c3 + s1 * s2 * s3);
    }
    return this;
  }
  setFromUnitVectors(from, to) {
    let r = from.dot(to) + 1;
    if (r < 1e-8) {
      r = 0;
      if (Math.abs(from.x) > Math.abs(from.z)) this.set(-from.y, from.x, 0, r);
      else this.set(0, -from.z, from.y, r);
    } else {
      this.set(from.y * to.z - from.z * to.y, from.z * to.x - from.x * to.z,
        from.x * to.y - from.y * to.x, r);
    }
    return this.normalize();
  }
  multiply(q) {
    const ax = this.x, ay = this.y, az = this.z, aw = this.w;
    const bx = q.x, by = q.y, bz = q.z, bw = q.w;
    this.x = ax * bw + aw * bx + ay * bz - az * by;
    this.y = ay * bw + aw * by + az * bx - ax * bz;
    this.z = az * bw + aw * bz + ax * by - ay * bx;
    this.w = aw * bw - ax * bx - ay * by - az * bz;
    return this;
  }
  premultiply(q) {
    const ax = this.x, ay = this.y, az = this.z, aw = this.w;
    const bx = q.x, by = q.y, bz = q.z, bw = q.w;
    this.x = bx * aw + bw * ax + by * az - bz * ay;
    this.y = by * aw + bw * ay + bz * ax - bx * az;
    this.z = bz * aw + bw * az + bx * ay - by * ax;
    this.w = bw * aw - bx * ax - by * ay - bz * az;
    return this;
  }
  slerp(q, t) {
    let w = this.x * q.x + this.y * q.y + this.z * q.z + this.w * q.w;
    let qx = q.x, qy = q.y, qz = q.z, qw = q.w;
    if (w < 0) { w = -w; qx = -qx; qy = -qy; qz = -qz; qw = -qw; }
    if (w > 0.9995) {
      this.x += t * (qx - this.x); this.y += t * (qy - this.y);
      this.z += t * (qz - this.z); this.w += t * (qw - this.w);
      return this.normalize();
    }
    const theta = Math.acos(w), si = Math.sqrt(1 - w * w);
    const b0 = Math.sin((1 - t) * theta) / si, b1 = Math.sin(t * theta) / si;
    this.x = this.x * b0 + qx * b1; this.y = this.y * b0 + qy * b1;
    this.z = this.z * b0 + qz * b1; this.w = this.w * b0 + qw * b1;
    return this;
  }
  angleTo(q) {
    return 2 * Math.acos(Math.min(1, Math.abs(this.x * q.x + this.y * q.y + this.z * q.z + this.w * q.w)));
  }
  normalized() { return this.clone().normalize(); }
  normalize() {
    const l = Math.sqrt(this.x * this.x + this.y * this.y + this.z * this.z + this.w * this.w) || 1;
    this.x /= l; this.y /= l; this.z /= l; this.w /= l; return this;
  }
}

Quat.prototype.setFromAxisAngle = function (axis, ang) {
  const h = ang / 2, si = Math.sin(h);
  this.x = axis.x * si; this.y = axis.y * si; this.z = axis.z * si; this.w = Math.cos(h);
  return this;
};
Quat.prototype.rotateTowards = function (to, step) {
  // three r128: angle = angleTo = 2·acos(|clamp(dot)|); t = min(1, step/angle); slerp(to, t)
  const w0 = this.x * to.x + this.y * to.y + this.z * to.z + this.w * to.w;
  const angle = 2 * Math.acos(Math.min(1, Math.abs(w0)));
  if (angle === 0) return this;
  const t = Math.min(1, step / angle);
  return this.slerp(to, t);
};
Quat.prototype.setFromRotationMatrix = function (m) {
  const m11 = m._bx.x, m12 = m._by.x, m13 = m._bz.x;
  const m21 = m._bx.y, m22 = m._by.y, m23 = m._bz.y;
  const m31 = m._bx.z, m32 = m._by.z, m33 = m._bz.z;
  const trace = m11 + m22 + m33;
  let s2;
  if (trace > 0) {
    s2 = Math.sqrt(trace + 1.0) * 2;
    this.w = 0.25 * s2;
    this.x = (m32 - m23) / s2; this.y = (m13 - m31) / s2; this.z = (m21 - m12) / s2;
  } else if (m11 > m22 && m11 > m33) {
    s2 = Math.sqrt(1.0 + m11 - m22 - m33) * 2;
    this.w = (m32 - m23) / s2;
    this.x = 0.25 * s2; this.y = (m12 + m21) / s2; this.z = (m13 + m31) / s2;
  } else if (m22 > m33) {
    s2 = Math.sqrt(1.0 + m22 - m11 - m33) * 2;
    this.w = (m13 - m31) / s2;
    this.x = (m12 + m21) / s2; this.y = 0.25 * s2; this.z = (m23 + m32) / s2;
  } else {
    s2 = Math.sqrt(1.0 + m33 - m11 - m22) * 2;
    this.w = (m21 - m12) / s2;
    this.x = (m13 + m31) / s2; this.y = (m23 + m32) / s2; this.z = 0.25 * s2;
  }
  return this;
};
class M4 {
  constructor() { this._bx = new V3(1, 0, 0); this._by = new V3(0, 1, 0); this._bz = new V3(0, 0, 1); }
  lookAt(eye, target, up) {
    const z = this._bz.copy(eye).sub(target);
    if (z.lengthSq() === 0) z.z = 1;
    z.normalize();
    const x = this._bx.copy(up).cross(z);
    if (x.lengthSq() === 0) { z.x += 1e-4; z.normalize(); x.copy(up).cross(z); }
    x.normalize();
    this._by.copy(z).cross(x);
    return this;
  }
}
class Euler {
  constructor(x, y, z, order) { this.x = x || 0; this.y = y || 0; this.z = z || 0; this.order = order || 'XYZ'; }
  set(x, y, z, order) { this.x = x; this.y = y; this.z = z; if (order) this.order = order; return this; }
}
`;

/* ---------- scenario definitions ---------- */
const DT = 1.0 / 60.0;
const STEPS = 600;
const LCG_SEED = 0x5bf03635;
const TERRAIN = 500.0;

function enemyInit(i, x, y, z, state, tgtRef) {
  return {
    type: 'delta', alive: true, hp: 4.0, hpMax: 4.0,
    x: x, y: y, z: z, spd: 300.0, r: 14.0, t: 0.0,
    fireT: undefined, mslT: undefined, mnvCd: undefined,
    tgt: tgtRef, state: state, stateT: 0.0, pt: null,
    heading: { x: 0.0, y: 0.0, z: -1.0 }, orbitDir: 1,
    vx: 0.0, vy: 0.0, vz: 0.0, ew: false, swarm: false,
    ai: 'jam', noseZ: 1, vScale: 1.0, flash: 0.0, dying: 0.0,
    mimic: false, hitR: 12.6, high: false, peaceful: false,
  };
}

const SCENARIOS = [
  { name: 'converge', player: { x: 0, y: 9000, z: 0 }, playerVel: { x: 0, y: 0, z: 0 },
    enemies: (E) => [enemyInit(0, 1500, 9000, 1500, 'patrol', null),
      enemyInit(1, -1200, 9000, 1800, 'intercept', null),
      enemyInit(2, 800, 8900, -1200, 'dogfight', null)] },
  { name: 'transit', player: { x: 0, y: 9000, z: 0 }, playerVel: { x: 400, y: 0, z: 0 },
    enemies: (E) => [enemyInit(0, 1500, 9000, 1500, 'patrol', null),
      enemyInit(1, -1200, 9000, 1800, 'intercept', null),
      enemyInit(2, 800, 8900, -1200, 'dogfight', null)] },
  { name: 'masking', player: { x: 0, y: 600, z: 0 }, playerVel: { x: 0, y: 0, z: 0 },
    enemies: (E) => [enemyInit(0, 1500, 9000, 1500, 'patrol', null),
      enemyInit(1, -1200, 650, 1800, 'intercept', null),
      enemyInit(2, 800, 620, -1200, 'dogfight', null)] },
];

/* ---------- sandbox builder ---------- */
function buildSandbox(lcgSeed, terrainConst) {
  let s = lcgSeed >>> 0;
  const lcg = () => { s = (Math.imul(s, 1664525) + 1013904223) >>> 0; return s / 4294967296; };
  const ctx = vm.createContext({
    Math: Object.assign(Object.create(Math), { random: lcg }),
    console: { log() {}, warn() {}, error() {} },
  });
  vm.runInContext(THREE_STUB + '\nwindow = globalThis;\n', ctx);
  vm.runInContext('var THREE = { Vector3: V3, Quaternion: Quat, Euler: Euler, Matrix4: M4 };', ctx);
  // extracted laws
  for (const n of FN_NAMES) if (extracted[n]) vm.runInContext(extracted[n], ctx);
  for (const l of varLines) vm.runInContext(l, ctx);
  vm.runInContext(cPal, ctx);
  for (const n of OBJ_NAMES) if (extractedObjs[n]) vm.runInContext(extractedObjs[n], ctx);
  // stubbed globals
  vm.runInContext(`
    var wrapState = { count: 0 };
    var facilities = [];
    var _qT = new THREE.Quaternion(), _eulT = new THREE.Euler(0, 0, 0, 'YXZ');
    var _vA1 = new THREE.Vector3(), _vA2 = new THREE.Vector3(), _vA3 = new THREE.Vector3();
    var _vTmpJ = new THREE.Vector3();
    var _vEye = new THREE.Vector3(), _vTgt = new THREE.Vector3(), _vFwd = new THREE.Vector3();
    var _vUpW = new THREE.Vector3(0, 1, 0);
    var _mLook = new THREE.Matrix4();
    var aiDebug = { headOn: 0, splitS: 0, immelmann: 0, breakN: 0, shots0: 0, hits0: 0,
      kills0: 0, nan: 0, yBad: 0, reverse: 0, noseOff: 0, mnvBad: 0, bndCancel: 0,
      minSep: 9999, maxAng: 0, yFix: 0 };
    var eBullets = [], combatStats = { shots: 0, hits: 0, kills: 0, lastHit: -1 };
    var scene = { remove() {} };
    var radio = { push() {}, muted: false };
    var fxLog = { boom: 0, spark: 0, flare: 0, text: [] };
    function removeAiFx() {}
    function updateAiFx() {}
    function fxSpawn(k) { fxLog[k] = (fxLog[k] || 0) + 1; }
    function boomFx() { fxLog.boom++; }
    function sfx(k) { fxLog['sfx_' + k] = (fxLog['sfx_' + k] || 0) + 1; }
    function addText3D(s2, l, c) { fxLog.text.push([s2, l, c]); }
    function addTextP(s2, l, c) { fxLog.text.push([s2, l, c]); }
    function aiDebugPrint() {}
    var terrainConst = ${terrainConst};
    function terrainHeightAt(x, z) { return terrainConst; }
    function rand(a, b) { return a + Math.random() * (b - a); }
  `, ctx);
  return { ctx, lcg };
}

/* ---------- drive scenarios ---------- */
const metaExtractions = {};
function r4(v) { return Math.round(v * 10000) / 10000; }

function driveAll() {
  const out2 = { dt: DT, steps: STEPS, lcg_seed: LCG_SEED, terrain_const: TERRAIN, scenarios: [] };
  for (const sc of SCENARIOS) {
    const { ctx } = buildSandbox(LCG_SEED, TERRAIN);
    vm.runInContext('globalThis.__foes = function(){ return globalThis.friendlies.concat([globalThis.player]); };', ctx);
    const player = { x: sc.player.x, y: sc.player.y, z: sc.player.z, alive: true,
      q: vm.runInContext('new THREE.Quaternion()', ctx), jamming: false, shield: 50, shieldMax: 50 };
    ctx.player = player;
    const enemies = sc.enemies(null);
    enemies[2].tgt = enemies[0];
    ctx.enemies = enemies;
    ctx.friendlies = [];
    ctx.missiles = [];
    const enemies_init = enemies.map((e) => ({ x: e.x, y: e.y, z: e.z, state: e.state, ai: e.ai }));
    const trace = [];
    for (let step = 0; step < STEPS; step++) {
      player.x += sc.playerVel.x * DT;
      player.y += sc.playerVel.y * DT;
      player.z += sc.playerVel.z * DT;
      const prev = enemies.map((e) => ({ x: e.x, y: e.y, z: e.z }));
      for (let i = 0; i < enemies.length; i++) {
        vm.runInContext('aiUpdate(globalThis.enemies[' + i + '], ' + DT + ', globalThis.__foes(), true)', ctx);
      }
      const rec = { step: step, player: { x: r4(player.x), y: r4(player.y), z: r4(player.z) }, enemies: [] };
      for (let i = 0; i < enemies.length; i++) {
        const e = enemies[i];
        let tgt = 'null';
        if (e.tgt === player) tgt = 'player';
        else if (e.tgt && enemies.indexOf(e.tgt) >= 0) tgt = String(enemies.indexOf(e.tgt));
        const q = e.q || { x: 0, y: 0, z: 0, w: 1 };
        rec.enemies.push({
          state: e.state, x: r4(e.x), y: r4(e.y), z: r4(e.z),
          vx: r4((e.x - prev[i].x) / DT), vy: r4((e.y - prev[i].y) / DT), vz: r4((e.z - prev[i].z) / DT),
          qx: r4(q.x), qy: r4(q.y), qz: r4(q.z), qw: r4(q.w), tgt: tgt,
        });
      }
      trace.push(rec);
    }
    out2.scenarios.push({ name: sc.name, player_init: sc.player, player_vel: sc.playerVel,
      enemies_init: enemies_init, trace: trace });
  }
  return out2;
}
const result = driveAll();
fs.writeFileSync(OUT_DIR + '/enemy_ref.json', JSON.stringify(result));

/* ---------- meta4 ---------- */
const meta = {
  generator: 'gen_ref4.js',
  source: SRC_PATH,
  source_sha256: sha(src),
  extraction_timestamp: new Date().toISOString(),
  functions: {},
  var_lines: VAR_NAMES,
  lcg: { seed: LCG_SEED, algorithm: 's=(imul(s,1664525)+1013904223)>>>0; s/2^32',
    note: 'single stream feeds both rand() and Math.random (upstream rand wraps Math.random)' },
  dt: DT, steps: STEPS, terrain_const: TERRAIN,
  stubs: ['THREE minimal (V3/Quat/Euler live quaternion math)', 'wrapState/missiles/eBullets inert',
    'removeAiFx/updateAiFx/fxSpawn/boomFx/sfx/addText3D/addTextP/aiDebugPrint/radio no-op recorders',
    'terrainHeightAt constant 500', 'effMask/facRadarAlive extracted live'],
  closure: Object.keys(extracted).filter((k) => extracted[k]),
  closure_missing: Object.keys(extracted).filter((k) => !extracted[k]),
  deviations: [
    'port ai_update returns intent arrays (fire/missile/flare) instead of pushing to global missiles; trace compares state/pos/vel/heading/target only',
    'loop-level updateJAM law (lockT missile events, dying/tutorial skips) out of trace scope; port keeps it in enemy_manager/spawn_system',
    'e.high dead flag (never assigned upstream) defaults false on both sides',
    'turnToward dead code ported per spec but zero-call upstream; not in trace path',
    'stub rotateTowards first used acos(dot) instead of three r128 angleTo=2*acos(|dot|); fixed after step-0 intermediate diff (pt/w identical, q delta 2x) — reference now matches ported law',
  ],
};
for (const n of FN_NAMES) meta.functions[n] = extracted[n] ? sha(extracted[n]) : null;
fs.writeFileSync(OUT_DIR + '/meta4.json', JSON.stringify(meta, null, 1));
console.log('enemy_ref.json scenarios:', result.scenarios.map((s) => s.name + ':' + s.trace.length).join(' '));
console.log('missing extractions:', meta.closure_missing.join(',') || '(none)');