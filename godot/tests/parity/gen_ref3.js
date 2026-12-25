'use strict';
/* Strict parity-reference generator #3 for the GDScript 1:1 port
 * (weapons / missile guidance / flare laws — the last behavior-contract-only
 * combat subsystems to receive strict parity).
 *
 * Extracts real source text (brace/regex matched, never retyped) from
 * C:/pinoeer/自制游戏/index.html (read-only Three.js original — same source
 * path as gen_ref2.js), evaluates in a vm sandbox with stubs, and emits
 * weapons_ref.json / meta3.json into this directory.
 * Zero deps. Deterministic (seeded LCG + fixed dt + scripted scenario driver).
 *
 * CLOSURE (traced by reading the call graph of the four targets):
 *   firePlayer   (6935)  双门机炮生成律 + PB_MAX shift
 *   fireMissiles (6946)  导弹齐射生成律（lockT/mslTarget 门）
 *   updateBullets(9233)  弹体积分 + 扫掠段命中 + 设施/敌/友/玩家/FAF 分支
 *   updateMissiles(9390) 速度矢量滞后制导 + 地形 LOS + 诱弹吸引 + 命中/坠毁
 *   updateFx     (9695)  热诱弹逻辑核（阻力/下坠/寿命/尾迹）——整函数提取，
 *                        clouds/parts/texts 以空数组参与（表现层循环自然 no-op）
 *   dropFlares   (7034)  齐射生成 + 诱骗联动（3000 内敌导弹 60% 丢锁）
 *   依赖链：killEnemy/killFriendly/hurtPlayer/facilityHitCheck/destroyFacility/
 *     facRadarAlive/diffMul/segDist2/rand/clamp/smoothstep/maskOf/effMask/
 *     aglOf/terrainLOS/playerForward/playerRight（全部提取）。
 * STUBS（documented in meta3.json）:
 *   terrainHeightAt → 常数 100.0（任务指定「terrain height fn stubbed constant」）
 *   updateBanBullets → no-op（banPool 全场景为空；移植 update_bullets 亦不含该调用——
 *     上游调用在空池上行为中性，两侧对称）
 *   sfx/addTextP/addText3D/addKillMark/hitFx/boomFx/removeAiFx/scene.remove → no-op
 *     （表现/音效副作用，无逻辑字段变更）
 *   radio = null（radio.push 全部 if(radio) 门跳过；msWarnCd 逻辑字段仍 trace）
 *   Math.random → 上游同式种子 LCG：s = (s*1103515245+12345) & 0x7fffffff（JS double
 *     语义原样——vm 内真实 JS 运算），seed 987654321（recorded in meta3）
 *   THREE.Vector3 minimal（set/applyQuaternion——quaternion law kept live）
 *   flarePool 视觉字段（flash/core/smoke/spr 精灵）→ 最小 stub；trace 仅逻辑字段
 *
 * SCENARIOS（dt = 1/60，600 steps；player q = identity → f=(0,0,-1) r=(1,0,0) exact）:
 *   straight_shot  静止敌机 (0,500,-1200) hp300；每 3 步 firePlayer；step 60/130 dropFlares
 *   lead_shot      横移敌机 (300,500,-1200) vx=-300（直线瞄准线 intercept——lead 语义）
 *   missile_maneuver  step 函数机动敌机 (±800, 500, -2500) hp60；step 0 fireMissiles×2
 *                    （lockT=1/mslTarget=敌）；step 120 手工敌导弹（hostile, target=player）；
 *                    step 240 dropFlares（诱骗联动 + 诱弹吸引律）
 * 全部坐标/速度为精确可表示值（无超越函数进入生成路径；pow(0.94,dt*60) 唯一
 * libm 差异源 → 1e-3 容差吸收）。
 *
 * DEVIATIONS DOCUMENTED (meta3.json):
 *   1. m.life 死检查（updateMissiles 9450 `if (m.life <= 0)`）：本参考源（main 检出）
 *      仍含该死检查；loop 分支 fdde0b3 已删除。两侧行为恒等（life 全树无递减，
 *      检查永不触发）——移植 weapons.gd 与 post-fix 上游一致（MSL_LIFE 注释「死字段」）。
 *   2. updateMissiles 9417 空 if 块（tgt 刚置空恒真 + 空体）：fdde0b3 删除；行为中性。
 *   3. 移植 update_bullets 不含 updateBanBullets 调用（见 STUBS）。
 *   4. 移植 f/r 经 Vector3（real_t f32 量化）；本参考 f/r 为 identity-quaternion
 *      精确值 (0,0,-1)/(1,0,0)（f32 精确表示）——两侧消费同值。
 */
const fs = require('fs');
const crypto = require('crypto');
const vm = require('vm');

const SRC_PATH = 'C:/pinoeer/自制游戏/index.html';
const OUT_DIR = __dirname;
const src = fs.readFileSync(SRC_PATH, 'utf8');

/* ---------- extraction primitives (same discipline as gen_ref.js/gen_ref2.js) ---------- */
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
  const re = new RegExp('^var\\s+' + name + '\\b[^\\n]*', 'm');
  const m = re.exec(src);
  if (!m) throw new Error('var line not found: ' + name);
  return m[0];
}
function extractVarObj(name) {
  const re = new RegExp('(?:var|const)\\s+' + name + '\\s*=\\s*\\{');
  const m = re.exec(src);
  if (!m) throw new Error('var obj not found: ' + name);
  const ob = src.indexOf('{', m.index);
  return src.slice(m.index, findBalanced(src, ob));
}
const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');

/* ---------- extract sources ---------- */
const FN_NAMES = ['firePlayer', 'fireMissiles', 'dropFlares', 'updateBullets',
  'updateMissiles', 'updateFx', 'killEnemy', 'killFriendly', 'hurtPlayer',
  'facilityHitCheck', 'destroyFacility', 'facRadarAlive', 'diffMul', 'segDist2',
  'rand', 'clamp', 'smoothstep', 'maskOf', 'effMask', 'aglOf', 'terrainLOS',
  'playerForward', 'playerRight'];
const fns = {};
const fnHashes = {};
for (const n of FN_NAMES) { fns[n] = extractFn(n); fnHashes[n] = sha(fns[n]); }

const VAR_NAMES = ['state', 'MODE', 'radio', 'gameOpts', 'score', 'gtime', 'hurtT',
  'mslTarget', 'PB_MAX', 'pBullets', 'missiles', 'jamAdapt', 'maskStats',
  'msWarnCd', 'combatStats', 'facStats', 'banStats', 'flarePool', 'FLARE_SHOT_CD',
  'flareCdT', 'flareHeld', 'FAC_KIND_NAME', 'FAC_SCALE', 'FAC_H', 'clouds', 'faf',
  '_vFwd'];
const varLines = {};
const varHashes = {};
for (const n of VAR_NAMES) { varLines[n] = extractVarLine(n); varHashes[n] = sha(varLines[n]); }
const cObj = extractVarObj('C');
const cHash = sha(cObj);

/* ---------- sandbox ---------- */
function makeCtx() {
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
  }
  const ctx = vm.createContext({
    THREE: { Vector3: V3 },
    console,
  });
  // seeded LCG — upstream expression verbatim (JS double semantics)
  let s = 987654321;
  ctx.__lcg = () => { s = (s * 1103515245 + 12345) & 0x7fffffff; return s / 0x7fffffff; };
  vm.runInContext('Math.random = globalThis.__lcg;', ctx);
  // stubs
  vm.runInContext(`
    function terrainHeightAt(x, z){ return 100.0; }
    function updateBanBullets(dt){}
    var fxSprites = [];
    var killMarks = [];
    function updateFxSprites(dt){}
    function sfx(){}
    function addTextP(){}
    function addText3D(){}
    function addKillMark(){}
    function hitFx(){}
    function boomFx(){}
    function removeAiFx(e){}
    var scene = { remove: function(){} };
  `, ctx);
  // extracted var lines + C palette + functions
  let pre = cObj + '\n';
  for (const n of VAR_NAMES) pre += varLines[n] + '\n';
  vm.runInContext(pre, ctx);
  let body = '';
  for (const n of FN_NAMES) body += fns[n] + '\n';
  vm.runInContext(body, ctx);
  vm.runInContext("MODE = 'recon'; state = 'playing';", ctx);
  return ctx;
}

/* ---------- flare pool (logical fields + visual stubs) ---------- */
function visStub() {
  return { visible: false, position: { set() {} }, scale: { setScalar() {} }, material: { opacity: 0 } };
}
function buildFlarePool(ctx) {
  vm.runInContext(`
    flarePool = [];
    for (var fi = 0; fi < FL_MAX; fi++){
      var tr = [];
      for (var tk = 0; tk < FL_TRAIL; tk++)
        tr.push({ t: 0, life: 1.25, alive: false, spr: ${JSON.stringify('')} , __vis: true });
      flarePool.push({ x: 0, y: 0, z: 0, vx: 0, vy: 0, vz: 0, t: 0, life: 2.6,
        alive: false, trailT: 0, own: '', trail: tr,
        flash: null, core: null, smoke: null });
    }
    for (var fi2 = 0; fi2 < flarePool.length; fi2++){
      var fp = flarePool[fi2];
      fp.flash = __visStub(); fp.core = __visStub(); fp.smoke = __visStub();
      for (var tk2 = 0; tk2 < fp.trail.length; tk2++) fp.trail[tk2].spr = __visStub();
    }
  `, Object.assign(ctx, { __visStub: visStub }));
}

/* ---------- scenario runner ---------- */
const DT = 1 / 60;
const STEPS = 600;

function baseState(ctx, enemy) {
  vm.runInContext(`
    pBullets = []; eBullets = []; enemies = []; friendlies = [];
    parts = []; texts = []; missiles = []; flares = []; anomalies = [];
    fakeEchoes = []; facilities = []; bansheeRef = null;
    score = 0; best = 0; kills = 0; wave = 0;
    jamAdapt = 0; combatStats = { shots: 0, hits: 0, kills: 0, lastHit: -1 };
    facStats = { n: 0, destroyed: 0, samFire: 0, scanDone: 0, swapN: 0 };
    maskStats = { losBlocks: 0, misses: 0, crashes: 0 };
    banStats = { ciwsFire: 0, ciwsHit: 0, mslFire: 0, mslHit: 0, mslSelf: 0, friendlyHit: 0, tgtN: 0 };
    msWarnCd = 0; hurtT = 0; shake = 0; gameoverTimer = 0;
    flareCdT = 0; lockT = 0; mslTarget = null;
    player = { x: 0, y: 500, z: 0, vx: 0, vy: 0, vz: 0,
      q: { x: 0, y: 0, z: 0, w: 1 }, alive: true, msl: 0, flareN: 128,
      hp: 100, shield: 0, inv: 0, r: 14, hitR: 14,
      scanTarget: null, scanT: 0 };
    gameOpts.diff = 'normal';
  `, ctx);
  if (enemy) vm.runInContext('enemies.push(' + JSON.stringify(enemy) + ');', ctx);
  // tag enemies with stable id
  vm.runInContext('for (var ei = 0; ei < enemies.length; ei++) enemies[ei].__id = ei;', ctx);
}

function snap(ctx, step, t) {
  return vm.runInContext(`(function(){
    function bSnap(arr){
      var out = [];
      for (var i = 0; i < arr.length; i++){
        var b = arr[i];
        if (!b.alive) continue;
        out.push([b.__id, b.x, b.y, b.z, b.vx, b.vy, b.vz, b.t, b.life]);
      }
      return out;
    }
    function mSnap(){
      var out = [];
      for (var i = 0; i < missiles.length; i++){
        var m = missiles[i];
        out.push([m.__id, m.x, m.y, m.z, m.vx, m.vy, m.vz, m.t, m.boost,
                  m.alive ? 1 : 0, m.target ? 1 : 0]);
      }
      return out;
    }
    function fSnap(){
      var out = [];
      for (var i = 0; i < flares.length; i++){
        var f = flares[i];
        var ta = 0, tt = -1;
        for (var k = 0; k < f.trail.length; k++){
          if (f.trail[k].alive){ ta++; if (tt < 0) tt = f.trail[k].t; }
        }
        out.push([f.__id, f.x, f.y, f.z, f.vx, f.vy, f.vz, f.t,
                  f.alive ? 1 : 0, f.trailT, f.own, ta, tt]);
      }
      return out;
    }
    var es = [];
    for (var i = 0; i < enemies.length; i++){
      var e = enemies[i];
      es.push([e.__id, e.x, e.y, e.z, e.hp, e.flash, e.alive ? 1 : 0, e.dying]);
    }
    return {
      step: ${step}, t: ${t},
      pBullets: bSnap(pBullets), eBullets: bSnap(eBullets),
      missiles: mSnap(), flares: fSnap(), enemies: es,
      player: [player.hp, player.shield, player.inv, player.msl, player.flareN,
               player.alive ? 1 : 0],
      globals: [score, kills, jamAdapt, combatStats.kills, maskStats.losBlocks,
                maskStats.misses, maskStats.crashes, banStats.mslHit, banStats.mslSelf,
                msWarnCd, hurtT, facStats.destroyed]
    };
  })()`, ctx);
}

function runScenario(name, setup, stepDriver) {
  const ctx = makeCtx();
  buildFlarePool(ctx);
  setup(ctx);
  let nextId = 1000;
  const tag = {
    bullets: () => { for (const b of ctx.pBullets) if (b.__id === undefined) b.__id = nextId++; },
    missiles: () => { for (const m of ctx.missiles) if (m.__id === undefined) m.__id = nextId++; },
    flares: () => { for (const f of ctx.flares) if (f.__id === undefined) f.__id = nextId++; },
  };
  const trace = [];
  const events = [];
  let prev = null;
  for (let step = 0; step < STEPS; step++){
    const t = step * DT;
    // scenario driver (fires/drops/kinematics) BEFORE updates — input-event placement
    stepDriver(ctx, step, t, tag);
    vm.runInContext('updateBullets(' + DT + '); updateMissiles(' + DT + '); updateFx(' + DT + ');', ctx);
    const s = snap(ctx, step, t);
    // event derivation (identical rules replayed by the GDScript test)
    if (prev){
      for (const e of s.enemies){
        const pe = prev.enemies.find((p) => p[0] === e[0]);
        if (!pe) continue;
        if (e[4] < pe[4]) events.push({ kind: 'bullet_hit', step, target: e[0] });
        if (e[6] === 0 && pe[6] === 1) events.push({ kind: 'friendly_gone', step, target: e[0] });
        if (pe[7] <= 0 && e[7] > 0) events.push({ kind: 'kill', step, target: e[0] });
      }
      if (s.player[0] < prev.player[0] || s.player[1] < prev.player[1])
        events.push({ kind: 'player_hit', step });
      const prevM = new Map(prev.missiles.map((m) => [m[0], m]));
      for (const m of s.missiles){
        const pm = prevM.get(m[0]);
        if (pm && pm[9] === 1 && m[9] === 0) events.push({ kind: 'missile_detonate', step, id: m[0] });
      }
      for (const pm of prev.missiles){
        if (!s.missiles.find((m) => m[0] === pm[0]))
          events.push({ kind: 'missile_gone', step, id: pm[0] });
      }
      const prevF = new Map(prev.flares.map((f) => [f[0], f]));
      for (const f of s.flares){
        const pf = prevF.get(f[0]);
        if (pf && pf[8] === 1 && f[8] === 0) events.push({ kind: 'flare_expired', step, id: f[0] });
      }
      for (const pf of prev.flares){
        if (!s.flares.find((f) => f[0] === pf[0]))
          events.push({ kind: 'flare_gone', step, id: pf[0] });
      }
      if (s.globals[4] > prev.globals[4]) events.push({ kind: 'los_block', step });
      if (s.globals[6] > prev.globals[6]) events.push({ kind: 'terrain_crash', step });
    }
    trace.push(s);
    prev = s;
  }
  return { scenario: name, dt: DT, steps: STEPS, trace, events };
}

/* ---------- scenario definitions ---------- */
const ENEMY_JAM = { x: 0, y: 500, z: -1200, hp: 300, alive: true, dying: 0,
  r: 14, flash: 0, type: 'jam', ai: 'jam', score: 100, special: false };

function setupStraight(ctx){
  baseState(ctx, ENEMY_JAM);
  return {};
}
function setupLead(ctx){
  baseState(ctx, Object.assign({}, ENEMY_JAM, { x: 300, vx: -300 }));
  return {};
}
function setupMissile(ctx){
  baseState(ctx, { x: 0, y: 500, z: -2500, hp: 60, alive: true, dying: 0,
    r: 14, flash: 0, type: 'jam', ai: 'jam', score: 100, special: false });
  vm.runInContext('player.msl = 4; lockT = 1.0; mslTarget = enemies[0];', ctx);
  return {};
}

const scenarios = [];

// S1: straight shot at stationary target + flare law trace
scenarios.push(runScenario('straight_shot', setupStraight, (ctx, step, t, tag) => {
  if (step % 3 === 0){ vm.runInContext('firePlayer();', ctx); tag.bullets(); }
  if (step === 60 || step === 130){
    vm.runInContext('dropFlares();', ctx);
    tag.flares();
  }
  tag.missiles(); tag.bullets(); tag.flares();
}));

// S2: lead shot — crossing target intercepts the straight aim line
scenarios.push(runScenario('lead_shot', setupLead, (ctx, step, t, tag) => {
  vm.runInContext('enemies[0].x += -300 * ' + DT + ';', ctx);
  if (step % 3 === 0){ vm.runInContext('firePlayer();', ctx); tag.bullets(); }
  tag.missiles(); tag.bullets(); tag.flares();
}));

// S3: missile volley at step-function maneuvering target + hostile missile + flares
scenarios.push(runScenario('missile_maneuver', setupMissile, (ctx, step, t, tag) => {
  // step-function maneuver (exact on both sides: floor/mod comparisons only);
  // ±300 amplitude keeps the target inside the turn-2.4 missiles' catch envelope
  vm.runInContext('enemies[0].x = (Math.floor(' + t + ' / 3.0) % 2 === 0) ? 300.0 : -300.0;', ctx);
  if (step === 0 || step === 300){
    vm.runInContext('fireMissiles();', ctx);
    tag.missiles();
  }
  if (step === 120){
    vm.runInContext(`missiles.push({ x: 300, y: 520, z: 1800,
      vx: -165, vy: -11, vz: -990, hostile: true, turn: 2.6, spd: 400,
      life: 4.5, t: 0, boost: 0.3, target: player, trail: [], alive: true, faf: true });`, ctx);
    tag.missiles();
  }
  if (step === 240){
    vm.runInContext('dropFlares();', ctx);
    tag.flares();
  }
  tag.missiles(); tag.bullets(); tag.flares();
}));

/* ---------- emit ---------- */
const out = {
  format: 'weapons_ref_v1',
  dt: DT,
  steps: STEPS,
  terrainH: 100.0,
  lcgSeed: 987654321,
  fireCadenceSteps: 3,
  scenarios,
};
fs.writeFileSync(OUT_DIR + '/weapons_ref.json', JSON.stringify(out));

const meta = {
  generator: 'gen_ref3.js',
  sourceFile: SRC_PATH,
  sourceSha256: sha(src),
  commitSHA: require('child_process').execSync('git -C C:/pinoeer/自制游戏 rev-parse --short HEAD').toString().trim(),
  nodeVersion: process.version,
  extractionTimestamp: new Date().toISOString(),
  dt: DT,
  steps: STEPS,
  terrainHeightStub: 100.0,
  lcgSeed: 987654321,
  functionSourceHashes: fnHashes,
  varSourceHashes: varHashes,
  cPaletteHash: cHash,
  stubs: {
    terrainHeightAt: 'constant 100.0 (task-specified)',
    updateBanBullets: 'no-op (banPool empty in all scenarios; ported update_bullets also omits the call — upstream call behavior-neutral on empty pool)',
    sfx_addTextP_addText3D_addKillMark_hitFx_boomFx_removeAiFx_sceneRemove: 'no-op (presentation/audio side effects, no logic fields)',
    radio: 'null (all radio.push guarded by if(radio); msWarnCd logic field still traced)',
    updateFxSprites: 'no-op + fxSprites=[] (particle sprite layer; boomFx/hitFx stubbed → fxSprites stays empty → behaviorally no-op)',
    mathRandom: 'upstream-expression seeded LCG s=(s*1103515245+12345)&0x7fffffff, seed 987654321 (JS double semantics — real JS in vm)',
    THREE_Vector3: 'minimal set/applyQuaternion (quaternion law kept live)',
    flarePoolVisuals: 'flash/core/smoke/spr sprite stubs; trace carries logical fields only',
  },
  deviations: [
    'm.life dead check (updateMissiles 9450): present in this reference source (main checkout); removed on loop by fdde0b3. Behaviorally identical (life never decremented tree-wide; check never fires). Ported weapons.gd matches the POST-fix upstream (MSL_LIFE documented dead field).',
    'updateMissiles 9417 empty if block (tgt just nulled → always true, empty body): removed on loop by fdde0b3; behavior-neutral.',
    'Ported update_bullets omits the upstream updateBanBullets call (stubbed no-op here — symmetric).',
    'Ported f/r travel through Vector3 (real_t f32); reference f/r are identity-quaternion exact values (0,0,-1)/(1,0,0) — f32-exact, both sides consume identical values.',
  ],
  scenarios: {
    straight_shot: 'stationary enemy (0,500,-1200) hp300; firePlayer every 3 steps; dropFlares step 60/130',
    lead_shot: 'crossing enemy (300,500,-1200) vx=-300 intercepts the straight aim line (lead semantics); firePlayer every 3 steps',
    missile_maneuver: 'step-function maneuvering enemy (±300,500,-2500) hp60; fireMissiles×2 step 0 + ×2 step 300 (lockT=1/mslTarget); hostile missile step 120 (target=player); dropFlares step 240 (decoy link + flare attraction); enemy dies mid-flight → in-flight missiles exercise target-loss-on-death',
  },
};
fs.writeFileSync(OUT_DIR + '/meta3.json', JSON.stringify(meta, null, 1));
console.log('weapons_ref.json + meta3.json written');
console.log('scenarios:', scenarios.map((s) => s.scenario + ':' + s.events.length + ' events').join(', '));