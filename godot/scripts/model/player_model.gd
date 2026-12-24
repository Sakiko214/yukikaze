# player_model.gd — P2a-2：createYukikaze9（index.html 3144-3589，当前玩家机体模型）+
# buildPlayerObj（3590）的 1:1 GDScript 移植。独立脚本（main.gd 集成属后续单元）。
#
# 结构对应：JS 闭包 createYukikaze9() 的局部函数/变量 → _JetBuilder 内部类的方法/字段；
# part()/solid()/loft()/fin()/patch()/ribbon()/wingBadge()/bevelRing()/intake()/
# intakeShoulder()/rootBlend()/nozzle()/centerPod()/spine 逐段移植，数据表逐字转录。
#
# 材质：palette → StandardMaterial3D（albedo = hex_color()，即 convertSRGBToLinear 等价；
# roughness=1/metallic=0 近似 Lambert 纯漫反射）。块面感由逐面法线几何实现
# （build_bucket_mesh），无需 flatShading 属性——上游 r128 教训。
#
# 约定保留：机头 -Z / 机尾 +Z；MODEL_ZS=1.24 收尾施加到各部件组 scale.z；
# REAR_Z0/REAR_SQUASH 尾部压缩在 tri() 推点时对 z 生效（与 JS squashZ 同位置）。
# build_player_obj() = normalize_group(model, 5, 2.2, 6)（buildPlayerObj 契约；
# 调用方 initFxGeo2 随后 scale.setScalar(P_SCALE=6) 会覆盖该缩放——上游行为原样保留）。
extends RefCounted

const GeometryHelpers := preload("res://scripts/model/geometry_helpers.gd")

const P_SCALE := 6.0    # index.html var P_SCALE = 6（initFxGeo2/spawnJAM 等对模型统一 ×6）

static func build() -> Node3D:
	var b := _JetBuilder.new()
	return b.build()

static func build_player_obj() -> Node3D:
	var g := build()
	GeometryHelpers.normalize_group(g, 5.0, 2.2, 6.0)
	return g

# ---------------------------------------------------------------------------
# _Part：JS part(name) 桶构建器。tri/face/finish 逐段移植；桶存 [a,b,c] 三角形
# （JS 存展平 float 数组——等价，finish 时直接交给 build_bucket_mesh）。
# ---------------------------------------------------------------------------
class _Part:
	extends RefCounted

	const REAR_Z0 := -2.44
	const REAR_SQUASH := 0.72

	var _model: Node3D
	var _mats: Dictionary
	var _name: String
	var _meshes_out: Array
	var _buckets: Dictionary = {}

	static func squash_z(z: float) -> float:
		return REAR_Z0 + (z - REAR_Z0) * REAR_SQUASH if z > REAR_Z0 else z

	func _init(model: Node3D, mats: Dictionary, part_name: String, meshes_out: Array) -> void:
		_model = model
		_mats = mats
		_name = part_name
		_meshes_out = meshes_out

	# function tri(a,b,c,color,outward){ ... }（squashZ 在推点时对 z 生效；outward 翻转同 JS）
	func tri(a: Vector3, b: Vector3, c: Vector3, color: String, outward: Variant = null) -> void:
		var n := (b - a).cross(c - a)
		if n.length_squared() < 1e-14:
			return
		var b2 := b
		var c2 := c
		if outward != null and n.dot(outward) < 0.0:
			b2 = c
			c2 = b
		if not _buckets.has(color):
			_buckets[color] = []
		var data: Array = _buckets[color]
		# JS：for (const p of [a,b,c]) data.push(p.x,p.y,squashZ(p.z)) —— 尾部 Z 压缩在推点时生效
		data.append([
			Vector3(a.x, a.y, squash_z(a.z)),
			Vector3(b2.x, b2.y, squash_z(b2.z)),
			Vector3(c2.x, c2.y, squash_z(c2.z)),
		])

	# function face(list,color,outward){ for i=1..len-2: tri(list[0],list[i],list[i+1],...) }
	func face(list: Array, color: String, outward: Variant = null) -> void:
		for i in range(1, list.size() - 1):
			tri(list[0], list[i], list[i + 1], color, outward)

	# function finish(){ group named `name` → model；每色桶一个 MeshInstance3D }
	func finish() -> Node3D:
		var grp := Node3D.new()
		grp.name = _name
		_model.add_child(grp)
		for color in _buckets:
			var tris: Array = _buckets[color]
			if tris.is_empty():
				continue
			var mesh := GeometryHelpers.build_bucket_mesh(tris)
			var mi := MeshInstance3D.new()
			mi.name = _name + " / " + String(color)
			mi.mesh = mesh
			var mat: StandardMaterial3D = _mats[color]
			mesh.surface_set_material(0, mat)
			mi.set_meta("lambert", mat)          # JS mesh.userData.lambert 等价
			_meshes_out.append(mi)
			grp.add_child(mi)
		return grp

# ---------------------------------------------------------------------------
# _JetBuilder：createYukikaze9 主体。
# ---------------------------------------------------------------------------
class _JetBuilder:
	extends RefCounted

	const GH := preload("res://scripts/model/geometry_helpers.gd")

	const MODEL_ZS := 1.24
	const BODY_WIDTH := 2.0 / 3.0
	const ENGINE_INSET := 0.26
	const REAR_CANOPY_END := -2.44

	var model: Node3D
	var mats: Dictionary = {}
	var meshes: Array = []

	var PALETTE := {
		"gray": 0x77798b, "pale": 0x9094a4, "dusk": 0x5f6375, "nose": 0x333744,
		"belly": 0x474d59, "slate": 0x566273, "slateLight": 0x687485,
		"white": 0xd8dadd, "mint": 0xa1ccc4, "red": 0xa4454d, "yellow": 0xa98440,
		"frame": 0x3b4652, "glass": 0x344754, "glint": 0x8194a2,
		"dark": 0x343a46, "inner": 0x28313a, "metal": 0x535c69,
		"exhaust": 0x54232e, "exhaustDeep": 0x3d202a, "seam": 0x54586a, "blue": 0x4f7ea6,
		"podShell": 0xa9b5bc, "podCap": 0x8f9da7, "podRing": 0x616d7b,
		"podGlass": 0x314f64, "podBlue": 0x4d99ba, "podGlint": 0x9bc2d1,
	}

	# baseBody 26 站 [z, w, y, u, d]（逐字转录）
	var BASE_BODY: Array = [
		[-6.46, 0.006, 0.045, 0.006, 0.006], [-6.19, 0.055, 0.057, 0.040, 0.033],
		[-5.86, 0.112, 0.077, 0.078, 0.061], [-5.51, 0.175, 0.105, 0.118, 0.096],
		[-5.18, 0.239, 0.136, 0.154, 0.126], [-4.86, 0.289, 0.163, 0.195, 0.151],
		[-4.42, 0.350, 0.202, 0.238, 0.184], [-3.93, 0.406, 0.236, 0.281, 0.213],
		[-3.55, 0.458, 0.267, 0.300, 0.235], [-3.10, 0.511, 0.298, 0.330, 0.274],
		[-2.65, 0.582, 0.327, 0.367, 0.324], [-2.22, 0.649, 0.329, 0.377, 0.372],
		[-1.78, 0.749, 0.312, 0.373, 0.433], [-1.20, 0.864, 0.284, 0.353, 0.490],
		[-0.54, 1.003, 0.246, 0.330, 0.535], [0.43, 1.085, 0.199, 0.303, 0.568],
		[1.38, 1.065, 0.171, 0.301, 0.567], [2.18, 0.910, 0.139, 0.316, 0.543],
		[2.95, 0.620, 0.119, 0.313, 0.504], [3.55, 0.451, 0.107, 0.296, 0.450],
		[4.07, 0.353, 0.101, 0.270, 0.382], [4.52, 0.263, 0.098, 0.236, 0.303],
		[4.96, 0.199, 0.107, 0.197, 0.226], [5.35, 0.141, 0.121, 0.146, 0.159],
		[5.69, 0.079, 0.139, 0.084, 0.091], [5.94, 0.018, 0.155, 0.024, 0.023],
	]

	var body: Array = []          # baseBody 变换后 [z, w*BW, y+noseRise, u, d*0.86]
	var body_rings: Array = []    # 16 点椭圆环（下缘压扁后）

	func build() -> Node3D:
		model = Node3D.new()
		model.name = "yukikaze14"
		for pname in PALETTE:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = GH.hex_color(int(PALETTE[pname]))
			mat.roughness = 1.0
			mat.metallic = 0.0
			mats[pname] = mat
		_build_geometry()
		# for (let ci = 0; ci < model.children.length; ci++) model.children[ci].scale.z = MODEL_ZS;
		for ci in model.get_child_count():
			var child := model.get_child(ci)
			child.scale = Vector3(1.0, 1.0, MODEL_ZS)
		return model

	func part(part_name: String) -> _Part:
		return _Part.new(model, mats, part_name, meshes)

	func _pts(list: Array) -> Array:
		var out: Array = []
		for p in list:
			out.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
		return out

	func _mean(list: Array) -> Vector3:
		var s := Vector3.ZERO
		for p in list:
			s += p
		return s / float(list.size())

	func _wrap(i: int, n: int) -> int:
		return (i + 1) % n

	# THREE.MathUtils.lerp / clamp / smoothstep(x, min, max)
	func _lerp(a: float, b: float, t: float) -> float:
		return (1.0 - t) * a + t * b

	func _clamp(v: float, a: float, b: float) -> float:
		if v < a:
			return a
		if v > b:
			return b
		return v

	func _smoothstep3(x: float, mn: float, mx: float) -> float:
		var t := _clamp((x - mn) / (mx - mn), 0.0, 1.0)
		return t * t * (3.0 - 2.0 * t)

	# function ellipseRing(n,x,y,z,rx,up,down=up){ ... }
	func _ellipse_ring(n: int, x: float, y: float, z: float, rx: float, up: float, down: float = -1.0) -> Array:
		var d := down if down >= 0.0 or down != -1.0 else up
		if down == -1.0:
			d = up
		var out: Array = []
		for i in n:
			var a := TAU * float(i) / float(n)
			var s := sin(a)
			out.append(Vector3(x + rx * cos(a), y + s * (up if s >= 0.0 else d), z))
		return out

	# ---- solid / loft（wingPlan 分支用 geometry_helpers 的 ear clipping）----

	func solid(part_name: String, a: Array, b: Array, colors: Array, cap_direction: Variant, wing_plan := false) -> Node3D:
		var p := part(part_name)
		if wing_plan:
			var contour: Array = []
			for v in a:
				contour.append(Vector2(float(v.x), float(v.z)))
			var sign_f := -1.0 if GH.is_clock_wise(contour) else 1.0
			for t in GH.triangulate_shape(contour):
				var i: int = t[0]
				var j: int = t[1]
				var k: int = t[2]
				p.tri(a[i], a[j], a[k], colors[0], Vector3(0, 1, 0))
				p.tri(b[i], b[j], b[k], colors[1], Vector3(0, -1, 0))
			for i in a.size():
				var j2 := _wrap(i, a.size())
				var ai: Vector3 = a[i]
				var aj: Vector3 = a[j2]
				var edge := aj - ai
				p.face([ai, aj, b[j2], b[i]], colors[2], Vector3(sign_f * edge.z, 0.0, -sign_f * edge.x))
		else:
			var combined: Array = a.duplicate()
			combined.append_array(b)
			var center := _mean(combined)
			var cd0: Variant = cap_direction
			p.face(a, colors[0], cd0 if cd0 != null else _mean(a) - center)
			p.face(b, colors[1], (-cap_direction as Vector3) if cap_direction != null else _mean(b) - center)
			for i in a.size():
				var j3 := _wrap(i, a.size())
				var q := [a[i], a[j3], b[j3], b[i]]
				p.face(q, colors[2], _mean(q) - center)
		return p.finish()

	func loft(part_name: String, rings: Array, shade: Callable, front: Variant, rear: Variant) -> Node3D:
		var p := part(part_name)
		var n := (rings[0] as Array).size()
		for k in range(rings.size() - 1):
			var ra: Array = rings[k]
			var rb: Array = rings[k + 1]
			for i in n:
				var j := _wrap(i, n)
				p.face([ra[i], ra[j], rb[j], rb[i]], String(shade.call(k, i)), null)
		if front != null:
			p.face(rings[0], String(front), Vector3(0, 0, -1))
		if rear != null:
			p.face(rings[rings.size() - 1], String(rear), Vector3(0, 0, 1))
		return p.finish()

	# ---- 机体截面 ----

	func _nose_rise(z: float) -> float:
		var t := _clamp((-1.24 - z) / (4.95 - 1.24), 0.0, 1.0)
		return 0.14 * t * t * (3.0 - 2.0 * t)

	func _body_ring(station: Array) -> Array:
		var z := float(station[0])
		var w := float(station[1])
		var y := float(station[2])
		var u := float(station[3])
		var d := float(station[4])
		var ring := _ellipse_ring(16, 0.0, y, z, w, u, d)
		var flat := _smoothstep3(z, -4.6, -3.1)
		for i in range(9, 16):
			var p: Vector3 = ring[i]
			var ax: float = abs(p.x / w)
			var target_y := y - d if ax <= 0.72 else y - d * 0.62
			p.y = _lerp(p.y, target_y, flat)
			ring[i] = p
		return ring

	func _centerline_y(z: float, ring_index: int) -> float:
		var i := 0
		while i < body.size() - 2 and z > float(body[i + 1][0]):
			i += 1
		var a: Vector3 = body_rings[i][ring_index]
		var b2: Vector3 = body_rings[i + 1][ring_index]
		return _lerp(a.y, b2.y, _clamp((z - a.z) / (b2.z - a.z), 0.0, 1.0))

	func _body_top(z: float) -> float:
		return _centerline_y(z, 4)

	func _body_bottom(z: float) -> float:
		return _centerline_y(z, 12)

	func _canopy(canopy_name: String, sections: Array) -> void:
		var rings: Array = []
		for sec in sections:
			var z := float(sec[0])
			var w := float(sec[1])
			var seat := float(sec[2])
			var h := float(sec[3])
			rings.append(_ellipse_ring(12, 0.0, _body_top(z) + seat, z, w * BODY_WIDTH, h, 0.10))
		var last := rings.size() - 2
		loft(canopy_name, rings, func(k: int, i: int) -> String:
			if i >= 6 or i == 0 or i == 5 or k == 0 or k == last:
				return "frame"
			if i == 3 and (k == 2 or k == 3):
				return "glint"
			return "metal" if (i == 2 or i == 3) else "glass", "frame", "frame")

	# ---- fin / patch / ribbon / wingBadge ----

	func fin(fin_name: String, outline: Array, thickness: Array, colors: Array, side := 1) -> Node3D:
		var a: Array = []
		var b: Array = []
		for i in outline.size():
			var pt: Array = outline[i]
			var t := float(thickness[i])
			a.append(Vector3(float(side) * (float(pt[0]) - t), float(pt[1]), float(pt[2])))
			b.append(Vector3(float(side) * (float(pt[0]) + t), float(pt[1]), float(pt[2])))
		return solid(fin_name, a, b, colors, Vector3(float(-side), 0, 0))

	func patch(part_name: String, list: Array, color: String, n: Vector3) -> void:
		var p := part(part_name)
		p.face(_pts(list), color, n)
		p.finish()

	func ribbon(rib_name: String, path: Array, width: float, color: String, y_at: Callable, side: float) -> void:
		var p := part(rib_name)
		var ra: Array = []
		var rb: Array = []
		for i in path.size():
			var pt: Array = path[i]
			var x := float(pt[0])
			var z := float(pt[1])
			var prev: Array = path[max(0, i - 1)]
			var nxt: Array = path[min(path.size() - 1, i + 1)]
			var dx := float(nxt[0]) - float(prev[0])
			var dz := float(nxt[1]) - float(prev[1])
			var l := sqrt(dx * dx + dz * dz)
			if l == 0.0:
				l = 1.0
			var ox := -dz * width / (2.0 * l)
			var oz := dx * width / (2.0 * l)
			ra.append(Vector3(side * (x + ox), float(y_at.call(x + ox, z + oz)), z + oz))
			rb.append(Vector3(side * (x - ox), float(y_at.call(x - ox, z - oz)), z - oz))
		for i in range(1, ra.size()):
			p.face([ra[i - 1], rb[i - 1], rb[i], ra[i]], color, Vector3(0, 1, 0))
		p.finish()

	func wing_badge(side: float, x: float, z: float) -> void:
		var p := part("翼面圆徽")
		var radii := [0.173, 0.141, 0.102, 0.061, 0.0]
		var colors := ["seam", "white", "blue", "white"]
		for k in colors.size():
			for i in 12:
				var a := TAU * float(i) / 12.0
				var b2 := TAU * float(i + 1) / 12.0
				p.face([_badge_v(a, k, side, x, z, radii), _badge_v(b2, k, side, x, z, radii),
					_badge_v(b2, k + 1, side, x, z, radii), _badge_v(a, k + 1, side, x, z, radii)],
					colors[k], Vector3(0, 1, 0))
		p.finish()

	func _badge_v(a: float, k: int, side: float, x: float, z: float, radii: Array) -> Vector3:
		var xx := x + float(radii[k]) * cos(a)
		return Vector3(side * xx, _main_y(xx) + 0.012, z + float(radii[k]) * sin(a))

	# ---- 主翼布局常数与曲线 ----

	var fold_x := 3.16
	var fold_front_z := 2.53
	var fold_rear_z := 3.51
	var join_x := 1.43
	var sweep_slope := 0.0
	var join_z := 0.0
	var main_layout: Array = []
	var fold_layout: Array = []

	func _straight_le(x: float) -> float:
		return fold_front_z + (x - fold_x) * sweep_slope

	func _main_y(x: float) -> float:
		return 0.333 - 0.039 * (x - 0.55)

	func _fold_y(x: float) -> float:
		return _main_y(fold_x) - tan(35.0 * PI / 180.0) * (x - fold_x)

	func _fold_leading(x: float) -> float:
		return _lerp(fold_front_z, 2.78, (x - fold_x) / (4.04 - fold_x))

	func _fold_trailing(x: float) -> float:
		return _lerp(fold_rear_z, 3.23, (x - fold_x) / (3.83 - fold_x))

	# THREE.CubicBezierCurve.getPoints(16)：17 点，t = i/16，三次 Bézier 基
	func _bezier_points(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, divisions: int) -> Array:
		var out: Array = []
		for i in divisions + 1:
			var t := float(i) / float(divisions)
			var mt := 1.0 - t
			var pt := p0 * (mt * mt * mt) + p1 * (3.0 * mt * mt * t) + p2 * (3.0 * mt * t * t) + p3 * (t * t * t)
			out.append(pt)
		return out

	# ---- 进气道 / 肩翼 / 根blend / 喷口 ----

	var bevel: Array = [
		[1.0, 0.52], [0.70, 1.0], [-0.70, 1.0], [-1.0, 0.52],
		[-0.86, -0.52], [-0.57, -1.0], [0.57, -1.0], [0.86, -0.52],
	]
	var original_engine_x := 1.22
	var engine_x := 0.0
	var engine_y := -0.092
	var nacelle_w := 0.75
	var nacelle_h := 0.72

	func _bevel_ring(x: float, y: float, z: float, w: float, h: float, side: float, rake := 0.0, skew := 0.0) -> Array:
		var out: Array = []
		for uv in bevel:
			var u := float(uv[0])
			var v := float(uv[1])
			out.append(Vector3(x + w * u, y + h * v, z - rake * v + side * skew * u))
		return out

	func _intake_ring(side: float, spec: Array) -> Array:
		var x := float(spec[0])
		var z := float(spec[1])
		var y := float(spec[2])
		var w := float(spec[3])
		var h := float(spec[4])
		var r := float(spec[5])
		var q := float(spec[6])
		return _bevel_ring(side * (x - ENGINE_INSET), y, z, w, h, side, r, q)

	func _intake(side: float) -> void:
		var specs: Array = [
			[1.079, -0.79, -0.091, 0.49 * 0.77 * 0.96, 0.368 * 0.74 * 0.94, 0.13, 0.050],
			[1.096, -0.58, -0.106, 0.399, 0.284, 0.077, 0.033],
			[1.135, 0.20, -0.139, 0.431, 0.326, 0.025, 0.015],
			[1.186, 1.38, -0.149, 0.635 * nacelle_w, 0.525 * nacelle_h, 0.0, 0.0],
			[original_engine_x, 2.62, -0.127, 0.615 * nacelle_w, 0.480 * nacelle_h, 0.0, 0.0],
			[original_engine_x, 3.70, -0.106, 0.554 * nacelle_w, 0.429 * nacelle_h, 0.0, 0.0],
			[original_engine_x, 4.49, -0.096, 0.490 * nacelle_w, 0.378 * nacelle_h, 0.0, 0.0],
			[original_engine_x, 4.96, engine_y, 0.443 * nacelle_w, 0.342 * nacelle_h, 0.0, 0.0],
			[original_engine_x, 5.10, engine_y, 0.411 * nacelle_w, 0.324 * nacelle_h, 0.0, 0.0],
		]
		var outer: Array = []
		for spec in specs:
			outer.append(_intake_ring(side, spec))
		loft("内收斜切进气道与推进舱", outer, func(k: int, i: int) -> String:
			if i <= 2:
				return "gray"
			return "slateLight" if (i >= 4 and i <= 6) else "dusk", null, "dusk")
		var tunnel: Array = [
			outer[0],
			_intake_ring(side, [1.079, -0.755, -0.091, 0.402 * 0.77 * 0.96, 0.281 * 0.74 * 0.94, 0.13, 0.050]),
			_intake_ring(side, [1.096, -0.493, -0.102, 0.264, 0.165, 0.075, 0.032]),
			_intake_ring(side, [1.116, -0.025, -0.122, 0.227, 0.135, 0.0, 0.0]),
		]
		var p := part("斜切薄唇与暗色进气凹腔")
		for k in range(tunnel.size() - 1):
			for i in 8:
				var j := _wrap(i, 8)
				var color := "dusk" if k == 0 else ("dark" if k == 1 else "inner")
				p.face([tunnel[k][j], tunnel[k][i], tunnel[k + 1][i], tunnel[k + 1][j]], color)
		p.face(tunnel[3], "inner", Vector3(0, 0, -1))
		p.finish()

	func _intake_shoulder(side: float) -> void:
		var sections: Array = [
			[-2.27, 0.245, 0.407, 0.472, 0.363, 0.026, 0.038],
			[-2.08, 0.264, 0.468, 0.465, 0.351, 0.031, 0.047],
			[-1.87, 0.285, 0.551, 0.453, 0.331, 0.037, 0.055],
			[-1.64, 0.309, 0.663, 0.427, 0.300, 0.047, 0.067],
			[-1.40, 0.331, 0.791, 0.396, 0.267, 0.053, 0.078],
			[-1.16, 0.354, 0.932, 0.371, 0.237, 0.054, 0.076],
			[-0.94, 0.376, 1.063, 0.349, 0.207, 0.061, 0.067],
			[-0.76, 0.391, 1.161, 0.332, 0.189, 0.070, 0.071],
			[-0.45, 0.414, 1.246, 0.316, 0.206, 0.074, 0.089],
			[-0.05, 0.433, 1.327, 0.295, 0.227, 0.066, 0.097],
			[0.40, 0.459, 1.435, 0.277, 0.242, 0.037, 0.081],
			[0.88, 0.501, 1.507, 0.250, 0.236, 0.013, 0.064],
			[1.12, 0.545, 1.44, 0.218, 0.214, 0.005, 0.041],
		]
		var p := part("左进气口前缘延伸" if side < 0.0 else "右进气口前缘延伸")
		var upper: Array = []
		var lower: Array = []
		for sec in sections:
			var z := float(sec[0])
			var inside := float(sec[1])
			var outside := float(sec[2])
			var yi := float(sec[3])
			var yo := float(sec[4])
			var crown := float(sec[5])
			var t := float(sec[6])
			var ring := [
				Vector3(side * inside, yi, z),
				Vector3(side * _lerp(inside, outside, 0.55), _lerp(yi, yo, 0.55) + crown, z),
				Vector3(side * outside, yo, z),
			]
			upper.append(ring)
			var low_ring: Array = []
			for i in ring.size():
				var v: Vector3 = ring[i]
				low_ring.append(Vector3(v.x, v.y - t * (0.44 if i == 2 else 1.0), v.z))
			lower.append(low_ring)
		for k in range(upper.size() - 1):
			var a: Array = upper[k]
			var b2: Array = upper[k + 1]
			var c: Array = lower[k]
			var d: Array = lower[k + 1]
			for i in 2:
				p.face([a[i], a[i + 1], b2[i + 1], b2[i]], "gray", Vector3(0, 1, 0))
				p.face([c[i], c[i + 1], d[i + 1], d[i]], "slateLight", Vector3(0, -1, 0))
			p.face([a[0], b2[0], d[0], c[0]], "dusk", Vector3(-side, 0, 0))
			p.face([a[2], b2[2], d[2], c[2]], "gray", Vector3(side, 0, 0))
		for k in [0, upper.size() - 1]:
			for i in 2:
				p.face([upper[k][i], upper[k][i + 1], lower[k][i + 1], lower[k][i]],
					"dusk", Vector3(0, 0, -1.0 if k == 0 else 1.0))
		var grp := p.finish()
		grp.set_meta("intakeShoulder", true)

	func _root_blend(side: float) -> void:
		var sections: Array = [
			[-1.45, 0.482, 0.175, 0.108, 0.072, 0.075], [-0.80, 0.640, 0.150, 0.312, 0.130, 0.184],
			[0.10, 0.737, 0.100, 0.453, 0.170, 0.218], [1.05, 0.820, 0.057, 0.487, 0.181, 0.248],
			[2.00, 0.808, 0.018, 0.434, 0.182, 0.216], [2.76, 0.813, -0.006, 0.378, 0.170, 0.162],
			[3.42, 0.924, -0.020, 0.269, 0.143, 0.116], [3.90, 1.068, -0.043, 0.166, 0.097, 0.064],
			[4.24, 1.175, -0.068, 0.073, 0.062, 0.042],
		]
		var rings: Array = []
		for sec in sections:
			var z := float(sec[0])
			var x := float(sec[1])
			var y := float(sec[2])
			var w := float(sec[3])
			var u := float(sec[4])
			var d := float(sec[5])
			var blend := _smoothstep3(z, -1.45, 1.05)
			var xa := _lerp((x - w) * BODY_WIDTH, x - w - ENGINE_INSET, blend)
			var xb := _lerp((x + w) * BODY_WIDTH, x + w - ENGINE_INSET, blend)
			rings.append(_ellipse_ring(12, side * (xa + xb) / 2.0, y, z, (xb - xa) / 2.0, u, d))
		loft("机身至短舱浅截面过渡", rings, func(k: int, i: int) -> String:
			return "gray" if i < 6 else "belly", "gray", "dusk")

	func _nozzle(side: float) -> void:
		var n := 12
		var rings: Array = []
		var zwh := [
			[4.993, 0.469, 0.365], [5.058, 0.467, 0.365], [5.158, 0.449, 0.352],
			[5.396, 0.408, 0.325], [5.773, 0.348, 0.276], [5.749, 0.278, 0.213], [5.397, 0.243, 0.181],
		]
		for row in zwh:
			rings.append(_ellipse_ring(n, side * engine_x, engine_y, float(row[0]), float(row[1]) * nacelle_w, float(row[2]) * nacelle_h, -1.0))
		for i in n:
			var step := -0.037 if i % 2 == 1 else 0.065
			var r4: Vector3 = rings[4][i]
			r4.z += step
			rings[4][i] = r4
			var r5: Vector3 = rings[5][i]
			r5.z += step
			rings[5][i] = r5
		loft("轴向尾喷口与细暗金环", rings, func(k: int, i: int) -> String:
			if k == 0:
				return "yellow"
			if k == 4:
				return "dark"
			if k == 5:
				return "exhaustDeep" if i % 2 == 1 else "exhaust"
			return "dark" if i % 2 == 1 else "metal", null, "exhaustDeep")

	func _wing(wing_name: String, layout: Array, y_at: Callable, side: float, top_color: String, bottom_color: String) -> void:
		var a: Array = []
		var b: Array = []
		for row in layout:
			var x := float(row[0])
			var z := float(row[1])
			var t := float(row[2])
			a.append(Vector3(side * x, float(y_at.call(x, z)), z))
			b.append(Vector3(side * x, float(y_at.call(x, z)) - t, z))
		solid(wing_name, a, b, [top_color, bottom_color, "dusk"], Vector3(0, 1, 0), true)

	# ---- 中线光电吊舱 ----

	func _center_pod() -> void:
		var pod_y := -0.668
		var pod_front := -0.115
		var pod: Array = [
			[pod_front, 0.162, 0.176], [-0.088, 0.190, 0.204], [-0.025, 0.213, 0.224],
			[0.105, 0.229, 0.236], [0.126, 0.230, 0.236], [0.148, 0.230, 0.236], [0.420, 0.231, 0.233],
			[1.690, 0.224, 0.226], [1.925, 0.210, 0.212], [2.135, 0.166, 0.171], [2.265, 0.102, 0.110], [2.320, 0.025, 0.032],
		]
		var shell_rings: Array = []
		for row in pod:
			shell_rings.append(_ellipse_ring(20, 0.0, pod_y, float(row[0]), float(row[1]), float(row[2]), -1.0))
		var shell := loft("中线光电吊舱外壳", shell_rings, func(k: int, i: int) -> String:
			if k == 4:
				return "podRing"
			return "podCap" if (k < 3 or k > 8) else "podShell", "podCap", "podCap")
		shell.set_meta("centerPod", true)

		for optic_spec in [
			["吊舱上方蓝色小窗", 0.091, 0.091, 0.047, 0.58, "podBlue"],
			["吊舱下方深色主窗", -0.062, 0.105, 0.086, 0.86, "podGlass"],
		]:
			var o_name := String(optic_spec[0])
			var dy := float(optic_spec[1])
			var w := float(optic_spec[2])
			var h := float(optic_spec[3])
			var exponent := float(optic_spec[4])
			var tint := String(optic_spec[5])
			var p := part(o_name)
			var cnt := 16
			var normal := Vector3(0, 0, -1)
			var y := pod_y + dy
			var make_ring := func(scale: float, z: float) -> Array:
				var out: Array = []
				for i in cnt:
					var a := TAU * float(i) / float(cnt)
					var c := cos(a)
					var s := sin(a)
					out.append(Vector3(w * scale * signf(c) * pow(abs(c), exponent),
						y + h * scale * signf(s) * pow(abs(s), exponent), z))
				return out
			var outer: Array = make_ring.call(1.0, pod_front - 0.002)
			var rim: Array = make_ring.call(0.87, pod_front - 0.021)
			var lens: Array = make_ring.call(0.72, pod_front - 0.013)
			for i in cnt:
				var j := _wrap(i, cnt)
				p.face([outer[i], outer[j], rim[j], rim[i]], "podRing", normal)
				p.face([rim[i], rim[j], lens[j], lens[i]], "dark", normal)
			p.face(lens, tint, normal)
			var z := pod_front - 0.014
			p.face(_pts([
				[-w * 0.46, y + h * 0.25, z], [-w * 0.27, y + h * 0.51, z],
				[w * 0.34, y + h * 0.51, z], [w * 0.47, y + h * 0.25, z],
			]), "podGlint", normal)
			p.finish()

		var mount_top: Array = []
		for z0 in [0.43, 0.72, 1.04, 1.38, 1.71]:
			mount_top.append([0.0, _body_bottom(float(z0)) + 0.054, float(z0)])
		mount_top.append([0.0, pod_y + 0.171, 1.57])
		mount_top.append([0.0, pod_y + 0.175, 0.58])
		fin("吊舱短挂架", mount_top, [0.048, 0.064, 0.068, 0.062, 0.047, 0.054, 0.054], ["dusk", "slate", "podRing"])

		var badge := part("吊舱侧面红色识别标记")
		var on_shell := func(z: float, a: float) -> Vector3:
			var t := _clamp((z - 0.420) / (1.690 - 0.420), 0.0, 1.0)
			return Vector3(_lerp(0.231, 0.224, t) * cos(a) + 0.003, pod_y + _lerp(0.233, 0.226, t) * sin(a), z)
		badge.face([
			on_shell.call(1.41, 0.11), on_shell.call(1.52, 0.11),
			on_shell.call(1.52, 0.44), on_shell.call(1.41, 0.44),
		], "red", Vector3(1, 0, 0))
		badge.finish()

	# ---- 主体构建顺序（与 JS 语句顺序一致）----

	func _build_geometry() -> void:
		engine_x = original_engine_x - ENGINE_INSET

		# body 变换 + 截面环 + 机身放样
		for station in BASE_BODY:
			body.append([
				float(station[0]),
				float(station[1]) * BODY_WIDTH,
				float(station[2]) + _nose_rise(float(station[0])),
				float(station[3]),
				float(station[4]) * 0.86,
			])
		for st in body:
			body_rings.append(_body_ring(st))
		loft("收窄中央机身与纺锤尾梁", body_rings, func(k: int, i: int) -> String:
			if k < 4:
				return "nose"
			if i >= 8:
				return "slateLight" if (i == 8 or i == 15) else "belly"
			return "pale" if (i == 3 or i == 4) else "gray", "nose", "gray")

		# 双座舱盖
		_canopy("低矮前座舱", [
			[-5.24, 0.035, -0.025, 0.017], [-5.02, 0.140, -0.035, 0.082], [-4.73, 0.225, -0.038, 0.143],
			[-4.41, 0.252, -0.041, 0.154], [-4.07, 0.215, -0.035, 0.104], [-3.88, 0.081, -0.027, 0.025],
		])
		_canopy("低矮后座舱", [
			[-3.83, 0.059, -0.025, 0.022], [-3.63, 0.176, -0.034, 0.094], [-3.35, 0.266, -0.037, 0.148],
			[-3.02, 0.288, -0.037, 0.160], [-2.72, 0.229, -0.033, 0.104], [-2.44, 0.083, -0.027, 0.023],
		])

		# 腹鳍群
		var rear_fin: Array = [[0, -0.36, 1.35], [0, -1.30, 2.02], [0, -3.04, 3.22],
			[0, -3.37, 3.61], [0, -3.10, 3.82], [0, -0.34, 3.31]]
		var rear_fin_scaled: Array = []
		var rear_fin_t := [0.18, 0.16, 0.055, 0.022, 0.038, 0.12]
		for i in rear_fin.size():
			var pt: Array = rear_fin[i]
			rear_fin_scaled.append([float(pt[0]) * 0.25, -0.247 + (float(pt[1]) + 0.36) * 0.25, 2.87 + (float(pt[2]) - 1.35) * 0.25])
		var rear_fin_t2: Array = []
		for t in rear_fin_t:
			rear_fin_t2.append(float(t) * 0.25)
		fin("后腹鳍 · 1/4", rear_fin_scaled, rear_fin_t2, ["dusk", "gray", "dark"])

		var front_root: Array = []
		for z0 in [-2.83, -2.65, -2.46, -2.27, -2.14]:
			front_root.append([0.0, _body_bottom(float(z0)) + 0.07, float(z0)])
		var seam_front := [0.0, _body_bottom(-2.55) - 0.58 * 0.62, -2.55]
		var seam_rear := [0.0, _body_bottom(-2.34) - 0.60 * 0.62, -2.34]
		var belly_fin_outline: Array = []
		belly_fin_outline.append_array(front_root)
		belly_fin_outline.append(seam_rear)
		belly_fin_outline.append(seam_front)
		fin("嵌入机腹的前腹鳍", belly_fin_outline, [0.055, 0.061, 0.062, 0.057, 0.049, 0.026, 0.032], ["slate", "slateLight", "dusk"])
		fin("前腹鳍红尖", [seam_front, seam_rear,
			[0.0, _body_bottom(-2.43) - 0.76 * 0.62, -2.43],
			[0.0, _body_bottom(-2.465) - 0.78 * 0.62, -2.465]],
			[0.032, 0.026, 0.016, 0.013], ["red", "red", "red"])

		var center_fin := fin("居中单小垂尾", [
			[0, 0.344, 2.94], [0, 0.873, 3.78], [0, 0.919, 3.98], [0, 0.836, 4.25], [0, 0.270, 4.49],
		], [0.058, 0.031, 0.023, 0.028, 0.048], ["dusk", "dusk", "metal"])
		center_fin.set_meta("smallTail", true)

		# 中线光电吊舱
		_center_pod()

		# 主翼布局
		sweep_slope = tan(PI / 3.0) / MODEL_ZS
		join_z = _straight_le(join_x)
		var root_curve := _bezier_points(
			Vector2(0.48 * BODY_WIDTH, -1.68), Vector2(0.34, -1.06),
			Vector2(join_x - 0.36, join_z - 0.36 * sweep_slope), Vector2(join_x, join_z), 16)
		main_layout = []
		for i in root_curve.size():
			var p: Vector2 = root_curve[i]
			main_layout.append([p.x, p.y, _lerp(0.222, 0.194, float(i) / 16.0)])
		main_layout.append([fold_x, fold_front_z, 0.151])
		main_layout.append([fold_x, fold_rear_z, 0.116])
		main_layout.append([2.15, 4.02, 0.138])
		main_layout.append([0.72 - ENGINE_INSET, 3.83, 0.203])
		fold_layout = [
			[fold_x, fold_front_z, 0.151], [4.04, 2.78, 0.061], [3.83, 3.23, 0.065], [fold_x, fold_rear_z, 0.116],
		]

		# 鸭翼
		var canard_shift := REAR_CANOPY_END - (-3.38)
		var canard_layout: Array = []
		for row in [
			[0.27 * BODY_WIDTH, -3.38, 0.096], [0.60, -3.23, 0.076], [1.49, -2.79, 0.031],
			[1.43, -2.64, 0.040], [0.27 * BODY_WIDTH, -2.39, 0.096],
		]:
			canard_layout.append([float(row[0]), float(row[1]) + canard_shift, float(row[2])])
		var canard_y_at := func(x: float, z: float) -> float:
			return 0.514 + 0.104 * (x - 0.27) + 0.037 * (z - canard_shift + 3.10)

		# 左右侧装配（JS for (const s of [-1,1]) 顺序）
		for s in [-1.0, 1.0]:
			_intake(s)
			_intake_shoulder(s)
			_root_blend(s)
			_wing("60° 后掠主翼与弧形翼根", main_layout, func(x: float, z: float) -> float: return _main_y(x), s, "gray", "belly")
			_wing("三角下折翼尖", fold_layout, func(x: float, z: float) -> float: return _fold_y(x), s, "gray", "belly")
			_wing("左后移鸭翼" if s < 0.0 else "右后移鸭翼", canard_layout, canard_y_at, s, "dusk", "belly")

			var edge_path: Array = []
			for x0 in [1.49, 2.02, 2.52, 3.09]:
				edge_path.append([float(x0), _straight_le(float(x0)) + 0.079])
			ribbon("主翼浅色前缘", edge_path, 0.060, "white", func(x: float, z: float) -> float: return _main_y(x) + 0.009, s)
			var fold_edge_path: Array = []
			for x0 in [3.22, 3.48, 3.69]:
				fold_edge_path.append([float(x0), _fold_leading(float(x0)) + 0.060])
			ribbon("折翼浅色前缘", fold_edge_path, 0.058, "white", func(x: float, z: float) -> float: return _fold_y(x) + 0.009, s)
			var tip := [
				[s * 3.71, _fold_y(3.71) + 0.008, _fold_leading(3.71)],
				[s * 4.04, _fold_y(4.04) + 0.008, 2.78],
				[s * 3.83, _fold_y(3.83) + 0.008, 3.23],
				[s * 3.71, _fold_y(3.71) + 0.008, _fold_trailing(3.71)],
			]
			patch("外翼浅灰尖", tip, "white", Vector3(0, 1, 0))
			ribbon("翼面警示框", [[2.13, 1.69], [2.62, 2.00], [2.95, 2.50], [2.95, 3.08], [2.40, 3.33]],
				0.027, "red", func(x: float, z: float) -> float: return _main_y(x) + 0.009, s)
			ribbon("翼面分缝", [[1.20, 0.82], [1.72, 1.15], [2.17, 1.54]],
				0.024, "seam", func(x: float, z: float) -> float: return _main_y(x) + 0.008, s)
			ribbon("翼面后段分缝", [[1.39, 2.97], [1.97, 3.05], [2.34, 3.48], [3.04, 3.34]],
				0.025, "seam", func(x: float, z: float) -> float: return _main_y(x) + 0.008, s)
			ribbon("翼根小标灯", [[1.45, 1.08], [1.51, 1.19]], 0.036, "mint",
				func(x: float, z: float) -> float: return _main_y(x) + 0.010, s)
			wing_badge(s, 2.63, 2.64)

			fin("外倾主尾翼", [
				[1.37 - ENGINE_INSET, 0.135, 2.46], [2.45, 1.54, 4.32], [2.64, 1.64, 5.06],
				[1.32 - ENGINE_INSET, 0.105, 4.85],
			], [0.119, 0.059, 0.039, 0.101], ["dusk", "gray", "dusk"], int(s))
			fin("主尾翼白尖", [
				[2.45, 1.54, 4.32], [2.53, 1.86, 4.67], [2.69, 1.70, 5.13], [2.64, 1.64, 5.06],
			], [0.059, 0.026, 0.024, 0.039], ["white", "white", "pale"], int(s))
			fin("进气口旁短腹鳍", [
				[0.84 - ENGINE_INSET, -0.265, -0.72], [0.96 - ENGINE_INSET, -0.85, -0.16],
				[1.033 - ENGINE_INSET, -0.805, 0.50], [0.98 - ENGINE_INSET, -0.276, 0.39],
			], [0.063, 0.027, 0.027, 0.056], ["slate", "slateLight", "dusk"], int(s))
			_nozzle(s)

		# 尾梁背脊青绿线
		var spine := part("尾梁背脊青绿线")
		for i in range(12, body.size() - 1):
			for s in [-1.0, 1.0]:
				spine.face([
					_spine_point(i, 0.0), _spine_point(i, s),
					_spine_point(i + 1, s), _spine_point(i + 1, 0.0),
				], "mint", Vector3(0, 1, 0))
		spine.finish()

	func _spine_point(i: int, s: float) -> Vector3:
		var top: Vector3 = body_rings[i][4]
		var shoulder: Vector3 = body_rings[i][3 if s > 0.0 else 5]
		var x: float = min(0.018 * BODY_WIDTH, float(body[i][1]) * 0.15)
		var t: float = 0.0 if s == 0.0 else x / abs(shoulder.x)
		var p := top.lerp(shoulder, t)
		p.y += 0.006
		return p
