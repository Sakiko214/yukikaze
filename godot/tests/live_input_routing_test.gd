# live_input_routing_test.gd — 活输入路由断言（W-input-routing）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/live_input_routing_test.gd
# 驱动 LIVE 路径：Input.parse_input_event 合成 InputEventKey + await process_frame。
# 每组断言"按一次 → 状态翻一次"（双重处理会翻两次 = 净不变 → 可判别）：
# recon：H HUD 显隐 / M 静音 / 4·5·6·9 僚机指令 / X 自律机动 / G 全权 / B B4 中继 /
#        R 救援臂 / 3 吊舱 / Space 机炮 / W 俯仰
# faf（新实例）：C 自由观察 / P 拍照（单源）/ Esc 暂停（单源）
# 退出码：全过 0，否则 1。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")

func _key(code: int, pressed: bool) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	return ev

func _tap(main: Node, code: int) -> void:
	Input.parse_input_event(_key(code, true))
	await process_frame
	Input.parse_input_event(_key(code, false))
	await process_frame

func _initialize() -> void:
	var fails := 0
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.call("_on_mode_start", "recon", false)
	for i in range(6):
		await process_frame
	var mf: Dictionary = main.get("_mf_state")
	var hud: Node = main.get("_hud")
	var em = main.get("_em")
	var combat = main.get("_combat")
	# H：HUD 显隐翻一次再翻回（单源）
	var hv0: bool = bool(mf.get("hud_visible", true))
	await _tap(main, KEY_H)
	var hv1: bool = bool(mf.get("hud_visible", true))
	if hv1 == hv0 or bool(hud.visible) != hv1:
		fails += 1
		print("FAIL H hud toggle single-source: ", hv0, "->", hv1, " hud=", hud.visible)
	await _tap(main, KEY_H)
	if bool(mf.get("hud_visible", true)) != hv0:
		fails += 1
		print("FAIL H hud toggle back")
	# M 静音
	var m0: bool = main.get("_muted") == true
	await _tap(main, KEY_M)
	if main.get("_muted") == true == m0:
		fails += 1
		print("FAIL M mute toggle")
	# 4/5/6/9 僚机指令
	var wing_codes := [KEY_4, KEY_5, KEY_6, KEY_9]
	var wing_modes := ["follow", "free", "focus", "evade"]
	for i in range(wing_codes.size()):
		await _tap(main, wing_codes[i])
		var got: String = str((em.st.get("wing_cmd", {}) as Dictionary).get("mode", ""))
		if got != wing_modes[i]:
			fails += 1
			print("FAIL wing cmd ", wing_codes[i], " mode=", got)
	# X 自律机动翻一次再翻回
	await _tap(main, KEY_X)
	if not bool((mf.get("yuki", {}) as Dictionary).get("active", false)):
		fails += 1
		print("FAIL X yuki on")
	await _tap(main, KEY_X)
	if bool((mf.get("yuki", {}) as Dictionary).get("active", true)):
		fails += 1
		print("FAIL X yuki off")
	# G 全权翻一次再翻回
	await _tap(main, KEY_G)
	if not bool((mf.get("autorun", {}) as Dictionary).get("on", false)):
		fails += 1
		print("FAIL G autorun on")
	await _tap(main, KEY_G)
	if bool((mf.get("autorun", {}) as Dictionary).get("on", true)):
		fails += 1
		print("FAIL G autorun off")
	# B B4 中继翻一次再翻回
	await _tap(main, KEY_B)
	var b1: Dictionary = mf.get("b4_ent", {}) as Dictionary
	if b1.is_empty() or not bool(b1.get("active", false)):
		fails += 1
		print("FAIL B b4 on")
	await _tap(main, KEY_B)
	if bool((mf.get("b4_ent", {}) as Dictionary).get("active", true)):
		fails += 1
		print("FAIL B b4 off")
	# R 救援臂
	await _tap(main, KEY_R)
	if float(combat.st.get("rescue_t", 0.0)) <= 0.0:
		fails += 1
		print("FAIL R rescue not armed")
	# 3 吊舱翻一次再翻回
	var glue = main.get("_glue")
	await _tap(main, KEY_3)
	if not bool(glue.pod.get("on")):
		fails += 1
		print("FAIL 3 pod on")
	await _tap(main, KEY_3)
	if bool(glue.pod.get("on")):
		fails += 1
		print("FAIL 3 pod off")
	# Space 机炮
	var b0: int = (combat.st["p_bullets"] as Array).size()
	Input.parse_input_event(_key(KEY_SPACE, true))
	for i in range(10):
		await process_frame
	Input.parse_input_event(_key(KEY_SPACE, false))
	if (combat.st["p_bullets"] as Array).size() <= b0:
		fails += 1
		print("FAIL Space gun")
	# W 俯仰
	var q0: Quaternion = main.get("_fc_st")["quat"]
	Input.parse_input_event(_key(KEY_W, true))
	for i in range(10):
		await process_frame
	Input.parse_input_event(_key(KEY_W, false))
	if main.get("_fc_st")["quat"] == q0:
		fails += 1
		print("FAIL W pitch")
	# faf 新实例（_game_built 门）
	main.free()
	await process_frame
	var m2: Node = MainScene.instantiate()
	root.add_child(m2)
	await process_frame
	await process_frame
	m2.call("_on_mode_start", "faf", false)
	for i in range(6):
		await process_frame
	var mf2: Dictionary = m2.get("_mf_state")
	# C 自由观察翻一次再翻回
	await _tap(m2, KEY_C)
	if not bool((mf2.get("fafLook", {}) as Dictionary).get("on", false)):
		fails += 1
		print("FAIL C fafLook on")
	await _tap(m2, KEY_C)
	if bool((mf2.get("fafLook", {}) as Dictionary).get("on", true)):
		fails += 1
		print("FAIL C fafLook off")
	# P / Esc 单源（按一次 = 翻一次；双处理会净不变）
	# （T/O 需前方锥内有目标才翻——早期 faf 无目标，上游同行为，不作判别断言）
	var ph0: bool = bool((mf2.get("photo_cam", {}) as Dictionary).get("on", false))
	await _tap(m2, KEY_P)
	if bool((mf2.get("photo_cam", {}) as Dictionary).get("on", false)) == ph0:
		fails += 1
		print("FAIL P single-source")
	await _tap(m2, KEY_P)
	var st0: String = str(mf2.get("state", ""))
	await _tap(m2, KEY_ESCAPE)
	if str(mf2.get("state", "")) == st0:
		fails += 1
		print("FAIL Esc single-source")
	await _tap(m2, KEY_ESCAPE)
	m2.free()
	print("live_input_routing_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)