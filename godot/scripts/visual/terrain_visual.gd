# terrain_visual.gd — P2a-1 地形视觉模块（scripts/visual/）。
# 移植来源（index.html，行号随上游漂移，以 grep 锚点为准）：
#   · terrainColorAt（"function terrainColorAt"）→ terrain_color_at()，
#     THREE.Color 逻辑 1:1 移植为 Godot Color（高度分层+坡度+植被噪声+岩帽+shade）。
#   · 地形网格 IIFE（"var terrainMesh = (function"）→ build_terrain_mesh()：
#     R=42000、N=352、|u|^2.6 中心加密 gridX 变形、非索引三角形（上游绕序
#     (a0,b0,a0+1)/(b0,b0+1,a0+1)）、每面法线（任务指定 per-face，上游为
#     indexed+computeVertexNormals 平滑法线——差异记录于 README）、
#     顶点色 = terrain_color_at + 外围淡入雾色（smoothstep(30000,41000)）、
#     UV = 世界坐标 /620（512² 细节纹理平铺）。
#   · 细节纹理 IIFE（"程序化细节纹理 512²"）→ build_detail_texture()：
#     砂糖颗粒/岩层等高线/风化裂纹/低对比战术网格，Canvas 2D 绘制 → Image。
# 随机性偏差（记录）：上游 Math.random() 非确定；本移植用固定种子 xorshift32，
# 保证截图/测试可复现。
extends RefCounted

const Terrain := preload("res://scripts/flight/terrain.gd")

const FOG_EDGE_COLOR := Vector3(0.063, 0.245, 0.202)   # 0x103f34 族（外围淡入）

# ---------------- 确定性 PRNG（xorshift32 → [0,1) float） ----------------
static func prng_next(state: int) -> int:
	state ^= (state << 13)
	state ^= (state >> 17)
	state ^= (state << 5)
	return state & 0x7fffffff

static func prng_float(state: int) -> float:
	return float(prng_next(state)) / 2147483647.0

static func prng_range(state: int, a: float, b: float) -> float:
	return a + prng_float(state) * (b - a)

# ---------------- terrainColorAt 1:1 移植 ----------------
static func terrain_color_at(x: float, z: float) -> Color:
	var h := Terrain.terrain_height_at(x, z)
	var eps := 90.0
	var hx := (Terrain.terrain_height_at(x + eps, z) - Terrain.terrain_height_at(x - eps, z)) / (2.0 * eps)
	var hz := (Terrain.terrain_height_at(x, z + eps) - Terrain.terrain_height_at(x, z - eps)) / (2.0 * eps)
	var slope := sqrt(hx * hx + hz * hz)
	var shade := clampf(0.82 + (-hx * 0.85 - hz * 0.55), 0.45, 1.15)
	var veg_n := 0.5 + 0.5 * sin(x * 0.009 + z * 0.007 + sin(z * 0.004) * 2.0)
	var patch_n := 0.5 + 0.5 * cos(x * 0.0045 - z * 0.0055)
	var vr := 0.150 + (0.205 - 0.150) * veg_n
	var vg := 0.135 + (0.180 - 0.135) * veg_n
	var vb := 0.265 + (0.330 - 0.265) * veg_n
	vr += (0.075 - vr) * 0.35 * patch_n
	vg += (0.075 - vg) * 0.35 * patch_n
	vb += (0.150 - vb) * 0.35 * patch_n
	var t0 := Terrain.smoothstep(150.0, 480.0, h)
	var t1 := Terrain.smoothstep(480.0, 900.0, h)
	var t2 := Terrain.smoothstep(900.0, 1350.0, h)
	var rr := 0.058 + (vr - 0.058) * t0
	var gg := 0.060 + (vg - 0.060) * t0
	var bb := 0.110 + (vb - 0.110) * t0
	rr += (0.235 - rr) * t1
	gg += (0.275 - gg) * t1
	bb += (0.360 - bb) * t1
	rr += (0.700 - rr) * t2
	gg += (0.735 - gg) * t2
	bb += (0.775 - bb) * t2
	var rk := Terrain.smoothstep(0.55, 1.05, slope)
	rr += (0.200 - rr) * rk
	gg += (0.210 - gg) * rk
	bb += (0.245 - bb) * rk
	var cap := Terrain.smoothstep(800.0, 1200.0, h) * (1.0 - Terrain.smoothstep(0.30, 0.55, slope)) \
		* Terrain.smoothstep(0.45, 0.75, Terrain.sand_noise(x, z))
	rr += (0.80 - rr) * cap
	gg += (0.82 - gg) * cap
	bb += (0.86 - bb) * cap
	rr *= shade
	gg *= shade
	bb *= shade
	return Color(clampf(rr, 0.0, 1.0), clampf(gg, 0.0, 1.0), clampf(bb, 0.0, 1.0))

# ---------------- Image 绘制小工具（Canvas 2D fillRect/stroke 近似） ----------------
static func _blend_px(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(maxi(y, 0), mini(y + h, 512)):
		for xx in range(maxi(x, 0), mini(x + w, 512)):
			var d := img.get_pixel(xx, yy)
			img.set_pixel(xx, yy, Color(
				d.r * (1.0 - c.a) + c.r * c.a,
				d.g * (1.0 - c.a) + c.g * c.a,
				d.b * (1.0 - c.a) + c.b * c.a, 1.0))

static func _blend_line(img: Image, x0: int, y0: int, x1: int, y1: int, c: Color, size: int) -> void:
	# Bresenham + 1px 笔宽（canvas lineWidth=1 近似）
	var dx := absi(x1 - x0)
	var dy := absi(y1 - y0)
	var sx := 1 if x1 >= x0 else -1
	var sy := 1 if y1 >= y0 else -1
	var err := dx - dy
	var x := x0
	var y := y0
	while true:
		_blend_px(img, x - size / 2, y - size / 2, size, size, c)
		if x == x1 and y == y1:
			break
		var e2 := 2 * err
		if e2 > -dy:
			err -= dy
			x += sx
		if e2 < dx:
			err += dx
			y += sy

# ---------------- 512² 程序化细节纹理（Canvas 绘制代码移植） ----------------
static func build_detail_texture(seed: int = 20261225) -> ImageTexture:
	var img := Image.create(512, 512, false, Image.FORMAT_RGBA8)
	var g80 := 0x80 / 255.0
	img.fill(Color(g80, g80, g80, 1.0))                    # '#808080' 底
	var st := seed
	# 1) 砂糖颗粒/斑点：9000 个随机小矩形（浅亮/暗点）
	for i in 9000:
		var v: int
		if prng_float(st) < 0.5:
			st = prng_next(st)
			v = 120 + int(prng_float(st) * 26.0)
		else:
			st = prng_next(st)
			v = 96 + int(prng_float(st) * 20.0)
		st = prng_next(st)
		var px := int(prng_float(st) * 512.0)
		st = prng_next(st)
		var py := int(prng_float(st) * 512.0)
		st = prng_next(st)
		var s := 1 + int(prng_float(st) * 2.2)
		var vv := float(v) / 255.0
		_blend_px(img, px, py, maxi(s, 1), maxi(s, 1), Color(vv, (float(v) + 2.0) / 255.0, (float(v) - 1.0) / 255.0, 1.0))
	# 2) 细岩层/等高线：rgba(218,224,218,0.13)，y0 每 26px 正弦扰动折线
	var contour := Color(218.0 / 255.0, 224.0 / 255.0, 218.0 / 255.0, 0.13)
	var y0 := 8
	while y0 < 512:
		var prev := Vector2i(0, int(round(float(y0) + sin(0.0 * 0.045 + float(y0) * 0.23) * 4.0 + sin(0.0) * 3.0)))
		var xx := 8
		while xx <= 512:
			var yy := int(round(float(y0) + sin(float(xx) * 0.045 + float(y0) * 0.23) * 4.0 + sin(float(xx) * 0.013) * 3.0))
			_blend_line(img, prev.x, prev.y, xx, yy, contour, 1)
			prev = Vector2i(xx, yy)
			xx += 8
		y0 += 26
	# 3) 风化裂纹：rgba(70,78,74,0.16)，70 条 5 段随机折线
	var crack := Color(70.0 / 255.0, 78.0 / 255.0, 74.0 / 255.0, 0.16)
	for i in 70:
		st = prng_next(st)
		var cx := prng_float(st) * 512.0
		st = prng_next(st)
		var cy := prng_float(st) * 512.0
		st = prng_next(st)
		var a0 := prng_float(st) * TAU
		var px0 := int(round(cx))
		var py0 := int(round(cy))
		for k in 5:
			st = prng_next(st)
			a0 += (prng_float(st) - 0.5) * 1.2
			st = prng_next(st)
			cx += cos(a0) * (6.0 + prng_float(st) * 12.0)
			st = prng_next(st)
			cy += sin(a0) * (6.0 + prng_float(st) * 12.0)
			var px1 := int(round(cx))
			var py1 := int(round(cy))
			_blend_line(img, px0, py0, px1, py1, crack, 1)
			px0 = px1
			py0 = py1
	# 4) 低对比战术网格：rgba(160,205,196,0.06)，每 128px
	var grid := Color(160.0 / 255.0, 205.0 / 255.0, 196.0 / 255.0, 0.06)
	var g := 0
	while g <= 512:
		_blend_line(img, g, 0, g, 511, grid, 1)
		_blend_line(img, 0, g, 511, g, grid, 1)
		g += 128
	return ImageTexture.create_from_image(img)

# ---------------- 地形网格构建（上游 IIFE 移植） ----------------
static func grid_x(t: float, r: float, p: float = 2.6) -> float:
	var u := t * 2.0 - 1.0
	return r * signf(u) * pow(absf(u), p)

## 返回 ArrayMesh：非索引、每面法线、顶点色（terrain_color_at+雾边）、UV=x/620。
## grid_n = 单元数（上游 352）；r_extent = R（上游 42000）。
static func build_terrain_mesh(grid_n: int, r_extent: float = 42000.0) -> ArrayMesh:
	var n1 := grid_n + 1
	# 顶点 pass：位置/颜色/UV（353² 顶点）
	var v_pos := PackedVector3Array()
	var v_col := PackedColorArray()
	var v_uv := PackedVector2Array()
	v_pos.resize(n1 * n1)
	v_col.resize(n1 * n1)
	v_uv.resize(n1 * n1)
	for iz in n1:
		var tz := float(iz) / float(grid_n)
		for ix in n1:
			var tx := float(ix) / float(grid_n)
			var x := grid_x(tx, r_extent)
			var z := grid_x(tz, r_extent)
			var h := Terrain.terrain_height_at(x, z)
			var c := terrain_color_at(x, z)
			# 外围淡入雾色：edge = max(|x|,|z|)，tFog = smoothstep(30000, 41000, edge)
			var edge := maxf(absf(x), absf(z))
			var t_fog := Terrain.smoothstep(30000.0, 41000.0, edge)
			var idx := iz * n1 + ix
			v_pos[idx] = Vector3(x, h, z)
			v_col[idx] = Color(
				c.r + (FOG_EDGE_COLOR.x - c.r) * t_fog,
				c.g + (FOG_EDGE_COLOR.y - c.g) * t_fog,
				c.b + (FOG_EDGE_COLOR.z - c.b) * t_fog, 1.0)
			v_uv[idx] = Vector2(x / 620.0, z / 620.0)
	# 三角形 pass：2×grid_n² 非索引三角形，上游绕序，每面法线
	var tri_count := 6 * grid_n * grid_n
	var t_pos := PackedVector3Array()
	var t_nrm := PackedVector3Array()
	var t_col := PackedColorArray()
	var t_uv := PackedVector2Array()
	t_pos.resize(tri_count)
	t_nrm.resize(tri_count)
	t_col.resize(tri_count)
	t_uv.resize(tri_count)
	var o := 0
	for iz in grid_n:
		for ix in grid_n:
			var a0 := iz * n1 + ix
			var b0 := a0 + n1
			# tri1: a0, b0, a0+1   tri2: b0, b0+1, a0+1（上游 idx.push 绕序）
			# 4.8 实证：上游绕序在 Godot 下为背面（CULL_BACK 全剔）——发射时反转绕序，
			# 法线仍按上游顺序计算保持朝上（CULL_DISABLED 对照实验确认）。
			for tri in [[a0, b0, a0 + 1], [b0, b0 + 1, a0 + 1]]:
				var pa: Vector3 = v_pos[tri[0]]
				var pb: Vector3 = v_pos[tri[1]]
				var pc: Vector3 = v_pos[tri[2]]
				var n := (pb - pa).cross(pc - pa)
				n = n.normalized() if n.length_squared() > 1e-12 else Vector3.UP
				for k in [2, 1, 0]:
					var vi: int = tri[k]
					t_pos[o] = v_pos[vi]
					t_nrm[o] = n
					t_col[o] = v_col[vi]
					t_uv[o] = v_uv[vi]
					o += 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = t_pos
	arrays[Mesh.ARRAY_NORMAL] = t_nrm
	arrays[Mesh.ARRAY_COLOR] = t_col
	arrays[Mesh.ARRAY_TEX_UV] = t_uv
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am