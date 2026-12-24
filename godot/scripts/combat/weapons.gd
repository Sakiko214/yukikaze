# weapons.gd — P2b-LOGIC：武器/弹道/伤害 独立逻辑移植（index.html 当前树实证锚点）。
#
# 纯逻辑静态类：无 Node/场景树/渲染依赖；全部状态经注入的 state Dictionary 进出。
# 上游自包含的算术 1:1 移植；上游触达全局处（player 四元数/吊舱/地形/随机数）作输入。
# 视觉/音效/HUD 副作用（boomFx/sfx/addTextP/radio/scene.remove/精灵动画）不在移植范围——
# 逻辑字段（hp/dying/alive/flash/score/jam_adapt/...）原样变更，调用方据 state 驱动表现层。
#
# == 上游锚点（grep 实证，2026-12-25 当前树）==
#   firePlayer        6102  双门机炮 ±0.15、初速 1200、r14、life 1.5、dmg 1、PB_MAX=48 shift
#   fireMissiles      6113  n=min(2,msl)、侧向 ±58/±200、初始 v=f*420+up60、turn 2.4、spd 640、
#                           life 78（上游从未递减——死字段，见 update_missiles 注释）、boost 0.2
#   dropFlares        6201  池 FL_MAX=18、齐射 2~3、错开 −i*0.05、flareN −=1/簇、冷却 0.3、
#                           诱骗联动：3000 内敌导弹 60% 丢失目标
#   热诱弹更新        8920  阻力 0.94^(60dt)、下坠 −45、life 2.6、尾迹 0.1s/枚 life 1.25
#   updateBullets     8425  直线无阻力；扫掠段命中（t<0.15 用出生点，否则 prev→curr）；
#                           机炮对设施 ×12；假回波 60 击穿识破；FAF 弹 vs JAM；EB_MAX=48
#   updateMissiles    8583  速度矢量滞后追踪（非比例导航——见下）；地形 LOS 0.25s 节流；
#                           诱弹吸引 700/520/3.5dt、80 内诱爆；命中 rr=30+hitR
#   killEnemy         8543  dying=0.8（alive 保持 true）、jamAdapt+5 cap100、score+=e.score||100
#   killFriendly      8533  alive=false
#   hurtPlayer        8710  dmg=12*diffMul、护盾优先、inv=0.6
#   facilityHitCheck  1817  rr=32*4.5、dy 偏移 fh*0.27、FAF 设施免误伤
#   destroyFacility   1837  alive=false；油库殉爆 320 内敌 hp−=80；JAM score+500
#   terrainLOS/mask   8560  10 点采样 +30 余量；mask=1−smoothstep(250,900,agl)；雷达站存活 ×0.65
#   updateFakeEchoes  6010  冷却 28~55s 生成（jamAdapt>25）、life 8~15、吊舱锥内 1.2s 识破、
#                           近距 <900 消散
#
# == 制导律摘要（updateMissiles 8583-8690 实证）==
#   不是比例导航（无视线角速度项）。是**速度矢量一阶滞后追踪**：
#     want = unit(target − m) * m.spd
#     turn = m.turn * (dist<300 ? 2.2 : 1) * (1 − 0.55*effMask(target))
#     k2   = min(1, turn*dt)
#     v   += (want − v) * k2
#   即速度矢量以 turn rad/s 量级的增益指数逼近「指向目标的期望速度」；末段 300m 内
#   转向增益 ×2.2，地形遮蔽衰减至多 −55%。无目标：vy −= 60*dt 下坠。boost>0：v *= 1.02
#   （每帧——上游帧率依赖，原样保留）。m.life 上游从未递减（8637 的检查是死代码）。
#
# == state Dictionary 注入契约 ==
#   player: Dictionary      {x,y,z,vx,vy,vz: float, q: Quaternion, alive: bool,
#                            msl: int, msl_regen:=0.0, flare_n:=128（缺省即 FLARE_MAXN）,
#                            flare_r:=0.0, fire_cd:=0.0, gun_hot:=false,
#                            hp, shield, inv: float, hit_r?/r?: float}
#   f / r: Vector3          playerForward()/playerRight() 结果（单位向量；上游 5648/5649）
#   p_bullets / e_bullets: Array[Dictionary]
#       弹体字段 {x,y,z, ox,oy,oz（出生点）, vx,vy,vz, r, life, t, alive, dmg, px,py,pz（上一帧）}
#       e_bullets 另有 faf?: bool
#   enemies: Array[Dictionary]   {x,y,z,hp,alive,dying,r,flash, special?, ai?, type?, score?,
#                                 ew?, hit_r?}
#   friendlies: Array[Dictionary] {x,y,z,hp,alive,r,hit_r?}
#   facilities: Array[Dictionary] {x,y,z,hp,alive,faction:String,kind:String,flash}
#       kind ∈ radar/jammer/sam/comm/bunker（FAC_H 表键）
#   fake_echoes: Array[Dictionary] {x,y,z,alive,revealed,fake:true,t,life,confirm_t?}
#   missiles: Array[Dictionary]
#       {x,y,z, vx,vy,vz, hostile:bool, turn:float, spd:float, life:float, t, boost:float,
#        target:Dictionary|null, trail:Array, alive:true, lrm?/sam?/banAam?/faf?: bool}
#   flares: Array[Dictionary]     活跃热诱弹（flare_pool 的子集引用）
#   flare_pool: Array[Dictionary] FL_MAX=18 池对象
#       {x,y,z,vx,vy,vz,t,life:2.6,alive,trail_t, own, trail: Array[8]{t,life:1.25,alive}}
#   banshee: Dictionary|null      可选；非 null 时启用 bansheeHit 分支（机炮/导弹 vs 女妖）
#   jam_adapt: float, score: int, kills: int,
#   combat_stats: Dictionary {kills:int,...}, fac_stats: Dictionary {destroyed:int},
#   mask_stats: Dictionary {los_blocks:int,misses:int,crashes:int}, ban_stats?: Dictionary
#   diff_mul: float :=1.0         hurtPlayer 伤害系数
#   terrain_h: Callable(x,z)->float   terrainHeightAt（update_missiles/update_fake_echoes 必需）
#   banshee_hit: Callable(e,x,y,z)->float  可选（女妖部位命中倍率）
#   rng: Callable()->float [0,1)  可选；缺省为内部确定性 LCG（state["_rng_state"]）
#   pod_on: bool :=false, pod_ray: Callable()->Vector3  （update_fake_echoes 吊舱识破用）
#   fake_echo_cd: float :=22, mode: String:="recon", game_state: String:="playing"
#   flare_cd_t: float :=0.0, flare_held: bool :=false
#
# 注意（移植保真）：JS `a || b` 的 falsy 语义（0/undefined 走 b 分支）以 _js_or 复现
# （命中半径 e.hitR||e.r*1.4 等）；Dictionary 相等为深比较——上游按引用比较处
# （m.target===player、cands.indexOf(mslTarget)）以内容相等近似，候选实体须内容互异。
extends RefCounted

# ---- 机炮（firePlayer 6102 / 射速门 5925）----
const GUN_FIRE_CD := 0.05          # 1200rpm（20 发/s）
const BULLET_SPEED := 1200.0       # 机炮初速（匀速直线，无衰减）
const BULLET_R := 14.0
const BULLET_LIFE := 1.5
const BULLET_DMG := 1
const GUN_MUZZLE_FWD := 34.0
const GUN_LATERAL := 0.15          # 双门 ±0.15
const PB_MAX := 48
const EB_MAX := 48

# ---- 玩家导弹（fireMissiles 6113）----
const MSL_PER_VOLLEY := 2
const MSL_MUZZLE_FWD := 40.0
const MSL_MUZZLE_SIDE := 58.0
const MSL_MUZZLE_UP := 24.0
const MSL_INIT_FWD := 420.0
const MSL_INIT_SIDE := 200.0
const MSL_INIT_UP := 60.0
const MSL_TURN := 2.4
const MSL_SPD := 640.0
const MSL_LIFE := 78.0             # 上游从未递减（死字段）
const MSL_BOOST := 0.2
const MSL_BOOST_MUL := 1.02        # 每帧（上游帧率依赖，原样保留）
const MSL_REGEN_INTERVAL := 7.0    # msl<12 时 7s 回 1
const MSL_REGEN_CAP := 12

# ---- 导弹导引/终止（updateMissiles 8583）----
const MSL_NO_TARGET_GRAVITY := 60.0
const MSL_TRAIL_MAX := 14
const MSL_TERMINAL_DIST := 300.0
const MSL_TERMINAL_TURN_MUL := 2.2
const MSL_MASK_TURN_DECAY := 0.55
const MSL_LOS_INTERVAL := 0.25
const MSL_SAM_BOOST_GRACE := 4.0
const MSL_FACILITY_DMG := 30.0
const MSL_FACILITY_LOCKED_DMG := 999.0
const MSL_HIT_R_BASE := 30.0
const MSL_DMG := 30.0
const MSL_LRM_DMG := 90.0
const MSL_BANSHEE_DMG := 30.0
const MSL_FAKE_RELEASE_R := 1800.0
const MSL_PLAYER_R := 46.0
const MSL_WARN_R := 2600.0         # 雷达告警（上游仅驱动 radio——逻辑无副作用，保留常量）
const MSL_WARN_CD := 6.0

# ---- 热诱弹（dropFlares 6201 / 更新 8920）----
const FLARE_MAX := 18
const FLARE_TRAIL := 8
const FLARE_SHOT_CD := 0.3
const FLARE_MAXN := 128
const FLARE_RECHARGE := 3.5
const FLARE_LIFE := 2.6
const FLARE_STAGGER := 0.05
const FLARE_DRAG := 0.94           # 每帧基准（pow(0.94, dt*60)）
const FLARE_GRAVITY := 45.0
const FLARE_TRAIL_INTERVAL := 0.1
const FLARE_TRAIL_LIFE := 1.25
const FLARE_DECOY_R := 3000.0
const FLARE_DECOY_LOSS_P := 0.6
const FLARE_ATTRACT_R := 700.0
const FLARE_ATTRACT_SPD := 520.0
const FLARE_ATTRACT_GAIN := 3.5
const FLARE_DETONATE_R := 80.0
const FLARE_SALVO_MIN := 2
const FLARE_SALVO_MAX_EXTRA := 1   # n = min(flareN, 2 + floor(rand*2)) → 2~3

# ---- 设施（facilityHitCheck 1817 / destroyFacility 1837）----
const FAC_SCALE := 4.5
const FAC_H := {"radar": 49.0, "jammer": 77.0, "sam": 10.0, "comm": 44.0, "bunker": 14.0}
const FAC_HIT_R := 32.0 * 4.5
const FAC_HIT_Y_OFFSET := 0.27
const FAC_BULLET_DMG_MUL := 12.0   # 机炮对设施 ×12
const FAC_BUNKER_BLAST_R := 320.0
const FAC_BUNKER_BLAST_DMG := 80.0
const FAC_JAM_SCORE := 500

# ---- 地形遮蔽（8560）----
const MASK_AGL_FULL := 250.0
const MASK_AGL_NONE := 900.0
const MASK_LOS_CLEARANCE := 30.0
const MASK_LOS_SAMPLES := 10
const MASK_RADAR_SOFTEN := 0.65

# ---- 假回波（updateFakeEchoes 6010）----
const FAKE_CD_MIN := 28.0
const FAKE_CD_SPAN := 27.0         # rand(28,55)
const FAKE_JAM_ADAPT_GATE := 25.0
const FAKE_R_MIN := 3000.0
const FAKE_R_SPAN := 3500.0
const FAKE_LIFE_MIN := 8.0
const FAKE_LIFE_SPAN := 7.0
const FAKE_CONFIRM_R := 12000.0
const FAKE_CONFIRM_DOT := 0.985
const FAKE_CONFIRM_TIME := 1.2
const FAKE_CONFIRM_SCORE := 80
const FAKE_DESPAWN_R := 900.0
const FAKE_BULLET_HIT_R := 60.0

# ---- 玩家受击（hurtPlayer 8710）----
const HURT_DMG := 12.0
const HURT_INV := 0.6

# ---------------------------------------------------------------------------
# 基础助手
# ---------------------------------------------------------------------------

static func player_forward(q: Quaternion) -> Vector3:
	return q * Vector3(0.0, 0.0, -1.0)      # playerForward 5648

static func player_right(q: Quaternion) -> Vector3:
	return q * Vector3(1.0, 0.0, 0.0)       # playerRight 5649

# THREE segDist2（463）：点到线段平方距离（线段 clamp 参数 t）
static func seg_dist2(ax: float, ay: float, az: float, bx: float, by: float, bz: float,
		px: float, py: float, pz: float) -> float:
	var abx := bx - ax
	var aby := by - ay
	var abz := bz - az
	var apx := px - ax
	var apy := py - ay
	var apz := pz - az
	var ab2 := abx * abx + aby * aby + abz * abz
	var t := clampf((apx * abx + apy * aby + apz * abz) / ab2, 0.0, 1.0) if ab2 > 0.0 else 0.0
	var dx := apx - abx * t
	var dy := apy - aby * t
	var dz := apz - abz * t
	return dx * dx + dy * dy + dz * dz

# JS `a || b` falsy 语义（0/NaN/null/缺失 → b）
static func _js_or(a: Variant, b: Variant) -> Variant:
	if a == null:
		return b
	if a is float or a is int:
		var fa := float(a)
		if fa == 0.0 or is_nan(fa):
			return b
	return a

# 确定性 LCG（state 缺省 rng 时）；状态存 state["_rng_state"]
static func _rng(st: Dictionary) -> float:
	var rc: Variant = st.get("rng", null)
	if rc is Callable:
		return float((rc as Callable).call())
	var s: int = int(st.get("_rng_state", 0x2545F491))
	s = (s * 1103515245 + 12345) & 0x7FFFFFFF
	st["_rng_state"] = s
	return float(s) / float(0x7FFFFFFF)

static func _rand_range(st: Dictionary, lo: float, hi: float) -> float:
	return lo + _rng(st) * (hi - lo)

# ---------------------------------------------------------------------------
# 地形 / 设施 / 遮蔽
# ---------------------------------------------------------------------------

static func terrain_height(st: Dictionary, x: float, z: float) -> float:
	var rc: Variant = st.get("terrain_h", null)
	if rc is Callable:
		return float((rc as Callable).call(x, z))
	return 0.0

# terrainLOS（8560）：视线 10 点采样，低于地形 +30 即遮挡
static func terrain_los(st: Dictionary, x1: float, y1: float, z1: float,
		x2: float, y2: float, z2: float) -> bool:
	for i in range(1, MASK_LOS_SAMPLES + 1):
		var t := float(i) / 11.0
		var sx := x1 + (x2 - x1) * t
		var sy := y1 + (y2 - y1) * t
		var sz := z1 + (z2 - z1) * t
		if sy < terrain_height(st, sx, sz) + MASK_LOS_CLEARANCE:
			return false
	return true

static func agl_of(st: Dictionary, x: float, y: float, z: float) -> float:
	return y - terrain_height(st, x, z)

static func smoothstep3(x: float, mn: float, mx: float) -> float:
	var t := clampf((x - mn) / (mx - mn), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

static func mask_of(agl: float) -> float:
	return 1.0 - smoothstep3(agl, MASK_AGL_FULL, MASK_AGL_NONE)

static func fac_radar_alive(st: Dictionary) -> int:
	var n := 0
	for f in st.get("facilities", []):
		var fd: Dictionary = f
		if bool(fd.get("alive", false)) and String(fd.get("kind", "")) == "radar" \
				and String(fd.get("faction", "")) == "JAM":
			n += 1
	return n

# effMask（8560）：目标有效遮蔽（雷达站存活 → ×0.65）
static func eff_mask(st: Dictionary, tgt: Dictionary) -> float:
	if tgt.is_empty():
		return 0.0
	return mask_of(agl_of(st, float(tgt.get("x", 0.0)), float(tgt.get("y", 0.0)), float(tgt.get("z", 0.0)))) \
			* (MASK_RADAR_SOFTEN if fac_radar_alive(st) > 0 else 1.0)

# facilityHitCheck（1817）：FAF 设施免友军误伤；rr=32*4.5；dy 偏移 fh*0.27
static func facility_hit_check(st: Dictionary, x: float, y: float, z: float, dmg: float) -> bool:
	for f in st.get("facilities", []):
		var fd: Dictionary = f
		if not bool(fd.get("alive", false)) or String(fd.get("faction", "")) == "FAF":
			continue
		var fh := float(FAC_H.get(String(fd.get("kind", "")), 0.0)) * FAC_SCALE
		var dx := x - float(fd.get("x", 0.0))
		var dy := y - (float(fd.get("y", 0.0)) + fh * FAC_HIT_Y_OFFSET)
		var dz := z - float(fd.get("z", 0.0))
		if dx * dx + dy * dy + dz * dz < FAC_HIT_R * FAC_HIT_R:
			fd["hp"] = float(fd.get("hp", 0.0)) - dmg
			fd["flash"] = 0.1
			if float(fd["hp"]) <= 0.0:
				destroy_facility(st, fd)
			return true
	return false

# destroyFacility 逻辑核（1837）：油库殉爆范围伤害 + JAM 计分（视觉/电台略）
static func destroy_facility(st: Dictionary, f: Dictionary) -> void:
	f["alive"] = false
	var fh := float(FAC_H.get(String(f.get("kind", "")), 0.0)) * FAC_SCALE
	if String(f.get("kind", "")) == "bunker":
		for e in st.get("enemies", []):
			var ed: Dictionary = e
			if not bool(ed.get("alive", false)) or float(ed.get("dying", 0.0)) > 0.0:
				continue
			var ex := float(ed.get("x", 0.0)) - float(f.get("x", 0.0))
			var ey := float(ed.get("y", 0.0)) - (float(f.get("y", 0.0)) + fh * 0.3)
			var ez := float(ed.get("z", 0.0)) - float(f.get("z", 0.0))
			if ex * ex + ey * ey + ez * ez < FAC_BUNKER_BLAST_R * FAC_BUNKER_BLAST_R:
				ed["hp"] = float(ed.get("hp", 0.0)) - FAC_BUNKER_BLAST_DMG
				ed["flash"] = 0.15
				if float(ed["hp"]) <= 0.0 and not bool(ed.get("special", false)):
					kill_enemy(st, ed)
	if String(f.get("faction", "")) == "JAM":
		st["score"] = int(st.get("score", 0)) + FAC_JAM_SCORE
	var fs: Dictionary = st.get("fac_stats", {})
	fs["destroyed"] = int(fs.get("destroyed", 0)) + 1
	st["fac_stats"] = fs

# ---------------------------------------------------------------------------
# 机炮（firePlayer 6102 + 射速门 5925）
# ---------------------------------------------------------------------------

# 返回本次生成的弹体数组（2 枚，双门对称）
static func fire_bullet(st: Dictionary) -> Array:
	var player: Dictionary = st.get("player", {})
	var f: Vector3 = st.get("f", Vector3(0, 0, -1))
	var r: Vector3 = st.get("r", Vector3(1, 0, 0))
	var px := float(player.get("x", 0.0))
	var py := float(player.get("y", 0.0))
	var pz := float(player.get("z", 0.0))
	var spawned: Array = []
	var p_bullets: Array = st.get("p_bullets", [])
	for gi in [-1, 1]:
		var ox := px + f.x * GUN_MUZZLE_FWD + r.x * float(gi) * GUN_LATERAL
		var oy := py + f.y * GUN_MUZZLE_FWD + r.y * float(gi) * GUN_LATERAL
		var oz := pz + f.z * GUN_MUZZLE_FWD + r.z * float(gi) * GUN_LATERAL
		var b := {
			"x": ox, "y": oy, "z": oz, "ox": ox, "oy": oy, "oz": oz,
			"vx": f.x * BULLET_SPEED, "vy": f.y * BULLET_SPEED, "vz": f.z * BULLET_SPEED,
			"r": BULLET_R, "life": BULLET_LIFE, "t": 0.0, "alive": true,
			"dmg": float(BULLET_DMG), "px": ox, "py": oy, "pz": oz,
		}
		p_bullets.append(b)
		spawned.append(b)
	# if (pBullets.length > PB_MAX){ shift }
	if p_bullets.size() > PB_MAX:
		p_bullets.remove_at(0)
	st["p_bullets"] = p_bullets
	return spawned

# 射速门（5925）：fireCd<=0 且 !gunHot 且 wantFire → firePlayer；fireCd=0.05
static func tick_gun(st: Dictionary, dt: float, want_fire: bool) -> bool:
	var player: Dictionary = st.get("player", {})
	player["fire_cd"] = float(player.get("fire_cd", 0.0)) - dt
	if want_fire and float(player.get("fire_cd", 0.0)) <= 0.0 and not bool(player.get("gun_hot", false)):
		fire_bullet(st)
		player["fire_cd"] = GUN_FIRE_CD
		return true
	return false

# ---------------------------------------------------------------------------
# 玩家导弹（fireMissiles 6113）
# ---------------------------------------------------------------------------

# target 由调用方注入（上游门：lockT>=0.5 && mslTarget——调用方据锁定价决定传 target 或 null）
static func fire_missile(st: Dictionary, target: Variant) -> Array:
	var player: Dictionary = st.get("player", {})
	if int(player.get("msl", 0)) <= 0 or not bool(player.get("alive", true)):
		return []
	var n := mini(MSL_PER_VOLLEY, int(player.get("msl", 0)))
	var f: Vector3 = st.get("f", Vector3(0, 0, -1))
	var r: Vector3 = st.get("r", Vector3(1, 0, 0))
	var px := float(player.get("x", 0.0))
	var py := float(player.get("y", 0.0))
	var pz := float(player.get("z", 0.0))
	var spawned: Array = []
	var missiles: Array = st.get("missiles", [])
	for i in n:
		var side := -1 if i == 0 else 1
		var mx := px + f.x * MSL_MUZZLE_FWD + r.x * side * MSL_MUZZLE_SIDE
		var my := py + f.y * MSL_MUZZLE_FWD + r.y * side * MSL_MUZZLE_SIDE + MSL_MUZZLE_UP
		var mz := pz + f.z * MSL_MUZZLE_FWD + r.z * side * MSL_MUZZLE_SIDE
		var m := {
			"x": mx, "y": my, "z": mz,
			"vx": f.x * MSL_INIT_FWD + r.x * side * MSL_INIT_SIDE,
			"vy": f.y * MSL_INIT_FWD + r.y * side * MSL_INIT_SIDE + MSL_INIT_UP,
			"vz": f.z * MSL_INIT_FWD + r.z * side * MSL_INIT_SIDE,
			"hostile": false, "turn": float(MSL_TURN), "spd": float(MSL_SPD),
			"life": float(MSL_LIFE), "t": 0.0, "boost": float(MSL_BOOST),
			"target": target, "trail": [], "alive": true,
		}
		missiles.append(m)
		spawned.append(m)
		st["missiles"] = missiles
	player["msl"] = int(player.get("msl", 0)) - n
	return spawned

# ---------------------------------------------------------------------------
# 热诱弹（dropFlares 6201 / 更新 8920 / 回充 5936）
# ---------------------------------------------------------------------------

static func _new_flare_pool() -> Array:
	var pool: Array = []
	for i in FLARE_MAX:
		var trail: Array = []
		for k in FLARE_TRAIL:
			trail.append({"t": 0.0, "life": float(FLARE_TRAIL_LIFE), "alive": false})
		pool.append({"x": 0.0, "y": 0.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
			"t": 0.0, "life": float(FLARE_LIFE), "alive": false, "trail_t": 0.0,
			"own": "", "trail": trail})
	return pool

# 返回本次生成的热诱弹数组（上游返回 void——附加返回值便于测试观测）
static func drop_flare(st: Dictionary) -> Array:
	var player: Dictionary = st.get("player", {})
	if not bool(player.get("alive", true)):
		return []
	var flare_cd_t := float(st.get("flare_cd_t", 0.0))
	if flare_cd_t > 0.0:
		return []
	if not player.has("flare_n"):
		player["flare_n"] = FLARE_MAXN
	if int(player.get("flare_n", 0)) <= 0:
		return []
	var n := mini(int(player.get("flare_n", 0)),
			FLARE_SALVO_MIN + int(floor(_rng(st) * float(FLARE_SALVO_MAX_EXTRA + 1))))
	var f: Vector3 = st.get("f", Vector3(0, 0, -1))
	var r: Vector3 = st.get("r", Vector3(1, 0, 0))
	var pool: Array = st.get("flare_pool", [])
	var flares: Array = st.get("flares", [])
	var spawned: Array = []
	var spawned_count := 0
	for i in n:
		var fl: Variant = null
		for j in pool.size():
			if not bool((pool[j] as Dictionary).get("alive", false)):
				fl = pool[j]
				break
		if fl == null:
			# 池满：循环回收最旧的活跃弹（不因池空而卡住）
			var ot := 1e18
			for j in pool.size():
				var pd: Dictionary = pool[j]
				if bool(pd.get("alive", false)) and float(pd.get("t", 0.0)) < ot:
					ot = float(pd.get("t", 0.0))
					fl = pd
			if fl == null:
				break
			var oi := flares.find(fl)
			if oi >= 0:
				flares.remove_at(oi)
		var side := -1 if i % 2 == 0 else 1     # 左右喷口交替
		var fdd: Dictionary = fl
		fdd["alive"] = true
		fdd["t"] = -float(i) * FLARE_STAGGER    # 微错开 → 展开成扇面
		fdd["trail_t"] = 0.0
		fdd["x"] = float(player.get("x", 0.0)) + r.x * side * 26.0 - f.x * 26.0
		fdd["y"] = float(player.get("y", 0.0)) + 6.0
		fdd["z"] = float(player.get("z", 0.0)) + r.z * side * 26.0 - f.z * 26.0
		# 继承玩家速度，再叠加向后/侧偏/下坠初速
		fdd["vx"] = float(player.get("vx", 0.0)) - f.x * _rand_range(st, 30.0, 60.0) + r.x * side * _rand_range(st, 8.0, 15.0)
		fdd["vy"] = float(player.get("vy", 0.0)) + _rand_range(st, -10.0, -5.0)
		fdd["vz"] = float(player.get("vz", 0.0)) - f.z * _rand_range(st, 30.0, 60.0) + r.z * side * _rand_range(st, 8.0, 15.0)
		fdd["own"] = "player"
		var tr: Array = fdd.get("trail", [])
		for j in tr.size():
			(tr[j] as Dictionary)["alive"] = false
		flares.append(fdd)
		spawned.append(fdd)
		spawned_count += 1
	st["flares"] = flares
	if spawned_count > 0:
		player["flare_n"] = int(player.get("flare_n", 0)) - 1   # 每簇 −1（上游语义）
		st["flare_cd_t"] = FLARE_SHOT_CD
		# 联动：近距来袭导弹被引开（转向热诱弹 + 概率直接丢失锁定）
		var decoyed := 0
		for m in st.get("missiles", []):
			var md: Dictionary = m
			if not bool(md.get("hostile", false)) or not bool(md.get("alive", true)):
				continue
			var ddx := float(md.get("x", 0.0)) - float(player.get("x", 0.0))
			var ddy := float(md.get("y", 0.0)) - float(player.get("y", 0.0))
			var ddz := float(md.get("z", 0.0)) - float(player.get("z", 0.0))
			if ddx * ddx + ddy * ddy + ddz * ddz > FLARE_DECOY_R * FLARE_DECOY_R:
				continue
			if _rng(st) < FLARE_DECOY_LOSS_P:
				md["target"] = null             # 短暂打断锁定
			decoyed += 1
	return spawned

# 热诱弹更新（8920-8975 逻辑核；精灵动画为表现层，不移植）
static func update_flares(st: Dictionary, dt: float) -> void:
	st["flare_cd_t"] = maxf(0.0, float(st.get("flare_cd_t", 0.0)) - dt)
	var flares: Array = st.get("flares", [])
	for i in range(flares.size() - 1, -1, -1):
		var fl: Dictionary = flares[i]
		fl["t"] = float(fl.get("t", 0.0)) + dt
		if float(fl["t"]) < 0.0:
			continue                            # 齐射错开延迟
		var drag_f := pow(FLARE_DRAG, dt * 60.0)   # 指数阻力（≈0.94/帧）
		fl["vx"] = float(fl.get("vx", 0.0)) * drag_f
		fl["vz"] = float(fl.get("vz", 0.0)) * drag_f
		fl["vy"] = float(fl.get("vy", 0.0)) * drag_f - FLARE_GRAVITY * dt   # 下坠
		fl["x"] = float(fl.get("x", 0.0)) + float(fl["vx"]) * dt
		fl["y"] = float(fl.get("y", 0.0)) + float(fl["vy"]) * dt
		fl["z"] = float(fl.get("z", 0.0)) + float(fl["vz"]) * dt
		# 尾迹烟点：每 0.1s 一枚（池内复用）
		fl["trail_t"] = float(fl.get("trail_t", 0.0)) + dt
		if float(fl["trail_t"]) > FLARE_TRAIL_INTERVAL:
			fl["trail_t"] = 0.0
			var tr: Array = fl.get("trail", [])
			for tk in tr.size():
				var tp: Dictionary = tr[tk]
				if bool(tp.get("alive", false)):
					continue
				tp["alive"] = true
				tp["t"] = 0.0
				break
		if float(fl["t"]) >= float(fl.get("life", FLARE_LIFE)):
			fl["alive"] = false
			flares.remove_at(i)
	# 尾迹烟点：膨胀 + 淡出（父弹死后仍继续消散）
	var pool: Array = st.get("flare_pool", [])
	for p in pool:
		var tr2: Array = (p as Dictionary).get("trail", [])
		for tk2 in tr2.size():
			var tp2: Dictionary = tr2[tk2]
			if not bool(tp2.get("alive", false)):
				continue
			tp2["t"] = float(tp2.get("t", 0.0)) + dt
			var kk := float(tp2["t"]) / float(tp2.get("life", FLARE_TRAIL_LIFE))
			if kk >= 1.0:
				tp2["alive"] = false

# 弹药回充（5932-5941）：干扰弹 3.5s 回 1（cap 128）；导弹 msl<12 时 7s 回 1
static func tick_ammo(st: Dictionary, dt: float) -> void:
	var player: Dictionary = st.get("player", {})
	if not player.has("flare_n"):
		player["flare_n"] = FLARE_MAXN
	if int(player.get("flare_n", 0)) < FLARE_MAXN:
		player["flare_r"] = float(player.get("flare_r", 0.0)) + dt
		if float(player["flare_r"]) > FLARE_RECHARGE:
			player["flare_r"] = 0.0
			player["flare_n"] = int(player.get("flare_n", 0)) + 1
	if int(player.get("msl", 0)) < MSL_REGEN_CAP:
		player["msl_regen"] = float(player.get("msl_regen", 0.0)) + dt
		if float(player["msl_regen"]) > MSL_REGEN_INTERVAL:
			player["msl_regen"] = 0.0
			player["msl"] = int(player.get("msl", 0)) + 1

# ---------------------------------------------------------------------------
# 弹体更新（updateBullets 8425-8530）
# ---------------------------------------------------------------------------

static func update_bullets(st: Dictionary, dt: float) -> void:
	var p_bullets: Array = st.get("p_bullets", [])
	var e_bullets: Array = st.get("e_bullets", [])
	var player: Dictionary = st.get("player", {})
	var enemies: Array = st.get("enemies", [])
	var friendlies: Array = st.get("friendlies", [])
	var fake_echoes: Array = st.get("fake_echoes", [])

	# 积分（直线，无阻力/重力）+ 寿命
	for arr in [p_bullets, e_bullets]:
		for b in arr:
			var bd: Dictionary = b
			if not bool(bd.get("alive", true)):
				continue
			bd["t"] = float(bd.get("t", 0.0)) + dt
			bd["life"] = float(bd.get("life", 0.0)) - dt
			bd["px"] = bd.get("x", 0.0)
			bd["py"] = bd.get("y", 0.0)
			bd["pz"] = bd.get("z", 0.0)
			bd["x"] = float(bd.get("x", 0.0)) + float(bd.get("vx", 0.0)) * dt
			bd["y"] = float(bd.get("y", 0.0)) + float(bd.get("vy", 0.0)) * dt
			bd["z"] = float(bd.get("z", 0.0)) + float(bd.get("vz", 0.0)) * dt
			if float(bd.get("life", 0.0)) <= 0.0:
				bd["alive"] = false

	# 玩家子弹 vs 假目标：命中即识破消散
	for b in p_bullets:
		var bd: Dictionary = b
		if not bool(bd.get("alive", true)):
			continue
		for fk in fake_echoes:
			var fkd: Dictionary = fk
			if not bool(fkd.get("alive", true)):
				continue
			var fdx2 := float(bd.get("x", 0.0)) - float(fkd.get("x", 0.0))
			var fdy2 := float(bd.get("y", 0.0)) - float(fkd.get("y", 0.0))
			var fdz2 := float(bd.get("z", 0.0)) - float(fkd.get("z", 0.0))
			if fdx2 * fdx2 + fdy2 * fdy2 + fdz2 * fdz2 < FAKE_BULLET_HIT_R * FAKE_BULLET_HIT_R:
				bd["alive"] = false
				fkd["revealed"] = true
				break

	# 玩家子弹 vs 设施 / 敌机 / 女妖
	for b in p_bullets:
		var bd: Dictionary = b
		if not bool(bd.get("alive", true)):
			continue
		if facility_hit_check(st, float(bd.get("x", 0.0)), float(bd.get("y", 0.0)),
				float(bd.get("z", 0.0)), float(bd.get("dmg", 1.0)) * FAC_BULLET_DMG_MUL):
			bd["alive"] = false
			continue
		for e in enemies:
			var ed: Dictionary = e
			if not bool(ed.get("alive", true)) or float(ed.get("dying", 0.0)) > 0.0:
				continue
			var rr := float(bd.get("r", 14.0)) + float(_js_or(ed.get("hit_r", null), float(ed.get("r", 0.0)) * 1.4))
			# 扫掠段：t<0.15 用出生点，否则 prev→curr（JS `b.px || b.x` falsy 语义保留）
			var use_origin := float(bd.get("t", 0.0)) < 0.15
			var hx0 := float(bd.get("ox", 0.0)) if use_origin else float(_js_or(bd.get("px", null), bd.get("x", 0.0)))
			var hy0 := float(bd.get("oy", 0.0)) if use_origin else float(_js_or(bd.get("py", null), bd.get("y", 0.0)))
			var hz0 := float(bd.get("oz", 0.0)) if use_origin else float(_js_or(bd.get("pz", null), bd.get("z", 0.0)))
			if seg_dist2(hx0, hy0, hz0, float(bd.get("x", 0.0)), float(bd.get("y", 0.0)), float(bd.get("z", 0.0)),
					float(ed.get("x", 0.0)), float(ed.get("y", 0.0)), float(ed.get("z", 0.0))) < rr * rr:
				bd["alive"] = false
				ed["hp"] = float(ed.get("hp", 0.0)) - float(bd.get("dmg", 1.0))
				ed["flash"] = 0.12
				if float(ed["hp"]) <= 0.0 and not bool(ed.get("special", false)):
					kill_enemy(st, ed)
				break
		if bool(bd.get("alive", true)):
			var ban: Variant = st.get("banshee", null)
			if ban != null and (ban as Dictionary) != null:
				var bnd: Dictionary = ban
				if bool(bnd.get("alive", false)) and float(bnd.get("dying", 0.0)) <= 0.0:
					var brc: Variant = st.get("banshee_hit", null)
					if brc is Callable:
						var bmul := float((brc as Callable).call(bnd, float(bd.get("x", 0.0)),
								float(bd.get("y", 0.0)), float(bd.get("z", 0.0))))
						if bmul > 0.0:
							bd["alive"] = false
							bnd["hp"] = float(bnd.get("hp", 0.0)) - bmul
							bnd["flash"] = 0.12
							if float(bnd["hp"]) <= 0.0:
								kill_enemy(st, bnd)

	# JAM 子弹 vs 友军 / 玩家
	for b in e_bullets:
		var bd: Dictionary = b
		if not bool(bd.get("alive", true)) or bool(bd.get("faf", false)):
			continue
		for e in friendlies:
			var ed: Dictionary = e
			if not bool(ed.get("alive", true)):
				continue
			var rr2 := float(bd.get("r", 14.0)) + float(_js_or(ed.get("hit_r", null), ed.get("r", 0.0)))
			var fx0 := float(_js_or(bd.get("px", null), bd.get("x", 0.0)))
			var fy0 := float(_js_or(bd.get("py", null), bd.get("y", 0.0)))
			var fz0 := float(_js_or(bd.get("pz", null), bd.get("z", 0.0)))
			if seg_dist2(fx0, fy0, fz0, float(bd.get("x", 0.0)), float(bd.get("y", 0.0)), float(bd.get("z", 0.0)),
					float(ed.get("x", 0.0)), float(ed.get("y", 0.0)), float(ed.get("z", 0.0))) < rr2 * rr2:
				bd["alive"] = false
				ed["hp"] = float(ed.get("hp", 0.0)) - float(bd.get("dmg", 1.0))
				if float(ed["hp"]) <= 0.0:
					kill_friendly(st, ed)
				break
		if bool(bd.get("alive", true)) and bool(player.get("alive", true)) and float(player.get("inv", 0.0)) <= 0.0:
			var rr3 := float(bd.get("r", 14.0)) + float(_js_or(player.get("hit_r", null), player.get("r", 0.0))) - 10.0
			var gx0 := float(_js_or(bd.get("px", null), bd.get("x", 0.0)))
			var gy0 := float(_js_or(bd.get("py", null), bd.get("y", 0.0)))
			var gz0 := float(_js_or(bd.get("pz", null), bd.get("z", 0.0)))
			if seg_dist2(gx0, gy0, gz0, float(bd.get("x", 0.0)), float(bd.get("y", 0.0)), float(bd.get("z", 0.0)),
					float(player.get("x", 0.0)), float(player.get("y", 0.0)), float(player.get("z", 0.0))) < rr3 * rr3:
				bd["alive"] = false
				hurt_player(st)
				break

	# 清除死弹，保持数组规模
	for i in range(p_bullets.size() - 1, -1, -1):
		if not bool((p_bullets[i] as Dictionary).get("alive", true)):
			p_bullets.remove_at(i)
	for i in range(e_bullets.size() - 1, -1, -1):
		if not bool((e_bullets[i] as Dictionary).get("alive", true)):
			e_bullets.remove_at(i)
	while e_bullets.size() > EB_MAX:
		e_bullets.remove_at(0)

	# FAF 子弹 vs JAM
	for b in e_bullets:
		var bd: Dictionary = b
		if not bool(bd.get("alive", true)) or not bool(bd.get("faf", false)):
			continue
		for e in enemies:
			var ed: Dictionary = e
			if not bool(ed.get("alive", true)) or float(ed.get("dying", 0.0)) > 0.0 \
					or String(ed.get("ai", "")) != "jam":
				continue
			var rr4 := float(bd.get("r", 14.0)) + float(_js_or(ed.get("hit_r", null), float(ed.get("r", 0.0)) * 1.3))
			var hx4 := float(_js_or(bd.get("px", null), bd.get("x", 0.0)))
			var hy4 := float(_js_or(bd.get("py", null), bd.get("y", 0.0)))
			var hz4 := float(_js_or(bd.get("pz", null), bd.get("z", 0.0)))
			if seg_dist2(hx4, hy4, hz4, float(bd.get("x", 0.0)), float(bd.get("y", 0.0)), float(bd.get("z", 0.0)),
					float(ed.get("x", 0.0)), float(ed.get("y", 0.0)), float(ed.get("z", 0.0))) < rr4 * rr4:
				bd["alive"] = false
				ed["hp"] = float(ed.get("hp", 0.0)) - float(bd.get("dmg", 1.0))
				ed["flash"] = 0.12
				if float(ed["hp"]) <= 0.0:
					kill_enemy(st, ed)
				break
	st["p_bullets"] = p_bullets
	st["e_bullets"] = e_bullets

# ---------------------------------------------------------------------------
# 导弹更新（updateMissiles 8583-8690）
# ---------------------------------------------------------------------------

static func update_missiles(st: Dictionary, dt: float) -> void:
	var missiles: Array = st.get("missiles", [])
	var player: Dictionary = st.get("player", {})
	var flares: Array = st.get("flares", [])
	for i in range(missiles.size() - 1, -1, -1):
		var m: Dictionary = missiles[i]
		if not bool(m.get("alive", true)):
			missiles.remove_at(i)
			continue
		m["t"] = float(m.get("t", 0.0)) + dt
		if float(m.get("boost", 0.0)) > 0.0:
			m["boost"] = float(m["boost"]) - dt
		# msWarnCd 雷达告警仅驱动 radio（表现层）——逻辑无副作用，略

		var tgt: Variant = m.get("target", null)
		if tgt != null and (not bool((tgt as Dictionary).get("alive", false))
				or float((tgt as Dictionary).get("dying", 0.0)) > 0.0):
			m["target"] = null
			tgt = null
		# 地形遮蔽：视线 10 点采样（0.25s 节流/弹）→ 山脊遮挡丢锁直飞；
		# SAM 助推段（t<4s）免检；锁定地面设施（坐标弹数据链）不受地形遮蔽丢锁
		var is_fac := tgt != null and (tgt as Dictionary).get("kind", null) != null \
				and (tgt as Dictionary).get("faction", null) != null
		if tgt != null and not (bool(m.get("sam", false)) and float(m.get("t", 0.0)) < MSL_SAM_BOOST_GRACE) \
				and not is_fac:
			m["los_t"] = float(m.get("los_t", 0.0)) - dt
			if float(m["los_t"]) <= 0.0:
				m["los_t"] = MSL_LOS_INTERVAL
				if not terrain_los(st, float(m.get("x", 0.0)), float(m.get("y", 0.0)), float(m.get("z", 0.0)),
						float((tgt as Dictionary).get("x", 0.0)), float((tgt as Dictionary).get("y", 0.0)),
						float((tgt as Dictionary).get("z", 0.0))):
					m["target"] = null
					tgt = null
					var ms: Dictionary = st.get("mask_stats", {})
					ms["los_blocks"] = int(ms.get("los_blocks", 0)) + 1
					st["mask_stats"] = ms
		if tgt != null:
			var td: Dictionary = tgt
			var dx := float(td.get("x", 0.0)) - float(m.get("x", 0.0))
			var dy := float(td.get("y", 0.0)) - float(m.get("y", 0.0))
			var dz := float(td.get("z", 0.0)) - float(m.get("z", 0.0))
			var dl := sqrt(dx * dx + dy * dy + dz * dz)
			if dl == 0.0:
				dl = 1.0
			# 末段 300m 转向 ×2.2；遮蔽衰减至多 −55%
			var turn := float(m.get("turn", MSL_TURN)) \
					* (MSL_TERMINAL_TURN_MUL if dl < MSL_TERMINAL_DIST else 1.0) \
					* (1.0 - MSL_MASK_TURN_DECAY * eff_mask(st, td))
			var spd := float(m.get("spd", MSL_SPD))
			var want_x := dx / dl * spd
			var want_y := dy / dl * spd
			var want_z := dz / dl * spd
			var k2 := minf(1.0, turn * dt)
			m["vx"] = float(m.get("vx", 0.0)) + (want_x - float(m.get("vx", 0.0))) * k2
			m["vy"] = float(m.get("vy", 0.0)) + (want_y - float(m.get("vy", 0.0))) * k2
			m["vz"] = float(m.get("vz", 0.0)) + (want_z - float(m.get("vz", 0.0))) * k2
		else:
			m["vy"] = float(m.get("vy", 0.0)) - MSL_NO_TARGET_GRAVITY * dt   # 无目标：下坠
		var sp2 := sqrt(float(m.get("vx", 0.0)) * float(m.get("vx", 0.0))
				+ float(m.get("vy", 0.0)) * float(m.get("vy", 0.0))
				+ float(m.get("vz", 0.0)) * float(m.get("vz", 0.0)))
		if sp2 == 0.0:
			sp2 = 1.0
		if float(m.get("boost", 0.0)) > 0.0:
			m["vx"] = float(m.get("vx", 0.0)) * MSL_BOOST_MUL
			m["vy"] = float(m.get("vy", 0.0)) * MSL_BOOST_MUL
			m["vz"] = float(m.get("vz", 0.0)) * MSL_BOOST_MUL
		m["x"] = float(m.get("x", 0.0)) + float(m.get("vx", 0.0)) * dt
		m["y"] = float(m.get("y", 0.0)) + float(m.get("vy", 0.0)) * dt
		m["z"] = float(m.get("z", 0.0)) + float(m.get("vz", 0.0)) * dt
		# 灰白烟迹（限数）
		var trail: Array = m.get("trail", [])
		trail.append([float(m.get("x", 0.0)), float(m.get("y", 0.0)), float(m.get("z", 0.0))])
		if trail.size() > MSL_TRAIL_MAX:
			trail.remove_at(0)
		m["trail"] = trail
		# 寿命：上游 life 从未递减——此检查为死代码，1:1 保留
		if float(m.get("life", 0.0)) <= 0.0:
			if bool(m.get("banAam", false)):
				var bs2: Dictionary = st.get("ban_stats", {})
				bs2["msl_self"] = int(bs2.get("msl_self", 0)) + 1
				st["ban_stats"] = bs2
			missiles.remove_at(i)
			continue
		# 命中地面设施（先于撞地判定）；锁定设施直击高伤
		var fac_locked := m.get("target", null) != null and (m.get("target", null) as Dictionary).get("kind", null) != null \
				and (m.get("target", null) as Dictionary).get("faction", null) != null
		if facility_hit_check(st, float(m.get("x", 0.0)), float(m.get("y", 0.0)), float(m.get("z", 0.0)),
				MSL_FACILITY_LOCKED_DMG if fac_locked else MSL_FACILITY_DMG):
			missiles.remove_at(i)
			continue
		# 遮蔽导弹撞山自毁
		if float(m.get("y", 0.0)) < terrain_height(st, float(m.get("x", 0.0)), float(m.get("z", 0.0))) + 5.0:
			missiles.remove_at(i)
			continue
		# 干扰弹吸引：hostile/banAam 导弹 700 内被曳光弹诱爆
		if bool(m.get("hostile", false)) or bool(m.get("banAam", false)):
			for fl in flares:
				var fld: Dictionary = fl
				if not bool(fld.get("alive", true)):
					continue
				var fx := float(fld.get("x", 0.0)) - float(m.get("x", 0.0))
				var fy := float(fld.get("y", 0.0)) - float(m.get("y", 0.0))
				var fz := float(fld.get("z", 0.0)) - float(m.get("z", 0.0))
				var fd := sqrt(fx * fx + fy * fy + fz * fz)
				if fd == 0.0:
					fd = 1.0
				if fd < FLARE_ATTRACT_R:
					var k3 := minf(1.0, FLARE_ATTRACT_GAIN * dt)
					m["vx"] = float(m.get("vx", 0.0)) + (fx / fd * FLARE_ATTRACT_SPD - float(m.get("vx", 0.0))) * k3
					m["vy"] = float(m.get("vy", 0.0)) + (fy / fd * FLARE_ATTRACT_SPD - float(m.get("vy", 0.0))) * k3
					m["vz"] = float(m.get("vz", 0.0)) + (fz / fd * FLARE_ATTRACT_SPD - float(m.get("vz", 0.0))) * k3
					if fd < FLARE_DETONATE_R:
						m["alive"] = false
						break
			if not bool(m.get("alive", true)):
				missiles.remove_at(i)
				continue
		# 命中：目标 / 玩家 / 女妖部位
		var cur_tgt: Variant = m.get("target", null)
		if cur_tgt != null and bool((cur_tgt as Dictionary).get("fake", false)):
			# 假目标：导弹接近 1800 内假回波消散 → 导弹脱锁直飞
			var dxf := float(m.get("x", 0.0)) - float((cur_tgt as Dictionary).get("x", 0.0))
			var dyf := float(m.get("y", 0.0)) - float((cur_tgt as Dictionary).get("y", 0.0))
			var dzf := float(m.get("z", 0.0)) - float((cur_tgt as Dictionary).get("z", 0.0))
			if sqrt(dxf * dxf + dyf * dyf + dzf * dzf) < MSL_FAKE_RELEASE_R:
				(cur_tgt as Dictionary)["revealed"] = true
		elif cur_tgt != null and bool((cur_tgt as Dictionary).get("alive", false)) \
				and float((cur_tgt as Dictionary).get("dying", 0.0)) <= 0.0:
			var ttd: Dictionary = cur_tgt
			if String(ttd.get("type", "")) == "banshee":
				var brc2: Variant = st.get("banshee_hit", null)
				if brc2 is Callable:
					var mmul := float((brc2 as Callable).call(ttd, float(m.get("x", 0.0)),
							float(m.get("y", 0.0)), float(m.get("z", 0.0))))
					if mmul > 0.0:
						ttd["hp"] = float(ttd.get("hp", 0.0)) - MSL_BANSHEE_DMG * mmul
						ttd["flash"] = 0.12
						if float(ttd["hp"]) <= 0.0:
							kill_enemy(st, ttd)
						missiles.remove_at(i)
						continue
			else:
				var bx := float(m.get("x", 0.0)) - float(ttd.get("x", 0.0))
				var by := float(m.get("y", 0.0)) - float(ttd.get("y", 0.0))
				var bz := float(m.get("z", 0.0)) - float(ttd.get("z", 0.0))
				# 命中半径匹配模型（防高速穿模）
				var rr := MSL_HIT_R_BASE + float(_js_or(_js_or(ttd.get("hit_r", null), ttd.get("r", null)), 40.0))
				if bx * bx + by * by + bz * bz < rr * rr:
					if bool(m.get("banAam", false)):
						var bs: Dictionary = st.get("ban_stats", {})
						bs["msl_hit"] = int(bs.get("msl_hit", 0)) + 1
						st["ban_stats"] = bs
					if cur_tgt == st.get("player", {}):
						hurt_player(st)
					else:
						ttd["hp"] = float(ttd.get("hp", 0.0)) - (MSL_LRM_DMG if bool(m.get("lrm", false)) else MSL_DMG)
						ttd["flash"] = 0.12
						if float(ttd["hp"]) <= 0.0 and not bool(ttd.get("special", false)):
							if String(ttd.get("ai", "")) == "jam":
								kill_enemy(st, ttd)
							else:
								kill_friendly(st, ttd)
					missiles.remove_at(i)
					continue
		# hostile 导弹 vs 玩家
		if bool(m.get("hostile", false)) and bool(player.get("alive", true)) and float(player.get("inv", 0.0)) <= 0.0:
			var px2 := float(m.get("x", 0.0)) - float(player.get("x", 0.0))
			var py2 := float(m.get("y", 0.0)) - float(player.get("y", 0.0))
			var pz2 := float(m.get("z", 0.0)) - float(player.get("z", 0.0))
			if px2 * px2 + py2 * py2 + pz2 * pz2 < MSL_PLAYER_R * MSL_PLAYER_R:
				hurt_player(st)
				missiles.remove_at(i)
				continue
	st["missiles"] = missiles

# ---------------------------------------------------------------------------
# 假回波（updateFakeEchoes 6010 逻辑核）
# ---------------------------------------------------------------------------

static func update_fake_echoes(st: Dictionary, dt: float) -> void:
	var player: Dictionary = st.get("player", {})
	var fake_echoes: Array = st.get("fake_echoes", [])
	st["fake_echo_cd"] = float(st.get("fake_echo_cd", 22.0)) - dt
	if float(st["fake_echo_cd"]) <= 0.0:
		st["fake_echo_cd"] = _rand_range(st, FAKE_CD_MIN, FAKE_CD_MIN + FAKE_CD_SPAN)
		if String(st.get("mode", "recon")) != "title" and String(st.get("game_state", "playing")) == "playing" \
				and float(st.get("jam_adapt", 0.0)) > FAKE_JAM_ADAPT_GATE:
			var n := 1 + (1 if _rng(st) < 0.4 else 0)
			for i in n:
				var a := _rng(st) * TAU
				var rr := _rand_range(st, FAKE_R_MIN, FAKE_R_MIN + FAKE_R_SPAN)
				fake_echoes.append({
					"type": "fake", "fake": true, "alive": true, "hp": 1,
					"x": float(player.get("x", 0.0)) + cos(a) * rr,
					"y": float(player.get("y", 0.0)) + _rand_range(st, -500.0, 500.0),
					"z": float(player.get("z", 0.0)) + sin(a) * rr,
					"t": 0.0, "life": _rand_range(st, FAKE_LIFE_MIN, FAKE_LIFE_MIN + FAKE_LIFE_SPAN),
					"revealed": false,
				})
	for i in range(fake_echoes.size() - 1, -1, -1):
		var fk: Dictionary = fake_echoes[i]
		fk["t"] = float(fk.get("t", 0.0)) + dt
		if float(fk["t"]) > float(fk.get("life", 0.0)) or not bool(fk.get("alive", true)):
			fake_echoes.remove_at(i)
			continue
		if bool(fk.get("revealed", false)):
			fake_echoes.remove_at(i)
			continue
		# 吊舱确认：锥内 1.2s → 标记假目标
		if bool(st.get("pod_on", false)):
			var prc: Variant = st.get("pod_ray", null)
			if prc is Callable:
				var ray: Vector3 = (prc as Callable).call()
				var dx := float(fk.get("x", 0.0)) - float(player.get("x", 0.0))
				var dy := float(fk.get("y", 0.0)) - float(player.get("y", 0.0))
				var dz := float(fk.get("z", 0.0)) - float(player.get("z", 0.0))
				var d := sqrt(dx * dx + dy * dy + dz * dz)
				if d == 0.0:
					d = 1.0
				if d < FAKE_CONFIRM_R and (dx * ray.x + dy * ray.y + dz * ray.z) / d > FAKE_CONFIRM_DOT:
					fk["confirm_t"] = float(fk.get("confirm_t", 0.0)) + dt
					if float(fk["confirm_t"]) > FAKE_CONFIRM_TIME:
						fk["revealed"] = true
						st["score"] = int(st.get("score", 0)) + FAKE_CONFIRM_SCORE
				else:
					fk["confirm_t"] = 0.0
		# 近距确认：<900 自动消散
		var pdx := float(fk.get("x", 0.0)) - float(player.get("x", 0.0))
		var pdy := float(fk.get("y", 0.0)) - float(player.get("y", 0.0))
		var pdz := float(fk.get("z", 0.0)) - float(player.get("z", 0.0))
		if sqrt(pdx * pdx + pdy * pdy + pdz * pdz) < FAKE_DESPAWN_R:
			fk["alive"] = false

# ---------------------------------------------------------------------------
# 伤害应用路径（武器驱动）
# ---------------------------------------------------------------------------

# killEnemy（8543）逻辑核：combatStats.kills++、banshee dying=3.2、dying=0.8（alive 保持）、
# jamAdapt+5 cap100、score+=e.score||100、kills++（视觉/电台略）
static func kill_enemy(st: Dictionary, e: Dictionary) -> void:
	var cs: Dictionary = st.get("combat_stats", {})
	cs["kills"] = int(cs.get("kills", 0)) + 1
	st["combat_stats"] = cs
	if String(e.get("type", "")) == "banshee":
		if float(e.get("dying", 0.0)) <= 0.0:
			e["dying"] = 3.2
		return
	if float(e.get("dying", 0.0)) > 0.0 or not bool(e.get("alive", true)):
		return
	e["dying"] = 0.8
	e["alive"] = true                            # 短暂爆炸序列
	st["jam_adapt"] = minf(100.0, float(st.get("jam_adapt", 0.0)) + 5.0)
	st["score"] = int(st.get("score", 0)) + int(_js_or(e.get("score", null), 100))
	st["kills"] = int(st.get("kills", 0)) + 1

# killFriendly（8533）逻辑核：alive=false（obj/beam 清除为表现层）
static func kill_friendly(st: Dictionary, e: Dictionary) -> void:
	if not bool(e.get("alive", true)):
		return
	e["alive"] = false

# hurtPlayer（8710）：dmg=12*diffMul、护盾优先、inv=0.6、扫描中断
static func hurt_player(st: Dictionary) -> void:
	var player: Dictionary = st.get("player", {})
	if not bool(player.get("alive", true)) or float(player.get("inv", 0.0)) > 0.0:
		return
	var dmg := HURT_DMG * float(st.get("diff_mul", 1.0))
	if float(player.get("shield", 0.0)) > 0.0:
		player["shield"] = maxf(0.0, float(player.get("shield", 0.0)) - dmg)
	else:
		player["hp"] = float(player.get("hp", 0.0)) - dmg
	player["inv"] = HURT_INV
	player["scan_target"] = null
	player["scan_t"] = 0.0
