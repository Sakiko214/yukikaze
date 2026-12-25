# env_events.gd — W2 环境事件 + 救援计时纯逻辑移植（index.html 现锚点：
# updateEnv 7048-7063 / ROAD_DIR 6368-6369 / rescueT 5640,5785,5895 / 重置 11493 /
# envI 消费点 6099,6953,11181,11364 / assistLevel 5670-5681）。
# 状态契约（注入字典；与 mission_flow env_i 键一致）：
#   player.pos:Vector3 / env_i:{interf, road_dist, emp, emp_cd} / rescue_t:float /
#   game_state:String / rng:Callable（或 _rng_state:int）/ player.jamming:bool（可选）
# update_env(state, dt)：道路距离→走廊干扰 interf；EMP 冷却循环（触发即数据事件：
#   radio 'AWACS 预警机' warn + sfx 'warn'）；派生消费数据（link_jammed/lock_rate_mul/
#   hud_noise/lock_jitter）以事件字典返回，节点/HUD 消费延后集成。
# 救援计时：arm_rescue（上游 KeyR 且 playing → rescueT=1.2）；tick_rescue 每帧
#   rescueT−=dt 且发 assist 速率数据 4.0·dt（flight_control._assist_level 的 rate 入参，
#   min(1,rate) 钳制在消费侧）；跨零发 rescue_end 事件并置 0；disarm_rescue 无事件置 0
#   （blur/换模式重置同律 5860/11494/11814）。
class_name EnvEvents
extends RefCounted

const ROAD_DIR_X := 0.84
const ROAD_DIR_Z := -0.53
const ROAD_INTERF_INNER := 1200.0
const ROAD_INTERF_OUTER := 4000.0
const EMP_CD_MIN := 55.0
const EMP_CD_MAX := 95.0
const EMP_DURATION := 1.0
const RESCUE_T := 1.2
const RESCUE_ASSIST_RATE := 4.0

const Terrain := preload("res://scripts/flight/terrain.gd")

static func _road_dir() -> Vector2:
	# 上游 6368-6369：仅 x/z 归一（y 保留 0.10 原值，roadDist 不用 y）
	var l := sqrt(ROAD_DIR_X * ROAD_DIR_X + ROAD_DIR_Z * ROAD_DIR_Z)
	return Vector2(ROAD_DIR_X / l, ROAD_DIR_Z / l)

static func _rng(st: Dictionary) -> Callable:
	var rc: Variant = st.get("rng", null)
	if rc is Callable:
		return rc
	return func() -> float: return 0.5

# ---- updateEnv（7048-7063 逐行）+ 消费点派生数据 ----
static func update_env(state: Dictionary, dt: float) -> Dictionary:
	var ev := { "radio": [], "sfx": [], "emp_fired": false, "emp_cd_rolled": 0.0,
		"road_dist": 0.0, "interf": 0.0, "link_jammed": false, "lock_rate_mul": 1.0,
		"hud_noise": 0.0, "lock_jitter": 0.0 }
	var pl: Dictionary = state.player
	var rd := _road_dir()
	var pos: Vector3 = pl.pos
	# 点到路面轴线水平距离（xz 叉积模）
	var road_dist := absf(float(pos.x) * rd.y - float(pos.z) * rd.x)
	var interf := 1.0 - float(Terrain.smoothstep(ROAD_INTERF_INNER, ROAD_INTERF_OUTER, road_dist))
	var ei: Dictionary = state.get("env_i", {})
	state.env_i = ei
	ei.interf = interf
	ei.road_dist = road_dist
	ev.road_dist = road_dist
	ev.interf = interf
	# EMP 冷却循环
	var emp := float(ei.get("emp", 0.0))
	var emp_cd := float(ei.get("emp_cd", 50.0))
	if emp > 0.0:
		emp = maxf(0.0, emp - dt)
	else:
		emp_cd -= dt
		if emp_cd <= 0.0:
			var rolled: float = float((_rng(state) as Callable).call())
			emp_cd = EMP_CD_MIN + (EMP_CD_MAX - EMP_CD_MIN) * rolled
			emp = EMP_DURATION
			ev.emp_fired = true
			ev.emp_cd_rolled = emp_cd
			ev.radio.append({ "callsign": "AWACS 预警机", "text": "电磁脉冲！HUD 短时失效，保持姿态", "kind": "warn" })
			ev.sfx.append("warn")
	ei.emp = emp
	ei.emp_cd = emp_cd
	# 消费点派生（6099/6953/11181/11364）
	var jamming := bool(pl.get("jamming", false))
	ev.link_jammed = interf > 0.35 or jamming
	ev.lock_rate_mul = 1.0 - 0.55 * interf
	ev.hud_noise = interf * 55.0
	ev.lock_jitter = 1.2 if interf > 0.3 else 0.0
	return ev

# ---- 救援计时：臂起（5785：KeyR 且 playing）----
static func arm_rescue(state: Dictionary) -> bool:
	if str(state.get("game_state", "")) != "playing":
		return false
	state.rescue_t = RESCUE_T
	return true

# ---- 救援计时：tick（5895：rescueT−=dt；assistLevel(4.0·dt)）----
static func tick_rescue(state: Dictionary, dt: float) -> Dictionary:
	var ev := { "armed": false, "rescue_t": 0.0, "assist_rate": 0.0, "rescue_end": false }
	var rt := float(state.get("rescue_t", 0.0))
	if rt <= 0.0:
		return ev
	var next := rt - dt
	ev.armed = true
	ev.assist_rate = RESCUE_ASSIST_RATE * dt
	ev.rescue_t = maxf(0.0, next)
	state.rescue_t = ev.rescue_t
	if next <= 0.0:
		ev.rescue_end = true
		ev.rescue_t = 0.0
		state.rescue_t = 0.0
	return ev

# ---- 救援计时：解除（blur/换模式 5860/11494/11814 同律：无事件置 0）----
static func disarm_rescue(state: Dictionary) -> void:
	state.rescue_t = 0.0