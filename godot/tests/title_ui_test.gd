# title_ui_test.gd — 标题 UI 活路径断言（W-title-routing）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/title_ui_test.gd
# LIVE 路径：节点属性 setter 触发信号（OptionButton.selected → item_selected；
# CheckButton.button_pressed → toggled；Button.pressed.emit()）+ await process_frame。
# (1) 模式按钮：雪风侦察/FAF/女妖 → 正确模式启动（phase game + mf mode + banshee）
# (2) 难度下拉：困难 → opts 持久化 + game_opts.diff + combat st diff_mul=1.35
# (3) HUD 显隐：关 → 入游戏后 _hud.visible=false + mf hud_visible=false
# (4) 反转 Y：开 → mf game_opts.invert_y=true（mouse_aim_law 消费键）
# 退出码：全过 0，否则 1。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")
const TitleUICls := preload("res://scripts/game/title_ui.gd")

func _find_by_text(node: Node, prefix: String) -> Node:
	if node is Button or node is OptionButton or node is CheckButton:
		var t: String = ""
		if node is Control:
			t = (node as Control).text
		if t.begins_with(prefix):
			return node
	for c in node.get_children():
		var r := _find_by_text(c, prefix)
		if r != null:
			return r
	return null

func _boot() -> Node:
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	return main

func _initialize() -> void:
	var fails := 0
	# --- 实例 1：标题选项（持久化）→ recon 按钮启动 → live 注入断言 ---
	var main: Node = await _boot()
	var title: Node = main.get("_title")
	var b_recon: Button = _find_by_text(title, "雪风侦察")
	var diff_opt: OptionButton = null
	var hud_chk: CheckButton = null
	var inv_chk: CheckButton = null
	var stack: Array = [title]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for c in cur.get_children():
			if c is OptionButton and (c as OptionButton).item_count == 3 \
					and (c as OptionButton).get_item_text(0) == "简单":
				diff_opt = c
			elif c is CheckButton:
				var ct: String = (c as CheckButton).text
				if ct == "HUD 显示":
					hud_chk = c
				elif ct == "鼠标反转 Y":
					inv_chk = c
			stack.append(c)
	if b_recon == null or diff_opt == null or hud_chk == null or inv_chk == null:
		print("FAIL title widgets missing")
		quit(1)
		return
	# (2) 难度=困难 + (3) HUD 关 + (4) 反转 Y 开（live setter → 信号）
	diff_opt.item_selected.emit(2)   # 合成 GUI 信号（selected setter 不发 item_selected）
	hud_chk.button_pressed = false
	inv_chk.button_pressed = true
	await process_frame
	var saved: Dictionary = TitleUICls.opts_load()
	if str(saved.get("diff", "")) != "hard" or bool(saved.get("hud", true)) or \
			not bool(saved.get("invert_y", false)):
		fails += 1
		print("FAIL opts persist: ", saved.get("diff"), " ", saved.get("hud"), " ", saved.get("invert_y"))
	# (1) 模式按钮 recon
	b_recon.pressed.emit()
	for i in range(8):
		await process_frame
	var mf: Dictionary = main.get("_mf_state")
	if str(main.get("_phase")) != "game" or str(mf.get("mode", "")) != "recon":
		fails += 1
		print("FAIL (1) recon button: phase=", main.get("_phase"), " mode=", mf.get("mode"))
	var go: Dictionary = mf.get("game_opts", {})
	if str(go.get("diff", "")) != "hard":
		fails += 1
		print("FAIL (2) game_opts diff=", go.get("diff"))
	var combat = main.get("_combat")
	if float(combat.st.get("diff_mul", 1.0)) != 1.35:
		fails += 1
		print("FAIL (2) diff_mul=", combat.st.get("diff_mul"))
	if bool(mf.get("hud_visible", true)) or bool(main.get("_hud").visible):
		fails += 1
		print("FAIL (3) hud visible: mf=", mf.get("hud_visible"), " node=", main.get("_hud").visible)
	if not bool(go.get("invert_y", false)):
		fails += 1
		print("FAIL (4) invert_y=", go.get("invert_y"))
	main.free()
	await process_frame
	# --- 实例 2：FAF 按钮 ---
	var m2: Node = await _boot()
	var t2: Node = m2.get("_title")
	(_find_by_text(t2, "FAF 空战")).pressed.emit()
	for i in range(8):
		await process_frame
	if str(m2.get("_phase")) != "game" or str(m2.get("_mf_state").get("mode", "")) != "faf":
		fails += 1
		print("FAIL (1) faf button: phase=", m2.get("_phase"), " mode=", m2.get("_mf_state").get("mode"))
	m2.free()
	await process_frame
	# --- 实例 3：女妖按钮（recon + banshee 变体）---
	var m3: Node = await _boot()
	var t3: Node = m3.get("_title")
	(_find_by_text(t3, "女妖观测")).pressed.emit()
	for i in range(8):
		await process_frame
	if str(m3.get("_phase")) != "game":
		fails += 1
		print("FAIL (1) banshee button phase=", m3.get("_phase"))
	if m3.get("_glue") == null or (m3.get("_glue")).banshee == null:
		fails += 1
		print("FAIL (1) banshee variant not spawned")
	m3.free()
	print("title_ui_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)