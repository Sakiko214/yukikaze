# hud_preview.gd — P2b-U5 独立预览场景：HudPanel + 合成快照循环（每 ~2s 换内容），
# 截图钩子复刻 main.gd 的 YUKIKAZE_SHOT / YUKIKAZE_SHOT_FRAMES 模式（读而未改 main.gd）。
# 运行（窗口模式）：
#   godot.exe --path <godot> res://scenes/hud_preview.tscn -- "YUKIKAZE_SHOT=<abs.png>" "YUKIKAZE_SHOT_FRAMES=150"
extends Node

const HudDataS := preload("res://scripts/hud/hud_data.gd")
const HudPanelS := preload("res://scripts/hud/hud_panel.gd")
const RadioBusS := preload("res://scripts/radio/radio_bus.gd")

const SHOT_FRAMES_DEFAULT := 150
const CYCLE_SEC := 2.0

var _panel: Node = null
var _bus: Node = null
var _t := 0.0
var _variant := -1
var _shot_path := ""
var _shot_frames := 0
var _shot_pending := false

func _ready() -> void:
	_parse_args(OS.get_cmdline_user_args())
	_bus = RadioBusS.new()
	add_child(_bus)
	_panel = HudPanelS.new()
	add_child(_panel)
	_feed_cycle(0)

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
	_bus.tick(delta)
	var v := int(_t / CYCLE_SEC) % 4
	if v != _variant:
		_feed_cycle(v)
	if _shot_pending:
		_shot_frames -= 1
		if _shot_frames <= 0:
			_shot_pending = false
			print("[dbg] t=", _t, " bus_rows=", _bus.rows.size(), " disp_rows=", _panel._display.radio_rows.size(), " variant=", _variant)
			await RenderingServer.frame_post_draw
			var vp := get_viewport()
			var tex := vp.get_texture()
			if tex:
				var img := tex.get_image()
				if img:
					img.save_png(_shot_path)
					print("YUKIKAZE_SHOT_SAVED=", _shot_path)
			get_tree().quit(0)

func _feed_cycle(v: int) -> void:
	_variant = v
	_panel.feed(HudDataS.build_hud_data(_synthetic(v)), _bus)

func _synthetic(v: int) -> Dictionary:
	var base := {
		"player": { "x": 0.0, "y": 10500.0, "z": 0.0, "forward": { "x": 0.0, "y": 0.0, "z": -1.0 },
			"hp": 80.0, "hpMax": 100.0, "shield": 30.0, "shieldMax": 50.0, "speed": 320.0,
			"msl": 7, "scanDone": 4, "gunHeat": 0.2, "vx": 0.0, "vy": 0.0, "vz": -320.0 },
		"mode": "recon",
		"mission_t": 250.0,
		"score": 42.0,
		"relay": { "dist": 6300.0, "bearing": 1.2 },
		"link": { "state": "BUFFER", "sig": 0.4, "node": "AWACS", "dB4": 12.0, "dAwacs": 900.0,
			"lostT": 0.0, "jammed": false },
		"env": { "interf": 0.0, "emp": 0.0 },
		"texts": [
			{ "str": "教学 // Tab 锁定 · J 导弹 · H 隐显 HUD", "life": 0.8, "warn": false, "world": false },
			{ "str": "BANSHEE 防空识别区 // 中继可用", "life": 0.6, "warn": true, "world": false },
		],
		"heading": 42.0,
	}
	match v:
		1:  # 来袭导弹 + 上传中
			base["missiles"] = [ { "hostile": true, "alive": true, "x": 200.0, "y": 10500.0, "z": -300.0 } ]
			base["uplink"] = "uploading"
			base["player"]["gunHeat"] = 0.85
			base["texts"] = [
				{ "str": "MISSILE WARNING // 导弹接近", "life": 0.9, "warn": true, "world": false },
				{ "str": "HQ // 数据链上传确认 +12", "life": 0.5, "warn": false, "world": false },
			]
			_bus.push("AWACS 预警机", "来袭导弹两枚，转向规避", "warn")
		2:  # FAF + 全权接管
			base["mode"] = "faf"
			base["kills"] = 6
			base["radar"] = { "fafN": 4, "jamN": 3 }
			base["autorun"] = { "on": true, "state": "PATROL", "authority": "YUKIKAZE", "maneuver": "-" }
			base["uplink"] = "slow"
			base["player"]["y"] = 600.0
			_bus.push("HQ 指挥中心", "FAF 中队进入空域", "info")
			_bus.push("僚机", "跟随编队，收到", "dim")
		3:  # 高度警告 + 雪风规避接管
			base["alt_warn"] = true
			base["player"]["y"] = 900.0
			base["yuki"] = { "active": true, "mode": "evade", "blend": 0.0 }
			base["uplink"] = "hold"
			base["texts"] = [
				{ "str": "地形警告 // AGL 拉起", "life": 0.9, "warn": true, "world": false },
			]
			_bus.push("YUKIKAZE 机载AI", "导弹威胁！执行最优规避机动", "warn")
		_:  # 巡航基线
			_bus.push("HQ 指挥中心", "雷达出现不明回波，注意甄别", "info")
	return base