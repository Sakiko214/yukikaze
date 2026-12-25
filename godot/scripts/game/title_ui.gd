# title_ui.gd — TITLE SCREEN Control 移植（index.html 标题页 74-90 + 按钮接线 12191-12204
# + gameOpts/localStorage 5600-5610 当前树实证）。
# 上游按钮：btnStart 雪风侦察模式（10000m+）→ setMode('recon')；btnFaf FAF 空战模式（低空）
# → setMode('faf')；btnBanshee 女妖观测 BANSHEE → setMode('recon', true)。
# 上游选项：optSens range 0.5-2.5 step 0.1 value 1；optVol range 0-1 step 0.05 value 0.6；
# optDiff select 简单/普通/困难；optHud checkbox checked；optInv checkbox。
# 持久化：ConfigFile user://yukikaze_opts.cfg 镜像 localStorage 'inkraid_opts' 键
# sens/vol/diff/hud/invertY（sens 载入钳制 0.5..2.5 —— 上游 5605 同律）。
# CJK：主题默认字体系统回退（U5 实证——hud_panel/tactical_overlay 同用
# get_theme_default_font()，CJK 字形经系统字体回退渲染）。
# 独立预览：YUKIKAZE_SHOT=<abs.png> / YUKIKAZE_SHOT_FRAMES=<n 默认 90> →
# 第 n 帧捕获视口存 PNG 并 quit(0)（standalone pattern，main.gd 集成单元再接线）。
extends Control

const MissionFlow := preload("res://scripts/game/mission_flow.gd")
const OPTS_PATH := "user://yukikaze_opts.cfg"

signal mode_start(mode: String, banshee: bool)
signal opts_changed(opts: Dictionary)

# Windows QoL 分辨率选择：索引 0 = 窗口默认（1152×648）；1-4 = 常见 Windows 分辨率。
const RES_ITEMS: Array = ["窗口默认", "1280×720", "1600×900", "1920×1080", "2560×1440"]
const RES_SIZES: Array = [Vector2i(1152, 648), Vector2i(1280, 720), Vector2i(1600, 900),
	Vector2i(1920, 1080), Vector2i(2560, 1440)]

var opts: Dictionary = {"sens": 1.0, "vol": 0.6, "diff": "normal", "hud": true, "invert_y": false, "res": 0}
var _shot_path := ""
var _shot_frames := -1
var _shot_pending := false

static func opts_load() -> Dictionary:
	var d := {"sens": 1.0, "vol": 0.6, "diff": "normal", "hud": true, "invert_y": false, "res": 0}
	var cf := ConfigFile.new()
	if cf.load(OPTS_PATH) == OK:
		d["sens"] = clampf(float(cf.get_value("opts", "sens", 1.0)), 0.5, 2.5)   # 上游 5605 钳制
		d["vol"] = clampf(float(cf.get_value("opts", "vol", 0.6)), 0.0, 1.0)
		var diff := str(cf.get_value("opts", "diff", "normal"))
		d["diff"] = diff if ["easy", "normal", "hard"].has(diff) else "normal"
		d["hud"] = bool(cf.get_value("opts", "hud", true))
		d["invert_y"] = bool(cf.get_value("opts", "invert_y", false))
		d["res"] = clampi(int(cf.get_value("opts", "res", 0)), 0, RES_SIZES.size() - 1)
	return d

static func opts_save(d: Dictionary) -> void:
	var cf := ConfigFile.new()
	cf.set_value("opts", "sens", clampf(float(d.get("sens", 1.0)), 0.5, 2.5))
	cf.set_value("opts", "vol", clampf(float(d.get("vol", 0.6)), 0.0, 1.0))
	cf.set_value("opts", "diff", str(d.get("diff", "normal")))
	cf.set_value("opts", "hud", bool(d.get("hud", true)))
	cf.set_value("opts", "invert_y", bool(d.get("invert_y", false)))
	cf.set_value("opts", "res", clampi(int(d.get("res", 0)), 0, RES_SIZES.size() - 1))
	cf.save(OPTS_PATH)

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	opts = opts_load()
	_build_ui()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("YUKIKAZE_SHOT="):
			_shot_path = a.substr("YUKIKAZE_SHOT=".length())
		elif a.begins_with("YUKIKAZE_SHOT_FRAMES="):
			_shot_frames = int(a.substr("YUKIKAZE_SHOT_FRAMES=".length()))
	if _shot_path != "":
		_shot_pending = true
		if _shot_frames <= 0:
			_shot_frames = 90

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.07, 0.06, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(box)
	var title := Label.new()
	title.text = "INKRAID // 雪风 YUKIKAZE"
	title.add_theme_font_size_override("font_size", 28)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := Label.new()
	sub.text = "标题界面 · 任务流程（状态机/选项持久化移植预览）"
	sub.add_theme_font_size_override("font_size", 13)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	var b_recon := Button.new()
	b_recon.text = "雪风侦察模式（10000m+）"
	b_recon.pressed.connect(func(): mode_start.emit("recon", false))
	box.add_child(b_recon)
	var b_faf := Button.new()
	b_faf.text = "FAF 空战模式（低空）"
	b_faf.pressed.connect(func(): mode_start.emit("faf", false))
	box.add_child(b_faf)
	var b_ban := Button.new()
	b_ban.text = "女妖观测 BANSHEE"
	b_ban.pressed.connect(func(): mode_start.emit("recon", true))   # 上游 setMode('recon', true)
	box.add_child(b_ban)
	var opt_box := VBoxContainer.new()
	box.add_child(opt_box)
	# 灵敏度 0.5-2.5 step 0.1
	var sens_row := HBoxContainer.new()
	opt_box.add_child(sens_row)
	sens_row.add_child(_lbl("鼠标灵敏度"))
	var sens := HSlider.new()
	sens.min_value = 0.5
	sens.max_value = 2.5
	sens.step = 0.1
	sens.custom_minimum_size = Vector2(140, 0)
	sens.value = float(opts["sens"])
	sens_row.add_child(sens)
	var sens_v := _lbl("%.1f" % float(opts["sens"]))
	sens_row.add_child(sens_v)
	sens.value_changed.connect(func(v: float):
		opts["sens"] = clampf(v, 0.5, 2.5)
		sens_v.text = "%.1f" % opts["sens"]
		_apply_opts())
	# 主音量 0-1 step 0.05
	var vol_row := HBoxContainer.new()
	opt_box.add_child(vol_row)
	vol_row.add_child(_lbl("主音量"))
	var vol := HSlider.new()
	vol.min_value = 0.0
	vol.max_value = 1.0
	vol.step = 0.05
	vol.custom_minimum_size = Vector2(120, 0)
	vol.value = float(opts["vol"])
	vol_row.add_child(vol)
	var vol_v := _lbl("%.2f" % float(opts["vol"]))
	vol_row.add_child(vol_v)
	vol.value_changed.connect(func(v: float):
		opts["vol"] = clampf(v, 0.0, 1.0)
		vol_v.text = "%.2f" % opts["vol"]
		_apply_opts())
	# 难度
	var diff_row := HBoxContainer.new()
	opt_box.add_child(diff_row)
	diff_row.add_child(_lbl("难度"))
	var diff := OptionButton.new()
	diff.add_item("简单")
	diff.add_item("普通")
	diff.add_item("困难")
	var di := ["easy", "normal", "hard"].find(str(opts["diff"]))
	diff.selected = maxi(0, di)
	diff_row.add_child(diff)
	diff.item_selected.connect(func(i: int):
		opts["diff"] = ["easy", "normal", "hard"][i]
		_apply_opts())
	# 分辨率（Windows QoL；窗口尺寸=选择值；全屏下挂起至退出全屏生效）
	var res_row := HBoxContainer.new()
	opt_box.add_child(res_row)
	res_row.add_child(_lbl("分辨率"))
	var res := OptionButton.new()
	for item_s in RES_ITEMS:
		res.add_item(str(item_s))
	res.selected = clampi(int(opts.get("res", 0)), 0, RES_SIZES.size() - 1)
	res_row.add_child(res)
	res.item_selected.connect(func(i: int):
		opts["res"] = i
		_apply_opts())
	# HUD / invertY
	var chk_row := HBoxContainer.new()
	opt_box.add_child(chk_row)
	var hud_chk := CheckButton.new()
	hud_chk.text = "HUD 显示"
	hud_chk.button_pressed = bool(opts["hud"])
	chk_row.add_child(hud_chk)
	hud_chk.toggled.connect(func(v: bool):
		opts["hud"] = v
		_apply_opts())
	var inv_chk := CheckButton.new()
	inv_chk.text = "鼠标反转 Y"
	inv_chk.button_pressed = bool(opts["invert_y"])
	chk_row.add_child(inv_chk)
	inv_chk.toggled.connect(func(v: bool):
		opts["invert_y"] = v
		_apply_opts())

func _lbl(s: String) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_size_override("font_size", 13)
	return l

func _apply_opts() -> void:
	opts_save(opts)
	opts_changed.emit(opts.duplicate())

func _process(_delta: float) -> void:
	if not _shot_pending:
		return
	_shot_frames -= 1
	if _shot_frames <= 0:
		_shot_pending = false
		_capture()

func _capture() -> void:
	# 延迟一帧确保控件已绘制
	await RenderingServer.frame_post_draw
	var vp := get_viewport()
	if vp == null:
		get_tree().quit()
		return
	var tex := vp.get_texture()
	if tex != null:
		var img := tex.get_image()
		if img != null:
			img.save_png(_shot_path)
			print("YUKIKAZE_SHOT_SAVED=", _shot_path)
	get_tree().quit()