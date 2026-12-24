# main.gd — P1b 最小可运行场景（scenes/main.tscn 的根脚本）：
#   · 粗地形网格：129² 网格覆盖 [-24000, 24000]（步距 375 m），高度取自
#     scripts/flight/terrain.gd（index.html 地形闭包 1:1 移植），平面着色占位材质。
#   · Camera3D 悬停机场上空（AF_X/AF_Z 锚点；AF_Y 由 terrain_height_at 惰性初始化），
#     near=1 / far=60000 与 index.html 相机构造值一致。
#   · Player Node3D 桩（scripts/flight/player_stub.gd）携带 flight_model.gd——暂无视觉模型。
# headless 安全：无 await、无渲染依赖查询；`--headless --quit --path godot` 可完整跑 _ready。
# P2（HUD/武器）在本场景上继续搭建。
extends Node3D

const Terrain := preload("res://scripts/flight/terrain.gd")

const GRID_N := 129                  # 129² 网格（128×128 单元，步距 375 m）
const GRID_HALF := 24000.0

@onready var _terrain_mi: MeshInstance3D = $TerrainMesh
@onready var _camera: Camera3D = $Camera3D

func _ready() -> void:
	_build_terrain()
	_place_camera()

func _build_terrain() -> void:
	var step := (GRID_HALF * 2.0) / float(GRID_N - 1)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in GRID_N - 1:
		for ix in GRID_N - 1:
			var x0 := -GRID_HALF + float(ix) * step
			var z0 := -GRID_HALF + float(iz) * step
			var x1 := x0 + step
			var z1 := z0 + step
			var p00 := Vector3(x0, Terrain.terrain_height_at(x0, z0), z0)
			var p10 := Vector3(x1, Terrain.terrain_height_at(x1, z0), z0)
			var p01 := Vector3(x0, Terrain.terrain_height_at(x0, z1), z1)
			var p11 := Vector3(x1, Terrain.terrain_height_at(x1, z1), z1)
			# 绕序与 index.html 地形网格一致（朝上）：(p00,p10,p11) / (p00,p11,p01)
			st.add_vertex(p00)
			st.add_vertex(p10)
			st.add_vertex(p11)
			st.add_vertex(p00)
			st.add_vertex(p11)
			st.add_vertex(p01)
	st.generate_normals()             # 顶点不共享 → 每顶点法线 = 单面法线 → 平面着色
	# 4.8 实证：SurfaceTool.commit() 直接返回 ArrayMesh（含完整表面格式），
	# 无需 add_surface_from_arrays（该入口要求 7 槽 Array，收 ArrayMesh 会报 ARRAY_MAX 错）。
	var am: ArrayMesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.129, 0.275, 0.235)   # 深青灰军绿族（index.html 地形色 0x24473c 同族）
	mat.roughness = 1.0
	am.surface_set_material(0, mat)
	_terrain_mi.mesh = am

func _place_camera() -> void:
	# 机场锚点上方 600 m、跑道进近端方向 1400 m，看向机场中心
	_camera.near = 1.0
	_camera.far = 60000.0
	_camera.position = Vector3(Terrain.AF_X, Terrain.af_y + 600.0, Terrain.AF_Z + 1400.0)
	_camera.look_at(Vector3(Terrain.AF_X, Terrain.af_y, Terrain.AF_Z), Vector3.UP)
