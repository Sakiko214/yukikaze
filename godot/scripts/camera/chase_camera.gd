# chase_camera.gd — P2a-2：updateCamera 的 recon 追尾分支（index.html 10244-10321）独立移植。
#
# 纯数学 RefCounted：无 Node 依赖、无场景树依赖，headless 可测。相机位置/FOV 为实例状态
# （对应 JS 的 camera.position / camera.fov 跨帧持久）。FAF 分支 / 吊舱下视 / 自由观察分支
# 不在本移植范围（recon 追尾即规格所指的 chase 逻辑）。
#
# 常量来源（当前树实证）：
#   CAM = { back: 90, up: 26, ahead: 190, fov: 62 }（index.html 10068）
#   lag = 0.2、tilt = 90（recon 分支字面量）；landscape：back ×1.12、FOV +5
#   shake ×0.6、加力抖动 0.22、巨型舰体推离半径 520、FOV 死区 0.05、FOV 平滑 dt×4
#   camera.up = normalize(lerp((0,1,0), 机体up, 0.3))；lookAt = pos + f×190 − 90ŷ
#
# update(dt, st) → Dictionary {position, basis, fov, up, target_position, look_target}
#   st: {pos: Vector3, quat: Quaternion, ab:=false, boost_t:=0.0, shake:=0.0,
#        landscape:=false, huges: Array[Vector3]}
#   basis*(0,0,-1) 指向 look_target（three Matrix4.lookAt 移植；相机 -Z 朝目标）。
extends RefCounted

const CAM_BACK := 90.0
const CAM_UP := 26.0
const CAM_AHEAD := 190.0
const CAM_FOV := 62.0
const CAM_LAG := 0.2
const CAM_TILT := 90.0
const UP_BLEND := 0.3
const LANDSCAPE_BACK_MUL := 1.12
const LANDSCAPE_FOV_ADD := 5.0
const AB_JITTER := 0.22
const SHAKE_SCALE := 0.6
const HUGE_RADIUS := 520.0
const FOV_EPS := 0.05
const FOV_SMOOTH := 4.0

var position := Vector3.ZERO
var fov := CAM_FOV
var _rng := 0x2545F491   # LCG 状态（Numerical Recipes 常量）

func _init(seed_value: int = 20261225) -> void:
	_rng = seed_value & 0x7FFFFFFF

# JS rand(-1,1) = -1 + Math.random()*2 → 可播种 LCG 等价（确定性，测试可复现）
func _rand_unit() -> float:
	_rng = (_rng * 1103515245 + 12345) & 0x7FFFFFFF
	return float(_rng) / float(0x7FFFFFFF) * 2.0 - 1.0

func update(dt: float, st: Dictionary) -> Dictionary:
	var q: Quaternion = st.get("quat", Quaternion.IDENTITY)
	var f: Vector3 = q * Vector3(0.0, 0.0, -1.0)       # playerForward()：(0,0,-1) applyQuaternion(q)
	var up_vec: Vector3 = q * Vector3(0.0, 1.0, 0.0)   # playerUpVec()
	var pos: Vector3 = st.get("pos", Vector3.ZERO)
	var landscape: bool = st.get("landscape", false)

	# 追尾目标：pos − f×back + up×ŷ；back *= landscape ? 1.12 : 1
	var back := CAM_BACK * (LANDSCAPE_BACK_MUL if landscape else 1.0)
	var target := pos - f * back + Vector3(0.0, CAM_UP, 0.0)
	var k := minf(1.0, dt / CAM_LAG)                   # 指数平滑滞后，不焊死
	position += (target - position) * k

	var shake := float(st.get("shake", 0.0))
	if shake > 0.0:
		position.x += _rand_unit() * shake * SHAKE_SCALE
		position.y += _rand_unit() * shake * SHAKE_SCALE
	if st.get("ab", false):                            # 加力：镜头极轻微高频抖动
		position.x += _rand_unit() * AB_JITTER
		position.y += _rand_unit() * AB_JITTER

	# FOV 目标 = fovBase + landscape?5:0 + 4×boostT；死区 0.05，平滑 dt×4
	var fov_t := CAM_FOV + (LANDSCAPE_FOV_ADD if landscape else 0.0) + 4.0 * float(st.get("boost_t", 0.0))
	if absf(fov - fov_t) > FOV_EPS:
		fov += (fov_t - fov) * minf(1.0, dt * FOV_SMOOTH)

	# 相机 up：世界上方向与机体 up 的 0.3 混合
	var cam_up := Vector3(0.0, 1.0, 0.0).lerp(up_vec, UP_BLEND).normalized()

	# 防穿模：贴近巨型舰体（huges）时把相机沿径向推到半径 520 球面
	for h in st.get("huges", []):
		var hu: Vector3 = h
		var d := position - hu
		var hud := d.length()
		if hud == 0.0:
			hud = 1.0                                  # JS：Math.sqrt(...) || 1
		if hud < HUGE_RADIUS:
			position = hu + d / hud * HUGE_RADIUS

	var look_target := pos + f * CAM_AHEAD - Vector3(0.0, CAM_TILT, 0.0)   # 略俯地平线
	var basis := _look_at(position, look_target, cam_up)
	return {
		"position": position,
		"basis": basis,
		"fov": fov,
		"up": cam_up,
		"target_position": target,
		"look_target": look_target,
	}

# three r128 Matrix4.lookAt(eye, target, up) 移植：
#   z = eye−target（零 → (0,0,1)）normalize；x = up×z（零 → 微扰 z 再算）normalize；y = z×x。
# 列向量构 Basis → basis*(0,0,-1) = −z 轴 = 指向目标方向。
static func _look_at(eye: Vector3, target: Vector3, up: Vector3) -> Basis:
	var z := eye - target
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
	return Basis(x, y, z)
