# awacs_model.gd — P5 deferred visual：createSciFiAWACS 移植（index.html 4357-4676 当前锚点；
# PAL 4234-4243；几何工具 loftZ/loftSections/nacelleGeo/fixWinding 4247-4356）。
# Node3D 网格构建约定同 airfield_model：块面（非索引）三角形桶 + GeometryHelpers.build_bucket_mesh
# （逐面法线，无 flatShading）+ StandardMaterial3D（Lambert≈roughness1/metallic0；glow 键 UNSHADED）。
# 上游节点名逐字保留（awacsGroup/awacs_fuselage/awacs_wing_L/...）；多色段每色一个合并网格，
# 命名 <段>_<颜色>。radarSpin 子组：上游 6852 对 awacs_radar_main 整组 rotation.y += 0.5·dt
# （只改 rotation.y）——本移植 lens/strip 置于 awacs_radar_main 下的 radarSpin 子组（单位变换），
# 旋转律消费侧对 awacs_radar_main 或 radarSpin 任一施加等价。
class_name AwacsModel
extends RefCounted

const GeometryHelpers := preload("res://scripts/model/geometry_helpers.gd")

# PAL（4234-4243）
const PAL := {
	"hull": 0x5d6b78, "hull2": 0x707487, "belly": 0xcfd4dc, "radome": 0x263340,
	"dark": 0x3a4650, "teal": 0x58d6c2, "amber": 0xe6b830, "engIn": 0x4a1a14,
}
# glow（MeshBasicMaterial ≈ UNSHADED）
const GLOW := {"glowT": 0x7fe8e0, "glowA": 0xffcf6a, "glowR": 0xff8a55}
const RADAR_SPIN_NAME := "radarSpin"
const RADAR_MAIN_NAME := "awacs_radar_main"
const RADAR_SPIN_RATE := 0.5    # 上游 6852：rotation.y += 0.5·dt

# ---- 桶原语（airfield_model 同构）----
static func _tri(bk: Dictionary, color: String, a: Vector3, b: Vector3, c: Vector3) -> void:
	var ba := b - a
	var ca := c - a
	if ba.cross(ca).length_squared() < 1e-14:
		return
	if not bk.has(color):
		bk[color] = []
	(bk[color] as Array).append([a, b, c])

static func _fix_winding(bk: Dictionary, color: String) -> void:
	# 上游 fixWinding：闭合实体有符号体积为负 → 全翻
	var arr: Array = bk[color]
	var vol := 0.0
	for t_v in arr:
		var t: Array = t_v
		var a: Vector3 = t[0]
		var b: Vector3 = t[1]
		var c: Vector3 = t[2]
		vol += a.x * (b.y * c.z - b.z * c.y) - a.y * (b.x * c.z - b.z * c.x) \
			+ a.z * (b.x * c.y - b.y * c.x)
	if vol < 0.0:
		for i in range(arr.size()):
			arr[i] = [(arr[i] as Array)[0], (arr[i] as Array)[2], (arr[i] as Array)[1]]

static func _loft_z(bk: Dictionary, color: String, rings: Array, prof: Array,
		cap: bool = true) -> void:
	# 上游 loftZ：ring 顶点 = (prof.x·hw, prof.y·hh + yo, z)
	var pts: Array = []
	for rg_v in rings:
		var rg: Dictionary = rg_v
		var ring: Array = []
		for p_v in prof:
			var p: Vector2 = p_v
			ring.append(Vector3(p.x * float(rg.hw), p.y * float(rg.hh) + float(rg.yo), float(rg.z)))
		pts.append(ring)
	for ri in range(rings.size() - 1):
		var a: Array = pts[ri]
		var b: Array = pts[ri + 1]
		var n: int = prof.size()
		for k in n:
			var k1 := (k + 1) % n
			_tri(bk, color, a[k], b[k], b[k1])
			_tri(bk, color, a[k], b[k1], a[k1])
	if cap:
		var first: Array = pts[0]
		var last: Array = pts[pts.size() - 1]
		for k in range(1, prof.size() - 1):
			_tri(bk, color, first[0], first[k + 1], first[k])
			_tri(bk, color, last[0], last[k], last[k + 1])
		_fix_winding(bk, color)

static func _loft_sections(bk: Dictionary, color: String, sections: Array) -> void:
	# 上游 loftSections：4 点截面（LE,+厚,TE,−厚）
	for i in range(sections.size() - 1):
		var a: Array = sections[i]
		var b: Array = sections[i + 1]
		for k in 4:
			var k1 := (k + 1) % 4
			_tri(bk, color, a[k], b[k], b[k1])
			_tri(bk, color, a[k], b[k1], a[k1])
	var f0: Array = sections[0]
	var fN: Array = sections[sections.size() - 1]
	_tri(bk, color, f0[0], f0[1], f0[2])
	_tri(bk, color, f0[0], f0[2], f0[3])
	_tri(bk, color, fN[0], fN[2], fN[1])
	_tri(bk, color, fN[0], fN[3], fN[2])
	_fix_winding(bk, color)

static func _circle_prof(n: int) -> Array:
	var out: Array = []
	for i in n:
		var a := TAU * float(i) / float(n)
		out.append(Vector2(cos(a), sin(a)))
	return out

static func _sphere(bk: Dictionary, color: String, center: Vector3, r: float,
		ws: int = 6, hs: int = 4) -> void:
	# UV 球（上游 SphereGeometry(r, ws, hs) 等价；极点退化三角形由 _tri 丢弃）
	var rings: Array = []
	for j in range(hs + 1):
		var phi := PI * float(j) / float(hs)
		var ring: Array = []
		for i in range(ws):
			var th := TAU * float(i) / float(ws)
			ring.append(center + Vector3(sin(phi) * cos(th) * r, cos(phi) * r, sin(phi) * sin(th) * r))
		rings.append(ring)
	for j in range(hs):
		var a: Array = rings[j]
		var b: Array = rings[j + 1]
		for i in range(ws):
			var k1 := (i + 1) % ws
			_tri(bk, color, a[i], b[i], b[k1])
			_tri(bk, color, a[i], b[k1], a[k1])

static func _cyl(bk: Dictionary, color: String, center: Vector3, r_top: float,
		r_bot: float, h: float, seg: int = 8, open: bool = false) -> void:
	var top: Array = []
	var bot: Array = []
	for i in range(seg):
		var a := TAU * float(i) / float(seg)
		top.append(center + Vector3(cos(a) * r_top, h / 2.0, sin(a) * r_top))
		bot.append(center + Vector3(cos(a) * r_bot, -h / 2.0, sin(a) * r_bot))
	for i in range(seg):
		var k1 := (i + 1) % seg
		_tri(bk, color, top[i], bot[i], bot[k1])
		_tri(bk, color, top[i], bot[k1], top[k1])
	if not open:
		for i in range(1, seg - 1):
			_tri(bk, color, top[0], top[i], top[i + 1])
			_tri(bk, color, bot[0], bot[i + 1], bot[i])

static func _disc_z(bk: Dictionary, color: String, center: Vector3, r: float,
		seg: int = 10) -> void:
	# CircleGeometry：XY 平面扇形（朝 +Z）
	var ring: Array = []
	for i in range(seg):
		var a := TAU * float(i) / float(seg)
		ring.append(center + Vector3(cos(a) * r, sin(a) * r, 0.0))
	for i in range(1, seg - 1):
		_tri(bk, color, ring[0], ring[i], ring[i + 1])

static func _nacelle(bk: Dictionary, color: String, center: Vector3, len: float,
		r_max: float, nose_frac: float, tail_r: float) -> void:
	# 上游 nacelleGeo：6 ring 放样（前锥+筒身+尾口）
	var z0 := -len / 2.0
	var rings: Array = [
		{"z": z0, "hw": r_max * 0.10, "hh": r_max * 0.10, "yo": 0.0},
		{"z": z0 + len * nose_frac * 0.5, "hw": r_max * 0.50, "hh": r_max * 0.44, "yo": 0.0},
		{"z": z0 + len * nose_frac, "hw": r_max, "hh": r_max * 0.84, "yo": 0.0},
		{"z": z0 + len * 0.62, "hw": r_max, "hh": r_max * 0.80, "yo": 0.0},
		{"z": z0 + len * 0.90, "hw": r_max * 0.80, "hh": r_max * 0.66, "yo": 0.0},
		{"z": z0 + len, "hw": tail_r, "hh": tail_r * 0.86, "yo": 0.0},
	]
	for rg_v in rings:
		(rg_v as Dictionary).z = float((rg_v as Dictionary).z) + center.z
	_loft_z(bk, color, rings, _circle_prof(10))

static func _material(color: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	if GLOW.has(color):
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = GeometryHelpers.hex_color(int(GLOW[color]))
	else:
		mat.albedo_color = GeometryHelpers.hex_color(int(PAL[color]))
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

# ---- 构建（上游 4357-4676 逐段）----
static func build_awacs() -> Node3D:
	var root := Node3D.new()
	root.name = "awacsGroup"
	_build_fuselage(root)
	_build_wings(root)
	_build_booms(root)
	_build_tails(root)
	_build_engines(root)
	_build_ventral_fins(root)
	_build_radar(root)
	_build_belly_and_lamps(root)
	return root

static func _build_fuselage(root: Node3D) -> void:
	var fus_prof: Array = [Vector2(1, 0), Vector2(0.62, 0.62), Vector2(0.2, 0.92), Vector2(-0.2, 0.92),
		Vector2(-0.62, 0.62), Vector2(-1, 0), Vector2(-0.62, -0.6), Vector2(-0.2, -0.86),
		Vector2(0.2, -0.86), Vector2(0.62, -0.6)]
	var fus_rings: Array = [
		{"z": -21.0, "hw": 0.7, "hh": 0.35, "yo": -0.15}, {"z": -18.0, "hw": 2.0, "hh": 0.80, "yo": -0.10},
		{"z": -13.5, "hw": 3.8, "hh": 1.30, "yo": 0.02}, {"z": -7.0, "hw": 5.8, "hh": 1.85, "yo": 0.12},
		{"z": 0.5, "hw": 6.8, "hh": 2.10, "yo": 0.18}, {"z": 7.0, "hw": 5.6, "hh": 1.90, "yo": 0.12},
		{"z": 12.5, "hw": 3.6, "hh": 1.45, "yo": 0.02}, {"z": 16.5, "hw": 2.1, "hh": 0.95, "yo": -0.05},
		{"z": 19.5, "hw": 1.0, "hh": 0.45, "yo": -0.10},
	]
	var bk: Dictionary = {}
	_loft_z(bk, "hull", fus_rings, fus_prof)
	var mi := MeshInstance3D.new()
	mi.name = "awacs_fuselage"
	mi.mesh = GeometryHelpers.build_bucket_mesh(bk["hull"])
	mi.material_override = _material("hull")
	root.add_child(mi)
	var bk_b: Dictionary = {}
	_loft_z(bk_b, "belly", [
		{"z": -15.0, "hw": 3.2, "hh": 0.15, "yo": -0.97}, {"z": -6.0, "hw": 5.0, "hh": 0.15, "yo": -1.58},
		{"z": 3.0, "hw": 5.2, "hh": 0.15, "yo": -1.69}, {"z": 10.0, "hw": 3.4, "hh": 0.15, "yo": -1.41},
	], [Vector2(1, 0), Vector2(0.4, 1), Vector2(-0.4, 1), Vector2(-1, 0), Vector2(-0.4, -1), Vector2(0.4, -1)])
	var mi2 := MeshInstance3D.new()
	mi2.name = "awacs_belly"
	mi2.mesh = GeometryHelpers.build_bucket_mesh(bk_b["belly"])
	mi2.material_override = _material("belly")
	root.add_child(mi2)
	var bk_s: Dictionary = {}
	_loft_z(bk_s, "hull2", [
		{"z": -16.0, "hw": 1.1, "hh": 0.15, "yo": 0.80}, {"z": -8.0, "hw": 1.5, "hh": 0.15, "yo": 1.69},
		{"z": 1.0, "hw": 1.6, "hh": 0.15, "yo": 2.08}, {"z": 8.0, "hw": 1.2, "hh": 0.15, "yo": 1.74},
		{"z": 14.0, "hw": 0.7, "hh": 0.15, "yo": 1.08},
	], [Vector2(1, 0), Vector2(0.3, 1), Vector2(-0.3, 1), Vector2(-1, 0), Vector2(-0.3, -1), Vector2(0.3, -1)])
	var mi3 := MeshInstance3D.new()
	mi3.name = "awacs_spine"
	mi3.mesh = GeometryHelpers.build_bucket_mesh(bk_s["hull2"])
	mi3.material_override = _material("hull2")
	root.add_child(mi3)

static func _build_wings(root: Node3D) -> void:
	var st: Array = [
		{"x": 5.2, "zLE": -9.0, "zTE": 8.5, "y": -0.30, "th": 0.62},
		{"x": 9.5, "zLE": -5.5, "zTE": 9.2, "y": -0.55, "th": 0.44},
		{"x": 14.0, "zLE": -1.5, "zTE": 10.2, "y": -0.85, "th": 0.30},
		{"x": 18.5, "zLE": 2.2, "zTE": 11.5, "y": -1.15, "th": 0.18},
		{"x": 21.0, "zLE": 4.4, "zTE": 12.0, "y": -1.30, "th": 0.10},
	]
	for side_i in [-1, 1]:
		var wg := Node3D.new()
		wg.name = "awacs_wing_L" if side_i < 0 else "awacs_wing_R"
		var sections: Array = []
		for s_v in st:
			var s: Dictionary = s_v
			var x := float(side_i) * float(s.x)
			var zm := (float(s.zLE) + float(s.zTE)) / 2.0
			sections.append([
				Vector3(x, float(s.y), float(s.zLE)),
				Vector3(x, float(s.y) + float(s.th), zm),
				Vector3(x, float(s.y), float(s.zTE)),
				Vector3(x, float(s.y) - float(s.th) * 0.55, zm),
			])
		var bk: Dictionary = {}
		_loft_sections(bk, "hull2", sections)
		_nacelle(bk, "hull", Vector3(float(side_i) * 20.8, -1.90, 8.2), 6.0, 0.75, 0.3, 0.34)
		_sphere(bk, "glowT", Vector3(float(side_i) * 21.1, -1.5, 11.1), 0.16)
		_finish(wg, bk, wg.name)
		root.add_child(wg)

static func _build_booms(root: Node3D) -> void:
	var circ := _circle_prof(10)
	for bi in 2:
		var bx := -4.9 if bi == 0 else 4.9
		var boom := Node3D.new()
		boom.name = "awacs_boom_L" if bi == 0 else "awacs_boom_R"
		var bk: Dictionary = {}
		_loft_z(bk, "hull", [
			{"z": 5.0, "hw": 2.15, "hh": 1.75, "yo": 0.10}, {"z": 9.0, "hw": 1.95, "hh": 1.55, "yo": 0.15},
			{"z": 13.0, "hw": 1.60, "hh": 1.30, "yo": 0.18}, {"z": 16.5, "hw": 1.22, "hh": 1.00, "yo": 0.16},
			{"z": 19.0, "hw": 0.95, "hh": 0.80, "yo": 0.12},
		], circ)
		_loft_z(bk, "hull", [
			{"z": 19.0, "hw": 0.95, "hh": 0.80, "yo": 0.12}, {"z": 20.0, "hw": 1.06, "hh": 0.90, "yo": 0.12},
		], circ, false)
		# mergeParts 等价：shell 为单色桶；core/glow 另色
		_disc_z(bk, "engIn", Vector3(bx, 0.12, 20.02), 0.80, 10)
		_sphere(bk, "glowR" if bi == 0 else "glowT", Vector3(bx, 0.12, 19.9), 0.3)
		_finish(boom, bk, boom.name)
		root.add_child(boom)

static func _build_tails(root: Node3D) -> void:
	for side_i in [-1, 1]:
		var tg := Node3D.new()
		tg.name = "awacs_tail_L" if side_i < 0 else "awacs_tail_R"
		var bx := float(side_i) * 4.9
		var cant := float(side_i) * 30.0 * PI / 180.0
		var span := 9.6
		var bk: Dictionary = {}
		var sections: Array = []
		for i in range(5):
			var t := float(i) / 4.0
			var h := span * t
			var cx := bx + sin(cant) * h
			var cy := 0.25 + cos(cant) * h
			var cz := 17.2 + 2.2 * t
			var chord := 7.2 * (1.0 - t * 0.78)
			var th := 0.46 * (1.0 - t * 0.84)
			sections.append([
				Vector3(cx, cy, cz - chord * 0.5), Vector3(cx + th, cy, cz),
				Vector3(cx, cy, cz + chord * 0.5), Vector3(cx - th, cy, cz),
			])
		_loft_sections(bk, "hull", sections)
		var edge_sections: Array = []
		for j in range(3):
			var t2 := float(j) / 2.0
			var h2 := span * t2
			var cx2 := bx + sin(cant) * h2
			var cy2 := 0.25 + cos(cant) * h2
			var cz2 := 17.2 + 2.2 * t2
			var ch2 := 7.2 * (1.0 - t2 * 0.78)
			edge_sections.append([
				Vector3(cx2, cy2, cz2 - ch2 * 0.5), Vector3(cx2 + 0.10, cy2, cz2 - ch2 * 0.28),
				Vector3(cx2, cy2, cz2 - ch2 * 0.06), Vector3(cx2 - 0.10, cy2, cz2 - ch2 * 0.28),
			])
		_loft_sections(bk, "belly", edge_sections)
		_sphere(bk, "glowA", Vector3(bx + sin(cant) * span, 0.25 + cos(cant) * span, 17.2 + 2.2 + 0.6), 0.15)
		_finish(tg, bk, tg.name)
		root.add_child(tg)

static func _build_engines(root: Node3D) -> void:
	var eng_defs: Array = [[-8.4, -1.10], [-14.8, -1.60], [8.4, -1.10], [14.8, -1.60]]
	for ei in eng_defs.size():
		var eg := Node3D.new()
		eg.name = "awacs_engine_" + str(ei)
		var ex := float(eng_defs[ei][0])
		var ey := float(eng_defs[ei][1])
		var ez := 3.4
		var bk: Dictionary = {}
		_nacelle(bk, "hull2", Vector3(ex, ey, ez), 9.0, 1.05, 0.28, 0.62)
		_loft_z(bk, "dark", [
			{"z": 4.1, "hw": 0.62, "hh": 0.54, "yo": 0.0}, {"z": 4.9, "hw": 0.70, "hh": 0.60, "yo": 0.0},
		], _circle_prof(8), false)
		for rg_v in (bk["dark"] as Array):
			for v_i in range(3):
				(rg_v as Array)[v_i] = (rg_v as Array)[v_i] + Vector3(ex, ey, ez)
		_disc_z(bk, "engIn", Vector3(ex, ey, ez + 4.92), 0.52, 8)
		_sphere(bk, "glowT" if ei % 2 == 0 else "glowR", Vector3(ex, ey, ez + 4.86), 0.17)
		_finish(eg, bk, eg.name)
		root.add_child(eg)

static func _build_ventral_fins(root: Node3D) -> void:
	for vi in 2:
		var vs := -1 if vi == 0 else 1
		var bk: Dictionary = {}
		var sections: Array = []
		for k in range(3):
			var tt := float(k) / 2.0
			var hh2 := 3.2 * tt
			var vx := float(vs) * (3.6 + 0.25 * hh2)
			var vy := -1.3 - hh2
			var vz := 12.5 + 1.2 * tt
			var ch := 3.4 * (1.0 - tt * 0.75)
			var th2 := 0.26 * (1.0 - tt * 0.8)
			sections.append([
				Vector3(vx, vy, vz - ch * 0.5), Vector3(vx + th2, vy, vz),
				Vector3(vx, vy, vz + ch * 0.5), Vector3(vx - th2, vy, vz),
			])
		_loft_sections(bk, "dark", sections)
		var mi := MeshInstance3D.new()
		mi.name = "awacs_ventral_fin_" + str(vi)
		mi.mesh = GeometryHelpers.build_bucket_mesh(bk["dark"])
		mi.material_override = _material("dark")
		root.add_child(mi)

static func _build_radar(root: Node3D) -> void:
	var radar := Node3D.new()
	radar.name = RADAR_MAIN_NAME
	radar.position = Vector3(0.0, 3.17, -4.0)
	var spin := Node3D.new()
	spin.name = RADAR_SPIN_NAME
	# lens：上游 lensRings 5 环 ×8 + 顶盖三角列
	var lens_rings: Array = [
		{"y": 0.00, "r": 5.60}, {"y": 0.32, "r": 5.30}, {"y": 0.70, "r": 4.00},
		{"y": 1.04, "r": 2.10}, {"y": 1.22, "r": 0.65},
	]
	var bk: Dictionary = {}
	for lr in range(lens_rings.size() - 1):
		for oi in range(8):
			var o1 := (oi + 1) % 8
			var pA: Vector3 = _lpt(lens_rings[lr], oi)
			var pB: Vector3 = _lpt(lens_rings[lr + 1], oi)
			var pC: Vector3 = _lpt(lens_rings[lr + 1], o1)
			var pD: Vector3 = _lpt(lens_rings[lr], oi)
			_tri(bk, "radome", pA, pB, pC)
			_tri(bk, "radome", pA, pC, pD)
	var topC := Vector3(0.0, float(lens_rings[lens_rings.size() - 1].y) + 0.06, 0.0)
	for oi in range(8):
		var o3 := (oi + 1) % 8
		var t1: Vector3 = _lpt(lens_rings[lens_rings.size() - 1], oi)
		var t2: Vector3 = _lpt(lens_rings[lens_rings.size() - 1], o3)
		_tri(bk, "radome", t1, topC, t2)
	_fix_winding(bk, "radome")
	# teal 环带 ×3（open cylinder）
	for si in range(3):
		_cyl(bk, "teal", Vector3(0.0, 0.5 + si * 0.2, 0.0), 3.8 - si * 0.7, 3.8 - si * 0.7, 0.07, 8, true)
	_finish(spin, bk, RADAR_SPIN_NAME)
	radar.add_child(spin)
	root.add_child(radar)
	# 基座桅杆（mergeParts 等价：4  cylinder 同色桶）
	var bk_b: Dictionary = {}
	_cyl(bk_b, "dark", Vector3(0.0, 0.10, 0.0), 2.05, 2.75, 0.34, 8)
	_cyl(bk_b, "dark", Vector3(0.0, 0.60, 0.0), 1.05, 1.75, 0.86, 8)
	_cyl(bk_b, "dark", Vector3(0.0, 0.62, 0.0), 1.28, 1.28, 0.14, 8)
	_cyl(bk_b, "dark", Vector3(0.0, 1.10, 0.0), 2.35, 1.35, 0.30, 8)
	var base := Node3D.new()
	base.name = "awacs_radar_base"
	base.position = Vector3(0.0, 1.92, -4.0)
	_finish(base, bk_b, "awacs_radar_base")
	root.add_child(base)

static func _lpt(ring: Dictionary, oi: int) -> Vector3:
	var a := float(oi) / 8.0 * TAU + PI / 8.0
	return Vector3(cos(a) * float(ring.r), float(ring.y), sin(a) * float(ring.r))

static func _build_belly_and_lamps(root: Node3D) -> void:
	# belly pod / datalink blade / 4 灯点：上游独立命名网格（4658-4676）
	var bk2: Dictionary = {}
	_nacelle(bk2, "hull2", Vector3(0.0, -1.95, -6.5), 7.5, 0.85, 0.32, 0.38)
	var mi := MeshInstance3D.new()
	mi.name = "awacs_belly_pod"
	mi.mesh = GeometryHelpers.build_bucket_mesh(bk2["hull2"])
	mi.material_override = _material("hull2")
	root.add_child(mi)
	var sections: Array = []
	for bj in range(3):
		var bt := float(bj) / 2.0
		var bh := 2.2 * bt
		var bz := 15.5 + 0.8 * bt
		var bch := 2.4 * (1.0 - bt * 0.6)
		var bth := 0.12 * (1.0 - bt * 0.6)
		sections.append([
			Vector3(0.0, 0.6 + bh, bz - bch * 0.5), Vector3(bth, 0.6 + bh, bz),
			Vector3(0.0, 0.6 + bh, bz + bch * 0.5), Vector3(-bth, 0.6 + bh, bz),
		])
	var bk3: Dictionary = {}
	_loft_sections(bk3, "dark", sections)
	var mi2 := MeshInstance3D.new()
	mi2.name = "awacs_datalink_blade"
	mi2.mesh = GeometryHelpers.build_bucket_mesh(bk3["dark"])
	mi2.material_override = _material("dark")
	root.add_child(mi2)
	var lamp_pos: Array = [[0.0, 2.9, 10.5], [0.0, 1.2, -18.6], [-9.5, 1.1, -4.0], [9.5, 1.1, -4.0]]
	for li in lamp_pos.size():
		var bk_l: Dictionary = {}
		_sphere(bk_l, "glowA" if li == 0 else "glowT",
			Vector3(float(lamp_pos[li][0]), float(lamp_pos[li][1]), float(lamp_pos[li][2])), 0.15)
		var mil := MeshInstance3D.new()
		mil.name = "awacs_lamp_" + str(li)
		mil.mesh = GeometryHelpers.build_bucket_mesh(bk_l["glowA" if li == 0 else "glowT"])
		mil.material_override = _material("glowA" if li == 0 else "glowT")
		root.add_child(mil)