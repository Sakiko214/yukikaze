# facility_cull_test.gd — W16b 性能缓解断言（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/facility_cull_test.gd
# (a) 设施合并视觉：每设施一个网格（子节点数 == 设施数；单 surface，非 N primitive）
# (b) 死设施隐藏其合并网格（可见性切换），活设施保持可见
# (c) 设施距离剔除：player 超 FAC_CULL_DIST → 全隐藏；近距 → 活设施可见
# (d) enemy_manager 距离剔除：超 CULL_DIST 敌机视觉节点 visible=false（位姿跳过），
#     阈内 visible=true；池节点不 free（_pools 回收路径复用）
# 退出码：全过 0，否则 1。
extends SceneTree

const Fac := preload("res://scripts/world/facilities.gd")
const EM := preload("res://scripts/game/enemy_manager.gd")

func _initialize() -> void:
	var fails := 0
	var facs: Array = [
		{"kind": "radar", "faction": "FAF", "x": 100.0, "y": 50.0, "z": 200.0, "alive": true, "destroyed": false},
		{"kind": "sam", "faction": "JAM", "x": -300.0, "y": 60.0, "z": 400.0, "alive": true, "destroyed": false},
		{"kind": "bunker", "faction": "FAF", "x": 500.0, "y": 70.0, "z": -600.0, "alive": true, "destroyed": false},
	]
	# (a) 一设施一合并网格
	var root: Node3D = Fac.build_facility_visuals(facs)
	if root.get_child_count() != facs.size():
		fails += 1
		print("FAIL merged child count ", root.get_child_count())
	for i in range(root.get_child_count()):
		var mi: MeshInstance3D = root.get_child(i)
		if mi.mesh == null or mi.mesh.get_surface_count() != 1:
			fails += 1
			print("FAIL merged surface count fac", i, " ", mi.mesh.get_surface_count() if mi.mesh else -1)
	# (b) 死设施隐藏
	facs[1]["destroyed"] = true
	Fac.set_visual_alive(root, facs)
	if root.get_child(1).visible or not root.get_child(0).visible or not root.get_child(2).visible:
		fails += 1
		print("FAIL dead-hide visible=", root.get_child(1).visible)
	facs[1]["destroyed"] = false
	# (c) 距离剔除
	Fac.cull_visuals(root, facs, Vector3(90000.0, 0.0, 90000.0))
	if root.get_child(0).visible or root.get_child(2).visible:
		fails += 1
		print("FAIL cull-far visible")
	Fac.cull_visuals(root, facs, Vector3(100.0, 50.0, 200.0))
	if not root.get_child(0).visible:
		fails += 1
		print("FAIL cull-near hidden")
	root.free()
	# (d) enemy_manager 距离剔除
	var em := EM.new()
	em.set_player(0.0, 0.0, 0.0, Quaternion.IDENTITY, true)
	em.st["enemies"] = [
		{"x": 5000.0, "y": 1000.0, "z": 0.0, "alive": true, "type": "delta", "ai": "jam"},
		{"x": 30000.0, "y": 1000.0, "z": 0.0, "alive": true, "type": "delta", "ai": "jam"},
	]
	em._sync_visuals(0.016)
	var near_ok := false
	var far_ok := false
	for e in em.st["enemies"]:
		var nd: Node3D = e.get("obj", null)
		if nd == null:
			fails += 1
			print("FAIL enemy visual node missing")
			continue
		if float(e["x"]) < 10000.0:
			near_ok = nd.visible
		else:
			far_ok = not nd.visible
	if not near_ok or not far_ok:
		fails += 1
		print("FAIL enemy cull near=", near_ok, " far=", far_ok)
	em.free()
	print("facility_cull_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)