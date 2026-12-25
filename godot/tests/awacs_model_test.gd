# awacs_model_test.gd — AWACS/B4 视觉模型断言（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/awacs_model_test.gd
# (a) 各段节点/网格存在且三角形数 >0（fuselage/belly/spine/wings L+R/booms L+R/tails L+R/
#     engines 0-3/ventral fins/radar main+base/belly pod/blade/lamps 0-3）
# (b) radome 为独立网格且位于机身脊背之上（awacs_radar_main.y=3.17 > spine 顶）
# (c) 全部 Node3D 变换有限（origin+basis）
# (d) b4：节点/网格 >0 + 变换有限 + 条纹改色发生（青绿/琥珀 albedo 出现）
# (e) radarSpin 子组存在且变换可旋转
# 退出码：全过 0，否则 1。
extends SceneTree

const Awacs := preload("res://scripts/model/awacs_model.gd")
const B4 := preload("res://scripts/model/b4_model.gd")
const GeometryHelpers := preload("res://scripts/model/geometry_helpers.gd")

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	print("awacs_model_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _cdist(a: Color, b: Color) -> float:
	var d := a - b
	return sqrt(d.r * d.r + d.g * d.g + d.b * d.b + d.a * d.a)

func _find(root: Node, node_name: String) -> Node:
	if root.name == node_name:
		return root
	for c in root.get_children():
		var r := _find(c, node_name)
		if r != null:
			return r
	return null

func _mesh_count(root: Node) -> int:
	var n := 0
	if root is MeshInstance3D:
		n += 1
	for c in root.get_children():
		n += _mesh_count(c)
	return n

func _tris(root: Node) -> int:
	var n := 0
	if root is MeshInstance3D:
		var mi: MeshInstance3D = root
		if mi.mesh != null:
			n += mi.mesh.surface_get_array_len(0) / 3
	for c in root.get_children():
		n += _tris(c)
	return n

func _t_a() -> void:
	var aw := Awacs.build_awacs()
	_ck(aw.name == "awacsGroup", "a0: 根节点名 awacsGroup")
	var sections := [
		"awacs_fuselage", "awacs_belly", "awacs_spine",
		"awacs_wing_L", "awacs_wing_R", "awacs_boom_L", "awacs_boom_R",
		"awacs_tail_L", "awacs_tail_R", "awacs_engine_0", "awacs_engine_1",
		"awacs_engine_2", "awacs_engine_3", "awacs_ventral_fin_0", "awacs_ventral_fin_1",
		"awacs_radar_main", "awacs_radar_base", "awacs_belly_pod", "awacs_datalink_blade",
		"awacs_lamp_0", "awacs_lamp_1", "awacs_lamp_2", "awacs_lamp_3",
	]
	for s in sections:
		var n := _find(aw, s)
		_ck(n != null, "a1: 段存在 %s" % s)
		if n != null:
			_ck(_mesh_count(n) > 0, "a2: %s 有网格" % s)
			_ck(_tris(n) > 0, "a3: %s 三角形 >0 (got %d)" % [s, _tris(n)])
	print("observed a: total_meshes=", _mesh_count(aw), " total_tris=", _tris(aw))

func _t_b() -> void:
	var aw := Awacs.build_awacs()
	var radar: Node = _find(aw, "awacs_radar_main")
	var spine: Node = _find(aw, "awacs_spine")
	_ck(radar != null and radar is Node3D, "b1: radar main 存在")
	_ck(abs(float((radar as Node3D).position.y) - 3.17) < 1e-5, "b2: radar y=3.17 (got %.6f)" % float((radar as Node3D).position.y))
	# spine 顶 ≈ 2.08+0.15=2.23 < 3.17 → radome 在脊背之上
	var spine_top := -1e9
	if spine is MeshInstance3D:
		var mi: MeshInstance3D = spine
		if mi.mesh != null:
			var arr := mi.mesh.surface_get_arrays(0)
			var vs: Array = arr[Mesh.ARRAY_VERTEX]
			for v_v in vs:
				spine_top = maxf(spine_top, float((v_v as Vector3).y))
	_ck(spine_top > 0.0 and 3.17 > spine_top, "b3: radome 高于脊背 (spine_top=%.2f)" % spine_top)
	var lens := _find(aw, "radarSpin_radome")
	_ck(lens != null, "b4: lens 独立网格在 radarSpin 下")
	print("observed b: spine_top=%.2f" % spine_top)

func _t_c() -> void:
	var aw := Awacs.build_awacs()
	var bad := 0
	var stack: Array = [aw]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is Node3D:
			var n3: Node3D = n
			var o: Vector3 = n3.position
			if not is_finite(o.x) or not is_finite(o.y) or not is_finite(o.z):
				bad += 1
			var cols: Array = [n3.basis.x, n3.basis.y, n3.basis.z]
			for bv_v in cols:
				var bv: Vector3 = bv_v
				if not is_finite(bv.x) or not is_finite(bv.y) or not is_finite(bv.z):
					bad += 1
	_ck(bad == 0, "c1: 全部变换有限 (bad=%d)" % bad)
	print("observed c: bad=", bad)

func _t_d() -> void:
	var b4 := B4.build_b4()
	_ck(b4.name == "b4Relay", "d1: 根节点名 b4Relay")
	_ck(_mesh_count(b4) > 0, "d2: b4 有网格 (%d)" % _mesh_count(b4))
	_ck(_tris(b4) > 0, "d3: b4 三角形 >0")
	var bad := 0
	var stack: Array = [b4]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is Node3D:
			var n3: Node3D = n
			var o: Vector3 = n3.position
			if not is_finite(o.x) or not is_finite(o.y) or not is_finite(o.z):
				bad += 1
	_ck(bad == 0, "d4: b4 变换有限")
	var striped := 0
	var stack2: Array = [b4]
	while not stack2.is_empty():
		var n2: Node = stack2.pop_back()
		for c in n2.get_children():
			stack2.append(c)
		if n2 is MeshInstance3D:
			var mi: MeshInstance3D = n2
			var sm2 := B4._surface_mat(mi)
			if sm2 != null:
				var c2: Color = sm2.albedo_color
				if _cdist(c2, GeometryHelpers.hex_color(B4.STRIPE_A)) < 1e-3 \
						or _cdist(c2, GeometryHelpers.hex_color(B4.STRIPE_B)) < 1e-3:
					striped += 1
	_ck(striped > 0, "d5: 条纹改色发生 (striped=%d)" % striped)
	var tag := _find(b4, "b4_tag")
	_ck(tag != null and tag is Sprite3D and (tag as Sprite3D).texture != null
		and (tag as Sprite3D).billboard == BaseMaterial3D.BILLBOARD_ENABLED,
		"d6: b4 标签 Sprite3D+纹理+billboard（上游 canvas sprite 等价）")
	print("observed d: meshes=", _mesh_count(b4), " striped=", striped)

func _t_e() -> void:
	var aw := Awacs.build_awacs()
	var radar: Node = _find(aw, Awacs.RADAR_MAIN_NAME)
	var spin := _find(aw, Awacs.RADAR_SPIN_NAME)
	_ck(spin != null and radar != null and spin.get_parent() == radar, "e1: radarSpin 为 radar main 子组")
	if spin is Node3D:
		var s3: Node3D = spin
		var b0 := s3.basis
		s3.rotation_degrees = Vector3(0.0, 30.0, 0.0)
		var b1 := s3.basis
		_ck(b0 != b1, "e2: rotation.y 可旋转")
		s3.rotation_degrees = Vector3.ZERO
		_ck(s3.basis == b0, "e3: 复位一致")
	_ck(absf(Awacs.RADAR_SPIN_RATE - 0.5) < 1e-9, "e4: 旋转律常数 0.5 rad/s")
	print("observed e: spin_rate=", Awacs.RADAR_SPIN_RATE)