# mouse_binding_test.gd — 鼠标轴接线断言（W-mouse-fix）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/mouse_binding_test.gd
# 驱动 LIVE 输入路径：Input.parse_input_event 合成 InputEventMouseButton（button_index
# 含 WHEEL_UP/DOWN）+ await process_frame，不直接调用 handler。
# (a) recon 左键按住 → 机炮开火（st.p_bullets 增长）；松开 → _mouse_fire_held 清
# (b) recon 右键 → 导弹离架（st.missiles 增长）
# (c) recon 吊舱（V 键 live）开启后滚轮下/上 → pod.fov 变化且在 24-45 夹持内
# (d) faf 右键按下/松开 → glue.faf_state.fafZoomHeld true/false（开镜 held）
# (e) faf 指针锁定下左键 → 机炮开火（上游 6649 plLocked 门控）
# (f) faf 未锁定左键 → 不开火且经 pointerlock_law 重锁（上游 12377-12379 第一击只锁定）
# 退出码：全过 0，否则 1。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")

func _initialize() -> void:
	var fails := 0
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.call("_on_mode_start", "recon", false)
	for i in range(6):
		await process_frame
	var combat = main.get("_combat")
	var glue = main.get("_glue")
	var st: Dictionary = combat.st
	# (a) recon 左键机炮
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	Input.parse_input_event(mb)
	for i in range(12):
		await process_frame
	var bullets_after_hold: int = (st["p_bullets"] as Array).size()
	if bullets_after_hold <= 0:
		fails += 1
		print("FAIL (a) left-click gun: p_bullets=", bullets_after_hold)
	mb.pressed = false
	Input.parse_input_event(mb)
	await process_frame
	if main.get("_mouse_fire_held") == true:
		fails += 1
		print("FAIL (a) fire_held not cleared on release")
	await process_frame
	# (b) recon 右键导弹
	var msl_before: int = (st["missiles"] as Array).size()
	var mb2 := InputEventMouseButton.new()
	mb2.button_index = MOUSE_BUTTON_RIGHT
	mb2.pressed = true
	Input.parse_input_event(mb2)
	for i in range(3):
		await process_frame
	if (st["missiles"] as Array).size() <= msl_before:
		fails += 1
		print("FAIL (b) right-click missile: ", msl_before, " -> ", (st["missiles"] as Array).size())
	mb2.pressed = false
	Input.parse_input_event(mb2)
	await process_frame
	# (c) 吊舱滚轮 FOV
	var kv := InputEventKey.new()
	kv.keycode = KEY_V
	kv.physical_keycode = KEY_V
	kv.pressed = true
	Input.parse_input_event(kv)
	await process_frame
	kv.pressed = false
	Input.parse_input_event(kv)
	await process_frame
	var pod = glue.pod
	if pod == null or not bool(pod.get("on")):
		fails += 1
		print("FAIL (c) pod not on after V key")
	else:
		var fov0: float = float(pod.fov)
		var mw := InputEventMouseButton.new()
		mw.button_index = MOUSE_BUTTON_WHEEL_DOWN
		mw.pressed = true
		Input.parse_input_event(mw)
		await process_frame
		var fov1: float = float(pod.fov)
		if fov1 <= fov0 or fov1 > 45.0:
			fails += 1
			print("FAIL (c) wheel-down fov ", fov0, " -> ", fov1)
		for i in range(12):
			mw.pressed = false
			Input.parse_input_event(mw)
			await process_frame
			mw.pressed = true
			Input.parse_input_event(mw)
			await process_frame
		if float(pod.fov) > 45.0 or float(pod.fov) < 24.0:
			fails += 1
			print("FAIL (c) fov clamp ", pod.fov)
		mw.pressed = false
		Input.parse_input_event(mw)
	# (d)(e)(f) FAF —— 新实例（_on_mode_start 的 _game_built 门拒绝二次调用）
	main.free()
	await process_frame
	var main2: Node = MainScene.instantiate()
	root.add_child(main2)
	await process_frame
	await process_frame
	main2.call("_on_mode_start", "faf", false)
	for i in range(6):
		await process_frame
	var glue2 = main2.get("_glue")
	var combat2 = main2.get("_combat")
	var fst: Dictionary = glue2.faf_state
	st = combat2.st
	var mb3 := InputEventMouseButton.new()
	mb3.button_index = MOUSE_BUTTON_RIGHT
	mb3.pressed = true
	Input.parse_input_event(mb3)
	await process_frame
	if not bool(fst.get("fafZoomHeld", false)):
		fails += 1
		print("FAIL (d) faf right-press fafZoomHeld")
	mb3.pressed = false
	Input.parse_input_event(mb3)
	await process_frame
	if bool(fst.get("fafZoomHeld", true)):
		fails += 1
		print("FAIL (d) faf right-release fafZoomHeld not cleared")
	# (e) faf locked left-click fires（lock 经测试 seam：headless 下 mouse_mode 写不入）
	main2.set("_mouse_lock_test_override", Input.MOUSE_MODE_CAPTURED)
	var b0: int = (st["p_bullets"] as Array).size()
	var mb4 := InputEventMouseButton.new()
	mb4.button_index = MOUSE_BUTTON_LEFT
	mb4.pressed = true
	Input.parse_input_event(mb4)
	for i in range(12):
		await process_frame
	if (st["p_bullets"] as Array).size() <= b0:
		fails += 1
		print("FAIL (e) faf locked left-click no fire")
	mb4.pressed = false
	Input.parse_input_event(mb4)
	await process_frame
	# (f) faf unlocked left-click: no fire + 重锁律消费点击
	main2.set("_mouse_lock_test_override", Input.MOUSE_MODE_VISIBLE)
	(st["p_bullets"] as Array).clear()   # 清掉 (e) 的残弹，断言只数新 spawn
	# 重锁可见性探针：仅在 mouse_mode 写能入引擎的环境断言（headless 为 no-op）
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var mode_sticks := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var mb5 := InputEventMouseButton.new()
	mb5.button_index = MOUSE_BUTTON_LEFT
	mb5.pressed = true
	Input.parse_input_event(mb5)
	for i in range(12):
		await process_frame
	if (st["p_bullets"] as Array).size() != 0:
		fails += 1
		print("FAIL (f) faf unlocked left-click fired: ", (st["p_bullets"] as Array).size())
	if main2.get("_mouse_click") != false:
		fails += 1
		print("FAIL (f) relock law did not consume click")
	if mode_sticks and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		fails += 1
		print("FAIL (f) unlocked click did not relock: mouse_mode=", Input.mouse_mode)
	main2.free()
	print("mouse_binding_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)