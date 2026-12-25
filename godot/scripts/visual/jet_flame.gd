# jet_flame.gd — 喷焰模块移植（index.html 当前锚点：attachJetFlame 7339-7380 / updateJetFlame
# 7382-7436 / JET_NOZZLES 7438-7440 / 纹理 initJetFlameTextures 7257-7326 / 几何 initJetFlameGeo
# 7327-7334 / jetMat 7335-7338 / perfLevel 11688,12169）。
# 律逐字：thr 平滑 min(1,dt·8)；B15-5 每帧一次实体世界矩阵、喷口世界位置由矩阵链派生
# （本移植：root.global_transform · grp.position——对位置与上游 multiplyMatrices+setFromMatrixPosition
# 等价）；B16-2 perfLevel>=1 跳过外羽流+马赫环（含世界位置链与马赫脉冲），可见性仅在状态变化时切换；
# 抖动 fl = 0.94+0.04·sin(t·47+phase)+0.03·sin(t·89+phase·1.7)；内芯 cl/cw 与透明度；
# 外羽流 odim = clamp((cd−26)/46, 0.62, 1) 调透明度；马赫环 mo = th²·(0.55+0.30·sin(t·31+phase))
# 位置/缩放脉冲；辉光尺寸/透明度/颜色 lerp(glowDim→glowAB, th)。
# 偏差记录：① 纹理为程序化渐变 ImageTexture（canvas 丝纹/噪声省略，渐变与横向羽化保留）；
# ② phase 默认 0（上游 Math.random()·9）——确定性可测；集成侧可注入；③ Sprite→Sprite3D、
# MeshBasicMaterial→StandardMaterial3D unshaded+BLEND_MODE_ADD（Godot 4 加性混合等价）。
class_name JetFlame
extends RefCounted

const GeometryHelpers := preload("res://scripts/model/geometry_helpers.gd")

const NOZZLES_YUKI: Array = [
	{"x": 0.96, "y": -0.092, "z": 4.30},
	{"x": -0.96, "y": -0.092, "z": 4.30},
]
const CORE_COL := {"faf": 0xc8f2ff, "jam": 0xffb7e8}
const PLUME_COL := {"faf": 0xff9a50, "jam": 0xd23c6e}
const GLOW_COL := {"faf": 0xffb060, "jam": 0xff8a70}
const GLOW_DIM := {"faf": 0xc05818, "jam": 0xb04028}
const GLOW_AB := {"faf": 0xffe8b0, "jam": 0xffd2a0}
const MACH_COL := 0xbef2ff
const THRESHOLD := 8.0

static func flicker(t: float, phase: float) -> float:
	return 0.94 + 0.04 * sin(t * 47.0 + phase) + 0.03 * sin(t * 89.0 + phase * 1.7)

static func odim_for(cd: float) -> float:
	return clampf((cd - 26.0) / 46.0, 0.62, 1.0)

static func detail_hidden(perf_level: int) -> bool:
	return perf_level >= 1

# ---- 程序化纹理（渐变+横向羽化；丝纹/噪声省略）----
# 上游 canvas 渐变 stop 表（7257-7326 逐字；[pos, r, g, b, a] 0..1）
const STOP_OUTER: Array = [
	[0.00, 1.0, 0.965, 0.839, 0.95], [0.08, 0.784, 0.957, 1.0, 0.88],
	[0.28, 1.0, 0.729, 0.376, 0.60], [0.55, 0.878, 0.376, 0.251, 0.34],
	[0.80, 0.620, 0.212, 0.439, 0.14], [1.00, 0.471, 0.157, 0.392, 0.0],
]
const STOP_MASK_H: Array = [
	[0.00, 0.0], [0.22, 0.45], [0.50, 1.0], [0.78, 0.45], [1.00, 0.0],
]
const STOP_CORE: Array = [
	[0.00, 1.0, 1.0, 1.0, 1.0], [0.25, 0.824, 0.965, 1.0, 0.85],
	[0.60, 0.549, 0.863, 0.961, 0.35], [1.00, 0.353, 0.706, 0.902, 0.0],
]
const STOP_DIAMOND: Array = [
	[0.00, 0.941, 1.0, 1.0, 1.0], [0.45, 0.667, 0.933, 0.973, 0.55],
	[1.00, 0.431, 0.784, 0.922, 0.0],
]
const STOP_GLOW: Array = [
	[0.00, 1.0, 0.925, 0.745, 1.0], [0.35, 1.0, 0.588, 0.275, 0.55],
	[1.00, 0.706, 0.235, 0.118, 0.0],
]

static func _grad(stops: Array, t: float) -> Color:
	var tt := clampf(t, stops[0][0], stops[stops.size() - 1][0])
	for i in range(stops.size() - 1):
		var s0: Array = stops[i]
		var s1: Array = stops[i + 1]
		if tt <= float(s1[0]):
			var f := 0.0
			if float(s1[0]) > float(s0[0]):
				f = (tt - float(s0[0])) / (float(s1[0]) - float(s0[0]))
			return Color(
			 lerpf(float(s0[1]), float(s1[1]), f), lerpf(float(s0[2]), float(s1[2]), f),
			 lerpf(float(s0[3]), float(s1[3]), f), lerpf(float(s0[4]), float(s1[4]), f))
	var ls: Array = stops[stops.size() - 1]
	return Color(float(ls[1]), float(ls[2]), float(ls[3]), float(ls[4]))

static func _tex(kind: String) -> ImageTexture:
	if _tex_cache.has(kind):
		return _tex_cache[kind]
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in range(32):
		for x in range(32):
			var c := Color(0.0, 0.0, 0.0, 0.0)
			if kind == "outer":
				# 纵向 stop 表（Godot v=0=顶行=根部）× 横向羽化 mask（上游 destination-in 同律）
				var col := _grad(STOP_OUTER, float(y) / 31.0)
				var mask := _grad_mask_h(float(x) / 31.0)
				c = Color(col.r, col.g, col.b, col.a * mask)
			else:
				var d := Vector2(float(x) - 15.5, float(y) - 15.5).length() / 15.5
				if kind == "core":
					c = _grad(STOP_CORE, d)
				elif kind == "diamond":
					c = _grad(STOP_DIAMOND, d)
					# 上游菱形 fill rgba(255,255,255,0.85) source-over
					var dia := (absf(float(x) - 15.5) + absf(float(y) - 15.5)) / 13.0
					if dia < 1.0:
						# source-over: out = white·0.85 + c·(1−0.85)
						var oa := 0.85 + c.a * 0.15
						c = Color(
						 (0.85 + c.r * c.a * 0.15) / oa,
						 (0.85 + c.g * c.a * 0.15) / oa,
						 (0.85 + c.b * c.a * 0.15) / oa, oa)
				else:  # glow
					c = _grad(STOP_GLOW, d)
			img.set_pixel(x, y, c)
	var t := ImageTexture.create_from_image(img)
	_tex_cache[kind] = t
	return t

static func _grad_mask_h(u: float) -> float:
	var uu := clampf(u, 0.0, 1.0)
	for i in range(STOP_MASK_H.size() - 1):
		var s0: Array = STOP_MASK_H[i]
		var s1: Array = STOP_MASK_H[i + 1]
		if uu <= float(s1[0]):
			var f := (uu - float(s0[0])) / (float(s1[0]) - float(s0[0]))
			return lerpf(float(s0[1]), float(s1[1]), f)
	return 0.0

static var _tex_cache: Dictionary = {}

static func _quad_mesh() -> ArrayMesh:
	# 上游 JET_GEO2 等价：单位交叉面片（宽 1 沿 Y [−0.5,0.5]、长 1 沿 +Z [0,1]、法线 ±X、双面无视）
	var st := ArrayMesh.ARRAY_MAX
	var verts := PackedVector3Array([
		Vector3(0.0, -0.5, 0.0), Vector3(0.0, 0.5, 0.0), Vector3(0.0, 0.5, 1.0), Vector3(0.0, -0.5, 1.0),
	])
	var uvs := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
	])
	var idx := PackedInt32Array([0, 1, 2, 0, 2, 3])
	var arrs := []
	arrs.resize(Mesh.ARRAY_MAX)
	arrs[Mesh.ARRAY_VERTEX] = verts
	arrs[Mesh.ARRAY_TEX_UV] = uvs
	arrs[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs)
	return mesh

static func _mat(tex_kind: String, color_hex: int, op: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_color = GeometryHelpers.hex_color(color_hex)
	mat.albedo_color.a = op
	if tex_kind != "":
		mat.albedo_texture = _tex(tex_kind)
	return mat

# ---- attach（上游 7339-7380 逐段）----
static func attach_flame(owner: Node3D, nozzles: Array, faction: String, size: float,
		dir_z: float, phase: float = 0.0) -> Dictionary:
	var jam := str(faction) == "jam"
	var ref := {"parts": [], "thr": 0.0, "size": size if size > 0.0 else 1.0, "root": owner}
	for i in nozzles.size():
		var nz: Dictionary = nozzles[i]
		var grp := Node3D.new()
		grp.name = "flame_grp_" + str(i)
		grp.position = Vector3(float(nz.x), float(nz.y), float(nz.z))
		if dir_z < 0.0:
			grp.rotation.y = PI
		var glow := Sprite3D.new()
		glow.name = "glow"
		glow.texture = _tex("glow")
		glow.material_override = _mat("", GLOW_COL["jam" if jam else "faf"], 0.8)
		glow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		var core: Array = []
		var qm := _quad_mesh()
		for k in 3:
			var m := MeshInstance3D.new()
			m.name = "core_" + str(k)
			m.mesh = qm
			m.rotation.z = k * PI / 3.0
			m.material_override = _mat("core", CORE_COL["jam" if jam else "faf"], 0.6)
			grp.add_child(m)
			core.append(m)
		var plume: Array = []
		for k2 in 3:
			var m2 := MeshInstance3D.new()
			m2.name = "plume_" + str(k2)
			m2.mesh = qm
			m2.rotation.z = k2 * PI / 3.0 + PI / 6.0
			m2.material_override = _mat("outer", PLUME_COL["jam" if jam else "faf"], 0.4)
			grp.add_child(m2)
			plume.append(m2)
		var mach: Array = []
		for k3 in 4:
			var sm := Sprite3D.new()
			sm.name = "mach_" + str(k3)
			sm.texture = _tex("diamond")
			sm.material_override = _mat("", MACH_COL, 0.0)
			sm.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			grp.add_child(sm)
			mach.append(sm)
		grp.add_child(glow)
		owner.add_child(grp)
		ref.parts.append({
			"grp": grp, "glow": glow, "core": core, "plume": plume, "mach": mach,
			"phase": phase, "_hid": false,
			"glow_dim": GeometryHelpers.hex_color(GLOW_DIM["jam" if jam else "faf"]),
			"glow_ab": GeometryHelpers.hex_color(GLOW_AB["jam" if jam else "faf"]),
		})
	update_flame(ref, 0.0, 1.0, 0, (owner as Node3D).global_position, 0.0)
	return ref

# ---- update（上游 7382-7436 逐行；事件字典供测试/集成消费）----
static func update_flame(ref: Dictionary, throttle: float, dt: float, perf_level: int,
		camera_pos: Vector3, gtime: float) -> Dictionary:
	var ev := {"thr": 0.0, "world": [], "odims": [], "toggled": [], "plume_opacity": [],
		"mach_opacity": [], "core_opacity": [], "glow_opacity": []}
	if ref == null:
		return ev
	var thr := float(ref.thr) + (clampf(throttle, 0.0, 1.0) - float(ref.thr)) * minf(1.0, dt * THRESHOLD)
	ref.thr = thr
	var th := thr
	var s := float(ref.size)
	var t := gtime
	var root: Node3D = ref.root
	# B15-5：每帧一次实体世界矩阵链；喷口世界位置由 root 世界变换 · grp.position 派生。
	# ref["root_transform"] 可注入矩阵链（headless/集成两侧等价；缺省读 root.global_transform）
	var rt: Variant = ref.get("root_transform", null)
	var root_g: Transform3D
	if rt is Transform3D:
		root_g = rt
	elif root != null:
		root_g = root.global_transform
	else:
		root_g = Transform3D.IDENTITY
	var hide_detail := detail_hidden(perf_level)
	var parts: Array = ref.parts
	for i in parts.size():
		var p: Dictionary = parts[i]
		var hid := bool(p._hid)
		if hide_detail != hid:
			p._hid = hide_detail
			ev.toggled.append(i)
			for pm in (p.plume as Array):
				(pm as MeshInstance3D).visible = not hide_detail
			for mm in (p.mach as Array):
				(mm as Sprite3D).visible = not hide_detail
		var fl := flicker(t, float(p.phase))
		# 内芯
		var cl := (0.62 + 1.05 * th) * s * fl
		var cw := (0.30 + 0.12 * th) * s
		for cm in (p.core as Array):
			(cm as MeshInstance3D).scale = Vector3(1.0, cw, cl)
			var cmat := (cm as MeshInstance3D).material_override as StandardMaterial3D
			cmat.albedo_color.a = 0.55 + 0.40 * th
			ev.core_opacity.append(cmat.albedo_color.a)
		if not hide_detail:
			var grp: Node3D = p.grp
			var world := root_g * grp.position
			var cd := camera_pos.distance_to(world)
			var odim := odim_for(cd)
			ev.world.append(world)
			ev.odims.append(odim)
			var ol := (1.05 + 2.05 * th) * s * fl
			var ow := (0.52 + 0.26 * th) * s
			for pm in (p.plume as Array):
				(pm as MeshInstance3D).scale = Vector3(1.0, ow, ol)
				var pmat := (pm as MeshInstance3D).material_override as StandardMaterial3D
				pmat.albedo_color.a = (0.38 + 0.52 * th) * odim
				ev.plume_opacity.append(pmat.albedo_color.a)
			# 马赫环
			var mo := th * th * (0.55 + 0.30 * sin(t * 31.0 + float(p.phase)))
			for ki in (p.mach as Array).size():
				var sp: Sprite3D = p.mach[ki]
				sp.position = Vector3(0.0, 0.0, (0.30 + float(ki)) * ol)
				sp.scale = Vector3.ONE * ((0.10 + 0.10 * th) * s * (1.0 + 0.1 * sin(t * 37.0 + float(ki) * 1.3)))
				var smat := sp.material_override as StandardMaterial3D
				smat.albedo_color.a = maxf(0.0, mo)
				ev.mach_opacity.append(smat.albedo_color.a)
		# 辉光
		var gl: Sprite3D = p.glow
		gl.scale = Vector3.ONE * ((0.42 + 0.34 * th) * s)
		var gmat := gl.material_override as StandardMaterial3D
		var dim: Color = p.glow_dim
		var ab: Color = p.glow_ab
		gmat.albedo_color = dim.lerp(ab, th)
		gmat.albedo_color.a = 0.55 + 0.45 * th
		ev.glow_opacity.append(gmat.albedo_color.a)
	ev.thr = th
	return ev