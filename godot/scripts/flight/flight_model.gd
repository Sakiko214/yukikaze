# flight_model.gd — P1b：index.html 飞行速度积分闭包 + FL 常数 + P_SCALE 的 1:1 GDScript 移植。
# 纯逻辑静态类（无 Node 依赖），测试可确定性复放。
#
# 来源：gen_ref.js 闭包（index.html @ dcc3586，逐字提取）：
#   var THRUST_MIL = 7.84, THRUST_AB = 19.2, DRAG_K = 8.711e-5, V_MIN = 180, V_MAX = 480, V_MIN_GROUND = 0;
#   var _thrSmState = { faf: 0, rec: 0 };
#   function integrateFlightSpeed(dt, boost, v, o){ ... }
#   var FL = { ... };  var P_SCALE = 6;
# 全部算术为 double；运算顺序与 JS 源一致。
#
# 有记录的非 1:1 偏差（测试中性）：
#   1) JS `_thrSmState[o.smKey] || 0`（undefined→0）用 Dictionary.get(smKey, 0.0) 表达——
#      对本闭包的值域（number/undefined）逐位一致；NaN 在两侧都保持 NaN（真值）。
#   2) JS `o.engineOn === false` 用 Variant == false 表达（true/false 两值下逐位一致）。
#   3) JS `o.extraDrag || 0` / `o.gravAccel || 0` 用 get(..., 0.0) 表达（同上值域论证）。
#   4) FL 为只读常数快照（JS 侧 FL.assist 等运行时可变；移植层如需可变副本由调用方复制）。
#
# 平价验证：godot/tests/flight_test.gd —— 3 场景 × 301 步复放，|v − ref| < 1e-9 + 逐步平滑态平价。
extends RefCounted

# ---- 速度物理常数（源：THRUST_MIL 行，逐字对应） ----
const THRUST_MIL := 7.84
const THRUST_AB := 19.2
const DRAG_K := 8.711e-5
const V_MIN := 180.0
const V_MAX := 480.0
const V_MIN_GROUND := 0.0

# ---- 模型→世界缩放（源：var P_SCALE = 6;） ----
const P_SCALE := 6.0

# ---- FL 常数对象（源：var FL = {...}，逐字对应；JS 侧运行时可变，此处为只读快照） ----
const FL := {
	"pitchRate": 1.25,
	"rollRate": 2.6,
	"yawRate": 0.8,
	"speedMin": 180.0,
	"speedBase": 300.0,
	"speedAB": 470.0,
	"speedBrake": 220.0,
	"energy": 40.0,
	"ceil": 14000.0,
	"altHold": 10500.0,
	"floor": 1200.0,
	"assist": false,
}

# ---- 推力平滑状态（源：var _thrSmState = { faf: 0, rec: 0 };） ----
static var thr_sm_state := {"faf": 0.0, "rec": 0.0}

# 测试用：复位到声明初值（复放规则另需 _thrSmState[smKey] = 0，见 flight_test）。
static func reset_statics() -> void:
	thr_sm_state = {"faf": 0.0, "rec": 0.0}

# function clamp(v, a, b){ return v < a ? a : (v > b ? b : v); }（与 terrain.gd 同式）
static func _clamp(v: float, a: float, b: float) -> float:
	if v < a:
		return a
	if v > b:
		return b
	return v

# function integrateFlightSpeed(dt, boost, v, o){ ... }
# o 约定（与 index.html 调用方一致）：o.smKey 必填；o.engineOn/extraDrag/gravAccel/floor 可选。
# 返回 {v, thrustAccel, dragAccel, netAccel, sm}；副作用：thr_sm_state[o.smKey] = sm。
static func integrate_flight_speed(dt: float, boost: bool, v: float, o: Dictionary) -> Dictionary:
	var sm_key: String = o.get("smKey", "")
	# var sm = _thrSmState[o.smKey] || 0;
	var sm := float(thr_sm_state.get(sm_key, 0.0))
	# sm += ((boost ? 1 : 0) - sm) * Math.min(1, dt / 0.2);
	var target := 1.0 if boost else 0.0
	sm += (target - sm) * min(1.0, dt / 0.2)
	# _thrSmState[o.smKey] = sm;
	thr_sm_state[sm_key] = sm
	# var thrustAccel = o.engineOn === false ? 0 : (THRUST_MIL + (THRUST_AB - THRUST_MIL) * sm);
	var engine_on: Variant = o.get("engineOn", true)
	var thrust_accel := 0.0 if engine_on == false else (THRUST_MIL + (THRUST_AB - THRUST_MIL) * sm)
	# var dragAccel = DRAG_K * v * v + (o.extraDrag || 0);
	var extra_drag := float(o.get("extraDrag", 0.0))
	var drag_accel := DRAG_K * v * v + extra_drag
	# var netAccel = thrustAccel - dragAccel + (o.gravAccel || 0);
	var grav_accel := float(o.get("gravAccel", 0.0))
	var net_accel := thrust_accel - drag_accel + grav_accel
	# var nv = v + netAccel * dt;
	var nv := v + net_accel * dt
	# var floor = o.floor !== undefined ? o.floor : V_MIN;
	var floor_v: Variant = o.get("floor", null)
	var floor_val := V_MIN if floor_v == null else float(floor_v)
	# return { v: clamp(nv, floor, V_MAX), thrustAccel, dragAccel, netAccel, sm };
	return {
		"v": _clamp(nv, floor_val, V_MAX),
		"thrustAccel": thrust_accel,
		"dragAccel": drag_accel,
		"netAccel": net_accel,
		"sm": sm,
	}
