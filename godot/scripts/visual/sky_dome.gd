# sky_dome.gd — 「鲜血路」天空穹顶构建（index.html "BLOODY ROAD" 段移植）。
# 上游：SphereGeometry(3800, 32, 20) + skyMat(BackSide/depthWrite:false/depthTest:false/
# fog:false) + renderOrder -10 + frustumCulled false + 每帧 skyDome.position.copy(camera)。
# Godot 对应：SphereMesh(r=3800, rings/segments 近似 20/32) + bloody_road.gdshader
# （cull_front=BackSide、depth_draw_never、unshaded）+ sorting_offset=-10（先绘；4.8 render_priority→sorting_offset）
# + 跟随相机仅平移不旋转（上游只 copy position）。
extends RefCounted

# P2e：上游 3800 为纯背景穹顶（depthWrite/depthTest false）；移植穹顶参与深度交互，
# 3800 面落在巡航可见地面带（13-22 km）之前 → 全遮。半径 45000 > 可见几何带
# （fog 远端 65 km 前地形已重雾）——半径对照实验：3800 遮、30000/45000 显（截图实证）。
const DOME_RADIUS := 45000.0

static func build_sky_dome() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "SkyDome"
	var sm := SphereMesh.new()
	sm.radius = DOME_RADIUS
	sm.height = DOME_RADIUS * 2.0
	sm.rings = 20
	sm.radial_segments = 32    # 4.8 实证：属性名 radial_segments（非 segments）
	mi.mesh = sm
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/bloody_road.gdshader")
	# P2e 穹顶深度修正（上游 parity：BackSide + depthWrite:false + depthTest:false +
	# renderOrder:-10 = 纯背景）。4.8 实证：① ShaderMaterial 继承 Material 而非
	# BaseMaterial3D——无 no_depth_test/depth_draw_mode 属性；② 穹顶后绘 + 深度测试开
	# → 遮蔽 3.8 km 外地形（P2c 八组对照 + P2d NOSKY 对照）。修正：depth write 关 =
	# shader render_mode depth_draw_never（bloody_road.gdshader 内）；depth test 失效
	# 化 = sorting_offset 高值先绘（清屏缓冲后绘入，地形后绘以深度写覆盖穹顶 = 上游语义）。
	mi.material_override = mat
	mi.sorting_offset = -2000
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

## 每帧：u_time 推进 + 穹顶平移跟随相机（不旋转，与上游一致）。
static func update_for_frame(dome: MeshInstance3D, cam: Node3D, delta: float, state: Dictionary) -> float:
	state["t"] = float(state.get("t", 0.0)) + delta
	var mat := dome.material_override as ShaderMaterial
	if mat:
		mat.set_shader_parameter("u_time", float(state.get("t", 0.0)))
	dome.global_position = cam.global_position
	return float(state.get("t", 0.0))