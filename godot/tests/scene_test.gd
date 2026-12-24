extends SceneTree
# tests/scene_test.gd — P2a-1 场景结构无头验证（headless SceneTree）。
# 运行（已验证形态）：
#   godot_console.exe --headless --path <godot-dir> -s tests/scene_test.gd
# 断言：
#   T1 地形网格顶点/三角形计数 = 2·N²·3 非索引（N=YUKIKAZE_TERRAIN_GRID 或默认 352）
#   T2 SkyDome + SeaClouds（26 Sprite3D）节点存在
#   T3 截图钩子参数解析（伪参数注入）：路径/帧数/默认 90/网格覆盖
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
	print("=== P2a-1 scene tests — Godot ", Engine.get_version_info().string, " ===")
	call_deferred("_run_tests")

func _run_tests() -> void:
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	# T1 — terrain mesh counts
	var tm := main.get_node_or_null("TerrainMesh") as MeshInstance3D
	if tm == null or tm.mesh == null:
		_fail("T1", "TerrainMesh mesh missing")
	else:
		var am := tm.mesh as ArrayMesh
		var arr := am.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: int = main._grid_n
		var expected_verts := 6 * n * n
		var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		if verts.size() != expected_verts or normals.size() != expected_verts or uvs.size() != expected_verts:
			_fail("T1", "counts verts=%d normals=%d uvs=%d expected=%d (grid=%d)" % [
				verts.size(), normals.size(), uvs.size(), expected_verts, n])
		else:
			# 非平面性抽查：顶点高度应有变化（网格非零起伏）
			var h_min := 1e18
			var h_max := -1e18
			for i in range(0, verts.size(), 997):
				var y := verts[i].y
				h_min = minf(h_min, y)
				h_max = maxf(h_max, y)
			if h_max - h_min < 10.0:
				_fail("T1", "terrain looks flat: h range %.1f..%.1f" % [h_min, h_max])
			else:
				_pass("T1 (terrain %d verts = 6·%d², h range %.0f..%.0f)" % [expected_verts, n, h_min, h_max])
	# T2 — sky dome + sea clouds
	var sky := main.get_node_or_null("SkyDome")
	var clouds := main.get_node_or_null("SeaClouds")
	if sky == null or clouds == null:
		_fail("T2", "SkyDome or SeaClouds missing (sky=%s clouds=%s)" % [str(sky != null), str(clouds != null)])
	else:
		var sprite_count := 0
		for c in clouds.get_children():
			if c is Sprite3D:
				sprite_count += 1
		if sprite_count != 26:
			_fail("T2", "expected 26 cloud sprites, got %d" % sprite_count)
		else:
			_pass("T2 (SkyDome + 26 SeaCloud sprites)")
	# T3 — screenshot hook arg parsing (fake args)
	main._parse_shot_args(PackedStringArray(["YUKIKAZE_SHOT=C:/tmp/shot_a.png", "YUKIKAZE_SHOT_FRAMES=5"]), "")
	if main._shot_path != "C:/tmp/shot_a.png" or main._shot_frames != 5 or not main._shot_pending:
		_fail("T3", "explicit args wrong: path=%s frames=%d pending=%s" % [main._shot_path, main._shot_frames, str(main._shot_pending)])
	else:
		main._parse_shot_args(PackedStringArray(["YUKIKAZE_SHOT=C:/tmp/shot_b.png"]), "")
		if main._shot_frames != 90:
			_fail("T3", "default frames should be 90, got %d" % main._shot_frames)
		else:
			main._parse_shot_args(PackedStringArray(), "257")
			if main._grid_n != 257:
				_fail("T3", "env grid override failed: %d" % main._grid_n)
			else:
				_pass("T3 (shot args: path/frames/default-90/env-grid)")
	# harness false-green guard
	if results.size() != 3:
		failures += 1
		print("FAIL harness: only %d/3 tests recorded: %s" % [results.size(), str(results)])
	if failures == 0:
		print("ALL PASS (3 tests)")
		quit(0)
	else:
		print("FAILURES: ", failures)
		quit(1)