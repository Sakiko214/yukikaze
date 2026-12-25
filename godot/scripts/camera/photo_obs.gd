# photo_obs.gd — W6(G4) 拍照/观察/追踪相机行为纯逻辑移植（上游 index.html）：
#   photoCam 10080/10090-10097 + updateSpecialCam 10231-10240 + KeyK 5713（screenshotDownload 10218-10230）、
#   obsCam 10081/10099-10118 + updateSpecialCam 10242-10252、
#   tgtCam 10121-10160 + updateTgtCam 10176-10216、互斥/恢复 camClearOther 10083-10088 + restoreCam 10089、
#   追尾优先级 updateCamera 10253-10255（updateSpecialCam 先于追尾；updateTgtCam 先于 photo/obs）。
# 纯数学 RefCounted：相机为注入字典 cam = {pos: Vector3, fov: float, quat: Quaternion, up: Vector3, look: Vector3}；
# 游戏状态为注入字典 st；事件（文本/截图请求/sfx）以数组返回，接线（main.gd 拥有者）后续消费。
class_name PhotoObs
extends RefCounted

# ---- 拍照律（上游 10231-10240）----
const PHOTO_ORBIT_R := 90.0
const PHOTO_ORBIT_H := 22.0
const PHOTO_LOOK_DY := 6.0
const PHOTO_RATE := 0.22            # ang += 0.22*dt
const PHOTO_FOV := 50.0
# ---- 观察律（上游 10242-10252）----
const OBS_R_BASE := 80.0
const OBS_R_ADD_MAX := 140.0
const OBS_R_K := 0.08
const OBS_H := 34.0
const OBS_RATE := 0.14              # gtime*0.14 环绕
const OBS_FOV := 46.0
# ---- 追踪律（上游 updateTgtCam 10176-10216）----
const TGT_BACK := 90.0
const TGT_SIDE := 60.0
const TGT_UP := 28.0
const TGT_ZOOM_REF_FOV := 45.0
const TGT_ZOOM_MIN_FOV := 18.0
const TGT_FOV_NEAR := 45.0
const TGT_FOV_FAR_MIN := 20.0
const TGT_FOV_RANGE := 27000.0
const TGT_FOV_KNEE := 8000.0
const TGT_RANGE := 45000.0
const TGT_CONE_DOT := 0.5
const TGT_BLEND_RATE := 5.0
const TGT_FOV_RATE := 3.0
const TGT_POS_RATE := 4.0
const TGT_SAFE_R := 40.0
const TGT_GROUND_CLEAR := 15.0
const TGT_LOOK_SLERP := 6.0
# ---- 恢复/互斥（上游 restoreCam / CAM 62）----
const CAM_FOV := 62.0
const FOV_EPS := 0.05
const FOV_EPS_TGT := 0.01

var photo_on := false
var photo_ang := 0.0
var obs_on := false
var obs_tgt: Dictionary = {}
var tgt_on := false
var tgt: Dictionary = {}
var tgt_blend := 0.0
var tgt_fov := TGT_FOV_NEAR

# ---- 相机朝向：camera -Z 指向 target 的四元数（确定性相机约定，免 looking_at 约定歧义）----
static func _look_quat(pos: Vector3, target: Vector3, up: Vector3 = Vector3(0, 1, 0)) -> Quaternion:
	var z_axis := (pos - target).normalized()
	if z_axis.length_squared() < 1e-12:
		z_axis = Vector3(0, 0, 1)
	var x_axis := up.cross(z_axis)
	if x_axis.length_squared() < 1e-12:
		x_axis = Vector3(1, 0, 0).cross(z_axis)
	x_axis = x_axis.normalized()
	var y_axis := z_axis.cross(x_axis)
	return Quaternion(Basis(x_axis, y_axis, z_axis))

static func _fov_smooth(cur: float, target_fov: float, dt: float, rate: float, eps: float) -> float:
	if absf(cur - target_fov) > eps:
		return cur + (target_fov - cur) * minf(1.0, dt * rate)
	return cur

func _player(st: Dictionary) -> Dictionary:
	return st.get("player", {})

func _force_off_tgt(reason: String, events: Array) -> void:
	if not tgt_on:
		return
	tgt_on = false
	events.append({"kind": "text",
		"text": "TARGET CAM OFF" + (" // " + reason if reason != "" else ""), "color": "hud"})

func _clear_other(st: Dictionary) -> void:
	# 上游 camClearOther 10083-10088：清自由观察/开镜/吊舱相机 + 全部 held 键
	st["faf_look_on"] = false
	st["faf_zoom_held"] = false
	st["pod_cam"] = false
	st["keys"] = {}

func _restore_cam(cam: Dictionary) -> void:
	cam["fov"] = CAM_FOV

# ---- 观察目标选择（上游 obsPickTarget 10099-10105）----
func obs_pick(st: Dictionary) -> Dictionary:
	var t: Dictionary = st.get("msl_target", {})
	if not t.is_empty() and bool(t.get("alive", false)) and not bool(t.get("fake", false)):
		return t
	for key in ["special_jam", "banshee", "bg_banshee"]:
		var e: Dictionary = st.get(key, {})
		if not e.is_empty() and bool(e.get("alive", false)):
			return e
	return {}

# ---- 追踪目标选择（上游 tgtCamPick 10122-10138：锁定 > 前方锥内最近）----
func tgt_pick(st: Dictionary) -> Dictionary:
	var mt: Dictionary = st.get("msl_target", {})
	if not mt.is_empty() and bool(mt.get("alive", false)) and float(mt.get("dying", 0.0)) <= 0.0:
		return mt
	var pl: Dictionary = _player(st)
	var f: Vector3 = pl.get("fwd", Vector3(0, 0, -1))
	var best: Dictionary = {}
	var bs := 1e18
	for key in ["enemies", "friendlies"]:
		for e in st.get(key, []):
			if key == "enemies" and (not bool(e.get("alive", false)) or float(e.get("dying", 0.0)) > 0.0):
				continue
			if key == "friendlies" and not bool(e.get("alive", false)):
				continue
			var d3 := Vector3(float(e.get("x", 0.0)) - float(pl.get("x", 0.0)),
				float(e.get("y", 0.0)) - float(pl.get("y", 0.0)),
				float(e.get("z", 0.0)) - float(pl.get("z", 0.0)))
			var d := maxf(d3.length(), 1.0)
			if d > TGT_RANGE:
				continue
			var dot := d3.dot(f) / d
			if dot < TGT_CONE_DOT:
				continue
			var s := d / (0.5 + dot)
			if s < bs:
				bs = s
				best = e
	var sj: Dictionary = st.get("special_jam", {})
	if not sj.is_empty() and bool(sj.get("alive", false)):
		var d3 := Vector3(float(sj.get("x", 0.0)) - float(pl.get("x", 0.0)),
			float(sj.get("y", 0.0)) - float(pl.get("y", 0.0)),
			float(sj.get("z", 0.0)) - float(pl.get("z", 0.0)))
		var d := maxf(d3.length(), 1.0)
		if d <= TGT_RANGE and d3.dot(f) / d >= TGT_CONE_DOT:
			var s := d / (0.5 + d3.dot(f) / d)
			if s < bs:
				best = sj
	return best

# ---- 模式切换（互斥 + 恢复）----
func toggle_photo(st: Dictionary, cam: Dictionary) -> Array:
	var events: Array = []
	_force_off_tgt("拍照模式", events)
	photo_on = not photo_on
	obs_on = false
	if photo_on:
		_clear_other(st)
		var pl := _player(st)
		photo_ang = atan2(float(cam.get("pos", Vector3.ZERO).x) - float(pl.get("x", 0.0)),
			float(cam.get("pos", Vector3.ZERO).z) - float(pl.get("z", 0.0)))
		events.append({"kind": "text", "text": "拍照模式 // 环绕镜头 · K 截图", "color": "hudAmber"})
	else:
		_restore_cam(cam)
		events.append({"kind": "text", "text": "拍照模式退出", "color": "hudAmber"})
	events.append({"kind": "sfx", "name": "lock"})
	return events

func toggle_obs(st: Dictionary, cam: Dictionary) -> Array:
	var events: Array = []
	_force_off_tgt("观察模式", events)
	obs_on = not obs_on
	photo_on = false
	if obs_on:
		_clear_other(st)
		obs_tgt = obs_pick(st)
		if obs_tgt.is_empty():
			obs_on = false
			events.append({"kind": "text", "text": "无观察目标", "color": "hudAmber"})
		else:
			events.append({"kind": "text",
				"text": "观察 " + String(obs_tgt.get("type", "目标")) + " // 再按 O 返回",
				"color": "hudAmber"})
	else:
		_restore_cam(cam)
	events.append({"kind": "sfx", "name": "lock"})
	return events

func toggle_tgt(st: Dictionary, cam: Dictionary) -> Array:
	var events: Array = []
	var pl := _player(st)
	if String(st.get("state", "")) != "playing" or not bool(pl.get("alive", true)):
		return events
	tgt_on = not tgt_on
	if tgt_on:
		tgt = tgt_pick(st)
		if tgt.is_empty():
			tgt_on = false
			events.append({"kind": "text", "text": "无追踪目标 // 前方锥内无 FAF/JAM", "color": "hudAmber"})
			return events
		st["faf_look_on"] = false
		st["faf_zoom_held"] = false
		st["faf_zoom_t"] = 0.0
		photo_on = false
		obs_on = false
		if bool(st.get("pod_on", false)) or bool(st.get("pod_cam", false)):
			st["pod_on"] = false
			st["pod_cam"] = false
		tgt_blend = 0.0
		tgt_fov = float(cam.get("fov", TGT_FOV_NEAR))
		events.append({"kind": "text", "text": "TARGET CAM ON // " + _type_label(tgt), "color": "teal"})
	else:
		events.append({"kind": "text", "text": "TARGET CAM OFF // 追尾视角", "color": "hud"})
	events.append({"kind": "sfx", "name": "lock"})
	return events

static func _type_label(t: Dictionary) -> String:
	if t.is_empty():
		return "目标"
	if bool(t.get("special", false)):
		return "SPECIAL JAM"
	if bool(t.get("mimic", false)):
		return "UNKNOWN / MIMIC"
	if t.has("kind"):
		return ("JAM " if String(t.get("faction", "")) == "JAM" else "FAF ") + String(t.get("kind", ""))
	if String(t.get("ai", "")) == "jam":
		return "JAM"
	if String(t.get("type", "")) == "faf" or String(t.get("faction", "")) == "FAF":
		return "FAF"
	return String(t.get("type", "目标")).to_upper()

# ---- 追踪相机（上游 updateTgtCam；返回是否接管）----
func _update_tgt(st: Dictionary, cam: Dictionary, dt: float, events: Array) -> bool:
	if not tgt_on or tgt.is_empty():
		return false
	var t := tgt
	if not bool(t.get("alive", false)) or float(t.get("dying", 0.0)) > 0.0:
		var nxt := tgt_pick(st)
		if not nxt.is_empty():
			tgt = nxt
			tgt_blend = 0.0
			events.append({"kind": "text", "text": "目标丢失 // 切换下一目标", "color": "hudAmber"})
		else:
			_force_off_tgt("目标丢失", events)
			return false
		t = tgt
	var pl := _player(st)
	var d3 := Vector3(float(t.get("x", 0.0)) - float(pl.get("x", 0.0)),
		float(t.get("y", 0.0)) - float(pl.get("y", 0.0)),
		float(t.get("z", 0.0)) - float(pl.get("z", 0.0)))
	var dist := maxf(d3.length(), 1.0)
	if dist > TGT_RANGE:
		_force_off_tgt("目标超出 45km", events)
		return false
	tgt_blend += (1.0 - tgt_blend) * minf(1.0, dt * TGT_BLEND_RATE)
	var fov_t: float = TGT_FOV_NEAR if dist <= TGT_FOV_KNEE else clamp(
		TGT_FOV_NEAR - (dist - TGT_FOV_KNEE) / TGT_FOV_RANGE * 25.0, TGT_FOV_FAR_MIN, TGT_FOV_NEAR)
	tgt_fov += (fov_t - tgt_fov) * minf(1.0, dt * TGT_FOV_RATE)
	var zoom_k := TGT_ZOOM_REF_FOV / maxf(TGT_ZOOM_MIN_FOV, tgt_fov)
	var f: Vector3 = pl.get("fwd", Vector3(0, 0, -1))
	var r: Vector3 = pl.get("right", Vector3(1, 0, 0))
	var anchor := Vector3(float(pl.get("x", 0.0)) - f.x * TGT_BACK * zoom_k + r.x * TGT_SIDE * zoom_k,
		float(pl.get("y", 0.0)) + TGT_UP * zoom_k,
		float(pl.get("z", 0.0)) - f.z * TGT_BACK * zoom_k + r.z * TGT_SIDE * zoom_k)
	var k := minf(1.0, dt * TGT_POS_RATE)
	var cpos: Vector3 = cam.get("pos", Vector3.ZERO)
	cpos = Vector3(cpos.x + (anchor.x - cpos.x) * k, cpos.y + (anchor.y - cpos.y) * k,
		cpos.z + (anchor.z - cpos.z) * k)
	# 防穿模：相对玩家安全半径 ≥40；离地 ≥15
	var cdx := cpos - Vector3(float(pl.get("x", 0.0)), float(pl.get("y", 0.0)), float(pl.get("z", 0.0)))
	var cd := maxf(cdx.length(), 1.0)
	if cd < TGT_SAFE_R:
		cpos = Vector3(float(pl.get("x", 0.0)), float(pl.get("y", 0.0)), float(pl.get("z", 0.0))) + cdx / cd * TGT_SAFE_R
	var tfn: Callable = st.get("terrain_height_fn", Callable())
	if tfn.is_valid():
		var gh := float(tfn.call(cpos.x, cpos.z))
		if cpos.y < gh + TGT_GROUND_CLEAR:
			cpos.y = gh + TGT_GROUND_CLEAR
	cam["pos"] = cpos
	cam["up"] = Vector3(0, 1, 0)
	cam["look"] = Vector3(float(t.get("x", 0.0)), float(t.get("y", 0.0)), float(t.get("z", 0.0)))
	var q_t := _look_quat(cpos, cam["look"])
	var q_c: Quaternion = cam.get("quat", q_t)
	cam["quat"] = q_c.slerp(q_t, minf(1.0, dt * TGT_LOOK_SLERP))
	cam["fov"] = _fov_smooth(float(cam.get("fov", tgt_fov)), tgt_fov, dt, TGT_FOV_RATE, FOV_EPS_TGT)
	return true

# ---- 每帧更新（优先级：tgt → photo → obs；均关时返回 false 交还追尾）----
func update(st: Dictionary, cam: Dictionary, dt: float, gtime: float) -> Array:
	var events: Array = []
	if _update_tgt(st, cam, dt, events):
		return events
	var pl := _player(st)
	if photo_on:
		photo_ang += PHOTO_RATE * dt
		var cpos := Vector3(float(pl.get("x", 0.0)) + sin(photo_ang) * PHOTO_ORBIT_R,
			float(pl.get("y", 0.0)) + PHOTO_ORBIT_H,
			float(pl.get("z", 0.0)) + cos(photo_ang) * PHOTO_ORBIT_R)
		cam["pos"] = cpos
		cam["up"] = Vector3(0, 1, 0)
		cam["look"] = Vector3(float(pl.get("x", 0.0)), float(pl.get("y", 0.0)) + PHOTO_LOOK_DY,
			float(pl.get("z", 0.0)))
		cam["quat"] = _look_quat(cpos, cam["look"])
		cam["fov"] = _fov_smooth(float(cam.get("fov", PHOTO_FOV)), PHOTO_FOV, dt, 4.0, FOV_EPS)
		return events
	if obs_on:
		var t := obs_tgt
		if t.is_empty() or not bool(t.get("alive", false)):
			obs_on = false
			_restore_cam(cam)
			return events
		var ddx := float(t.get("x", 0.0)) - float(pl.get("x", 0.0))
		var ddz := float(t.get("z", 0.0)) - float(pl.get("z", 0.0))
		var d := sqrt(ddx * ddx + ddz * ddz)
		var cam_r := OBS_R_BASE + minf(OBS_R_ADD_MAX, d * OBS_R_K)
		var cpos := Vector3(float(t.get("x", 0.0)) + sin(gtime * OBS_RATE) * cam_r,
			float(t.get("y", 0.0)) + OBS_H,
			float(t.get("z", 0.0)) + cos(gtime * OBS_RATE) * cam_r)
		cam["pos"] = cpos
		cam["up"] = Vector3(0, 1, 0)
		cam["look"] = Vector3(float(t.get("x", 0.0)), float(t.get("y", 0.0)), float(t.get("z", 0.0)))
		cam["quat"] = _look_quat(cpos, cam["look"])
		cam["fov"] = _fov_smooth(float(cam.get("fov", OBS_FOV)), OBS_FOV, dt, 4.0, FOV_EPS)
		return events
	return events

# ---- KeyK 截图请求（上游 5713 + screenshotDownload 10218-10230）----
func key_k(st: Dictionary, repeat: bool = false) -> Array:
	var events: Array = []
	if not photo_on or repeat:
		return events
	if String(st.get("state", "")) != "playing":
		return events
	events.append({"kind": "screenshot_request", "format": "png"})
	events.append({"kind": "text", "text": "截图已保存 PNG", "color": "hud"})
	events.append({"kind": "sfx", "name": "data"})
	return events

func reset_for_game() -> void:
	photo_on = false
	photo_ang = 0.0
	obs_on = false
	obs_tgt = {}
	tgt_on = false
	tgt = {}
	tgt_blend = 0.0
	tgt_fov = TGT_FOV_NEAR
