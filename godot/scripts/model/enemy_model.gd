# enemy_model.gd — P3-integration：低多边形敌机模型构建（index.html 4027-4230 移植）。
#
# 上游 buildEnemyObj(type) 的 Node3D 等价：geo 构建器（buildDeltaGeo/buildDiamondGeo/
# buildCrystalGeo/buildFafGeo/buildAnomalyGeo）→ 枢轴居中 → normalizeModel(5,2.2,6) →
# 阵营材质 → 描边线（EdgesGeometry(geo,30) 等价）→ ew 干扰云/环。
# 复用 geometry_helpers（build_bucket_mesh 逐面法线块面 / hex_color）+ player_model 模式
# （非索引三角形 + 逐面法线 = 赛璐璐块面；无 flatShading 属性——r128 教训）。
#
# == 上游锚点 ==
#   tri/quad/geoFromPos   415-422  扁平数组写入（零分配循环内）
#   loftSolid             423-452  六边形截面放样：环点 [cos(a)·w, sin(a)·(top−bot)/2+(top+bot)/2, z]，
#                                  a=π/6+k/6·TAU；环间 quad；noseTip 扇形封盖；tailCap（默认开）
#   warpedBox             453-470  变形盒 6 quad（上/下/前缘/后缘/翼根/翼尖）
#   normalizeModel        4027     逐轴 NaN 归零 → 逐轴跨度 vs 2×max → s=min → setScalar(s)；
#                                  bad → computeVertexNormals（等价：重建 mesh）
#   buildDeltaGeo         4053     三角翼镖：loftSolid 5 站 + noseTip + 双后掠翼 warpedBox + 双小垂尾
#   buildDiamondGeo       4085     菱形晶体机：5 站 + 单对翼
#   buildCrystalGeo       4107     晶簇：3 根拉长八面体晶针 120° 簇生（4 棱锥×2 tri/棱）
#   buildFafGeo           4126     FAF 友军：5 站 + 单对翼 + 单垂尾
#   buildAnomalyGeo       4155     异常体：3 壳层×6 棱双锥（品红发光感）
#   E_TYPES               4171     build/mat 映射：delta→jam, diamond→jam2, crystal→jam3,
#                                  elite→jam2(Δgeo), faf→faf, anomaly→jam3, ew→ew(Δcrystal geo),
#                                  swarm→jam3(Δgeo)
#   buildEnemyObj         4182     faf→createNormalSylph+normalizeGroup(4,1.6,5.5)【低多边形改配：
#                                  本移植用 buildFafGeo——规格要求低多边形机型】；
#                                  其余：geo→居中→normalizeModel(5,2.2,6)→mat→edgeLines(30°)→
#                                  ew 加 cloud(Sphere 9/12/8, 0x7a3fd0 α0.16)+ring(Torus 7/0.35/6/20,
#                                  0xb060ff α0.45, rotX 90°)；edgeLines 不随 normalizeModel 缩放
#                                  （上游原样——这些机型 s 恒 1，不可见）
#   MATS                  503-560  jam 0x2a1a2e / jam2 0xa83232 / jam3 0xd93870 / faf 0x7f95a6 /
#                                  ew 0x3a2050+emissive 0x160a20 / jamLine 0x140b16 α0.5 /
#                                  ewLine 0xb060ff α0.7
#
# == 适配说明（低多边形规格）==
#   · faf/dk/mimic：上游用高多边形（createNormalSylph/createYukikaze9 clone）——本移植统一
#     低多边形 geo（faf geo；dk=faf geo×0.32 暗色 0x1b1f27；mimic=delta geo 紫调 0x6e4a7e）。
#   · TorusGeometry → 参数化环面 ArrayMesh（4.8 无 TorusMesh 依赖）；逐面法线（块面美学一致）。
#   · LineSegments → ArrayMesh PRIMITIVE_LINES（焊接边 + 二面角 >30° 或边界边）。
#   · 深度写关闭（upstream depthWrite:false）→ StandardMaterial3D transparency alpha（视觉近似）。
extends RefCounted

const GeometryHelpers := preload("res://scripts/model/geometry_helpers.gd")

# ---- 阵营配色（MATS/C 表逐字）----
const MAT_JAM := 0x2a1a2e
const MAT_JAM2 := 0xa83232
const MAT_JAM3 := 0xd93870
const MAT_FAF := 0x7f95a6
const MAT_EW := 0x3a2050
const MAT_EW_EMISSIVE := 0x160a20
const LINE_JAM := Color(0x14 / 255.0, 0x0b / 255.0, 0x16 / 255.0, 0.5)
const LINE_EW := Color(0xb0 / 255.0, 0x60 / 255.0, 0xff / 255.0, 0.7)
const EW_CLOUD := Color(0x7a / 255.0, 0x3f / 255.0, 0xd0 / 255.0, 0.16)
const EW_RING := Color(0xb0 / 255.0, 0x60 / 255.0, 0xff / 255.0, 0.45)
const DK_DARK := 0x1b1f27
const DK_SCALE := 0.32
const MIMIC_TINT := 0x6e4a7e

const NORMALIZE_MAX := Vector3(5.0, 2.2, 6.0)
const EDGE_THRESHOLD_DEG := 30.0

# ---------------------------------------------------------------------------
# 几何原语（415-470 逐字）
# ---------------------------------------------------------------------------

static func _tri(out: Array, a: Vector3, b: Vector3, c: Vector3) -> void:
	out.append([a, b, c])

static func _quad(out: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_tri(out, a, b, c)
	_tri(out, a, c, d)

# loftSolid（423）：stations [{z,w,top,bot}] → 六边形截面放样 + 首尾封盖
static func loft_solid(stations: Array, nose_tip: Variant = null, tail_cap: bool = true) -> Array:
	var out: Array = []
	var n := 6
	var rings: Array = []
	for stn in stations:
		var s: Dictionary = stn
		var pts: Array = []
		var a0 := PI / 6.0
		var w := float(s.get("w", 0.0))
		var top := float(s.get("top", 0.0))
		var bot := float(s.get("bot", 0.0))
		var z := float(s.get("z", 0.0))
		for k in n:
			var a := a0 + float(k) / float(n) * TAU
			pts.append(Vector3(cos(a) * w, sin(a) * (top - bot) / 2.0 + (top + bot) / 2.0, z))
		rings.append(pts)
	for i in range(rings.size() - 1):
		var ra: Array = rings[i]
		var rb: Array = rings[i + 1]
		for k in n:
			var k2 := (k + 1) % n
			_quad(out, ra[k], ra[k2], rb[k2], rb[k])
	if nose_tip != null:
		var nt: Vector3 = nose_tip
		var r0: Array = rings[0]
		for k in n:
			_tri(out, nt, r0[k], r0[(k + 1) % n])
	if tail_cap and stations.size() > 0:
		var zc := float((stations[stations.size() - 1] as Dictionary).get("z", 0.0))
		var rl: Array = rings[rings.size() - 1]
		var center := Vector3(0.0, 0.0, zc)
		for k in n:
			_tri(out, center, rl[(k + 1) % n], rl[k])
	return out

# warpedBox（453）：变形盒 6 quad
static func warped_box(c: Dictionary) -> Array:
	var out: Array = []
	_quad(out, c["rLEt"], c["rTEt"], c["tTEt"], c["tLEt"])      # 上表面
	_quad(out, c["rLEb"], c["tLEb"], c["tTEb"], c["rTEb"])      # 下表面
	_quad(out, c["rLEt"], c["tLEt"], c["tLEb"], c["rLEb"])      # 前缘
	_quad(out, c["rTEt"], c["rTEb"], c["tTEb"], c["tTEt"])      # 后缘
	_quad(out, c["rLEt"], c["rLEb"], c["rTEb"], c["rTEt"])      # 翼根
	_quad(out, c["tLEt"], c["tTEt"], c["tTEb"], c["tLEb"])      # 翼尖
	return out

# ---------------------------------------------------------------------------
# geo 构建器（4053-4180 逐字）
# ---------------------------------------------------------------------------

static func build_delta_geo() -> Array:
	var fill: Array = []
	var body := loft_solid([
		{"z": 4.60, "w": 0.02, "top": 0.05, "bot": -0.04},
		{"z": 3.20, "w": 0.28, "top": 0.42, "bot": -0.24},
		{"z": 1.00, "w": 0.62, "top": 0.60, "bot": -0.38},
		{"z": -2.00, "w": 0.52, "top": 0.46, "bot": -0.30},
		{"z": -4.40, "w": 0.30, "top": 0.26, "bot": -0.18},
	], Vector3(0.0, 0.0, 4.80))
	fill.append_array(body)
	for k in 2:
		var s := 1.0 if k == 0 else -1.0
		fill.append_array(warped_box({
			"rLEt": Vector3(0.40, 0.18, 0.80), "rTEt": Vector3(0.40, 0.18, -1.60),
			"rLEb": Vector3(0.40, 0.04, 0.80), "rTEb": Vector3(0.40, 0.04, -1.60),
			"tLEt": Vector3(s * 3.90, 0.10, -3.40), "tTEt": Vector3(s * 3.90, 0.10, -4.30),
			"tLEb": Vector3(s * 3.90, -0.02, -3.40), "tTEb": Vector3(s * 3.90, -0.02, -4.30),
		}))
	for k in 2:
		var s2 := 1.0 if k == 0 else -1.0
		fill.append_array(warped_box({
			"rLEt": Vector3(s2 * 0.26, 0.30, -3.40), "rTEt": Vector3(s2 * 0.26, 0.30, -4.30),
			"rLEb": Vector3(s2 * 0.22, 0.18, -3.40), "rTEb": Vector3(s2 * 0.22, 0.18, -4.30),
			"tLEt": Vector3(s2 * 0.72, 1.15, -4.15), "tTEt": Vector3(s2 * 0.72, 1.15, -4.55),
			"tLEb": Vector3(s2 * 0.66, 1.03, -4.15), "tTEb": Vector3(s2 * 0.66, 1.03, -4.55),
		}))
	return fill

static func build_diamond_geo() -> Array:
	var fill: Array = []
	var body := loft_solid([
		{"z": 4.40, "w": 0.02, "top": 0.04, "bot": -0.04},
		{"z": 3.00, "w": 0.22, "top": 0.55, "bot": -0.45},
		{"z": 0.80, "w": 0.55, "top": 0.85, "bot": -0.70},
		{"z": -1.80, "w": 0.40, "top": 0.60, "bot": -0.50},
		{"z": -4.20, "w": 0.16, "top": 0.22, "bot": -0.18},
	], Vector3(0.0, 0.0, 4.60))
	fill.append_array(body)
	for k in 2:
		var s := 1.0 if k == 0 else -1.0
		fill.append_array(warped_box({
			"rLEt": Vector3(0.30, 0.12, 1.40), "rTEt": Vector3(0.30, 0.12, -1.20),
			"rLEb": Vector3(0.30, 0.00, 1.40), "rTEb": Vector3(0.30, 0.00, -1.20),
			"tLEt": Vector3(s * 3.60, 0.06, -3.00), "tTEt": Vector3(s * 3.60, 0.06, -3.80),
			"tLEb": Vector3(s * 3.60, -0.06, -3.00), "tTEb": Vector3(s * 3.60, -0.06, -3.80),
		}))
	return fill

static func build_crystal_geo() -> Array:
	var fill: Array = []
	var spikes := [
		[0.0, 0.0, 0.0, 0.42, 5.0],
		[2.9, 0.3, -1.3, 0.32, 3.9],
		[-2.9, -0.2, -1.1, 0.32, 3.9],
	]
	for i in spikes.size():
		var sp: Array = spikes[i]
		var n := 4
		var zl := float(sp[4])
		for k in n:
			var a1 := float(k) / float(n) * TAU + float(i) * 0.5
			var a2 := float(k + 1) / float(n) * TAU + float(i) * 0.5
			var tip := Vector3(float(sp[0]), float(sp[1]) + 0.3, float(sp[2]) + zl)
			var base1 := Vector3(float(sp[0]) + cos(a1) * float(sp[3]),
					float(sp[1]) + sin(a1) * float(sp[3]) * 0.7, float(sp[2]) - zl * 0.45)
			var base2 := Vector3(float(sp[0]) + cos(a2) * float(sp[3]),
					float(sp[1]) + sin(a2) * float(sp[3]) * 0.7, float(sp[2]) - zl * 0.45)
			var tail := Vector3(float(sp[0]), float(sp[1]) - 0.25, float(sp[2]) - zl * 0.6)
			_tri(fill, tip, base1, base2)
			_tri(fill, base1, tail, base2)
	return fill

static func build_faf_geo() -> Array:
	var fill: Array = []
	var body := loft_solid([
		{"z": 4.70, "w": 0.02, "top": 0.05, "bot": -0.04},
		{"z": 3.40, "w": 0.30, "top": 0.46, "bot": -0.26},
		{"z": 1.10, "w": 0.72, "top": 0.68, "bot": -0.46},
		{"z": -1.90, "w": 0.64, "top": 0.58, "bot": -0.40},
		{"z": -4.30, "w": 0.42, "top": 0.38, "bot": -0.26},
	], Vector3(0.0, 0.01, 4.90))
	fill.append_array(body)
	for k in 2:
		var s := 1.0 if k == 0 else -1.0
		fill.append_array(warped_box({
			"rLEt": Vector3(0.50, 0.24, 1.30), "rTEt": Vector3(0.50, 0.24, -1.90),
			"rLEb": Vector3(0.50, 0.10, 1.30), "rTEb": Vector3(0.50, 0.10, -1.90),
			"tLEt": Vector3(s * 3.80, 0.13, -3.00), "tTEt": Vector3(s * 3.80, 0.13, -3.80),
			"tLEb": Vector3(s * 3.80, 0.01, -3.00), "tTEb": Vector3(s * 3.80, 0.01, -3.80),
		}))
	fill.append_array(warped_box({
		"rLEt": Vector3(0.03, 0.55, -3.30), "rTEt": Vector3(0.03, 0.55, -4.50),
		"rLEb": Vector3(0.03, 0.42, -3.30), "rTEb": Vector3(0.03, 0.42, -4.50),
		"tLEt": Vector3(0.03, 1.35, -4.35), "tTEt": Vector3(0.03, 1.35, -4.80),
		"tLEb": Vector3(0.03, 1.22, -4.35), "tTEb": Vector3(0.03, 1.22, -4.80),
	}))
	return fill

static func build_anomaly_geo() -> Array:
	var fill: Array = []
	var shells := [
		[0.0, 0.0, 0.0, 2.2],
		[1.4, 0.8, 0.6, 1.3],
		[-1.2, -0.6, 0.9, 1.1],
	]
	for i in shells.size():
		var sh: Array = shells[i]
		var n := 6
		for k in n:
			var a1 := float(k) / float(n) * TAU
			var a2 := float(k + 1) / float(n) * TAU
			var t1 := Vector3(float(sh[0]), float(sh[1]) + float(sh[3]), float(sh[2]))
			var t2 := Vector3(float(sh[0]), float(sh[1]) - float(sh[3]), float(sh[2]))
			var m1 := Vector3(float(sh[0]) + cos(a1) * float(sh[3]) * 0.85, float(sh[1]),
					float(sh[2]) + sin(a1) * float(sh[3]) * 0.85)
			var m2 := Vector3(float(sh[0]) + cos(a2) * float(sh[3]) * 0.85, float(sh[1]),
					float(sh[2]) + sin(a2) * float(sh[3]) * 0.85)
			_tri(fill, t1, m1, m2)
			_tri(fill, t2, m2, m1)
	return fill

static func _build_geo(type: String) -> Array:
	match type:
		"diamond":
			return build_diamond_geo()
		"crystal", "ew":
			return build_crystal_geo()
		"faf", "dk":
			return build_faf_geo()
		"anomaly":
			return build_anomaly_geo()
		_:
			return build_delta_geo()      # delta/elite/swarm/mimic

# ---------------------------------------------------------------------------
# normalizeModel（4027）：NaN 归零 → 逐轴跨度 → s=min；返回 {s, box, bad}
# （fill 就地修正；bad 时调用方重建 mesh = computeVertexNormals 等价）
# ---------------------------------------------------------------------------

static func normalize_model_data(fill: Array, max_x: float, max_y: float, max_z: float) -> Dictionary:
	var bad := false
	# NaN 顶点归零（上游先于 bbox 计算）
	for i in fill.size():
		var t: Array = fill[i]
		for j in 3:
			var v: Vector3 = t[j]
			if not is_finite(v.x) or not is_finite(v.y) or not is_finite(v.z):
				t[j] = Vector3.ZERO
				bad = true
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	for t in fill:
		var tri3: Array = t
		for j in 3:
			var v: Vector3 = tri3[j]
			mn = mn.min(v)
			mx = mx.max(v)
	var sx := 1.0
	var sy := 1.0
	var sz := 1.0
	if fill.size() > 0 and mn.x < INF:
		var span := mx - mn
		if span.x > max_x * 2.0:
			sx = (max_x * 2.0) / span.x
		if span.y > max_y * 2.0:
			sy = (max_y * 2.0) / span.y
		if span.z > max_z * 2.0:
			sz = (max_z * 2.0) / span.z
	var s: float = minf(minf(sx, sy), sz)
	var box := Vector3.ZERO
	if mn.x < INF:
		box = mx - mn
	return {"s": s, "box": box, "bad": bad}

# 枢轴居中（buildEnemyObj：geo.computeBoundingBox → translate(−center)）
static func _center_fill(fill: Array) -> void:
	if fill.is_empty():
		return
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	for t in fill:
		var tri3: Array = t
		for j in 3:
			var v: Vector3 = tri3[j]
			mn = mn.min(v)
			mx = mx.max(v)
	var center := (mn + mx) * 0.5
	for i in fill.size():
		var t3: Array = fill[i]
		fill[i] = [t3[0] - center, t3[1] - center, t3[2] - center]

# ---------------------------------------------------------------------------
# EdgesGeometry(geo, 30) 等价：焊接边 + 二面角 >30° 或边界边 → PRIMITIVE_LINES
# ---------------------------------------------------------------------------

static func _edges_mesh(fill: Array, threshold_deg: float) -> MeshInstance3D:
	if fill.is_empty():
		return null
	var face_normals: Array = []
	var edge_map: Dictionary = {}
	for fi in fill.size():
		var t: Array = fill[fi]
		var a: Vector3 = t[0]
		var b: Vector3 = t[1]
		var c: Vector3 = t[2]
		var n := (b - a).cross(c - a)
		if n.length_squared() > 1e-14:
			n = n.normalized()
		face_normals.append(n)
		var edges := [[a, b], [b, c], [c, a]]
		for e in edges:
			var ev: Array = e
			var p1: Vector3 = ev[0]
			var p2: Vector3 = ev[1]
			var k1 := "%d_%d_%d" % [int(p1.x * 1000.0), int(p1.y * 1000.0), int(p1.z * 1000.0)]
			var k2 := "%d_%d_%d" % [int(p2.x * 1000.0), int(p2.y * 1000.0), int(p2.z * 1000.0)]
			var key := k1 + "|" + k2 if k1 <= k2 else k2 + "|" + k1
			if not edge_map.has(key):
				edge_map[key] = {"p1": p1, "p2": p2, "faces": []}
			(edge_map[key]["faces"] as Array).append(fi)
	var verts := PackedVector3Array()
	for key in edge_map:
		var rec: Dictionary = edge_map[key]
		var faces: Array = rec["faces"]
		var include := false
		if faces.size() == 1:
			include = true                        # 边界边
		elif faces.size() >= 2:
			var n1: Vector3 = face_normals[int(faces[0])]
			var n2: Vector3 = face_normals[int(faces[1])]
			var ang := rad_to_deg(acos(clampf(n1.dot(n2), -1.0, 1.0)))
			include = ang > threshold_deg
		if include:
			verts.append(rec["p1"])
			verts.append(rec["p2"])
	if verts.size() == 0:
		return null
	var am := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	am.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	return mi

# 参数化环面（TorusGeometry 等价；4.8 无 TorusMesh——逐面法线块面一致）
static func _torus_mesh(major_r: float, minor_r: float, radial_seg: int, tubular_seg: int) -> ArrayMesh:
	var fill: Array = []
	for i in tubular_seg:
		for j in radial_seg:
			var u1 := float(i) / float(tubular_seg) * TAU
			var u2 := float(i + 1) / float(tubular_seg) * TAU
			var v1 := float(j) / float(radial_seg) * TAU
			var v2 := float(j + 1) / float(radial_seg) * TAU
			var p11 := Vector3((major_r + minor_r * cos(v1)) * cos(u1), (major_r + minor_r * cos(v1)) * sin(u1), minor_r * sin(v1))
			var p21 := Vector3((major_r + minor_r * cos(v1)) * cos(u2), (major_r + minor_r * cos(v1)) * sin(u2), minor_r * sin(v1))
			var p22 := Vector3((major_r + minor_r * cos(v2)) * cos(u2), (major_r + minor_r * cos(v2)) * sin(u2), minor_r * sin(v2))
			var p12 := Vector3((major_r + minor_r * cos(v2)) * cos(u1), (major_r + minor_r * cos(v2)) * sin(u1), minor_r * sin(v2))
			_quad(fill, p11, p21, p22, p12)
	var am := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for t in fill:
		var tri3: Array = t
		var a: Vector3 = tri3[0]
		var b: Vector3 = tri3[1]
		var c: Vector3 = tri3[2]
		var n := (b - a).cross(c - a)
		if n.length_squared() < 1e-14:
			continue
		n = n.normalized()
		verts.append(a)
		verts.append(b)
		verts.append(c)
		norms.append(n)
		norms.append(n)
		norms.append(n)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am

# ---------------------------------------------------------------------------
# 材质（MATS 503-560 阵营映射；unshaded 线/云/环用原始字节色——MeshBasicMaterial 等价）
# ---------------------------------------------------------------------------

static func _faction_material(type: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.roughness = 1.0
	mat.metallic = 0.0
	match type:
		"diamond", "elite":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_JAM2)
		"crystal", "anomaly", "swarm":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_JAM3)
		"ew":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_EW)
			mat.emission_enabled = true
			mat.emission = GeometryHelpers.hex_color(MAT_EW_EMISSIVE)
		"faf":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_FAF)
		"dk":
			mat.albedo_color = GeometryHelpers.hex_color(DK_DARK)
		"mimic":
			mat.albedo_color = GeometryHelpers.hex_color(MIMIC_TINT)
		_:
			mat.albedo_color = GeometryHelpers.hex_color(MAT_JAM)
	return mat

static func _line_material(type: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = LINE_EW if type == "ew" else LINE_JAM
	return mat

static func _basic_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	return mat

# ---------------------------------------------------------------------------
# buildEnemyObj（4182）等价：type → Node3D 树
# ---------------------------------------------------------------------------

static func build(type: String) -> Node3D:
	var fill := _build_geo(type)
	# 枢轴居中（上游 geo.translate(−bboxCenter)）
	_center_fill(fill)
	# normalizeModel(5, 2.2, 6)——NaN 归零 + 逐轴跨度 → s
	var norm := normalize_model_data(fill, NORMALIZE_MAX.x, NORMALIZE_MAX.y, NORMALIZE_MAX.z)
	var s := float(norm["s"])
	# 块面网格（非索引 + 逐面法线）；bad → 重建（computeVertexNormals 等价）
	var mesh := GeometryHelpers.build_bucket_mesh(fill)
	var body := MeshInstance3D.new()
	body.mesh = mesh
	body.material_override = _faction_material(type)
	if s < 1.0:
		body.scale = Vector3(s, s, s)            # normalizeModel setScalar(s)
	var grp := Node3D.new()
	grp.name = "EnemyObj"
	body.name = "model_body"
	grp.add_child(body)
	# 描边线（EdgesGeometry(geo,30) 等价；上游不随 normalizeModel 缩放——原样保留）
	var edges := _edges_mesh(fill, EDGE_THRESHOLD_DEG)
	if edges != null:
		edges.name = "model_edge_lines"
		edges.material_override = _line_material(type)
		grp.add_child(edges)
	# ew：干扰云 + 故障环（rotX 90°）
	if type == "ew":
		var cloud := MeshInstance3D.new()
		cloud.name = "ew_cloud"
		var sm := SphereMesh.new()
		sm.radius = 9.0
		sm.height = 18.0
		sm.radial_segments = 12
		sm.rings = 8
		cloud.mesh = sm
		cloud.material_override = _basic_material(EW_CLOUD)
		grp.add_child(cloud)
		var ring := MeshInstance3D.new()
		ring.name = "ew_ring"
		ring.mesh = _torus_mesh(7.0, 0.35, 6, 20)
		ring.basis = Basis(Vector3(1.0, 0.0, 0.0), PI / 2.0)   # rotation.x = π/2
		ring.material_override = _basic_material(EW_RING)
		grp.add_child(ring)
		grp.set_meta("ewRing", ring)
	# dk：0.32× 缩放缓和（上游 clone×0.32）
	if type == "dk":
		grp.scale = Vector3(DK_SCALE, DK_SCALE, DK_SCALE)
	return grp

# ---------------------------------------------------------------------------
# W19 距离 LOD：三档保真度（tier0 全量 / tier1 中去 greebles+边线+座舱细节 /
# tier2 极简轮廓盒）。锚点/前向约定同构：同 _center_fill 枢轴（bbox 中心=原点）、
# 同归一化标量 s（取自全量 fill，tier1/2 不重算 → 换档无缩放 pop）。
# ---------------------------------------------------------------------------
const LOD_AREA_MID := 0.35   # m²：小于此面积的三角形视为 greeble/边线/座舱细节（tier1 丢弃）

static func _tri_area(a: Vector3, b: Vector3, c: Vector3) -> float:
	return (b - a).cross(c - a).length() * 0.5

static func _filter_fill(fill: Array, min_area: float) -> Array:
	var out: Array = []
	for t in fill:
		var tri3: Array = t
		if _tri_area(tri3[0], tri3[1], tri3[2]) >= min_area:
			out.append([tri3[0], tri3[1], tri3[2]])
	return out

static func _box_fill(mn: Vector3, mx: Vector3) -> Array:
	var a := Vector3(mn.x, mn.y, mn.z)
	var b := Vector3(mx.x, mn.y, mn.z)
	var c := Vector3(mx.x, mx.y, mn.z)
	var d := Vector3(mn.x, mx.y, mn.z)
	var e := Vector3(mn.x, mn.y, mx.z)
	var f := Vector3(mx.x, mn.y, mx.z)
	var g := Vector3(mx.x, mx.y, mx.z)
	var h := Vector3(mn.x, mx.y, mx.z)
	return [
		[a, b, c], [a, c, d],          # -z
		[e, g, f], [e, h, g],          # +z
		[a, e, f], [a, f, b],          # -y
		[d, c, g], [d, g, h],          # +y
		[a, d, h], [a, h, e],          # -x
		[b, f, g], [b, g, c],          # +x
	]

# {mesh, s} 缓存：manager 换档只换 mesh 资源（节点池化保留）
static var _lod_part_cache: Dictionary = {}

static func lod_part(type: String, lod: int) -> Dictionary:
	var key := type + ":" + str(lod)
	if _lod_part_cache.has(key):
		return _lod_part_cache[key]
	var fill_full: Array = _build_geo(type)
	_center_fill(fill_full)
	var norm := normalize_model_data(fill_full, NORMALIZE_MAX.x, NORMALIZE_MAX.y, NORMALIZE_MAX.z)
	var s := float(norm["s"])
	var fill: Array
	if lod == 1:
		fill = _filter_fill(fill_full, LOD_AREA_MID)
	elif lod == 2:
		var mn := Vector3(INF, INF, INF)
		var mx := Vector3(-INF, -INF, -INF)
		var box: Vector3 = norm["box"]
		mn = -box * 0.5
		mx = box * 0.5
		fill = _box_fill(mn, mx)
	else:
		fill = fill_full
	var mesh := GeometryHelpers.build_bucket_mesh(fill)
	var part := {"mesh": mesh, "s": s}
	_lod_part_cache[key] = part
	return part

static func build_lod(type: String, lod: int) -> Node3D:
	if lod <= 0:
		return build(type)
	var grp := Node3D.new()
	grp.name = "EnemyObj"
	var part := lod_part(type, lod)
	var body := MeshInstance3D.new()
	body.name = "model_body"
	body.mesh = part.mesh
	body.material_override = _faction_material(type)
	if float(part.s) < 1.0:
		body.scale = Vector3(float(part.s), float(part.s), float(part.s))
	grp.add_child(body)
	if type == "ew" and lod == 1:
		var cloud := MeshInstance3D.new()
		cloud.name = "ew_cloud"
		var sm := SphereMesh.new()
		sm.radius = 9.0
		sm.height = 18.0
		sm.radial_segments = 12
		sm.rings = 8
		cloud.mesh = sm
		cloud.material_override = _basic_material(EW_CLOUD)
		grp.add_child(cloud)
		var ring := MeshInstance3D.new()
		ring.name = "ew_ring"
		ring.mesh = _torus_mesh(7.0, 0.35, 6, 20)
		ring.basis = Basis(Vector3(1.0, 0.0, 0.0), PI / 2.0)
		ring.material_override = _basic_material(EW_RING)
		grp.add_child(ring)
	if type == "dk":
		grp.scale = Vector3(DK_SCALE, DK_SCALE, DK_SCALE)
	return grp

# 模型清点（测试/报告用）：{nodes, meshes, tris, lines}
static func inventory(type: String, lod: int = 0) -> Dictionary:
	var grp := build_lod(type, lod)
	var nodes := 0
	var meshes := 0
	var tris := 0
	var lines := 0
	var stack: Array = [grp]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		nodes += 1
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			meshes += 1
			var mi: MeshInstance3D = n
			var am: Mesh = mi.mesh
			if am is ArrayMesh:
				var amesh: ArrayMesh = am
				for si in amesh.get_surface_count():
					var vl: int = amesh.surface_get_array_len(si)
					if String(mi.name) == "model_edge_lines":
						lines += vl / 2
					else:
						tris += vl / 3
			elif am is PrimitiveMesh:
				# 4.8 实证：PrimitiveMesh 无 surface_get_array_len——按图元参数估算
				var pm: PrimitiveMesh = am
				if pm is SphereMesh:
					var sm: SphereMesh = pm
					tris += sm.radial_segments * maxi(sm.rings - 1, 1) * 2
	return {"nodes": nodes, "meshes": meshes, "tris": tris, "lines": lines}
