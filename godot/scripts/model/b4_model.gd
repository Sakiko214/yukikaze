# b4_model.gd — P5 deferred visual：B4 中继机体移植（index.html spawnB4 6874-6894 当前锚点）。
# 上游：grp = normalizeGroup(createYukikaze9(), 5, 2.2, 6)（与玩家同款 FFR-31MR 同型机）；
# traverse 白色识别面（线性色 r,g,b 均 >0.6）交替改 青绿 0x58d6c2 / 琥珀 0xe6b830 识别条纹；
# 加 B4 标签 sprite（makeB4Tag 6856-6872：canvas 纹理 sprite，scale 26×13，位置 (0,1.6,0)）；
# attachJetFlame(grp, JET_NOZZLES.yuki, 'faf', 1.6, 1) 共用尾焰。
# 本移植偏差（记录）：① 标签用 Label3D 替代 canvas sprite（字体栅格化/ billboard 延后集成）；
# ② 尾焰 deferred——Godot 树无 flame 模块（grep flame 无命中），集成单元补 attachJetFlame 等价物。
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
	# B4 标签（上游 sprite → Label3D 偏差记录）
	var tag := Label3D.new()
	tag.name = "b4_tag"
	tag.text = "B4"
	tag.position = TAG_POS
	tag.font_size = 24
	root.add_child(tag)
	return root