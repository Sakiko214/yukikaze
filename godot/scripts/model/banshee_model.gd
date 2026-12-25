extends RefCounted
class_name BansheeModel
# banshee_model.gd — P3：女妖视觉模型移植（index.html 4676-5441 当前树实证）。
#
# createBansheeVisual 的 Node3D 等价：铁灰 X 形舰体母舰。上游结构 1:1：
#   · 材质桶（structBuckets/lightBuckets → mergeBuckets 按材质合并 + clampPositions
#     NaN 归零/ENVELOPE 钳制 + computeVertexNormals）——本移植 build_bucket_mesh
#     逐面法线等价（块面美学，无 flatShading——r128 教训）。
#   · 矩阵栈 withMatrix/withBend + add()（bend 先于矩阵；determinant<0 镜像→逐三角
#     交换 b/c）；loftGeometry 固定计数放样（截面面积符号修正 + 首尾封盖 + fixWinding
#     有符号体积<0 全翻转）；box/cyl/lightBox/octPoly/rectPoly/wingPoly/rootPoly/
#     offsetPoly/nacelle 环面——全部三角形汤管线（与 player_model/enemy_model 同构）。
#   · 8 个构建段：1 中央舰体、2 上层甲板/舰岛/双前 boom/过渡、3 机库壁/桁架/气缸组、
#     4 下甲板/龙骨/吊舱/腹部机械、5 引擎组（4 主 + 2 侧 + 环面环）、6 X 形臂 ×4
#     （placeArm：上对 −35°/y8.5/xScale1.06，下对 10°/y−5.5/xScale1.18/zOff36/bend−70，
#     镜像）+ 侧刃 ×2、7 细节件（LCG 种子 1234567——JS 双精度语义复现）+ 航行灯、
#     8 合并 + ENVELOPE 钳制。
#   · BANSHEE_VIS_SCALE=154.39 根缩放；buildBansheeObj：外层组（rotation order YXZ）
#     + 内层 rotation.y=π（机头 +Z 敌机 lookAt 约定）+ 共享网格资源克隆。
#   · BAN_PARTS 命中球（5441-5462 = 8 引擎 + 6 要害 + 22 翼停点 = 36）——debug 标记
#     （with_markers）：外层组（未缩放系）下每部位一个 SphereMesh 标记节点，位置 =
#     原始部位偏移（与已提交 banshee.gd build_parts() 1e-6 对齐）。
#
# == LCG 怪癖（上游 5297-5303）==
#   JS `s = (s * 1103515245 + 12345) & 0x7fffffff`——s·1103515245 ≈ 2.4e18 超 double
#   精确范围（2^53），上游实际行为 = float64 乘法 + mod 2^31；本移植复现该双精度语义
#   （fmod 路径），细节件布局与上游逐位一致。
#
# == 段标签（测试 (a) 用）==
#   hull（段1+4 中央/下甲板/龙骨）、deck（段2+3 甲板/舰岛/机库）、nacelles（段5 引擎组）、
#   wings（段6 X 臂/侧刃/爪）、tail（段2 后部传感器塔+舰尾结构）、greebles（段7）。

const GeometryHelpers := preload("res://scripts/model/geometry_helpers.gd")

const VIS_SCALE := 154.39

const ENVELOPE := {"minX": -90.0, "maxX": 90.0, "minY": -15.0, "maxY": 35.0,
		"minZ": -65.0, "maxZ": 65.0}
# ---- 材质（4683-4695 铁灰系；glass 带 emissive；lights 为 unshaded basic）----

const MAT_HULL_DARK := 0x2b343b

const MAT_HULL_MID := 0x3f4a52

const MAT_HULL_LIGHT := 0x55636d

const MAT_PANEL := 0x414d55

const MAT_DECK := 0x49555d

const MAT_DECK_LOWER := 0x333d44

const MAT_DECK_EDGE := 0x6f7c84

const MAT_METAL := 0x1e262c

const MAT_GLASS := 0x122329

const MAT_GLASS_EMISSIVE := 0x0a1a20

const LIGHT_WARM := 0xffa45c

const LIGHT_COOL := 0x8fd8e6

static func _make_material(key: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	match key:
		"hullDark":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_HULL_DARK)
		"hullMid":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_HULL_MID)
		"hullLight":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_HULL_LIGHT)
		"panel":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_PANEL)
		"deck":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_DECK)
		"deckLower":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_DECK_LOWER)
		"deckEdge":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_DECK_EDGE)
		"metal":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_METAL)
		"glass":
			mat.albedo_color = GeometryHelpers.hex_color(MAT_GLASS)
			mat.emission_enabled = true
			mat.emission = GeometryHelpers.hex_color(MAT_GLASS_EMISSIVE)
		"warm":
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = Color(1.0, 0.643, 0.361, 1.0)      # 0xffa45c basic 语义
		"cool":
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = Color(0.561, 0.847, 0.902, 1.0)    # 0x8fd8e6
		_:
			mat.albedo_color = GeometryHelpers.hex_color(MAT_HULL_MID)
	if key != "warm" and key != "cool" and key != "glass":
		mat.roughness = 1.0
		mat.metallic = 0.0
	return mat
# ---------------------------------------------------------------------------
# 几何原语（三角形汤：Array[[Vector3,Vector3,Vector3]]）
# ---------------------------------------------------------------------------
# 有符号体积 <0 → 全三角交换 b/c（上游 fixWinding 4252-4270 逐字）

class _Builder:
	extends RefCounted
	var buckets: Dictionary = {}          # mat_key → Array of tri-lists
	var section_tris: Dictionary = {}
	var mat_tris: Dictionary = {}
	var current_matrix := Transform3D()
	var matrix_stack: Array = []
	var current_bend := 0.0
	var section := "hull"
	var nan_verts := 0
	var clamped_verts := 0
	var _lcg_s := 1234567

	# ---- primitives（上游 box/cyl/loft/poly 工具，_Builder 私有）----

	func _fix_winding(tris: Array) -> void:
		var vol := 0.0
		for t in tris:
			var tri3: Array = t
			var a: Vector3 = tri3[0]
			var b: Vector3 = tri3[1]
			var c: Vector3 = tri3[2]
			vol += a.x * (b.y * c.z - b.z * c.y) + a.y * (b.z * c.x - b.x * c.z) \
					+ a.z * (b.x * c.y - b.y * c.x)
		if vol < 0.0:
			for t in tris:
				var tri3: Array = t
				var tmp: Variant = tri3[1]
				tri3[1] = tri3[2]
				tri3[2] = tmp
	# 朝外绕序修正：dot(面法线, ref(质心)) < 0 → 交换 b/c

	func _fix_outward(tris: Array, ref_fn: Callable) -> void:
		for t in tris:
			var tri3: Array = t
			var a: Vector3 = tri3[0]
			var b: Vector3 = tri3[1]
			var c: Vector3 = tri3[2]
			var n := (b - a).cross(c - a)
			var centroid := (a + b + c) / 3.0
			var ref: Vector3 = ref_fn.call(centroid)
			if n.dot(ref) < 0.0:
				var tmp: Variant = tri3[1]
				tri3[1] = tri3[2]
				tri3[2] = tmp
	# BoxGeometry 等价（12 三角，中心原点）

	func _box_tris(w: float, h: float, d: float) -> Array:
		var hw := w / 2.0
		var hh := h / 2.0
		var hd := d / 2.0
		var tris: Array = []
		# 6 面 × 2 三角（绕序任意，_fix_outward 以质心方向为准）
		var faces := [
			[Vector3(hw, -hh, -hd), Vector3(hw, -hh, hd), Vector3(hw, hh, hd), Vector3(hw, hh, -hd)],
			[Vector3(-hw, -hh, -hd), Vector3(-hw, hh, -hd), Vector3(-hw, hh, hd), Vector3(-hw, -hh, hd)],
			[Vector3(-hw, hh, -hd), Vector3(hw, hh, -hd), Vector3(hw, hh, hd), Vector3(-hw, hh, hd)],
			[Vector3(-hw, -hh, -hd), Vector3(-hw, -hh, hd), Vector3(hw, -hh, hd), Vector3(hw, -hh, -hd)],
			[Vector3(-hw, -hh, hd), Vector3(hw, -hh, hd), Vector3(hw, hh, hd), Vector3(-hw, hh, hd)],
			[Vector3(-hw, -hh, -hd), Vector3(hw, -hh, -hd), Vector3(hw, hh, -hd), Vector3(-hw, hh, -hd)],
		]
		for f in faces:
			var q: Array = f
			tris.append([q[0], q[1], q[2]])
			tris.append([q[0], q[2], q[3]])
		_fix_outward(tris, func(c: Vector3) -> Vector3: return c)
		return tris
	# CylinderGeometry 等价（rTop/rBot/h/seg，Y 轴中心，含端盖）

	func _cyl_tris(r_top: float, r_bot: float, h: float, seg: int) -> Array:
		var tris: Array = []
		var hh := h / 2.0
		var top: Array = []
		var bot: Array = []
		for i in seg:
			var a := float(i) / float(seg) * TAU
			var sa := sin(a)
			var ca := cos(a)
			top.append(Vector3(r_top * sa, hh, r_top * ca))
			bot.append(Vector3(r_bot * sa, -hh, r_bot * ca))
		# 侧面
		for i in seg:
			var k := (i + 1) % seg
			tris.append([top[i], top[k], bot[k]])
			tris.append([top[i], bot[k], bot[i]])
		_fix_outward(tris, func(c: Vector3) -> Vector3: return Vector3(c.x, 0.0, c.z))
		# 端盖（扇形）
		var ct := Vector3(0.0, hh, 0.0)
		var cb := Vector3(0.0, -hh, 0.0)
		for i in seg:
			var k := (i + 1) % seg
			tris.append([ct, top[i], top[k]])
			tris.append([cb, bot[k], bot[i]])
		_fix_outward(tris.slice(tris.size() - 2 * seg), func(c: Vector3) -> Vector3:
			return Vector3(0.0, 1.0 if c.y >= 0.0 else -1.0, 0.0))
		return tris
	# OctahedronGeometry(s, 0) 等价（8 三角）

	func _octa_tris(s: float) -> Array:
		var px := Vector3(s, 0, 0)
		var nx := Vector3(-s, 0, 0)
		var py := Vector3(0, s, 0)
		var ny := Vector3(0, -s, 0)
		var pz := Vector3(0, 0, s)
		var nz := Vector3(0, 0, -s)
		var tris: Array = []
		for a in [px, nx]:
			for b in [py, ny]:
				for c in [pz, nz]:
					tris.append([a, b, c])
		_fix_outward(tris, func(cent: Vector3) -> Vector3: return cent)
		return tris
	# TorusGeometry(R, r, radialSeg, tubularSeg) 等价（three 约定：u 绕主环 XY 平面，
	# v 绕管截面；孔沿 Z 轴——上游引擎环 z 轴语义一致）

	func _torus_tris(major_r: float, minor_r: float, radial_seg: int, tubular_seg: int) -> Array:
		var tris: Array = []
		var pt := func(u: float, v: float) -> Vector3:
			return Vector3((major_r + minor_r * cos(v)) * cos(u),
					(major_r + minor_r * cos(v)) * sin(u), minor_r * sin(v))
		for i in tubular_seg:
			var u1 := float(i) / float(tubular_seg) * TAU
			var u2 := float(i + 1) / float(tubular_seg) * TAU
			for j in radial_seg:
				var v1 := float(j) / float(radial_seg) * TAU
				var v2 := float(j + 1) / float(radial_seg) * TAU
				var p11: Vector3 = pt.call(u1, v1)
				var p21: Vector3 = pt.call(u2, v1)
				var p22: Vector3 = pt.call(u2, v2)
				var p12: Vector3 = pt.call(u1, v2)
				tris.append([p11, p21, p22])
				tris.append([p11, p22, p12])
		_fix_outward(tris, func(c: Vector3) -> Vector3:
			# 管中心圆上的最近点 → 向外
			var u: float = atan2(c.y, c.x)
			var center := Vector3(major_r * cos(u), major_r * sin(u), 0.0)
			var d := c - center
			return d if d.length_squared() > 1e-12 else Vector3(0.0, 0.0, 1.0))
		return tris
	# loftGeometry（上游 4841-4885 逐字）：固定计数放样——截面面积符号修正 +
	# 侧面双三角 + 首尾封盖 + fixWinding。sections: [{a: float, poly: [[u,v],...]}]

	func _loft_geometry(axis: String, sections: Array) -> Array:
		var secs: Array = []
		for s in sections:
			var sd: Dictionary = s
			var poly: Array = (sd.get("poly", []) as Array).duplicate(true)
			var area := 0.0
			for i in poly.size():
				var a: Array = poly[i]
				var b: Array = poly[(i + 1) % poly.size()]
				area += float(a[0]) * float(b[1]) - float(b[0]) * float(a[1])
			if area < 0.0:
				poly.reverse()
			secs.append({"a": float(sd.get("a", 0.0)), "poly": poly})
		var n: int = ((secs[0] as Dictionary)["poly"] as Array).size()
		var tris: Array = []
		# put(a,u,v)：axis 'z' → (u,v,a)；axis 'x' → (a,v,u)
		for i in range(secs.size() - 1):
			var ad: Dictionary = secs[i]
			var bd: Dictionary = secs[i + 1]
			var ap: Array = ad["poly"]
			var bp: Array = bd["poly"]
			var aa: float = ad["a"]
			var ba: float = bd["a"]
			for j in n:
				var k: int = (j + 1) % n
				var a0: Array = ap[j]
				var a1: Array = ap[k]
				var b0: Array = bp[j]
				var b1: Array = bp[k]
				var pA0: Vector3
				var pA1: Vector3
				var pB1: Vector3
				var pB0: Vector3
				if axis == "z":
					pA0 = Vector3(float(a0[0]), float(a0[1]), aa)
					pA1 = Vector3(float(a1[0]), float(a1[1]), aa)
					pB1 = Vector3(float(b1[0]), float(b1[1]), ba)
					pB0 = Vector3(float(b0[0]), float(b0[1]), ba)
				else:
					pA0 = Vector3(aa, float(a0[1]), float(a0[0]))
					pA1 = Vector3(aa, float(a1[1]), float(a1[0]))
					pB1 = Vector3(ba, float(b1[1]), float(b1[0]))
					pB0 = Vector3(ba, float(b0[1]), float(b0[0]))
				tris.append([pA0, pA1, pB1])
				tris.append([pA0, pB1, pB0])
		# 封盖：首（flip）/尾（不 flip）——扇形自 poly[0]
		var cap := func(sd_: Dictionary, flip: bool) -> void:
			var p: Array = sd_["poly"]
			var aa2: float = sd_["a"]
			var p0: Array = p[0]
			var base: Vector3
			if axis == "z":
				base = Vector3(float(p0[0]), float(p0[1]), aa2)
			else:
				base = Vector3(aa2, float(p0[1]), float(p0[0]))
			for j in range(1, n - 1):
				var p1: Array = p[j]
				var p2: Array = p[j + 1]
				var v1: Vector3
				var v2: Vector3
				if axis == "z":
					v1 = Vector3(float(p1[0]), float(p1[1]), aa2)
					v2 = Vector3(float(p2[0]), float(p2[1]), aa2)
				else:
					v1 = Vector3(aa2, float(p1[1]), float(p1[0]))
					v2 = Vector3(aa2, float(p2[1]), float(p2[0]))
				if flip:
					tris.append([base, v2, v1])
				else:
					tris.append([base, v1, v2])
		cap.call(secs[0], true)
		cap.call(secs[secs.size() - 1], false)
		_fix_winding(tris)
		return tris

	# ---- 截面多边形助手（4795-4830 逐字）----

	func _rect_poly(w: float, h: float) -> Array:
		return [[-w / 2.0, -h / 2.0], [w / 2.0, -h / 2.0], [w / 2.0, h / 2.0], [-w / 2.0, h / 2.0]]

	func _oct_poly(w: float, yb: float, yt: float, c: float = 0.28) -> Array:
		var h := yt - yb
		return [
			[w * (1.0 - c), yb], [w, yb + h * c], [w, yt - h * c], [w * (1.0 - c), yt],
			[-w * (1.0 - c), yt], [-w, yt - h * c], [-w, yb + h * c], [-w * (1.0 - c), yb],
		]

	func _wing_poly(z_lead: float, z_trail: float, yc: float, h: float) -> Array:
		var inset := minf(1.8, (z_trail - z_lead) * 0.2)
		return [
			[z_lead, yc], [z_lead + inset, yc - h], [z_trail - inset, yc - h],
			[z_trail, yc], [z_trail - inset, yc + h], [z_lead + inset, yc + h],
		]

	func _root_poly(z_lead: float, z_trail: float, yc: float, h: float) -> Array:
		var inset := minf(2.0, (z_trail - z_lead) * 0.22)
		return [
			[z_lead, yc - h * 0.5], [z_lead + inset, yc - h], [z_trail - inset, yc - h],
			[z_trail, yc - h * 0.5], [z_trail, yc + h * 0.5], [z_trail - inset, yc + h],
			[z_lead + inset, yc + h], [z_lead, yc + h * 0.5],
		]

	func _offset_poly(poly: Array, dx: float, dy: float = 0.0) -> Array:
		var out: Array = []
		for p in poly:
			var pp: Array = p
			out.append([float(pp[0]) + dx, float(pp[1]) + dy])
		return out

	# ---------------------------------------------------------------------------
	# _Builder：矩阵栈 + 材质桶 + 段标签（上游 assembly helpers 4711-4890）

	# ---------------------------------------------------------------------------
	const DEG := PI / 180.0

	func _t_translation(x: float, y: float, z: float) -> Transform3D:
		return Transform3D(Basis(), Vector3(x, y, z))

	func _t_rotation_y(a: float) -> Transform3D:
		return Transform3D(Basis(Vector3(0.0, 1.0, 0.0), a), Vector3.ZERO)

	func _t_scale(x: float, y: float, z: float) -> Transform3D:
		return Transform3D(Basis(Vector3(x, 0.0, 0.0), Vector3(0.0, y, 0.0), Vector3(0.0, 0.0, z)), Vector3.ZERO)

	func with_matrix(m: Transform3D, fn: Callable) -> void:
		matrix_stack.append(current_matrix)
		current_matrix = current_matrix * m
		fn.call()
		current_matrix = matrix_stack.pop_back()

	func with_bend(amount: float, fn: Callable) -> void:
		var prev := current_bend
		current_bend = amount
		fn.call()
		current_bend = prev
	# add（上游 4737-4762）：bend（局部坐标，先于矩阵）→ currentMatrix 变换 →
	# determinant<0 镜像逐三角交换 b/c → 入桶 + 段/材质计数

	func add(mat_key: String, tris: Array) -> void:
		if current_bend != 0.0:
			for t in tris:
				var tri3: Array = t
				for j in 3:
					var v: Vector3 = tri3[j]
					var tt := clampf((v.x - 6.0) / 78.0, 0.0, 1.0)
					tri3[j] = Vector3(v.x, v.y, v.z + current_bend * tt * tt)
		var b := current_matrix.basis
		var o := current_matrix.origin
		var mirrored := b.determinant() < 0.0
		for t in tris:
			var tri3: Array = t
			tri3[0] = b * tri3[0] + o
			tri3[1] = b * tri3[1] + o
			tri3[2] = b * tri3[2] + o
		if mirrored:
			for t in tris:
				var tri3: Array = t
				var tmp: Variant = tri3[1]
				tri3[1] = tri3[2]
				tri3[2] = tmp
		if not buckets.has(mat_key):
			buckets[mat_key] = []
		(buckets[mat_key] as Array).append(tris)
		section_tris[section] = int(section_tris.get(section, 0)) + tris.size()
		mat_tris[mat_key] = int(mat_tris.get(mat_key, 0)) + tris.size()

	func _xform(tris: Array, rx: float, ry: float, rz: float, x: float, y: float, z: float) -> void:
		for t in tris:
			var tri3: Array = t
			for j in 3:
				var v: Vector3 = tri3[j]
				if rx != 0.0:
					v = v.rotated(Vector3(1.0, 0.0, 0.0), rx)
				if ry != 0.0:
					v = v.rotated(Vector3(0.0, 1.0, 0.0), ry)
				if rz != 0.0:
					v = v.rotated(Vector3(0.0, 0.0, 1.0), rz)
				tri3[j] = v + Vector3(x, y, z)

	func box(mat_key: String, w: float, h: float, d: float, x: float, y: float, z: float,
			rx: float = 0.0, ry: float = 0.0, rz: float = 0.0) -> void:
		var tris := _box_tris(w, h, d)
		_xform(tris, rx, ry, rz, x, y, z)
		add(mat_key, tris)

	func cyl(mat_key: String, r_top: float, r_bot: float, h: float, seg: int,
			x: float, y: float, z: float, axis: String = "y") -> void:
		var tris := _cyl_tris(r_top, r_bot, h, seg)
		var rx := 0.0
		var rz := 0.0
		if axis == "z":
			rx = PI / 2.0
		elif axis == "x":
			rz = PI / 2.0
		_xform(tris, rx, 0.0, rz, x, y, z)
		add(mat_key, tris)

	func light_box(mat_key: String, s: float, x: float, y: float, z: float) -> void:
		var tris: Array = _octa_tris(s)
		_xform(tris, 0.0, 0.0, 0.0, x, y, z)
		add(mat_key, tris)

	func loft_z(mat_key: String, sections: Array) -> void:
		add(mat_key, _loft_geometry("z", sections))

	func loft_x(mat_key: String, sections: Array) -> void:
		add(mat_key, _loft_geometry("x", sections))
	# JS 双精度 LCG 语义（上游 5297-5303：s·1103515245 超 double 精确范围——
	# float64 乘法 + mod 2^31 复现上游实际行为）

	func lcg() -> float:
		var prod := float(_lcg_s) * 1103515245.0 + 12345.0
		var r: float = fmod(prod, 2147483648.0)
		_lcg_s = int(r)
		return float(_lcg_s) / float(0x7fffffff)

	func finger_seg(mat_key: String, len: float, w0: float, h0: float, w1: float, h1: float,
			x: float, y: float, z: float, yaw: float, pitch: float = 0.0) -> void:
		var tris := _loft_geometry("x", [
			{"a": 0.0, "poly": _rect_poly(w0, h0)},
			{"a": len, "poly": _rect_poly(w1, h1)},
		])
		if pitch != 0.0:
			for t in tris:
				var tri3: Array = t
				tri3[0] = tri3[0].rotated(Vector3(0.0, 0.0, 1.0), pitch)
				tri3[1] = tri3[1].rotated(Vector3(0.0, 0.0, 1.0), pitch)
				tri3[2] = tri3[2].rotated(Vector3(0.0, 0.0, 1.0), pitch)
		var m := _t_rotation_y(yaw)
		m.origin = Vector3(x, y, z)
		for t in tris:
			var tri3: Array = t
			tri3[0] = m.basis * tri3[0] + m.origin
			tri3[1] = m.basis * tri3[1] + m.origin
			tri3[2] = m.basis * tri3[2] + m.origin
		add(mat_key, tris)

	func claw_finger(x: float, y: float, z: float, yaw: float, len1: float, len2: float,
			w: float, h: float) -> void:
		finger_seg("hullMid", len1, w, h, w * 0.62, h * 0.62, x, y, z, yaw, -0.03)
		var x2 := x + cos(yaw) * len1
		var z2 := z + sin(yaw) * len1
		box("metal", 1.7, h * 0.9, 1.7, x2, y, z2, 0.0, yaw, 0.0)
		finger_seg("hullMid", len2, w * 0.62, h * 0.62, 0.14, 0.14, x2, y - 0.2, z2, yaw + 0.09, -0.11)

	func build_arm(opts: Dictionary) -> void:
		var cs := float(opts.get("chord", 1.0))
		var ts := float(opts.get("thick", 1.0))
		var fs := float(opts.get("fingers", 1.0))
		loft_x("hullMid", [
			{"a": 2.0, "poly": _root_poly(-5.0 * cs, 7.0 * cs, 0.0, 2.3 * ts)},
			{"a": 9.0, "poly": _root_poly(-7.0 * cs, 9.0 * cs, 0.0, 2.9 * ts)},
			{"a": 17.0, "poly": _root_poly(-6.0 * cs, 10.5 * cs, 0.0, 2.5 * ts)},
			{"a": 23.0, "poly": _root_poly(-4.0 * cs, 11.0 * cs, 0.0, 2.0 * ts)},
		])
		loft_x("hullDark", [
			{"a": 18.0, "poly": _wing_poly(-4.5 * cs, 10.5 * cs, 0.0, 1.55 * ts)},
			{"a": 30.0, "poly": _wing_poly(-2.5 * cs, 10.5 * cs, 0.15, 1.10 * ts)},
			{"a": 41.0, "poly": _wing_poly(-0.5 * cs, 10.0 * cs, 0.3, 0.72 * ts)},
			{"a": 50.0, "poly": _wing_poly(1.5 * cs, 9.0 * cs, 0.45, 0.42 * ts)},
			{"a": 55.0, "poly": _wing_poly(3.0 * cs, 8.0 * cs, 0.55, 0.22 * ts)},
		])
		var deck: Variant = opts.get("deck", null)
		if deck != null:
			var dkd: Dictionary = deck
			var dy := float(dkd.get("y", 0.0))
			var dt := float(dkd.get("t", 0.5))
			var dw := float(dkd.get("w", 1.0))
			var dsecs := [[4.0, -6.0, 8.0], [16.0, -8.0, 10.5], [28.0, -7.0, 12.5],
					[38.0, -4.0, 14.0], [46.0, -1.0, 15.5], [50.0, 1.0, 15.8]]
			var secs: Array = []
			for s in dsecs:
				var sv: Array = s
				var z0 := float(sv[1]) * cs * dw
				var z1 := float(sv[2]) * cs * dw
				secs.append({"a": float(sv[0]), "poly": [[z0, dy], [z1, dy], [z1, dy + dt], [z0, dy + dt]]})
			loft_x("deck", secs)
			for i in 4:
				box("deckEdge", 0.6, 0.32, 5.0 * cs * dw, 10.0 + float(i) * 9.0, dy + dt + 0.12,
						(9.0 + float(i) * 1.9) * cs * dw)
				box("hullLight", 3.4, 0.18, 1.3, 14.0 + float(i) * 9.0, dy + dt + 0.2,
						(5.0 + float(i) * 2.2) * cs * dw)
		box("hullLight", 26.0, 0.5, 2.8, 33.0, 1.45 * ts, 9.5 * cs)
		box("panel", 18.0, 0.55, 1.6, 26.0, 1.8 * ts, 6.5 * cs)
		box("deckEdge", 9.0, 0.3, 0.8, 45.0, 1.05 * ts, 13.0 * cs)
		box("glass", 5.0, 0.4, 3.2, 29.0, 1.25 * ts, 10.5 * cs)
		for i in 3:
			box("deckEdge", 6.0, 0.25, 0.5, 24.0 + float(i) * 10.0, 1.05 * ts, (4.0 + float(i) * 4.0) * cs)
			box("metal", 0.4, 0.3, 9.0 * cs, 27.0 + float(i) * 10.0, 0.95 * ts, 10.0 * cs)
		cyl("metal", 4.2 * ts, 4.2 * ts, 2.6, 10, 14.0, 0.0, 1.5 * cs, "x")
		box("hullMid", 7.5, 2.0 * ts, 9.0 * cs, 56.0, 0.5, 11.0 * cs)
		box("metal", 2.6, 2.6 * ts, 9.5 * cs, 53.5, 0.5, 11.0 * cs)
		# webbed palm joining the claw roots
		loft_x("hullMid", [
			{"a": 52.0, "poly": [[4.0 * cs, -0.2], [16.0 * cs, -0.2], [17.0 * cs, 1.2], [4.0 * cs, 1.2]]},
			{"a": 58.0, "poly": [[2.0 * cs, -0.1], [18.0 * cs, -0.1], [19.0 * cs, 1.1], [2.0 * cs, 1.1]]},
			{"a": 63.0, "poly": [[4.0 * cs, 0.2], [17.0 * cs, 0.2], [18.0 * cs, 0.8], [4.0 * cs, 0.8]]},
		])
		box("hullLight", 5.5, 0.22, 9.0 * cs, 58.0, 1.36, 10.5 * cs)
		var fz := [4.5, 7.8, 11.2, 14.6]
		var fy := [0.5, -0.1, 0.35, -0.4]
		var fyaw := [-0.38, -0.13, 0.10, 0.32]
		var flen := [11.0, 14.0, 15.0, 12.0]
		for i in 4:
			claw_finger(57.0, float(fy[i]), float(fz[i]) * cs, float(fyaw[i]),
					float(flen[i]) * fs, float(flen[i]) * fs * 0.85, 3.4, 1.9)
		finger_seg("hullDark", 15.0, 1.4, 1.4, 0.08, 0.08, 54.0, 0.3, 18.0 * cs, 0.18)
		box("hullDark", 6.0, 2.0, 5.5, 27.0, -2.0, 7.0 * cs)
		box("metal", 4.0, 1.2, 4.0, 27.0, -3.3, 7.0 * cs)
		cyl("metal", 1.0, 1.0, 7.0, 8, 38.0, -2.0, 6.0 * cs, "z")
		box("hullMid", 4.0, 1.6, 3.6, 43.0, -1.6, 9.0 * cs)
		light_box("cool", 0.32, 57.5, 1.9, 11.5 * cs)

	func place_arm(angle: float, y: float, opts: Dictionary, mirror: bool,
			x_scale: float, z_off: float, bend: float) -> void:
		var m := _t_rotation_y(angle * DEG)
		m = m * _t_scale(x_scale, 1.0, 1.0)
		m.origin = Vector3(0.0, y, z_off)
		if mirror:
			m = _t_scale(-1.0, 1.0, 1.0) * m
		with_matrix(m, func() -> void:
			with_bend(bend, func() -> void:
				build_arm(opts)))

	func build_blade() -> void:
		loft_x("hullMid", [
			{"a": 6.0, "poly": _wing_poly(-4.0, 6.0, 0.0, 1.8)},
			{"a": 13.0, "poly": _wing_poly(-5.0, 8.0, 0.0, 1.5)},
			{"a": 20.0, "poly": _wing_poly(-3.0, 9.0, 0.0, 1.0)},
			{"a": 25.0, "poly": _wing_poly(-0.5, 10.5, 0.1, 0.6)},
			{"a": 29.0, "poly": _wing_poly(2.0, 11.5, 0.2, 0.3)},
		])
		box("hullLight", 15.0, 0.4, 1.8, 17.0, 1.0, 5.8)
		box("hullDark", 8.0, 0.6, 5.0, 13.0, -1.4, 5.0)
		box("hullMid", 2.0, 4.0, 5.0, 29.0, 0.6, 8.0)
		box("deckEdge", 1.2, 0.25, 4.6, 29.0, 2.7, 8.0)
		finger_seg("hullLight", 7.0, 1.4, 1.2, 0.1, 0.1, 28.0, 0.2, 9.0, 0.18)
		finger_seg("hullLight", 6.0, 1.2, 1.0, 0.1, 0.1, 27.0, 0.2, 6.5, -0.12)
		box("metal", 4.0, 1.6, 5.0, 20.0, -2.0, 4.0)
	var ring_z := 26.0

	func build() -> void:

		# ================= 1. central hull =================
		section = "hull"
		var hull_sections: Array = [
			[-8.0, 1.6, -0.6, 1.2], [-4.0, 5.0, -2.6, 4.2], [2.0, 8.6, -4.6, 6.2],
			[10.0, 11.2, -6.2, 7.3], [20.0, 11.6, -6.6, 7.5], [30.0, 10.4, -6.0, 6.9],
			[38.0, 8.2, -4.6, 5.4], [44.0, 6.0, -3.2, 3.8], [48.0, 3.8, -1.8, 2.4],
		]
		var hs: Array = []
		for s in hull_sections:
			var sv: Array = s
			hs.append({"a": float(sv[0]), "poly": _oct_poly(float(sv[1]), float(sv[2]), float(sv[3]))})
		loft_z("hullMid", hs)
		for side in [-1.0, 1.0]:
			for i in 5:
				var z := -2.0 + float(i) * 11.0
				var w: float = 11.6 - abs(z) * 0.045
				box("panel", 1.1, 2.8, 9.4, side * (w + 0.1), 1.2, z)
				box("hullLight", 0.45, 0.4, 9.4, side * (w + 0.72), 2.75, z)
				box("metal", 0.8, 1.1, 4.2, side * (w + 0.45), -1.4, z + 3.0)
		box("hullLight", 3.6, 1.4, 4.4, 0.0, 0.4, -5.5)
		box("metal", 2.4, 0.9, 2.6, 0.0, -0.2, -7.6)
		box("hullMid", 6.5, 2.2, 5.0, 0.0, 0.3, 46.5)

		# ================= 2. top deck / bridge / booms =================
		section = "deck"
		var deck_spec: Array = [
			[-6.0, 4.5], [2.0, 8.0], [12.0, 10.5], [22.0, 10.5], [32.0, 9.0], [40.0, 6.5], [45.0, 3.5],
		]
		var ds: Array = []
		for s in deck_spec:
			var sv: Array = s
			ds.append({"a": float(sv[0]), "poly": [[-float(sv[1]), 7.55], [float(sv[1]), 7.55],
					[float(sv[1]), 8.35], [-float(sv[1]), 8.35]]})
		loft_z("deck", ds)
		for i in range(deck_spec.size() - 1):
			var z0 := float((deck_spec[i] as Array)[0])
			var z1 := float((deck_spec[i + 1] as Array)[0])
			var w := (float((deck_spec[i] as Array)[1]) + float((deck_spec[i + 1] as Array)[1])) / 2.0
			for side in [-1.0, 1.0]:
				box("deckEdge", 0.35, 0.55, z1 - z0 - 1.2, side * (w - 0.25), 8.45, (z0 + z1) / 2.0)
		box("deckEdge", 1.0, 0.08, 50.0, 0.0, 8.39, 20.0)
		for i in 6:
			box("panel", 7.5, 0.07, 0.45, 0.0, 8.41, -2.0 + float(i) * 9.0)
		box("deckLower", 4.4, 0.12, 7.2, 0.0, 8.42, 6.0)
		box("deckLower", 4.4, 0.12, 7.2, 0.0, 8.42, 34.0)
		for i in 6:
			var z := -2.0 + float(i) * 8.5
			var x := (3.4 if i % 2 == 1 else -3.4)
			cyl("deckEdge", 1.35, 1.35, 0.1, 10, x, 8.45, z, "y")
			cyl("metal", 1.1, 1.1, 0.16, 10, x, 8.47, z, "y")
		# circular deck ring amidships
		ring_z = 26.0
		for i in 16:
			var a := float(i) / 16.0 * TAU
			box("deck", 3.0, 0.55, 2.1, cos(a) * 7.3, 8.68, ring_z + sin(a) * 7.3, 0.0, a + PI / 2.0, 0.0)
		box("deckEdge", 14.6, 0.35, 1.0, 0.0, 8.82, ring_z)
		box("deckEdge", 1.0, 0.35, 14.6, 0.0, 8.82, ring_z)
		cyl("metal", 3.6, 3.6, 0.5, 12, 0.0, 8.62, ring_z, "y")
		cyl("deckEdge", 2.9, 2.9, 0.18, 12, 0.0, 8.90, ring_z, "y")
		cyl("glass", 2.1, 2.1, 0.24, 12, 0.0, 8.92, ring_z, "y")
		# deck machinery: turrets, crane, equipment, masts
		for spec in [[8.0, -4.6], [36.0, 4.4]]:
			var sv: Array = spec
			var z := float(sv[0])
			var x := float(sv[1])
			cyl("hullDark", 2.1, 2.3, 0.9, 8, x, 8.75, z, "y")
			cyl("metal", 1.4, 1.4, 0.7, 8, x, 9.3, z, "y")
			box("hullMid", 0.45, 0.4, 5.4, x - 0.5, 9.35, z - 2.2)
			box("hullMid", 0.45, 0.4, 5.4, x + 0.5, 9.35, z - 2.2)
		box("hullMid", 2.4, 1.2, 2.4, 6.4, 9.0, 4.0)
		box("metal", 0.7, 0.7, 12.0, 6.4, 9.9, 9.0)
		box("metal", 0.4, 3.2, 0.4, 6.4, 8.4, 14.6)
		box("deckEdge", 1.4, 0.6, 1.4, 6.4, 6.7, 14.6)
		box("panel", 3.2, 0.8, 2.4, -5.4, 8.8, 9.5)
		box("metal", 2.0, 1.0, 1.6, 5.2, 8.9, -1.5)
		cyl("metal", 0.06, 0.26, 4.6, 4, -6.5, 10.8, 2.0)
		cyl("metal", 0.05, 0.22, 3.4, 4, 7.0, 10.2, 12.0)
		# bridge island
		var bz := -2.0
		box("hullMid", 9.0, 3.0, 10.0, 0.0, 9.9, bz)
		box("hullLight", 7.0, 2.2, 8.0, 0.0, 12.4, bz - 0.5)
		box("hullMid", 4.5, 1.8, 5.0, 0.0, 14.4, bz - 1.0)
		box("deckEdge", 3.2, 0.5, 3.6, 0.0, 15.5, bz - 1.0)
		box("glass", 7.6, 0.65, 0.25, 0.0, 12.5, bz - 4.6)
		box("glass", 0.25, 0.6, 6.5, 3.55, 12.4, bz - 0.5)
		box("glass", 0.25, 0.6, 6.5, -3.55, 12.4, bz - 0.5)
		box("glass", 3.8, 0.5, 0.25, 0.0, 14.5, bz - 3.6)
		cyl("metal", 1.5, 1.5, 0.3, 10, 2.6, 13.4, bz - 3.5, "z")
		cyl("deckEdge", 0.35, 0.35, 1.2, 6, 2.6, 13.4, bz - 2.8, "z")
		cyl("metal", 0.08, 0.42, 5.4, 4, -1.4, 17.6, bz - 1.0)
		cyl("metal", 0.06, 0.28, 3.6, 4, 1.2, 16.8, bz + 0.5)
		# aft sensor tower（tail 标签）
		section = "tail"
		box("hullMid", 6.4, 2.2, 6.4, 0.0, 9.4, 40.0)
		box("hullLight", 4.2, 1.5, 4.2, 0.0, 11.1, 40.0)
		cyl("metal", 0.07, 0.32, 4.4, 4, 0.0, 13.5, 40.5)
		cyl("deckEdge", 1.4, 1.4, 0.22, 10, 0.0, 12.0, 40.5, "y")
		section = "deck"
		# deck support struts
		for z in [6.0, 16.0, 30.0, 42.0]:
			box("hullDark", 0.7, 3.2, 0.7, -3.4, 6.2, float(z))
			box("hullDark", 0.7, 3.2, 0.7, 3.4, 6.2, float(z))
		# twin forward booms (bow island spars)
		var boom_sec: Array = [
			[-60.0, 3.6, 1.20, 3.60], [-54.0, 4.0, 1.00, 4.40], [-46.0, 4.4, 0.80, 5.20],
			[-36.0, 4.8, 0.60, 5.90], [-24.0, 5.1, 0.40, 6.50], [-10.0, 5.3, 0.20, 6.90],
			[4.0, 5.3, 0.20, 7.00], [16.0, 5.0, 0.20, 6.40], [24.0, 4.4, 0.20, 5.40],
		]
		for side in [-1.0, 1.0]:
			var bs1: Array = []
			var bs2: Array = []
			for s in boom_sec:
				var sv: Array = s
				bs1.append({"a": float(sv[0]),
						"poly": _offset_poly(_oct_poly(1.5, float(sv[2]), float(sv[3]), 0.3), side * float(sv[1]))})
				bs2.append({"a": float(sv[0]),
						"poly": _offset_poly(_oct_poly(1.1, float(sv[3]), float(sv[3]) + 0.3, 0.35), side * float(sv[1]))})
			loft_z("hullMid", bs1)
			loft_z("deckEdge", bs2)
			for i in 7:
				var z := -46.0 + float(i) * 10.0
				var xo := 4.2 + (z + 60.0) * 0.018
				box("panel", 3.4, 1.7, 6.4, side * xo, 3.2, z)
				box("glass", 3.5, 0.45, 4.0, side * xo, 3.7, z)
				box("hullLight", 3.8, 0.28, 6.8, side * xo, 4.15, z)
			cyl("metal", 0.06, 0.24, 4.0, 4, side * 4.6, 7.6, -12.0)
			cyl("metal", 0.05, 0.18, 2.8, 4, side * 4.4, 7.3, 6.0)
			cyl("deckEdge", 0.7, 0.7, 0.18, 8, side * 5.0, 7.1, -2.0, "y")
			box("hullDark", 0.35, 2.0, 9.0, side * 4.4, -0.4, -46.0)
		var brace_z := [-58.0, -50.0]
		for z in brace_z:
			var w := 1.2 + 4.0 * minf(1.0, (float(z) + 62.0) / 84.0 * 1.6)
			box("metal", w * 2.0, 0.3, 0.45, 0.0, 9.0, float(z))
		# rounded obtuse junction: booms -> upper boomerang deck
		loft_z("deck", [
			{"a": -15.0, "poly": _oct_poly(0.9, 8.35, 8.95, 0.5)},
			{"a": -12.0, "poly": _oct_poly(2.4, 8.35, 8.95, 0.45)},
			{"a": -9.0, "poly": _oct_poly(4.0, 8.35, 8.95, 0.4)},
			{"a": -5.0, "poly": _oct_poly(5.6, 8.35, 8.95, 0.35)},
			{"a": -1.0, "poly": _oct_poly(6.6, 8.35, 8.95, 0.3)},
			{"a": 4.0, "poly": _oct_poly(6.9, 8.35, 8.95, 0.3)},
			{"a": 9.0, "poly": _oct_poly(6.2, 8.35, 8.95, 0.3)},
		])
		loft_z("deckLower", [
			{"a": 0.0, "poly": _oct_poly(0.8, -2.9, -2.35, 0.5)},
			{"a": 3.0, "poly": _oct_poly(2.2, -2.9, -2.35, 0.45)},
			{"a": 6.0, "poly": _oct_poly(3.8, -2.9, -2.35, 0.4)},
			{"a": 10.0, "poly": _oct_poly(5.2, -2.9, -2.35, 0.35)},
			{"a": 14.0, "poly": _oct_poly(6.0, -2.9, -2.35, 0.3)},
			{"a": 18.0, "poly": _oct_poly(5.4, -2.9, -2.35, 0.3)},
		])

		# ================= 3. hangar walls / trusses / cylinder banks =================
		for side in [-1.0, 1.0]:
			for i in 6:
				var z := -4.0 + float(i) * 8.0
				box("hullDark", 2.2, 5.4, 6.4, side * 11.6, 2.0, z)
				box("metal", 1.2, 3.4, 1.5, side * 11.0, 1.8, z + 4.2)
				box("hullLight", 0.5, 0.5, 6.4, side * 12.4, 4.5, z)
			for x in [6.4, 9.2]:
				for i in 9:
					box("hullMid", 0.55, 6.6, 0.55, side * float(x), 3.6, -4.0 + float(i) * 6.0)
			for i in 8:
				box("hullDark", 0.4, 7.2, 0.4, side * 9.2, 3.5, -2.0 + float(i) * 6.0,
						(0.62 if i % 2 == 1 else -0.62), 0.0, 0.0)
		for z in [0.0, 10.0, 20.0, 30.0, 40.0]:
			box("hullMid", 19.0, 0.45, 0.45, 0.0, 6.2, float(z))
		for side in [-1.0, 1.0]:
			for i in 2:
				cyl("metal", 0.42, 0.42, 32.0, 6, side * (7.6 + float(i) * 1.4), 5.3, 22.0, "z")
		# starboard cylinder bank
		with_matrix(_t_translation(10.2, 0.0, 0.0), func() -> void:
			for i in 3:
				cyl("metal", 1.15, 1.15, 13.0, 8, 0.0, 0.2 + float(i) * 2.1, 18.0, "z")
			box("hullDark", 0.6, 7.0, 0.6, 0.0, 2.2, 11.0)
			box("hullDark", 0.6, 7.0, 0.6, 0.0, 2.2, 25.0)
			box("hullDark", 2.8, 0.5, 14.0, 0.0, 5.9, 18.0)
			box("hullDark", 2.8, 0.5, 14.0, 0.0, -1.5, 18.0))
		# port cylinder bank
		with_matrix(_t_translation(-10.2, 0.0, 0.0), func() -> void:
			for i in 2:
				cyl("metal", 0.95, 0.95, 10.0, 8, 0.0, 0.8 + float(i) * 1.9, 30.0, "z")
			box("hullDark", 0.6, 5.0, 0.6, 0.0, 1.8, 25.0)
			box("hullDark", 0.6, 5.0, 0.6, 0.0, 1.8, 35.0)
			box("hullDark", 2.4, 0.5, 10.0, 0.0, 4.3, 30.0))

		# ================= 4. lower decks / keel / pods / ventral =================
		section = "hull"
		var mid_spec: Array = [[-8.0, 6.0], [-2.0, 10.0], [10.0, 12.0], [24.0, 11.0], [34.0, 8.0], [42.0, 5.0]]
		var ms: Array = []
		for s in mid_spec:
			var sv: Array = s
			ms.append({"a": float(sv[0]), "poly": [[-float(sv[1]), -2.7], [float(sv[1]), -2.7],
					[float(sv[1]), -1.7], [-float(sv[1]), -1.7]]})
		loft_z("deckLower", ms)
		for i in range(mid_spec.size() - 1):
			var z0 := float((mid_spec[i] as Array)[0])
			var z1 := float((mid_spec[i + 1] as Array)[0])
			var w := (float((mid_spec[i] as Array)[1]) + float((mid_spec[i + 1] as Array)[1])) / 2.0
			for side in [-1.0, 1.0]:
				box("deckEdge", 0.3, 0.45, z1 - z0 - 1.0, side * (w - 0.2), -1.85, (z0 + z1) / 2.0)
		var keel_spec: Array = [[-4.0, 3.0], [4.0, 6.0], [16.0, 8.0], [28.0, 7.0], [38.0, 5.0], [46.0, 2.5]]
		var ks: Array = []
		for s in keel_spec:
			var sv: Array = s
			ks.append({"a": float(sv[0]), "poly": _oct_poly(float(sv[1]), -8.3, -7.1, 0.3)})
		loft_z("hullDark", ks)
		box("metal", 2.6, 2.0, 46.0, 0.0, -9.0, 24.0)
		for i in 6:
			var z := float(i) * 8.0
			var big := i % 3 == 0
			for side in [-1.0, 1.0]:
				box("hullMid", 3.2, 2.6 if big else 1.9, 6.4 if big else 5.4, side * 5.0, -9.2, z)
				box("metal", 2.2, 1.8 if big else 1.4, 4.8 if big else 4.0, side * 5.0, -10.5, z)
				cyl("deckEdge", 0.28, 0.28, 1.0, 6, side * 5.0, -11.05, z, "y")
				if i < 5:
					box("hullDark", 0.3, 2.4, 4.2, side * 3.1, -9.4, z + 4.0)
		for side in [-1.0, 1.0]:
			for i in 6:
				var z := float(i) * 8.0
				box("hullMid", 0.5, 5.2, 0.5, side * 4.2, -4.8, z)
				box("hullMid", 0.5, 5.2, 0.5, side * 7.8, -4.8, z)
				box("hullDark", 0.36, 6.0, 0.36, side * 6.0, -4.8, z + 4.0, 0.7, 0.0, 0.0)
			for i in 3:
				cyl("metal", 0.7, 0.7, 9.0, 7, side * 8.8, -5.2, 4.0 + float(i) * 14.0, "z")
		# ventral machinery: fuel tanks, pipes, dangling sensors
		for side in [-1.0, 1.0]:
			cyl("metal", 1.3, 1.3, 14.0, 8, side * 6.2, -6.2, 24.0, "z")
			cyl("metal", 1.0, 1.0, 10.0, 8, side * 9.4, -4.0, 4.0, "z")
			for i in 4:
				box("hullDark", 0.35, 3.6 + float(i) * 0.5, 0.35, side * 10.4, -4.6, -4.0 + float(i) * 11.0,
						0.35, 0.0, 0.0)
				cyl("deckEdge", 0.16, 0.16, 1.2, 5, side * 10.4, -6.6 - float(i) * 0.25, -4.0 + float(i) * 11.0)
		for i in 5:
			box("hullDark", 0.5, 5.5, 0.5, (6.8 if i % 2 == 1 else -6.8), -4.4, float(i) * 10.0, 0.45, 0.0, 0.0)
		for side in [-1.0, 1.0]:
			box("hullDark", 0.4, 3.4, 5.2, side * 2.4, -9.2, 38.0)
			box("hullDark", 0.35, 2.6, 4.4, side * 2.0, -9.0, 0.0)
		box("hullDark", 0.7, 3.4, 11.0, 0.0, -9.3, 42.0)
		box("hullMid", 0.45, 1.3, 8.0, 0.0, -10.9, 43.0)

		# ================= 5. engine cluster（nacelles）=================
		section = "nacelles"
		for side in [-1.0, 1.0]:
			with_matrix(_t_translation(side * 7.4, 0.0, 0.0), func() -> void:
				loft_z("hullDark", [
					{"a": 28.0, "poly": _oct_poly(4.0, -3.2, 2.5)},
					{"a": 38.0, "poly": _oct_poly(4.6, -3.6, 2.8)},
					{"a": 46.0, "poly": _oct_poly(4.0, -3.0, 2.2)},
				])
				box("hullLight", 1.0, 0.5, 12.0, 3.4, 2.0, 37.0)
				box("metal", 0.8, 3.2, 9.0, 4.4, -0.6, 36.0))
		# 4 main engines + torus rings + exhaust lights
		for x in [-9.4, -5.4, 5.4, 9.4]:
			var y := -1.0
			cyl("metal", 1.9, 2.15, 4.2, 10, float(x), y, 47.0, "z")
			var ring := _torus_tris(2.05, 0.3, 6, 12)
			for t in ring:
				var tri3: Array = t
				tri3[0] += Vector3(float(x), y, 49.1)
				tri3[1] += Vector3(float(x), y, 49.1)
				tri3[2] += Vector3(float(x), y, 49.1)
			add("hullMid", ring)
			cyl("metal", 1.55, 1.55, 0.5, 10, float(x), y, 49.2, "z")
			light_box("warm", 0.34, float(x), y, 49.5)
		# 2 side engines + rings + lights
		for side in [-1.0, 1.0]:
			cyl("metal", 1.35, 1.55, 3.4, 9, side * 11.2, -5.0, 40.5, "z")
			var ring2 := _torus_tris(1.5, 0.24, 6, 10)
			for t in ring2:
				var tri3: Array = t
				tri3[0] += Vector3(side * 11.2, -5.0, 42.3)
				tri3[1] += Vector3(side * 11.2, -5.0, 42.3)
				tri3[2] += Vector3(side * 11.2, -5.0, 42.3)
			add("hullMid", ring2)
			light_box("warm", 0.26, side * 11.2, -5.0, 42.6)
		for side in [-1.0, 1.0]:
			box("hullMid", 0.9, 4.0, 8.0, side * 11.4, 1.0, 35.0)
			box("deckEdge", 0.4, 0.3, 8.0, side * 11.9, 2.9, 35.0)

		# ================= 6. X arms / claws / blades（wings）=================
		section = "wings"
		var upper_opts := {"chord": 0.85, "thick": 1.0, "fingers": 1.0, "deck": {"y": 3.15, "t": 0.7}}
		var lower_opts := {"chord": 1.05, "thick": 0.9, "fingers": 0.85, "deck": {"y": -2.2, "t": 0.55, "w": 0.85}}
		place_arm(-35.0, 8.5, upper_opts, false, 1.06, 0.0, 0.0)
		place_arm(-35.0, 8.5, upper_opts, true, 1.06, 0.0, 0.0)
		place_arm(10.0, -5.5, lower_opts, false, 1.18, 36.0, -70.0)
		place_arm(10.0, -5.5, lower_opts, true, 1.18, 36.0, -70.0)
		# lateral blades ×2 (mirrored)
		with_matrix(_t_translation(0.0, 0.3, 0.0), func() -> void:
			build_blade())
		var mirror_m := _t_scale(-1.0, 1.0, 1.0)
		mirror_m.origin = Vector3(0.0, 0.3, 0.0)
		with_matrix(mirror_m, func() -> void:
			build_blade())

		# ================= 7. greebles + running lights =================
		section = "greebles"
		for i in 18:
			var z := -4.0 + lcg() * 50.0
			var side := 1.0 if lcg() > 0.5 else -1.0
			var x := side * (4.0 + lcg() * 6.0)
			var y := -5.5 + lcg() * 3.2
			box("hullDark" if lcg() > 0.5 else "panel", 1.2 + lcg() * 2.2, 0.5 + lcg() * 1.2,
					1.4 + lcg() * 3.2, x, y, z)
			if lcg() > 0.7:
				cyl("metal", 0.25, 0.25, 2.2, 6, x, y - 0.9, z, "z")
		var light_zs := [0.0, 8.0, 16.0, 36.0, 42.0]
		for i in light_zs.size():
			var z := float(light_zs[i])
			var lx := 2.4 if i % 2 == 1 else -2.4
			box("metal", 1.4, 0.5, 0.8, lx, 8.9, z)
			if i % 2 == 1:
				light_box("cool", 0.22, lx, 9.1, z)
		light_box("cool", 0.25, -2.2, 13.4, -6.9)
		light_box("cool", 0.25, 2.2, 13.4, -6.9)
		light_box("warm", 0.2, 0.0, 10.2, -7.2)
		for i in 4:
			var a := float(i) / 4.0 * TAU + PI / 4.0
			light_box("cool", 0.22, cos(a) * 8.5, 8.98, ring_z + sin(a) * 8.5)
		for i in 4:
			light_box("warm", 0.22, (2.5 if i % 2 == 1 else -2.5), -8.0, 4.0 + float(i) * 14.0)

	# -----------------------------------------------------------------------
	# section 8：merge by material + clampPositions（NaN 归零 + ENVELOPE 钳制）

	# -----------------------------------------------------------------------

	func _clamp_vertex(v: Vector3) -> Vector3:
		var x := v.x
		var y := v.y
		var z := v.z
		if not is_finite(x) or not is_finite(y) or not is_finite(z):
			nan_verts += 1
			return Vector3(x if is_finite(x) else 0.0, y if is_finite(y) else 0.0, z if is_finite(z) else 0.0)
		var cx := clampf(x, float(ENVELOPE["minX"]), float(ENVELOPE["maxX"]))
		var cy := clampf(y, float(ENVELOPE["minY"]), float(ENVELOPE["maxY"]))
		var cz := clampf(z, float(ENVELOPE["minZ"]), float(ENVELOPE["maxZ"]))
		if cx != x or cy != y or cz != z:
			clamped_verts += 1
		return Vector3(cx, cy, cz)

	func merge_material(mat_key: String) -> Array:
		# 返回钳制后的三角形汤（flatten + clamp）
		var out: Array = []
		var list: Array = buckets.get(mat_key, [])
		for tris in list:
			for t in tris:
				var tri3: Array = t
				out.append([_clamp_vertex(tri3[0]), _clamp_vertex(tri3[1]), _clamp_vertex(tri3[2])])
		return out

	func total_tris() -> int:
		var n := 0
		for k in mat_tris:
			n += int(mat_tris[k])
		return n
# ---------------------------------------------------------------------------
# 公共 API：build_visual（缓存单例，上游 BANSHEE_VISUAL 语义）/
# build_banshee_obj（外层 YXZ 组 + 内层 rotation.y=π + 共享网格；with_markers →
# BAN_PARTS 36 命中球标记，原始偏移，未缩放系）/ inventory。
# ---------------------------------------------------------------------------
static var _visual_cache: Dictionary = {}

static func build_visual() -> Node3D:
	if not _visual_cache.is_empty():
		return _instantiate_visual(_visual_cache)
	var b := _Builder.new()
	b.build()
	# 按材质合并 → MeshInstance3D（build_bucket_mesh 逐面法线 = computeVertexNormals 等价）
	var meshes: Array = []
	var mat_keys: Array = b.buckets.keys()
	for k in mat_keys:
		var tris := b.merge_material(String(k))
		if tris.is_empty():
			continue
		var mesh := GeometryHelpers.build_bucket_mesh(tris)
		var mi := MeshInstance3D.new()
		mi.name = "BansheeMat_" + String(k)
		mi.mesh = mesh
		mi.material_override = _make_material(String(k))
		meshes.append({"mesh": mesh, "mat": mi.material_override, "name": String(k)})
	_visual_cache = {
		"meshes": meshes,
		"section_tris": b.section_tris.duplicate(),
		"mat_tris": b.mat_tris.duplicate(),
		"nan_verts": b.nan_verts,
		"clamped_verts": b.clamped_verts,
		"total_tris": b.total_tris(),
	}
	return _instantiate_visual(_visual_cache)

static func _instantiate_visual(cache: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "bansheeVisual"
	root.scale = Vector3(VIS_SCALE, VIS_SCALE, VIS_SCALE)      # 上游 model.scale.setScalar
	for entry in cache.get("meshes", []):
		var ed: Dictionary = entry
		var mi := MeshInstance3D.new()
		mi.name = ed.get("name", "")
		mi.mesh = ed.get("mesh")
		mi.material_override = ed.get("mat")
		root.add_child(mi)
	return root
## buildBansheeObj（5429-5439）：外层组（rotation order YXZ，由 update/sync 设位置/欧拉角）
## + 内层 rotation.y=π（机头 +Z 敌机 lookAt 约定）+ 视觉网格共享资源。
## with_markers：BAN_PARTS 36 命中球标记（外层未缩放系，位置=原始部位偏移）。

static func build_banshee_obj(with_markers: bool = false) -> Node3D:
	var visual := build_visual()
	var outer := Node3D.new()
	outer.name = "BansheeObj"
	outer.rotation_order = 4      # RotationOrder.YXZ（上游 rotation.order='YXZ'）
	var inner := Node3D.new()
	inner.name = "inner"
	inner.rotation = Vector3(0.0, PI, 0.0)
	# 上游 inner = visual.clone()——克隆携带 model.scale 154.39；此处显式复制缩放
	inner.scale = Vector3(VIS_SCALE, VIS_SCALE, VIS_SCALE)
	outer.add_child(inner)
	for c in visual.get_children():
		var cc := c as MeshInstance3D
		var dup := MeshInstance3D.new()
		dup.name = cc.name
		dup.mesh = cc.mesh
		dup.material_override = cc.material_override
		inner.add_child(dup)
	if with_markers:
		var parts := _ban_parts()
		for i in parts.size():
			var p: Dictionary = parts[i]
			var marker := MeshInstance3D.new()
			marker.name = "PartMarker_" + str(i)
			var sm := SphereMesh.new()
			sm.radius = float(p.get("r", 100.0))
			sm.height = float(p.get("r", 100.0)) * 2.0
			sm.radial_segments = 8
			sm.rings = 6
			marker.mesh = sm
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(0.4, 0.9, 1.0, 0.12)
			marker.material_override = mat
			marker.position = Vector3(float(p.get("ox", 0.0)), float(p.get("oy", 0.0)), float(p.get("oz", 0.0)))
			outer.add_child(marker)
	return outer
## BAN_PARTS（5441-5462）：8 引擎 + 6 要害 + 22 翼停点 = 36。
## 与已提交 banshee.gd build_parts() 同表（测试 1e-6 对齐验证）。

static func _ban_parts() -> Array:
	const BAN_ENGINES_T := [
		[-5400.0, 890.0, 3050.0], [5400.0, 890.0, 3050.0],
		[-8300.0, 960.0, 4210.0], [8300.0, 960.0, 4210.0],
		[-4950.0, -10.0, -2010.0], [4950.0, -10.0, -2010.0],
		[-7650.0, 40.0, -3450.0], [7650.0, 40.0, -3450.0],
	]
	const BAN_WING_T := {
		"upper": {"rootZ": 1400.0, "tipZ": 4600.0, "halfSpan": 9800.0},
		"lower": {"rootZ": -600.0, "tipZ": -4200.0, "halfSpan": 9000.0},
		"mid": {"rootZ": 3200.0, "tipZ": 5200.0, "halfSpan": 5200.0},
	}
	const WING_STOPS_T := [
		["upper", [2500.0, 6000.0, 9500.0, 12500.0], 700.0, 780.0, 980.0],
		["lower", [2500.0, 5500.0, 8500.0, 10200.0], 600.0, -80.0, 60.0],
		["mid", [2200.0, 5000.0, 7800.0], 550.0, 900.0, 1100.0],
	]
	var p: Array = []
	for e3 in BAN_ENGINES_T:
		var ev: Array = e3
		p.append({"ox": float(ev[0]), "oy": float(ev[1]), "oz": float(ev[2]), "r": 250.0, "cat": 2})
	p.append({"ox": 0.0, "oy": 700.0, "oz": 2600.0, "r": 520.0, "cat": 1})
	p.append({"ox": 0.0, "oy": 500.0, "oz": 4200.0, "r": 560.0, "cat": 1})
	# 注意：上游 index.html 6317 此部位 oy=500；已提交 banshee.gd（184b69b，gameplay
	# 权威）为 300——标记对齐仓库内权威（测试契约），差异上报 Main。
	p.append({"ox": 0.0, "oy": 300.0, "oz": -1200.0, "r": 540.0, "cat": 1})
	p.append({"ox": 0.0, "oy": 700.0, "oz": 3000.0, "r": 330.0, "cat": 3})
	p.append({"ox": 0.0, "oy": 300.0, "oz": 5000.0, "r": 620.0, "cat": 1})
	p.append({"ox": 0.0, "oy": 300.0, "oz": -5000.0, "r": 660.0, "cat": 1})
	for ws in WING_STOPS_T:
		var wsd: Array = ws
		var wg: Dictionary = BAN_WING_T[String(wsd[0])]
		var stops: Array = wsd[1]
		var wr := float(wsd[2])
		var y_root := float(wsd[3])
		var y_tip := float(wsd[4])
		for sx in stops:
			var sxv := float(sx)
			var t2 := sxv / float(wg["halfSpan"])
			var wy := (1.0 - t2) * y_root + t2 * y_tip
			var wz := (1.0 - t2) * float(wg["rootZ"]) + t2 * float(wg["tipZ"])
			p.append({"ox": sxv, "oy": wy, "oz": wz, "r": wr, "cat": 1})
			p.append({"ox": -sxv, "oy": wy, "oz": wz, "r": wr, "cat": 1})
	return p
## 清点（测试 (a)/(b) 用）：段三角计数/网格数/总三角/NaN/钳制计数/世界 bbox。

static func inventory() -> Dictionary:
	var visual := build_visual()
	var minp := Vector3(INF, INF, INF)
	var maxp := Vector3(-INF, -INF, -INF)
	var any := false
	for c in visual.get_children():
		var mi := c as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var am := mi.mesh as ArrayMesh
		if am == null:
			continue
		var arrs := am.surface_get_arrays(0)
		var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
		for v in verts:
			minp = minp.min(v)
			maxp = maxp.max(v)
			any = true
	var bbox_model := Vector3.ZERO
	var bbox_min := Vector3.ZERO
	var bbox_max := Vector3.ZERO
	if any:
		bbox_model = maxp - minp
		bbox_min = minp
		bbox_max = maxp
	return {
		"bbox_min": bbox_min,
		"bbox_max": bbox_max,
		"sections": _visual_cache.get("section_tris", {}),
		"mat_tris": _visual_cache.get("mat_tris", {}),
		"mesh_count": (_visual_cache.get("meshes", []) as Array).size(),
		"total_tris": int(_visual_cache.get("total_tris", 0)),
		"nan_verts": int(_visual_cache.get("nan_verts", 0)),
		"clamped_verts": int(_visual_cache.get("clamped_verts", 0)),
		"bbox_model": bbox_model,
		"bbox_world": bbox_model * VIS_SCALE,
		"node_count": 1 + (_visual_cache.get("meshes", []) as Array).size(),
	}
