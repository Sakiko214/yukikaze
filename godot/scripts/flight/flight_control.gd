# flight_control.gd — P2a-3：RECON 飞行控制律 1:1 移植（可飞场景核心）。
# 源锚点（当前树 index.html，行号随上游漂移以 grep 为准）：
#   · updatePlayer RECON 分支（"function updatePlayer" 后 ~5866-5940）：输入映射、
#     localRot 姿态律（pitch=QX×FL.pitchRate、roll=QZ×FL.rollRate、yaw=QY×FL.yawRate）、
#     四元数守卫（|q|∉[0.9,1.1] 或非有限 → identity）、速度积分
#     （dts2=min(dt,0.05)、smKey='rec'、floor=V_MIN、extraDrag=3·|pit|+(pod?1.5)、
#     gravAccel=-f.y·9.8）、位置推进、高度上限软夹（FL.ceil）。
#   · updateTerrainGuard（~10533-10570）：ra=clearY、altWarn=clearY<80、
#     clearY<0 → y=ground+60 + localRot(QX,0.55)；clearY<45 持续 3s → y=ground+55
#     + localRot(QX,0.5)；否则 lowT=0。
#   · assistLevel（~6545）：水平前向分量 >0.15 时以 atan2 求 pitch/roll 误差，
#     localRot(-err·min(1,rate))；RECON 分支 rate=2.2·dt（pod.cam 时 2.6·dt，本移植取
#     非 pod 路径）。
#   · MAX_PITCH_RATE/MAX_ROLL_RATE（~11762：1.15/2.9）为 FAF 满杆角速度常数；
#     RECON 分支实际使用 FL.pitchRate/FL.rollRate——两者均移植并记录。
#
# 偏差记录（相对上游 RECON 分支）：
#   1) brake 阻力项：上游 RECON 的 extraDrag 无 brake 项（FAF 分支才有 +6），
#      本移植加入 (brake?6:0) 使"刹车减速"行为成立（任务规格 (e)）。
#   2) joy.dy/joy.dx 模拟摇杆输入省略（held 字典为数字键态）；上游 +joy.dy 项缺失。
#   3) pod.cam 分支（W/S 调镜头、Q/E 平移）不在本移植范围（P2a-2/P3 吊舱单元）。
#   4) rescueT/雪风(yuki)/autorun 接管分支不在本移植范围。
#   5) real_t 单精度：上游 float64，容差 ~1e-6 级（测试采用合理容差）。
#
# 状态字典契约（注入并可变）：
#   pos: Vector3, quat: Quaternion, speed: float, ab: bool, brake: bool,
#   vel: Vector3, ra: float（AGL）, alt_warn: bool, low_t: float
extends RefCounted

const FlightModel := preload("res://scripts/flight/flight_model.gd")
const TerrainMod := preload("res://scripts/flight/terrain.gd")

# FAF 满杆角速度常数（index.html 11762）；RECON 实际用 FL.*Rate（见上）。
const MAX_ROLL_RATE := 2.9
const MAX_PITCH_RATE := 1.15

const QX := Vector3(1.0, 0.0, 0.0)
const QY := Vector3(0.0, 1.0, 0.0)
const QZ := Vector3(0.0, 0.0, 1.0)

static func make_initial(pos := Vector3(0.0, 10500.0, 0.0), speed := 320.0) -> Dictionary:
	return {
		"pos": pos, "quat": Quaternion.IDENTITY, "speed": speed,
		"ab": false, "brake": false, "vel": Vector3.ZERO,
		"ra": pos.y - TerrainMod.terrain_height_at(pos.x, pos.z),
		"alt_warn": false, "low_t": 0.0,
	}

static func _quat_axis_angle(axis: Vector3, ang: float) -> Quaternion:
	var h := ang * 0.5
	var s := sin(h)
	return Quaternion(axis.x * s, axis.y * s, axis.z * s, cos(h))

# 上游 localRot：_qTmp.setFromAxisAngle(axis, ang); player.q.multiply(_qTmp).normalize()
static func _local_rot(st: Dictionary, axis: Vector3, ang: float) -> void:
	var q: Quaternion = st["quat"]
	st["quat"] = (q * _quat_axis_angle(axis, ang)).normalized()

static func _forward(q: Quaternion) -> Vector3:
	return q * Vector3(0.0, 0.0, -1.0)

static func _right(q: Quaternion) -> Vector3:
	return q * Vector3(1.0, 0.0, 0.0)

# 上游 assistLevel(rate)（~6545）
static func _assist_level(st: Dictionary, rate: float) -> void:
	var f := _forward(st["quat"])
	var fl := sqrt(f.x * f.x + f.z * f.z)
	if fl > 0.15:
		var pitch_err := atan2(f.y, fl)
		var r := _right(st["quat"])
		var rh := sqrt(r.x * r.x + r.z * r.z)
		if rh > 0.15:
			var roll_err := atan2(r.y, rh)
			_local_rot(st, QX, -pitch_err * minf(1.0, rate))
			_local_rot(st, QZ, -roll_err * minf(1.0, rate))

## tick(dt, st, held, assist)：held = {action_name: bool}（InputBus held 态）。
static func tick(dt: float, st: Dictionary, held: Dictionary, assist: bool) -> void:
	# ---- 输入映射（RECON 分支；数字键态，joy 项省略见偏差 2） ----
	var ab: bool = held.get("afterburner", false)
	var brake: bool = held.get("brake", false)
	var pit := (1 if held.get("move_pitch_up", false) else 0) - (1 if held.get("move_pitch_down", false) else 0)
	var rol := (1 if held.get("move_roll_left", false) else 0) - (1 if held.get("move_roll_right", false) else 0)
	var yaw_in := (1 if held.get("yaw_left", false) else 0) - (1 if held.get("yaw_right", false) else 0)
	pit = clampf(float(pit), -1.0, 1.0)
	rol = clampf(float(rol), -1.0, 1.0)
	# ---- 姿态律（上游顺序：pitch QX → roll QZ → yaw QY → assist） ----
	if pit != 0.0:
		_local_rot(st, QX, pit * float(FlightModel.FL["pitchRate"]) * dt)
	if rol != 0.0:
		_local_rot(st, QZ, rol * float(FlightModel.FL["rollRate"]) * dt)
	if yaw_in != 0.0:
		_local_rot(st, QY, yaw_in * float(FlightModel.FL["yawRate"]) * dt)
	if assist:
		_assist_level(st, 2.2 * dt)
	# ---- 四元数守卫 ----
	var q: Quaternion = st["quat"]
	var ql := sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
	if not is_finite(ql) or ql < 0.9 or ql > 1.1:
		st["quat"] = Quaternion.IDENTITY
		q = Quaternion.IDENTITY
	# ---- 速度积分（dts2=min(dt,0.05)；偏差 1：brake +6 阻力项） ----
	var dts2 := minf(dt, 0.05)
	var f := _forward(q)
	var res: Dictionary = FlightModel.integrate_flight_speed(dts2, ab, float(st["speed"]), {
		"smKey": "rec",
		"extraDrag": 3.0 * absf(pit) + (6.0 if brake else 0.0),
		"gravAccel": -f.y * 9.8,
	})
	st["speed"] = float(res["v"])
	st["ab"] = ab
	st["brake"] = brake
	# ---- 位置推进 + 高度上限软夹 ----
	var pos: Vector3 = st["pos"]
	st["vel"] = f * float(st["speed"])
	pos = pos + st["vel"] * dt
	var ceil_y := float(FlightModel.FL["ceil"])
	if pos.y > ceil_y:
		pos.y = pos.y + (ceil_y - pos.y) * minf(1.0, 3.0 * dt)
	# ---- updateTerrainGuard ----
	var ground_y := TerrainMod.terrain_height_at(pos.x, pos.z)
	var clear_y := pos.y - ground_y
	st["ra"] = clear_y
	st["alt_warn"] = clear_y < 80.0
	if clear_y < 0.0:
		pos.y = ground_y + 60.0
		_local_rot(st, QX, 0.55)
		st["low_t"] = 0.0
	elif clear_y < 45.0:
		st["low_t"] = float(st.get("low_t", 0.0)) + dt
		if float(st["low_t"]) > 3.0:
			pos.y = ground_y + 55.0
			_local_rot(st, QX, 0.5)
			st["low_t"] = 0.0
	else:
		st["low_t"] = 0.0
	st["pos"] = pos