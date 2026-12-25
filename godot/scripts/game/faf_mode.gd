# faf_mode.gd — FAF 模式纯逻辑移植（index.html 现锚点 @1ded2c9：常数 11755-11776 /
# fafEnter 11790 / fafRestore 11860 / updateFafFlight 11915-12040 / fafAutoLock 12042-12070 /
# fafRespawn 12075 / updateFafWorld 12111-12160 / updateFafAirfield 1763）。
# 状态契约（注入字典；与 flight_control/spawn_system 已提交约定一致）：
#   player: {"pos":Vector3,"quat":Quaternion,"speed","vx","vy","vz","hp","hpMax","shield","shieldMax",
#            "alive","inv","dying","grounded","eng_on","ab","brake","_mPitch","_mRoll","_autoLvl",
#            "_thr","_lastSpd","_dvKmh","_gLoad","_rol","gunHeat","gunHot","fireCd","flareN","flareR",
#            "msl","mslRegen","jamming"}
#   mode/cam{near,far,fov}/fog{near,far}/mstick{rx,ry,x,y,hold}/faf{t,respawnT,dbgCd,spawnGrace}/
#   enemies/friendlies/missiles/fac_bullets/sam_sites/ciws/director/jam_spawn_cd/af_y/joy{dx,dy}/
#   terrain_h:Callable/rng:Callable（或 _rng_state:int）
# held 字典语义键：pitch_up/pitch_down/roll_left/roll_right/yaw_left/yaw_right/ab/brake/fire/flare
#   （InputBus 物理键→语义键的映射属集成层；本单元消费语义键）。
# 鼠标：MouseLook.apply_look(raw, sens, invert) 先做 sens 钳制 [0.5,2.5] + invert Y 翻转（提交契约），
#   本模块再乘 MOUSE_SENS_X/Y × clamp(cam_fov/67,0.5,1) 累加 mstick 冲量（上游 mousemove 同构：
#   rx += mx·MX·g；ry −= my·MY·g·invY —— apply_look 的 y_dir 已含 invY，故此处不再二次翻转）。
# 视觉/音频请求以数据发出（事件字典：text/radio/sfx/visibility），节点生成延后集成。
class_name FafMode
extends RefCounted

const FAF_FOV := 72.0
const FAF_FOV_AB := 88.0
const FAF_CAM_BACK := 78.0
const FAF_CAM_UP := 22.0
const FAF_CAM_LAG := 0.07
const FAF_SPD := { "base": 250.0, "ab": 450.0, "brake": 185.0, "min": 180.0, "max": 470.0 }
const FAF_GEAR_H := 12.5
const FAF_BANK_YAW := 0.7
const MOUSE_SENS_X := 0.0021
const MOUSE_SENS_Y := 0.0021
const MAX_ROLL_RATE := 2.9
const MAX_PITCH_RATE := 1.15
const STICK_HOLD_T := 0.15
const STICK_DECAY_TAU := 0.11
const STICK_SMOOTH_K := 22.0
const FAF_FOG_NEAR := 6000.0
const FAF_FOG_FAR := 48000.0
const RECON_FOG_NEAR := 12000.0
const RECON_FOG_FAR := 65000.0
const FAF_MAX := 6
const CAM_FOV_BASE := 67.0
const AF_X := 12200.0
const AF_Z := -6800.0
const QX := Vector3(1.0, 0.0, 0.0)
const QY := Vector3(0.0, 1.0, 0.0)
const QZ := Vector3(0.0, 0.0, 1.0)

const FlightModel := preload("res://scripts/flight/flight_model.gd")
const SpawnSystem := preload("res://scripts/ai/spawn_system.gd")
const MouseLook := preload("res://scripts/input/mouse_look.gd")

static func _quat_axis_angle(axis: Vector3, ang: float) -> Quaternion:
	var h := ang * 0.5
	var s := sin(h)
	return Quaternion(axis.x * s, axis.y * s, axis.z * s, cos(h))

static func _local_rot(pl: Dictionary, axis: Vector3, ang: float) -> void:
	var q: Quaternion = pl.quat
	pl.quat = (q * _quat_axis_angle(axis, ang)).normalized()

static func _forward(q: Quaternion) -> Vector3:
	return q * Vector3(0.0, 0.0, -1.0)

static func _right(q: Quaternion) -> Vector3:
	return q * Vector3(1.0, 0.0, 0.0)

static func _up(q: Quaternion) -> Vector3:
	return q * Vector3(0.0, 1.0, 0.0)

# ---- 进入 FAF（fafEnter 11790 逐行）----
static func faf_enter(state: Dictionary, rng: RandomNumberGenerator = null) -> Dictionary:
	var pl: Dictionary = state.player
	var ev := { "text": [], "radio": [], "visibility": {}, "spawned": {} }
	state.mode = "faf"
	state.game_state = "playing"
	pl.pos = Vector3(AF_X, float(state.get("af_y", 725.0)) + FAF_GEAR_H, AF_Z + 650.0)
	pl.quat = Quaternion.IDENTITY
	pl.speed = 0.0
	pl.vx = 0.0
	pl.vy = 0.0
	pl.vz = 0.0
	pl.grounded = true
	pl.eng_on = false
	pl.hp = float(pl.get("hpMax", 100.0))
	pl.shield = float(pl.get("shieldMax", 50.0))
	pl.msl = 12
	pl.mslRegen = 0.0
	pl.flareN = 128
	pl.flareR = 0.0
	pl.alive = true
	pl.inv = 2.0
	pl.dying = 0.0
	pl.fireCd = 0.0
	pl.gunHeat = 0.0
	pl.gunHot = false
	pl.ab = false
	pl.brake = false
	pl._thr = 0.0
	pl._mPitch = 0.0
	pl._mRoll = 0.0
	pl._autoLvl = 0.0
	pl._rol = 0.0
	pl.jamming = false
	state.msl_target = null
	state.lockT = 0.0
	state.manual_lock = null
	state.tgtCam = { "on": false, "tgt": null, "blend": 0.0 }
	state.pod = { "on": false, "cam": false }
	state.yuki = { "active": false, "blend": 0.0 }
	state.autorun = { "on": false }
	state.altWarn = false
	state.lowT = 0.0
	state.faf = { "t": 0.0, "respawnT": 0.0, "dbgCd": 0.0, "spawnGrace": 3.0 }
	state.fafLook = { "on": false, "yaw": 0.0, "pitch": 0.0 }
	state.fafZoomHeld = false
	state.fireHeld = false
	state.flareHeld = false
	state.fafZoomT = 0.0
	state.fafAbT = 0.0
	state.mstick = { "rx": 0.0, "ry": 0.0, "x": 0.0, "y": 0.0, "hold": 0.0 }
	for k in state.get("keys", {}):
		(state.keys as Dictionary)[k] = false
	state.cam = { "near": 0.8, "far": 100000.0, "fov": CAM_FOV_BASE }
	state.fog = { "near": FAF_FOG_NEAR, "far": FAF_FOG_FAR }
	ev.visibility = { "player_model": false, "faf_player_model": true, "b4": false, "road_anchor": false,
		"bg_banshee": true, "awacs": true }
	# 初始兵力：2 JAM + 2 友军（玩家同层）+ ingress 3/2（spawn_system faf 分支契约）
	if rng != null:
		state.rng = func() -> float: return rng.randf()
	var jx: Variant = SpawnSystem.spawn_jam(state, "delta", null, null, null)
	var jx2: Variant = SpawnSystem.spawn_jam(state, "delta", null, null, null)
	var fx: Variant = SpawnSystem.spawn_friendly(state, null, null, null)
	var fx2: Variant = SpawnSystem.spawn_friendly(state, null, null, null)
	ev.spawned = { "jam": [jx != null, jx2 != null], "friendly": [fx != null, fx2 != null] }
	var ing_jam: int = SpawnSystem.spawn_ingress(state, true, 3)
	var ing_faf: int = SpawnSystem.spawn_ingress(state, false, 2)
	ev.spawned.ingress = [ing_jam, ing_faf]
	ev.text.append("FAF 空战 // 机场起飞 · 低空接管")
	return ev

# ---- 退出 FAF（fafRestore 11860 逐行；幂等：无 faf 运行态直接返回）----
static func faf_restore(state: Dictionary) -> Dictionary:
	var ev := { "restored": false }
	if state.get("faf", null) == null:
		return ev
	state.faf = null
	state.cam = { "near": 1.0, "far": 60000.0, "fov": CAM_FOV_BASE }   # 相机 far=60000 平价（Unit E）
	state.fog = { "near": RECON_FOG_NEAR, "far": RECON_FOG_FAR }
	state.visibility = { "player_model": true, "faf_player_model": false, "b4": true, "road_anchor": true,
		"bg_banshee": true, "awacs": true }
	var pl: Dictionary = state.player
	pl.pos = Vector3(pl.pos.x, 10500.0, pl.pos.z)
	pl.quat = Quaternion.IDENTITY
	pl.speed = 320.0
	pl.alive = true
	pl.hp = float(pl.get("hpMax", 100.0))
	pl.shield = float(pl.get("shieldMax", 50.0))
	pl.dying = -1.0                                   # 上游 undefined 语义：恢复 recon 判定
	pl.grounded = false
	state.msl_target = null
	state.lockT = 0.0
	state.manual_lock = null
	state.fafLook = { "on": false, "yaw": 0.0, "pitch": 0.0 }
	state.fafZoomHeld = false
	state.fireHeld = false
	state.flareHeld = false
	state.fafZoomT = 0.0
	state.fafAbT = 0.0
	state.mstick = { "rx": 0.0, "ry": 0.0, "x": 0.0, "y": 0.0, "hold": 0.0 }
	for k in state.get("keys", {}):
		(state.keys as Dictionary)[k] = false
	state.altWarn = false
	state.lowT = 0.0
	ev.restored = true
	return ev

# ---- 鼠标指向：mouse_look.gd 输出 → mstick 冲量（上游 mousemove 同构）----
static func apply_mouse_look(state: Dictionary, raw: Vector2, sens: float, invert_y: bool) -> Dictionary:
	var scaled := MouseLook.apply_look(raw, sens, invert_y)
	var ms: Dictionary = state.get("mstick", { "rx": 0.0, "ry": 0.0, "x": 0.0, "y": 0.0, "hold": 0.0 })
	state.mstick = ms
	var cam: Dictionary = state.get("cam", { "fov": CAM_FOV_BASE })
	var g := clampf(float(cam.get("fov", CAM_FOV_BASE)) / CAM_FOV_BASE, 0.5, 1.0)
	var drx: float = scaled.x * MOUSE_SENS_X * g
	var dry: float = scaled.y * MOUSE_SENS_Y * g
	ms.rx = clampf(float(ms.rx) + drx, -1.0, 1.0)
	ms.ry = clampf(float(ms.ry) - dry, -1.0, 1.0)
	ms.hold = STICK_HOLD_T
	return { "delta_rx": drx, "delta_ry": dry, "rx": float(ms.rx), "ry": float(ms.ry), "hold": STICK_HOLD_T }

# ---- FAF 飞行律（updateFafFlight 11915-12040 逐行）----
static func update_faf_flight(state: Dictionary, dt: float, held: Dictionary) -> Dictionary:
	var ev := { "text": [], "radio": [], "sfx": [], "crash": false, "liftoff": false, "engine_start": false }
	var pl: Dictionary = state.player
	var ms: Dictionary = state.mstick
	# 虚拟杆：停杆保持后指数回零 + 轻平滑
	ms.hold = float(ms.hold) - dt
	if float(ms.hold) <= 0.0:
		var dec := exp(-dt / STICK_DECAY_TAU)
		ms.rx = float(ms.rx) * dec
		ms.ry = float(ms.ry) * dec
	var sm := minf(1.0, dt * STICK_SMOOTH_K)
	ms.x = float(ms.x) + (float(ms.rx) - float(ms.x)) * sm
	ms.y = float(ms.y) + (float(ms.ry) - float(ms.y)) * sm
	var frozen: bool = bool(state.get("photoCam", {}).get("on", false)) or bool(state.get("obsCam", {}).get("on", false)) \
		or bool(state.fafLook.on) or bool(state.get("pod", {}).get("cam", false))
	var joy: Dictionary = state.get("joy", {})
	var mtx := 0.0 if frozen else float(ms.x)
	var mty := 0.0 if frozen else float(ms.y)
	var pit := clampf(mty + (1.0 if held.get("pitch_up", false) else 0.0) - (1.0 if held.get("pitch_down", false) else 0.0)
		+ float(joy.get("dy", 0.0)), -1.0, 1.0)
	var rol := clampf(-mtx + (1.0 if held.get("roll_left", false) else 0.0) - (1.0 if held.get("roll_right", false) else 0.0)
		- float(joy.get("dx", 0.0)), -1.0, 1.0)
	var yaw_in := (1.0 if held.get("yaw_left", false) else 0.0) - (1.0 if held.get("yaw_right", false) else 0.0)
	pl.ab = bool(held.get("ab", false))
	pl.brake = bool(held.get("brake", false))
	if not is_finite(float(pl._mPitch)):
		pl._mPitch = 0.0
	if not is_finite(float(pl._mRoll)):
		pl._mRoll = 0.0
	pl._mPitch = float(pl._mPitch) + (pit * MAX_PITCH_RATE - float(pl._mPitch)) * minf(1.0, dt * 9.0)
	pl._mRoll = float(pl._mRoll) + (rol * MAX_ROLL_RATE - float(pl._mRoll)) * minf(1.0, dt * 13.0)
	pl._mPitch = clampf(float(pl._mPitch), -MAX_PITCH_RATE, MAX_PITCH_RATE)
	pl._mRoll = clampf(float(pl._mRoll), -MAX_ROLL_RATE, MAX_ROLL_RATE)
	if absf(float(pl._mPitch)) > 1e-4:
		_local_rot(pl, QX, float(pl._mPitch) * dt)
	if absf(float(pl._mRoll)) > 1e-4:
		_local_rot(pl, QZ, float(pl._mRoll) * dt)
	if yaw_in != 0.0:
		var fl: Dictionary = state.get("FL", { "yawRate": 0.8 })
		_local_rot(pl, QY, yaw_in * float(fl.yawRate) * dt)
	# Bank-to-Turn：世界 up 轴协调偏航（右坡度→负偏航）
	var right_y: float = _right(pl.quat).y
	var yaw_w := right_y * FAF_BANK_YAW * (1.0 - 0.4 * absf(pit)) * dt
	if absf(yaw_w) > 1e-9:
		pl.quat = (_quat_axis_angle(QY, yaw_w) * pl.quat).normalized()
	# 无输入缓回平
	if not frozen and absf(mtx) < 0.04 and absf(mty) < 0.04 and absf(rol) < 0.04:
		pl._autoLvl = minf(1.0, float(pl.get("_autoLvl", 0.0)) + dt / 0.8)
		if _up(pl.quat).y > 0.2:
			var r2 := _right(pl.quat)
			var roll_err := atan2(r2.y, sqrt(r2.x * r2.x + r2.z * r2.z))
			_local_rot(pl, QZ, -roll_err * minf(1.0, 0.5 * dt) * float(pl._autoLvl))
	else:
		pl._autoLvl = 0.0
	pl._rol = rol
	pl._gLoad = 1.0 + absf(float(pl._mPitch)) * float(pl.speed) / 55.0
	var ql := sqrt(float(pl.quat.x) ** 2 + float(pl.quat.y) ** 2 + float(pl.quat.z) ** 2 + float(pl.quat.w) ** 2)
	if not is_finite(ql) or ql < 0.9 or ql > 1.1:
		pl.quat = Quaternion.IDENTITY
		ev.text.append("姿态系统重置")
	# 发动机启动（停机+Shift）与油门杆平滑
	if bool(pl.grounded) and not bool(pl.eng_on) and bool(pl.ab):
		pl.eng_on = true
		ev.engine_start = true
		ev.text.append("发动机启动 // 推油门滑跑起飞")
		ev.radio.append({ "callsign": "塔台", "text": "发动机参数正常，允许起飞", "kind": "chat" })
	pl._thr = clampf(float(pl.get("_thr", 0.0)) + (1.0 if pl.ab else -1.0) * dt / 0.3, 0.0, 1.0)
	# 速度物理积分（flight_model.integrate_flight_speed 同参）
	var dts := minf(dt, 0.05)
	var engine_on := not (bool(pl.grounded) and not bool(pl.eng_on))
	var f := _forward(pl.quat)
	var res := FlightModel.integrate_flight_speed(dts, bool(pl.ab) and engine_on, float(pl.speed), {
		"smKey": "faf",
		"floor": 0.0 if bool(pl.grounded) else FlightModel.V_MIN,
		"extraDrag": 3.0 * absf(float(pl._mPitch) / MAX_PITCH_RATE) + (6.0 if pl.brake else 0.0),
		"gravAccel": -f.y * 9.8,
		"engineOn": engine_on,
	})
	pl.speed = float(res.v)
	pl._phys = res
	var dv_ms := float(pl.speed) - (float(pl.get("_lastSpd", pl.speed)) if pl.has("_lastSpd") else float(pl.speed))
	pl._lastSpd = float(pl.speed)
	pl._dvKmh = dv_ms * 3.6
	f = _forward(pl.quat)
	pl.vx = f.x * float(pl.speed)
	pl.vy = f.y * float(pl.speed)
	pl.vz = f.z * float(pl.speed)
	pl.pos = Vector3(float(pl.pos.x) + float(pl.vx) * dt, float(pl.pos.y) + float(pl.vy) * dt, float(pl.pos.z) + float(pl.vz) * dt)
	# 地面滑跑 / 抬轮 / 撞地
	var thc: Callable = state.get("terrain_h", null)
	var gh := 0.0
	if thc is Callable:
		gh = float((thc as Callable).call(float(pl.pos.x), float(pl.pos.z)))
	if bool(pl.grounded):
		pl.pos.y = gh + FAF_GEAR_H
		if f.y > 0.12 and float(pl.speed) > 170.0:
			pl.grounded = false
			ev.liftoff = true
	elif float(pl.pos.y) < gh + 4.0:
		pl.hp = 0.0
		pl.alive = false
		ev.crash = true
		ev.sfx.append("bigboom")
		state.faf.respawnT = 2.2
		ev.text.append("撞地坠毁 // 2.2s 后重生")
		return ev
	# 高度预警（出生 3s 宽限）+ 紧急拉起
	var faf_st: Dictionary = state.faf
	if float(faf_st.spawnGrace) > 0.0:
		faf_st.spawnGrace = float(faf_st.spawnGrace) - dt
		state.altWarn = false
	else:
		state.altWarn = float(pl.pos.y) < gh + 420.0
	if bool(state.altWarn) and float(pl.vy) < -10.0:
		var urg := clampf(1.0 - (float(pl.pos.y) - gh - 120.0) / 300.0, 0.0, 1.0)
		if urg > 0.0:
			_local_rot(pl, QX, 0.65 * urg * dt)
	# 机炮 / 热诱 / 导弹装填
	pl.gunHeat = maxf(0.0, float(pl.gunHeat) - (0.5 if pl.gunHot else 0.3) * dt)
	if bool(pl.gunHot) and float(pl.gunHeat) < 0.45:
		pl.gunHot = false
	pl.fireCd = float(pl.fireCd) - dt
	if (bool(held.get("fire", false)) or bool(state.fireHeld)) and float(pl.fireCd) <= 0.0 and not bool(pl.gunHot):
		ev.sfx.append("gun")
		pl.fireCd = 0.05
	if bool(state.flareHeld or held.get("flare", false)) and float(state.get("flareCdT", 0.0)) <= 0.0:
		ev.sfx.append("flare")
	if int(pl.flareN) < 128:
		pl.flareR = float(pl.get("flareR", 0.0)) + dt
		if float(pl.flareR) > 3.5:
			pl.flareR = 0.0
			pl.flareN = int(pl.flareN) + 1
	if int(pl.msl) < 12:
		pl.mslRegen = float(pl.mslRegen) + dt
		if float(pl.mslRegen) > 7.0:
			pl.mslRegen = 0.0
			pl.msl = int(pl.msl) + 1
	return ev

# ---- FAF 自动锁定（fafAutoLock 12042-12070 逐行）----
static func faf_auto_lock(state: Dictionary, dt: float) -> Dictionary:
	var ev := { "locked": null, "released": false }
	var pl: Dictionary = state.player
	if state.msl_target != null and state.msl_target == state.get("manual_lock", null):
		if not bool(state.msl_target.alive) or float(state.msl_target.get("dying", 0.0)) > 0.0:
			state.msl_target = null
			state.manual_lock = null
			state.lockT = 0.0
		return ev
	var f := _forward(pl.quat)
	var best: Variant = null
	var bd := 1e18
	for e_v in state.get("enemies", []):
		var e: Dictionary = e_v
		if not bool(e.get("alive", false)) or float(e.get("dying", 0.0)) > 0.0 or str(e.get("ai", "")) != "jam":
			continue
		var d := Vector3(float(e.get("x", 0.0)) - float(pl.pos.x), float(e.get("y", 0.0)) - float(pl.pos.y),
			float(e.get("z", 0.0)) - float(pl.pos.z))
		var dl := maxf(d.length(), 1.0)
		if dl > 3500.0:
			continue
		if f.dot(d / dl) < 0.86:
			continue
		if dl < bd:
			bd = dl
			best = e
	if best != null and best == state.msl_target:
		state.lockT = minf(2.0, float(state.get("lockT", 0.0)) + dt)
	elif best != null:
		state.msl_target = best
		state.manual_lock = null
		state.lockT = 0.0
		ev.locked = best
	elif state.msl_target != null:
		var mt: Dictionary = state.msl_target
		var dd := Vector3(float(mt.get("x", 0.0)) - float(pl.pos.x), float(mt.get("y", 0.0)) - float(pl.pos.y),
			float(mt.get("z", 0.0)) - float(pl.pos.z))
		if not bool(mt.get("alive", false)) or float(mt.get("dying", 0.0)) > 0.0 or dd.length_squared() > 4200.0 * 4200.0:
			state.msl_target = null
			state.lockT = 0.0
			ev.released = true
	return ev

# ---- FAF 重生（fafRespawn 12075 逐行）----
static func faf_respawn(state: Dictionary, rng: RandomNumberGenerator = null) -> Dictionary:
	var pl: Dictionary = state.player
	pl.alive = true
	pl.hp = float(pl.get("hpMax", 100.0))
	pl.shield = float(pl.get("shieldMax", 50.0))
	pl.inv = 2.5
	pl.pos = Vector3(AF_X, maxf(float(state.get("af_y", 725.0)) + 150.0, 140.0), AF_Z + 650.0)
	pl.quat = Quaternion.IDENTITY
	pl.speed = 180.0
	pl.grounded = false
	pl.eng_on = true
	pl.msl = 12
	pl.flareN = 128
	pl.flareR = 0.0
	pl._mPitch = 0.0
	pl._mRoll = 0.0
	pl._thr = 0.0
	state.faf.spawnGrace = 3.0
	state.msl_target = null
	state.lockT = 0.0
	state.manual_lock = null
	return { "text": ["援护已展开 // 重新入列"], "sfx": ["pickup"] }

# ---- FAF 世界 tick（updateFafWorld 12111-12160 组装；子系统走已提交模块）----
static func update_faf_world(state: Dictionary, dt: float, held: Dictionary) -> Dictionary:
	var ev := { "salvos": [], "sam_fires": [], "player_hits": [], "jam_hits": [], "kills": [],
		"debug": null, "respawn": null, "flight": {} }
	var faf_st: Variant = state.get("faf", null)
	if faf_st == null:
		return ev
	var fs: Dictionary = faf_st
	fs.t = float(fs.get("t", 0.0)) + dt
	# 机场雷达旋转（只转雷达组）——视觉请求数据
	state.af_radar_spin = float(state.get("af_radar_spin", 0.0)) + dt * 1.15
	# 防空阵地齐射（world/facilities 已提交）
	if state.get("sam_sites", null) != null:
		var sam_ev: Dictionary = _facilities_sam(dt, state)
		ev.salvos = sam_ev.get("salvos", [])
	# 机场 CIWS（world/facilities 已提交）
	if state.get("ciws", null) != null:
		for c_v in state.ciws:
			var cev: Dictionary = _facilities_ciws(c_v, dt, state)
			if cev.fired > 0:
				ev.salvos.append(cev)
	# 重生循环
	var pl: Dictionary = state.player
	if not bool(pl.alive):
		fs.respawnT = float(fs.get("respawnT", 0.0)) - dt
		if float(fs.respawnT) <= 0.0:
			ev.respawn = faf_respawn(state)
	else:
		ev.flight = update_faf_flight(state, dt, held)
	# 调试节流 0.5s
	fs.dbgCd = maxf(0.0, float(fs.get("dbgCd", 0.0)) - dt)
	if float(fs.dbgCd) <= 0.0:
		fs.dbgCd = 0.5
		ev.debug = { "speed_kmh": float(pl.speed) * 3.6, "mRoll": float(pl._mRoll), "mPitch": float(pl._mPitch),
			"ab": bool(pl.ab), "dv_kmh": float(pl.get("_dvKmh", 0.0)) }
	# 自动锁定 + 友军/JAM/director（spawn_system faf 分支）
	faf_auto_lock(state, dt)
	if SpawnSystem != null:
		SpawnSystem.update_friendlies(state, dt)
		SpawnSystem.update_jam(state, dt)
		SpawnSystem.update_director(state, dt)
	# 设施防空弹
	if state.get("fac_bullets", null) != null and state.get("facilities", null) != null:
		var fb: Dictionary = _facilities_bullets(dt, state)
		ev.player_hits = fb.get("player_hits", [])
		ev.jam_hits = fb.get("jam_hits", [])
		ev.kills = fb.get("kills", [])
	return ev

static func _facilities_sam(dt: float, state: Dictionary) -> Dictionary:
	const Fac := preload("res://scripts/world/facilities.gd")
	return Fac.update_sam_sites(dt, state.sam_sites, state.get("enemies", []))

static func _facilities_ciws(c: Dictionary, dt: float, state: Dictionary) -> Dictionary:
	const Fac := preload("res://scripts/world/facilities.gd")
	return Fac.update_ciws(c, dt, state)

static func _facilities_bullets(dt: float, state: Dictionary) -> Dictionary:
	const Fac := preload("res://scripts/world/facilities.gd")
	return Fac.update_fac_bullets(dt, state)