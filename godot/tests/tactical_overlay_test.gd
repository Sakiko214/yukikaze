# tactical_overlay_test.gd — P2b-U6：纯变换层断言（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/tactical_overlay_test.gd
# (a) to_screen 手算坐标（中心/上/右/背后/深度边界）
# (b) blip 形状/配色 per kind
# (c) radar_xy 范围缩放（25000m→rr/2；50000m→钳制；yaw 旋转）
# (d) jam 门控/强度公式
# (e) kill mark 过期过滤
# (f) vignette alpha（低 HP 稳态 + hurt 叠加 + 钳制）
# (g) 节点构建 + feed 无崩溃（首帧后）
# 退出码：全过 0，否则 1。
extends SceneTree

const OverlayS := preload("res://scripts/hud/tactical_overlay.gd")
const HudDataS := preload("res://scripts/hud/hud_data.gd")

const CAM := {
	"pos": { "x": 0.0, "y": 0.0, "z": 0.0 },
	"forward": { "x": 0.0, "y": 0.0, "z": -1.0 },
	"right": { "x": 1.0, "y": 0.0, "z": 0.0 },
	"up": { "x": 0.0, "y": 1.0, "z": 0.0 },
	"fov": 60.0,
}
const T30 := 0.5773502691896257   # tan(30°)

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	_t_f()
	process_frame.connect(_on_frame, CONNECT_ONE_SHOT)

func _on_frame() -> void:
	_t_g()
	print("tactical_overlay_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _t_a() -> void:
	var c: Dictionary = OverlayS.to_screen({ "x": 0.0, "y": 0.0, "z": -100.0 }, CAM, 1000.0, 1000.0)
	_ck(bool(c.visible) and abs(float(c.x) - 500.0) < 1e-6 and abs(float(c.y) - 500.0) < 1e-6,
		"a1: 正前 100m → 中心 (500,500) (got %s,%s)" % [str(c.x), str(c.y)])
	var c2: Dictionary = OverlayS.to_screen({ "x": 0.0, "y": 100.0, "z": -100.0 }, CAM, 1000.0, 1000.0)
	var ey: float = (-((100.0 / 100.0) / T30) * 0.5 + 0.5) * 1000.0
	_ck(abs(float(c2.y) - ey) < 1e-6 and abs(float(c2.x) - 500.0) < 1e-6,
		"a2: 上 100m@100 → y=%.4f (got %s)" % [ey, str(c2.y)])
	var c3: Dictionary = OverlayS.to_screen({ "x": 100.0, "y": 0.0, "z": -100.0 }, CAM, 1000.0, 1000.0)
	var ex: float = (((100.0 / 100.0) / T30) * 0.5 + 0.5) * 1000.0
	_ck(abs(float(c3.x) - ex) < 1e-6,
		"a3: 右 100m@100 → x=%.4f (got %s)" % [ex, str(c3.x)])
	var c4: Dictionary = OverlayS.to_screen({ "x": 0.0, "y": 0.0, "z": 50.0 }, CAM, 1000.0, 1000.0)
	_ck(not bool(c4.visible) and bool(c4.behind), "a4: 相机背后 → behind")
	var c5: Dictionary = OverlayS.to_screen({ "x": 0.0, "y": 0.0, "z": -1.0 }, CAM, 1000.0, 1000.0)
	_ck(bool(c5.visible), "a5: depth==1.0 不判背后")
	var c6: Dictionary = OverlayS.to_screen({ "x": 0.0, "y": 0.0, "z": -100.0 }, CAM, 2000.0, 1000.0)
	_ck(abs(float(c6.x) - 1000.0) < 1e-6 and abs(float(c6.y) - 500.0) < 1e-6,
		"a6: aspect 改变宽度但中心仍在 (W/2,H/2)=(1000,500) (got %s,%s)" % [str(c6.x), str(c6.y)])
	print("observed a: center=", c.x, ",", c.y, " up=", c2.y, " right=", c3.x)

func _t_b() -> void:
	var sf: Dictionary = OverlayS.contact_style({ "kind": "faf" })
	_ck(str(sf.shape) == "square" and str(sf.col) == "teal", "b1: faf 青方块")
	var sj: Dictionary = OverlayS.contact_style({ "kind": "jam" })
	_ck(str(sj.shape) == "square" and str(sj.col) == "red", "b2: jam 红方块")
	var sb: Dictionary = OverlayS.contact_style({ "kind": "boss" })
	_ck(str(sb.shape) == "diamond" and str(sb.col) == "amber", "b3: boss 琥珀菱形")
	var sjf: Dictionary = OverlayS.contact_style({ "kind": "fac", "faction": "JAM" })
	_ck(str(sjf.shape) == "diamond" and str(sjf.col) == "red", "b4: fac JAM 红菱形")
	var scf: Dictionary = OverlayS.contact_style({ "kind": "fac", "faction": "FAF" })
	_ck(str(scf.shape) == "diamond" and str(scf.col) == "cyan", "b5: fac FAF 青菱形")
	var sk: Dictionary = OverlayS.contact_style({ "kind": "fake" })
	_ck(str(sk.shape) == "triangle", "b6: fake 三角")
	var st: Dictionary = OverlayS.contact_style({ "kind": "tgt" })
	_ck(str(st.shape) == "circle", "b7: tgt 圆环")

func _t_c() -> void:
	var p1: Dictionary = OverlayS.radar_xy({ "dx": 0.0, "dz": 25000.0 }, 0.0, 0.0, 0.0)
	_ck(abs(float(p1.x) - 0.0) < 1e-9 and abs(float(p1.y) + 39.0) < 1e-9,
		"c1: 25000m 前 → (0,-39)=内半框边 (got %s,%s)" % [str(p1.x), str(p1.y)])
	var p2: Dictionary = OverlayS.radar_xy({ "dx": 0.0, "dz": 50000.0 }, 0.0, 0.0, 0.0)
	_ck(abs(float(p2.y) + 74.0) < 1e-9, "c2: 50000m → 钳制 -74 (got %s)" % str(p2.y))
	var p3: Dictionary = OverlayS.radar_xy({ "dx": 25000.0, "dz": 0.0 }, 0.0, 0.0, 0.0)
	_ck(abs(float(p3.x) - 39.0) < 1e-9, "c3: 25000m 右 → (39,0) (got %s)" % str(p3.x))
	var p4: Dictionary = OverlayS.radar_xy({ "dx": 10000.0, "dz": 0.0 }, PI / 2.0, 0.0, 0.0)
	_ck(abs(float(p4.x)) < 1e-6 and abs(float(p4.y) + 15.6) < 1e-6,
		"c4: yaw=90° 旋转 (got %s,%s)" % [str(p4.x), str(p4.y)])
	var p5: Dictionary = OverlayS.radar_xy({ "dx": 10000.0, "dz": 0.0 }, 0.0, 0.0, 0.0, 78.0, 25000.0)
	_ck(abs(float(p5.x) - 31.2) < 1e-9, "c5: range=25000 → sc=rr/25000 (got %s)" % str(p5.x))
	print("observed c: 25km→%.1f 50km→%.1f yaw90→%.1f" % [float(p1.y), float(p2.y), float(p4.y)])

func _t_d() -> void:
	var g0: Dictionary = OverlayS.jam_gate({})
	_ck(not bool(g0.gate), "d1: 无干扰 → 门控关")
	var g1: Dictionary = OverlayS.jam_gate({ "interf": 0.6 })
	_ck(bool(g1.gate) and abs(float(g1.strength) - 0.6) < 1e-9, "d2: interf 0.6 → 开/0.6")
	var g2: Dictionary = OverlayS.jam_gate({ "interf": 0.1 })
	_ck(not bool(g2.gate), "d3: interf 0.1 单独 → 门控关（上游 >0.25 门槛）")
	var g3: Dictionary = OverlayS.jam_gate({ "emp": 0.3 })
	_ck(bool(g3.gate) and abs(float(g3.strength) - 0.36) < 1e-9, "d4: emp 0.3 → 0.36")
	var g4: Dictionary = OverlayS.jam_gate({ "ewNear": true })
	_ck(bool(g4.gate) and abs(float(g4.strength) - 0.45) < 1e-9, "d5: ewNear → 0.45")
	var g5: Dictionary = OverlayS.jam_gate({ "glitch": 1.0 })
	_ck(bool(g5.gate) and abs(float(g5.strength) - 0.8) < 1e-9, "d6: glitch → 0.8")

func _t_e() -> void:
	var marks: Array = [
		{ "t": 1.0, "label": "KILL" },
		{ "t": 2.5, "label": "HIT" },
		{ "t": 2.0, "label": "KILL" },
	]
	var act: Array = OverlayS.kill_marks_active(marks)
	_ck(act.size() == 2, "e1: t>2 过期过滤 (got %d)" % act.size())
	_ck(abs(float(act[0].t) - 1.0) < 1e-9 and abs(float(act[1].t) - 2.0) < 1e-9, "e2: 存活序保持")

func _t_f() -> void:
	_ck(abs(float(OverlayS.vignette_alpha(0.8, 0.0)) - 0.0) < 1e-9, "f1: hp 0.8 → 0")
	var a1: float = float(OverlayS.vignette_alpha(0.1, 0.0))
	_ck(abs(a1 - (0.25 / 0.35) * 0.55) < 1e-9, "f2: hp 0.1 → %.6f (got %s)" % [(0.25 / 0.35) * 0.55, str(a1)])
	_ck(abs(float(OverlayS.vignette_alpha(0.0, 0.0)) - 0.55) < 1e-9, "f3: hp 0 → 0.55")
	_ck(abs(float(OverlayS.vignette_alpha(0.8, 1.0)) - 0.55) < 1e-9, "f4: hurt 叠加钳 0.55")
	_ck(abs(float(OverlayS.vignette_alpha(0.1, 0.5)) - 0.55) < 1e-9, "f5: 叠加钳制")
	print("observed f: hp0.1=%.6f hp0=%.3f" % [a1, float(OverlayS.vignette_alpha(0.0, 0.0))])

func _t_g() -> void:
	var ov = OverlayS.new()
	root.add_child(ov)
	var D: Dictionary = HudDataS.build_hud_data({
		"player": { "x": 0.0, "y": 10500.0, "z": 0.0, "forward": { "x": 0.0, "y": 0.0, "z": -1.0 },
			"speed": 300.0, "hp": 20.0, "hpMax": 100.0, "scanTarget": { "x": 500.0, "y": 10400.0, "z": -2000.0, "type": "delta" } },
		"friendlies": [ { "alive": true, "x": 300.0, "y": 10500.0, "z": -400.0 } ],
		"enemies": [ { "alive": true, "dying": 0.0, "ai": "jam", "x": -600.0, "y": 10300.0, "z": -900.0 } ],
		"msl_target": { "alive": true, "ai": "jam", "x": -600.0, "y": 10300.0, "z": -900.0 },
		"lock_t": 1.0,
		"env": { "interf": 0.6, "emp": 0.0 },
		"mask": { "agl": 800.0, "mask": 0.7 },
	})
	ov.feed(D, { "cam": CAM, "vp_w": 1152.0, "vp_h": 648.0, "player": { "x": 0.0, "y": 10500.0, "z": 0.0 },
		"scan_target": { "x": 500.0, "y": 10400.0, "z": -2000.0 },
		"lock_target": { "x": -600.0, "y": 10300.0, "z": -900.0 },
		"kill_marks": [ { "x": 100.0, "y": 10500.0, "z": -500.0, "t": 0.5, "label": "KILL" } ],
		"world_texts": [ { "x": 200.0, "y": 10500.0, "z": -800.0, "str": "DATA +9", "life": 0.7, "color": "cyan" } ],
		"hurt_t": 0.2 })
	_ck(ov.get_child_count() >= 1, "g1: 根含 Control 子节点")
	ov.feed(D, {})
	ov.feed({}, { "cam": CAM })
	print("observed g: children=", ov.get_child_count())
	root.remove_child(ov)
	ov.free()