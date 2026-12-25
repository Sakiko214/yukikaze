# enemy_lod_test.gd — W19 敌机距离 LOD 断言（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/enemy_lod_test.gd
# (a) 四机型三档三角形单调递减（tier0 > tier1 > tier2 > 0）
# (b) 三档锚点/bbox 中心同构（≤1.5 m，换档不可见）
# (c) manager 分档指派：3km→0 / 8km→1 / 16km→2 / 22km 剔除（visible=false）
# (d) 迟滞：阈值 ±300m 振荡不换档；±700m 穿越换档
# (e) 全部档位变换有限
# 退出码：全过 0，否则 1。
extends SceneTree

const EnemyModel := preload("res://scripts/model/enemy_model.gd")
const EnemyManager := preload("res://scripts/game/enemy_manager.gd")

const TYPES: Array = ["delta", "faf", "dk", "mimic"]

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	print("enemy_lod_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _world_bbox_center(node: Node3D) -> Vector3:
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	var stack: Array = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n
			if mi.mesh == null:
				continue
			var ab: AABB = mi.get_aabb()
			for corner_v in [
				ab.position, ab.position + Vector3(ab.size.x, 0, 0),
				ab.position + Vector3(0, ab.size.y, 0),
				ab.position + Vector3(0, 0, ab.size.z),
				ab.position + Vector3(ab.size.x, ab.size.y, 0),
				ab.position + Vector3(ab.size.x, 0, ab.size.z),
				ab.position + Vector3(0, ab.size.y, ab.size.z),
				ab.position + ab.size,
			]:
				var w: Vector3 = mi.global_transform * (corner_v as Vector3)
				mn = mn.min(w)
				mx = mx.max(w)
	if mn.x == INF:
		return Vector3.ZERO
	return (mn + mx) * 0.5

func _t_a() -> void:
	for t_v in TYPES:
		var type := String(t_v)
		var inv0: Dictionary = EnemyModel.inventory(type, 0)
		var inv1: Dictionary = EnemyModel.inventory(type, 1)
		var inv2: Dictionary = EnemyModel.inventory(type, 2)
		var t0 := int(inv0.get("tris", 0))
		var t1 := int(inv1.get("tris", 0))
		var t2 := int(inv2.get("tris", 0))
		_ck(t0 > t1 and t1 > t2 and t2 > 0,
			"a: %s 三角形单调 %d>%d>%d>0 (got %d/%d/%d)" % [type, t0, t1, t2, t0, t1, t2])
		print("observed a: ", type, " tris t0/t1/t2=", t0, "/", t1, "/", t2)

func _t_b() -> void:
	for t_v in TYPES:
		var type := String(t_v)
		var c0 := _world_bbox_center(EnemyModel.build_lod(type, 0))
		var c1 := _world_bbox_center(EnemyModel.build_lod(type, 1))
		var c2 := _world_bbox_center(EnemyModel.build_lod(type, 2))
		var d1 := c1.distance_to(c0)
		var d2 := c2.distance_to(c0)
		_ck(d1 <= 1.5 and d2 <= 1.5,
			"b: %s 锚点中心同构 (d1=%.3f d2=%.3f)" % [type, d1, d2])
		print("observed b: ", type, " center_d=", d1, "/", d2)

func _mk_ent(x: float, y: float, z: float) -> Dictionary:
	return {
		"type": "delta", "alive": true, "hp": 4.0, "hpMax": 4.0,
		"x": x, "y": y, "z": z, "spd": 300.0, "r": 14.0, "t": 0.0,
		"tgt": null, "state": "patrol", "stateT": 0.0, "pt": null,
		"heading": { "x": 0.0, "y": 0.0, "z": -1.0 }, "orbitDir": 1,
		"vx": 0.0, "vy": 0.0, "vz": 0.0, "ai": "jam", "noseZ": 1,
		"flash": 0.0, "dying": 0.0, "mimic": false, "hitR": 12.6,
	}

func _mk_mgr() -> Dictionary:
	var mgr := EnemyManager.new()
	root.add_child(mgr)
	mgr.ensure_state()
	mgr.set_player(0.0, 0.0, 0.0, Quaternion.IDENTITY, true)
	return { "mgr": mgr }

func _t_c() -> void:
	var ctx := _mk_mgr()
	var mgr: Node = ctx.mgr
	var ents: Array = [_mk_ent(3000.0, 0.0, 0.0), _mk_ent(8000.0, 0.0, 0.0),
		_mk_ent(16000.0, 0.0, 0.0), _mk_ent(22000.0, 0.0, 0.0)]
	mgr.st["enemies"] = ents
	mgr.st["friendlies"] = []
	mgr.st["anomalies"] = []
	mgr.tick(0.6)
	var tiers: Dictionary = mgr.lod_tiers()
	_ck(int(tiers.get(int(ents[0].get("_vid", 0)), -9)) == 0, "c1: 3km → tier0 (got %s)" % str(tiers))
	_ck(int(tiers.get(int(ents[1].get("_vid", 0)), -9)) == 1, "c2: 8km → tier1")
	_ck(int(tiers.get(int(ents[2].get("_vid", 0)), -9)) == 2, "c3: 16km → tier2")
	# 22km 剔除：节点不可见
	var culled_node: Node = null
	for e_v in mgr._active:
		var e: Dictionary = e_v
		if int(e["owner"]) == int(ents[3].get("_vid", 0)):
			culled_node = e["node"]
	_ck(culled_node != null and not bool((culled_node as Node3D).visible), "c4: 22km 剔除")
	print("observed c: ", str(tiers))

func _t_d() -> void:
	var ctx := _mk_mgr()
	var mgr: Node = ctx.mgr
	var ent := _mk_ent(5000.0, 0.0, 0.0)
	mgr.st["enemies"] = [ent]
	mgr.st["friendlies"] = []
	mgr.st["anomalies"] = []
	mgr.tick(0.6)
	var tiers: Dictionary = mgr.lod_tiers()
	var vid := int(ent.get("_vid", 0))
	_ck(int(tiers.get(vid, -9)) == 0, "d0: 初始 5000 → tier0")
	# ±300m 振荡不换档
	for x_v in [5300.0, 4700.0, 5300.0]:
		ent.x = float(x_v)
		mgr.tick(0.6)
		_ck(int(mgr.lod_tiers().get(vid, -9)) == 0, "d1: ±300 振荡不换档 (x=%s)" % str(x_v))
	# ±700m 穿越换档
	ent.x = 5700.0
	mgr.tick(0.6)
	_ck(int(mgr.lod_tiers().get(vid, -9)) == 1, "d2: 5700 穿越 → tier1")
	ent.x = 4300.0
	mgr.tick(0.6)
	_ck(int(mgr.lod_tiers().get(vid, -9)) == 0, "d3: 4300 穿越 → tier0")
	print("observed d: final=", str(mgr.lod_tiers()))

func _t_e() -> void:
	for t_v in TYPES:
		var type := String(t_v)
		for lod in [0, 1, 2]:
			var g: Node3D = EnemyModel.build_lod(type, lod)
			var bad := 0
			var stack: Array = [g]
			while not stack.is_empty():
				var n: Node = stack.pop_back()
				for c in n.get_children():
					stack.append(c)
				if n is Node3D:
					var n3: Node3D = n
					var p: Vector3 = n3.position
					var s: Vector3 = n3.scale
					if not is_finite(p.x) or not is_finite(p.y) or not is_finite(p.z):
						bad += 1
					if not is_finite(s.x) or not is_finite(s.y) or not is_finite(s.z):
						bad += 1
					var cols: Array = [n3.basis.x, n3.basis.y, n3.basis.z]
					for bv_v in cols:
						var bv: Vector3 = bv_v
						if not is_finite(bv.x) or not is_finite(bv.y) or not is_finite(bv.z):
							bad += 1
			_ck(bad == 0, "e: %s lod%d 变换有限 (bad=%d)" % [type, lod, bad])
	print("observed e: ok")