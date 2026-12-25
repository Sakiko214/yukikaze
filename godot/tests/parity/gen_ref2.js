'use strict';
/* Strict parity-reference generator #2 for the GDScript 1:1 port (radio queue + buildHUDData).
 * Extracts real source text (brace/regex matched, never retyped) from
 * C:/pinoeer/自制游戏/index.html (read-only Three.js original), evaluates in vm sandboxes
 * with stubs, and emits radio_ref.json / hud_ref.json / meta2.json into this directory.
 * Zero deps. Deterministic (seeded LCG + virtual clock); meta2.json carries extractionTimestamp.
 *
 * CLOSURE (traced by reading the call graph of the two targets):
 *   radio: the whole radio IIFE (constants KIND_COLOR..ROW_ALPHA_STEP, isKind, clamp,
 *     createRadio, makeMsg, record, enqueueNow, accept, beep, cornerBrackets, fitText) —
 *     self-contained; an inspection tail (__inspect) is injected inside the IIFE body so the
 *     private rows/queue/cooldown/pendingWarn/clock become observable for the per-step trace.
 *   hud: buildHUDData + rand/clamp/playerForward/scanLabel/tgtCamTypeLabel/ewNearPlayer/
 *     aglOf/playerMask/maskOf/terrainHeightAt/terrainF/sandHash/sandNoise/airportFlatten/
 *     sitePadFlatten/afWrapD/afDistRect/fmtDist + var lines T_L/T_BASE/SAND_CELL/SAND_N/
 *     AF_X/AF_Z/AF_BLEND/AF_Y/afBaseReady/afSiteY/afFlatY/afSiteTgt/FLARE_x /WING_CMD_NAME/
 *     FAC_KIND_NAME/_vFwd/_vRight/_vUp/_vTmp + top-level `var C = {` palette.
 * STUBS: THREE.Vector3 minimal (set/applyQuaternion — quaternion law kept live, not stubbed);
 *   Math.random → seeded LCG (recorded in meta2); Date.now → virtual ms clock;
 *   AudioContext → oscillator/gain recorder (beep freq/type/start-time trace);
 *   globalThis.__yukikazeAudio = null (shared-ctx path → private ctx, same as unmuted solo run);
 *   window = globalThis (export path).
 * DEVIATIONS DOCUMENTED (meta2.json): original builds fresh object literals where the loop
 *   branch pools them (values identical); Godot hud_data adds range/bearing to contacts and
 *   takes rng_seed (LCG here vs Godot RNG there — tests replicate the LCG); audio shared-ctx
 *   null path; pooling allocation profile (values match, allocation may differ).
 */
const fs = require('fs');
const crypto = require('crypto');
const vm = require('vm');

const SRC_PATH = 'C:/pinoeer/自制游戏/index.html';
const OUT_DIR = __dirname;
const src = fs.readFileSync(SRC_PATH, 'utf8');

/* ---------- extraction primitives (same discipline as gen_ref.js) ---------- */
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
  if (!m) return null;
  const ob = src.indexOf('{', m.index + m[0].length);
  return src.slice(m.index, findBalanced(src, ob));
}
function extractVarLine(name) {
  const re = new RegExp('^var\\s+' + name + '\\b[^\\n]*', 'm');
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
const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');

/* ---------- radio IIFE (inject __inspect tail inside body) ---------- */
const radioMarker = src.indexOf('radio_system.js —');
if (radioMarker < 0) throw new Error('radio_system header not found');
const iifeOpen = src.lastIndexOf('\n(function(){', radioMarker);
const iifeBodyOb = src.indexOf('{', iifeOpen);
const iifeEnd = findBalanced(src, iifeBodyOb);
const iifeSrc = src.slice(iifeOpen + 1, iifeEnd);          // `(function(){ ...BODY... }`
// rows/queue/cooldown/pendingWarn/clock live in createRadio's closure → inject the inspect
// accessor immediately before createRadio's `return radio;` (runs per createRadio() call).
const INSPECT = `
  globalThis.__inspect = function(){
    return { rows: rows, queue: queue, cooldown: cooldown, pendingWarn: pendingWarn,
             clock: clock, history: history, seq: seq };
  };
`;
if (!iifeSrc.includes('return radio;')) throw new Error('createRadio return not found');
const radioIife = iifeSrc.replace('return radio;', INSPECT + '  return radio;') + ')();';

/* ---------- stubs ---------- */
function makeStubs(lcgSeed, beepsOut, clockRef) {
  let s = lcgSeed >>> 0;
  const lcg = () => { s = (Math.imul(s, 1664525) + 1013904223) >>> 0; return s / 4294967296; };
  class V3 {
    constructor(x, y, z) { this.x = x || 0; this.y = y || 0; this.z = z || 0; }
    set(x, y, z) { this.x = x; this.y = y; this.z = z; return this; }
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
    copy(v) { this.x = v.x; this.y = v.y; this.z = v.z; return this; }
    clone() { return new V3(this.x, this.y, this.z); }
  }
  class StubAC {
    constructor() { this.state = 'running'; }
    get currentTime() { return clockRef.ms / 1000; }
    createOscillator() {
      const self = this;
      return {
        type: 'sine', frequency: { value: 0 },
        connect() {}, stop() {},
        start(at) { beepsOut.push({ freq: this.frequency.value, type: this.type, at: at }); },
      };
    }
    createGain() {
      const g = { value: 0 };
      g.setValueAtTime = (v) => { g.value = v; };
      g.linearRampToValueAtTime = (v) => { g.value = v; };
      g.exponentialRampToValueAtTime = (v) => { g.value = v; };
      return { gain: g, connect() {} };
    }
    get destination() { return { __dest: true }; }
    resume() {}
  }
  return { lcg, V3, StubAC };
}

/* ---------- radio drive ---------- */
const DT = 0.05;
const STEPS = 1200;                       // 60 virtual seconds
const LCG_SEED = 0x9e3779b9;
const beeps = [];
const clockRef = { ms: 0 };
const stubsR = makeStubs(LCG_SEED, beeps, clockRef);
const radioCtx = vm.createContext({
  Math: Object.assign(Object.create(Math), { random: stubsR.lcg }),
  Date: { now: () => clockRef.ms },
  AudioContext: stubsR.StubAC,
  webkitAudioContext: undefined,
  __yukikazeAudio: null,
  console: { log() {}, warn() {}, error() {} },
});
vm.runInContext('window = globalThis;', radioCtx);
vm.runInContext(radioIife, radioCtx);
const createRadio = vm.runInContext(
  'typeof createRadio === "function" ? createRadio : (window.createRadio || null)', radioCtx);
if (typeof createRadio !== 'function') throw new Error('createRadio not exported');

const PUSHES = [
  [10, 'HQ', 'alpha one', 'info'],
  [20, 'HQ', 'alpha two', 'chat'],
  [30, 'HQ', 'alpha three', 'info'],          // cooldown HQ|info → null
  [40, 'JAM 干扰', 'missile inbound', 'warn'], // warn interrupts last non-warn row
  [50, 'HQ', 'spam a', 'info'],                // null (2.0 < 3)
  [60, 'HQ', 'spam b', 'info'],                // null (2.5 < 3)
  [75, 'HQ', 'spam c', 'info'],                // accept (clock-cooldown 3.25 >= 3)
  [80, 'AWACS', 'tgt locked', 'warn'],
  [90, 'AWACS', 'tgt locked again', 'warn'],   // pendingWarn (0.5 < 3)
  [200, 'FAF-1', 'wing alpha', 'info'],        // overflow: rows full → queue
  [202, 'FAF-2', 'wing bravo', 'info'],
  [204, 'FAF-3', 'wing charlie', 'info'],
  [206, 'FAF-4', 'wing delta', 'info'],
  [210, 'FAF-5', 'echo five', 'info'],
  [212, 'FAF-6', 'echo six', 'info'],
  [214, 'FAF-7', 'echo seven', 'info'],
  [216, 'FAF-8', 'echo eight', 'info'],
  [218, 'FAF-9', 'echo nine', 'info'],
  [220, 'FAF-10', 'echo ten', 'info'],         // queue > MAX_QUEUE shift
  [300, 'HQ', 'quiet chat', 'dim'],            // accept, no beep
];
const pushByStep = {};
for (const p of PUSHES) (pushByStep[p[0]] = pushByStep[p[0]] || []).push(p);

const radio = createRadio();
const FADE_IN = 0.18, FADE_OUT = 0.6, ROW_ALPHA_STEP = 0.28;
function rowAlpha(r, slot) {
  let a = r.age < FADE_IN ? r.age / FADE_IN : 1;
  a *= 1 - slot * ROW_ALPHA_STEP;
  if (r.fade > 0) a *= Math.max(0, 1 - r.fade / FADE_OUT);
  return Math.min(1, Math.max(0, a));
}
const steps = [];
let beepCursor = 0;
for (let i = 0; i < STEPS; i++) {
  const t = i * DT;
  const pushRes = [];
  for (const p of pushByStep[i] || []) {
    const r = radio.push(p[1], p[2], p[3]);
    pushRes.push({ cs: p[1], kind: p[3], accepted: r !== null });
  }
  radio.update(DT);
  clockRef.ms = (i + 1) * DT * 1000;
  const insp = radioCtx.__inspect();
  const n = insp.rows.length;
  const rows = insp.rows.map((r, idx) => ({
    id: r.id, cs: r.callsign, kind: r.kind,
    alpha: rowAlpha(r, n - 1 - idx),
    life: r.life, age: r.age, fade: r.fade,
  }));
  const cooldowns = {};
  for (const k of Object.keys(insp.cooldown)) cooldowns[k] = insp.cooldown[k];
  steps.push({
    i, t: +t.toFixed(4),
    pushes: pushRes,
    rows,
    queue_len: insp.queue.length,
    cooldowns,
    pending_warn: Object.keys(insp.pendingWarn),
    beeps: beeps.slice(beepCursor),
  });
  beepCursor = beeps.length;
}

/* ---------- hud snapshots ---------- */
const HUD_FNS = ['rand', 'clamp', 'cyc', 'smoothstep', 'playerForward', 'scanLabel', 'tgtCamTypeLabel',
  'ewNearPlayer', 'aglOf', 'playerMask', 'maskOf', 'terrainHeightAt', 'terrainF',
  'sandHash', 'sandNoise', 'airportFlatten', 'sitePadFlatten', 'afWrapD', 'afDistRect', 'fmtDist', 'afInitBase'];
const HUD_VARS = ['T_L', 'T_BASE', 'SAND_CELL', 'SAND_N', 'AF_X', 'AF_Z', 'AF_BLEND',
  'AF_Y', 'afBaseReady', 'afFlatY', 'afSiteTgt', 'FLARE_SHOT_CD', 'FLARE_MAXN',
  'FLARE_RECHARGE', 'AF_SITE_OFFS', 'SCAN_TIME', 'afSiteY', '_vFwd', '_vRight', '_vUp', '_vTmp'];
const HUD_OBJS = ['WING_CMD_NAME', 'FAC_KIND_NAME', 'C'];
const hudSrcs = [];
const extracted = {};
for (const f of HUD_FNS) { const s = extractFn(f); if (s) { hudSrcs.push(s); extracted[f] = sha(s); } }
for (const v of HUD_VARS) { const s = extractVarLine(v); if (s) { hudSrcs.push(s); extracted[v] = sha(s); } }
for (const o of HUD_OBJS) { const s = extractVarObj(o); if (s) { hudSrcs.push(s); extracted[o] = sha(s); } }
const buildSrc = extractFn('buildHUDData');
if (!buildSrc) throw new Error('buildHUDData not found');
extracted['buildHUDData'] = sha(buildSrc);

function hudSnapshot(state) {
  const b2 = [];
  const clock2 = { ms: 0 };
  const st2 = makeStubs(0x51ed2701, b2, clock2);
  const ctx = vm.createContext({
    Math: Object.assign(Object.create(Math), { random: st2.lcg }),
    Date: { now: () => clock2.ms },
    AudioContext: st2.StubAC,
    THREE: { Vector3: st2.V3 },
    __yukikazeAudio: null,
    console: { log() {}, warn() {}, error() {} },
  });
  vm.runInContext('window = globalThis;', ctx);
  for (const s of hudSrcs) vm.runInContext(s, ctx);
  vm.runInContext(buildSrc, ctx);
  // set snapshot globals
  const g = ctx;
  g.MODE = state.mode;
  g.player = state.player;
  g.friendlies = state.friendlies;
  g.enemies = state.enemies;
  g.missiles = state.missiles;
  g.texts = state.texts;
  g.jamGlitch = state.jamGlitch;
  g.gtime = state.gtime;
  g.envI = state.envI;
  g.jamAdapt = state.jamAdapt;
  g.jamInterf = state.jamInterf;
  g.relay = state.relay;
  g.aiDebug = state.aiDebug;
  g.autorun = state.autorun;
  g.wingCmd = state.wingCmd;
  g.link = state.link;
  g.b4Ent = state.b4Ent;
  g.yuki = state.yuki;
  g.bansheeRef = state.bansheeRef;
  g.bgBanshee = state.bgBanshee;
  g.facilities = state.facilities;
  g.fakeEchoes = state.fakeEchoes;
  g.mslTarget = state.mslTarget;
  g.lockT = state.lockT;
  g.combatStats = state.combatStats;
  g.score = state.score;
  g.missionT = state.missionT;
  g.dataBuf = state.dataBuf;
  g.dataLost = state.dataLost;
  g.upState = state.upState;
  g.flareCdT = state.flareCdT;
  g.landscape = state.landscape;
  g.fafZoomHeld = state.fafZoomHeld;
  g.fafLook = state.fafLook;
  g.pod = state.pod;
  g.tgtCam = state.tgtCam || { on: false, tgt: null, blend: 0 };
  g.altWarn = state.altWarn || false;
  g.jamLvl = state.jamLvl || 0;
  g.jamInterfCd = state.jamInterfCd || 0;
  const out = vm.runInContext('buildHUDData()', ctx);
  return JSON.parse(JSON.stringify(out));
}

const P0 = { x: 0, y: 10000, z: 0, vx: 0, vy: 0, vz: -120, q: { x: 0, y: 0, z: 0, w: 1 },
  hp: 100, hpMax: 100, shield: 50, shieldMax: 50, speed: 320, ab: false,
  _gLoad: 1.2, gunHeat: 0.3, gunHot: false, msl: 6, mslRegen: 0, scanT: 0,
  scanTarget: null, scanDone: 0, mimicState: null, _grounded: false, _engOn: true };
const snapEmpty = {
  mode: 'recon', player: P0, friendlies: [], enemies: [], missiles: [], texts: [],
  jamGlitch: 0, gtime: 0, envI: { interf: 0, roadDist: 99999, emp: 0, empCd: 50 },
  jamAdapt: 0, jamInterf: 0, relay: { dist: 0, bearing: 0 }, aiDebug: 0,
  autorun: { on: false, state: 'PATROL_HIGH', authority: 'PLAYER', maneuver: '' },
  wingCmd: { mode: 'follow', tgt: null }, link: { state: 'BUFFER', sig: 0, node: '', dB4: 0, dAwacs: 0, lostT: 0, jammed: false, b4Active: false },
  b4Ent: null, yuki: { active: false, mode: '', blend: 0 }, bansheeRef: null, bgBanshee: null,
  facilities: [], fakeEchoes: [], mslTarget: null, lockT: 0,
  combatStats: { shots: 0, hits: 0, kills: 0 }, score: 0, missionT: 300,
  dataBuf: 0, dataLost: 0, upState: 'idle', flareCdT: 0, landscape: false,
  fafZoomHeld: false, fafLook: { on: false, yaw: 0, pitch: 0 }, pod: { on: false, fov: 28, pitch: -1.25 },
};
const snapFive = JSON.parse(JSON.stringify(snapEmpty));
snapFive.player = Object.assign({}, P0, { scanT: 1.0, scanTarget: { x: 100, y: 9000, z: -2000, type: 'jam' } });
snapFive.friendlies = [
  { x: 500, y: 10000, z: -1500, alive: true, type: 'faf' },
  { x: -800, y: 9800, z: 300, alive: true, type: 'faf' },
  { x: 100, y: 10000, z: 100, alive: false, type: 'faf' },
];
snapFive.enemies = [
  { x: 0, y: 10000, z: -3000, alive: true, dying: 0, ai: 'jam', type: 'delta', r: 14 },
  { x: 2000, y: 9000, z: -4000, alive: true, dying: 0, ai: 'jam', type: 'delta', special: true, r: 20 },
  { x: -3000, y: 10000, z: -2000, alive: true, dying: 0, ai: 'jam', type: 'delta', mimic: true, r: 14 },
  { x: 1000, y: 8000, z: 1000, alive: true, dying: 0, ai: 'none', type: 'faf', faction: 'FAF', r: 14 },
  { x: 5000, y: 9000, z: -6000, alive: false, dying: 0, ai: 'jam', type: 'delta', r: 14 },
];
snapFive.missiles = [{ x: 0, y: 10200, z: -2500, hostile: true, alive: true, vx: 0, vy: 0, vz: -300 }];
snapFive.texts = [
  { str: 'world one', x: 0, y: 10000, z: -1000, life: 0.8, color: '#a8f0ff' },
  { str: 'screen warn', life: 0.9, color: 'rgba(255, 107, 94, 0.95)' },
  { str: 'screen amber', life: 0.7, color: 'rgba(255, 180, 84, 0.95)' },
  { str: 'screen expired', life: 0, color: '#a8f0ff' },
  { str: 'screen chat', life: 1, color: '#a8f0ff' },
];
snapFive.mslTarget = { x: 0, y: 10000, z: -3000, alive: true, hp: 30, maxHp: 60, vx: 0, vy: 0, vz: -200, ai: 'jam' };
snapFive.lockT = 0.8;
snapFive.pod = { on: true, fov: 30, pitch: -1.0 };
snapFive.player.scanTarget = { x: 100, y: 9000, z: -2000, type: 'jam' };
snapFive.wingCmd = { mode: 'focus', tgt: { type: 'delta', alive: true } };
snapFive.combatStats = { shots: 40, hits: 12, kills: 3 };
snapFive.score = 1500;
snapFive.dataBuf = 62.5;
snapFive.upState = 'uploading';
snapFive.link = { state: 'LINK', sig: 0.7, node: 'AWACS', dB4: 3, dAwacs: 12000, lostT: 0, jammed: false, b4Active: false };
snapFive.yuki = { active: true, mode: 'SCAN_POD', blend: 0.5 };
snapFive.tgtCam = { on: true, tgt: snapFive.mslTarget, blend: 0.4 };
const snapJam = JSON.parse(JSON.stringify(snapEmpty));
snapJam.player = Object.assign({}, P0);
snapJam.jamGlitch = 1;
snapJam.gtime = 0.01;                        // sin(0.2) > 0 → glitch points drawn
snapJam.envI = { interf: 0.5, roadDist: 99999, emp: 0, empCd: 50 };
snapJam.enemies = [
  { x: 1500, y: 9500, z: -2500, alive: true, dying: 0, ai: 'jam', type: 'delta', r: 14 },
  { x: -1500, y: 9500, z: -2500, alive: true, dying: 0, ai: 'jam', type: 'delta', special: true, r: 20 },
];
snapJam.jamAdapt = 40;
snapJam.altWarn = true;
snapJam.fakeEchoes = [{ x: 800, y: 10000, z: -1200, alive: true, revealed: false }];
snapJam.texts = [{ str: 'jam warn', life: 0.5, color: 'rgba(255, 107, 94, 0.95)' }];

const hudOut = {
  empty: hudSnapshot(snapEmpty),
  five: hudSnapshot(snapFive),
  jam: hudSnapshot(snapJam),
};

/* ---------- emit ---------- */
const radioRef = {
  meta: {
    dt: DT, steps: STEPS, virtual_seconds: STEPS * DT,
    lcg: { seed: LCG_SEED, a: 1664525, c: 1013904223, m: 4294967296 },
    audio: 'oscillator recorder (freq/type/start)', inject: '__inspect tail inside radio IIFE',
    push_schedule: PUSHES.map((p) => ({ step: p[0], cs: p[1], text: p[2], kind: p[3] })),
    alpha_law: 'age<FADE_IN?age/FADE_IN:1; ×(1-slot×0.28); fade>0? ×max(0,1-fade/0.6); clamp01',
  },
  steps,
};
fs.writeFileSync(OUT_DIR + '/radio_ref.json', JSON.stringify(radioRef, null, 1));
fs.writeFileSync(OUT_DIR + '/hud_ref.json', JSON.stringify({
  meta: {
    snapshots: ['empty', 'five', 'jam'],
    lcg_seed_jam: 0x51ed2701,
    note: 'jam snapshot draws glitch+noise from seeded LCG; replay tests replicate the LCG',
  },
  snapshots: hudOut,
}, null, 1));
fs.writeFileSync(OUT_DIR + '/meta2.json', JSON.stringify({
  src: SRC_PATH, src_sha256: sha(src),
  radio_iife_sha256: sha(radioIife),
  extracted: extracted,
  closure_notes: [
    'radio: whole radio IIFE extracted verbatim; __inspect injected inside body exposes rows/queue/cooldown/pendingWarn/clock for per-step trace (index.html untouched).',
    'hud: buildHUDData + 18 helper functions + 19 var lines + 3 objects (WING_CMD_NAME/FAC_KIND_NAME/C palette) extracted verbatim.',
    'THREE.Vector3 minimal stub keeps the quaternion law LIVE (playerForward not stubbed).',
    'original index.html builds fresh literals where loop branch pools (_mslWarnS/_lockDS/_podDS/relAlloc/_logOut) — VALUES identical, allocation profile differs (documented deviation).',
    'Godot hud_data adds range/bearing to contacts and takes state.rng_seed; tests replicate the LCG sequence for glitch/noise fields.',
    'audio: globalThis.__yukikazeAudio null → private AudioContext path (same oscillator law as unmuted solo run).',
  ],
  extractionTimestamp: new Date().toISOString(),
}, null, 1));
console.log('gen_ref2: radio_ref.json steps=' + steps.length +
  ' hud snapshots=' + Object.keys(hudOut).join(',') + ' meta2 written');
