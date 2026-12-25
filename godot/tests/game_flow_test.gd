# game_flow_test.gd — UX 流程缝 capstone（W-flow-seam）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/game_flow_test.gd
# LIVE 路径合成事件：Button.pressed.emit / Input.parse_input_event（Esc/Space/W）。
# (1) TITLE→MODE：模式按钮 → phase game + 正确模式
# (2) GAME→PAUSE：Esc → PauseLayer 显 + mf state paused + _gtime 冻结 + 模拟冻结（Space 按住不出弹）
# (3) PAUSE→RESUME：继续 → 层隐 + state playing + _gtime 恢复 + 残弹/新弹出现
# (4) PAUSE→MAIN MENU：主菜单 → reload_current_scene → 新 Main @ title
# (5) RESTART FRESHNESS：重载后 InputBus held/just 残留清除（W 按住不放的缝）
# (6) CROSS-MODE：recon → menu → faf：faf 新鲜（bus FAF 模式、gfresh、pod off、wing follow）
#     再 faf → menu → recon：bus RECON + mf recon（模式切换不泄漏）
# 退出码：全过 0，否则 1。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")

func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node
	for c in node.get_children():
		var r := _find_button(c, text)
		if r != null:
			return r
	return null

func _key(code: int, pressed: bool) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	return ev

func _new_main() -> Node:
	for c in root.get_children():
		if c is Node3D and c.name == "Main":
			var sc: Script = c.get_script()
			if sc != null and String(sc.resource_path) == "res://scripts/main.gd":
				return c
	return null

func _boot_title() -> Node:
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	return main

func _after_reload_wait(prev: Node) -> Node:
	for i in range(10):
		await process_frame
		var m := _new_main()
		if m != null and m != prev:
			return m
	return _new_main()

func _initialize() -> void:
	var fails := 0
	var bus: Node = root.get_node_or_null("InputBus")
	# --- (1) TITLE → MODE ---
	var main: Node = await _boot_title()
	var b_recon: Button = _find_button(main.get("_title"), "雪风侦察模式（10000m+）")
	if b_recon == null:
		print("FAIL flow recon button missing")
		quit(1)
		return
	b_recon.pressed.emit()
	for i in range(8):
		await process_frame
	if str(main.get("_phase")) != "game" or str(main.get("_mf_state").get("mode", "")) != "recon":
		fails += 1
		print("FAIL (1) title->mode: ", main.get("_phase"), " ", main.get("_mf_state").get("mode"))
	# --- (2) GAME → PAUSE ---
	Input.parse_input_event(_key(KEY_ESCAPE, true))
	await process_frame
	Input.parse_input_event(_key(KEY_ESCAPE, false))
	await process_frame
	var mf: Dictionary = main.get("_mf_state")
	var layer: CanvasLayer = main.get("_pause_layer")
	if layer == null or not layer.visible:
		fails += 1
		print("FAIL (2) pause layer hidden: ", layer)
	if str(mf.get("state", "")) != "paused":
		fails += 1
		print("FAIL (2) state=", mf.get("state"))
	var g1: float = float(main.get("_gtime"))
	Input.parse_input_event(_key(KEY_SPACE, true))   # 暂停中按住：模拟冻结 → 不出弹
	for i in range(5):
		await process_frame
	var g2: float = float(main.get("_gtime"))
	if g2 != g1:
		fails += 1
		print("FAIL (2) mission clock ran while paused: ", g1, "->", g2)
	if (main.get("_combat").st["p_bullets"] as Array).size() != 0:
		fails += 1
		print("FAIL (2) sim not frozen: bullets during pause")
	# --- (3) PAUSE → RESUME ---
	var b_resume: Button = _find_button(layer, "继续")
	if b_resume == null:
		print("FAIL flow resume button missing")
		quit(1)
		return
	b_resume.pressed.emit()
	for i in range(12):
		await process_frame
	if str(mf.get("state", "")) != "playing" or layer.visible:
		fails += 1
		print("FAIL (3) resume: state=", mf.get("state"), " layer=", layer.visible)
	var g3: float = float(main.get("_gtime"))
	if g3 <= g2:
		fails += 1
		print("FAIL (3) clock did not resume: ", g2, "->", g3)
	if (main.get("_combat").st["p_bullets"] as Array).size() == 0:
		fails += 1
		print("FAIL (3) gun silent after resume")
	Input.parse_input_event(_key(KEY_SPACE, false))
	# --- (4)+(5) PAUSE → MAIN MENU + RESTART FRESHNESS（W 按住不放的缝）---
	Input.parse_input_event(_key(KEY_W, true))       # 持有不释放 → 重载后 bus held 残留风险
	await process_frame
	Input.parse_input_event(_key(KEY_ESCAPE, true))
	await process_frame
	Input.parse_input_event(_key(KEY_ESCAPE, false))
	await process_frame
	var b_menu: Button = _find_button(layer, "主菜单")
	if b_menu == null:
		print("FAIL flow menu button missing")
		quit(1)
		return
	b_menu.pressed.emit()
	var main2: Node = await _after_reload_wait(main)
	if main2 == null:
		print("FAIL (4) reload produced no new Main")
		quit(1)
		return
	for i in range(4):
		await process_frame
	if str(main2.get("_phase")) != "title":
		fails += 1
		print("FAIL (4) new main phase=", main2.get("_phase"))
	if bus != null and bus.is_held("move_pitch_up"):
		fails += 1
		print("FAIL (5) stale held across reload: move_pitch_up")
	# --- (6) CROSS-MODE FRESHNESS ---
	var b_faf: Button = _find_button(main2.get("_title"), "FAF 空战模式（低空）")
	if b_faf == null:
		print("FAIL flow faf button missing on reloaded title")
		quit(1)
		return
	b_faf.pressed.emit()
	for i in range(8):
		await process_frame
	var mf2: Dictionary = main2.get("_mf_state")
	if str(mf2.get("mode", "")) != "faf" or bus.current_mode != 2:
		fails += 1
		print("FAIL (6) faf fresh: mode=", mf2.get("mode"), " bus_mode=", bus.current_mode)
	if float(main2.get("_gtime")) > 3.0:
		fails += 1
		print("FAIL (6) stale clock: ", main2.get("_gtime"))
	if (main2.get("_combat").st["p_bullets"] as Array).size() != 0:
		fails += 1
		print("FAIL (6) stale bullets")
	var glue2 = main2.get("_glue")
	if glue2 == null or bool(glue2.pod.get("on")):
		fails += 1
		print("FAIL (6) stale pod")
	# faf → menu → recon（模式切换不泄漏）
	Input.parse_input_event(_key(KEY_ESCAPE, true))
	await process_frame
	Input.parse_input_event(_key(KEY_ESCAPE, false))
	await process_frame
	var b_menu2: Button = _find_button(main2.get("_pause_layer"), "主菜单")
	b_menu2.pressed.emit()
	var main3: Node = await _after_reload_wait(main2)
	if main3 == null:
		print("FAIL (6) second reload no new Main")
		quit(1)
		return
	for i in range(4):
		await process_frame
	var b_recon2: Button = _find_button(main3.get("_title"), "雪风侦察模式（10000m+）")
	b_recon2.pressed.emit()
	for i in range(8):
		await process_frame
	if str(main3.get("_mf_state").get("mode", "")) != "recon" or bus.current_mode != 1:
		fails += 1
		print("FAIL (6) recon after faf: mode=", main3.get("_mf_state").get("mode"),
				" bus_mode=", bus.current_mode)
	if bus.is_held("move_pitch_up") or bus.is_held("free_look"):
		fails += 1
		print("FAIL (6) stale held across mode switch")
	main3.free()
	print("game_flow_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)