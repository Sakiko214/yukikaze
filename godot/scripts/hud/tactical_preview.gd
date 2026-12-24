# tactical_preview.gd — P2b-U6 独立预览场景：TacticalOverlay + 合成 HudData/相机基。
# 接触位置绕玩家慢速公转（yaw += dt×0.15）使截图捕捉运动；kill marks 计时递增；
# YUKIKAZE_SHOT / YUKIKAZE_SHOT_FRAMES 钩子复刻 main.gd 模式（读而未改）。
# 运行（窗口模式）：
#   godot.exe --path <godot> res://scenes/tactical_preview.tscn -- "YUKIKAZE_SHOT=<abs.png>" "YUKIKAZE_SHOT_FRAMES=120"
extends Node

const HudDataS := preload("res://scripts/hud/hud_data.gd")
const OverlayS := preload("res://scripts/hud/tactical_overlay.gd")

const SHOT_FRAMES_DEFAULT := 120
const ORBIT_RATE := 0.15          # rad/s 接触公转

var _overlay: Node = null
var _t := 0.0
var _shot_path := ""
var _shot_frames := 0
var _shot_pending := false

func _ready() -> void:
	_parse_args(OS.get_cmdline_user_args())
	_overlay = OverlayS.new()
	add_child(_overlay)
	_feed()

func _parse_args(args: PackedStringArray) -> void:
	for a in args:
		if a.begins_with("YUKIKAZE_SHOT="):
			_shot_path = a.substr("YUKIKAZE_SHOT=".length())
		elif a.begins_with("YUKIKAZE_SHOT_FRAMES="):
			_shot_frames = maxi(1, int(a.substr("YUKIKAZE_SHOT_FRAMES=".length())))
	if _shot_path != "":
		_shot_pending = true

func _process(delta: float) -> void:
	_t += delta
	_feed()
	if _shot_pending:
		_shot_frames -= 1
		if _shot_frames <= 0:
			_shot_pending = false
			await RenderingServer.frame_post_draw
			var vp := get_viewport()
			var tex := vp.get_texture()
			if tex:
				var img := tex.get_image()
				if img:
					img.save_png(_shot_path)
					print("YUKIKAZE_SHOT_SAVED=", _shot_path)
			get_tree().quit(0)

func _feed() -> void:
	var vp := get_viewport()
	var vw := vp.get_visible_rect().size.x if vp != null else 1152.0
	var vh := vp.get_visible_rect().size.y if vp != null else 648.0
	var px := 0.0
	var py := 10500.0
	var pz := 0.0
	var yaw0 := 0.0
	var cam := {
		"pos": { "x": px, "y": py, "z": pz },
		"forward": { "x": sin(yaw0), "y": 0.0, "z": -cos(yaw0) },
		"right": { "x": cos(yaw0), "y": 0.0, "z": sin(yaw0) },
		"up": { "x": 0.0, "y": 1.0, "z": 0.0 },
		"fov": 67.0,
	}
	# 5 接触：2 友军 + 2 JAM + 1 特殊 JAM，绕玩家公转（运动）
	var orbit := _t * ORBIT_RATE
	var contacts: Array = []
	var specs := [
		[3000.0, 0.3, "friend"], [4200.0, 2.2, "friend"],
		[6000.0, 1.1, "jam"], [9000.0, 3.6, "jam"], [12000.0, 5.0, "special"],
	]
	for s_v in specs:
		var s: Array = s_v
		var ang := float(s[1]) + orbit
		var rad := float(s[0])
		# 相机朝 -Z：接触偏置到相机前方（z<0），公转仅小幅摆动
		contacts.append({ "x": px + cos(ang) * rad * 0.5, "y": py - 200.0 + float(s[1]) * 40.0,
			"z": pz - rad * 0.7 + sin(ang) * rad * 0.3, "ai": "jam", "alive": true })
	var state := {
		"player": { "x": px, "y": py, "z": pz, "forward": cam.forward,
			"hp": 20.0, "hpMax": 100.0, "shield": 5.0, "shieldMax": 50.0,
			"speed": 320.0, "msl": 4, "scanDone": 5, "vx": 0.0, "vy": 0.0, "vz": -320.0,
			"_gLoad": 7.5,
			"scanTarget": contacts[2] },
		"mode": "recon",
		"friendlies": [ contacts[0], contacts[1] ],
		"enemies": [ contacts[2], contacts[3], contacts[4] ],
		"msl_target": contacts[2],
		"lock_t": 1.0,
		"radar": {},
		"env": { "interf": 0.6, "emp": 0.0 },
		"glitch": 0.0,
		"g": 7.5,
		"ewNear": true,
		"mask_agl": 800.0,
		"mask": 0.7,
		"mission_t": 200.0,
		"score": 77.0,
		"heading": 90.0,
		"texts": [ { "str": "扫描回传中 // 保持锥内", "life": 0.9, "warn": false, "world": false } ],
		"relay": { "dist": 4100.0, "bearing": 0.8 },
		"link": { "state": "BUFFER", "sig": 0.5, "node": "AWACS", "dB4": 9.0, "dAwacs": 700.0, "lostT": 0.0, "jammed": true },
		"wing_cmd": { "mode": "focus", "tgt": { "alive": true, "type": "delta" } },
		"combat_stats": { "shots": 210, "hits": 44, "kills": 6 },
	}
	var D: Dictionary = HudDataS.build_hud_data(state)
	var extras := {
		"cam": cam,
		"vp_w": vw,
		"vp_h": vh,
		"player": state.player,
		"scan_target": contacts[2],
		"scan_label": "JAM 机体",
		"lock_target": contacts[2],
		"kill_marks": [
			{ "x": px + 1500.0, "y": py - 100.0, "z": pz - 2500.0, "t": 0.4 + fmod(_t, 2.0), "label": "KILL" },
			{ "x": px - 900.0, "y": py - 50.0, "z": pz - 1600.0, "t": 1.2 + fmod(_t, 2.0), "label": "HIT" },
		],
		"world_texts": [
			{ "x": px + 700.0, "y": py + 40.0, "z": pz - 1800.0, "str": "DATA +12", "life": 0.8, "color": "cyan" },
		],
		"hurt_t": 0.3,
	}
	_overlay.feed(D, extras)