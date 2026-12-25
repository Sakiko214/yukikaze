extends SceneTree
# tests/touch_gameplay_test.gd — W23 触摸完整会话（headless SceneTree）。
# 运行：godot_console.exe --headless --path <godot-dir> -s tests/touch_gameplay_test.gd
# 会话（与 scene_test T16 同合成事件注入，扩展为完整会话）：
#   (a) 左侧 touch-down 设摇杆原点；dead-zone（<8px）drag 杆量保持零；
#       真实 drag（右上）→ 归一化杆量 → held pitch/roll → flight quat 响应；
#   (b) 释放 → 杆量归零、摇杆索引清除（held 键随之解除）；
#   (c) 右侧开火区：单指 fire_count 1 且子弹生成；双指 2；抬一指 1；全抬 0；
#   (d) 摇杆 + 开火同时（左 drag + 右 tap）两者独立响应；
#   (e) 非摇杆区（屏心）touch/drag 不动杆量。
# exit 0 iff all pass。
const MainScene := preload("res://scenes/main.tscn")

var failures := 0
var results: Array = []

func _fail(test: String, msg: String) -> void:
	failures += 1
	results.append(test + ":FAIL")
	print("FAIL ", test, ": ", msg)

func _pass(test: String) -> void:
	results.append(test + ":PASS")
	print("PASS ", test)

func _init():
	print("=== W23 touch gameplay session — Godot ",
		Engine.get_version_info().string, " ===")
	call_deferred("_run_tests")

func _touch_event(index: int, pressed: bool, pos: Vector2) -> InputEventScreenTouch:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.pressed = pressed
	e.position = pos
	return e

func _drag_event(index: int, pos: Vector2) -> InputEventScreenDrag:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	return e

func _inject(e: InputEvent) -> void:
	Input.parse_input_event(e)

func _run_tests() -> void:
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._on_mode_start("recon", false)
	for i in 4:
		await process_frame
	if main._touch == null:
		_fail("T0", "touch stick missing")
		_finish()
		return
	var vr: Rect2 = main.get_viewport().get_visible_rect()
	var vw := vr.size.x
	var vh := vr.size.y
	var lp := Vector2(vw * 0.2, vh * 0.6)     # 摇杆区（左 45%）
	var fp := Vector2(vw * 0.8, vh * 0.5)     # 开火区
	var cp := Vector2(vw * 0.5, vh * 0.5)     # 屏心（非摇杆区）
	# ---- (a) 原点 + dead zone + 真实 drag + flight 响应 ----
	_inject(_touch_event(0, true, lp))
	for i in 2:
		await process_frame
	if main._touch_stick_idx != 0:
		_fail("Ta", "left touch did not set stick origin/index")
	else:
		_inject(_drag_event(0, lp + Vector2(3.0, 4.0)))     # 5px < 8px dead zone
		for i in 2:
			await process_frame
		if main._touch_vec.length() != 0.0:
			_fail("Ta", "dead zone not honored: %f" % main._touch_vec.length())
		else:
			_inject(_drag_event(0, lp + Vector2(60.0, -60.0)))
			for i in 2:
				await process_frame
			if absf(main._touch_vec.length() - 1.0) > 1e-3:
				_fail("Ta", "stick vector not normalized: %f" % main._touch_vec.length())
			else:
				var q0: Quaternion = main._fc_st["quat"]
				for i in 30:
					await process_frame
				var q1: Quaternion = main._fc_st["quat"]
				if absf(1.0 - absf(q0.dot(q1))) < 1e-8:
					_fail("Ta", "flight did not respond to stick")
				else:
					_pass("Ta (origin + 8px dead zone + normalized stick + flight response)")
	# ---- (b) 释放归零 ----
	_inject(_touch_event(0, false, lp + Vector2(60.0, -60.0)))
	for i in 2:
		await process_frame
	if main._touch_vec.length() != 0.0 or main._touch_stick_idx != -1:
		_fail("Tb", "release did not zero stick: vec=%f idx=%d" % [
			main._touch_vec.length(), main._touch_stick_idx])
	else:
		_pass("Tb (release zeros stick and clears index)")
	# ---- (c) 开火区单指/多指/子弹 ----
	_inject(_touch_event(1, true, fp))
	for i in 6:
		await process_frame
	var nb1: int = (main._combat.st["p_bullets"] as Array).size()
	_inject(_touch_event(2, true, fp))
	for i in 2:
		await process_frame
	if main._touch.fire_count() != 2:
		_fail("Tc", "two-finger fire set != 2: %d" % main._touch.fire_count())
	else:
		_inject(_touch_event(2, false, fp))
		for i in 2:
			await process_frame
		if main._touch.fire_count() != 1:
			_fail("Tc", "after one lift fire set != 1: %d" % main._touch.fire_count())
		else:
			_inject(_touch_event(1, false, fp))
			for i in 2:
				await process_frame
			if nb1 < 1 or main._touch.fire_count() != 0:
				_fail("Tc", "bullets=%d fire set=%d" % [nb1, main._touch.fire_count()])
			else:
				_pass("Tc (fire region single/multi touch + bullets spawn)")
	# ---- (d) 摇杆 + 开火同时 ----
	_inject(_touch_event(3, true, lp))
	for i in 2:
		await process_frame
	_inject(_drag_event(3, lp + Vector2(-50.0, -50.0)))
	_inject(_touch_event(4, true, fp))
	for i in 8:
		await process_frame
	var nb2: int = (main._combat.st["p_bullets"] as Array).size()
	if main._touch_vec.length() < 0.5 or main._touch.fire_count() != 1 or nb2 <= nb1:
		_fail("Td", "simultaneous stick+fire failed: vec=%f fire=%d bullets %d->%d" % [
			main._touch_vec.length(), main._touch.fire_count(), nb1, nb2])
	else:
		_inject(_touch_event(4, false, fp))
		_inject(_touch_event(3, false, lp))
		for i in 2:
			await process_frame
		_pass("Td (stick and fire respond independently in one session)")
	# ---- (e) 非摇杆区不动杆 ----
	var vec_before: Vector2 = main._touch_vec
	_inject(_touch_event(5, true, cp))
	_inject(_drag_event(5, cp + Vector2(80.0, 0.0)))
	for i in 3:
		await process_frame
	if main._touch_vec != vec_before or main._touch_stick_idx != -1:
		_fail("Te", "center-screen touch moved the stick: %f idx=%d" % [
			main._touch_vec.length(), main._touch_stick_idx])
	else:
		_inject(_touch_event(5, false, cp))
		for i in 2:
			await process_frame
		_pass("Te (non-stick-zone touch/drag leaves stick untouched)")
	_finish()

func _finish() -> void:
	if failures == 0:
		print("ALL PASS (", results.size(), " session sections)")
	else:
		print("FAILURES: ", failures)
	quit(0 if failures == 0 else 1)
