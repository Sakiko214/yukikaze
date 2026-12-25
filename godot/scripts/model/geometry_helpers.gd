# geometry_helpers.gd — P2a-2：createYukikaze9/buildPlayerObj 所需共享助手的 1:1 GDScript 移植。
#
# 依赖追踪结论（post-Unit-G 树实证）：createYukikaze9（index.html 3144-3589）的外部共享依赖
# 只有一个——normalizeGroup（1977，组级尺寸边界 + NaN 顶点归零）；buildPlayerObj（3590）=
# normalizeGroup(createYukikaze9(), 5, 2.2, 6)。createYukikaze9 其余全部为函数内局部闭包
# （part/solid/loft/ellipseRing/fin/patch/ribbon/wingBadge/bevelRing/intake/intakeShoulder/
# rootBlend/nozzle/centerPod/spine/wing），随 player_model.gd 的 _JetBuilder 内部类移植。
# Unit-G 死代码清除后 slabGeo/loftNZ/halfEgg/addEdgesTo 等旧助手已不存在，createYukikaze9
# 不使用它们（它们只喂已删除的 createSylph/createYukikaze/createFafBlue）。
#
# 本文件提供：
#   normalize_group(root, max_x, max_y, max_z) -> float   ← normalizeGroup 移植
#   build_bucket_mesh(tris) -> ArrayMesh                  ← BufferGeometry+computeVertexNormals 等价（逐面法线）
#   hex_color(hex) -> Color                               ← new THREE.Color(hex).convertSRGBToLinear() 等价
#   is_clock_wise(pts) / signed_area(pts)                 ← THREE.ShapeUtils.isClockWise/Area 逐字移植
#   triangulate_shape(contour) -> Array                   ← THREE.ShapeUtils.triangulateShape(c, []) 等价（ear clipping；
#                                                            输出绕向由 tri() 的 outward 翻转自愈，无需与 three 逐位一致）
#
# 4.8 实证（README-godot.md 已记录）：add_surface_from_arrays 要求 ARRAY_MAX 槽格式
# （resize(Mesh.ARRAY_MAX) 后填槽）；abs/max/min 破坏 := 推断（显式标注）。
extends RefCounted

const _TOL_DEGENERATE := 1e-14

static func _fin3(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)

static func _collect_meshes(node: Node, out: Array) -> void:
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		_collect_meshes(c, out)

# 手动合成全局变换：Node3D.get_global_transform() 在树外返回 Identity（4.8 实证
# "Condition !is_inside_tree()"），而 normalizeGroup 的 Box3.setFromObject 在 three 中
# 对树外组同样含全部父链缩放（updateMatrixWorld 自根向下传播）。沿父链自叶向根合成
# local 变换等价之；父链到非 Node3D（如 Window）即止（其变换为 Identity）。
static func global_transform_of(node: Node3D) -> Transform3D:
	var t := Transform3D()
	var n: Node = node
	while n != null:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t

# function normalizeGroup(grp, maxX, maxY, maxZ){ ... }（index.html 1977）
# 语义：遍历网格顶点，非有限值归零（bad=true）；世界空间 AABB；
# s = min(2maxX/sz.x, 2maxY/sz.y, 2maxZ/sz.z, 1)；s<1 或 bad → root.scale = s。返回 s。
static func normalize_group(root: Node3D, max_x := 5.0, max_y := 2.2, max_z := 6.0) -> float:
	var meshes: Array = []
	_collect_meshes(root, meshes)
	var bad := false
	for m in meshes:
		var mi: MeshInstance3D = m
		var am: ArrayMesh = mi.mesh
		if am == null or am.get_surface_count() == 0:
			continue
		var arrs := am.surface_get_arrays(0)
		var verts: PackedVector3Array = arrs[0]
		var fixed := false
		for i in verts.size():
			var v: Vector3 = verts[i]
			if not _fin3(v):
				verts[i] = Vector3.ZERO
				fixed = true
		if fixed:
			bad = true
			# 保留原法线等其余槽位（JS normalizeGroup 只改 position，不重算法线）
			arrs[Mesh.ARRAY_VERTEX] = verts
			am.remove_surface(0)
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs)
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	var any := false
	for m in meshes:
		var mi2: MeshInstance3D = m
		var am2: ArrayMesh = mi2.mesh
		if am2 == null or am2.get_surface_count() == 0:
			continue
		var verts2: PackedVector3Array = am2.surface_get_arrays(0)[0]
		var gt := global_transform_of(mi2)
		for v in verts2:
			var wv: Vector3 = gt * v
			if not _fin3(wv):
				continue
			mn = mn.min(wv)
			mx = mx.max(wv)
			any = true
	if not any:
		return 1.0
	var sz := mx - mn
	var s: float = min((max_x * 2.0) / max(sz.x, 1e-6), (max_y * 2.0) / max(sz.y, 1e-6), (max_z * 2.0) / max(sz.z, 1e-6), 1.0)
	if s < 1.0 or bad:
		root.scale = Vector3(s, s, s)
	return s

# part() 桶 → ArrayMesh：顶点 = 三角形展开，法线 = 逐面法线（computeVertexNormals 在非索引
# 几何上的等价结果 → 块面明暗）。tris: Array of [Vector3, Vector3, Vector3]（已含 squashZ）。
static func build_bucket_mesh(tris: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for t in tris:
		var tri3: Array = t
		var a: Vector3 = tri3[0]
		var b: Vector3 = tri3[1]
		var c: Vector3 = tri3[2]
		var n := (b - a).cross(c - a)
		if n.length_squared() < _TOL_DEGENERATE:
			continue
		n = n.normalized()
		verts.append(a)
		verts.append(b)
		verts.append(c)
		norms.append(n)
		norms.append(n)
		norms.append(n)
	var am := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am

# three r128 convertSRGBToLinear 公式逐字移植（与 Godot Color.to_linear 数学等价，
# 但 4.8 的 Color 无 to_linear 方法——显式实现）：
#   SRGBToLinear(c) = c < 0.04045 ? c * 0.0773993808 : pow(c * 0.9478672986 + 0.0521327014, 2.4)
static func _srgb_to_linear(c: float) -> float:
	if c < 0.04045:
		return c * 0.0773993808
	return pow(c * 0.9478672986 + 0.0521327014, 2.4)

# new THREE.Color(hex).convertSRGBToLinear() 等价：字节 → sRGB → linear。
static func hex_color(hex: int) -> Color:
	return Color(
		_srgb_to_linear(float((hex >> 16) & 0xFF) / 255.0),
		_srgb_to_linear(float((hex >> 8) & 0xFF) / 255.0),
		_srgb_to_linear(float(hex & 0xFF) / 255.0))

# THREE.ShapeUtils.Area 逐字移植（minified three r128：
#   area(t){const e=t.length;let n=0;for(let i=e-1,r=0;r<e;i=r++)n+=t[i].x*t[r].y-t[r].x*t[i].y;return.5*n}）。
# pts: Array of Vector2（contour 用 (x, z) 分量，与 JS `a.map(v=>new THREE.Vector2(v.x,v.z))` 一致）。
static func signed_area(pts: Array) -> float:
	var n := 0.0
	var e := pts.size()
	var i := e - 1
	for r in e:
		var pi: Vector2 = pts[i]
		var pr: Vector2 = pts[r]
		n += pi.x * pr.y - pr.x * pi.y
		i = r
	return n * 0.5

# static isClockWise(t){return po.area(t)<0}
static func is_clock_wise(pts: Array) -> bool:
	return signed_area(pts) < 0.0

static func _point_in_tri(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var d1 := _sign2(p, a, b)
	var d2 := _sign2(p, b, c)
	var d3 := _sign2(p, c, a)
	var has_neg := (d1 < 0.0) or (d2 < 0.0) or (d3 < 0.0)
	var has_pos := (d1 > 0.0) or (d2 > 0.0) or (d3 > 0.0)
	return not (has_neg and has_pos)

static func _sign2(p: Vector2, a: Vector2, b: Vector2) -> float:
	return (p.x - a.x) * (b.y - a.y) - (p.y - a.y) * (b.x - a.x)

# THREE.ShapeUtils.triangulateShape(contour, []) 等价：简单多边形 ear clipping。
# 输出 [i,j,k] 原索引三元组；绕向不要求与 three 逐位一致——调用方（solid 的 wingPlan 分支）
# 用 outward=(0,±1,0) 翻转自愈。退化耳（共线/零面积）跳过；guard 防死循环。
static func triangulate_shape(contour: Array) -> Array:
	var n := contour.size()
	if n < 3:
		return []
	var idx: Array = []
	for i in n:
		idx.append(i)
	if signed_area(contour) < 0.0:      # CW → 逆时针定向（与 shoelace 正号约定一致）
		idx.reverse()
	var tris: Array = []
	var guard := 0
	var limit := n * n + 16
	while idx.size() > 3 and guard < limit:
		guard += 1
		var m := idx.size()
		var ear_found := false
		for k in m:
			var ia: int = idx[(k + m - 1) % m]
			var ib: int = idx[k]
			var ic: int = idx[(k + 1) % m]
			var a: Vector2 = contour[ia]
			var b: Vector2 = contour[ib]
			var c: Vector2 = contour[ic]
			var crs := (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
			if crs <= 0.0:              # 非凸耳
				continue
			var contains := false
			for j in m:
				var p: Vector2 = contour[idx[j]]
				if p == a or p == b or p == c:
					continue
				if _point_in_tri(p, a, b, c):
					contains = true
					break
			if contains:
				continue
			tris.append([ia, ib, ic])
			idx.remove_at(k)
			ear_found = true
			break
		if not ear_found:
			break
	if idx.size() == 3:
		tris.append([idx[0], idx[1], idx[2]])
	return tris
