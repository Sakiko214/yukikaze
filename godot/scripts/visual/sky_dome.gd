# sky_dome.gd — 「鲜血路」天空穹顶构建（index.html "BLOODY ROAD" 段移植）。
# 上游：SphereGeometry(3800, 32, 20) + skyMat(BackSide/depthWrite:false/depthTest:false/
# fog:false) + renderOrder -10 + frustumCulled false + 每帧 skyDome.position.copy(camera)。
# Godot 对应：SphereMesh(r=3800, rings/segments 近似 20/32) + bloody_road.gdshader
# （cull_front=BackSide、depth_draw_never、unshaded）+ sorting_offset=-10（先绘；4.8 render_priority→sorting_offset）
# + 跟随相机仅平移不旋转（上游只 copy position）。
extends RefCounted

const DOME_RADIUS := 3800.0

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
	mi.material_override = mat
	mi.sorting_offset = -10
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