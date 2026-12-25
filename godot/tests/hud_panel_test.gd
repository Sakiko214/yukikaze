# hud_panel_test.gd — P2b-U5：HudPanel 变换层断言（headless；_draw 不保证运行，仅测纯函数层）+
# 节点构建无崩溃。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/hud_panel_test.gd
# (a) 速度/ALT/航向格式化  (b) 条比例钳制  (c) 横幅按 warn 优先级选择（recon/faf 两套文案）
#  (d) 通信日志顺序/alpha 钳制（cap 由快照层负责，hud_data_test d1 已锁）
#  (e) 无线电行 alpha 数学 vs radio_bus 常数（slot 梯度 + 淡入）
#  (f) HudPanel 节点构建 + feed 无崩溃（含 RadioBus 注入）
# 退出码：全过 0，否则 1。
extends SceneTree

const HudDataS := preload("res://scripts/hud/hud_data.gd")
const HudPanelS := preload("res://scripts/hud/hud_panel.gd")
const RadioBusS := preload("res://scripts/radio/radio_bus.gd")

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	# 节点构建需 _ready 在首帧触发（SceneTree._init 时树未启动）→ 延到首帧
	process_frame.connect(_on_frame, CONNECT_ONE_SHOT)

func _on_frame() -> void:
	_t_f()
	print("hud_panel_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _t_a() -> void:
	# a1/a2/a6 走快照层（state 形态）；a3/a4/a5 直接喂 transform（快照形态）
	var D: Dictionary = HudDataS.build_hud_data({
		"player": { "x": 0.0, "y": 10500.0, "z": 0.0, "forward": { "x": 0.0, "y": 0.0, "z": -1.0 },
			"speed": 320.0, "hp": 80.0, "hpMax": 100.0, "shield": 30.0, "shieldMax": 50.0, "msl": 7 },
	})
	var T: Dictionary = HudPanelS.transform(D)
	_ck(str(T.spd_kmh_str) == "1152", "a1: 320 m/s → 1152 km/h (got %s)" % str(T.spd_kmh_str))
	_ck(str(T.alt_str) == "10500", "a2: alt 10500 (got %s)" % str(T.alt_str))
	var T2: Dictionary = HudPanelS.transform({ "heading": 42.3, "hpNum": 80, "shdNum": 30, "msl": 7 })
	_ck(str(T2.heading_str) == "042", "a3: heading 42.3 → '042' (got %s)" % str(T2.heading_str))
	_ck(str(T2.hp_num) == "80" and str(T2.shd_num) == "30", "a4: hp/shd 数值串")
	_ck(str(T2.msl_str) == "7/12", "a5: msl 7/12 (got %s)" % str(T2.msl_str))
	_ck(str(T.flr_str) == "128/128", "a6: flares 默认 128 (got %s)" % str(T.flr_str))
	print("observed a: spd=", T.spd_kmh_str, " alt=", T.alt_str, " hdg=", T.heading_str)

func _t_b() -> void:
	var T: Dictionary = HudPanelS.transform({
		"hp": 1.4, "hpNum": 140, "shd": -0.2, "shdNum": -20, "gunHeat": 2.0,
		"flareCd": 0.6, "flareCdMax": 0.3, "mslReady": 3.0, "msl": 12, "mslMax": 12,
	})
	_ck(float(T.hp_frac) == 1.0, "b1: hp 1.4 钳 1.0 (got %s)" % str(T.hp_frac))
	_ck(float(T.shd_frac) == 0.0, "b2: shd -0.2 钳 0.0 (got %s)" % str(T.shd_frac))
	_ck(float(T.gun_heat_frac) == 1.0, "b3: gunHeat 2.0 钳 1.0")
	_ck(float(T.flr_cd_frac) == 0.0, "b4: flareCd 0.6/0.3 → cd_frac 0 (got %s)" % str(T.flr_cd_frac))
	_ck(float(T.msl_ready_frac) == 1.0, "b5: mslReady 3.0 钳 1.0")
	_ck(bool(T.msl_reload_ring) == false, "b6: msl=mslMax → 无装填环")
	var T2: Dictionary = HudPanelS.transform({ "mslReady": 0.5, "msl": 3, "mslMax": 12 })
	_ck(bool(T2.msl_reload_ring) == true, "b7: msl<max 且 ready>0 → 装填环")
	var T3: Dictionary = HudPanelS.transform({ "flareCd": 0.0, "flareCdMax": 0.3 })
	_ck(float(T3.flr_cd_frac) == 1.0, "b8: flareCd 0 → cd_frac 1")

func _t_c() -> void:
	var base := { "player": { "x": 0.0, "y": 10500.0, "z": 0.0, "forward": { "x": 0.0, "y": 0.0, "z": -1.0 } } }
	var Tm: Dictionary = HudPanelS.transform(Dictionary(base).duplicate(true).merged({ "warn": "missile" }))
	_ck(str(Tm.warn_text) == "!! MISSILE WARNING !!" and str(Tm.warn_col) == "red", "c1: missile 横幅")
	var Tl: Dictionary = HudPanelS.transform(Dictionary(base).duplicate(true).merged({ "warn": "lock" }))
	_ck(str(Tl.warn_text) == "!! LOCK !!", "c2: lock 横幅")
	var Ta: Dictionary = HudPanelS.transform(Dictionary(base).duplicate(true).merged({ "warn": "alt" }))
	_ck(str(Ta.warn_text) == "!! ALT WARNING !!" and str(Ta.warn_col) == "amber", "c3: alt 横幅 amber")
	var Tn: Dictionary = HudPanelS.transform(Dictionary(base).duplicate(true).merged({ "warn": "none" }))
	_ck(str(Tn.warn_text) == "", "c4: none 无横幅")
	# recon 文案
	var Tr: Dictionary = HudPanelS.transform(Dictionary(base).duplicate(true).merged({
		"data": 42.0, "missionT": 250.0, "scanDone": 4, "scanTotal": 12 }))
	_ck(str(Tr.mission_title) == "RECON // 侦察观测", "c5: recon 标题")
	_ck(str(Tr.mission_left) == "DATA 42", "c6: DATA 42 (got %s)" % str(Tr.mission_left))
	_ck(str(Tr.mission_right) == "T-4:10", "c7: T-4:10 (got %s)" % str(Tr.mission_right))
	_ck(str(Tr.mission_sub) == "SCAN 4/12", "c8: SCAN 4/12")
	# faf 文案
	var Tf: Dictionary = HudPanelS.transform(Dictionary(base).duplicate(true).merged({
		"mode": "faf", "data": 900.0, "kills": 6, "radar": { "fafN": 4, "jamN": 3 } }))
	_ck(str(Tf.mission_title) == "FAF // 低空空战 450~1050", "c9: faf 标题")
	_ck(str(Tf.mission_left) == "SCORE 900", "c10: SCORE 900")
	_ck(str(Tf.mission_right) == "KILLS 6", "c11: KILLS 6")
	_ck(str(Tf.mission_sub) == "FAF 4 · JAM 3", "c12: FAF 4 · JAM 3")
	print("observed c: recon=", Tr.mission_left, " ", Tr.mission_right, " | faf=", Tf.mission_left, " ", Tf.mission_right)

func _t_d() -> void:
	var T: Dictionary = HudPanelS.transform({
		"log": [
			{ "text": "a", "warn": false, "life": 0.5 },
			{ "text": "b", "warn": true, "life": 1.7 },
			{ "text": "c", "warn": false, "life": -0.3 },
		],
	})
	var ll: Array = T.log_lines
	_ck(ll.size() == 3, "d1: 三行透传 (got %d)" % ll.size())
	_ck(str(ll[0].text) == "a" and str(ll[1].text) == "b" and str(ll[2].text) == "c", "d2: 顺序保持")
	_ck(abs(float(ll[0].alpha) - 0.5) < 1e-9, "d3: life 0.5 → alpha 0.5")
	_ck(abs(float(ll[1].alpha) - 1.0) < 1e-9, "d4: life 1.7 钳 1.0")
	_ck(abs(float(ll[2].alpha) - 0.0) < 1e-9, "d5: life -0.3 钳 0.0")
	_ck(bool(ll[1].warn) == true and bool(ll[0].warn) == false, "d6: warn 透传")

func _t_e() -> void:
	var bus: RadioBus = RadioBusS.new()
	bus.seed_rng(42)
	bus.push("HQ", "first", "info")
	bus.tick(0.2)                                  # age 0.2 > FADE_IN 0.18 → 淡入完成
	bus.push("WSO", "second", "chat")
	bus.tick(0.25)                                 # age 0.25 > FADE_IN → 淡入完成
	var T: Dictionary = HudPanelS.transform({ "texts": [] }, bus)
	var rr: Array = T.radio_rows
	_ck(rr.size() == 2, "e1: 两行 (got %d)" % rr.size())
	# rows[0] 为旧行 → slot=1 → alpha = 1×(1−1×0.28)=0.72；rows[1] 新行 slot=0 → 1.0
	_ck(abs(float(rr[0].alpha) - (1.0 - 1.0 * 0.28)) < 1e-9, "e2: 旧行 slot 梯度 alpha 0.72 (got %s)" % str(rr[0].alpha))
	_ck(abs(float(rr[1].alpha) - 1.0) < 1e-9, "e3: 新行 alpha 1.0 (got %s)" % str(rr[1].alpha))
	_ck(str(rr[0].callsign) == "HQ" and str(rr[1].callsign) == "WSO", "e4: 呼号顺序")
	_ck(str(rr[0].kind) == "info" and str(rr[1].kind) == "chat", "e5: kind 透传（KIND_COLOR 映射在绘制层）")
	# 淡出：推进过 life → fade>0 → alpha<1
	var bus2: RadioBus = RadioBusS.new()
	bus2.seed_rng(7)
	bus2.push("B4", "fade-out test", "chat")
	var row0: Dictionary = bus2.rows[0]
	var life := float(row0.life)
	for i in range(int((life + 0.3) / 0.25) + 2):
		bus2.tick(0.25)
		if float(row0.fade) > 0.0:
			break
	var T2: Dictionary = HudPanelS.transform({ "texts": [] }, bus2)
	_ck(T2.radio_rows.size() == 1 and float(T2.radio_rows[0].alpha) < 1.0,
		"e6: 淡出中 alpha<1 (got %s)" % str(T2.radio_rows[0].alpha if T2.radio_rows.size() > 0 else "none"))
	print("observed e: alphas=", str(rr[0].alpha), " ", str(rr[1].alpha), " fadeout=", str(T2.radio_rows[0].alpha if T2.radio_rows.size() > 0 else -1.0))

func _t_f() -> void:
	var panel = HudPanelS.new()
	root.add_child(panel)
	var bus = RadioBusS.new()
	root.add_child(bus)
	bus.push("HQ", "probe line", "info")
	var D: Dictionary = HudDataS.build_hud_data({
		"player": { "x": 0.0, "y": 10500.0, "z": 0.0, "forward": { "x": 0.0, "y": 0.0, "z": -1.0 },
			"speed": 300.0, "hp": 90.0, "hpMax": 100.0 },
		"warn": "lock", "msl_target": { "alive": true, "type": "delta", "ai": "jam", "x": 900.0, "y": 10500.0, "z": -1200.0 },
		"lock_t": 1.0, "texts": [ { "str": "probe", "life": 0.7, "warn": false, "world": false } ],
	})
	panel.feed(D, bus)
	panel.feed(D, null)
	panel.feed({}, null)
	_ck(panel.get_child_count() >= 1, "f1: 根含 Control 子节点")
	print("observed f: panel children=", panel.get_child_count())
	root.remove_child(panel)
	panel.free()
	root.remove_child(bus)
	bus.free()