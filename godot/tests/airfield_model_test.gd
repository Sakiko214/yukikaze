# airfield_model_test.gd — FAF 机场视觉模型移植合成测试（无渲染；headless 节点树检查）。
# 运行（README-godot.md 已验证的调用形态）：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     -s tests/airfield_model_test.gd
# 断言 (a) 区段清点（runway/hangars/tower/parked 节点+网格数 > 0；停放机 ×3）
#  (b) 跑道尺寸在移植常数内（160×1800 m）
#  (c) 全部变换有限（position/basis/mesh AABB）
#  (d) 机场锚点 = terrain.gd AF_X/AF_Z 且 y = 压平区高度（机场压平契约）
# 退出码：全过 0，否则 1。
extends SceneTree

const TerrainModule := preload("res://scripts/flight/terrain.gd")

var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _mesh_count(node: Node) -> int:
	var n := 0
	var stack: Array = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			n += 1
		for c in cur.get_children():
			stack.append(c)
	return n

func _init() -> void:
	var root := AirfieldModel.build_airfield()
	_t_a(root)
	_t_b(root)
	_t_c(root)
	_t_d(root)
	root.free()   # 仓库约定：节点树测试退出前释放（防 ObjectDB leak 警告）
	print("airfield_model_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _t_a(root: Node3D) -> void:
	var g_run := root.find_child("runway", false, false)
	var g_tax := root.find_child("taxiway", false, false)
	var g_light := root.find_child("lights", false, false)
	_ck(g_run != null and _mesh_count(g_run) > 0, "a: runway section meshes > 0")
	_ck(g_tax != null and _mesh_count(g_tax) > 0, "a: taxiway/apron section meshes > 0")
	_ck(g_light != null and _mesh_count(g_light) > 0, "a: lights section meshes > 0")
	var hangars := 0
	for i in 3:
		var g := root.find_child("hangar_%d" % i, false, false)
		if g != null and _mesh_count(g) > 0:
			hangars += 1
	_ck(hangars == 3, "a: 3 hangar sections with meshes (got %d)" % hangars)
	var tw := root.find_child("fafTower", false, false)
	_ck(tw != null and _mesh_count(tw) > 0, "a: tower section meshes > 0")
	_ck(tw != null and tw.find_child("radarSpin", false, false) != null,
		"a: radar spin group present")
	var tanks := root.find_child("tanks", false, false)
	_ck(tanks != null and _mesh_count(tanks) > 0, "a: tanks/windsock/comms meshes > 0")
	var parked := root.find_child("parked", false, false)
	_ck(parked != null, "a: parked section group")
	var jets := 0
	if parked != null:
		for c in parked.get_children():
			if c is Node3D and String(c.name).begins_with("faf_parked_"):
				jets += 1
	_ck(jets == 3, "a: 3 parked FAF jets (got %d)" % jets)

func _t_b(root: Node3D) -> void:
	var g_run := root.find_child("runway", false, false)
	var slab := g_run.find_child("af_asphalt", false, false)
	_ck(slab != null and slab is MeshInstance3D, "a: runway slab mesh node")
	if slab == null:
		return
	var ab: AABB = (slab as MeshInstance3D).mesh.get_aabb()
	_ck(absf(ab.size.x - 160.0) < 0.01 and absf(ab.size.z - 1800.0) < 0.01,
		"b: runway 160×1800 m (got %.1f×%.1f)" % [ab.size.x, ab.size.z])
	_ck(absf(ab.position.x + 80.0) < 0.01 and absf(ab.position.z + 900.0) < 0.01,
		"b: runway centered on local origin")

func _t_c(root: Node3D) -> void:
	var bad := 0
	var stack: Array = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Node3D:
			var n3: Node3D = cur
			var p := n3.position
			var b := n3.basis
			if not p.is_finite() or not b.x.is_finite() or not b.y.is_finite() or not b.z.is_finite():
				bad += 1
		if cur is MeshInstance3D:
			var ab: AABB = (cur as MeshInstance3D).mesh.get_aabb()
			if not ab.position.is_finite() or not ab.size.is_finite():
				bad += 1
		for c in cur.get_children():
			stack.append(c)
	_ck(bad == 0, "c: all transforms/mesh AABBs finite (bad %d)" % bad)

func _t_d(root: Node3D) -> void:
	_ck(absf(root.position.x - TerrainModule.AF_X) < 1e-9, "d: anchor x = AF_X")
	_ck(absf(root.position.z - TerrainModule.AF_Z) < 1e-9, "d: anchor z = AF_Z")
	var h := TerrainModule.terrain_height_at(TerrainModule.AF_X, TerrainModule.AF_Z)
	_ck(absf(root.position.y - h) < 0.01, "d: anchor y = terrain height at AF (flatten zone)")
	_ck(absf(h - TerrainModule.af_flat_y) < 0.01,
		"d: airport flatten applied at anchor (h %.1f vs flat %.1f)" % [h, TerrainModule.af_flat_y])
	var far := TerrainModule.terrain_height_at(TerrainModule.AF_X + 20000.0, TerrainModule.AF_Z)
	_ck(absf(far - TerrainModule.af_flat_y) > 1.0,
		"d: flatten footprint bounded (far point differs)")
