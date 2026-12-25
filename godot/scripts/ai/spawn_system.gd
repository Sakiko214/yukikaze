# spawn_system.gd — P3-AI-2：生成系统/僚机/DK/导演/侦察事件 独立逻辑移植。
#
# 单文件决定：五个系统共享同一 state 注入契约且互相调用（director→spawnIngress/
# spawnJAM/spawnAnomaly；updateFriendlies→enemy_ai.ai_update + updateDancingKnight；
# wingCmd 共享），拆分徒增契约重复。
#
# == 上游锚点（当前树实证）==
#   setWingCmd          6056  幂等（同模式直返）；focus 选 mslTarget（fake 排除）；
#                             special/mimic 回退最近普通 JAM（XZ 距离）；tgt 每次切换清零
#   spawnFriendly       8015  FAF_SOFT_CAP=FAF_MAX+8；y 缺省 3000±150；地形下限 +320；
#                             x/z 缺省 player±1200；ai='faf' noseZ=−1 heading(0,0,−1)
#                             vz=−AI_SPD；fireT rand(1,3)；mslT rand(6,12)；mimic rand<0.15
#   updateFriendlies    8034  dying 倒数→alive=false（obj/beam 清除）；dk→updateDancingKnight；
#                             focus→e.tgt=wingCmd.tgt（有效时）；evade→state evade/tgt null/
#                             fireT≥1.2 压制；aiUpdate(e,dt,enemies,false)
#   spawnDancingKnight  8092  dkCount≥2→null；player+fw*5000+rt*side*600；y clamp 800~4600；
#                             hp 40；state 'join'；dk:true；lockT/laserT/laserCd/leaveDist 0
#   dkSummon            8119  已有非 leave DK→mode='leave'+leaveDir（径向单位）+leaveDist 0；
#                             否则 spawnDancingKnight
#   updateDancingKnight 8144  目标选择 3500²（ew 权重 ×0.35；special/mimic/非 jam 排除）；
#                             wingCmd：focus 覆盖/follow 1500 外丢目标/evade 不开火；
#                             leave：5km 或 40s → 消失（Unit B5：beam+obj 清除）；
#                             速度：leave 320/free·focus 追 >1000→420 否则 280/evade 380/
#                             follow 编队位（fw*−160+rt*±110，pd>2000→460/>600→380/否则 280）；
#                             速度增益 1.5dt、机头转向 min(1.8dt,0.06)、spd 增益 1.2dt +
#                             推力率限（19.2/10 dt）+ 最低 180；地形 +140/上限 4800/下限 600；
#                             与友军间距 <60 分离（增益 6dt）；激光锥 cos4°=0.9976 ∧ <1500；
#                             锁定 0.3s → 脉冲 0.25s/冷却 2.5s；脱锥 lockT−=0.5dt；
#                             命中 dps=24（6dt×4）、beam 线段判定（segDist2 muzzle→tgt 恒真 +
#                             bl<rr+20 双条件——上游原样）、killEnemy（!special）、
#                             facilityHitCheck 120dt（光束波及低空设施）
#   spawnJAM            8309  Unit-C y 契约：尊重调用方 y、地形下限 +320、缺省 3000±150；
#                             机场净空（<10km 径向推到 10.5km；仅 x 给定时）；
#                             特殊 JAM 10km 净空（→null）；mimic rand<0.4；heading(0,0,1) noseZ 1
#   spawnIngress        8349  玩家前方 ±63° 扇形 1000~2200；编队横向 ±190 间隔；
#                             ey=max(terrain+150, 3000±150)；上限 JAM/FAF_MAX+INGRESS_MAX(8)；
#                             state ingress + ing=player±900/y(−150..250)；返回 made 数
#   updateJAM           8390  foes=friendlies+player（模块级 scratch 复用——B15-1）；
#                             banshee 分派（注入 callable）；tutorial t>25 离场；dying 倒数；
#                             非 jam 跳过；对玩家长锁导弹：lockT rand(30,60) 初始/
#                             ≤0→rand(50,90)、hostile<1 ∧ rand<0.15 → 导弹
#                             {turn 1.2, spd 500, life 26, boost 0.3, target player, v dir×500}；
#                             aiUpdate(e,dt,foes,true)
#   spawnAnomaly        9651  player.x±2600 / player.z−(1400..2600)；y max(terrain+120,
#                             player.y+(−200..350))；anomalies.push
#   recon 事件          9692  cd 初始 rand(18,30)；end rand(25,45)；fail 8；
#                             门：MODE≠faf ∧ player.y>5000 ∧ !bansheeMode；reconHighCount>4→null；
#                             A(r<0.38) faf_flyby：3 机 peaceful/hp1e9/evHigh，fy
#                             clamp(player.y+(−1400..400),6000,10600)，横向 ±230 间隔；
#                             B(r<0.70) unknown_mimic：1~2 架 spawnMimic，my
#                             clamp(player.y+(−300..200),8000,10600)；
#                             C(else) jam_probe：1~2 架（0.6→1）spawnJAM delta/diamond，
#                             y clamp(player.y±150,7000,10600)，evHigh/probe/hp1e9
#   updateReconEvents   9769  active：t+=dt；ents !alive→splice；dd>5200∨stateT>34→离场；
#                             ents 空∨t>40→endReconEvent。非 active：cd−=dt；
#                             cd≤0∧门→spawnReconEvent（kind→active/t=0；null→cd=8）
#   updateDirector      9964  director{t,fafCd 4.0,eventCd 40,eventN 0}；aiRadioCd 衰减；
#                             高空侦察分支（MODE≠faf∧y>5000∧!banshee→updateReconEvents+return）；
#                             jamSpawnCd/fafCd/eventCd 衰减；jamN（alive∧dying≤0∧ai jam）；
#                             bansheeMode→return；JAM 生成：cd rand(24,38)×(雷达存活 0.8)、
#                             类型 r>0.78∧t>90→crystal / r>0.52→diamond / t>150∧r<0.14→elite、
#                             变体 ew（t>60∧r<0.16∧无 ew）/swarm（t>100∧r<0.18，3~4 架 ±260）、
#                             否则 spawnIngress(true, min(2+floor(r*3), JAM_MAX−jamN))；
#                             超编 jamN>JAM_MAX+4→最旧 patrol 退场；FAF：fafCap（faf 模式 5/
#                             否则 FAF_MAX）、cd rand(22,34)×(1+链路中断 0.65)、
#                             spawnIngress(false, min(2+floor(r*2), cap−fafN))、超编 cap+3→egress；
#                             事件 cd rand(40,60)：pick=eventN%3（faf 恒 1）→
#                             0 anomaly / 1 crystal 集群 min(3,room) / 2 女妖播报（纯文本）
#
# == Unit-C y 契约（spawnJAM/spawnFriendly/spawnIngress 统一）==
#   尊重调用方 y；地形下限（JAM/FAF +320、ingress +150、anomaly +120）；缺省 y=3000±150。
#   高空事件带（recon A/B/C：6000-10600 / 8000-10600 / 7000-10600）由调用方 clamp 后传入。
#
# == state Dictionary 注入契约 ==
#   player {x,y,z,q:Quaternion}；enemies/friendlies/missiles/facilities/anomalies: Array
#   mode:="recon"|"faf"；banshee_mode:=false；link_penalty:=false
#   terrain_h: Callable(x,z)->float（缺省 0）；rng: Callable()->float（缺省 LCG）
#   t_l:=48000（回绕周期，机场净空 afWrapD）；af_x:=12200；af_z:=-6800
#   special_jam: Dictionary|null（10km 净空）
#   director {t:=0, faf_cd:=4.0, event_cd:=40, event_n:=0}；jam_spawn_cd:=0；ai_radio_cd:=0
#   wing_cmd {mode:="follow", tgt:=null}；msl_target: Dictionary|null
#   recon_ev {cd, active:=null, t:=0, ents:=[]}
#   dk_stats {n,box,fire,hit,friendlyHit,specialHit,cone,newObjs}
#   combat_stats/fac_stats（weapons.gd kill_enemy/facility_hit_check 契约——DK 激光伤害路径）
#   ai_debug/ai_mnv_count（enemy_ai 契约——update_jam/update_friendlies 分派）
#   _foes_scratch: Array（updateJAM 复用，B15-1 零分配语义）
#   banshee_update_fn: Callable 可选（女妖分派；缺省跳过）
#
# 实体字段形状与 spawnJAM/spawnFriendly/updateDancingKnight 上游一致；obj/beam 为哨兵
# （集成=视觉节点；测试={}）——离场/击落路径置 null（Unit B5 契约的逻辑层）。
# 死代码标注：e.high 上游从未赋值（仅读，director 超编退场 !e.high 恒真）。
extends RefCounted

const EnemyAI := preload("res://scripts/ai/enemy_ai.gd")
const Weapons := preload("res://scripts/combat/weapons.gd")

const JAM_MAX := 6
const FAF_MAX := 6
const INGRESS_MAX := 8
const FAF_SOFT_CAP := 14          # FAF_MAX + 8（spawnFriendly 上限）
const AI_SPD := 300.0

# E_TYPES（4171 逐字：hp/spd/scale/变体旗标）
const E_TYPES := {
	"delta": {"hp": 4.0, "spd": 230.0, "score": 100, "scale": 1.0},
	"diamond": {"hp": 5.0, "spd": 250.0, "score": 150, "scale": 1.05},
	"crystal": {"hp": 7.0, "spd": 215.0, "score": 200, "scale": 1.1},
	"elite": {"hp": 10.0, "spd": 280.0, "score": 400, "scale": 1.28},
	"faf": {"hp": 6.0, "spd": 250.0, "score": 0, "scale": 0.95},
	"anomaly": {"hp": 1.0, "spd": 0.0, "score": 0, "scale": 1.0},
	"ew": {"hp": 24.0, "spd": 195.0, "score": 450, "scale": 1.12, "ew": true},
	"swarm": {"hp": 3.0, "spd": 300.0, "score": 200, "scale": 0.7, "swarm": true},
}

# ---- 高度/净空 ----
const Y_DEFAULT_MIN := 2850.0     # 3000±150
const Y_DEFAULT_SPAN := 150.0
const TERRAIN_FLOOR := 320.0
const INGRESS_TERRAIN_FLOOR := 150.0
const ANOMALY_TERRAIN_FLOOR := 120.0
const AF_CLEAR_R := 10000.0
const AF_PUSH_R := 10500.0
const SPECIAL_JAM_CLEAR_R := 10000.0
const SPAWN_XZ_SPREAD := 2000.0   # spawnJAM x/z 缺省 player±2000
const FRIENDLY_XZ_SPREAD := 1200.0

# ---- spawnIngress ----
const INGRESS_FAN := 1.1          # ±63°（rad）
const INGRESS_DIST_MIN := 1000.0
const INGRESS_DIST_SPAN := 1200.0
const INGRESS_SLOT := 190.0
const INGRESS_Y_MIN := 2850.0
const INGRESS_Y_SPAN := 150.0
const INGRESS_TARGET_SPREAD := 900.0
const INGRESS_TARGET_Y_MIN := -150.0
const INGRESS_TARGET_Y_SPAN := 400.0

# ---- 导演 ----
const JAM_CD_MIN := 24.0
const JAM_CD_SPAN := 14.0         # rand(24,38)
const JAM_RADAR_MUL := 0.8
const CRYSTAL_R := 0.78
const CRYSTAL_T := 90.0
const DIAMOND_R := 0.52
const ELITE_R := 0.14
const ELITE_T := 150.0
const EW_R := 0.16
const EW_T := 60.0
const SWARM_R := 0.18
const SWARM_T := 100.0
const SWARM_BASE := 3
const JAM_INGRESS_MIN := 2
const JAM_INGRESS_SPAN := 3       # min(2+floor(r*3), room)
const JAM_OVERCAP := 4            # jamN > JAM_MAX+4 → 最旧 patrol egress
const FAF_CD_MIN := 22.0
const FAF_CD_SPAN := 12.0         # rand(22,34)
const FAF_LINK_MUL := 0.65
const FAF_INGRESS_MIN := 2
const FAF_INGRESS_SPAN := 2       # min(2+floor(r*2), room)
const FAF_FAF_CAP := 5            # MODE=='faf' 同屏 FAF≤5
const FAF_OVERCAP := 3
const EVENT_CD_MIN := 40.0
const EVENT_CD_SPAN := 20.0       # rand(40,60)
const EVENT_CLUSTER := 3

# ---- 侦察事件 ----
const RECON_CD_INIT_MIN := 18.0
const RECON_CD_INIT_SPAN := 12.0  # rand(18,30)
const RECON_CD_END_MIN := 25.0
const RECON_CD_END_SPAN := 20.0   # rand(25,45)
const RECON_CD_FAIL := 8.0
const RECON_HIGH_Y := 5000.0
const RECON_HIGH_MAX := 4
const RECON_DD_MAX := 5200.0
const RECON_ENT_T_MAX := 34.0
const RECON_T_MAX := 40.0
const RECON_A_R := 0.38
const RECON_B_R := 0.70
const RECON_A_SIDE := 0.95
const RECON_A_DIST_MIN := 2400.0
const RECON_A_DIST_SPAN := 1000.0
const RECON_A_Y_MIN := 6000.0
const RECON_A_Y_MAX := 10600.0
const RECON_A_Y_OFF_MIN := -1400.0
const RECON_A_Y_OFF_SPAN := 1800.0
const RECON_A_SLOT := 230.0
const RECON_A_TARGET := 500.0
const RECON_B_N_P := 0.5
const RECON_B_ANG := 1.4
const RECON_B_DIST_MIN := 2200.0
const RECON_B_DIST_SPAN := 1000.0
const RECON_B_Y_MIN := 8000.0
const RECON_B_Y_MAX := 10600.0
const RECON_B_Y_OFF_MIN := -300.0
const RECON_B_Y_OFF_SPAN := 500.0
const RECON_C_N_P := 0.6
const RECON_C_ANG := 1.6
const RECON_C_DIST_MIN := 2600.0
const RECON_C_DIST_SPAN := 1200.0
const RECON_C_Y_MIN := 7000.0
const RECON_C_Y_MAX := 10600.0

# ---- DK ----
const DK_MAX := 2
const DK_HP := 40.0
const DK_SPAWN_FWD := 5000.0
const DK_SPAWN_SIDE := 600.0
const DK_Y_MIN := 800.0
const DK_Y_MAX := 4600.0
const DK_SEARCH_R2 := 3500.0 * 3500.0
const DK_EW_WEIGHT := 0.35
const DK_FOLLOW_DROP_R := 1500.0
const DK_AIM_RANGE := 1500.0
const DK_CONE_DOT := 0.9976       # cos4°
const DK_CONE_RANGE := 1500.0
const DK_LOCK_TIME := 0.3
const DK_LASER_T := 0.25
const DK_LASER_CD := 2.5
const DK_LOCK_DECAY := 0.5
const DK_DPS := 24.0              # 6*dt*4
const DK_BEAM_R_BASE := 24.0
const DK_BEAM_ALT := 20.0
const DK_FAC_DPS := 120.0         # 30*dt*4
const DK_LEAVE_SPD := 320.0
const DK_LEAVE_DIST := 5000.0
const DK_LEAVE_T := 40.0
const DK_V_GAIN := 1.5
const DK_SPD_GAIN := 1.2
const DK_MIN_SPD := 180.0
const DK_TURN_MAX := 1.8
const DK_TURN_CAP := 0.06
const DK_TERRAIN_CLEAR := 140.0
const DK_Y_CEIL := 4800.0
const DK_Y_FLOOR := 600.0
const DK_SEP := 60.0
const DK_SEP_GAIN := 6.0
const DK_WEAVE_FREQ := 1.8
const DK_WEAVE_AMP := 220.0
const DK_FOLLOW_FWD := -160.0
const DK_FOLLOW_SLOT := 110.0
const DK_CHASE_FAR := 1000.0
const DK_CHASE_FAR_SPD := 420.0
const DK_CHASE_NEAR_SPD := 280.0
const DK_EVADE_SPD := 380.0
const DK_EVADE_FWD := -260.0
const DK_CATCH_FAR := 2000.0
const DK_CATCH_FAR_SPD := 460.0
const DK_CATCH_MID := 600.0
const DK_CATCH_MID_SPD := 380.0
const DK_FLASH_HIT := 0.08

# ---- updateJAM 长锁导弹 ----
const JAM_LOCKT_INIT_MIN := 30.0
const JAM_LOCKT_INIT_SPAN := 30.0  # rand(30,60)
const JAM_LOCKT_RESET_MIN := 50.0
const JAM_LOCKT_RESET_SPAN := 40.0 # rand(50,90)
const JAM_LR_P := 0.15
const JAM_LR_HOSTILE_CAP := 1
const JAM_LR_TURN := 1.2
const JAM_LR_SPD := 500.0
const JAM_LR_LIFE := 26.0
const JAM_LR_BOOST := 0.3
const JAM_LR_MUZZLE_UP := 30.0
const TUTORIAL_EXIT_T := 25.0

# ---------------------------------------------------------------------------
# 基础助手（复用 enemy_ai 的 LCG/falsy/四元数助手）
# ---------------------------------------------------------------------------

static func _rng(st: Dictionary) -> float:
	return EnemyAI._rng(st)

static func _rand_range(st: Dictionary, lo: float, hi: float) -> float:
	return EnemyAI._rand_range(st, lo, hi)

static func _terrain(st: Dictionary, x: float, z: float) -> float:
	var thc: Variant = st.get("terrain_h", null)
	if thc is Callable:
		return float((thc as Callable).call(x, z))
	return 0.0

# afWrapD（716）：最近周期像偏移
static func af_wrap_d(d: float, t_l: float) -> float:
	if t_l <= 0.0:
		return d
	return d - t_l * round(d / t_l)

static func _player_fwd(st: Dictionary) -> Vector3:
	var pq: Quaternion = (st.get("player", {}) as Dictionary).get("q", Quaternion.IDENTITY)
	return pq * Vector3(0.0, 0.0, -1.0)

static func _player_right(st: Dictionary) -> Vector3:
	var pq: Quaternion = (st.get("player", {}) as Dictionary).get("q", Quaternion.IDENTITY)
	return pq * Vector3(1.0, 0.0, 0.0)

static func _dk_count(st: Dictionary) -> int:
	var n := 0
	for f in st.get("friendlies", []):
		var fd: Dictionary = f
		if bool(fd.get("dk", false)) and bool(fd.get("alive", false)):
			n += 1
	return n

static func _dk_stats(st: Dictionary) -> Dictionary:
	var ds: Dictionary = st.get("dk_stats", {})
	st["dk_stats"] = ds
	return ds

# enemy_ai fire_intents → 武器 state（上游 aiUpdate 直推 eBullets/missiles 的等价接线）
static func _wire_intents(st: Dictionary, intents: Array) -> void:
	for it in intents:
		var itd: Dictionary = it
		var kind := String(itd.get("kind", ""))
		if kind == "gun":
			(st.get("e_bullets", []) as Array).append(itd.get("spawn", {}))
		elif kind == "msl":
			(st.get("missiles", []) as Array).append(itd.get("spawn", {}))
		# flare_ai：池机制归集成方（weapons.drop_flare 路径），此处不自动投放

# ---------------------------------------------------------------------------
# spawnJAM（8309）——Unit-C y 契约 + 机场/特殊 JAM 净空
# ---------------------------------------------------------------------------

static func spawn_jam(st: Dictionary, type: String, x: Variant, y: Variant, z: Variant) -> Variant:
	var player: Dictionary = st.get("player", {})
	var t_key := type if E_TYPES.has(type) else "delta"
	var spec: Dictionary = E_TYPES[t_key]
	# 机场净空：普通 JAM 不在机场 10km 内贴脸刷（沿径向推到 10.5km 外；仅 x 给定时）
	if x != null:
		var af_x := float(st.get("af_x", 12200.0))
		var af_z := float(st.get("af_z", -6800.0))
		var t_l := float(st.get("t_l", 48000.0))
		var adx := af_wrap_d(float(x) - af_x, t_l)
		var adz := af_wrap_d(float(z) - af_z, t_l)
		var ad := sqrt(adx * adx + adz * adz)
		if ad < AF_CLEAR_R:
			var ak := AF_PUSH_R / (ad if ad > 0.0 else 1.0)
			x = af_x + adx * ak
			z = af_z + adz * ak
	# 特殊 JAM 10km 净空
	var sj: Variant = st.get("special_jam", null)
	if sj != null and (sj as Dictionary) != null:
		var sjd: Dictionary = sj
		if bool(sjd.get("alive", false)):
			var sdx := float(x) - float(sjd.get("x", 0.0))
			var sdz := float(z) - float(sjd.get("z", 0.0))
			if sqrt(sdx * sdx + sdz * sdz) < SPECIAL_JAM_CLEAR_R:
				return null
	# Unit-C y 契约：缺省 3000±150；地形下限 +320
	var ey: Variant = y
	if ey == null:
		ey = _rand_range(st, Y_DEFAULT_MIN, Y_DEFAULT_MIN + Y_DEFAULT_SPAN)
	ey = maxf(float(ey), _terrain(st, float(x if x != null else float(player.get("x", 0.0))),
			float(z if z != null else float(player.get("z", 0.0)))) + TERRAIN_FLOOR)
	var e := {
		"type": t_key, "alive": true, "hp": float(spec.get("hp", 4.0)), "hpMax": float(spec.get("hp", 4.0)),
		"x": float(x) if x != null else float(player.get("x", 0.0)) + _rand_range(st, -SPAWN_XZ_SPREAD, SPAWN_XZ_SPREAD),
		"y": float(ey),
		"z": float(z) if z != null else float(player.get("z", 0.0)) + _rand_range(st, -SPAWN_XZ_SPREAD, SPAWN_XZ_SPREAD),
		"spd": float(spec.get("spd", AI_SPD)) if float(spec.get("spd", AI_SPD)) != 0.0 else AI_SPD,
		"r": 14.0 * float(spec.get("scale", 1.0)), "t": _rand_range(st, 0.0, 9.0),
		"fireT": _rand_range(st, 1.2, 2.6), "mslT": _rand_range(st, 9.0, 18.0),
		"tgt": null, "state": "patrol", "stateT": 0.0, "pt": null,
		"heading": {"x": 0.0, "y": 0.0, "z": 1.0}, "orbitDir": -1.0 if _rng(st) < 0.5 else 1.0,
		"vx": 0.0, "vy": 0.0, "vz": 0.0,
		"ew": bool(spec.get("ew", false)), "swarm": bool(spec.get("swarm", false)),
		"ai": "jam", "noseZ": 1, "vScale": float(spec.get("scale", 1.0)),
		"flash": 0.0, "dying": 0.0,
		"mimic": _rng(st) < 0.4, "mimicDone": false,
		# hitR 由集成方从视觉模型 Box3×0.9 设定（min 12）；逻辑层缺省下限值
		"hitR": 12.0,
	}
	(st.get("enemies", []) as Array).append(e)
	return e

# ---------------------------------------------------------------------------
# spawnFriendly（8015）——FAF 友军（Unit-C y 契约 +320 下限）
# ---------------------------------------------------------------------------

static func spawn_friendly(st: Dictionary, x: Variant, y: Variant, z: Variant) -> Variant:
	var friendlies: Array = st.get("friendlies", [])
	if friendlies.size() >= FAF_SOFT_CAP:
		return null
	var player: Dictionary = st.get("player", {})
	var spec: Dictionary = E_TYPES["faf"]
	var ey: Variant = y
	if ey == null:
		ey = _rand_range(st, Y_DEFAULT_MIN, Y_DEFAULT_MIN + Y_DEFAULT_SPAN)
	ey = maxf(float(ey), _terrain(st, float(x if x != null else float(player.get("x", 0.0))),
			float(z if z != null else float(player.get("z", 0.0)))) + TERRAIN_FLOOR)
	var e := {
		"type": "faf", "alive": true, "hp": float(spec.get("hp", 6.0)),
		"x": float(x) if x != null else float(player.get("x", 0.0)) + _rand_range(st, -FRIENDLY_XZ_SPREAD, FRIENDLY_XZ_SPREAD),
		"y": float(ey),
		"z": float(z) if z != null else float(player.get("z", 0.0)) + _rand_range(st, -FRIENDLY_XZ_SPREAD, FRIENDLY_XZ_SPREAD),
		"spd": AI_SPD, "r": 14.0 * float(spec.get("scale", 0.95)), "t": 0.0,
		"vx": 0.0, "vy": 0.0, "vz": -AI_SPD,
		"fireT": _rand_range(st, 1.0, 3.0), "mslT": _rand_range(st, 6.0, 12.0),
		"tgt": null, "state": "patrol", "stateT": 0.0, "pt": null,
		"heading": {"x": 0.0, "y": 0.0, "z": -1.0},
		"orbitDir": 1.0 if _rng(st) < 0.5 else -1.0,
		"ai": "faf", "noseZ": -1, "dying": 0.0,
		"mimic": _rng(st) < 0.15, "mimicDone": false,
		"hitR": 12.0,
	}
	friendlies.append(e)
	return e

# ---------------------------------------------------------------------------
# spawnMimic（9793）——UNKNOWN 雪风同款机（mimic，扫描识别）
# ---------------------------------------------------------------------------

static func spawn_mimic(st: Dictionary, x: float, y: float, z: float) -> Dictionary:
	var e := {
		"type": "delta", "alive": true, "hp": 26.0, "hpMax": 26.0,
		"x": x, "y": y, "z": z, "spd": AI_SPD, "r": 14.0, "t": _rand_range(st, 0.0, 9.0),
		"fireT": _rand_range(st, 6.0, 12.0), "mslT": _rand_range(st, 14.0, 24.0),
		"tgt": null, "state": "ingress", "stateT": 0.0, "pt": null,
		"heading": {"x": 0.0, "y": 0.0, "z": -1.0},
		"orbitDir": 1.0 if _rng(st) < 0.5 else -1.0,
		"vx": 0.0, "vy": 0.0, "vz": 0.0,
		"ai": "jam", "noseZ": -1, "vScale": 1.0, "flash": 0.0, "dying": 0.0,
		"mimic": true, "mimicDone": false, "evHigh": true,
		"ing": {"x": x + _rand_range(st, -400.0, 400.0), "y": y + _rand_range(st, -60.0, 80.0),
				"z": z + _rand_range(st, -400.0, 400.0)},
		"hitR": 12.0,
	}
	(st.get("enemies", []) as Array).append(e)
	return e

# ---------------------------------------------------------------------------
# spawnIngress（8349）——编队边界入场（玩家前方 ±63° 扇形、1000~2200）
# ---------------------------------------------------------------------------

static func spawn_ingress(st: Dictionary, is_jam: bool, n: int) -> int:
	var player: Dictionary = st.get("player", {})
	var fw_i := _player_fwd(st)
	var base := atan2(fw_i.x, fw_i.z) + _rand_range(st, -INGRESS_FAN, INGRESS_FAN)
	var dist := _rand_range(st, INGRESS_DIST_MIN, INGRESS_DIST_MIN + INGRESS_DIST_SPAN)
	var cx := float(player.get("x", 0.0)) + sin(base) * dist
	var cz := float(player.get("z", 0.0)) + cos(base) * dist
	var dirx := float(player.get("x", 0.0)) - cx
	var dirz := float(player.get("z", 0.0)) - cz
	var dl := sqrt(dirx * dirx + dirz * dirz)
	if dl == 0.0:
		dl = 1.0
	dirx /= dl
	dirz /= dl
	var made := 0
	for i in n:
		var ox := (float(i) - float(n - 1) / 2.0) * INGRESS_SLOT
		var ex := cx - dirz * ox
		var ez := cz + dirx * ox
		# 出生统一 3000m 左右（地形下限 +150）
		var ey := maxf(_terrain(st, ex, ez) + INGRESS_TERRAIN_FLOOR,
				_rand_range(st, INGRESS_Y_MIN, INGRESS_Y_MIN + INGRESS_Y_SPAN))
		var e: Variant = null
		if is_jam:
			if (st.get("enemies", []) as Array).size() >= JAM_MAX + INGRESS_MAX:
				break
			e = spawn_jam(st, "delta", ex, ey, ez)
		else:
			if (st.get("friendlies", []) as Array).size() >= FAF_MAX + INGRESS_MAX:
				break
			spawn_friendly(st, ex, ey, ez)
			var fr: Array = st.get("friendlies", [])
			e = fr[fr.size() - 1] if fr.size() > 0 else null
		if e == null:
			break
		var ed: Dictionary = e
		ed["state"] = "ingress"
		ed["stateT"] = 0.0
		ed["ing"] = {
			"x": float(player.get("x", 0.0)) + _rand_range(st, -INGRESS_TARGET_SPREAD, INGRESS_TARGET_SPREAD),
			"y": float(player.get("y", 0.0)) + _rand_range(st, INGRESS_TARGET_Y_MIN, INGRESS_TARGET_Y_MIN + INGRESS_TARGET_Y_SPAN),
			"z": float(player.get("z", 0.0)) + _rand_range(st, -INGRESS_TARGET_SPREAD, INGRESS_TARGET_SPREAD),
		}
		made += 1
	# 无线电方向播报为表现层（略）
	return made

# ---------------------------------------------------------------------------
# setWingCmd（6056）——僚机指令（幂等；focus 选目标 + special/mimic 回退）
# ---------------------------------------------------------------------------

static func set_wing_cmd(st: Dictionary, mode: String) -> void:
	var wc: Dictionary = st.get("wing_cmd", {"mode": "follow", "tgt": null})
	st["wing_cmd"] = wc
	if String(wc.get("mode", "follow")) == mode:
		return                                  # 幂等：同模式直返
	wc["mode"] = mode
	wc["tgt"] = null
	if mode == "focus":
		var player: Dictionary = st.get("player", {})
		var t: Variant = st.get("msl_target", null)
		if t != null:
			var td: Dictionary = t
			if not bool(td.get("alive", false)) or bool(td.get("fake", false)):
				t = null
		if t != null:
			var ttd: Dictionary = t
			if bool(ttd.get("special", false)) or bool(ttd.get("mimic", false)):
				# 特殊 JAM/UNKNOWN 不可集火 → 改为最近普通 JAM（XZ 距离）
				t = null
				var best: Variant = null
				var bd := 1e18
				for e in st.get("enemies", []):
					var ed: Dictionary = e
					if not bool(ed.get("alive", false)) or float(ed.get("dying", 0.0)) > 0.0 \
							or String(ed.get("ai", "")) != "jam" \
							or bool(ed.get("special", false)) or bool(ed.get("mimic", false)):
						continue
					var ddx := float(ed.get("x", 0.0)) - float(player.get("x", 0.0))
					var ddz := float(ed.get("z", 0.0)) - float(player.get("z", 0.0))
					var dd := ddx * ddx + ddz * ddz
					if dd < bd:
						bd = dd
						best = ed
				t = best
		wc["tgt"] = t
	# addTextP/radio/sfx 为表现层（略）

# ---------------------------------------------------------------------------
# updateFriendlies（8034）——dying 倒数 / DK 分派 / 僚机指令 / aiUpdate 分派
# ---------------------------------------------------------------------------

static func update_friendlies(st: Dictionary, dt: float) -> void:
	var friendlies: Array = st.get("friendlies", [])
	var wc: Dictionary = st.get("wing_cmd", {"mode": "follow", "tgt": null})
	st["wing_cmd"] = wc
	var saved_foes: Variant = st.get("foe_list", null)
	st["foe_list"] = st.get("enemies", [])          # updateFriendlies 的 foes = enemies
	for e in friendlies:
		var ed: Dictionary = e
		if not bool(ed.get("alive", true)):
			continue
		if float(ed.get("dying", 0.0)) > 0.0:
			ed["dying"] = float(ed.get("dying", 0.0)) - dt
			if float(ed["dying"]) <= 0.0:
				ed["alive"] = false
				# Unit B5：obj/beam 清除（哨兵置 null；集成清实际节点）
				ed["obj"] = null
				ed["beam"] = null
			continue
		if bool(ed.get("dk", false)):
			update_dancing_knight(st, ed, dt)
			continue
		# 僚机指令：集火 → 玩家当前锁定；规避 → state evade 且不开火；自由 → 默认 AI
		if String(wc.get("mode", "")) == "focus":
			var wt: Variant = wc.get("tgt", null)
			if wt != null:
				var wtd: Dictionary = wt
				if bool(wtd.get("alive", false)) and not bool(wtd.get("special", false)) \
						and not bool(wtd.get("mimic", false)):
					ed["tgt"] = wt
		if String(wc.get("mode", "")) == "evade" and String(ed.get("state", "")) != "evade":
			ed["state"] = "evade"
			ed["stateT"] = 0.0
			ed["tgt"] = null
		var intents := EnemyAI.ai_update(ed, dt, st, false)
		_wire_intents(st, intents)                    # 上游 aiUpdate 直推 eBullets/missiles
		if String(wc.get("mode", "")) == "evade":
			ed["fireT"] = maxf(float(ed.get("fireT", 0.0)), 1.2)   # 规避：压制开火
	st["foe_list"] = saved_foes

# ---------------------------------------------------------------------------
# updateJAM（8390）——敌机分派 + 对玩家长锁导弹
# ---------------------------------------------------------------------------

static func update_jam(st: Dictionary, dt: float) -> void:
	var enemies: Array = st.get("enemies", [])
	var player: Dictionary = st.get("player", {})
	# foes = friendlies + player（B15-1：模块级 scratch 复用，零分配语义）
	var foes: Array = st.get("_foes_scratch", [])
	foes.clear()
	for f in st.get("friendlies", []):
		foes.append(f)
	foes.append(player)
	st["_foes_scratch"] = foes
	var saved_foes: Variant = st.get("foe_list", null)
	st["foe_list"] = foes
	for e in enemies:
		var ed: Dictionary = e
		if String(ed.get("type", "")) == "banshee":
			var brc: Variant = st.get("banshee_update_fn", null)
			if brc is Callable:
				(brc as Callable).call(ed, dt)
			continue
		if not bool(ed.get("alive", true)):
			continue
		if bool(ed.get("tutorial", false)) and float(ed.get("t", 0.0)) > TUTORIAL_EXIT_T:
			ed["alive"] = false                    # 教学靶机 25s 自动离场（fx 视觉略）
			continue
		if float(ed.get("dying", 0.0)) > 0.0:
			ed["dying"] = float(ed.get("dying", 0.0)) - dt
			# obj.rotation.z += 5dt 为视觉层（略）
			if float(ed["dying"]) <= 0.0:
				ed["alive"] = false
				ed["obj"] = null
			continue
		if String(ed.get("ai", "")) != "jam":
			continue
		# 对玩家的远程锁定导弹（低频、低转向，可加力/干扰弹摆脱）
		var lockt := float(ed.get("lockT", 0.0))
		if lockt == 0.0:
			lockt = _rand_range(st, JAM_LOCKT_INIT_MIN, JAM_LOCKT_INIT_MIN + JAM_LOCKT_INIT_SPAN)
		lockt -= dt
		ed["lockT"] = lockt
		if lockt <= 0.0 and bool(player.get("alive", true)):
			ed["lockT"] = _rand_range(st, JAM_LOCKT_RESET_MIN, JAM_LOCKT_RESET_MIN + JAM_LOCKT_RESET_SPAN)
			var hostile_n := 0
			for m in st.get("missiles", []):
				if bool((m as Dictionary).get("hostile", false)):
					hostile_n += 1
			if hostile_n < JAM_LR_HOSTILE_CAP and _rng(st) < JAM_LR_P:
				var mx := float(ed.get("x", 0.0))
				var my := float(ed.get("y", 0.0)) + JAM_LR_MUZZLE_UP
				var mz := float(ed.get("z", 0.0))
				var dx2 := float(player.get("x", 0.0)) - mx
				var dy2 := float(player.get("y", 0.0)) - my
				var dz2 := float(player.get("z", 0.0)) - mz
				var dd2 := sqrt(dx2 * dx2 + dy2 * dy2 + dz2 * dz2)
				if dd2 == 0.0:
					dd2 = 1.0
				(st.get("missiles", []) as Array).append({
					"x": mx, "y": my, "z": mz,
					"vx": dx2 / dd2 * JAM_LR_SPD, "vy": dy2 / dd2 * JAM_LR_SPD, "vz": dz2 / dd2 * JAM_LR_SPD,
					"hostile": true, "turn": JAM_LR_TURN, "spd": JAM_LR_SPD,
					"life": JAM_LR_LIFE, "t": 0.0, "boost": JAM_LR_BOOST,
					"target": player, "trail": [], "alive": true,
				})
		var intents := EnemyAI.ai_update(ed, dt, st, true)
		_wire_intents(st, intents)                    # 上游 aiUpdate 直推 eBullets/missiles
	st["foe_list"] = saved_foes

# ---------------------------------------------------------------------------
# Dancing Knight：spawnDancingKnight（8092）/ dkSummon（8119）/ updateDancingKnight（8144）
# ---------------------------------------------------------------------------

static func spawn_dancing_knight(st: Dictionary) -> Variant:
	if _dk_count(st) >= DK_MAX:
		return null
	var player: Dictionary = st.get("player", {})
	var fw := _player_fwd(st)
	var rt := _player_right(st)
	var side := -1.0 if _rng(st) < 0.5 else 1.0
	var e := {
		"type": "dk", "alive": true, "hp": DK_HP, "hpMax": DK_HP,
		"x": float(player.get("x", 0.0)) + fw.x * DK_SPAWN_FWD + rt.x * side * DK_SPAWN_SIDE,
		"y": clampf(float(player.get("y", 0.0)), DK_Y_MIN, DK_Y_MAX),
		"z": float(player.get("z", 0.0)) + fw.z * DK_SPAWN_FWD + rt.z * side * DK_SPAWN_SIDE,
		"spd": AI_SPD, "r": 8.0, "t": 0.0, "tgt": null, "state": "join", "stateT": 0.0,
		"heading": {"x": 0.0, "y": 0.0, "z": -1.0}, "noseZ": -1,
		"orbitDir": 1.0 if _rng(st) < 0.5 else -1.0,
		"ai": "faf", "dk": true,
		"lockT": 0.0, "laserT": 0.0, "laserCd": 0.0,
		"vx": 0.0, "vy": 0.0, "vz": 0.0, "flash": 0.0, "dying": 0.0, "leaveDist": 0.0,
		"hitR": 6.0, "obj": {}, "beam": null,
	}
	(st.get("friendlies", []) as Array).append(e)
	_dk_stats(st)["n"] = int(_dk_stats(st).get("n", 0)) + 1
	return e

static func dk_summon(st: Dictionary) -> Variant:
	# 第二次按：脱离（向地图边界飞行 5km 消失）
	for f in st.get("friendlies", []):
		var fd: Dictionary = f
		if bool(fd.get("dk", false)) and bool(fd.get("alive", false)) and String(fd.get("mode", "")) != "leave":
			fd["mode"] = "leave"
			var player: Dictionary = st.get("player", {})
			var dx := float(fd.get("x", 0.0)) - float(player.get("x", 0.0))
			var dz := float(fd.get("z", 0.0)) - float(player.get("z", 0.0))
			var dl := sqrt(dx * dx + dz * dz)
			if dl == 0.0:
				dl = 1.0
			fd["leaveDir"] = {"x": dx / dl, "z": dz / dl}
			fd["leaveDist"] = 0.0
			return fd
	return spawn_dancing_knight(st)

static func update_dancing_knight(st: Dictionary, e: Dictionary, dt: float) -> void:
	if e.get("obj", null) == null:
		return                                  # 被击落/已移除：跳过
	if float(e.get("flash", 0.0)) > 0.0:
		e["flash"] = float(e.get("flash", 0.0)) - dt
	e["stateT"] = float(e.get("stateT", 0.0)) + dt
	e["t"] = float(e.get("t", 0.0)) + dt
	if float(e.get("laserCd", 0.0)) > 0.0:
		e["laserCd"] = float(e.get("laserCd", 0.0)) - dt
	var player: Dictionary = st.get("player", {})
	var wc: Dictionary = st.get("wing_cmd", {"mode": "follow", "tgt": null})
	st["wing_cmd"] = wc
	var ds := _dk_stats(st)

	# 目标：普通 JAM（3500² 搜索；ew 权重 ×0.35；special/mimic/非 jam 排除）
	var tgt: Variant = e.get("tgt", null)
	if tgt == null or not bool((tgt as Dictionary).get("alive", false)) \
			or float((tgt as Dictionary).get("dying", 0.0)) > 0.0 \
			or bool((tgt as Dictionary).get("special", false)) \
			or bool((tgt as Dictionary).get("mimic", false)):
		var best: Variant = null
		var bd := DK_SEARCH_R2
		var ex := float(e.get("x", 0.0))
		var ey0 := float(e.get("y", 0.0))
		var ez := float(e.get("z", 0.0))
		for f in st.get("enemies", []):
			var fd: Dictionary = f
			if not bool(fd.get("alive", false)) or float(fd.get("dying", 0.0)) > 0.0 \
					or bool(fd.get("special", false)) or bool(fd.get("mimic", false)):
				continue
			if String(fd.get("ai", "")) != "jam":
				continue
			var dd := pow(float(fd.get("x", 0.0)) - ex, 2.0) + pow(float(fd.get("y", 0.0)) - ey0, 2.0) \
					+ pow(float(fd.get("z", 0.0)) - ez, 2.0)
			if bool(fd.get("ew", false)):
				dd *= DK_EW_WEIGHT               # 电子战 JAM 优先处理
			if dd < bd:
				bd = dd
				best = fd
		tgt = best
		e["tgt"] = best
		e["lockT"] = 0.0

	# 僚机指令：集火覆盖自主选目标；跟随时 1500 外丢目标（保持编队）
	var evade_mode := String(wc.get("mode", "")) == "evade"
	e["evadeMode"] = evade_mode
	if String(wc.get("mode", "")) == "focus":
		var wt: Variant = wc.get("tgt", null)
		if wt != null:
			var wtd: Dictionary = wt
			if bool(wtd.get("alive", false)) and float(wtd.get("dying", 0.0)) <= 0.0 \
					and not bool(wtd.get("special", false)) and not bool(wtd.get("mimic", false)):
				tgt = wtd
				e["tgt"] = tgt
	elif String(wc.get("mode", "")) == "follow" and tgt != null:
		var tgd: Dictionary = tgt
		if not bool(tgd.get("ew", false)):
			var hdx := float(tgd.get("x", 0.0)) - float(e.get("x", 0.0))
			var hdz := float(tgd.get("z", 0.0)) - float(e.get("z", 0.0))
			if sqrt(hdx * hdx + hdz * hdz) > DK_FOLLOW_DROP_R:
				tgt = null
				e["tgt"] = null

	# 移动目标 + 期望速度
	var tx := 0.0
	var ty := 0.0
	var tz := 0.0
	var want_spd := 300.0
	if String(e.get("mode", "")) == "leave":
		# 脱离：向边界方向飞行，5km 后消失（Unit B5：beam+obj 清除）
		var lv: Dictionary = e.get("leaveDir", {"x": 0.0, "z": 1.0})
		tx = float(e.get("x", 0.0)) + float(lv.get("x", 0.0)) * 1000.0
		ty = float(e.get("y", 0.0))
		tz = float(e.get("z", 0.0)) + float(lv.get("z", 0.0)) * 1000.0
		want_spd = DK_LEAVE_SPD
		e["leaveDist"] = float(e.get("leaveDist", 0.0)) + DK_LEAVE_SPD * dt
		if float(e["leaveDist"]) > DK_LEAVE_DIST or float(e.get("stateT", 0.0)) > DK_LEAVE_T:
			e["alive"] = false
			e["obj"] = null
			e["beam"] = null
			return
	elif (String(wc.get("mode", "")) == "free" or String(wc.get("mode", "")) == "focus") \
			and tgt != null and not evade_mode:
		# 自由/集火：追击目标（速度独立于机头）
		var tgd2: Dictionary = tgt
		tx = float(tgd2.get("x", 0.0))
		ty = float(tgd2.get("y", 0.0))
		tz = float(tgd2.get("z", 0.0))
		var dd2 := sqrt(pow(float(tgd2.get("x", 0.0)) - float(e.get("x", 0.0)), 2.0)
				+ pow(float(tgd2.get("y", 0.0)) - float(e.get("y", 0.0)), 2.0)
				+ pow(float(tgd2.get("z", 0.0)) - float(e.get("z", 0.0)), 2.0))
		want_spd = DK_CHASE_FAR_SPD if dd2 > DK_CHASE_FAR else DK_CHASE_NEAR_SPD
	elif evade_mode:
		# 分散规避：横向正弦机动 + 远离目标，不开火
		var fw_e := _player_fwd(st)
		var rt_e := _player_right(st)
		var weave := sin(float(e.get("t", 0.0)) * DK_WEAVE_FREQ) * DK_WEAVE_AMP
		tx = float(player.get("x", 0.0)) + fw_e.x * DK_EVADE_FWD + rt_e.x * weave
		ty = clampf(float(player.get("y", 0.0)), DK_Y_MIN, DK_Y_MAX)
		tz = float(player.get("z", 0.0)) + fw_e.z * DK_EVADE_FWD + rt_e.z * weave
		want_spd = DK_EVADE_SPD
	else:
		# 跟随玩家：后方编队位（60~150 间距）
		var fw_f := _player_fwd(st)
		var rt_f := _player_right(st)
		var slot := DK_FOLLOW_SLOT if float(e.get("orbitDir", 1.0)) > 0.0 else -DK_FOLLOW_SLOT
		tx = float(player.get("x", 0.0)) + fw_f.x * DK_FOLLOW_FWD + rt_f.x * slot
		ty = clampf(float(player.get("y", 0.0)), DK_Y_MIN, DK_Y_MAX)
		tz = float(player.get("z", 0.0)) + fw_f.z * DK_FOLLOW_FWD + rt_f.z * slot
		var pd := sqrt(pow(float(e.get("x", 0.0)) - float(player.get("x", 0.0)), 2.0)
				+ pow(float(e.get("y", 0.0)) - float(player.get("y", 0.0)), 2.0)
				+ pow(float(e.get("z", 0.0)) - float(player.get("z", 0.0)), 2.0))
		want_spd = DK_CATCH_FAR_SPD if pd > DK_CATCH_FAR else (DK_CATCH_MID_SPD if pd > DK_CATCH_MID else DK_CHASE_NEAR_SPD)

	# 速度：朝编队位（与机头独立，可侧移扫射）
	var gx := tx - float(e.get("x", 0.0))
	var gy := ty - float(e.get("y", 0.0))
	var gz := tz - float(e.get("z", 0.0))
	var gl := sqrt(gx * gx + gy * gy + gz * gz)
	if gl == 0.0:
		gl = 1.0
	var vg := minf(1.0, DK_V_GAIN * dt)
	e["vx"] = float(e.get("vx", 0.0)) + (gx / gl * want_spd - float(e.get("vx", 0.0))) * vg
	e["vy"] = float(e.get("vy", 0.0)) + (gy / gl * want_spd - float(e.get("vy", 0.0))) * vg
	e["vz"] = float(e.get("vz", 0.0)) + (gz / gl * want_spd - float(e.get("vz", 0.0))) * vg

	# 机头：射程内目标优先（激光火炮），否则沿速度方向
	var nose_z := int(EnemyAI._js_or_f(e.get("noseZ", null), 1.0))
	if nose_z == 0:
		nose_z = 1
	var aim_x := NAN
	var aim_y := NAN
	var aim_z := NAN
	if tgt != null:
		var tgd3: Dictionary = tgt
		if bool(tgd3.get("alive", false)) and float(tgd3.get("dying", 0.0)) <= 0.0:
			var adx0 := float(tgd3.get("x", 0.0)) - float(e.get("x", 0.0))
			var ady0 := float(tgd3.get("y", 0.0)) - float(e.get("y", 0.0))
			var adz0 := float(tgd3.get("z", 0.0)) - float(e.get("z", 0.0))
			var ad0 := sqrt(adx0 * adx0 + ady0 * ady0 + adz0 * adz0)
			if ad0 == 0.0:
				ad0 = 1.0
			if ad0 < DK_AIM_RANGE:
				aim_x = float(tgd3.get("x", 0.0))
				aim_y = float(tgd3.get("y", 0.0))
				aim_z = float(tgd3.get("z", 0.0))
	if is_nan(aim_x):
		aim_x = float(e.get("x", 0.0)) + float(e.get("vx", 0.0))
		aim_y = float(e.get("y", 0.0)) + float(e.get("vy", 0.0))
		aim_z = float(e.get("z", 0.0)) + float(e.get("vz", 0.0))
	var gx2 := aim_x - float(e.get("x", 0.0))
	var gy2 := aim_y - float(e.get("y", 0.0))
	var gz2 := aim_z - float(e.get("z", 0.0))
	var gl2 := sqrt(gx2 * gx2 + gy2 * gy2 + gz2 * gz2)
	if gl2 == 0.0:
		gl2 = 1.0
	var want_heading := Vector3(gx2 / gl2, gy2 / gl2, gz2 / gl2)
	if e.get("q", null) == null:
		var hd0 := EnemyAI._v3(e.get("heading", {"x": 0.0, "y": 0.0, "z": -1.0}))
		if hd0.length_squared() > 0.0:
			hd0 = hd0.normalized()
		e["q"] = EnemyAI._quat_from_unit_vectors(Vector3(0.0, 0.0, float(nose_z)), hd0)
	var q_e: Quaternion = e.get("q", Quaternion.IDENTITY)
	# lookAt((0,0,0) → wantHeading)：局部 −Z 朝 wantHeading（DK 机头 −Z）
	var q_t := EnemyAI._quat_looking_at(Vector3.ZERO, want_heading, Vector3(0.0, 1.0, 0.0), true)
	if not is_finite(q_t.x + q_t.y + q_t.z + q_t.w + q_e.x + q_e.y + q_e.z + q_e.w):
		return
	q_e = EnemyAI._rotate_towards(q_e, q_t, minf(DK_TURN_MAX * dt, DK_TURN_CAP)).normalized()
	e["q"] = q_e
	var fw2: Vector3 = q_e * Vector3(0.0, 0.0, float(nose_z))
	e["heading"] = {"x": fw2.x, "y": fw2.y, "z": fw2.z}

	# 速度脚本：平滑插值 + 推力率限 + 最低 180
	var spd_prev := float(e.get("spd", AI_SPD))
	e["spd"] = float(e.get("spd", AI_SPD)) + (want_spd - float(e.get("spd", AI_SPD))) * minf(1.0, DK_SPD_GAIN * dt)
	var up_max := EnemyAI.THRUST_AB * dt
	var dn_max := EnemyAI.THRUST_DN * dt
	if float(e["spd"]) - spd_prev > up_max:
		e["spd"] = spd_prev + up_max
	elif spd_prev - float(e["spd"]) > dn_max:
		e["spd"] = spd_prev - dn_max
	e["spd"] = maxf(DK_MIN_SPD, float(e["spd"]))

	# 积分（速度独立于机头）+ 地形/交战带钳制
	e["x"] = float(e.get("x", 0.0)) + float(e.get("vx", 0.0)) * dt
	e["y"] = float(e.get("y", 0.0)) + float(e.get("vy", 0.0)) * dt
	e["z"] = float(e.get("z", 0.0)) + float(e.get("vz", 0.0)) * dt
	var g_y := _terrain(st, float(e.get("x", 0.0)), float(e.get("z", 0.0)))
	if float(e.get("y", 0.0)) < g_y + DK_TERRAIN_CLEAR:
		e["y"] = g_y + DK_TERRAIN_CLEAR
	if float(e.get("y", 0.0)) > DK_Y_CEIL:
		e["y"] = DK_Y_CEIL
	if float(e.get("y", 0.0)) < DK_Y_FLOOR:
		e["y"] = DK_Y_FLOOR

	# 与普通 FAF 编队保持间距（<60 分离，增益 6dt）
	for f in st.get("friendlies", []):
		var fd2: Dictionary = f
		if not bool(fd2.get("alive", false)) or fd2 == e or bool(fd2.get("dk", false)):
			continue
		var sx := float(e.get("x", 0.0)) - float(fd2.get("x", 0.0))
		var sy := float(e.get("y", 0.0)) - float(fd2.get("y", 0.0))
		var sz := float(e.get("z", 0.0)) - float(fd2.get("z", 0.0))
		var sd := sqrt(sx * sx + sy * sy + sz * sz)
		if sd == 0.0:
			sd = 1.0
		if sd < DK_SEP:
			var push := (DK_SEP - sd) / sd * minf(1.0, DK_SEP_GAIN * dt)
			e["x"] = float(e.get("x", 0.0)) + sx * push
			e["y"] = float(e.get("y", 0.0)) + sy * push
			e["z"] = float(e.get("z", 0.0)) + sz * push

	# ---- 激光火炮：机头圆锥（半角 4°，射程 1500）----
	var in_cone := false
	var dist := 1e9
	if tgt != null:
		var tgd4: Dictionary = tgt
		if bool(tgd4.get("alive", false)) and float(tgd4.get("dying", 0.0)) <= 0.0:
			var adx := float(tgd4.get("x", 0.0)) - float(e.get("x", 0.0))
			var ady := float(tgd4.get("y", 0.0)) - float(e.get("y", 0.0))
			var adz := float(tgd4.get("z", 0.0)) - float(e.get("z", 0.0))
			dist = sqrt(adx * adx + ady * ady + adz * adz)
			if dist == 0.0:
				dist = 1.0
			var dot := (fw2.x * adx + fw2.y * ady + fw2.z * adz) / dist
			in_cone = dot > DK_CONE_DOT and dist < DK_CONE_RANGE
	ds["cone"] = in_cone
	if in_cone and dist < DK_CONE_RANGE and not evade_mode:
		e["lockT"] = float(e.get("lockT", 0.0)) + dt          # 锁定 0.3s
		if float(e["lockT"]) > DK_LOCK_TIME and float(e.get("laserCd", 0.0)) <= 0.0 \
				and float(e.get("laserT", 0.0)) <= 0.0:
			e["laserT"] = DK_LASER_T                          # 激光脉冲 0.25s
			e["laserCd"] = DK_LASER_CD                        # 冷却 2.5s
			ds["fire"] = int(ds.get("fire", 0)) + 1
			if e.get("beam", null) == null:
				e["beam"] = {}                                # 每架仅创建一次（对象复用）
				ds["newObjs"] = int(ds.get("newObjs", 0)) + 1
	else:
		e["lockT"] = maxf(0.0, float(e.get("lockT", 0.0)) - DK_LOCK_DECAY * dt)   # 脱锥不断锁

	if float(e.get("laserT", 0.0)) > 0.0 and tgt != null and bool((tgt as Dictionary).get("alive", false)):
		e["laserT"] = float(e.get("laserT", 0.0)) - dt
		# 光束：机头下方炮口指向目标；命中判定（上游双条件原样：segDist2 muzzle→tgt 恒真 + bl<rr+20）
		var mx2 := float(e.get("x", 0.0)) + fw2.x * 6.0
		var my2 := float(e.get("y", 0.0)) + fw2.y * 6.0 - 1.4
		var mz2 := float(e.get("z", 0.0)) + fw2.z * 6.0
		var tgd5: Dictionary = tgt
		var bx := float(tgd5.get("x", 0.0)) - mx2
		var by := float(tgd5.get("y", 0.0)) - my2
		var bz := float(tgd5.get("z", 0.0)) - mz2
		var bl := sqrt(bx * bx + by * by + bz * bz)
		if bl == 0.0:
			bl = 1.0
		# beam 视觉（position/scale/quaternion/opacity）归集成方
		if bool(tgd5.get("alive", false)) and float(tgd5.get("dying", 0.0)) <= 0.0:
			var rr := DK_BEAM_R_BASE + float(EnemyAI._js_or_f(
					EnemyAI._js_or_f(tgd5.get("hitR", null), tgd5.get("r", null)), 20.0))
			if Weapons.seg_dist2(mx2, my2, mz2, float(tgd5.get("x", 0.0)), float(tgd5.get("y", 0.0)),
					float(tgd5.get("z", 0.0)), float(tgd5.get("x", 0.0)), float(tgd5.get("y", 0.0)),
					float(tgd5.get("z", 0.0))) < rr * rr or bl < rr + DK_BEAM_ALT:
				tgd5["hp"] = float(tgd5.get("hp", 0.0)) - DK_DPS * dt
				tgd5["flash"] = DK_FLASH_HIT
				ds["hit"] = int(ds.get("hit", 0)) + 1
				if float(tgd5["hp"]) <= 0.0 and not bool(tgd5.get("special", false)):
					Weapons.kill_enemy(st, tgd5)
				# 光束可波及低空 JAM 设施（跃动骑士可摧毁）
				Weapons.facility_hit_check(st, float(tgd5.get("x", 0.0)), float(tgd5.get("y", 0.0)),
						float(tgd5.get("z", 0.0)), DK_FAC_DPS * dt)
		if float(e.get("laserT", 0.0)) <= 0.0 and e.get("beam", null) != null:
			pass                                    # beam.visible=false 为视觉层（略）

# ---------------------------------------------------------------------------
# spawnAnomaly（9651）——高价值侦察目标
# ---------------------------------------------------------------------------

static func spawn_anomaly(st: Dictionary) -> Dictionary:
	var player: Dictionary = st.get("player", {})
	var ax := float(player.get("x", 0.0)) + _rand_range(st, -2600.0, 2600.0)
	var az := float(player.get("z", 0.0)) - _rand_range(st, 1400.0, 2600.0)
	var a := {
		"type": "anomaly", "alive": true, "r": 200.0, "t": 0.0,
		"x": ax,
		"y": maxf(_terrain(st, ax, az) + ANOMALY_TERRAIN_FLOOR,
				float(player.get("y", 0.0)) + _rand_range(st, -200.0, 350.0)),
		"z": az,
	}
	(st.get("anomalies", []) as Array).append(a)
	return a

# ---------------------------------------------------------------------------
# 侦察随机事件（9692-9790）：A faf_flyby / B unknown_mimic / C jam_probe
# ---------------------------------------------------------------------------

static func recon_high_count(st: Dictionary) -> int:
	var n := 0
	for e in st.get("enemies", []):
		if bool((e as Dictionary).get("alive", false)) and float((e as Dictionary).get("y", 0.0)) > RECON_HIGH_Y:
			n += 1
	for f in st.get("friendlies", []):
		if bool((f as Dictionary).get("alive", false)) and float((f as Dictionary).get("y", 0.0)) > RECON_HIGH_Y:
			n += 1
	return n

static func end_recon_event(st: Dictionary) -> void:
	var re: Dictionary = st.get("recon_ev", {"cd": 0.0, "active": null, "t": 0.0, "ents": []})
	st["recon_ev"] = re
	for e in re.get("ents", []):
		if e != null and bool((e as Dictionary).get("alive", false)):
			(e as Dictionary)["alive"] = false
	re["ents"] = []
	re["active"] = null
	re["cd"] = _rand_range(st, RECON_CD_END_MIN, RECON_CD_END_MIN + RECON_CD_END_SPAN)

static func spawn_recon_event(st: Dictionary) -> Variant:
	if recon_high_count(st) > RECON_HIGH_MAX:
		return null                                # 高空已有实体，不叠加
	var player: Dictionary = st.get("player", {})
	var px := float(player.get("x", 0.0))
	var py := float(player.get("y", 0.0))
	var pz := float(player.get("z", 0.0))
	var re: Dictionary = st.get("recon_ev", {"cd": 0.0, "active": null, "t": 0.0, "ents": []})
	st["recon_ev"] = re
	var fwd := _player_fwd(st)
	var base := atan2(fwd.x, fwd.z)
	var r := _rng(st)
	if r < RECON_A_R:
		# A. FAF 三机编队掠过：沿固定航线穿过玩家附近空域，不攻击
		var side := -1.0 if _rng(st) < 0.5 else 1.0
		var a0 := base + side * RECON_A_SIDE
		var dist := _rand_range(st, RECON_A_DIST_MIN, RECON_A_DIST_MIN + RECON_A_DIST_SPAN)
		var fy := clampf(py + _rand_range(st, RECON_A_Y_OFF_MIN, RECON_A_Y_OFF_MIN + RECON_A_Y_OFF_SPAN),
				RECON_A_Y_MIN, RECON_A_Y_MAX)
		var cx := px + sin(a0) * dist
		var cz := pz + cos(a0) * dist
		var tx := px + sin(base) * RECON_A_TARGET
		var tz := pz + cos(base) * RECON_A_TARGET
		var dl := sqrt(pow(tx - cx, 2.0) + pow(tz - cz, 2.0))
		if dl == 0.0:
			dl = 1.0
		for i in 3:
			var ox := (float(i) - 1.0) * RECON_A_SLOT
			spawn_friendly(st, cx - (tz - cz) / dl * ox, fy, cz + (tx - cx) / dl * ox)
			var fr: Array = st.get("friendlies", [])
			if fr.size() > 0:
				var f: Dictionary = fr[fr.size() - 1]
				if bool(f.get("alive", false)):
					f["peaceful"] = true
					f["hp"] = 1e9
					f["evHigh"] = true
					f["state"] = "ingress"
					f["stateT"] = 0.0
					f["ing"] = {"x": tx + _rand_range(st, -500.0, 500.0),
							"y": fy + _rand_range(st, -80.0, 140.0),
							"z": tz + _rand_range(st, -500.0, 500.0)}
					(re.get("ents", []) as Array).append(f)
		return "faf_flyby"
	if r < RECON_B_R:
		# B. UNKNOWN 雪风同款机：1~2 架远距离伴随探测
		var nm := 1 if _rng(st) < RECON_B_N_P else 2
		var a1 := base + _rand_range(st, -RECON_B_ANG, RECON_B_ANG)
		var d1 := _rand_range(st, RECON_B_DIST_MIN, RECON_B_DIST_MIN + RECON_B_DIST_SPAN)
		var my := clampf(py + _rand_range(st, RECON_B_Y_OFF_MIN, RECON_B_Y_OFF_MIN + RECON_B_Y_OFF_SPAN),
				RECON_B_Y_MIN, RECON_B_Y_MAX)
		for i in nm:
			var ex := px + sin(a1) * d1 + _rand_range(st, -300.0, 300.0)
			var ez := pz + cos(a1) * d1 + _rand_range(st, -300.0, 300.0)
			var e := spawn_mimic(st, ex, my + _rand_range(st, -60.0, 60.0), ez)
			(re.get("ents", []) as Array).append(e)
		return "unknown_mimic"
	# C. 偶发高空 JAM：1~2 架从远处进场试探
	var nm2 := 1 if _rng(st) < RECON_C_N_P else 2
	var a2 := base + _rand_range(st, -RECON_C_ANG, RECON_C_ANG)
	var d2 := _rand_range(st, RECON_C_DIST_MIN, RECON_C_DIST_MIN + RECON_C_DIST_SPAN)
	for i in nm2:
		var e: Variant = spawn_jam(st, "delta" if _rng(st) < 0.5 else "diamond",
				px + sin(a2) * d2 + _rand_range(st, -250.0, 250.0),
				clampf(py + _rand_range(st, -150.0, 150.0), RECON_C_Y_MIN, RECON_C_Y_MAX),
				pz + cos(a2) * d2 + _rand_range(st, -250.0, 250.0))
		if e != null and bool((e as Dictionary).get("alive", false)):
			var ed: Dictionary = e
			ed["evHigh"] = true
			ed["probe"] = true
			ed["hp"] = 1e9
			ed["state"] = "ingress"
			ed["stateT"] = 0.0
			ed["ing"] = {"x": px + _rand_range(st, -700.0, 700.0),
					"y": py + _rand_range(st, -150.0, 200.0),
					"z": pz + _rand_range(st, -700.0, 700.0)}
			(re.get("ents", []) as Array).append(ed)
	return "jam_probe"

static func update_recon_events(st: Dictionary, dt: float) -> void:
	var player: Dictionary = st.get("player", {})
	var re: Dictionary = st.get("recon_ev", {"cd": 0.0, "active": null, "t": 0.0, "ents": []})
	st["recon_ev"] = re
	if re.get("active", null) != null:
		re["t"] = float(re.get("t", 0.0)) + dt
		var ents: Array = re.get("ents", [])
		for i in range(ents.size() - 1, -1, -1):
			var e: Variant = ents[i]
			if e == null or not bool((e as Dictionary).get("alive", false)):
				ents.remove_at(i)
				continue
			var ed: Dictionary = e
			var dd := sqrt(pow(float(ed.get("x", 0.0)) - float(player.get("x", 0.0)), 2.0)
					+ pow(float(ed.get("y", 0.0)) - float(player.get("y", 0.0)), 2.0)
					+ pow(float(ed.get("z", 0.0)) - float(player.get("z", 0.0)), 2.0))
			if dd > RECON_DD_MAX or float(ed.get("stateT", 0.0)) > RECON_ENT_T_MAX:
				# 远离/超时 → 静默离场（Unit C：巡航高度事件带内 dd 恒 <5200，不误删）
				ed["alive"] = false
				ed["obj"] = null
				ents.remove_at(i)
		if (re.get("ents", []) as Array).is_empty() or float(re.get("t", 0.0)) > RECON_T_MAX:
			end_recon_event(st)
		return
	re["cd"] = float(re.get("cd", 0.0)) - dt
	if float(re["cd"]) <= 0.0 and String(st.get("mode", "recon")) != "faf" \
			and float(player.get("y", 0.0)) > RECON_HIGH_Y and not bool(st.get("banshee_mode", false)):
		var kind: Variant = spawn_recon_event(st)
		if kind != null:
			re["active"] = kind
			re["t"] = 0.0
		else:
			re["cd"] = RECON_CD_FAIL

# ---------------------------------------------------------------------------
# updateDirector（9964）——事件调度
# ---------------------------------------------------------------------------

static func update_director(st: Dictionary, dt: float) -> void:
	var player: Dictionary = st.get("player", {})
	var director: Dictionary = st.get("director", {"t": 0.0, "faf_cd": 4.0, "event_cd": 40.0, "event_n": 0})
	st["director"] = director
	director["t"] = float(director.get("t", 0.0)) + dt
	if float(st.get("ai_radio_cd", 0.0)) > 0.0:
		st["ai_radio_cd"] = float(st.get("ai_radio_cd", 0.0)) - dt
	# 侦察高空（玩家 >5000m）：常规低空刷怪器全部关闭，仅随机事件管理器
	if String(st.get("mode", "recon")) != "faf" and float(player.get("y", 0.0)) > RECON_HIGH_Y \
			and not bool(st.get("banshee_mode", false)):
		update_recon_events(st, dt)
		return
	var enemies: Array = st.get("enemies", [])
	var friendlies: Array = st.get("friendlies", [])
	st["jam_spawn_cd"] = float(st.get("jam_spawn_cd", 0.0)) - dt
	director["faf_cd"] = float(director.get("faf_cd", 0.0)) - dt
	director["event_cd"] = float(director.get("event_cd", 0.0)) - dt
	var jam_n := 0
	for e in enemies:
		var ed: Dictionary = e
		if bool(ed.get("alive", false)) and float(ed.get("dying", 0.0)) <= 0.0 \
				and String(ed.get("ai", "")) == "jam":
			jam_n += 1                                    # 濒死不占上限
	if bool(st.get("banshee_mode", false)):
		return                                           # 女妖模式：只刷女妖
	# 交战上限：战区同屏 JAM≤6；外围预备队（含进场）≤6+8
	if jam_n < JAM_MAX and float(st.get("jam_spawn_cd", 0.0)) <= 0.0:
		var radar_alive := Weapons.fac_radar_alive(st)
		st["jam_spawn_cd"] = _rand_range(st, JAM_CD_MIN, JAM_CD_MIN + JAM_CD_SPAN) \
				* (JAM_RADAR_MUL if radar_alive else 1.0)   # 雷达站存活：JAM 生成更快
		var type := "delta"
		var r := _rng(st)
		if r > CRYSTAL_R and float(director.get("t", 0.0)) > CRYSTAL_T:
			type = "crystal"
		elif r > DIAMOND_R:
			type = "diamond"
		if float(director.get("t", 0.0)) > ELITE_T and _rng(st) < ELITE_R:
			type = "elite"
		# JAM 变体：电子战（低速大目标）/ 蜂群（高速小编队）；同占 JAM 上限
		var variant := ""
		var has_ew := false
		for e in enemies:
			var ed2: Dictionary = e
			if bool(ed2.get("alive", false)) and String(ed2.get("ai", "")) == "jam" \
					and bool(ed2.get("ew", false)):
				has_ew = true
				break
		if float(director.get("t", 0.0)) > EW_T and _rng(st) < EW_R and not has_ew:
			variant = "ew"
		elif float(director.get("t", 0.0)) > SWARM_T and _rng(st) < SWARM_R:
			variant = "swarm"
		if variant == "ew":
			spawn_jam(st, "ew",
					float(player.get("x", 0.0)) + _rand_range(st, -4200.0, 4200.0),
					float(player.get("y", 0.0)) + _rand_range(st, -400.0, 600.0),
					float(player.get("z", 0.0)) + _rand_range(st, -4200.0, 4200.0))
		elif variant == "swarm":
			var sx0 := float(player.get("x", 0.0)) + _rand_range(st, -3800.0, 3800.0)
			var sz0 := float(player.get("z", 0.0)) + _rand_range(st, -3800.0, 3800.0)
			var sw_n := mini(SWARM_BASE + (1 if _rng(st) < 0.5 else 0), JAM_MAX - jam_n)
			for sw in sw_n:
				spawn_jam(st, "swarm", sx0 + _rand_range(st, -260.0, 260.0),
						float(player.get("y", 0.0)) + _rand_range(st, -200.0, 300.0),
						sz0 + _rand_range(st, -260.0, 260.0))
		else:
			spawn_ingress(st, true, mini(JAM_INGRESS_MIN
					+ int(floor(_rng(st) * float(JAM_INGRESS_SPAN))), JAM_MAX - jam_n))
	if jam_n > JAM_MAX + JAM_OVERCAP:                    # 超编：最旧巡逻机退场回收
		for e in enemies:
			var ed3: Dictionary = e
			if bool(ed3.get("alive", false)) and String(ed3.get("ai", "")) == "jam" \
					and String(ed3.get("state", "")) == "patrol" and not bool(ed3.get("high", false)):
				ed3["state"] = "egress"
				ed3["stateT"] = 0.0
				ed3["tgt"] = null
				break
	var faf_n := 0
	for f in friendlies:
		if bool((f as Dictionary).get("alive", false)):
			faf_n += 1
	var faf_cap := FAF_FAF_CAP if String(st.get("mode", "recon")) == "faf" else FAF_MAX
	if faf_n < faf_cap and float(director.get("faf_cd", 0.0)) <= 0.0:
		director["faf_cd"] = _rand_range(st, FAF_CD_MIN, FAF_CD_MIN + FAF_CD_SPAN) \
				* (1.0 + (FAF_LINK_MUL if bool(st.get("link_penalty", false)) else 0.0))
		spawn_ingress(st, false, mini(FAF_INGRESS_MIN + int(floor(_rng(st) * float(FAF_INGRESS_SPAN))),
				faf_cap - faf_n))
	if faf_n > faf_cap + FAF_OVERCAP:
		for f in friendlies:
			var fd: Dictionary = f
			if bool(fd.get("alive", false)) and String(fd.get("state", "")) == "patrol":
				fd["state"] = "egress"
				fd["stateT"] = 0.0
				fd["tgt"] = null
				break
	if float(director.get("event_cd", 0.0)) <= 0.0:
		director["event_cd"] = _rand_range(st, EVENT_CD_MIN, EVENT_CD_MIN + EVENT_CD_SPAN)
		director["event_n"] = int(director.get("event_n", 0)) + 1
		var pick := int(director.get("event_n", 0)) % 3
		if String(st.get("mode", "recon")) == "faf":
			pick = 1                                    # FAF：事件只刷低空 JAM 集群
		if pick == 0:
			spawn_anomaly(st)
		elif pick == 1:
			var room := maxi(0, JAM_MAX - jam_n)
			for i in mini(EVENT_CLUSTER, room):
				spawn_jam(st, "crystal", null, null, null)   # 无坐标：player±2000 / y 3000±150
		# pick == 2：女妖级反应播报（纯文本，逻辑无副作用）
