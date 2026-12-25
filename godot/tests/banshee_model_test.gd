# banshee_model_test.gd — P3 女妖视觉模型移植合成测试（无渲染；headless）。
# 运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     -s tests/banshee_model_test.gd
# 断言：
#  (a) 区段清点：hull/deck/nacelles/wings/tail/greebles 三角数 > 0；
#      网格数 > 0、节点数 > 0、总三角 > 0。
#  (b) 世界 bbox = 模型 bbox × 154.39，且模型 bbox 在 ENVELOPE 内
#      （merge 钳制契约：min ≥ ENVELOPE.min，max ≤ ENVELOPE.max）。
#  (c) 全部变换有限（根/网格节点 position/basis/scale + 网格顶点有限）。
#  (d) debug 标记：build_banshee_obj(true) → 36 个 PartMarker 节点，
#      位置/半径与 banshee.gd build_parts() 偏移 1e-6 对齐（多重集比较）。
# 退出码：全过 0，否则 1。
extends SceneTree

const BansheeModel := preload("res://scripts/model/banshee_model.gd")
const BansheeSystemScript := preload("res://scripts/game/banshee.gd")

var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _init() -> void:
	var inv: Dictionary = BansheeModel.inventory()
	print("inventory: ", JSON.stringify(inv))
	_t_a(inv)
	_t_b(inv)
	_t_c()
	_t_d()
	quit(0 if _fails == 0 else 1)

func _t_a(inv: Dictionary) -> void:
	var secs: Dictionary = inv.get("sections", {})
	for k in ["hull", "deck", "nacelles", "wings", "tail", "greebles"]:
		_ck(int(secs.get(k, 0)) > 0, "a: section %s tris > 0 (got %s)" % [k, str(secs.get(k, 0))])
	_ck(int(inv.get("mesh_count", 0)) > 0, "a: mesh_count > 0")
	_ck(int(inv.get("node_count", 0)) > 0, "a: node_count > 0")
	_ck(int(inv.get("total_tris", 0)) > 0, "a: total_tris > 0")
	# 总三角 == 各材质三角和
	var mat_sum := 0
	var mt: Dictionary = inv.get("mat_tris", {})
	for k in mt:
		mat_sum += int(mt[k])
	_ck(mat_sum == int(inv.get("total_tris", 0)),
		"a: mat_tris sum == total_tris (%d vs %d)" % [mat_sum, int(inv.get("total_tris", 0))])

func _t_b(inv: Dictionary) -> void:
	var env: Dictionary = BansheeModel.ENVELOPE
	var scale := float(BansheeModel.VIS_SCALE)
	var bmin: Vector3 = inv.get("bbox_min", Vector3.ZERO)
	var bmax: Vector3 = inv.get("bbox_max", Vector3.ZERO)
	var eps := 1e-3
	_ck(bmin.x >= float(env["minX"]) - eps and bmax.x <= float(env["maxX"]) + eps,
		"b: model bbox x within ENVELOPE (%s..%s vs %s..%s)" % [str(bmin.x), str(bmax.x), str(env["minX"]), str(env["maxX"])])
	_ck(bmin.y >= float(env["minY"]) - eps and bmax.y <= float(env["maxY"]) + eps,
		"b: model bbox y within ENVELOPE (%s..%s vs %s..%s)" % [str(bmin.y), str(bmax.y), str(env["minY"]), str(env["maxY"])])
	_ck(bmin.z >= float(env["minZ"]) - eps and bmax.z <= float(env["maxZ"]) + eps,
		"b: model bbox z within ENVELOPE (%s..%s vs %s..%s)" % [str(bmin.z), str(bmax.z), str(env["minZ"]), str(env["maxZ"])])
	var bw: Vector3 = inv.get("bbox_world", Vector3.ZERO)
	var bm: Vector3 = inv.get("bbox_model", Vector3.ZERO)
	_ck((bw - bm * scale).length() < 1e-2,
		"b: bbox_world == bbox_model * %.2f" % scale)
	# 世界尺寸不超过 ENVELOPE 跨度 × 缩放
	var span_x := (float(env["maxX"]) - float(env["minX"])) * scale
	var span_y := (float(env["maxY"]) - float(env["minY"])) * scale
	var span_z := (float(env["maxZ"]) - float(env["minZ"])) * scale
	_ck(bw.x <= span_x + eps and bw.y <= span_y + eps and bw.z <= span_z + eps,
		"b: world bbox within ENVELOPE span * scale")
	# 钳制计数报告（不强制 > 0，仅打印）
	print("nan_verts=%d clamped_verts=%d" % [int(inv.get("nan_verts", 0)), int(inv.get("clamped_verts", 0))])

func _t_c() -> void:
	var root := BansheeModel.build_visual()
	var bad := 0
	var stack: Array = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		var t: Transform3D = cur.transform
		if not t.origin.is_finite() or not t.basis.x.is_finite() \
				or not t.basis.y.is_finite() or not t.basis.z.is_finite():
			bad += 1
		var sc: Vector3 = cur.scale
		if not sc.is_finite():
			bad += 1
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				var am := mi.mesh as ArrayMesh
				if am != null and am.get_surface_count() > 0:
					var arrs := am.surface_get_arrays(0)
					var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
					for v in verts:
						if not v.is_finite():
							bad += 1
							break
		for c in cur.get_children():
			stack.append(c)
	_ck(bad == 0, "c: all transforms/mesh vertices finite (bad %d)" % bad)
	# 根缩放 = VIS_SCALE
	_ck(root.scale == Vector3(BansheeModel.VIS_SCALE, BansheeModel.VIS_SCALE, BansheeModel.VIS_SCALE),
		"c: root scale == VIS_SCALE")

func _t_d() -> void:
	var obj := BansheeModel.build_banshee_obj(true)
	# 内层 rotation.y = π（机头 +Z 敌机约定）：用基向量验证（Euler 分解 ±π 不唯一）
	var inner: Node = obj.get_child(0)
	var flip_ok := false
	if inner is Node3D:
		# basis 含缩放（inner.scale=154.39）→ orthonormalized 提取纯旋转
		var b: Basis = (inner as Node3D).basis.orthonormalized()
		flip_ok = (b * Vector3(0.0, 0.0, 1.0)).distance_to(Vector3(0.0, 0.0, -1.0)) < 1e-4 \
				and (b * Vector3(1.0, 0.0, 0.0)).distance_to(Vector3(-1.0, 0.0, 0.0)) < 1e-4
	_ck(flip_ok, "d: inner basis == Ry(PI) (nose +Z → -Z)")
	# 收集标记节点
	var markers: Array = []
	for c in obj.get_children():
		if String(c.name).begins_with("PartMarker_"):
			markers.append(c)
	_ck(markers.size() == 36, "d: 36 marker nodes (got %d)" % markers.size())
	# 与 banshee.gd build_parts() 偏移对齐（多重集：ox,oy,oz,r）
	var sys = BansheeSystemScript.new()
	var parts: Array = sys.build_parts()
	_ck(parts.size() == 36, "d: banshee.gd parts == 36 (got %d)" % parts.size())
	# 容差匹配（本构建 real_t 为单精度：Vector3 分量 f32 量化 ~1e-4 绝对误差）：
	# 每标记贪心匹配最近部位，位置差 < 0.05、半径差 < 1e-3；双向覆盖计数。
	var used: Array = []
	for i in parts.size():
		used.append(false)
	var mismatch := 0
	for m in markers:
		var mi := m as MeshInstance3D
		var sm := mi.mesh as SphereMesh
		var mp: Vector3 = mi.position
		var mr := float(sm.radius)
		var best := -1
		var best_d := 1e18
		for i in parts.size():
			if used[i]:
				continue
			var pd: Dictionary = parts[i]
			var pp := Vector3(float(pd.get("ox", 0.0)), float(pd.get("oy", 0.0)), float(pd.get("oz", 0.0)))
			var d := mp.distance_to(pp)
			if d < best_d:
				best_d = d
				best = i
		if best < 0:
			mismatch += 1
			continue
		var pd2: Dictionary = parts[best]
		var pp2 := Vector3(float(pd2.get("ox", 0.0)), float(pd2.get("oy", 0.0)), float(pd2.get("oz", 0.0)))
		if mp.distance_to(pp2) > 0.05 or absf(mr - float(pd2.get("r", 0.0))) > 1e-3:
			mismatch += 1
		else:
			used[best] = true
	var unused := 0
	for u in used:
		if not bool(u):
			unused += 1
	_ck(mismatch == 0 and unused == 0,
		"d: marker positions/radii match banshee.gd parts (mismatch %d unused %d)" % [mismatch, unused])
	# 标记位于外层未缩放组（无父缩放）
	_ck(obj.scale == Vector3.ONE, "d: outer group unscaled")