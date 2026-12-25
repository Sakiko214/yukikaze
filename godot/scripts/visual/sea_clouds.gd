# sea_clouds.gd — 云海雾裙（index.html "云海雾裙" 段移植）。
# 上游：128² canvas 径向渐变贴图（rgba(46,74,80,0.85) → 55% rgba(30,56,62,0.5)
# → 边缘 rgba(20,44,50,0)，内径 6 / 外径 62，中心 64）+ 26 个 Sprite：
#   a=rand(0,TAU), r=rand(11000,26000), pos=(cos a·r, rand(60,320), sin a·r),
#   scale=(rand(2200,5200), rand(500,1100), 1), opacity=rand(0.18,0.33),
#   fog:false, depthWrite:false。
# Godot：Sprite3D（billboard=相机朝向，等价 THREE.Sprite）+ 共享 BaseMaterial3D
# （ALPHA 透明、UNSHADED、无光照=等价 fog 无关；深度写默认不写）。
# 随机性偏差（记录）：上游 Math.random()；此处固定种子 xorshift32 可复现。
extends RefCounted

const CLOUD_COUNT := 26

static func build_cloud_texture() -> ImageTexture:
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	var s0 := Color(46.0 / 255.0, 74.0 / 255.0, 80.0 / 255.0, 0.85)
	var s1 := Color(30.0 / 255.0, 56.0 / 255.0, 62.0 / 255.0, 0.5)
	var s2 := Color(20.0 / 255.0, 44.0 / 255.0, 50.0 / 255.0, 0.0)
	for y in 128:
		for x in 128:
			var r := Vector2(float(x) + 0.5, float(y) + 0.5).distance_to(Vector2(64.0, 64.0))
			var t := clampf((r - 6.0) / (62.0 - 6.0), 0.0, 1.0)
			var c: Color
			if t <= 0.55:
				c = s0.lerp(s1, t / 0.55)
			else:
				c = s1.lerp(s2, (t - 0.55) / 0.45)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

static func build_sea_clouds(seed: int = 987654321) -> Node3D:
	var root := Node3D.new()
	root.name = "SeaClouds"
	var tex := build_cloud_texture()
	var mat := StandardMaterial3D.new()   # BaseMaterial3D 抽象类，4.8 实证不可 new
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = tex
	var st := seed
	for i in CLOUD_COUNT:
		var sp := Sprite3D.new()
		sp.name = "SeaCloud%d" % i
		sp.material_override = mat
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED   # 4.8 实证：属性名 billboard（非 billboard_mode）
		sp.pixel_size = 1.0 / 128.0                       # 128px 贴图 → 节点 scale 即世界尺寸（上游语义）
		st = TerrainVisualPRNG.next(st)
		var a := TerrainVisualPRNG.range_f(st, 0.0, TAU)
		st = TerrainVisualPRNG.next(st)
		var r := TerrainVisualPRNG.range_f(st, 11000.0, 26000.0)
		st = TerrainVisualPRNG.next(st)
		var y := TerrainVisualPRNG.range_f(st, 60.0, 320.0)
		st = TerrainVisualPRNG.next(st)
		var sx := TerrainVisualPRNG.range_f(st, 2200.0, 5200.0)
		st = TerrainVisualPRNG.next(st)
		var sy := TerrainVisualPRNG.range_f(st, 500.0, 1100.0)
		st = TerrainVisualPRNG.next(st)
		var op := TerrainVisualPRNG.range_f(st, 0.18, 0.33)
		sp.position = Vector3(cos(a) * r, y, sin(a) * r)
		sp.scale = Vector3(sx, sy, 1.0)
		sp.modulate = Color(1.0, 1.0, 1.0, op)
		root.add_child(sp)
	return root

# PRNG 借用（避免循环 preload：复制 xorshift32 最小实现）
class TerrainVisualPRNG:
	static func next(state: int) -> int:
		state ^= (state << 13)
		state ^= (state >> 17)
		state ^= (state << 5)
		return state & 0x7fffffff

	static func range_f(state: int, a: float, b: float) -> float:
		var u := float(next(state)) / 2147483647.0
		return a + u * (b - a)