# mouse_aim_law_test.gd — W15 鼠标瞄准律断言（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/mouse_aim_law_test.gd
# (a) 手算杆量冲量：sens 1 无 invert fov67 → drx 0.21 / ry −0.42 / hold 0.15
# (b) invert_y → ry +0.42；(c) fov 比率 0.5 → drx 0.105
# (d) 门：recon/未锁定/冻结集/fafLook 分支手算（yaw −0.32、pitch −0.64、钳 ±0.9）
# (e) F 切换：on/off 文本 + 指针锁定请求；off 时冻结集真
# (f) pointerlock 律：解锁→reset、失败文本、点击再锁条件
# (g) 确定性：同输入两遍事件一致
# 退出码：全过 0，否则 1。
extends SceneTree

const MA := preload("res://scripts/game/mouse_aim_law.gd")

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	_t_f()
	_t_g()
	print("mouse_aim_law_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _mk(invert: bool = false, fov: float = 67.0) -> Dictionary:
	return {
		"mstick": { "rx": 0.0, "ry": 0.0, "x": 0.0, "y": 0.0, "hold": 0.0 },
		"cam": { "fov": fov },
		"faf_look": { "on": false, "yaw": 0.0, "pitch": 0.0 },
		"photo_cam": { "on": false }, "obs_cam": { "on": false },
		"pod": { "cam": false }, "tgt_cam": { "on": false },
		"mouse_aim": { "on": true },
		"game_opts": { "sens": 1.0, "invert_y": invert },
	}

func _t_a() -> void:
	var st := _mk()
	var ev: Dictionary = MA.apply_mouse_aim(st, Vector2(100.0, 200.0), true, "faf", "playing")
	_ck(str(ev.gated) == "" and not bool(ev.frozen), "a1: 未门控")
	_ck(absf(float(ev.delta_rx) - 0.21) < 1e-9, "a2: drx=0.21 (got %.6f)" % float(ev.delta_rx))
	_ck(absf(float(ev.delta_ry) - 0.42) < 1e-9 and absf(float(st.mstick.ry) + 0.42) < 1e-9,
		"a3: ry=−0.42 (got %.6f)" % float(st.mstick.ry))
	_ck(absf(float(ev.hold) - 0.15) < 1e-9, "a4: hold=STICK_HOLD_T")
	# 杆量钳 ±1
	var st2 := _mk()
	for i in range(10):
		MA.apply_mouse_aim(st2, Vector2(1000.0, 0.0), true, "faf", "playing")
	_ck(absf(float(st2.mstick.rx) - 1.0) < 1e-9, "a5: rx 钳 1 (got %.4f)" % float(st2.mstick.rx))

func _t_b() -> void:
	var st := _mk(true)
	var ev: Dictionary = MA.apply_mouse_aim(st, Vector2(100.0, 200.0), true, "faf", "playing")
	_ck(absf(float(st.mstick.ry) - 0.42) < 1e-9, "b1: invert → ry=+0.42 (got %.6f)" % float(st.mstick.ry))
	_ck(absf(float(ev.delta_rx) - 0.21) < 1e-9, "b2: invert 不影响 rx")

func _t_c() -> void:
	var st := _mk(false, 33.5)
	var ev: Dictionary = MA.apply_mouse_aim(st, Vector2(100.0, 0.0), true, "faf", "playing")
	_ck(absf(float(ev.delta_rx) - 0.105) < 1e-9, "c1: fov 比率 0.5 → drx 0.105 (got %.6f)" % float(ev.delta_rx))

func _t_d() -> void:
	var st := _mk()
	var e1: Dictionary = MA.apply_mouse_aim(st, Vector2(100.0, 200.0), true, "recon", "playing")
	_ck(str(e1.gated) == "mode", "d1: recon 门控")
	var e2: Dictionary = MA.apply_mouse_aim(st, Vector2(100.0, 200.0), false, "faf", "playing")
	_ck(str(e2.gated) == "unlocked", "d2: 未锁定门控")
	st.photo_cam.on = true
	var e3: Dictionary = MA.apply_mouse_aim(st, Vector2(100.0, 200.0), true, "faf", "playing")
	_ck(bool(e3.frozen) and float(st.mstick.rx) == 0.0, "d3: 拍照冻结")
	st.photo_cam.on = false
	st.faf_look.on = true
	var e4: Dictionary = MA.apply_mouse_aim(st, Vector2(100.0, 200.0), true, "faf", "playing")
	_ck(bool(e4.look) and absf(float(e4.yaw) + 0.32) < 1e-9, "d4: fafLook yaw −0.32 (got %.4f)" % float(e4.yaw))
	_ck(absf(float(e4.pitch) + 0.64) < 1e-9, "d5: fafLook pitch −0.64 (got %.4f)" % float(e4.pitch))
	var e5: Dictionary = MA.apply_mouse_aim(st, Vector2(0.0, 2000.0), true, "faf", "playing")
	_ck(absf(float(e5.pitch) + 0.9) < 1e-9, "d6: pitch 钳 −0.9 (got %.4f)" % float(e5.pitch))
	st.faf_look.on = false
	st.mouse_aim.on = false
	var e6: Dictionary = MA.apply_mouse_aim(st, Vector2(100.0, 0.0), true, "faf", "playing")
	_ck(bool(e6.frozen), "d7: mouseAim off → 冻结")

func _t_e() -> void:
	var st := _mk()
	var t1: Dictionary = MA.toggle_mouse_aim(st)
	_ck(not bool(t1.on) and str(t1.text) == "鼠标控制 OFF // 键盘/摇杆飞行" and not bool(t1.request_pointer_lock),
		"e1: 切换 off + 文本")
	_ck(bool(MA.mouse_flight_frozen(st)), "e2: off 时冻结集真")
	var t2: Dictionary = MA.toggle_mouse_aim(st)
	_ck(bool(t2.on) and str(t2.text) == "鼠标控制 ON // 指针锁定" and bool(t2.request_pointer_lock),
		"e3: 切换 on + 锁定请求")

func _t_f() -> void:
	var st := _mk()
	MA.apply_mouse_aim(st, Vector2(100.0, 200.0), true, "faf", "playing")
	var e1: Dictionary = MA.pointerlock_law(st, false, false, false, "faf", "playing")
	_ck(bool(e1.reset) and float(st.mstick.rx) == 0.0 and float(st.mstick.ry) == 0.0, "f1: 解锁→reset 防粘杆")
	var e2: Dictionary = MA.pointerlock_law(st, false, true, false, "faf", "playing")
	_ck(str(e2.text) == "指针锁定失败 // 点击画布重试", "f2: 锁定失败文本")
	var e3: Dictionary = MA.pointerlock_law(st, false, true, false, "recon", "playing")
	_ck(str(e3.text) == "", "f3: 非 faf 无文本")
	var e4: Dictionary = MA.pointerlock_law(st, false, false, true, "faf", "playing")
	_ck(bool(e4.request_lock), "f4: 点击再锁")
	var e5: Dictionary = MA.pointerlock_law(st, false, false, true, "faf", "menu")
	_ck(not bool(e5.request_lock), "f5: 非 playing 不再锁")

func _t_g() -> void:
	var a: Dictionary = MA.apply_mouse_aim(_mk(), Vector2(123.0, -456.0), true, "faf", "playing")
	var b: Dictionary = MA.apply_mouse_aim(_mk(), Vector2(123.0, -456.0), true, "faf", "playing")
	_ck(str(a) == str(b), "g1: 同输入两遍事件一致")
	print("observed g: drx=%.6f dry=%.6f" % [float(a.delta_rx), float(a.delta_ry)])