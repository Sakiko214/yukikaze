# airfield_model.gd — FAF 小型机场视觉模型移植（上游 index.html createFafAirfield 1563-1760、
#   initFafAirfield 1755-1762、updateFafAirfield 1763-1766；常数 AF_X/AF_Z 711、P_SCALE 1974=6）。
# Node3D 网格构建：块面（非索引）几何 + 逐面法线（GeometryHelpers.build_bucket_mesh，等价上游
#   computeVertexNormals-on-non-indexed），StandardMaterial3D（Lambert≈roughness1/metallic0；
#   上游 MeshBasicMaterial 的 bas 色 → UNSHADED）。上游对标线/灯点的 polygonOffset 不移植：
#   标线 y=0.31 高于道面 y=0.25 已防 Z-fighting（Godot 4 材质无 polygonOffset 等价项），见 README。
# 结构分组（与上游整场单 part() 分桶不同，按区段分组便于清点/测试）：
#   runway（道面板+标线+滑行道/停机坪板）/ lights（边灯/入口灯/进近灯/灯柱）/ hangars ×3 /
#   tower（含 radarSpin 旋转组）/ tanks（油罐×2+风向标+通信站）/ parked（FAF 机×3，
#   复用 EnemyModel.build("faf") 低多边形几何——上游 buildEnemyObj('faf') 的同源移植 geo）。
# 放置：root.position = (AF_X, terrain_height_at(AF_X,AF_Z), AF_Z)——机场压平区（terrain.gd
#   airport_flatten 契约）；world_wrap 机场重定位契约经 sync_root_to_airport() 接入。
class_name AirfieldModel
extends Node3D

const GeometryHelpers := preload("res://scripts/model/geometry_helpers.gd")
const EnemyModel := preload("res://scripts/model/enemy_model.gd")
const TerrainModule := preload("res://scripts/flight/terrain.gd")

const P_SCALE := 6.0                 # 上游 1974：模型→世界 ×6
const RADAR_RATE := 1.15             # 上游 updateFafAirfield：afRadar.rotation.y += dt*1.15
const RUNWAY_X0 := -80.0
const RUNWAY_X1 := 80.0
const RUNWAY_Z0 := -900.0
const RUNWAY_Z1 := 900.0
const HANGAR_Z := [-140.0, -35.0, 70.0]
const TOWER_POS := Vector3(280.0, 0.0, -275.0)
const PARK_SPOTS := [[300.0, -80.0], [300.0, 25.0], [300.0, 130.0]]
const TANKS := [[525.0, 215.0, 10.0, 11.0], [560.0, 215.0, 8.5, 10.0]]
const WINDSOCK_POS := Vector3(205.0, 0.0, -205.0)
const COMMS_POS := Vector3(205.0, 4.0, 265.0)

# 上游 lamCols/basCols（1567-1575）
const LAM := {
	"asphalt": 0x2f3740, "asphaltLight": 0x3c4652, "concrete": 0x535d68,
	"concreteLight": 0x6c7783, "white": 0xd8e0e6, "yellow": 0xd6a243,
	"hangarA": 0x4b5564, "hangarB": 0x56526b, "hangarC": 0x4c5c56,
	"roof": 0x3a434e, "doorDark": 0x222932, "towerBase": 0x4f5966,
	"towerShaft": 0x606c7b, "towerLight": 0x7d8998, "glass": 0x1b384a,
	"metal": 0x707b87,
}
const BAS := {"glassGlow": 0x3c86a3, "cyan": 0x67d8cc, "amber": 0xd89a43, "red": 0xd94b55}

# ---- 几何原语（上游 AFV/wI/part/solid/loft/ringXZ/plate/quad/box 等价）----
static func _v(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z)

static func _wj(i: int, n: int) -> int:
	return (i + 1) % n

static func _tri(bk: Dictionary, color: String, a: Vector3, b: Vector3, c: Vector3) -> void:
	var ba := b - a
	var ca := c - a
	if ba.cross(ca).length_squared() < 1e-14:
		return
	if not bk.has(color):
		bk[color] = []
	(bk[color] as Array).append([a, b, c])

static func _face(bk: Dictionary, color: String, list: Array) -> void:
	for i in range(1, list.size() - 1):
		_tri(bk, color, list[0], list[i], list[i + 1])

static func _solid(bk: Dictionary, a: Array, b: Array, cols: Array) -> void:
	_face(bk, cols[0], a)
	_face(bk, cols[1], b)
	for i in a.size():
		var j := _wj(i, a.size())
		_face(bk, cols[2], [a[i], a[j], b[j], b[i]])

static func _loft(bk: Dictionary, rings: Array, shade: Callable) -> void:
	var n: int = (rings[0] as Array).size()
	for k in range(rings.size() - 1):
		var r0: Array = rings[k]
		var r1: Array = rings[k + 1]
		for i in n:
			var j := _wj(i, n)
			_face(bk, String(shade.call(k, i)), [r0[i], r0[j], r1[j], r1[i]])

static func _ring_xz(n: int, x: float, y: float, z: float, rx: float, rz: float, rot: float) -> Array:
	var out: Array = []
	for i in n:
		var a := float(i) * TAU / float(n) + rot
		out.append(_v(x + cos(a) * rx, y, z + sin(a) * rz))
	return out

static func _plate(bk: Dictionary, x0: float, x1: float, z0: float, z1: float,
		y_top: float, y_bot: float, top_c: String, side_c: String, bot_c: String) -> void:
	var a := [_v(x0, y_top, z0), _v(x1, y_top, z0), _v(x1, y_top, z1), _v(x0, y_top, z1)]
	var b := [_v(x0, y_bot, z0), _v(x1, y_bot, z0), _v(x1, y_bot, z1), _v(x0, y_bot, z1)]
	_solid(bk, a, b, [top_c, bot_c, side_c])

static func _quad(bk: Dictionary, x0: float, x1: float, z0: float, z1: float,
		y: float, color: String) -> void:
	_face(bk, color, [_v(x0, y, z0), _v(x1, y, z0), _v(x1, y, z1), _v(x0, y, z1)])

static func _quad4(bk: Dictionary, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: String) -> void:
	_face(bk, color, [a, b, c, d])

static func _box(bk: Dictionary, cx: float, cy: float, cz: float, sx: float, sy: float,
		sz: float, cols: Array) -> void:
	var hx := sx / 2.0
	var hy := sy / 2.0
	var hz := sz / 2.0
	var a := [_v(cx - hx, cy + hy, cz - hz), _v(cx + hx, cy + hy, cz - hz),
		_v(cx + hx, cy + hy, cz + hz), _v(cx - hx, cy + hy, cz + hz)]
	var b: Array = []
	for p in a:
		b.append(_v((p as Vector3).x, cy - hy, (p as Vector3).z))
	_solid(bk, a, b, cols)

static func _material(color: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	if BAS.has(color):
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = GeometryHelpers.hex_color(int(BAS[color]))
	else:
		mat.albedo_color = GeometryHelpers.hex_color(int(LAM[color]))
		mat.metallic = 0.0
		mat.roughness = 1.0
	return mat

static func _finish(parent: Node, bk: Dictionary, prefix: String) -> void:
	for color in bk:
		var mesh := GeometryHelpers.build_bucket_mesh(bk[color])
		var mi := MeshInstance3D.new()
		mi.name = prefix + "_" + String(color)
		mi.mesh = mesh
		mi.material_override = _material(String(color))
		parent.add_child(mi)

# ---- 区段构建（局部 y=0 = 机场基准面；上游 1636-1745 逐式移植）----
static func _build_runway(bk_w: Dictionary, bk_y: Dictionary, bk_slab: Dictionary,
		bk_tax: Dictionary) -> void:
	_plate(bk_slab, RUNWAY_X0, RUNWAY_X1, RUNWAY_Z0, RUNWAY_Z1, 0.25, -0.3,
		"asphalt", "asphaltLight", "asphalt")
	_quad(bk_w, -72.0, -69.0, -860.0, 860.0, 0.31, "white")
	_quad(bk_w, 69.0, 72.0, -860.0, 860.0, 0.31, "white")
	for z in range(-820, 821, 80):
		_quad(bk_w, -2.2, 2.2, float(z), float(z) + 42.0, 0.31, "white")
	for s in [-1.0, 1.0]:
		var zb: float = s * 835.0
		for i in range(-4, 5):
			var xs := float(i) * 15.0
			if s > 0.0:
				_quad(bk_w, xs - 3.2, xs + 3.2, zb - 22.0, zb, 0.31, "white")
			else:
				_quad(bk_w, xs - 3.2, xs + 3.2, zb, zb + 22.0, 0.31, "white")
	for s in [-1.0, 1.0]:
		var za: float = s * 480.0
		_quad(bk_w, -31.0, -21.0, za - 22.0, za + 22.0, 0.31, "white")
		_quad(bk_w, 21.0, 31.0, za - 22.0, za + 22.0, 0.31, "white")
		for i in range(620, 701, 80):
			var zz: float = s * float(i)
			for xs in range(-28, 29, 56):
				for k in [-1.0, 0.0, 1.0]:
					_quad(bk_w, float(xs) - 2.0 + k * 5.5, float(xs) + 2.0 + k * 5.5,
						zz - 14.0, zz + 14.0, 0.31, "white")
	_plate(bk_tax, 80.0, 200.0, -55.0, 220.0, 0.22, -0.3,
		"concrete", "concreteLight", "asphalt")
	_quad(bk_y, 82.0, 198.0, 80.0, 85.0, 0.29, "yellow")
	_quad(bk_y, 120.0, 205.0, 150.0, 155.0, 0.29, "yellow")
	_plate(bk_tax, 200.0, 640.0, -255.0, 330.0, 0.23, -0.3,
		"concrete", "concreteLight", "asphalt")
	for z in range(-180, 181, 90):
		_quad(bk_y, 230.0, 420.0, float(z) - 1.5, float(z) + 1.5, 0.28, "yellow")
	for i in range(230, 451, 110):
		_quad(bk_y, float(i) - 1.5, float(i) + 1.5, -190.0, 200.0, 0.28, "yellow")

static func _build_lights(bk: Dictionary) -> void:
	for z in range(-900, 901, 150):
		for xs in [-86.0, 86.0]:
			var lc := "cyan" if int(z) % 300 == 0 else "amber"
			_quad4(bk, _v(xs - 1.6, 2.0, float(z) - 1.6), _v(xs + 1.6, 2.0, float(z) - 1.6),
				_v(xs + 1.6, 2.0, float(z) + 1.6), _v(xs - 1.6, 2.0, float(z) + 1.6), lc)
			_quad4(bk, _v(xs - 1.2, -0.2, float(z)), _v(xs + 1.2, -0.2, float(z)),
				_v(xs + 1.2, 2.0, float(z)), _v(xs - 1.2, 2.0, float(z)), "metal")
	for s in [-1.0, 1.0]:
		var zt: float = s * 905.0
		for i in range(-70, 71, 20):
			_quad4(bk, _v(float(i) - 1.4, 1.4, zt - 1.4), _v(float(i) + 1.4, 1.4, zt - 1.4),
				_v(float(i) + 1.4, 1.4, zt + 1.4), _v(float(i) - 1.4, 1.4, zt + 1.4), "cyan")
	for z in range(-1540, -959, 36):
		var zf := float(z)
		var cc := "amber" if zf > -1200.0 else "red"
		_quad4(bk, _v(-2.0, 2.4, zf - 2.0), _v(2.0, 2.4, zf - 2.0),
			_v(2.0, 2.4, zf + 2.0), _v(-2.0, 2.4, zf + 2.0), cc)
		for xs in range(-24, 25, 48):
			_quad4(bk, _v(float(xs) - 1.2, 1.6, zf - 1.2), _v(float(xs) + 1.2, 1.6, zf - 1.2),
				_v(float(xs) + 1.2, 1.6, zf + 1.2), _v(float(xs) - 1.2, 1.6, zf + 1.2), "amber")

static func _build_hangars(root: Node3D) -> void:
	var cols := ["hangarA", "hangarB", "hangarC"]
	for i in 3:
		var zc: float = float(HANGAR_Z[i])
		var z0: float = zc - 35.0
		var z1: float = zc + 35.0
		var xB := 505.0
		var xF := 455.0
		var bk: Dictionary = {}
		var prof_b := [_v(xB, -0.3, z0), _v(xB, 13.0, z0), _v(xB, 23.0, zc),
			_v(xB, 13.0, z1), _v(xB, -0.3, z1)]
		var prof_f: Array = []
		for p in prof_b:
			prof_f.append(_v(xF, (p as Vector3).y, (p as Vector3).z))
		_solid(bk, prof_b, prof_f, [cols[i], "roof", "roof"])
		var dx: float = xF - 0.3
		var dz0: float = z0 + 4.0
		var dz1: float = z1 - 4.0
		_quad4(bk, _v(dx, 0.2, dz0), _v(dx, 0.2, dz1), _v(dx, 11.2, dz1), _v(dx, 11.2, dz0), "doorDark")
		var y := 2.0
		while y < 11.0:                # 上游 for(ry=2; ry<11; ry+=2.2)
			_quad4(bk, _v(dx - 0.08, y, dz0 + 1.2), _v(dx - 0.08, y, dz1 - 1.2),
				_v(dx - 0.08, y + 0.25, dz1 - 1.2), _v(dx - 0.08, y + 0.25, dz0 + 1.2), "metal")
			y += 2.2
		_quad4(bk, _v(dx - 0.12, 10.6, dz0 + 1.2), _v(dx - 0.12, 10.6, dz1 - 1.2),
			_v(dx - 0.12, 10.95, dz1 - 1.2), _v(dx - 0.12, 10.95, dz0 + 1.2), "cyan")
		var dzl: float = dz0
		while dzl <= z1 - 4.0 + 1e-6:
			_quad4(bk, _v(xF + 1.0, 13.6, dzl - 1.5), _v(xF + 1.0, 13.6, dzl + 1.5),
				_v(xF + 4.0, 13.6, dzl + 1.5), _v(xF + 4.0, 13.6, dzl - 1.5), "amber")
			dzl += z1 - z0 - 8.0
		var grp := Node3D.new()
		grp.name = "hangar_%d" % i
		_finish(grp, bk, "af")
		root.add_child(grp)

static func _build_tower(root: Node3D) -> void:
	var bk: Dictionary = {}
	var tw := Node3D.new()
	tw.name = "fafTower"
	tw.position = TOWER_POS
	_box(bk, 0.0, 4.85, 0.0, 38.0, 10.3, 28.0, ["towerBase", "towerShaft", "towerBase"])
	_loft(bk, [_ring_xz(8, 0, 10, 0, 11, 10, PI / 8.0), _ring_xz(8, 0, 28, 0, 8.5, 7.6, PI / 8.0),
		_ring_xz(8, 0, 50, 0, 6.8, 6.2, PI / 8.0)],
		func(k: int, i: int) -> String: return "towerShaft" if i % 2 == 0 else "towerBase")
	_loft(bk, [_ring_xz(8, 0, 49.5, 0, 6.8, 6.2, PI / 8.0),
		_ring_xz(8, 0, 53.5, 0, 13.2, 12.2, PI / 8.0),
		_ring_xz(8, 0, 61.5, 0, 14.0, 12.8, PI / 8.0),
		_ring_xz(8, 0, 64.8, 0, 11.2, 10.2, PI / 8.0),
		_ring_xz(8, 0, 66.2, 0, 8.0, 7.2, PI / 8.0)],
		func(k: int, i: int) -> String:
			if k == 1:
				return "glass" if i % 2 == 0 else "glassGlow"
			if k == 2:
				return "glass"
			if k == 3:
				return "towerLight" if i % 2 == 0 else "towerBase"
			return "roof")
	var brim := _ring_xz(8, 0, 64.4, 0, 13.5, 12.2, PI / 8.0)
	var brim_lo: Array = []
	for p in brim:
		brim_lo.append(_v((p as Vector3).x, 63.8, (p as Vector3).z))
	_loft(bk, [brim_lo, brim], func(_k: int, _i: int) -> String: return "towerLight")
	_box(bk, 0.0, 67.2, 0.0, 17.0, 2.2, 15.0, ["towerLight", "roof", "roof"])
	_box(bk, 0.0, 74.5, 0.0, 1.8, 12.5, 1.8, ["metal", "towerBase", "metal"])
	_box(bk, 0.0, 79.0, 0.0, 9.5, 1.1, 1.4, ["metal", "towerBase", "metal"])
	_quad4(bk, _v(-1.8, 81.6, -1.8), _v(1.8, 81.6, -1.8), _v(1.8, 81.6, 1.8), _v(-1.8, 81.6, 1.8), "red")
	_quad4(bk, _v(-1.8, 80.0, -1.8), _v(1.8, 80.0, -1.8), _v(1.8, 81.6, -1.8), _v(-1.8, 81.6, -1.8), "red")
	_quad4(bk, _v(-1.8, 80.0, 1.8), _v(1.8, 80.0, 1.8), _v(1.8, 81.6, 1.8), _v(-1.8, 81.6, 1.8), "red")
	_finish(tw, bk, "af")
	# 旋转雷达组（上游 afRadar；update_airfield 旋转）
	var radar := Node3D.new()
	radar.name = "radarSpin"
	radar.position = Vector3(0.0, 80.5, 0.0)
	var rb: Dictionary = {}
	_box(rb, 0.0, 0.0, 0.0, 13.5, 3.2, 1.2, ["towerLight", "metal", "towerBase"])
	_box(rb, 0.0, -1.8, 0.0, 1.4, 2.8, 1.4, ["metal", "towerBase", "metal"])
	for s in [-1.0, 1.0]:
		_quad4(rb, _v(s * 6.4 - 0.7, 1.8, -0.7), _v(s * 6.4 + 0.7, 1.8, -0.7),
			_v(s * 6.4 + 0.7, 1.8, 0.7), _v(s * 6.4 - 0.7, 1.8, 0.7), "cyan")
	_finish(radar, rb, "af")
	tw.add_child(radar)
	root.add_child(tw)

static func _build_tanks(root: Node3D) -> void:
	var bk: Dictionary = {}
	for t in TANKS:
		var x := float(t[0])
		var z := float(t[1])
		var r := float(t[2])
		var h := float(t[3])
		var rings := [_ring_xz(12, x, 0.2, z, r, r, 0.0), _ring_xz(12, x, h, z, r, r, 0.0),
			_ring_xz(12, x, h + r * 0.35, z, r * 0.75, r * 0.75, 0.0),
			_ring_xz(12, x, h + r * 0.55, z, r * 0.28, r * 0.28, 0.0)]
		_loft(bk, rings, func(k: int, i: int) -> String:
			if i % 4 == 0:
				return "metal"
			return "concreteLight" if k >= 2 else "concrete")
		_face(bk, "metal", rings[3])
		_box(bk, x, h + r * 0.62, z, 1.6, 1.2, 1.6, ["metal", "towerBase", "metal"])
	# 风向标
	var wx := WINDSOCK_POS.x
	var wz := WINDSOCK_POS.z
	_loft(bk, [_ring_xz(6, wx, 0.0, wz, 0.35, 0.35, 0.0), _ring_xz(6, wx, 9.5, wz, 0.28, 0.28, 0.0)],
		func(_k: int, _i: int) -> String: return "metal")
	_box(bk, wx + 4.2, 9.1, wz, 5.2, 1.2, 1.4, ["yellow", "amber", "yellow"])
	_box(bk, wx + 1.4, 9.5, wz, 2.8, 0.35, 0.35, ["metal", "towerBase", "metal"])
	# 通信站
	_box(bk, COMMS_POS.x, COMMS_POS.y, COMMS_POS.z, 16.0, 8.0, 12.0,
		["towerBase", "towerShaft", "towerBase"])
	_loft(bk, [_ring_xz(6, COMMS_POS.x, 8.0, COMMS_POS.z, 0.5, 0.5, 0.0),
		_ring_xz(6, COMMS_POS.x, 22.0, COMMS_POS.z, 0.35, 0.35, 0.0)],
		func(_k: int, _i: int) -> String: return "metal")
	var grp := Node3D.new()
	grp.name = "tanks"
	_finish(grp, bk, "af")
	root.add_child(grp)

static func _jet_lift_y(jet: Node3D, p_scale: float) -> float:
	# 上游 jet.position.y = -bb.min.y + 0.5（缩放后 bbox 底贴停机坪 +0.5）
	var min_y := 1e18
	var stack: Array = [jet]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var acc := p_scale
		var cur: Node = n
		while cur != jet:
			if cur is Node3D:
				acc *= float((cur as Node3D).scale.y)
			cur = cur.get_parent()
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n
			var ab := mi.mesh.get_aabb()
			min_y = minf(min_y, float(ab.position.y) * acc)
		for c in n.get_children():
			stack.append(c)
	return -min_y + 0.5

# ---- 组装（上游 initFafAirfield 1755-1762）----
static func build_airfield() -> Node3D:
	var root := Node3D.new()
	root.name = "fafAirfield"
	var bk_w: Dictionary = {}
	var bk_y: Dictionary = {}
	var bk_slab: Dictionary = {}
	var bk_tax: Dictionary = {}
	_build_runway(bk_w, bk_y, bk_slab, bk_tax)
	var bk_run: Dictionary = {}
	for c in bk_slab:
		bk_run[c] = bk_slab[c]
	for c in bk_w:
		if bk_run.has(c):
			bk_run[c] = bk_run[c] + bk_w[c]
		else:
			bk_run[c] = bk_w[c]
	var g_run := Node3D.new()
	g_run.name = "runway"
	_finish(g_run, bk_run, "af")
	var g_tax := Node3D.new()
	g_tax.name = "taxiway"
	var bk_tax2: Dictionary = {}
	for c in bk_tax:
		bk_tax2[c] = bk_tax[c]
	for c in bk_y:
		if bk_tax2.has(c):
			bk_tax2[c] = bk_tax2[c] + bk_y[c]
		else:
			bk_tax2[c] = bk_y[c]
	_finish(g_tax, bk_tax2, "af")
	root.add_child(g_run)
	root.add_child(g_tax)
	var g_light := Node3D.new()
	g_light.name = "lights"
	var bk_l: Dictionary = {}
	_build_lights(bk_l)
	_finish(g_light, bk_l, "af")
	root.add_child(g_light)
	_build_hangars(root)
	_build_tower(root)
	_build_tanks(root)
	var g_park := Node3D.new()
	g_park.name = "parked"
	root.add_child(g_park)
	# 停放机挂到 parked 组（_build_parked 直接 add 到 root 的变体：改挂 g_park）
	var bk_dummy: Dictionary = {}
	_build_parked_into(g_park)
	var base_y := TerrainModule.terrain_height_at(TerrainModule.AF_X, TerrainModule.AF_Z)
	root.position = Vector3(TerrainModule.AF_X, base_y, TerrainModule.AF_Z)
	return root

static func _build_parked_into(parent: Node3D) -> void:
	for i in 3:
		var jet := EnemyModel.build("faf")
		jet.name = "faf_parked_%d" % i
		jet.rotation = Vector3(0.0, PI * 0.5, 0.0)
		jet.scale = Vector3(P_SCALE, P_SCALE, P_SCALE)
		jet.position = Vector3(float(PARK_SPOTS[i][0]), _jet_lift_y(jet, P_SCALE),
			float(PARK_SPOTS[i][1]))
		parent.add_child(jet)

# ---- world_wrap 机场重定位契约（airport tracker {x,z} → root 位置）----
static func sync_root_to_airport(root: Node3D, airport: Dictionary) -> void:
	root.position.x = float(airport.get("x", root.position.x))
	root.position.z = float(airport.get("z", root.position.z))

# ---- 每帧更新（上游 updateFafAirfield：只转雷达组）----
static func update_airfield(dt: float, root: Node3D) -> void:
	var radar := root.find_child("radarSpin", true, false)
	if radar != null and radar is Node3D:
		(radar as Node3D).rotation.y += dt * RADAR_RATE
