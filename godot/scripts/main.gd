# main.gd — scenes/main.tscn 根脚本（P2a-1 视觉集成）。
#   · 地形：scripts/visual/terrain_visual.gd 构建 N² 非索引网格（上游 R=42000、
#     |u|^2.6 中心加密、每面法线、顶点色 terrain_color_at、UV x/620）+
#     512² 程序化细节纹理（albedo_texture）+ emissive 0x0a1a14（上游 MeshLambertMaterial）。
#     headless 实测 352² 构建 9.9s > 3s 目标 → 默认 129²；YUKIKAZE_TERRAIN_GRID 覆盖。
#   · 天空穹顶：scripts/visual/sky_dome.gd（bloody_road.gdshader，跟随相机平移）。
#   · 云海：scripts/visual/sea_clouds.gd（26 个 Sprite3D）。
#   · 光照/雾（上游近似，记录于 README）：DirectionalLight3D（上游 sun 位置
#     (-400,900,-600) 白 1.0）+ WorldEnvironment 背景色 0x103f34（上游
#     setClearColor）+ 环境光近似上游 HemisphereLight(0xcfe8ff/1.2) + 雾近似
#     上游线性 Fog(0x103f34, 6000, 30000)（Godot 4 雾为指数高度雾，密度近似）。
#   · P1b 保留：Camera3D 机场悬停位、Player 桩（scripts/flight/player_stub.gd）。
#   · 截图钩子（共享基础设施）：`--` 后自定义参数
#       YUKIKAZE_SHOT=<abs.png>          捕获路径（必需才启用捕获）
#       YUKIKAZE_SHOT_FRAMES=<n>         第 n 帧捕获（默认 90）
#       YUKIKAZE_TERRAIN_GRID=<n>        网格单元数覆盖（默认 129；
#                                        亦读环境变量 YUKIKAZE_TERRAIN_GRID）
#     运行（窗口模式，非 headless）：
#       godot.exe --path <godot> -- "YUKIKAZE_SHOT=C:\...\shot.png" "YUKIKAZE_SHOT_FRAMES=120"
extends Node3D

const Terrain := preload("res://scripts/flight/terrain.gd")
const TerrainVisual := preload("res://scripts/visual/terrain_visual.gd")
const SkyDomeMod := preload("res://scripts/visual/sky_dome.gd")
const SeaCloudsMod := preload("res://scripts/visual/sea_clouds.gd")
const FlightControl := preload("res://scripts/flight/flight_control.gd")
const PlayerModel := preload("res://scripts/model/player_model.gd")
const ChaseCamera := preload("res://scripts/camera/chase_camera.gd")
const CombatManager := preload("res://scripts/game/combat_manager.gd")

const GRID_DEFAULT := 129                  # headless 实测 352² 构建 9.9s > 3s → 默认 129²；
                                           # YUKIKAZE_TERRAIN_GRID=352 恢复上游密度（~10s 一次性）
const R_EXTENT := 42000.0                  # 上游 R=42000（起伏延伸到雾内）
const SHOT_FRAMES_DEFAULT := 90

@onready var _terrain_mi: MeshInstance3D = $TerrainMesh
@onready var _camera: Camera3D = $Camera3D

var _grid_n := GRID_DEFAULT
var _grid_from_arg := false
var _fog_off := false
var _nosky := false
var _noclouds := false
var _dbg_red := false
var _noterrain := false
var _cam_top := false
var _prodbox := false
var _cull_test := false
var _demo := 0                           # 1=飞行演示；2=战斗演示（枪/锁/弹/热诱弹脚本序列）
var _demo_t := 0.0
var _d2_locked := false
var _d2_msl := false
var _d2_flr := false
var _combat: Node
var _player: Node3D
var _fc_st: Dictionary                   # flight_control 状态（pos/quat/speed/...）
var _chase                                # chase_camera.gd 实例（追尾相机；无类型避免成员误检）
var _assist := false                     # N 键辅助回平开关
var _shot_path := ""
var _shot_frames := 0
var _shot_pending := false
var _sky: MeshInstance3D
var _sky_state := {"t": 0.0}

func _ready() -> void:
	_parse_shot_args(OS.get_cmdline_user_args(), OS.get_environment("YUKIKAZE_TERRAIN_GRID"))
	_build_world()
	_setup_flight()
	_setup_combat()
	_place_camera()

## 参数解析（纯函数化以便 scene_test 注入伪参数）。
func _parse_shot_args(args: PackedStringArray, env_grid: String) -> void:
	var frames := -1
	for a in args:
		if a.begins_with("YUKIKAZE_SHOT="):
			_shot_path = a.substr("YUKIKAZE_SHOT=".length())
		elif a.begins_with("YUKIKAZE_SHOT_FRAMES="):
			frames = int(a.substr("YUKIKAZE_SHOT_FRAMES=".length()))
		elif a.begins_with("YUKIKAZE_TERRAIN_GRID="):
			_grid_n = maxi(16, int(a.substr("YUKIKAZE_TERRAIN_GRID=".length())))
			_grid_from_arg = true
		elif a == "YUKIKAZE_FOG=0":
			_fog_off = true
		elif a == "YUKIKAZE_CULLTEST=1":
			_cull_test = true
		elif a.begins_with("YUKIKAZE_DEMO="):
			_demo = int(a.substr("YUKIKAZE_DEMO=".length()))
		elif a == "YUKIKAZE_PRODBOX=1":
			_prodbox = true
		elif a == "YUKIKAZE_CAM_TOP=1":
			_cam_top = true
		elif a == "YUKIKAZE_NOTERRAIN=1":
			_noterrain = true
		elif a == "YUKIKAZE_DEBUG_RED=1":
			_dbg_red = true
		elif a == "YUKIKAZE_NOCLOUDS=1":
			_noclouds = true
		elif a == "YUKIKAZE_NOSKY=1":
			_nosky = true
	if not _grid_from_arg and env_grid.is_valid_int():
		_grid_n = maxi(16, int(env_grid))
	if _shot_path != "":
		_shot_frames = frames if frames > 0 else SHOT_FRAMES_DEFAULT
		_shot_pending = true

func _build_world() -> void:
	print("[main] stage: terrain begin")
	var t0 := Time.get_ticks_msec()
	var am := TerrainVisual.build_terrain_mesh(_grid_n, R_EXTENT)
	var build_ms := Time.get_ticks_msec() - t0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1, 1)
	mat.vertex_color_use_as_albedo = not _dbg_red       # 上游 vertexColors: true
	if _dbg_red:
		mat.albedo_color = Color(1, 0, 0, 1)
		mat.albedo_texture = null
		mat.emission_enabled = false
	mat.albedo_texture = TerrainVisual.build_detail_texture()   # 上游 map: tex（512² 平铺）
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED if _cull_test else BaseMaterial3D.CULL_BACK
	mat.emission_enabled = true                           # 上游 emissive: 0x0a1a14
	mat.emission = Color(0x0a / 255.0, 0x1a / 255.0, 0x14 / 255.0, 1.0)
	if not _noterrain:
		am.surface_set_material(0, mat)                       # 4.8 实证教训：漏此行 → 默认白材质
		_terrain_mi.mesh = am
	print("[terrain_visual] grid=%d tris=%d verts=%d build_ms=%d" % [
		_grid_n, 2 * _grid_n * _grid_n, (_grid_n + 1) * (_grid_n + 1), build_ms])
	# 天空穹顶 + 云海
	print("[main] stage: sky begin")
	if not _nosky:
		_sky = SkyDomeMod.build_sky_dome()
		add_child(_sky)
	print("[main] stage: sky done (nosky=", _nosky, ")")
	if not _noclouds:
		add_child(SeaCloudsMod.build_sea_clouds())
	print("[main] stage: clouds done (noclouds=", _noclouds, ")")
	if _prodbox:
		var box := MeshInstance3D.new()
		box.name = "ProdBox"
		var bm := BoxMesh.new()
		bm.size = Vector3(400, 400, 400)
		box.mesh = bm
		var bmats := StandardMaterial3D.new()
		bmats.albedo_color = Color(1, 0, 0, 1)
		box.material_override = bmats
		box.position = Vector3(Terrain.AF_X, 1200, Terrain.AF_Z + 800)
		add_child(box)
	# 光照：上游 sun DirectionalLight(白 1.0) @ (-400,900,-600)；hemi 以环境光近似
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.position = Vector3(-400, 900, -600)
	sun.look_at_from_position(Vector3(-400, 900, -600), Vector3.ZERO, Vector3.UP)   # 入树前可用（look_at 需 in-tree）
	sun.light_energy = 1.2
	add_child(sun)
	# 环境：背景色 = 上游 setClearColor(0x103f34)；雾近似线性 Fog(6000,30000)
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0x10 / 255.0, 0x3f / 255.0, 0x34 / 255.0, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR   # 4.8 枚举实证（AMBIENT_SOURCE_BG/COLOR/SKY/DISABLED）
	env.ambient_light_color = Color(0xcf / 255.0, 0xe8 / 255.0, 0xff / 255.0, 1.0)  # hemi 天色 0xcfe8ff
	env.ambient_light_energy = 1.2
	env.fog_enabled = not _fog_off
	env.fog_light_color = env.background_color
	env.fog_density = 0.0001                              # ≈ 线性雾远端 30000（近似，记录）
	we.environment = env
	add_child(we)
	print("[main] stage: env done")

func _place_camera() -> void:
	# 机场锚点上方 600 m、进近端方向 1400 m（P1b 保留）
	_camera.near = 1.0
	_camera.far = 60000.0
	_camera.position = Vector3(Terrain.AF_X, 6000.0, Terrain.AF_Z) if _cam_top else Vector3(Terrain.AF_X, Terrain.af_y + 600.0, Terrain.AF_Z + 1400.0)
	_camera.look_at(Vector3(Terrain.AF_X, Terrain.af_y - 5000.0, Terrain.AF_Z), Vector3.UP) if _cam_top else _camera.look_at(Vector3(Terrain.AF_X, Terrain.af_y, Terrain.AF_Z), Vector3.UP)

func _setup_flight() -> void:
	# P2a-3：player_stub → 真实模型 + 飞行控制状态；InputBus RECON 模式
	var bus := get_node_or_null("/root/InputBus")
	if bus:
		bus.set_mode(bus.Mode.RECON)
	_player = $Player
	_player.set_script(null)                       # 摘除 player_stub（tscn 不变）
	_player.add_child(PlayerModel.build())
	_fc_st = FlightControl.make_initial(
		Vector3(Terrain.AF_X, 10500.0, Terrain.AF_Z), 320.0)
	_chase = ChaseCamera.new()
	# 追尾相机首帧初始化：pos - f×90 + ŷ×26（f=(0,0,-1)）
	_chase.position = _fc_st["pos"] + Vector3(0.0, 26.0, 90.0)

func _setup_combat() -> void:
	_combat = CombatManager.new()
	_combat.name = "CombatManager"
	add_child(_combat)
	# P2c 实证：3800 m 天空穹顶遮挡其外物体（8 组对照）——dummy 默认 3.5 km
	# （穹顶内可见）；YUKIKAZE_DUMMY_DIST 可覆盖（>3800 将被穹顶吞没，记录在案）。
	var _ddist := 3500.0
	for _a in OS.get_cmdline_user_args():
		if _a.begins_with("YUKIKAZE_DUMMY_DIST="):
			_ddist = float(_a.substr("YUKIKAZE_DUMMY_DIST=".length()))
	_combat.setup(Vector3(Terrain.AF_X, 10500.0, Terrain.AF_Z), Vector3(0.0, 0.0, -1.0), _ddist)

func _step_flight(delta: float) -> void:
	if _player == null:
		return
	var held: Dictionary = {}
	var just: Dictionary = {}
	var assist := _assist
	_demo_t += delta
	if _demo == 1:
		held = {"move_pitch_up": _demo_t < 2.0}     # 爬升 2s 后改平（截图展示姿态）
	elif _demo == 2:
		# 战斗演示序列（~180 帧内）：平飞 → 枪爆 1.5-2.0s → 锁定 2.8s → 导弹 3.0s → 热诱弹 3.15s
		if _demo_t >= 1.5 and _demo_t < 2.0:
			held["gun"] = true
		if _demo_t >= 2.8 and not _d2_locked:
			_d2_locked = true
			just["lock_cycle"] = true
		if _demo_t >= 3.0 and not _d2_msl:
			_d2_msl = true
			just["missile"] = true
		if _demo_t >= 3.15 and not _d2_flr:
			_d2_flr = true
			just["flares"] = true
	else:
		var bus := get_node_or_null("/root/InputBus")
		if bus:
			for a in bus.action_mode_table.keys():
				held[a] = bus.is_held(a)
			if bus.just("assist_toggle"):
				_assist = not _assist
			assist = _assist
			for ja in ["missile", "flares", "flares_alt", "lock_cycle"]:
				just[ja] = bus.just(ja)
	# 机炮 = Space 物理键（P1a InputMap 无 space 动作；物理键码与上游 e.code 审计同源）
	held["gun"] = held.get("gun", false) or (
		_demo == 0 and Input.is_physical_key_pressed(KEY_SPACE))
	FlightControl.tick(delta, _fc_st, held, assist)
	if _combat:
		_combat.tick(delta, _fc_st, held, just)
	_player.global_position = _fc_st["pos"]
	_player.global_basis = Basis(_fc_st["quat"])
	var cam_st := {
		"pos": _fc_st["pos"], "quat": _fc_st["quat"], "ab": _fc_st["ab"],
		"boost_t": 0.0, "shake": 0.0, "landscape": false, "huges": [],
	}
	var r: Dictionary = _chase.update(delta, cam_st)
	_camera.global_position = r["position"]
	_camera.global_basis = r["basis"]
	_camera.fov = float(r["fov"])

func _process(delta: float) -> void:
	if _sky:
		SkyDomeMod.update_for_frame(_sky, _camera, delta, _sky_state)
	_step_flight(delta)
	if _shot_pending:
		_shot_frames -= 1
		if _shot_frames <= 0:
			_shot_pending = false
			print("[dbg] dome_pos=", _sky.global_position if _sky else null,
				" cam_pos=", _camera.global_position,
				" terrain_mesh=", _terrain_mi.mesh != null,
				" terrain_mat=", (_terrain_mi.mesh as ArrayMesh).surface_get_material(0) if _terrain_mi.mesh else null)
			await RenderingServer.frame_post_draw
			var vp := get_viewport()
			var tex := vp.get_texture()
			if tex:
				var img := tex.get_image()
				if img:
					img.save_png(_shot_path)
					print("YUKIKAZE_SHOT_SAVED=", _shot_path)
			get_tree().quit(0)