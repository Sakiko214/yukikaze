# b4_model.gd — P5 deferred visual：B4 中继机体移植（index.html spawnB4 6874-6894 当前锚点）。
# 上游：grp = normalizeGroup(createYukikaze9(), 5, 2.2, 6)（与玩家同款 FFR-31MR 同型机）；
# traverse 白色识别面（线性色 r,g,b 均 >0.6）交替改 青绿 0x58d6c2 / 琥珀 0xe6b830 识别条纹；
# 加 B4 标签（makeB4Tag 6856-6872：canvas 纹理 → Sprite3D + ImageTexture 等价——
# 128×64 手排 'B4' 字形 _tag_texture()，billboard，scale 26×13 → 26/128 比例，
# 位置 TAG_POS (0,1.6,0)）——3b084da 已落地（旧头注「Label3D 替代」陈旧，卫生扫查刷新）；
# 尾焰：W9 jet_flame 模块——集成侧（main.gd _flame_b4）attachJetFlame 等价物挂 b4 节点
#（旧头注「deferred」陈旧）。
class_name B4Model
extends RefCounted

const PlayerModel := preload("res://scripts/model/player_model.gd")
const GeometryHelpers := preload("res://scripts/model/geometry_helpers.gd")

const STRIPE_A := 0xe6b830

static func _surface_mat(mi: MeshInstance3D) -> StandardMaterial3D:
	var om := mi.get_surface_override_material(0)
	if om is StandardMaterial3D:
		return om
	if mi.mesh != null:
		var sm2: Material = mi.mesh.surface_get_material(0)
		if sm2 is StandardMaterial3D:
			return sm2
	return null
const STRIPE_B := 0x58d6c2
const TAG_POS := Vector3(0.0, 1.6, 0.0)

static func build_b4() -> Node3D:
	var root := Node3D.new()
	root.name = "b4Relay"
	var grp := PlayerModel.build_player_obj()
	grp.name = "b4Hull"
	root.add_child(grp)
	# 白色识别面 → 青绿/琥珀条纹（上游 traverse 同律）
	var stripe_n := 0
	var stack: Array = [grp]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n
			var sm := _surface_mat(mi)
			if sm != null:
				var c2: Color = sm.albedo_color
				if c2.r > 0.6 and c2.g > 0.6 and c2.b > 0.6:
					# 上游 o.material = o.material.clone() 后改色：per-mesh 克隆经 surface override
					var cloned := sm.duplicate() as StandardMaterial3D
					cloned.albedo_color = GeometryHelpers.hex_color(
						int(STRIPE_A if stripe_n % 3 == 0 else STRIPE_B))
					mi.set_surface_override_material(0, cloned)
					stripe_n += 1
	# B4 标签（上游 makeB4Tag 6856-6872：canvas sprite → Sprite3D + ImageTexture 等价；
	# 背景 rgba(8,26,30,0.72) 矩形 + #58d6c2 描边 + #7ff0dd 'B4' 字形；billboard 与上游同）
	var tag := Sprite3D.new()
	tag.name = "b4_tag"
	tag.texture = _tag_texture()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	var tmat := StandardMaterial3D.new()
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	tag.material_override = tmat
	tag.scale = Vector3(26.0 / 128.0, 26.0 / 128.0, 1.0)   # 上游 spr.scale 26×13（2:1 纹理）
	tag.position = TAG_POS
	root.add_child(tag)
	return root

# 上游 canvas 128×64 等价：背景矩形 + 描边 + 手排 'B4' 字形（5×7 像素图 ×4）
static func _tag_texture() -> ImageTexture:
	if _tag_cache.has("b4"):
		return _tag_cache.b4
	var img := Image.create(128, 64, false, Image.FORMAT_RGBA8)
	var bg := Color(8.0 / 255.0, 26.0 / 255.0, 30.0 / 255.0, 0.72)
	for y in range(12, 52):
		for x in range(128):
			img.set_pixel(x, y, bg)
	var border := Color(88.0 / 255.0, 214.0 / 255.0, 194.0 / 255.0, 1.0)
	for x in range(128):
		img.set_pixel(x, 13, border)
		img.set_pixel(x, 14, border)
		img.set_pixel(x, 49, border)
		img.set_pixel(x, 50, border)
	for y in range(13, 51):
		img.set_pixel(1, y, border)
		img.set_pixel(2, y, border)
		img.set_pixel(125, y, border)
		img.set_pixel(126, y, border)
	var glyph := Color(127.0 / 255.0, 240.0 / 255.0, 221.0 / 255.0, 1.0)
	var b_map: Array = ["11110", "10001", "10001", "11110", "10001", "10001", "11110"]
	var f_map: Array = ["00010", "00110", "01010", "10010", "11111", "00010", "00010"]
	var x0 := 42
	for gy in range(7):
		for gx in range(5):
			if (b_map[gy] as String).substr(gx, 1) == "1":
				for sy in range(4):
					for sx in range(4):
						img.set_pixel(x0 + gx * 4 + sx, 18 + gy * 4 + sy, glyph)
			if (f_map[gy] as String).substr(gx, 1) == "1":
				for sy in range(4):
					for sx in range(4):
						img.set_pixel(x0 + 24 + gx * 4 + sx, 18 + gy * 4 + sy, glyph)
	var t := ImageTexture.create_from_image(img)
	_tag_cache.b4 = t
	return t

static var _tag_cache: Dictionary = {}