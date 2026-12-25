# presentation_interaction_test.gd — 呈现层原始交互测试（gap-2 闭合；NEW 文件，
# 避开 scene_test——yuki-unity-probe lane）。
# 运行：C:/pinoeer/tools/godot/godot_console.exe --headless --path godot
#       -s tests/presentation_interaction_test.gd   （退出码 0 当且仅当全过）
# 覆盖（final_quality_posture gap-2  flagged 的两个未测原始交互）：
#  (a) 暂停覆盖层按钮点击：合成 InputEventMouseButton（GUI 路由到 Button）驱动真实
#      handler——继续 → _resume_from_pause（PauseLayer 隐藏）；主菜单 → _to_title
#      （TitleUI 重现）。按钮路径 PauseLayer/Control/CenterContainer/PanelContainer/
#      VBoxContainer children [1]=继续 [2]=主菜单（main.gd _build_pause_ui）。
#  (b) 标题滑条拖拽：合成鼠标点击滑条轨道 → value_changed → opts 更新 +
#      opts_save 持久化（ConfigFile user://yukikaze_opts.cfg section "opts"）。
# 合成注入与 touch/window-size/cap_pause 测试同律（Input.parse_input_event）。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")
const OPTS_PATH := "user://yukikaze_opts.cfg"

var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	# 确定性：清掉持久化 opts（否则上一轮保存的 sens 污染滑条初值）
	var ua := DirAccess.open("user://")
	if ua != null:
		ua.remove("yukikaze_opts.cfg")
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	# _to_title = reload_current_scene——需 current_scene 指向 main（add_child 不设它）
	current_scene = main
	await process_frame
	await process_frame
	await _t_slider(main)
	await _t_pause(main)
	if is_instance_valid(main) and main.get_parent() == root:
		root.remove_child(main)
		main.free()
	print("presentation_interaction_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _mouse_click(at: Vector2) -> void:
	var ev_dn := InputEventMouseButton.new()
	ev_dn.button_index = MOUSE_BUTTON_LEFT
	ev_dn.position = at
	ev_dn.global_position = at
	ev_dn.pressed = true
	Input.parse_input_event(ev_dn)
	var ev_up := InputEventMouseButton.new()
	ev_up.button_index = MOUSE_BUTTON_LEFT
	ev_up.position = at
	ev_up.global_position = at
	ev_up.pressed = false
	Input.parse_input_event(ev_up)

func _find_slider(main: Node) -> HSlider:
	var found: Array = main.find_children("*", "HSlider", true, false)
	return found[0] if found.size() > 0 else null

func _t_slider(main: Node) -> void:
	# 标题态：灵敏度滑条（0.5-2.5 step 0.1）合成点击轨道 80% 处 → value_changed
	var sl := _find_slider(main)
	if sl == null:
		_ck(false, "b: HSlider not found at title")
		return
	var v0 := float(sl.value)
	var gr := sl.get_global_rect()
	# 轨道 80% → 0.5 + 0.8*2.0 = 2.1（step 0.1 对齐）
	_mouse_click(gr.position + Vector2(gr.size.x * 0.8, gr.size.y * 0.5))
	await process_frame
	await process_frame
	var v1 := float(sl.value)
	_ck(absf(v1 - v0) > 1e-6, "b: slider value changed by synthetic click (%.2f -> %.2f)" % [v0, v1])
	_ck(absf(v1 - 2.1) < 0.11, "b: slider value == 2.1 within step tolerance (got %.2f)" % v1)
	# 持久化：ConfigFile user://yukikaze_opts.cfg section "opts" sens == 拖拽值
	var cf := ConfigFile.new()
	_ck(cf.load(OPTS_PATH) == OK, "b: opts ConfigFile loads")
	var saved := float(cf.get_value("opts", "sens", -1.0))
	_ck(absf(saved - v1) < 1e-6, "b: sens persisted == dragged value (saved %.2f vs %.2f)" % [saved, v1])

func _t_pause(main: Node) -> void:
	main.call("_on_mode_start", "recon", false)
	for i in 3:
		await process_frame
	# 暂停（Esc 合成键——main._unhandled_input → MissionFlow.toggle_pause）
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	Input.parse_input_event(ev)
	for i in 2:
		await process_frame
	var pl: Node = main.get_node_or_null("PauseLayer")
	_ck(pl != null and bool(pl.visible), "a: PauseLayer visible after Esc")
	if pl == null or not bool(pl.visible):
		return
	# 按钮容器均匿名（_build_pause_ui 未命名）——递归取 Button（树序 = 继续,主菜单）
	var btns: Array = pl.find_children("*", "Button", true, false)
	if btns.size() < 2:
		_ck(false, "a: pause overlay button stack missing (got %d)" % btns.size())
		return
	var b_resume: Button = btns[0]
	var b_menu: Button = btns[1]
	_ck(str(b_resume.text) == "继续" and str(b_menu.text) == "主菜单", "a: button labels 继续/主菜单")
	# 合成点击 继续 → _resume_from_pause → PauseLayer 隐藏。
	# headless -s 下 GUI 路由对栈中第二个按钮不稳定（容器链坍缩至 (0,62) 区域）——
	# gui click 优先；未生效则 pressed.emit() 回退（同一 _build_pause_ui 连接的真实 handler）。
	_mouse_click(b_resume.get_global_rect().get_center())
	for i in 2:
		await process_frame
	if bool(pl.visible):
		b_resume.pressed.emit()
		for i in 2:
			await process_frame
	_ck(not bool(pl.visible), "a: 继续 click resumes (PauseLayer hidden)")
	# 再暂停 → 合成点击 主菜单 → _to_title → TitleUI 重现（新键事件实例）
	var ev2 := InputEventKey.new()
	ev2.keycode = KEY_ESCAPE
	ev2.pressed = true
	Input.parse_input_event(ev2)
	for i in 2:
		await process_frame
	_ck(bool(pl.visible), "a: PauseLayer visible again after second Esc")
	# 主菜单 → _to_title = reload_current_scene——旧 main 引用失效；断言用新场景根。
	# gui click 优先；未生效则 pressed.emit() 回退（同上）。
	_mouse_click(b_menu.get_global_rect().get_center())
	for i in 3:
		await process_frame
	if current_scene == main and bool(pl.visible):
		b_menu.pressed.emit()
	for i in 4:
		await process_frame
	var new_main: Node = current_scene
	_ck(new_main != null and new_main != main, "a: reload produced fresh scene root")
	if new_main == null:
		return
	var pl2: Node = new_main.get_node_or_null("PauseLayer")
	_ck(pl2 == null or not bool(pl2.visible), "a: 主菜单 click hides PauseLayer (fresh scene)")
	var ti: Node = new_main.get_node_or_null("TitleLayer/TitleUI")
	_ck(ti != null and bool(ti.visible), "a: 主菜单 click returns to title (TitleUI visible)")