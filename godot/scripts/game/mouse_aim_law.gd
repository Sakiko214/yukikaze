# mouse_aim_law.gd — W15 鼠标瞄准律模块（index.html 当前锚点：mouseAim 定义 11753
# {on:true}（F 切换；关=指针释放，键盘/摇杆飞）/ F 键 5733-5736 / mousemove 处理器 5827-5843 /
# mouseFlightFrozen 5824 / resetMouseStick 5826 / pointerlock 律 5845-5856 /
# 常数 MOUSE_SENS 11741、STICK_HOLD_T 11743、CAM.fov 基 67、fafLook 灵敏度 0.0032）。
# 律逐字：
#   · 门：MODE==='faf' && state==='playing' && 指针锁定（plLocked）——否则不控制（HUD 提示点击锁定）；
#   · fafLook 分支优先：yaw −= movementX·0.0032·sens；pitch = clamp(pitch − movementY·0.0032·sens·invY, ±0.9)；
#   · frozen 集（5824）：photoCam.on ∨ obsCam.on ∨ fafLook.on ∨ pod.cam ∨ ¬mouseAim.on ∨ tgtCam.on
#     → 鼠标飞行输入冻结（mouseAim 关 = 键盘/摇杆飞）；
#   · 杆量律：g = sens × clamp(cam_fov/67, 0.5, 1)；rx += mx·0.0021·g；ry −= my·0.0021·g·invY；
#     钳 ±1；hold = STICK_HOLD_T 0.15（鼠标在动保持累计杆量不被衰减吃掉）；
#   · sens/invert 经 MouseLook.apply_look（钳制 0.5..2.5 + invert Y 翻转 y_dir）——与 faf_mode
#     .apply_mouse_look 同构，不二次翻转；
#   · pointerlock 律：解锁 → resetMouseStick（防粘杆）；锁定失败且 faf playing → 文本提示；
#     点击画布再锁条件 5854（faf ∧ playing ∧ ¬locked ∧ mouseAim.on）。
# 状态契约：state.mstick{rx,ry,x,y,hold} / state.cam.fov / state.faf_look{on,yaw,pitch} /
#   state.photo_cam/obs_cam/pod/tgt_cam / state.game_opts{sens,invert_y} / state.mouse_aim{on} /
#   state.mode / state.game_state。
class_name MouseAimLaw
extends RefCounted

const MouseLook := preload("res://scripts/input/mouse_look.gd")

const MOUSE_SENS := 0.0021
const LOOK_SENS := 0.0032
const STICK_HOLD_T := 0.15
const CAM_FOV_BASE := 67.0
const LOOK_PITCH_CLAMP := 0.9

static func toggle_mouse_aim(state: Dictionary) -> Dictionary:
	var ma: Dictionary = state.get("mouse_aim", {"on": true})
	state.mouse_aim = ma
	ma.on = not bool(ma.get("on", true))
	var on := bool(ma.on)
	return {
		"on": on,
		"text": "鼠标控制 ON // 指针锁定" if on else "鼠标控制 OFF // 键盘/摇杆飞行",
		"request_pointer_lock": on,   # 上游 5736：on 时请求指针锁定
	}

static func mouse_flight_frozen(state: Dictionary) -> bool:
	var ma: Dictionary = state.get("mouse_aim", {"on": true})
	return bool(state.get("photo_cam", {}).get("on", false)) \
		or bool(state.get("obs_cam", {}).get("on", false)) \
		or bool(state.get("faf_look", {}).get("on", false)) \
		or bool(state.get("pod", {}).get("cam", false)) \
		or not bool(ma.get("on", true)) \
		or bool(state.get("tgt_cam", {}).get("on", false))

static func reset_mouse_aim(state: Dictionary) -> void:
	# 上游 resetMouseStick（5826）
	state.mstick = { "rx": 0.0, "ry": 0.0, "x": 0.0, "y": 0.0, "hold": 0.0 }

static func apply_mouse_aim(state: Dictionary, mouse_delta: Vector2, locked: bool,
		mode: String, game_state: String) -> Dictionary:
	var ev := {"gated": "", "frozen": false, "look": false, "delta_rx": 0.0, "delta_ry": 0.0,
		"rx": 0.0, "ry": 0.0, "hold": 0.0, "yaw": 0.0, "pitch": 0.0}
	if str(mode) != "faf" or str(game_state) != "playing":
		ev.gated = "mode"
		return ev
	if not locked:
		ev.gated = "unlocked"
		return ev
	var go: Dictionary = state.get("game_opts", {"sens": 1.0, "invert_y": false})
	var sens := float(go.get("sens", 1.0))
	var inv_y := bool(go.get("invert_y", false))
	var fl: Dictionary = state.get("faf_look", {"on": false, "yaw": 0.0, "pitch": 0.0})
	state.faf_look = fl
	if bool(fl.on):
		# 自由观察分支（5831-5838）：优先于 frozen 集
		var gf := sens
		fl.yaw = float(fl.yaw) - float(mouse_delta.x) * LOOK_SENS * gf
		fl.pitch = clampf(float(fl.pitch) - float(mouse_delta.y) * LOOK_SENS * gf
			* (-1.0 if inv_y else 1.0), -LOOK_PITCH_CLAMP, LOOK_PITCH_CLAMP)
		ev.look = true
		ev.yaw = float(fl.yaw)
		ev.pitch = float(fl.pitch)
		return ev
	if mouse_flight_frozen(state):
		ev.frozen = true
		return ev
	# 杆量律（5839-5842）：sens/invert 经 MouseLook.apply_look，再乘 FOV 比例
	var scaled := MouseLook.apply_look(mouse_delta, sens, inv_y)
	var cam: Dictionary = state.get("cam", {"fov": CAM_FOV_BASE})
	var g := clampf(float(cam.get("fov", CAM_FOV_BASE)) / CAM_FOV_BASE, 0.5, 1.0)
	var ms: Dictionary = state.get("mstick", {"rx": 0.0, "ry": 0.0, "x": 0.0, "y": 0.0, "hold": 0.0})
	state.mstick = ms
	var drx := float(scaled.x) * MOUSE_SENS * g
	var dry := float(scaled.y) * MOUSE_SENS * g
	ms.rx = clampf(float(ms.rx) + drx, -1.0, 1.0)
	ms.ry = clampf(float(ms.ry) - dry, -1.0, 1.0)
	ms.hold = STICK_HOLD_T
	ev.delta_rx = drx
	ev.delta_ry = dry
	ev.rx = float(ms.rx)
	ev.ry = float(ms.ry)
	ev.hold = STICK_HOLD_T
	return ev

# pointerlock 律（5845-5856）：解锁→reset；失败→文本；点击再锁条件
static func pointerlock_law(state: Dictionary, locked: bool, lock_error: bool,
		click: bool, mode: String, game_state: String) -> Dictionary:
	var ev := {"reset": false, "text": "", "request_lock": false}
	if not locked:
		reset_mouse_aim(state)
		ev.reset = true
		if lock_error and str(mode) == "faf" and str(game_state) == "playing":
			ev.text = "指针锁定失败 // 点击画布重试"
	if click:
		var ma: Dictionary = state.get("mouse_aim", {"on": true})
		if str(mode) == "faf" and str(game_state) == "playing" and bool(ma.get("on", true)):
			ev.request_lock = true
	return ev