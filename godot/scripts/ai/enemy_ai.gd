# enemy_ai.gd — P3-AI-1：敌机 AI 状态机独立逻辑移植（index.html 当前树实证锚点）。
#
# 纯逻辑静态类：无 Node/场景树/渲染/武器依赖。全部状态经注入 state Dictionary +
# 敌机实体 Dictionary 进出。开火决策**不直接调 weapons.gd**——返回 fire_intents
# （[{kind:"gun"|"msl"|"flare_ai", spawn:Dictionary}]），spawn 为上游 eBullets/missiles/
# 热诱弹载荷的 1:1 字典形状，集成方把 spawn 推入武器 state 即可。
#
# == 状态机（aiUpdate 7522-7960 实证）==
#   PATROL → INTERCEPT → HEAD_ON → MANEUVER(13 种受控机动) → DOGFIGHT → EVADE → RE_ENGAGE
#   + INGRESS（远距回收/编队入场）+ EGRESS（脱离重置）+ PEACEFUL（只飞航线不作战）
#   转移门（当前树常数）：
#     patrol→intercept   aiPickFoe 3200 内（3200²）
#     intercept→head_on  d<720 && d>200 && dotF>0.55（迎面接近才对头）
#     intercept→dogfight d<700（提前进内圈）；stateT>10 → re_engage
#     head_on→dogfight   stateT > rand(2,4)（每帧重掷——上游怪癖，原样保留）
#     dogfight→intercept d>900；stateT>9 → egress；mnvCd<=0 && stateT>1.5 && r<0.45 → 机动
#     机动威胁→evade     存活导弹 target===e 且 1500 内（stateT>0.5，非 maneuver/evade/ingress/egress）
#     evade→re_engage    mnvT > mnvDur（或 1.5 缺省）
#     re_engage→head_on  d<2600 && dotF<−0.2；d<800 → dogfight；stateT>6 → intercept
#     距玩家水平 >4200（非 ingress/maneuver/evade）→ ingress 从玩家前方重入
#
# == 开火门（7875-7905 实证）==
#   机炮：state ∈ {head_on,dogfight,intercept}；td<rangeMax（head_on 520 / 其余 460）；
#         fireT<=0；aimDot>aimMin（head_on 0.55 / 其余 0.68）。
#         fireT 重置 = rand(0.45,1.1) × (1 + 0.8×effMask(tgt))——地形遮蔽拉长间隔。
#         散布 spread = 雷达站存活 ? 0.014 : 0.02；弹速 bs=760；提前量 lead=td/760。
#   导弹：mslT<=0 && td ∈ (250,600) && aimDot>0.5 → mslT=rand(9,15)；
#         弹 {hostile:isJam, turn:2.6, spd:400, life:4.5, boost:0.3, target:tgt}。
#   热诱弹（evade 内联）：flareCd<=0 → aiDropFlares（1~2 枚，own='ai'）→ flareCd=rand(1.2,2.4)。
#
# == 怪癖保留（可观测者逐字）==
#   - 四元数 NaN 净化（7938）：任何非有限分量 → identity + ai_debug.nan（防持续 NaN）。
#   - 机头 NaN（7838）：fw 非有限 → q.identity + fw 重置 + ai_debug.fwBad。
#   - 反向飞行检测（7946）：机头·速度点积 <0 → setFromUnitVectors 重置 + ai_debug.reverse。
#   - 高度软约束（7857）：yMin2=max(gYb+320,200)、yMax2=20000；越界>25 计数（yBad/mnvBad），
#     软拉回 2.5dt（禁硬 clamp）。
#   - 撞地判坠毁（7853）：!e.high && y<terrain+4 → dying=0.8、alive=true、提前 return。
#   - 最小间距（7866）：<120 自动分离，只横向/向上推，限速 45u/s。
#   - 速度率限（7828）：升 ≤THRUST_AB(19.2)×dt、降 ≤10×dt；clamp(240, fast?460:340)||300。
#   - head_on 驻留 rand(2,4) 每帧重掷；aiAim 的 dy 地形/边界修正顺序（先 ±0.14 边界、
#     后 +70 山脊预测）；bank-to-turn 用修正后的 dx/dz。
#   - e.high 上游从未赋值（死标志，仅读）——注入字段缺省 false，行为=低空分支。
#   - 水平回中 `if (false && ...)`（7815）临时停用（排查 NaN）——1:1 保留停用。
#   - turnToward（7070）与 AI_TURN=1.5 上游零调用（死代码）——按规格移植并标注。
#   - m.life 类死字段同 weapons.gd：上游 AI 导弹 life=4.5 从未递减。
#
# == state Dictionary 注入契约 ==
#   player: Dictionary       {x,y,z: float, q: Quaternion}
#   foe_list: Array          aiPickFoe 候选（同 enemies 形状）
#   missiles: Array          威胁扫描（weapons.gd 导弹形状；target 引用比较——深相等近似）
#   terrain_h: Callable(x,z)->float    terrainHeightAt（缺省 0.0——注入以求真）
#   eff_mask_fn: Callable(tgt)->float  effMask(t)（缺省 0.0）
#   fac_radar_alive_fn: Callable()->bool  雷达站存活（缺省 false → spread 0.02）
#   rng: Callable()->float [0,1)   缺省内部确定性 LCG（state["_rng_state"]）
#   wrap_count: int :=0      世界回绕计数（位置跳变监测；集成方维护）
#   ai_debug: Dictionary     计数器（nan/reverse/yBad/mnvBad/headOn/minSep/maxAng/jump/
#                           noseOff/fwBad/...）——缺省自动创建
#   ai_mnv_count: Dictionary 机动累计（缺省自动创建）
#   combat_stats: Dictionary 可选；机炮开火 shots++
#
# == 敌机实体 e 字段契约（spawnJAM 8311 / spawnFriendly 8040 形状）==
#   {x,y,z, spd, vx,vy,vz, heading:{x,y,z}, q:Quaternion, bank:float, noseZ:int(±1),
#    state:String, stateT:float, pt/ing:Dictionary|null, tgt:Dictionary|null,
#    alive:bool, dying:float, hp, r, hitR, fireT, mslT, flash, threatT, turnR,
#    mnv:String, mnvT, mnvDur, mnvCd, mnvFwd/mnvAxis:{x,y,z}, mnvDir:float,
#    mnvTgt:Dictionary|null, flareCd, high:bool, peaceful:bool, ai:String, type:String,
#    special:bool, mimic:bool}
#   ai_update 内补全：q（自 heading 构造）、bank、fireT/mslT/mnvCd 缺省、_lastF、_clamped。
extends RefCounted

# ---- 速度/转向常数（7069-7107 实证）----
const AI_SPD := 300.0            # 巡航
const AI_SPD_FAST := 400.0       # 拦截·攻击·脱离
const AI_TURN := 1.5             # 上游零调用（死代码，按规格移植）
const AI_TURN_Q := 0.52          # 基准转向（相对调校系数）
const AI_TURN_EVADE := 1.0       # 规避瞬时上限
const AI_W_MIN := 0.38           # 角速度钳制 22°/s
const AI_W_MAX := 0.61           # 35°/s
const AI_TURN_R := 480.0
const AI_TURN_R_HARD := 220.0
const THRUST_AB := 19.2          # 物理加速上限（5657）
const THRUST_DN := 10.0

# ---- 状态机门常数 ----
const PATROL_FOE_R2 := 3200.0 * 3200.0
const PATROL_PT_R2 := 150.0 * 150.0        # 22500
const INTERCEPT_LEAD_DIV := 760.0
const DOGFIGHT_LEAD_MUL := 0.9
const HEAD_ON_D_CLOSE := 95.0
const INGRESS_RECALL_R2 := 4200.0 * 4200.0
const THREAT_TAIL_D := 700.0
const THREAT_TAIL_DOT := -0.35
const MISSILE_THREAT_R2 := 1500.0 * 1500.0
const MISSILE_THREAT_STATE_T := 0.5
const EGRESS_T := 1.8
const EGRESS_RECALL_R2 := 4200.0 * 4200.0
const MIN_SEP := 120.0
const MIN_SEP_PUSH_GAIN := 10.0
const MIN_SEP_CAP := 45.0
const Y_MIN_FLOOR := 200.0
const Y_TERRAIN_CLEAR := 320.0
const Y_MAX := 20000.0
const Y_CRASH_CLEAR := 4.0

# ---- 开火门常数 ----
const GUN_RANGE_MAX_HEAD_ON := 520.0
const GUN_RANGE_MAX := 460.0
const GUN_AIM_MIN_HEAD_ON := 0.55
const GUN_AIM_MIN := 0.68
const GUN_CD_MIN := 0.45
const GUN_CD_SPAN := 0.65        # rand(0.45, 1.1)
const GUN_MASK_SLOW := 0.8
const GUN_SPREAD_RADAR := 0.014
const GUN_SPREAD := 0.02
const GUN_BULLET_SPEED := 760.0
const GUN_BULLET_R := 10.0
const GUN_BULLET_LIFE := 1.6
const GUN_BULLET_DMG := 2.0
const GUN_MUZZLE_FWD := 60.0
const MSL_CD_MIN := 9.0
const MSL_CD_SPAN := 6.0         # rand(9, 15)
const MSL_RANGE_MIN := 250.0
const MSL_RANGE_MAX := 600.0
const MSL_AIM_MIN := 0.5
const MSL_INIT_SPEED := 300.0
const MSL_AI_TURN := 2.6
const MSL_AI_SPD := 400.0
const MSL_AI_LIFE := 4.5         # 上游从未递减（死字段）
const MSL_AI_BOOST := 0.3

# ---- 机动表（MNV_INFO 7166 逐字）----
const MNV_INFO := {
	"break": {"dur": [1.5, 2.5], "cd": [4.0, 8.0]},
	"split_s": {"dur": [3.0, 4.5], "cd": [5.0, 9.0]},
	"immelmann": {"dur": [3.0, 4.5], "cd": [5.0, 9.0]},
	"tail_slide": {"dur": [3.2, 4.2], "cd": [6.0, 10.0]},
	"whifferdill": {"dur": [2.6, 3.6], "cd": [6.0, 10.0]},
	"sep_s": {"dur": [2.6, 3.6], "cd": [6.0, 10.0]},
	"barrel_roll": {"dur": [2.0, 3.0], "cd": [4.0, 8.0]},
	"scissors": {"dur": [2.6, 4.0], "cd": [5.0, 9.0]},
	"high_yoyo": {"dur": [2.0, 3.0], "cd": [4.0, 8.0]},
	"low_yoyo": {"dur": [2.0, 3.0], "cd": [4.0, 8.0]},
	"lag_roll": {"dur": [1.6, 2.6], "cd": [4.0, 8.0]},
	"hook_turn": {"dur": [1.6, 2.6], "cd": [4.0, 8.0]},
	"snake": {"dur": [2.2, 3.6], "cd": [4.0, 8.0]},
}

# ---------------------------------------------------------------------------
# 基础助手
# ---------------------------------------------------------------------------

static func _v3(v: Variant) -> Vector3:
	if v is Dictionary:
		var d: Dictionary = v
		return Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)))
	if v is Vector3:
		return v
	return Vector3.ZERO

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

static func _js_or_f(v: Variant, fallback: float) -> float:
	if v == null:
		return fallback
	var f := float(v)
	if f == 0.0 or is_nan(f):
		return fallback
	return f

# three Quaternion.rotateTowards 等价（slerp 因子按角距离钳制）
static func _rotate_towards(q: Quaternion, to: Quaternion, step: float) -> Quaternion:
	var ang := q.angle_to(to)
	if ang == 0.0:
		return q
	var f := clampf(step / ang, 0.0, 1.0)
	return q.slerp(to, f)

# three Quaternion.setFromUnitVectors 逐字移植
static func _quat_from_unit_vectors(from: Vector3, to: Vector3) -> Quaternion:
	var vf := from.normalized()
	var vt := to.normalized()
	var r := vf.dot(vt) + 1.0
	if r < 1e-6:
		# vFrom ≈ −vTo：任取垂直轴（three 的分支选择原样）
		if absf(vf.x) > absf(vf.z):
			return Quaternion(-vf.y, vf.x, 0.0, 0.0).normalized()
		return Quaternion(0.0, -vf.z, vf.y, 0.0).normalized()
	var c := vf.cross(vt)
	return Quaternion(c.x, c.y, c.z, r).normalized()

# three Matrix4.lookAt + setFromRotationMatrix 等价。
# flip=true（noseZ<0）：lookAt(eye=from, target=to) → 局部 −Z 朝 to；
# flip=false（noseZ>0）：lookAt(eye=to, target=from) → 局部 +Z 朝 to。
static func _quat_looking_at(from: Vector3, to: Vector3, up: Vector3, flip: bool) -> Quaternion:
	var eye := from if flip else to
	var tgt := to if flip else from
	var z := eye - tgt
	if z.length_squared() == 0.0:
		z = Vector3(0.0, 0.0, 1.0)
	z = z.normalized()
	var x := up.cross(z)
	if x.length_squared() == 0.0:
		if absf(up.z) == 1.0:
			z.x += 0.0001
		else:
			z.z += 0.0001
		z = z.normalized()
		x = up.cross(z)
	x = x.normalized()
	var y := z.cross(x)
	return Quaternion(Basis(x, y, z))

# turnToward（7070）——上游零调用（死代码），按规格移植：
# 方向 h 向 (dx,dy,dz) 以 maxAng 弧度限速旋转；NaN/零长输入原样返回。
static func turn_toward(h: Vector3, dx: float, dy: float, dz: float, max_ang: float) -> Vector3:
	if not (is_finite(dx) and is_finite(dy) and is_finite(dz)):
		return h
	var l := sqrt(dx * dx + dy * dy + dz * dz)
	if l < 1e-6:
		return h
	dx /= l
	dy /= l
	dz /= l
	var dot := clampf(h.x * dx + h.y * dy + h.z * dz, -1.0, 1.0)
	var ang := acos(dot)
	if ang < 1e-4:
		return h
	var t := minf(1.0, max_ang / ang)
	var nx := h.x + (dx - h.x) * t
	var ny := h.y + (dy - h.y) * t
	var nz := h.z + (dz - h.z) * t
	var nl := sqrt(nx * nx + ny * ny + nz * nz)
	if nl == 0.0:
		nl = 1.0
	return Vector3(nx / nl, ny / nl, nz / nl)

# aiPickFoe（7085）：最近存活非 dying 非 special 目标
static func ai_pick_foe(e: Dictionary, foe_list: Array) -> Variant:
	var best: Variant = null
	var bd := 1e18
	var ex := float(e.get("x", 0.0))
	var ey := float(e.get("y", 0.0))
	var ez := float(e.get("z", 0.0))
	for f in foe_list:
		var fd: Dictionary = f
		if not bool(fd.get("alive", false)) or float(fd.get("dying", 0.0)) > 0.0 \
				or bool(fd.get("special", false)):
			continue
		var dd := pow(float(fd.get("x", 0.0)) - ex, 2.0) + pow(float(fd.get("y", 0.0)) - ey, 2.0) \
				+ pow(float(fd.get("z", 0.0)) - ez, 2.0)
		if dd < bd:
			bd = dd
			best = fd
	return best

# aiPatrolPoint（7093）：玩家周围 400~1100 随机点；高度带按 e.high 分支
static func ai_patrol_point(st: Dictionary, e: Dictionary) -> Dictionary:
	var player: Dictionary = st.get("player", {})
	var a := _rng(st) * TAU
	var r := _rand_range(st, 400.0, 1100.0)
	var py: float
	if bool(e.get("high", false)):
		py = clampf(float(player.get("y", 0.0)) + _rand_range(st, -300.0, 300.0), 9600.0, 11000.0)
	else:
		var gh := 0.0
		var thc: Variant = st.get("terrain_h", null)
		if thc is Callable:
			gh = float((thc as Callable).call(float(e.get("x", 0.0)), float(e.get("z", 0.0))))
		py = maxf(gh + 120.0, float(player.get("y", 0.0)) + _rand_range(st, -260.0, 300.0))
	return {"x": float(player.get("x", 0.0)) + cos(a) * r, "y": py, "z": float(player.get("z", 0.0)) + sin(a) * r}

# aiSetState（7160）：异状态才重置 stateT
static func ai_set_state(e: Dictionary, new_state: String) -> void:
	if String(e.get("state", "")) == new_state:
		return
	e["state"] = new_state
	e["stateT"] = 0.0

# ---------------------------------------------------------------------------
# aiAim（7116）：lookAt 四元数 + 限速 rotateTowards + bank-to-turn
# ---------------------------------------------------------------------------

static func ai_aim(st: Dictionary, e: Dictionary, tx: float, ty: float, tz: float, dt: float, rate: float = -1.0) -> void:
	var nose_z := int(_js_or_f(e.get("noseZ", null), 1.0))
	if nose_z == 0:
		nose_z = 1
	var rt := rate
	if rt <= 0.0:
		rt = AI_TURN_Q                      # JS `if (!rate)` —— 0/缺省均走默认（部分调用只传 5 参）
	var ex := float(e.get("x", 0.0))
	var ey := float(e.get("y", 0.0))
	var ez := float(e.get("z", 0.0))
	var dx := tx - ex
	var dy := ty - ey
	var dz := tz - ez
	var dl := sqrt(dx * dx + dy * dy + dz * dz)
	if not is_finite(dl) or dl < 1e-3:
		return
	dx /= dl
	dy /= dl
	dz /= dl
	# 高度边界预测：地形避让 +320 下限 / 20000 上限，越界 dy 微修正 ±0.14
	var g_ya := 0.0
	var thc: Variant = st.get("terrain_h", null)
	if thc is Callable:
		g_ya = float((thc as Callable).call(ex, ez))
	var m_lo := g_ya + Y_TERRAIN_CLEAR
	var m_hi := Y_MAX
	if ey < m_lo and dy < 0.0:
		dy = 0.14
	if ey > m_hi and dy > 0.0:
		dy = -0.14
	# 地形预测：瞄准点在山体以下 → 抬到山脊上方（提前爬升越岭）
	if not bool(e.get("high", false)):
		var g_ahead := 70.0
		if thc is Callable:
			g_ahead = float((thc as Callable).call(tx, tz)) + 70.0
		var ty2 := ey + dy * dl
		if ty2 < g_ahead:
			dy = (g_ahead - ey) / dl
			if dy < 0.10:
				dy = 0.10
	var up_w := Vector3(0.0, 1.0, 0.0)
	var q_t := _quat_looking_at(Vector3(ex, ey, ez), Vector3(ex + dx, ey + dy, ez + dz), up_w, nose_z < 0)
	var q_in: Quaternion = e.get("q", Quaternion.IDENTITY)
	if not is_finite(q_in.x + q_in.y + q_in.z + q_in.w + q_t.x + q_t.y + q_t.z + q_t.w):
		return
	# 角速度按 v/r 匹配（22°~35°/s 钳制；rate 仅作 0.7~1.35 相对调校；急转硬顶 0.87）
	var spd_v := _js_or_f(e.get("spd", null), 300.0)
	var tr_v := _js_or_f(e.get("turnR", null), AI_TURN_R)
	var w := clampf(spd_v / tr_v, AI_W_MIN, AI_W_MAX) * clampf(rt / AI_TURN_Q, 0.7, 1.35)
	if w > 0.87:
		w = 0.87
	var q := _rotate_towards(q_in, q_t, w * dt).normalized()
	# 转弯压坡（bank-to-turn）：绕机头轴滚转 ±55° 限幅，不改变前进方向
	var f2: Vector3 = q * Vector3(0.0, 0.0, float(nose_z))
	var right: Vector3 = q * Vector3(1.0, 0.0, 0.0)
	# JS `%` on floats = fmod（+3π 保证正被除数，语义一致）
	var y_err: float = fmod(atan2(dx, dz) - atan2(f2.x, f2.z) + PI * 3.0, PI * 2.0) - PI
	var want_bank := clampf(-y_err * 1.6, -0.96, 0.96)
	var roll_cmd := clampf(asin(clampf(right.y, -1.0, 1.0)) - want_bank, -1.0, 1.0) * minf(1.0, 3.0 * dt)
	var roll_q := Quaternion(f2.normalized(), roll_cmd)
	q = (roll_q * q).normalized()          # three premultiply = 世界系滚转
	e["q"] = q
	e["bank"] = asin(clampf(right.y, -1.0, 1.0))

# ---------------------------------------------------------------------------
# 机动：aiStartManeuver（7183）/ aiChooseManeuver（7210）
# ---------------------------------------------------------------------------

static func ai_start_maneuver(st: Dictionary, e: Dictionary, kind: String, target: Variant) -> void:
	if not MNV_INFO.has(kind):
		kind = "break"
	var g_ye := 0.0
	var thc: Variant = st.get("terrain_h", null)
	if thc is Callable:
		g_ye = float((thc as Callable).call(float(e.get("x", 0.0)), float(e.get("z", 0.0))))
	var e_y := float(e.get("y", 0.0))
	# 高度门槛互换规则（逐字）
	if kind == "immelmann" and e_y + 900.0 > 4800.0:
		kind = "split_s"
	if kind == "split_s" and (e_y < 1500.0 or e_y - g_ye < 900.0):
		kind = "immelmann"
	if (kind == "tail_slide" or kind == "whifferdill") and (e_y < 2000.0 or e_y - g_ye < 1200.0):
		kind = "barrel_roll" if _rng(st) < 0.5 else "break"
	if e_y > 4400.0 and (kind == "immelmann" or kind == "tail_slide" or kind == "whifferdill"):
		kind = "break"
	if e_y < 750.0 and (kind == "split_s" or kind == "tail_slide"):
		kind = "immelmann"
	e["mnv"] = kind
	e["mnvT"] = 0.0
	var info: Dictionary = MNV_INFO[kind]
	var dur: Array = info["dur"]
	var cd: Array = info["cd"]
	e["mnvDur"] = _rand_range(st, float(dur[0]), float(dur[1]))
	e["mnvCd"] = _rand_range(st, float(cd[0]), float(cd[1]))
	e["mnvFwd"] = (e.get("heading", {"x": 0.0, "y": 0.0, "z": 1.0}) as Dictionary).duplicate()
	var q_e: Quaternion = e.get("q", Quaternion.IDENTITY)
	e["mnvAxis"] = {"x": (q_e * Vector3(1.0, 0.0, 0.0)).x, "y": (q_e * Vector3(1.0, 0.0, 0.0)).y,
			"z": (q_e * Vector3(1.0, 0.0, 0.0)).z}
	e["mnvDir"] = -1.0 if (kind in ["break", "scissors", "barrel_roll", "sep_s"] and _rng(st) < 0.5) else 1.0
	e["mnvTgt"] = target
	ai_set_state(e, "maneuver")
	var cnt: Dictionary = st.get("ai_mnv_count", {})
	cnt[kind] = int(cnt.get(kind, 0)) + 1
	st["ai_mnv_count"] = cnt
	var dbg: Dictionary = st.get("ai_debug", {})
	if kind == "split_s":
		dbg["split_s"] = int(dbg.get("split_s", 0)) + 1
	elif kind == "immelmann":
		dbg["immelmann"] = int(dbg.get("immelmann", 0)) + 1
	elif kind == "break":
		dbg["break_n"] = int(dbg.get("break_n", 0)) + 1
	st["ai_debug"] = dbg

# aiChooseManeuver（7210）：按态势挑机动（冷却/概率/高度余量门）
static func ai_choose_maneuver(st: Dictionary, e: Dictionary, foe: Variant, d: float, dot_f: float, closing: bool) -> void:
	if float(e.get("mnvCd", 0.0)) > 0.0 or String(e.get("state", "")) == "maneuver" or foe == null:
		return
	var g_ye := 0.0
	var thc: Variant = st.get("terrain_h", null)
	if thc is Callable:
		g_ye = float((thc as Callable).call(float(e.get("x", 0.0)), float(e.get("z", 0.0))))
	var e_y := float(e.get("y", 0.0))
	var high_room := 4800.0 - e_y
	var low_room := e_y - maxf(g_ye + 150.0, 700.0)
	var r := _rng(st)
	if float(e.get("threatT", 0.0)) > 0.0:                     # 被咬尾/导弹威胁 → 防御优先
		if r < 0.30:
			ai_start_maneuver(st, e, "barrel_roll", foe)
		elif r < 0.52:
			ai_start_maneuver(st, e, "scissors", foe)
		elif r < 0.66 and low_room > 500.0:
			ai_start_maneuver(st, e, "split_s", foe)
		elif r < 0.80:
			ai_start_maneuver(st, e, "break", foe)
		elif r < 0.90 and high_room > 900.0:
			ai_start_maneuver(st, e, "tail_slide", foe)
		else:
			ai_start_maneuver(st, e, "snake", foe)
		return
	if closing and d > 420.0:                                  # 对头/高速冲越风险 → 角度争夺
		if r < 0.30 and high_room > 700.0:
			ai_start_maneuver(st, e, "high_yoyo", foe)
		elif r < 0.52:
			ai_start_maneuver(st, e, "barrel_roll", foe)
		elif r < 0.68 and high_room > 1200.0:
			ai_start_maneuver(st, e, "whifferdill", foe)
		elif r < 0.82 and high_room > 1500.0:
			ai_start_maneuver(st, e, "tail_slide", foe)
		else:
			ai_start_maneuver(st, e, "break", foe)
		return
	if d < 380.0:                                              # 近距 → 能量/角度争夺
		if r < 0.24 and low_room > 400.0:
			ai_start_maneuver(st, e, "low_yoyo", foe)
		elif r < 0.42:
			ai_start_maneuver(st, e, "hook_turn", foe)
		elif r < 0.58:
			ai_start_maneuver(st, e, "lag_roll", foe)
		elif r < 0.74:
			ai_start_maneuver(st, e, "snake", foe)
		elif r < 0.86:
			ai_start_maneuver(st, e, "scissors", foe)
		else:
			ai_start_maneuver(st, e, "break", foe)
		return
	if r < 0.35:
		ai_start_maneuver(st, e, "snake", foe)
	elif r < 0.55 and high_room > 800.0:
		ai_start_maneuver(st, e, "high_yoyo", foe)
	elif r < 0.70:
		ai_start_maneuver(st, e, "break", foe)
	elif r < 0.85 and low_room > 600.0:
		ai_start_maneuver(st, e, "split_s", foe)
	else:
		ai_start_maneuver(st, e, "barrel_roll", foe)

# ---------------------------------------------------------------------------
# 机动执行脚本（maneuver 分支 7668-7760 逐段）
# ---------------------------------------------------------------------------

static func _exec_maneuver(st: Dictionary, e: Dictionary, dt: float, prg: float, foe: Variant) -> void:
	var tgt: Variant = e.get("mnvTgt", null)
	if tgt != null and not bool((tgt as Dictionary).get("alive", false)):
		tgt = foe
	var kind := String(e.get("mnv", "break"))
	var mnv_dir := float(e.get("mnvDir", 1.0))
	var fwd := _v3(e.get("heading", {"x": 0.0, "y": 0.0, "z": 1.0}))
	var e_x := float(e.get("x", 0.0))
	var e_y := float(e.get("y", 0.0))
	var e_z := float(e.get("z", 0.0))
	var mnv_fwd := _v3(e.get("mnvFwd", {"x": 0.0, "y": 0.0, "z": 1.0}))
	var mnv_axis := _v3(e.get("mnvAxis", {"x": 1.0, "y": 0.0, "z": 0.0}))
	if kind == "break":
		# 急转：大坡度盘旋，方向交替；瞄准点 1200（半径 ×2）
		var hdir := Vector3(fwd.x, 0.0, fwd.z)
		if hdir.length_squared() > 0.0:
			hdir = hdir.normalized()
		var t3 := hdir.rotated(Vector3(0.0, 1.0, 0.0), mnv_dir * 2.0)
		ai_aim(st, e, e_x + t3.x * 1200.0, e_y + 20.0, e_z + t3.z * 1200.0, dt, AI_TURN_Q * 1.25)
		e["bank"] = mnv_dir * 1.2
		e["spd"] = maxf(240.0, float(e.get("spd", 300.0)) - 25.0 * dt)
	elif kind == "split_s" or kind == "immelmann":
		# 半筋斗：起始机头向量绕右轴旋转 π（破S 先下、殷麦曼先上）
		var ang := PI * (prg * prg * (3.0 - 2.0 * prg))
		var sgn := -1.0 if kind == "split_s" else 1.0
		var v1 := mnv_fwd.rotated(mnv_axis, sgn * ang)
		if e_y < 760.0 and v1.y < 0.0:
			v1.y = 0.35                           # 近底边禁止继续下压
		if e_y > 4400.0 and v1.y > 0.0:
			v1.y = -0.35                          # 近顶边禁止继续上拉
		ai_aim(st, e, e_x + v1.x * 600.0, e_y + v1.y * 600.0, e_z + v1.z * 600.0, dt, AI_TURN_EVADE)
		if kind == "split_s" and e_y < 700.0:
			e["mnvT"] = maxf(float(e.get("mnvT", 0.0)), float(e.get("mnvDur", 3.0)) * 0.80)
		if kind == "immelmann" and e_y > 4350.0:
			e["mnvT"] = maxf(float(e.get("mnvT", 0.0)), float(e.get("mnvDur", 3.0)) * 0.80)
		e["bank"] = sgn * 0.4
	elif kind == "tail_slide":
		# 尾冲：拉起→速度骤降顶点悬停→后下方俯冲改出（不真失速）
		var hd := Vector3(mnv_fwd.x, 0.0, mnv_fwd.z)
		if hd.length_squared() > 0.0:
			hd = hd.normalized()
		if prg < 0.38:
			ai_aim(st, e, e_x + hd.x * 400.0, e_y + 320.0, e_z + hd.z * 400.0, dt, AI_TURN_EVADE)
			e["spd"] = maxf(150.0, float(e.get("spd", 300.0)) - 260.0 * dt)
			e["bank"] = 0.0
		elif prg < 0.62:
			ai_aim(st, e, e_x + hd.x * 300.0, e_y + 90.0, e_z + hd.z * 300.0, dt, AI_TURN_Q)
			e["spd"] = maxf(110.0, float(e.get("spd", 300.0)) - 150.0 * dt)
		else:
			var t4 := hd.rotated(Vector3(0.0, 1.0, 0.0), mnv_dir * 0.7)
			ai_aim(st, e, e_x + t4.x * 500.0, e_y - 300.0, e_z + t4.z * 500.0, dt, AI_TURN_EVADE)
			e["spd"] = minf(430.0, float(e.get("spd", 300.0)) + 260.0 * dt)
		if e_y < 900.0:
			e["mnvT"] = maxf(float(e.get("mnvT", 0.0)), float(e.get("mnvDur", 3.0)) * 0.62)
	elif kind == "whifferdill":
		# 爬升+滚转+顶部急转反转航向（失速边缘，脚本化）
		var hd2 := Vector3(mnv_fwd.x, 0.0, mnv_fwd.z)
		if hd2.length_squared() > 0.0:
			hd2 = hd2.normalized()
		if prg < 0.45:
			var t5 := hd2.rotated(Vector3(0.0, 1.0, 0.0), mnv_dir * 1.2)
			ai_aim(st, e, e_x + t5.x * 500.0, e_y + 340.0, e_z + t5.z * 500.0, dt, AI_TURN_Q * 1.1)
			e["spd"] = maxf(160.0, float(e.get("spd", 300.0)) - 200.0 * dt)
			e["bank"] = mnv_dir * 1.5
		else:
			var t6 := hd2.rotated(Vector3(0.0, 1.0, 0.0), mnv_dir * 2.6)
			ai_aim(st, e, e_x + t6.x * 500.0, e_y - 120.0, e_z + t6.z * 500.0, dt, AI_TURN_EVADE)
			e["spd"] = minf(430.0, float(e.get("spd", 300.0)) + 240.0 * dt)
			e["bank"] = mnv_dir * 0.6
		if e_y < 1100.0:
			e["mnvT"] = maxf(float(e.get("mnvT", 0.0)), float(e.get("mnvDur", 3.0)) * 0.45)
	elif kind == "sep_s":
		# 分离S：反侧向大坡度脱离（编队分兵）
		var hdir2 := Vector3(fwd.x, 0.0, fwd.z)
		if hdir2.length_squared() > 0.0:
			hdir2 = hdir2.normalized()
		var t7 := hdir2.rotated(Vector3(0.0, 1.0, 0.0), mnv_dir * 1.45)
		ai_aim(st, e, e_x + t7.x * 1100.0, e_y + 30.0, e_z + t7.z * 1100.0, dt, AI_TURN_Q * 1.3)
		e["bank"] = mnv_dir * 1.4
		e["spd"] = minf(440.0, float(e.get("spd", 300.0)) + 160.0 * dt)
	elif kind == "barrel_roll":
		# 桶滚：绕速度轴螺旋滚转，缓慢降速
		var ba := prg * TAU * mnv_dir
		var fw3 := fwd
		if fw3.length_squared() > 0.0:
			fw3 = fw3.normalized()
		var rt3 := fw3.cross(Vector3(0.0, 1.0, 0.0))
		if rt3.length_squared() > 0.0:
			rt3 = rt3.normalized()
		var cb := cos(ba) * 160.0
		ai_aim(st, e, e_x + fw3.x * 500.0 + rt3.x * cb, e_y + 40.0 + sin(ba) * 160.0,
				e_z + fw3.z * 500.0 + rt3.z * cb, dt, AI_TURN_Q * 1.15)
		e["spd"] = maxf(230.0, float(e.get("spd", 300.0)) - 30.0 * dt)
	elif kind == "scissors":
		# 剪刀：水平连续反向转弯（0.7s 换向）+ 交替滚转降速
		var sdir := mnv_dir if int(floor(float(e.get("mnvT", 0.0)) / 0.7)) % 2 == 0 else -mnv_dir
		var hdir3 := Vector3(fwd.x, 0.0, fwd.z)
		if hdir3.length_squared() > 0.0:
			hdir3 = hdir3.normalized()
		var t8 := hdir3.rotated(Vector3(0.0, 1.0, 0.0), sdir * 1.7)
		ai_aim(st, e, e_x + t8.x * 700.0, e_y + 10.0, e_z + t8.z * 700.0, dt, AI_TURN_Q * 1.35)
		e["bank"] = sdir * 1.3
		e["spd"] = maxf(200.0, float(e.get("spd", 300.0)) - 55.0 * dt)
	elif kind == "high_yoyo":
		# 高 Yo-Yo：爬升到目标平面上方减速
		if tgt != null:
			var td_: Dictionary = tgt
			ai_aim(st, e, float(td_.get("x", 0.0)), float(td_.get("y", 0.0)) + 190.0 + (1.0 - prg) * 130.0,
					float(td_.get("z", 0.0)), dt, AI_TURN_Q * 1.05)
		else:
			ai_aim(st, e, e_x + fwd.x * 600.0, e_y + 160.0, e_z + fwd.z * 600.0, dt, AI_TURN_Q)
		e["spd"] = maxf(240.0, float(e.get("spd", 300.0)) - 45.0 * dt)
		e["bank"] = mnv_dir * 0.8
	elif kind == "low_yoyo":
		# 低 Yo-Yo：俯冲到目标平面下方增速
		if tgt != null:
			var td2_: Dictionary = tgt
			ai_aim(st, e, float(td2_.get("x", 0.0)), float(td2_.get("y", 0.0)) - 170.0 - (1.0 - prg) * 90.0,
					float(td2_.get("z", 0.0)), dt, AI_TURN_Q * 1.05)
		else:
			ai_aim(st, e, e_x + fwd.x * 600.0, e_y - 140.0, e_z + fwd.z * 600.0, dt, AI_TURN_Q)
		e["spd"] = minf(440.0, float(e.get("spd", 300.0)) + 120.0 * dt)
		e["bank"] = mnv_dir * 0.8
	elif kind == "lag_roll":
		# 滞后滚转：瞄准目标尾后（提前量 1.3s）
		if tgt != null:
			var td3_: Dictionary = tgt
			var lx := float(td3_.get("x", 0.0)) - _js_or_f(td3_.get("vx", null), 0.0) * 1.3
			var ly := float(td3_.get("y", 0.0)) - _js_or_f(td3_.get("vy", null), 0.0) * 1.3
			var lz := float(td3_.get("z", 0.0)) - _js_or_f(td3_.get("vz", null), 0.0) * 1.3
			ai_aim(st, e, lx, ly + 60.0, lz, dt, AI_TURN_Q * 1.1)
		else:
			ai_aim(st, e, e_x + fwd.x * 600.0, e_y, e_z + fwd.z * 600.0, dt, AI_TURN_Q)
		e["bank"] = mnv_dir * 1.45
		e["spd"] = maxf(220.0, float(e.get("spd", 300.0)) - 40.0 * dt)
	elif kind == "hook_turn":
		# 鱼钩回转：极近距离 U 型急转急停
		var hdir4 := Vector3(fwd.x, 0.0, fwd.z)
		if hdir4.length_squared() > 0.0:
			hdir4 = hdir4.normalized()
		var t9 := hdir4.rotated(Vector3(0.0, 1.0, 0.0), mnv_dir * 2.4)
		ai_aim(st, e, e_x + t9.x * 520.0, e_y + 10.0, e_z + t9.z * 520.0, dt, AI_TURN_EVADE)
		e["bank"] = mnv_dir * 1.5
		e["spd"] = maxf(200.0, float(e.get("spd", 300.0)) - 70.0 * dt)
	elif kind == "snake":
		# 蛇形：连续 S 形压坡度（0.6s 换向）
		var sdir2 := 1.0 if int(floor(float(e.get("mnvT", 0.0)) / 0.6)) % 2 == 0 else -1.0
		var hdir5 := Vector3(fwd.x, 0.0, fwd.z)
		if hdir5.length_squared() > 0.0:
			hdir5 = hdir5.normalized()
		var t10 := hdir5.rotated(Vector3(0.0, 1.0, 0.0), sdir2 * 0.85)
		ai_aim(st, e, e_x + t10.x * 900.0, e_y + 20.0, e_z + t10.z * 900.0, dt, AI_TURN_Q)
		e["bank"] = sdir2 * 0.75
		e["spd"] = maxf(250.0, float(e.get("spd", 300.0)) - 12.0 * dt)
	else:
		# 兼容旧 break
		var hdir6 := Vector3(fwd.x, 0.0, fwd.z)
		if hdir6.length_squared() > 0.0:
			hdir6 = hdir6.normalized()
		var t11 := hdir6.rotated(Vector3(0.0, 1.0, 0.0), mnv_dir * 2.0)
		ai_aim(st, e, e_x + t11.x * 1200.0, e_y + 20.0, e_z + t11.z * 1200.0, dt, AI_TURN_Q * 1.25)
		e["bank"] = mnv_dir * 1.2
		e["spd"] = maxf(240.0, float(e.get("spd", 300.0)) - 25.0 * dt)

# ---------------------------------------------------------------------------
# aiDropFlares（7499）：AI 热诱弹载荷（池机制归集成方——intent 携带载荷）
# ---------------------------------------------------------------------------

static func ai_drop_flare_intents(st: Dictionary, e: Dictionary) -> Array:
	var n := 1 + int(floor(_rng(st) * 2.0))
	var intents: Array = []
	var ex := float(e.get("x", 0.0))
	var ey := float(e.get("y", 0.0))
	var ez := float(e.get("z", 0.0))
	var hd: Dictionary = e.get("heading", {"x": 0.0, "y": 0.0, "z": 1.0})
	for i in n:
		intents.append({"kind": "flare_ai", "spawn": {
			"x": ex - float(hd.get("x", 0.0)) * 22.0,
			"y": ey + 4.0,
			"z": ez - float(hd.get("z", 0.0)) * 22.0,
			"vx": _js_or_f(e.get("vx", null), 0.0) * 0.85 + _rand_range(st, -14.0, 14.0),
			"vy": _js_or_f(e.get("vy", null), 0.0) * 0.85 - _rand_range(st, 6.0, 16.0),
			"vz": _js_or_f(e.get("vz", null), 0.0) * 0.85 + _rand_range(st, -14.0, 14.0),
			"own": "ai",
		}})
	return intents

# ---------------------------------------------------------------------------
# aiUpdate 主体（7522-7960）→ fire_intents
# ---------------------------------------------------------------------------

static func ai_update(e: Dictionary, dt: float, st: Dictionary, is_jam: bool) -> Array:
	var fire_intents: Array = []
	# ---- 位置跳变监测基点 + 回绕计数 ----
	var jx0 := float(e.get("x", 0.0))
	var jy0 := float(e.get("y", 0.0))
	var jz0 := float(e.get("z", 0.0))
	var wrap0 := int(st.get("wrap_count", 0))
	var dbg: Dictionary = st.get("ai_debug", {})
	st["ai_debug"] = dbg
	# ---- 初始化（每架一次）----
	if not e.has("q") or (e.get("q", null) == null):
		var hd0 := _v3(e.get("heading", {"x": 0.0, "y": 0.0, "z": 1.0}))
		var nz0 := int(_js_or_f(e.get("noseZ", null), 1.0))
		if nz0 == 0:
			nz0 = 1
		e["q"] = _quat_from_unit_vectors(Vector3(0.0, 0.0, float(nz0)), hd0.normalized())
		e["bank"] = 0.0
	var q_in_bad := false
	var q_e: Quaternion = e.get("q", Quaternion.IDENTITY)
	q_in_bad = not is_finite(q_e.x + q_e.y + q_e.z + q_e.w)
	if not e.has("fireT") or e.get("fireT", null) == null:
		e["fireT"] = _rand_range(st, 0.5, 1.5)
	if not e.has("mnvCd") or e.get("mnvCd", null) == null:
		e["mnvCd"] = 0.0
	if not e.has("mslT") or e.get("mslT", null) == null:
		e["mslT"] = _rand_range(st, 6.0, 12.0)
	if float(e.get("flash", 0.0)) > 0.0:
		e["flash"] = float(e.get("flash", 0.0)) - dt
	var player: Dictionary = st.get("player", {})
	var foe_list: Array = st.get("foe_list", [])
	var missiles: Array = st.get("missiles", [])

	# ---- 和平实体：只飞航线，不索敌不攻击不规避 ----
	if bool(e.get("peaceful", false)):
		e["stateT"] = float(e.get("stateT", 0.0)) + dt
		if String(e.get("state", "")) != "ingress":
			e["state"] = "ingress"
			e["stateT"] = 0.0
		var ing0: Dictionary = e.get("ing", null) if e.get("ing", null) != null else {
				"x": float(e.get("x", 0.0)), "y": float(e.get("y", 0.0)), "z": float(e.get("z", 0.0))}
		ing0["x"] = float(ing0.get("x", 0.0)) + (float(player.get("x", 0.0)) - float(ing0.get("x", 0.0))) * minf(1.0, 0.8 * dt)
		ing0["z"] = float(ing0.get("z", 0.0)) + (float(player.get("z", 0.0)) - float(ing0.get("z", 0.0))) * minf(1.0, 0.8 * dt)
		ing0["y"] = float(ing0.get("y", 0.0)) + (float(player.get("y", 0.0)) - float(ing0.get("y", 0.0))) * minf(1.0, 0.5 * dt)
		e["ing"] = ing0
		var pgx := float(ing0.get("x", 0.0)) - float(e.get("x", 0.0))
		var pgy := float(ing0.get("y", 0.0)) - float(e.get("y", 0.0))
		var pgz := float(ing0.get("z", 0.0)) - float(e.get("z", 0.0))
		var near := pgx * pgx + pgy * pgy + pgz * pgz < 2000.0 * 2000.0 or float(e.get("stateT", 0.0)) > 13.0
		e["egressT"] = float(e.get("egressT", 0.0)) + dt if near else 0.0
		if float(e.get("egressT", 0.0)) > 2.2:
			var pax := float(e.get("x", 0.0)) - float(player.get("x", 0.0))
			var paz := float(e.get("z", 0.0)) - float(player.get("z", 0.0))
			var pal := sqrt(pax * pax + paz * paz)
			if pal == 0.0:
				pal = 1.0
			ai_aim(st, e, float(e.get("x", 0.0)) + pax / pal * 1200.0, float(e.get("y", 0.0)) + 120.0,
					float(e.get("z", 0.0)) + paz / pal * 1200.0, dt, AI_TURN_Q)
			e["spd"] = minf(430.0, float(e.get("spd", 300.0)) + 200.0 * dt)
		else:
			ai_aim(st, e, float(ing0.get("x", 0.0)), float(ing0.get("y", 0.0)), float(ing0.get("z", 0.0)), dt, AI_TURN_Q)
			e["spd"] = float(e.get("spd", 300.0)) + (AI_SPD - float(e.get("spd", 300.0))) * minf(1.0, dt)
		var nz_p := int(_js_or_f(e.get("noseZ", null), 1.0))
		if nz_p == 0:
			nz_p = 1
		var fw_p: Vector3 = e.get("q", Quaternion.IDENTITY) * Vector3(0.0, 0.0, float(nz_p))
		e["heading"] = {"x": fw_p.x, "y": fw_p.y, "z": fw_p.z}
		e["vx"] = fw_p.x * float(e.get("spd", 300.0))
		e["vy"] = fw_p.y * float(e.get("spd", 300.0))
		e["vz"] = fw_p.z * float(e.get("spd", 300.0))
		e["x"] = float(e.get("x", 0.0)) + float(e.get("vx", 0.0)) * dt
		e["y"] = float(e.get("y", 0.0)) + float(e.get("vy", 0.0)) * dt
		e["z"] = float(e.get("z", 0.0)) + float(e.get("vz", 0.0)) * dt
		var g_floor := 8.0
		var thc_p: Variant = st.get("terrain_h", null)
		if thc_p is Callable:
			g_floor = float((thc_p as Callable).call(float(e.get("x", 0.0)), float(e.get("z", 0.0)))) + 8.0
		if float(e.get("y", 0.0)) < g_floor:
			e["y"] = g_floor
		return fire_intents

	# ---- 转弯半径按状态 ----
	var state_str := String(e.get("state", "patrol"))
	var mnv_str := String(e.get("mnv", ""))
	e["turnR"] = AI_TURN_R_HARD if (state_str == "evade" or (state_str == "maneuver" and mnv_str == "break")) else AI_TURN_R
	e["stateT"] = float(e.get("stateT", 0.0)) + dt
	if float(e.get("mnvCd", 0.0)) > 0.0:
		e["mnvCd"] = float(e.get("mnvCd", 0.0)) - dt

	# ---- 目标失效 ----
	var tgt: Variant = e.get("tgt", null)
	if tgt != null:
		var td0: Dictionary = tgt
		if not bool(td0.get("alive", false)) or float(td0.get("dying", 0.0)) > 0.0:
			e["tgt"] = null
			tgt = null
			if String(e.get("state", "")) != "ingress" and String(e.get("state", "")) != "maneuver":
				ai_set_state(e, "patrol")
	var foe: Variant = tgt
	var dx := 0.0
	var dy := 0.0
	var dz := 0.0
	var d := 1e9
	var dot_f := 0.0
	if foe != null:
		var fd0: Dictionary = foe
		dx = float(fd0.get("x", 0.0)) - float(e.get("x", 0.0))
		dy = float(fd0.get("y", 0.0)) - float(e.get("y", 0.0))
		dz = float(fd0.get("z", 0.0)) - float(e.get("z", 0.0))
		d = sqrt(dx * dx + dy * dy + dz * dz)
		if d == 0.0:
			d = 1.0
		var hd_f: Dictionary = e.get("heading", {"x": 0.0, "y": 0.0, "z": 1.0})
		dot_f = (float(hd_f.get("x", 0.0)) * dx + float(hd_f.get("y", 0.0)) * dy + float(hd_f.get("z", 0.0)) * dz) / d

	# ---- 威胁标记（被咬尾）----
	e["threatT"] = maxf(0.0, float(e.get("threatT", 0.0)) - dt)
	if foe != null and d < THREAT_TAIL_D and dot_f < THREAT_TAIL_DOT:
		e["threatT"] = 1.2

	# ---- 导弹威胁 → EVADE（带状态驻留）----
	if String(e.get("state", "")) != "maneuver" and String(e.get("state", "")) != "evade" \
			and String(e.get("state", "")) != "ingress" and String(e.get("state", "")) != "egress" \
			and float(e.get("stateT", 0.0)) > MISSILE_THREAT_STATE_T:
		for mm in missiles:
			var md: Dictionary = mm
			if not bool(md.get("alive", true)):
				continue
			if md.get("target", null) != e:
				continue
			var mdx := float(md.get("x", 0.0)) - float(e.get("x", 0.0))
			var mdy := float(md.get("y", 0.0)) - float(e.get("y", 0.0))
			var mdz := float(md.get("z", 0.0)) - float(e.get("z", 0.0))
			if mdx * mdx + mdy * mdy + mdz * mdz < MISSILE_THREAT_R2:
				e["threatT"] = 2.5
				if _rng(st) < 0.35:                       # 35% 受控机动代替急转
					ai_choose_maneuver(st, e, foe, d, dot_f, false)
				else:
					e["mnv"] = "break"
					e["mnvDir"] = -1.0 if _rng(st) < 0.5 else 1.0
					e["mnvDur"] = _rand_range(st, 1.2, 2.0)
					e["mnvT"] = 0.0
					e["mnvFwd"] = (e.get("heading", {"x": 0.0, "y": 0.0, "z": 1.0}) as Dictionary).duplicate()
					e["mnvTgt"] = null
					ai_set_state(e, "evade")
				break

	# ---- 状态机 ----
	state_str = String(e.get("state", ""))
	if state_str == "ingress":
		var ing1: Dictionary = e.get("ing", null) if e.get("ing", null) != null else {
				"x": float(e.get("x", 0.0)), "y": float(e.get("y", 0.0)), "z": float(e.get("z", 0.0))}
		ing1["x"] = float(ing1.get("x", 0.0)) + (float(player.get("x", 0.0)) - float(ing1.get("x", 0.0))) * minf(1.0, 0.8 * dt)
		ing1["z"] = float(ing1.get("z", 0.0)) + (float(player.get("z", 0.0)) - float(ing1.get("z", 0.0))) * minf(1.0, 0.8 * dt)
		ing1["y"] = float(ing1.get("y", 0.0)) + (float(player.get("y", 0.0)) - float(ing1.get("y", 0.0))) * minf(1.0, 0.5 * dt)
		e["ing"] = ing1
		var gx := float(ing1.get("x", 0.0)) - float(e.get("x", 0.0))
		var gy := float(ing1.get("y", 0.0)) - float(e.get("y", 0.0))
		var gz := float(ing1.get("z", 0.0)) - float(e.get("z", 0.0))
		if gx * gx + gy * gy + gz * gz < 2000.0 * 2000.0 or float(e.get("stateT", 0.0)) > 20.0:
			ai_set_state(e, "patrol")
			e["ing"] = null
			e["pt"] = null
		else:
			ai_aim(st, e, float(ing1.get("x", 0.0)), float(ing1.get("y", 0.0)), float(ing1.get("z", 0.0)), dt, AI_TURN_Q)
	elif state_str == "egress":
		var ex_r := float(e.get("x", 0.0)) - float(player.get("x", 0.0))
		var ez_r := float(e.get("z", 0.0)) - float(player.get("z", 0.0))
		var er := Vector3(ex_r, 0.0, ez_r)
		if er.length_squared() < 1.0:
			er = Vector3(1.0, 0.0, 0.0)
		er = er.normalized()
		ai_aim(st, e, float(e.get("x", 0.0)) + er.x * 900.0, 760.0, float(e.get("z", 0.0)) + er.z * 900.0, dt, AI_TURN_Q * 0.85)
		if float(e.get("stateT", 0.0)) > EGRESS_T:
			var hr_e := sqrt(pow(float(e.get("x", 0.0)) - float(player.get("x", 0.0)), 2.0)
					+ pow(float(e.get("z", 0.0)) - float(player.get("z", 0.0)), 2.0))
			if hr_e > 4200.0:
				e["alive"] = false                    # 离玩家过远：回收（视觉清除归集成方）
			else:
				ai_set_state(e, "re_engage" if foe != null else "patrol")
	elif state_str == "patrol":
		var pt: Variant = e.get("pt", null)
		if pt == null:
			e["pt"] = ai_patrol_point(st, e)
		else:
			var ptd: Dictionary = pt
			var pd2 := pow(float(ptd.get("x", 0.0)) - float(e.get("x", 0.0)), 2.0) \
					+ pow(float(ptd.get("y", 0.0)) - float(e.get("y", 0.0)), 2.0) \
					+ pow(float(ptd.get("z", 0.0)) - float(e.get("z", 0.0)), 2.0)
			if pd2 < PATROL_PT_R2:
				e["pt"] = ai_patrol_point(st, e)
		var pt2: Dictionary = e.get("pt", {"x": 0.0, "y": 0.0, "z": 0.0})
		ai_aim(st, e, float(pt2.get("x", 0.0)), float(pt2.get("y", 0.0)), float(pt2.get("z", 0.0)), dt, AI_TURN_Q * 0.8)
		var nf: Variant = ai_pick_foe(e, foe_list)
		if nf != null:
			var nfd: Dictionary = nf
			var nfd2 := pow(float(nfd.get("x", 0.0)) - float(e.get("x", 0.0)), 2.0) \
					+ pow(float(nfd.get("y", 0.0)) - float(e.get("y", 0.0)), 2.0) \
					+ pow(float(nfd.get("z", 0.0)) - float(e.get("z", 0.0)), 2.0)
			if nfd2 < PATROL_FOE_R2:
				e["tgt"] = nf
				foe = nf
				ai_set_state(e, "intercept")
	elif state_str == "intercept":
		if foe == null:
			ai_set_state(e, "patrol")
		else:
			var fd1: Dictionary = foe
			var lead := d / INTERCEPT_LEAD_DIV
			ai_aim(st, e, float(fd1.get("x", 0.0)) + _js_or_f(fd1.get("vx", null), 0.0) * lead,
					float(fd1.get("y", 0.0)) + _js_or_f(fd1.get("vy", null), 0.0) * lead,
					float(fd1.get("z", 0.0)) + _js_or_f(fd1.get("vz", null), 0.0) * lead, dt)
			if d < 720.0 and d > 200.0 and dot_f > 0.55:
				ai_set_state(e, "head_on")               # 迎面接近才对头
			elif d < 700.0:
				ai_set_state(e, "dogfight")
			elif float(e.get("stateT", 0.0)) > 10.0:
				ai_set_state(e, "re_engage")
	elif state_str == "head_on":
		if foe == null:
			ai_set_state(e, "patrol")
		else:
			var fd2: Dictionary = foe
			ai_aim(st, e, float(fd2.get("x", 0.0)), float(fd2.get("y", 0.0)), float(fd2.get("z", 0.0)), dt, AI_TURN_Q * 1.1)
			if float(e.get("stateT", 0.0)) < 0.1:
				dbg["head_on"] = int(dbg.get("head_on", 0)) + 1
			if d < HEAD_ON_D_CLOSE:
				if float(e.get("mnvCd", 0.0)) <= 0.0 and _rng(st) < 0.3:
					ai_choose_maneuver(st, e, foe, d, dot_f, true)
			elif d > 260.0 and dot_f > 0.25 and float(e.get("mnvCd", 0.0)) <= 0.0 and _rng(st) < 0.35:
				ai_choose_maneuver(st, e, foe, d, dot_f, true)   # 对头通过：35% 机动
			elif float(e.get("stateT", 0.0)) > _rand_range(st, 2.0, 4.0):   # 每帧重掷（上游怪癖）
				ai_set_state(e, "dogfight")
	elif state_str == "maneuver":
		e["mnvT"] = float(e.get("mnvT", 0.0)) + dt
		var prg := clampf(float(e.get("mnvT", 0.0)) / maxf(float(e.get("mnvDur", 1.0)), 1e-6), 0.0, 1.0)
		_exec_maneuver(st, e, dt, prg, foe)
		if prg >= 1.0:
			ai_set_state(e, "re_engage" if foe != null else "patrol")
	elif state_str == "dogfight":
		if foe == null:
			ai_set_state(e, "patrol")
		else:
			var fd3: Dictionary = foe
			var lead2 := d / INTERCEPT_LEAD_DIV * DOGFIGHT_LEAD_MUL
			ai_aim(st, e, float(fd3.get("x", 0.0)) + _js_or_f(fd3.get("vx", null), 0.0) * lead2,
					float(fd3.get("y", 0.0)) + _js_or_f(fd3.get("vy", null), 0.0) * lead2,
					float(fd3.get("z", 0.0)) + _js_or_f(fd3.get("vz", null), 0.0) * lead2, dt)
			if float(e.get("mnvCd", 0.0)) <= 0.0 and float(e.get("stateT", 0.0)) > 1.5 and _rng(st) < 0.45:
				ai_choose_maneuver(st, e, foe, d, dot_f, false)
			elif d > 900.0:
				ai_set_state(e, "intercept")
			elif float(e.get("stateT", 0.0)) > 9.0:
				ai_set_state(e, "egress")               # 绕死圈 → 脱离重置
	elif state_str == "evade":
		e["flareCd"] = maxf(0.0, float(e.get("flareCd", 0.0)) - dt)
		if float(e.get("flareCd", 0.0)) <= 0.0:
			fire_intents.append_array(ai_drop_flare_intents(st, e))
			e["flareCd"] = _rand_range(st, 1.2, 2.4)
		e["mnvT"] = float(e.get("mnvT", 0.0)) + dt
		if float(e.get("mnvT", 0.0)) > float(e.get("mnvDur", 1.5)):
			ai_set_state(e, "re_engage" if foe != null else "patrol")
		else:
			var hd_e: Dictionary = e.get("heading", {"x": 0.0, "y": 0.0, "z": 1.0})
			var hdir7 := Vector3(float(hd_e.get("x", 0.0)), 0.0, float(hd_e.get("z", 0.0)))
			if hdir7.length_squared() > 0.0:
				hdir7 = hdir7.normalized()
			var t12 := hdir7.rotated(Vector3(0.0, 1.0, 0.0), float(e.get("mnvDir", 1.0)) * 2.2)
			var y_bias := -70.0 if float(e.get("y", 0.0)) > 950.0 else (70.0 if float(e.get("y", 0.0)) < 550.0 else 0.0)
			ai_aim(st, e, float(e.get("x", 0.0)) + t12.x * 1200.0, float(e.get("y", 0.0)) + y_bias,
					float(e.get("z", 0.0)) + t12.z * 1200.0, dt, AI_TURN_Q * 1.3)
			e["bank"] = float(e.get("mnvDir", 1.0)) * 1.25
			e["spd"] = maxf(240.0, float(e.get("spd", 300.0)) - 18.0 * dt)
	elif state_str == "re_engage":
		if foe == null:
			ai_set_state(e, "patrol")
		else:
			var fd4: Dictionary = foe
			ai_aim(st, e, float(fd4.get("x", 0.0)), float(fd4.get("y", 0.0)), float(fd4.get("z", 0.0)), dt, AI_TURN_Q * 0.95)
			if d < 2600.0 and dot_f < -0.2:
				ai_set_state(e, "head_on")
			elif d < 800.0:
				ai_set_state(e, "dogfight")
			elif float(e.get("stateT", 0.0)) > 6.0:
				ai_set_state(e, "intercept")           # 继续追击而不是逃离
	else:
		ai_set_state(e, "intercept" if foe != null else "patrol")

	# ---- 距玩家过远（>4200 水平）：转 ingress 从玩家前方重新进入 ----
	state_str = String(e.get("state", ""))
	if state_str != "ingress" and state_str != "maneuver" and state_str != "evade":
		var dxr := float(e.get("x", 0.0)) - float(player.get("x", 0.0))
		var dzr := float(e.get("z", 0.0)) - float(player.get("z", 0.0))
		if dxr * dxr + dzr * dzr > INGRESS_RECALL_R2:
			ai_set_state(e, "ingress")
			var pq: Quaternion = player.get("q", Quaternion.IDENTITY)
			var fw_r: Vector3 = pq * Vector3(0.0, 0.0, -1.0)
			var ir := _rand_range(st, 900.0, 1600.0)
			var ia := _rand_range(st, -0.9, 0.9)
			var isin := sin(ia)
			var icos := cos(ia)
			e["ing"] = {
				"x": float(player.get("x", 0.0)) + (fw_r.x * icos - fw_r.z * isin) * ir,
				"y": clampf(float(player.get("y", 0.0)) + _rand_range(st, -150.0, 250.0), 450.0, 12000.0),
				"z": float(player.get("z", 0.0)) + (fw_r.z * icos + fw_r.x * isin) * ir,
			}
			e["tgt"] = null

	# ---- 水平回中：上游 `if (false && ...)` 临时停用（排查 NaN）——1:1 保留 ----

	# ---- 前进 + 速度/高度脚本 ----
	var fast := state_str == "ingress" or state_str == "evade" or state_str == "maneuver" \
			or ((state_str == "intercept" or state_str == "re_engage") and d > 1400.0)
	var tgt_spd := AI_SPD_FAST if fast else AI_SPD
	var spd_prev := float(e.get("spd", AI_SPD))
	e["spd"] = float(e.get("spd", AI_SPD)) + (tgt_spd - float(e.get("spd", AI_SPD))) * minf(1.0, 1.2 * dt)
	var up_max := THRUST_AB * dt
	var dn_max := THRUST_DN * dt
	if float(e["spd"]) - spd_prev > up_max:
		e["spd"] = spd_prev + up_max
	elif spd_prev - float(e["spd"]) > dn_max:
		e["spd"] = spd_prev - dn_max
	var spd_clamped := clampf(float(e["spd"]), 240.0, 460.0 if fast else 340.0)
	if spd_clamped == 0.0 or is_nan(spd_clamped):
		spd_clamped = 300.0                           # JS `|| 300` falsy 语义
	e["spd"] = spd_clamped
	var nose_z := int(_js_or_f(e.get("noseZ", null), 1.0))
	if nose_z == 0:
		nose_z = 1
	# Godot 4.8 的 Quaternion xform 对非单位四元数打 ERROR 并返回有限回退值（mask NaN）；
	# three.js 则传播 NaN → 下方守卫触发。显式检查 q 有限性以恢复上游守卫行为。
	var q_pre_fw: Quaternion = e.get("q", Quaternion.IDENTITY)
	var fw: Vector3
	if not is_finite(q_pre_fw.x + q_pre_fw.y + q_pre_fw.z + q_pre_fw.w):
		fw = Vector3(NAN, NAN, NAN)
	else:
		fw = q_pre_fw * Vector3(0.0, 0.0, float(nose_z))
	if not is_finite(fw.x) or not is_finite(fw.y) or not is_finite(fw.z):
		dbg["nan"] = int(dbg.get("nan", 0)) + 1
		dbg["fw_bad"] = int(dbg.get("fw_bad", 0)) + 1
		dbg["fw_info"] = String(e.get("state", "")) + " inBad=" + str(q_in_bad)
		e["q"] = Quaternion.IDENTITY
		fw = Vector3(0.0, 0.0, float(nose_z))
	var last_f: Variant = e.get("_lastF", null)
	if last_f != null:
		var lfd: Dictionary = last_f
		var ang_step := acos(clampf(fw.x * float(lfd.get("x", 0.0)) + fw.y * float(lfd.get("y", 0.0))
				+ fw.z * float(lfd.get("z", 0.0)), -1.0, 1.0)) / maxf(dt, 1e-4)
		if is_finite(ang_step) and ang_step > float(dbg.get("max_ang", 0.0)):
			dbg["max_ang"] = ang_step
	else:
		e["_lastF"] = {"x": 0.0, "y": 0.0, "z": 0.0}
		last_f = e.get("_lastF", null)
	if last_f != null:
		(last_f as Dictionary)["x"] = fw.x
		(last_f as Dictionary)["y"] = fw.y
		(last_f as Dictionary)["z"] = fw.z
	e["heading"] = {"x": fw.x, "y": fw.y, "z": fw.z}
	e["vx"] = fw.x * float(e["spd"])
	e["vy"] = fw.y * float(e["spd"])
	e["vz"] = fw.z * float(e["spd"])
	e["x"] = float(e.get("x", 0.0)) + float(e["vx"]) * dt
	e["y"] = float(e.get("y", 0.0)) + float(e["vy"]) * dt
	e["z"] = float(e.get("z", 0.0)) + float(e["vz"]) * dt

	# ---- 高度软约束 + 撞地判坠毁 ----
	var maneuvering := String(e.get("state", "")) == "maneuver" or String(e.get("state", "")) == "evade"
	var g_yb := 0.0
	var thc_u: Variant = st.get("terrain_h", null)
	if thc_u is Callable:
		g_yb = float((thc_u as Callable).call(float(e.get("x", 0.0)), float(e.get("z", 0.0))))
	var y_min2 := maxf(g_yb + Y_TERRAIN_CLEAR, Y_MIN_FLOOR)
	var y_max2 := Y_MAX
	var over_y := maxf(y_min2 - float(e.get("y", 0.0)), float(e.get("y", 0.0)) - y_max2)
	var out_y := over_y > 25.0
	if out_y and not bool(e.get("_clamped", false)):
		dbg["y_bad"] = int(dbg.get("y_bad", 0)) + 1
		if maneuvering:
			dbg["mnv_bad"] = int(dbg.get("mnv_bad", 0)) + 1
	e["_clamped"] = out_y
	if float(e.get("y", 0.0)) < y_min2:
		e["y"] = float(e.get("y", 0.0)) + (y_min2 - float(e.get("y", 0.0))) * minf(1.0, 2.5 * dt)
		dbg["y_fix"] = int(dbg.get("y_fix", 0)) + 1
	elif float(e.get("y", 0.0)) > y_max2:
		e["y"] = float(e.get("y", 0.0)) - (float(e.get("y", 0.0)) - y_max2) * minf(1.0, 2.5 * dt)
		dbg["y_fix"] = int(dbg.get("y_fix", 0)) + 1
	if not bool(e.get("high", false)) and float(e.get("y", 0.0)) < g_yb + Y_CRASH_CLEAR:
		# 撞地坠毁：dying=0.8、alive 保持 true（视觉爆炸归集成方）
		e["dying"] = 0.8
		e["alive"] = true
		return fire_intents

	# ---- 最小间距：<120 自动分离（只横向/向上推，限速 45u/s）----
	if foe != null:
		var fd5: Dictionary = foe
		var sdx := float(e.get("x", 0.0)) - float(fd5.get("x", 0.0))
		var sdy := float(e.get("y", 0.0)) - float(fd5.get("y", 0.0))
		var sdz := float(e.get("z", 0.0)) - float(fd5.get("z", 0.0))
		var sd := sqrt(sdx * sdx + sdy * sdy + sdz * sdz)
		if sd == 0.0:
			sd = 1.0
		if sd < float(dbg.get("min_sep", 9999.0)):
			dbg["min_sep"] = sd
		if sd < MIN_SEP:
			var push := (MIN_SEP - sd) / sd * minf(1.0, MIN_SEP_PUSH_GAIN * dt)
			var mx := sdx * push
			var my := sdy * push if sdy > 0.0 else 0.0
			var mz := sdz * push
			var ml := sqrt(mx * mx + my * my + mz * mz)
			if ml == 0.0:
				ml = 1.0
			var mcap := MIN_SEP_CAP * dt
			if ml > mcap:
				mx *= mcap / ml
				my *= mcap / ml
				mz *= mcap / ml
			e["x"] = float(e.get("x", 0.0)) + mx
			e["y"] = float(e.get("y", 0.0)) + my
			e["z"] = float(e.get("z", 0.0)) + mz

	# ---- 开火：机炮（射界+冷却）/ 导弹——发射 fire_intents，不直接调 weapons ----
	e["fireT"] = float(e.get("fireT", 0.0)) - dt
	var fire_tgt: Variant = e.get("tgt", null)
	if fire_tgt != null and (String(e.get("state", "")) == "head_on" or String(e.get("state", "")) == "dogfight"
			or String(e.get("state", "")) == "intercept"):
		var ftd: Dictionary = fire_tgt
		var tx := float(ftd.get("x", 0.0)) - float(e.get("x", 0.0))
		var ty := float(ftd.get("y", 0.0)) - float(e.get("y", 0.0))
		var tz := float(ftd.get("z", 0.0)) - float(e.get("z", 0.0))
		var td := sqrt(tx * tx + ty * ty + tz * tz)
		if td == 0.0:
			td = 1.0
		var hd_f2: Dictionary = e.get("heading", {"x": 0.0, "y": 0.0, "z": 1.0})
		var aim_dot := (float(hd_f2.get("x", 0.0)) * tx + float(hd_f2.get("y", 0.0)) * ty
				+ float(hd_f2.get("z", 0.0)) * tz) / td
		var state_now := String(e.get("state", ""))
		var range_max := GUN_RANGE_MAX_HEAD_ON if state_now == "head_on" else GUN_RANGE_MAX
		var aim_min := GUN_AIM_MIN_HEAD_ON if state_now == "head_on" else GUN_AIM_MIN
		if td < range_max and float(e.get("fireT", 0.0)) <= 0.0 and aim_dot > aim_min:
			# 地形遮蔽拉长开火间隔（锁定变慢）
			var eff_m := 0.0
			var em_fn: Variant = st.get("eff_mask_fn", null)
			if em_fn is Callable:
				eff_m = float((em_fn as Callable).call(ftd))
			e["fireT"] = _rand_range(st, GUN_CD_MIN, GUN_CD_MIN + GUN_CD_SPAN) * (1.0 + GUN_MASK_SLOW * eff_m)
			var radar_alive := false
			var ra_fn: Variant = st.get("fac_radar_alive_fn", null)
			if ra_fn is Callable:
				radar_alive = bool((ra_fn as Callable).call())
			var spread := GUN_SPREAD_RADAR if radar_alive else GUN_SPREAD
			var bs := GUN_BULLET_SPEED
			var lead3 := td / bs
			var px2 := float(ftd.get("x", 0.0)) + _js_or_f(ftd.get("vx", null), 0.0) * lead3
			var py2 := float(ftd.get("y", 0.0)) + _js_or_f(ftd.get("vy", null), 0.0) * lead3
			var pz2 := float(ftd.get("z", 0.0)) + _js_or_f(ftd.get("vz", null), 0.0) * lead3
			var ax := px2 - float(e.get("x", 0.0))
			var ay := py2 - float(e.get("y", 0.0))
			var az := pz2 - float(e.get("z", 0.0))
			var al := sqrt(ax * ax + ay * ay + az * az)
			if al == 0.0:
				al = 1.0
			fire_intents.append({"kind": "gun", "spawn": {
				"x": float(e.get("x", 0.0)) + float(hd_f2.get("x", 0.0)) * GUN_MUZZLE_FWD,
				"y": float(e.get("y", 0.0)) + float(hd_f2.get("y", 0.0)) * GUN_MUZZLE_FWD,
				"z": float(e.get("z", 0.0)) + float(hd_f2.get("z", 0.0)) * GUN_MUZZLE_FWD,
				"vx": ax / al * bs + _rand_range(st, -spread, spread) * bs,
				"vy": ay / al * bs + _rand_range(st, -spread, spread) * bs,
				"vz": az / al * bs + _rand_range(st, -spread, spread) * bs,
				"r": GUN_BULLET_R, "life": GUN_BULLET_LIFE, "t": 0.0, "alive": true,
				"dmg": GUN_BULLET_DMG, "faf": not is_jam,
				"px": float(e.get("x", 0.0)), "py": float(e.get("y", 0.0)), "pz": float(e.get("z", 0.0)),
			}})
			var cs: Variant = st.get("combat_stats", null)
			if cs != null:
				(cs as Dictionary)["shots"] = int((cs as Dictionary).get("shots", 0)) + 1
		e["mslT"] = float(e.get("mslT", 0.0)) - dt
		if float(e.get("mslT", 0.0)) <= 0.0 and td > MSL_RANGE_MIN and td < MSL_RANGE_MAX and aim_dot > MSL_AIM_MIN:
			e["mslT"] = _rand_range(st, MSL_CD_MIN, MSL_CD_MIN + MSL_CD_SPAN)
			fire_intents.append({"kind": "msl", "spawn": {
				"x": float(e.get("x", 0.0)), "y": float(e.get("y", 0.0)), "z": float(e.get("z", 0.0)),
				"vx": float(hd_f2.get("x", 0.0)) * MSL_INIT_SPEED,
				"vy": float(hd_f2.get("y", 0.0)) * MSL_INIT_SPEED,
				"vz": float(hd_f2.get("z", 0.0)) * MSL_INIT_SPEED,
				"hostile": is_jam, "turn": MSL_AI_TURN, "spd": MSL_AI_SPD,
				"life": MSL_AI_LIFE, "t": 0.0, "boost": MSL_AI_BOOST,
				"target": fire_tgt, "trail": [], "alive": true, "faf": not is_jam,
			}})

	# ---- 四元数净化：任何非有限值立即重置（防持续 NaN）----
	var q_out: Quaternion = e.get("q", Quaternion.IDENTITY)
	if not is_finite(q_out.x) or not is_finite(q_out.y) or not is_finite(q_out.z) or not is_finite(q_out.w):
		e["q"] = Quaternion.IDENTITY
		dbg["nan"] = int(dbg.get("nan", 0)) + 1
		dbg["nan_info"] = String(e.get("ai", "?")) + ":" + String(e.get("state", "")) \
				+ " inBad=" + str(q_in_bad) + " tgt=" + ("null" if fire_tgt == null else String((fire_tgt as Dictionary).get("ai", "?")))
	else:
		e["q"] = q_out.normalized()

	# ---- 反向飞行检测：机头与速度点积为负则立即重置 ----
	var nf2: Vector3 = e.get("q", Quaternion.IDENTITY) * Vector3(0.0, 0.0, float(nose_z))
	var hd_f3: Dictionary = e.get("heading", {"x": 0.0, "y": 0.0, "z": 1.0})
	var dot_nv := nf2.x * float(hd_f3.get("x", 0.0)) + nf2.y * float(hd_f3.get("y", 0.0)) + nf2.z * float(hd_f3.get("z", 0.0))
	if dot_nv < 0.0:
		dbg["reverse"] = int(dbg.get("reverse", 0)) + 1
		var hd_norm := Vector3(float(hd_f3.get("x", 0.0)), float(hd_f3.get("y", 0.0)), float(hd_f3.get("z", 0.0)))
		if hd_norm.length_squared() > 0.0:
			hd_norm = hd_norm.normalized()
		e["q"] = _quat_from_unit_vectors(Vector3(0.0, 0.0, float(nose_z)), hd_norm).normalized()
	var ang_nv := acos(clampf(dot_nv, -1.0, 1.0))
	if ang_nv > 0.61:
		dbg["nose_off"] = int(dbg.get("nose_off", 0)) + 1    # > 35°

	# ---- 位置跳变监测（回绕帧除外）----
	if int(st.get("wrap_count", 0)) == wrap0:
		var mdx := float(e.get("x", 0.0)) - jx0
		var mdz := float(e.get("z", 0.0)) - jz0
		var md := sqrt(mdx * mdx + mdz * mdz)
		if md > float(e.get("spd", 300.0)) * dt * 1.5 + 2.0:
			dbg["jump"] = int(dbg.get("jump", 0)) + 1
	return fire_intents
