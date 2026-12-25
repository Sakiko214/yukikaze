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
const HudData := preload("res://scripts/hud/hud_data.gd")
const AudioBusMod := preload("res://scripts/audio/audio_bus.gd")
const TitleUI := preload("res://scripts/game/title_ui.gd")
const MissionFlow := preload("res://scripts/game/mission_flow.gd")
const IntegrationGlue := preload("res://scripts/game/integration_glue.gd")
const EnemyManagerCls := preload("res://scripts/game/enemy_manager.gd")
const FafModeCls := preload("res://scripts/game/faf_mode.gd")
const AirfieldModelCls := preload("res://scripts/model/airfield_model.gd")
const JetFlameCls := preload("res://scripts/visual/jet_flame.gd")
const BansheeModelCls := preload("res://scripts/model/banshee_model.gd")
const AwacsModelCls := preload("res://scripts/model/awacs_model.gd")
const B4ModelCls := preload("res://scripts/model/b4_model.gd")
const EnvEventsCls := preload("res://scripts/game/env_events.gd")
const PhotoObsCls := preload("res://scripts/camera/photo_obs.gd")
const AnomalyTutorialCls := preload("res://scripts/game/anomaly_tutorial.gd")
const TouchStickCls := preload("res://scripts/input/touch_stick.gd")
const WorldTextsCls := preload("res://scripts/game/world_texts.gd")
const MouseAimLawCls := preload("res://scripts/game/mouse_aim_law.gd")
const FacilitiesCls := preload("res://scripts/world/facilities.gd")
const TitleUICls := preload("res://scripts/game/title_ui.gd")
const LowSpecCls := preload("res://scripts/game/low_spec.gd")
const EnemyModelCls := preload("res://scripts/model/enemy_model.gd")
# W18：导出 exe 性能钩子——与 tools/perf_harness.gd（yuki-audit 所有，勿改）同构：
# fps = ΔEngine.get_frames_drawn()/Δt（每秒采样，首秒 boot 间隔不计）；primitives =
# 可见 MeshInstance3D 网格三角形和（mesh 级缓存，树内可见上界，无视锥剔除）；
# visible_instances = 可见实例数（draw-call 代理）；nodes = live get_node_count()。
# 采样在 RenderingServer.frame_post_draw 之后（ledger W18 风险注）。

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
# 低配模式（LowSpecMode 配置半 d4ddd6f；应用半 = 本文件）：
#   YUKIKAZE_LOWSPEC=1/true → content_scale 0.6 / terrain 65 / perfLevel floor 1 /
#   cull 15km / LOD 粗一档；缺省 → W16a/W16b 基线（行为与现状逐位一致）。
var _lowspec_cfg: Dictionary = {}
var _lowspec_active := false
var _lowspec_perf_floor := 0
var _lowspec_cull := 20000.0
var _lowspec_lod_bias := 0
var _demo := 0                           # 1=飞行演示；2=战斗演示（枪/锁/弹/热诱弹脚本序列）
var _demo_t := 0.0
var _d2_locked := false
var _d2_msl := false
var _d2_flr := false
var _combat: Node
var _hud: CanvasLayer                 # HudPanel（自身即 CanvasLayer）
var _audio: Node                      # audio_bus 实例
var _overlay: CanvasLayer             # TacticalOverlay（U6）
var _gtime := 0.0
var _gload := 1.0
var _muted := false
var _prev_agl := 0.0
var _last_bullets := 0
var _last_missiles := 0
var _last_hud: Dictionary = {}
var _shot_sfx_cd := 0.0
var _lock_prev := false
var _phase := "title"
var _mf_state: Dictionary = {}
var _title: Node
var _glue
var _em: Node
var _game_built := false
var _demo4_started := false
var _demo4_aimed := false
var _confirm_done := false
func _damage_player(dmg: float) -> void:
	var p: Dictionary = _combat.st["player"]
	var sh := float(p.get("shield", 0.0))
	if sh > 0.0:
		p["shield"] = maxf(0.0, sh - dmg)
		dmg = maxf(0.0, dmg - sh)
	p["hp"] = float(p.get("hp", 100.0)) - dmg

func _audio_triggers(delta: float) -> void:
	for k in _audio_cds.keys():
		_audio_cds[k] = float(_audio_cds[k]) - delta
	var pp: Dictionary = _combat.st["player"]
	var ppos := Vector3(float(pp.get("x", 0.0)), float(pp.get("y", 0.0)), float(pp.get("z", 0.0)))
	for e_v in _combat.st.get("enemies", []):
		var e: Dictionary = e_v
		if str(e.get("type", "")) == "missile" and bool(e.get("alive", true)):
			var ep := Vector3(float(e.get("x", 0.0)), float(e.get("y", 0.0)), float(e.get("z", 0.0)))
			if ep.distance_to(ppos) < 2500.0 and float(_audio_cds["msl_pulse"]) <= 0.0:
				_audio_cds["msl_pulse"] = 0.55
				_audio.play("msl_pulse")
			break
	if _glue != null and _glue.banshee != null and not _glue.banshee.current.is_empty():
		if float(_audio_cds["banshee_rumble"]) <= 0.0:
			_audio_cds["banshee_rumble"] = 2.5
			_audio.play("banshee_rumble")
	if _em != null:
		for e_v in _em.st.get("enemies", []):
			var e: Dictionary = e_v
			if e.get("beam", null) != null and float(e.get("laserT", 0.0)) > 0.0:
				if float(_audio_cds["laser_hum"]) <= 0.0:
					_audio_cds["laser_hum"] = 0.2
					_audio.play("laser_hum")
				break

var _clouds_root: Node3D
var _af_root: Node3D
var _ban_visual: Node3D
var _audio_cds: Dictionary = {"msl_pulse": 0.0, "banshee_rumble": 0.0, "laser_hum": 0.0}
var _flame_p: Dictionary = {}
var _flame_b4: Dictionary = {}
var _flame_enemy: Dictionary = {}      # vid → flame ref
var _fps_avg := 60.0
var _awacs_node: Node3D
var _b4_node: Node3D
var _awacs_radar: Node3D
var _photo = null
var _tut = null
var _touch = null
var _touch_origin := Vector2.ZERO
var _touch_vec := Vector2.ZERO
var _touch_stick_idx := -1      # W23：摇杆指针索引——drag 仅认该索引；释放归零
var _pause_layer: CanvasLayer
var _anom_nodes: Dictionary = {}
var _road_node: Node3D
var _perf_active := false
var _perf_mode := ""
var _perf_seconds := 10.0
var _perf_out := ""
var _perf_t := 0.0
var _perf_acc := 0.0
var _perf_last_fd := -1.0
var _perf_samples: Array = []
var _perf_mesh_cache: Dictionary = {}
var _perf_sampling := false

var _fac_root: Node3D
var _mouse_delta := Vector2.ZERO
var _mouse_click := false
var _mouse_fire_held := false          # 左键机炮 held（上游 fireHeld，6538/6759）
var _mouse_lock_test_override := -1    # 测试 seam：-1 = 跟随引擎 mouse_mode（headless 写不入）
var _win_size_saved := Vector2i.ZERO
var _win_pos_saved := Vector2i.ZERO
var _full_arg := false
var _relock_count := 0
var _resize_arg := ""
var _resize_done := false
var _perf_enabled_arg := false
var _perf_mode_arg := ""
var _perf_seconds_arg := ""
var _perf_out_arg := ""
var _respawn_pending := false
var _respawn_t := 0.0
var _prev_dying: Dictionary = {}
var _dead_prev := false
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
	# W-flow-seam：reload_current_scene（主菜单）后 InputBus 为 autoload 存活——
	# 清上一轮 held/just 残留（press_counts 为度量，按 bus 契约不清）。
	var bus0 := get_node_or_null("/root/InputBus")
	if bus0:
		bus0.clear_all_state()
	# W-flow-seam：嵌入/测试上下文（root.add_child）引擎不设 current_scene——
	# reload_current_scene（主菜单缝）报 null；真机启动流为幂等赋值。
	get_tree().current_scene = self
	# 低配模式应用（handoff 步骤 1-3）：配置读取 → viewport 缩放 → terrain 网格喂入。
	# 基线（LOWSPEC 缺省）：cfg 全默认值 → viewport 不触碰、grid_env 不变 → 行为逐位同现状。
	_lowspec_cfg = LowSpecCls.from_env()
	_lowspec_active = int(_lowspec_cfg.get("content_scale_mode", 0)) == 2 \
		or int(_lowspec_cfg.get("terrain_grid", GRID_DEFAULT)) != GRID_DEFAULT \
		or int(_lowspec_cfg.get("perf_level_target", 0)) >= 1 \
		or float(_lowspec_cfg.get("cull_dist_scale", 1.0)) < 1.0 \
		or int(_lowspec_cfg.get("lod_bias", 0)) >= 1
	_lowspec_perf_floor = int(_lowspec_cfg.get("perf_level_target", 0))
	_lowspec_cull = LowSpecCls.cull_dist(_lowspec_cfg)
	_lowspec_lod_bias = int(_lowspec_cfg.get("lod_bias", 0))
	if int(_lowspec_cfg.get("content_scale_mode", 0)) == 2:
		var root_w := get_tree().root
		var ws := DisplayServer.window_get_size()
		var lsf := float(_lowspec_cfg.get("content_scale_factor", 1.0))
		root_w.content_scale_mode = 2          # CONTENT_SCALE_MODE_VIEWPORT（a9a593c 实证枚举）
		root_w.content_scale_factor = lsf
		root_w.content_scale_size = Vector2i(int(float(ws.x) * lsf), int(float(ws.y) * lsf))
	var grid_env := OS.get_environment("YUKIKAZE_TERRAIN_GRID")
	if grid_env == "" and int(_lowspec_cfg.get("terrain_grid", GRID_DEFAULT)) != GRID_DEFAULT:
		grid_env = str(int(_lowspec_cfg.get("terrain_grid", GRID_DEFAULT)))
	_parse_shot_args(OS.get_cmdline_user_args(), grid_env)
	_setup_title()
	if _perf_enabled_arg or OS.get_environment("YUKIKAZE_PERF") == "1":
		_perf_active = true
		_perf_mode = _perf_mode_arg if _perf_mode_arg != "" \
			else OS.get_environment("YUKIKAZE_PERF_MODE")
		var ps2 := OS.get_environment("YUKIKAZE_PERF_SECONDS")
		if _perf_seconds_arg != "":
			_perf_seconds = float(_perf_seconds_arg)
		elif ps2 != "":
			_perf_seconds = float(ps2)
		_perf_out = _perf_out_arg
		if _perf_out == "":
			_perf_out = OS.get_environment("YUKIKAZE_PERF_OUT")
		if _perf_out == "":
			var td := OS.get_environment("TEMP")
			_perf_out = (td if td != "" else "user://").path_join(
				"perf_%s.json" % (_perf_mode if _perf_mode != "" else "game"))
		if _perf_mode != "" and _perf_mode != "title":
			call_deferred("_perf_start_mode")
	_boot_apply_resolution()
	if _full_arg or OS.get_environment("YUKIKAZE_FULL") == "1":
		_win_size_saved = DisplayServer.window_get_size()
		_win_pos_saved = DisplayServer.window_get_position()
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		get_viewport().content_scale_mode = \
			Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		get_viewport().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	if _demo == 1 or _demo == 2 or _demo == 3:
		_on_mode_start("recon", false)      # DEMO 1/2/3：直入 recon（标题跳过）

func _perf_start_mode() -> void:
	_on_mode_start(_perf_mode, _perf_mode == "banshee")

## W18：每秒采样（frame_post_draw 后）；满 _perf_seconds 写 JSON 并 quit。
func _perf_tick(delta: float) -> void:
	if not _perf_active or _perf_sampling:
		return
	_perf_t += delta
	_perf_acc += delta
	if _perf_acc < 1.0:
		return
	_perf_sampling = true
	var interval := _perf_acc
	_perf_acc = 0.0
	await RenderingServer.frame_post_draw
	var fd := float(Engine.get_frames_drawn())
	if _perf_last_fd >= 0.0 and interval > 0.0:
		var vs := _perf_visible_stats()
		_perf_samples.append({
			"fps": (fd - _perf_last_fd) / interval,
			"prim": float(vs[0]), "vis": float(vs[1]),
			"nodes": float(get_tree().get_node_count()),
		})
	_perf_last_fd = fd
	_perf_sampling = false
	if _perf_t >= _perf_seconds and _perf_samples.size() > 0:
		_perf_emit()

func _perf_mesh_tris(mi: MeshInstance3D) -> int:
	var key := mi.get_instance_id()
	if _perf_mesh_cache.has(key):
		return int(_perf_mesh_cache[key])
	var total := 0
	var mesh := mi.mesh
	if mesh != null:
		for si in mesh.get_surface_count():
			total += int(mesh.surface_get_array_len(si) / 3)
	_perf_mesh_cache[key] = total
	return total

func _perf_visible_stats() -> Array:
	var tris := 0
	var n := 0
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi: MeshInstance3D = cur
			if mi.visible and mi.is_visible_in_tree():
				tris += _perf_mesh_tris(mi)
				n += 1
		for c in cur.get_children():
			stack.append(c)
	return [tris, n]

func _perf_emit() -> void:
	var fps_a: Array = []
	var prim_a: Array = []
	var vis_a: Array = []
	var nodes_a: Array = []
	for smp in _perf_samples:
		var sd: Dictionary = smp
		fps_a.append(float(sd.get("fps", 0.0)))
		prim_a.append(float(sd.get("prim", 0.0)))
		vis_a.append(float(sd.get("vis", 0.0)))
		nodes_a.append(float(sd.get("nodes", 0.0)))
	fps_a.sort()
	var n: int = fps_a.size()
	var p95: float = fps_a[maxi(0, mini(n - 1, int(0.95 * float(n - 1))))] if n > 0 else 0.0
	var out := {
		"mode": _perf_mode if _perf_mode != "" else str(_mf_state.get("mode", "game")),
		"seconds": _perf_seconds,
		"fps_avg": _perf_avg(fps_a), "fps_min": fps_a[0] if n > 0 else 0.0,
		"fps_p95": p95,
		"primitives_avg": _perf_avg(prim_a),
		"nodes_avg": _perf_avg(nodes_a),
		"objects_avg": 0.0,
		"draw_calls_avg": 0.0,
		"visible_instances_avg": _perf_avg(vis_a),
		"monitors_stale": ["TIME_FPS", "RENDER_TOTAL_PRIMITIVES_IN_FRAME",
			"RENDER_TOTAL_DRAW_CALLS_IN_FRAME", "OBJECT_COUNT"],
		"notes": "W18 in-main hook (main.gd): same schema as tools/perf_harness.gd; "
			+ "fps self-measured from frames_drawn deltas; primitives = visible-mesh "
			+ "triangle sum (tree-visible upper bound); samples post frame_post_draw.",
	}
	var f := FileAccess.open(_perf_out, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out))
		f.close()
	print("[perf] wrote ", _perf_out, " fps_avg=", str(out["fps_avg"]))
	get_tree().quit(0)

static func _perf_avg(a: Array) -> float:
	var s := 0.0
	for v in a:
		s += float(v)
	return s / float(a.size()) if a.size() > 0 else 0.0      # DEMO 1/2/3：直入 recon（标题跳过）

## 参数解析（纯函数化以便 scene_test 注入伪参数）。
func _parse_shot_args(args: PackedStringArray, env_grid: String) -> void:
	var frames := -1
	for a in args:
		if a.begins_with("YUKIKAZE_SHOT="):
			_shot_path = a.substr("YUKIKAZE_SHOT=".length())
		elif a.begins_with("YUKIKAZE_RESIZE="):
			_resize_arg = a.substr("YUKIKAZE_RESIZE=".length())
		elif a.begins_with("YUKIKAZE_FULL="):
			_full_arg = a.substr("YUKIKAZE_FULL=".length()) == "1"
		elif a.begins_with("YUKIKAZE_PERF="):
			_perf_enabled_arg = a.substr("YUKIKAZE_PERF=".length()) == "1"
		elif a.begins_with("YUKIKAZE_PERF_MODE="):
			_perf_mode_arg = a.substr("YUKIKAZE_PERF_MODE=".length())
		elif a.begins_with("YUKIKAZE_PERF_SECONDS="):
			_perf_seconds_arg = a.substr("YUKIKAZE_PERF_SECONDS=".length())
		elif a.begins_with("YUKIKAZE_PERF_OUT="):
			_perf_out_arg = a.substr("YUKIKAZE_PERF_OUT=".length())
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

func _setup_title() -> void:
	# CanvasLayer 包装：Control 锚点以视口为参照（Node3D 父级下锚点失效实证——
	# 嵌入布局曾挤到左上角）；CanvasLayer 子 Control 按视口坐标布局。
	var layer := CanvasLayer.new()
	layer.name = "TitleLayer"
	add_child(layer)
	_title = TitleUI.new()
	_title.name = "TitleUI"
	layer.add_child(_title)
	_title.set("_shot_pending", false)      # 嵌入时截图钩子归 main（standalone 预览仍归 title_ui）
	_title.mode_start.connect(_on_mode_start)
	_title.opts_changed.connect(_on_title_opts)
	# CanvasLayer 父级下 Control 锚点退化（size 0 → 子 PRESET_CENTER 挤到左上，实证）——
	# 显式 TOP_LEFT 锚 + 视口尺寸 rect + resize 跟随（title_ui.gd 只读，从 main 侧修）。
	_title.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_title.position = Vector2.ZERO
	_title.size = get_viewport().get_visible_rect().size
	get_viewport().size_changed.connect(func():
		_title.position = Vector2.ZERO
		_title.size = get_viewport().get_visible_rect().size)

func _on_mode_start(mode: String, banshee: bool) -> void:
	if _game_built:
		return
	_mf_state = MissionFlow.make_state()
	MissionFlow.start_game(_mf_state, mode, banshee)
	# W-title-routing：标题选项注入 game_opts（sens/vol/diff/hud/invert_y）——
	# 此前 _on_title_opts 只应用分辨率，其余键 live 死（game_opts 恒默认值）。
	var topts: Dictionary = TitleUICls.opts_load()
	var gopt: Dictionary = _mf_state.get("game_opts", {})
	for ok in ["sens", "vol", "diff", "hud", "invert_y"]:
		gopt[ok] = topts.get(ok, gopt.get(ok))
	_mf_state["game_opts"] = gopt
	_mf_state["hud_visible"] = bool(gopt.get("hud", true))
	_consume_mf_events()
	_build_world()
	_setup_flight()
	_setup_combat()
	_combat.st["diff_mul"] = MissionFlow.diff_mul(_mf_state)   # 敌伤系数（上游 diffMul 8710）
	_setup_hud()
	_setup_audio()
	_setup_overlay()
	_setup_glue()
	if mode == "faf":
		# W5：FAF 入口——glue.start_faf + 机场视觉（airfield_model @16ae90d）
		var bus_faf := get_node_or_null("/root/InputBus")
		if bus_faf:
			bus_faf.set_mode(bus_faf.Mode.FAF)   # 模式门：FAF-only 动作（free_look/mouse_aim）生效，
			# RECON-only（pod/yuki/b4/autorun/rescue/flares_alt）关闭（上游 6568 V/G/B 禁用）
		var fevs: Array = _glue.start_faf(_combat.st, _mf_state)
		_af_root = AirfieldModelCls.build_airfield()
		add_child(_af_root)
		AirfieldModelCls.sync_root_to_airport(_af_root, _combat.st["airport"])
		_glue.register_visual(_af_root)
		for f_v in fevs:
			var fe: Dictionary = f_v
			if str(fe.get("kind", "")) == "radio":
				_push_comm("塔台", str(fe.get("text", "")), "chat")
	# W11：教程 arm（锁存位单次会话；faF 含靶机 spawn）
	if _tut != null:
		_photo_events(_tut.tutorial_arm(_combat.st, mode))
	_place_camera()
	_game_built = true
	_phase = "game"
	if _title != null:
		_title.visible = false

## W10/W13/W14 输入：P/O/T 相机模式、K 截图、ESC 暂停、触摸摇杆/开火区。
## Windows UX：焦点丢失（Alt-Tab/最小化遮挡）→ 释放指针锁；杆量由 pointerlock_law
## 次帧归零（防粘杆）；重锁循上游 5854 点击条件（_mouse_aim_tick 内 pointerlock_law）。
## 音频决策：最小化/遮挡时 Godot _process 与音频继续（与上游窗口化游戏语义一致——
## 渲染停、模拟与声音不停）；文档化选择，不做额外暂停。
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		pass   # 重锁经点击条件，不在焦点事件里强制

func _unhandled_input(event: InputEvent) -> void:
	if _game_built and event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_P:
				if _photo != null:
					_photo_events(_photo.toggle_photo(_combat.st, _photo_cam()))
			KEY_O:
				if _photo != null:
					_photo_events(_photo.toggle_obs(_combat.st, _photo_cam()))
			KEY_T:
				if _photo != null:
					_photo_events(_photo.toggle_tgt(_combat.st, _photo_cam()))
			KEY_K:
				if _photo != null:
					_photo_events(_photo.key_k(_combat.st))
			KEY_ESCAPE:
				MissionFlow.toggle_pause(_mf_state)
				_consume_mf_events()
			KEY_F:
				_mouse_aim_toggle()
			KEY_F11:
				_toggle_fullscreen()          # Windows QoL：全屏切换
			KEY_ENTER:
				if event.alt_pressed:
					_toggle_fullscreen()      # Alt+Enter 同效
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse_delta += event.relative
	if event is InputEventMouseButton:
		if event.pressed:
			match event.button_index:
				MOUSE_BUTTON_LEFT:
					_mouse_click = true          # FAF 重锁律喂入（上游 5854 点击条件，不变）
					if _phase == "game":
						var mstr := str(_mf_state.get("mode", ""))
						if mstr == "faf":
							if _mouse_locked():
								_mouse_fire_held = true   # 锁定下左键机炮（上游 6649/12379）
							# 未锁定：第一击只锁定（pointerlock_law 消费 _mouse_click）
						else:
							_mouse_fire_held = true       # recon 左键机炮（上游 12384）
				MOUSE_BUTTON_RIGHT:
					if _phase == "game":
						var mstr_r := str(_mf_state.get("mode", ""))
						if mstr_r == "faf":
							if _photo != null and bool(_photo.tgt_on):
								# 上游 tgtCamForceOff('开镜')：互斥退出目标追踪
								_photo_events(_photo.toggle_tgt(_combat.st, _photo_cam()))
							if _glue != null:
								_glue.faf_state["fafZoomHeld"] = true   # 右键开镜（上游 6650/12381）
							if _combat != null:
								_combat.st["faf_zoom_held"] = true      # HUD zoom 旗镜像（hud_data 432）
						elif mstr_r == "recon":
							if _combat != null:
								_combat.fire_missile_now()             # 右键导弹（上游 6654/12385）
				MOUSE_BUTTON_WHEEL_UP:
					_pod_wheel(false)
				MOUSE_BUTTON_WHEEL_DOWN:
					_pod_wheel(true)
		else:
			match event.button_index:
				MOUSE_BUTTON_LEFT:
					_mouse_fire_held = false
				MOUSE_BUTTON_RIGHT:
					if _glue != null:
						_glue.faf_state["fafZoomHeld"] = false         # 开镜松开（上游 6658/12408）
					if _combat != null:
						_combat.st["faf_zoom_held"] = false
	if event is InputEventScreenTouch:
		var ev_t: InputEventScreenTouch = event
		var vw := get_viewport().get_visible_rect().size.x
		if ev_t.pressed:
			if ev_t.position.x < vw * 0.45:
				_touch_origin = ev_t.position      # 左 45% = 虚拟摇杆原点
				_touch_stick_idx = ev_t.index
			elif _touch != null:
				_touch.pointer_down(ev_t.index)    # 右侧 = 开火区（多指集合）
		else:
			if _touch != null:
				_touch.pointer_up(ev_t.index)
			if ev_t.index == _touch_stick_idx:
				# W23(b)：摇杆释放 → 杆量归零（held 键随之解除）
				_touch_vec = Vector2.ZERO
				_touch_stick_idx = -1
	if event is InputEventScreenDrag and _touch != null:
		var ev_d: InputEventScreenDrag = event
		# W23(e)：仅摇杆指针的 drag 驱动杆量；其他区域 drag 不动杆
		if ev_d.index == _touch_stick_idx:
			_touch_vec = _touch.stick_vector(ev_d.position - _touch_origin)

## Windows QoL：标题分辨率选择器接线——启动帧前应用存储分辨率；
## opts_changed 即时应用（窗口态立即 set_size；全屏态挂起至退出全屏还原）。
## 与 F11/Alt+Enter（模式）及 low-spec content_scale（内容光栅缩放）正交无冲突。
func _boot_apply_resolution() -> void:
	_apply_title_resolution(int(TitleUICls.opts_load().get("res", 0)))

func _apply_title_resolution(i: int) -> void:
	if i < 0 or i >= TitleUICls.RES_SIZES.size():
		return
	var sz: Vector2i = TitleUICls.RES_SIZES[i]
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		# 全屏中：挂起——退出全屏时 _toggle_fullscreen 还原此尺寸
		_win_size_saved = sz
	elif DisplayServer.window_get_size() != sz:
		DisplayServer.window_set_size(sz)

func _on_title_opts(o: Dictionary) -> void:
	_apply_title_resolution(int(o.get("res", 0)))
	# W-title-routing：标题期 live 应用（音量/ HUD 显隐；diff/sens/invert 经 opts_load 入 game_opts）
	if _audio != null:
		_audio.set_master_vol(float(o.get("vol", 0.6)), 0.2)
	if _hud != null:
		_hud.visible = bool(o.get("hud", true))

## Windows QoL：F11 / Alt+Enter 全屏切换（记住窗口尺寸/位置以便还原）。
func _toggle_fullscreen() -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		if _win_size_saved != Vector2i.ZERO:
			DisplayServer.window_set_size(_win_size_saved)
			DisplayServer.window_set_position(_win_pos_saved)
		# Windows QoL：窗口态回 stretch 中性（TL-baseline 基线契约）
		get_viewport().content_scale_mode = \
			Window.CONTENT_SCALE_MODE_DISABLED
	else:
		_win_size_saved = DisplayServer.window_get_size()
		_win_pos_saved = DisplayServer.window_get_position()
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		# Windows QoL：全屏下 UI 按 canvas_items stretch 随分辨率缩放
		# （project.godot 保持 stretch 中性以免扰动低配基线测试）
		get_viewport().content_scale_mode = \
			Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		get_viewport().content_scale_aspect = \
			Window.CONTENT_SCALE_ASPECT_KEEP

## W13：暂停覆盖层（上游 pause UI：继续/主菜单）。
func _build_pause_ui() -> void:
	_pause_layer = CanvasLayer.new()
	_pause_layer.name = "PauseLayer"
	_pause_layer.visible = false
	add_child(_pause_layer)
	var c := Control.new()
	c.position = Vector2.ZERO
	c.size = get_viewport().get_visible_rect().size
	_pause_layer.add_child(c)
	var center := CenterContainer.new()
	center.position = Vector2.ZERO
	center.size = c.size
	c.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	panel.add_child(vbox)
	var title := Label.new()
	title.text = "暂停 // PAUSED"
	vbox.add_child(title)
	var b_resume := Button.new()
	b_resume.text = "继续"
	b_resume.pressed.connect(_resume_from_pause)
	vbox.add_child(b_resume)
	var b_menu := Button.new()
	b_menu.text = "主菜单"
	b_menu.pressed.connect(_to_title)
	vbox.add_child(b_menu)

func _resume_from_pause() -> void:
	MissionFlow.toggle_pause(_mf_state)
	_consume_mf_events()

func _to_title() -> void:
	get_tree().reload_current_scene()

## G4：F 键切换鼠标瞄准（上游 5733-5736）+ 指针锁定请求。
func _mouse_aim_toggle() -> void:
	var ev: Dictionary = MouseAimLawCls.toggle_mouse_aim(_mf_state)
	_push_comm("SYS", str(ev.get("text", "")), "info")
	if bool(ev.get("request_pointer_lock", false)):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

## G4：frozen 集状态镜像——law 契约键（photo_cam/obs_cam/tgt_cam/pod.cam/faf_look）
## 由表现层状态每帧同步。
func _sync_mouse_aim_state() -> void:
	if _photo != null:
		_mf_state["photo_cam"] = {"on": bool(_photo.photo_on)}
		_mf_state["obs_cam"] = {"on": bool(_photo.obs_on)}
		_mf_state["tgt_cam"] = {"on": bool(_photo.tgt_on)}
	else:
		_mf_state["photo_cam"] = {"on": false}
		_mf_state["obs_cam"] = {"on": false}
		_mf_state["tgt_cam"] = {"on": false}
	_mf_state["pod"] = {"cam": bool(_mf_state.get("pod", {}).get("cam", false))} \
		if _mf_state.has("pod") else {"cam": false}
	var flk: Dictionary = _mf_state.get("fafLook", {"on": false, "yaw": 0.0, "pitch": 0.0})
	_mf_state["faf_look"] = flk

## 指针锁定读取（测试 seam 可覆盖；headless 下 mouse_mode 写不入引擎）。
func _mouse_locked() -> bool:
	if _mouse_lock_test_override >= 0:
		return _mouse_lock_test_override == Input.MOUSE_MODE_CAPTURED
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

## 吊舱滚轮 FOV（上游 12414-12416：pod.cam ∧ playing → fov ±3 clamp 24-45）。
func _pod_wheel(scroll_down: bool) -> void:
	if _phase != "game" or _glue == null or _glue.pod == null:
		return
	if bool(_glue.pod.get("on")):
		_glue.pod.zoom_wheel(scroll_down)

## G4：鼠标飞行律消费（FAF ∧ playing ∧ 指针锁定；frozen 集门控）。
func _mouse_aim_tick(delta: float) -> void:
	if _glue == null or not bool(_glue.faf_active):
		return
	_sync_mouse_aim_state()
	var locked := _mouse_locked()
	var ev: Dictionary = MouseAimLawCls.apply_mouse_aim(_mf_state, _mouse_delta,
		locked, str(_mf_state.get("mode", "")), str(_mf_state.get("state", "")))
	_mouse_delta = Vector2.ZERO
	var ple: Dictionary = MouseAimLawCls.pointerlock_law(_mf_state, locked,
		false, _mouse_click, str(_mf_state.get("mode", "")), str(_mf_state.get("state", "")))
	_mouse_click = false
	if not str(ple.get("text", "")).is_empty():
		_push_comm("SYS", str(ple.get("text", "")), "info")
	if bool(ple.get("request_lock", false)):
		_relock_count += 1          # 可测试钩子：headless -s 下 mouse_mode 读取为空操作
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## G4：通讯通道统一出口——radio.push + 屏幕空间文字（上游 addTextP 同位）。
func _push_comm(callsign: String, text: String, kind: String) -> void:
	_combat.radio.push(callsign, text, kind)
	WorldTextsCls.produce_screen_text(_combat.st, text)

## W10：PhotoObs 相机字典（pos/quat/fov）取自当前相机。
func _photo_cam() -> Dictionary:
	return {
		"pos": _camera.global_position,
		"quat": _camera.global_basis.get_rotation_quaternion(),
		"fov": _camera.fov,
	}

## W10/W11 事件消费：text→world_texts / radio→comm / sfx→audio /
## screenshot_request→Temp PNG / anomaly_visual・road_anchor_visual→节点 /
## tutorial_target_spawn→敌池 + 通讯 / tutorial_target_exit→通讯。
func _photo_events(evs: Array) -> void:
	for e_v in evs:
		var e: Dictionary = e_v
		match str(e.get("kind", "")):
			"text":
				var pp: Dictionary = _combat.st["player"]
				_combat.st["texts"].append({
					"kind": "world", "t": 0.0,
					"str": str(e.get("text", "")), "life": 1.0,
					"color": str(e.get("color", "cyan")),
					"x": float(pp.get("x", 0.0)), "y": float(pp.get("y", 0.0)) + 260.0,
					"z": float(pp.get("z", 0.0))})
			"radio":
				_push_comm(str(e.get("callsign", "WSO")),
					str(e.get("text", "")), str(e.get("radio_kind", "chat")))
			"sfx":
				_audio.play(str(e.get("name", "lock")))
			"screenshot_request":
				_photo_screenshot()
			"anomaly_visual":
				var nid: int = int(e.get("id", 0))
				if not _anom_nodes.has(nid):
					var mi := MeshInstance3D.new()
					var sm := SphereMesh.new()
					sm.radius = 140.0
					sm.height = 280.0
					var mm := StandardMaterial3D.new()
					mm.albedo_color = Color(0.55, 0.85, 1.0)
					mm.emission_enabled = true
					mm.emission = Color(0.3, 0.7, 1.0)
					mi.mesh = sm
					mi.material_override = mm
					add_child(mi)
					if _glue != null:
						_glue.register_visual(mi)
					_anom_nodes[nid] = mi
				var an: MeshInstance3D = _anom_nodes[nid]
				var ap: Vector3 = e.get("pos", an.global_position)
				an.global_position = ap
				an.rotation = Vector3(float(e.get("rot_x", 0.0)),
					float(e.get("rot_y", 0.0)), 0.0)
			"road_anchor_visual":
				if _road_node == null:
					_road_node = MeshInstance3D.new()
					add_child(_road_node)
				_road_node.rotation.y = float(e.get("rot_y", 0.0))
			"tutorial_target_spawn":
				var spec: Dictionary = e.get("spec", {})
				if not spec.is_empty():
					_combat.st["enemies"].append(spec)
					_push_comm("WSO", "教程靶机出现 // 击落或等待离场", "chat")
			"tutorial_target_exit":
				_push_comm("WSO", "教程靶机离场 // %s" % str(e.get("reason", "")),
					"chat")

func _photo_screenshot() -> void:
	var tdir := OS.get_environment("TEMP")
	if tdir == "":
		tdir = "C:/Users/S3743/AppData/Local/Temp"
	var path := tdir.path_join("yukikaze_photo_%d.png" % int(Time.get_ticks_msec()))
	await RenderingServer.frame_post_draw
	var vp := get_viewport()
	if vp == null:
		return
	var tex := vp.get_texture()
	if tex != null:
		var img := tex.get_image()
		if img != null:
			img.save_png(path)
	print("[photo] saved ", path)

## W9：AWACS/B4 支援机视觉——spawn 事件实例化 + 回绕注册；雷达旋转与
## B4 跟随在 _p2d_post_tick 逐帧执行（上游 6852 rotation.y += 0.5·dt）。
func _spawn_support(what: String) -> void:
	var pp: Vector3 = _fc_st.get("pos", Vector3.ZERO)
	if what == "awacs":
		if _awacs_node == null:
			_awacs_node = AwacsModelCls.build_awacs()
			_awacs_node.global_position = Vector3(pp.x - 2600.0, pp.y + 900.0, pp.z + 2400.0)
			add_child(_awacs_node)
			if _glue != null:
				_glue.register_visual(_awacs_node)
	elif what == "b4":
		if _b4_node == null:
			_b4_node = B4ModelCls.build_b4()
			add_child(_b4_node)
			if _glue != null:
				_glue.register_visual(_b4_node)
			_flame_b4 = JetFlameCls.attach_flame(_b4_node, JetFlameCls.NOZZLES_YUKI,
				"faf", 1.6, 1.0, 0.7)

func _consume_mf_events() -> void:
	for e_v in _mf_state["events"]:
		var e: Dictionary = e_v
		match str(e.get("t", "")):
			"set_master_vol":
				if _audio != null:
					_audio.set_master_vol(float(e.get("v", 0.6)), float(e.get("ramp", 0.4)))
			"exit_pointer_lock":
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			"spawn":
				_spawn_support(str(e.get("what", "")))
			"screen":
				if _pause_layer != null:
					_pause_layer.visible = str(e.get("screen", "")) == "pause"
			_:
				pass

func _setup_glue() -> void:
	_glue = IntegrationGlue.new()
	_glue.start_recon(_combat.st)
	_glue.mf = _mf_state
	# W10/W11/W14：相机模式 / 教程 / 触摸 实例
	_photo = PhotoObsCls.new()
	_photo.reset_for_game()
	_tut = AnomalyTutorialCls.new()
	_tut.reset_for_game(_mf_state)
	_touch = TouchStickCls.new()
	_build_pause_ui()
	_em = EnemyManagerCls.new()
	_em.name = "EnemyManager"
	_em.attach_state(_combat.st)
	var tf := func(x: float, z: float) -> float:
		return Terrain.terrain_height_at(x, z)
	_em.set_terrain(tf)
	add_child(_em)
	_glue.em = _em
	# W16b：设施视觉合并 builder（7907b4d）——每设施一个 bucket 合并网格
	# （替代内联 per-facility BoxMesh 循环）；root 注册随移；逐帧存活/距离剔除。
	_fac_root = FacilitiesCls.build_facility_visuals(_glue.fac_data.get("facilities", []))
	add_child(_fac_root)
	_glue.register_visual(_fac_root)
	if _clouds_root != null:
		for c_v in _clouds_root.get_children():
			var c: Node3D = c_v
			_glue.register_visual(c)
			var st_clouds: Array = _combat.st.get("sea_clouds", [])
			st_clouds.append({"x": c.global_position.x, "z": c.global_position.z})

func _capture_shot() -> void:
	await RenderingServer.frame_post_draw
	var vp := get_viewport()
	if vp == null:
		get_tree().quit(0)
		return
	var tex := vp.get_texture()
	if tex != null:
		var img := tex.get_image()
		if img != null:
			img.save_png(_shot_path)
			print("YUKIKAZE_SHOT_SAVED=", _shot_path)
	get_tree().quit(0)

func _demo4_script(delta: float) -> void:
	# t>=2.5：吊舱开 + 脚本靶 + 锥对准；确认时刻 → 截图 + quit（task：scan-confirm moment）
	if _demo_t < 2.5 or _confirm_done or _glue == null:
		return
	if not _demo4_aimed:
		_demo4_aimed = true
		if _glue.pod != null and not _glue.pod.on:
			_glue.pod.toggle_pod()
		_glue.spawn_demo_enemy(_fc_st)
	var de: Dictionary = _glue.demo_enemy
	if not de.is_empty():
		var q: Quaternion = _fc_st["quat"]
		var f: Vector3 = q * Vector3(0.0, 0.0, -1.0)
		var p: Vector3 = _fc_st["pos"]
		_glue.pod.auto_aim(Vector3(float(de["x"]), float(de["y"]), float(de["z"])), p, f)
	if _demo_t >= 8.0:
		get_tree().quit(0)

func _on_scan_confirm(gt: Dictionary) -> void:
	if not bool(gt.get("confirm", false)) or _confirm_done:
		return
	_confirm_done = true
	var intel: Dictionary = gt.get("intel", {})
	if _combat != null and _combat.radio != null:
		var rd: Dictionary = intel.get("radio", {})
		if not rd.is_empty():
			_push_comm(str(rd.get("callsign", "WSO")), str(rd.get("text", "")), str(rd.get("kind", "chat")))
	_mf_state["score"] = int(_mf_state.get("score", 0)) + int(intel.get("score_add", 0))
	print("[demo4] SCAN CONFIRM ", str(intel.get("label", "")), " score+", int(intel.get("score_add", 0)))
	if _shot_path != "":
		_capture_shot()
	else:
		get_tree().quit(0)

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
		for _a in OS.get_cmdline_user_args():
			if _a.begins_with("YUKIKAZE_DOME_R="):
				var dr := float(_a.substr("YUKIKAZE_DOME_R=".length()))
				var sm3 := SphereMesh.new()
				sm3.radius = dr
				sm3.height = dr * 2.0
				sm3.rings = 20
				sm3.radial_segments = 32
				_sky.mesh = sm3
		add_child(_sky)
	print("[main] stage: sky done (nosky=", _nosky, ")")
	if not _noclouds:
		_clouds_root = SeaCloudsMod.build_sea_clouds()
		add_child(_clouds_root)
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
	# P2d 雾核对：上游 RECON 线性雾 Fog(0x103f34, 12000, 65000)（index.html 11765/11864）——
	# 巡航 10.5 km 处 ground factor = max(0,(10500-12000)/53000) = 0（地面无雾）。
	# Godot 4 为指数高度雾，无法精确复现线性律：密度取巡航点近似
	# （1-e^-1.2e-5·9240 ≈ 0.10 vs 上游 0.0），高度参数使雾随高度近平（上游线性雾与高度无关）。
	env.fog_density = 0.000012
	env.fog_height = 20000.0
	env.fog_height_density = 0.000001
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
	# W9：尾焰挂玩家喷口（NOZZLES_YUKI 模型局部坐标；上游 attachJetFlame 同参）
	_flame_p = JetFlameCls.attach_flame(_player, JetFlameCls.NOZZLES_YUKI, "faf", 1.6, 1.0)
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

## W-input-routing：bus just 动作的单一来源分派（H/4/5/6/9/X/G/B/R/C 等此前 live 死）。
## 状态家：hud_visible/_em.wing_cmd/mf yuki/b4_ent/mf autorun/combat st rescue_t/mf fafLook。
func _dispatch_just(just: Dictionary) -> void:
	if just.get("hud_toggle", false):
		_mf_state["hud_visible"] = not bool(_mf_state.get("hud_visible", true))
		if _hud != null:
			_hud.visible = bool(_mf_state["hud_visible"])
	var wing_modes := {
		"wing_cmd_follow": "follow", "wing_cmd_free": "free",
		"wing_cmd_focus": "focus", "wing_cmd_evade": "evade",
	}
	for k in wing_modes.keys():
		if just.get(k, false) and _em != null:
			_em.set_wing_cmd(str(wing_modes[k]))
	if just.get("yuki_toggle", false):
		var y: Dictionary = _mf_state.get("yuki", {})
		if bool(y.get("active", false)):
			y["active"] = false
			y["cool"] = 2.0          # 上游 yukiToggle 中止冷却（7217-7222）
		elif float(y.get("cool", 0.0)) <= 0.0:
			y["active"] = true
			y["t"] = 0.0
			y["dur"] = 2.2
			y["mode"] = "stabilize" if (_glue != null and _glue.pod != null
					and bool(_glue.pod.get("on"))) else "scan"
	if just.get("b4_toggle", false):
		var b: Dictionary = _mf_state.get("b4_ent", {})
		if b.is_empty():
			b = {"active": false}
			_mf_state["b4_ent"] = b
		b["active"] = not bool(b.get("active", false))
		_push_comm("B4", "中继任务" + ("建立" if bool(b["active"]) else "解除"), "chat")
	if just.get("autorun_toggle", false):
		var a: Dictionary = _mf_state.get("autorun", {})
		a["on"] = not bool(a.get("on", false))
		a["authority"] = "YUKIKAZE" if bool(a["on"]) else "PLAYER"
		a["state"] = "PATROL_HIGH"
		a["state_t"] = 0.0
		a["t"] = 0.0
	if just.get("rescue", false) and _combat != null:
		EnvEventsCls.arm_rescue(_combat.st)      # 上游 KeyR → rescueT=1.2（5640）
	if just.get("free_look", false):
		var flk: Dictionary = _mf_state.get("fafLook", {"on": false})
		if not bool(flk.get("on", false)):
			if _photo != null and bool(_photo.tgt_on):
				# 上游 toggleFafLook：互斥退出目标追踪（12810-12812）
				_photo_events(_photo.toggle_tgt(_combat.st, _photo_cam()))
			flk["on"] = true
		else:
			flk["on"] = false

func _setup_hud() -> void:
	# P2d：HudPanel（class_name，自身即 CanvasLayer）——每帧 feed 活值快照
	_hud = HudPanel.new()
	_hud.name = "HudLayer"
	add_child(_hud)
	_hud.visible = bool(_mf_state.get("hud_visible", true))   # mission_flow 从 game_opts 置位
	var p: Dictionary = _combat.st["player"]
	p["hp"] = 100.0
	p["hpMax"] = 100.0
	p["shield"] = 50.0
	p["shieldMax"] = 50.0
	p["inv"] = 0.0
	p["msl_regen"] = 0.0

func _setup_overlay() -> void:
	# P2e：U6 战术覆盖层（class_name TacticalOverlay，自身即 CanvasLayer）
	_overlay = TacticalOverlay.new()
	_overlay.name = "TacticalOverlayLayer"
	add_child(_overlay)

func _setup_audio() -> void:
	# P2d：audio_bus——主音量默认 0.8；引擎声链启动；M 静音经 InputBus mute 动作
	_audio = AudioBusMod.new()
	_audio.name = "AudioBus"
	add_child(_audio)
	_audio.set_master_vol(
		float(_mf_state.get("game_opts", {}).get("vol", 0.8)), 0.0)   # 标题主音量 live
	_audio.start_engine()

## 上游 updatePlayer 护盾缓回：min(shieldMax, shield + 2.2·dt·diffMul)；diff normal=1.0。
func _regen_shield(dt: float) -> void:
	var p: Dictionary = _combat.st["player"]
	# W4：上游 5869 shield += 2.2·dt·shieldRegenMul()（难度 1.7/0.5/1.0）
	var srm := MissionFlow.shield_regen_mul(_mf_state) if not _mf_state.is_empty() else 1.0
	p["shield"] = minf(float(p.get("shieldMax", 50.0)), float(p.get("shield", 0.0)) + 2.2 * dt * srm)
	p["inv"] = maxf(0.0, float(p.get("inv", 0.0)) - dt)

## 上游 hurtPlayer（weapons.gd 8710）同律：dmg 12·diffMul、护盾优先、inv 0.6。
func _hurt_player(dmg: float) -> void:
	var p: Dictionary = _combat.st["player"]
	if float(p.get("inv", 0.0)) > 0.0:
		return
	if float(p.get("shield", 0.0)) > 0.0:
		p["shield"] = maxf(0.0, float(p.get("shield", 0.0)) - dmg)
	else:
		p["hp"] = float(p.get("hp", 0.0)) - dmg
	p["inv"] = 0.6

func _step_flight(delta: float) -> void:
	if delta > 0.0:
		_fps_avg = _fps_avg * 0.95 + (1.0 / delta) * 0.05
	if _player == null:
		return
	if str(_mf_state.get("state", "")) == "paused":
		return                      # W13：暂停冻结模拟（覆盖层按钮仍活）
	var held: Dictionary = {}
	var just: Dictionary = {}
	var assist := _assist or (
		_combat != null and float(_combat.st.get("rescue_t", 0.0)) > 0.0)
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
			assist = _assist or (_combat != null and float(_combat.st.get("rescue_t", 0.0)) > 0.0)
			for ja in ["missile", "flares", "flares_alt", "lock_cycle",
					"pod_toggle", "pod_zoom_in", "pod_zoom_out",
					"hud_toggle", "mute",
					"wing_cmd_follow", "wing_cmd_free", "wing_cmd_focus", "wing_cmd_evade",
					"yuki_toggle", "b4_toggle", "autorun_toggle", "rescue", "free_look"]:
				just[ja] = bus.just(ja)
			_dispatch_just(just)
	if _touch != null:
		if _touch.fire_count() > 0:
			held["gun"] = true        # W14：多指触摸开火集合
		if _touch_vec.length() > 0.0:
			held["move_pitch_up"] = bool(held.get("move_pitch_up", false)) or \
				(_touch_vec.y < -0.2)
			held["move_pitch_down"] = bool(held.get("move_pitch_down", false)) or \
				(_touch_vec.y > 0.2)
			held["move_roll_left"] = bool(held.get("move_roll_left", false)) or \
				(_touch_vec.x < -0.2)
			held["move_roll_right"] = bool(held.get("move_roll_right", false)) or \
				(_touch_vec.x > 0.2)
	# 机炮 = Space 物理键（P1a InputMap 无 space 动作；物理键码与上游 e.code 审计同源）
	held["gun"] = held.get("gun", false) or _mouse_fire_held or (
		_demo == 0 and Input.is_physical_key_pressed(KEY_SPACE))
	var prev_agl := float(_fc_st["ra"])
	FlightControl.tick(delta, _fc_st, held, assist)
	if _combat:
		_combat.tick(delta, _fc_st, held, just)
		_p2d_post_tick(delta, held, just, prev_agl)
	if _glue != null:
		var gt: Dictionary = _glue.tick(delta, held, just, _fc_st)
		_on_scan_confirm(gt)
	if _demo == 4:
		_demo4_script(delta)
	_player.global_position = _fc_st["pos"]
	_player.global_basis = Basis(_fc_st["quat"])
	_gtime += delta
	var cam_st := {
		"pos": _fc_st["pos"], "quat": _fc_st["quat"], "ab": _fc_st["ab"],
		"boost_t": 0.0, "shake": 0.0, "landscape": false, "huges": [],
	}
	var r: Dictionary = _chase.update(delta, cam_st)
	_camera.global_position = r["position"]
	_camera.global_basis = r["basis"]
	_camera.fov = float(r["fov"])
	# ---- W10：拍照/观察/目标相机逐帧律 ----
	if _photo != null and _camera != null:
		var camd := _photo_cam()
		var pev: Array = _photo.update(_combat.st, camd, delta, _gtime)
		if bool(_photo.photo_on) or bool(_photo.obs_on) or bool(_photo.tgt_on):
			_camera.global_position = camd["pos"]
			_camera.global_basis = Basis(camd["quat"])
			_camera.fov = float(camd["fov"])
		_photo_events(pev)
	# ---- W16b：设施视觉存活 + 距离剔除（FAC_CULL_DIST 20km，与敌机 CULL_DIST 同阈）----
	if _fac_root != null:
		var facs16: Array = _combat.st.get("facilities", [])
		var pp16: Dictionary = _combat.st["player"]
		FacilitiesCls.set_visual_alive(_fac_root, facs16)
		FacilitiesCls.cull_visuals(_fac_root, facs16, Vector3(
			float(pp16.get("x", 0.0)), float(pp16.get("y", 0.0)), float(pp16.get("z", 0.0))),
			_lowspec_cull)
	# 低配模式敌机后处理（handoff 步骤 5-6：cull 外界随动 + LOD 粗化；enemy_manager 只读）
	_lowspec_apply_em()
	# ---- Windows UX：游戏中期 resize 钩子（截图/验证用）----
	if _resize_arg != "" and not _resize_done and _game_built and _demo_t >= 1.0:
		_resize_done = true
		var parts_r := _resize_arg.split("x")
		if parts_r.size() == 2:
			DisplayServer.window_set_size(Vector2i(int(parts_r[0]), int(parts_r[1])))
	# ---- G1/W12：世界文字 life 律/上浮/过期 ----
	WorldTextsCls.tick(_combat.st, delta)
	# ---- W11：教程/异常体/路锚逐帧 ----
	if _tut != null:
		_photo_events(_tut.tutorial_tick(_combat.st, delta))
		_photo_events(_tut.update_anomalies(_combat.st, delta))
		_photo_events(_tut.update_road_anchor(_combat.st, delta))

## 低配模式敌机视觉后处理（main.gd 应用半——enemy_manager.gd 只读）：
##   cull：超 _lowspec_cull（低配 15km）节点隐藏 + 光束隐藏（manager 20km 外界随动，
##   W16b 可见性切换纪律复用：节点留池仅 visible 切换）；
##   LOD：manager 真档位 _lod + _lowspec_lod_bias 粗化（t2 封顶 clamp）→ lod_part 网格
##   重应用（_lod_applied 跟踪防重复赋值；manager 迟滞作用于真档位，不互相干扰）。
func _lowspec_apply_em() -> void:
	if _em == null or not _lowspec_active:
		return
	var pp_ref: Dictionary = _em.st.get("player", {})
	var pp_x := float(pp_ref.get("x", 0.0))
	var pp_y := float(pp_ref.get("y", 0.0))
	var pp_z := float(pp_ref.get("z", 0.0))
	var vid_ent := {}
	for gk in ["enemies", "friendlies"]:
		for ent_v in _em.st.get(gk, []):
			var ed: Dictionary = ent_v
			if bool(ed.get("alive", true)) and ed.has("_vid"):
				vid_ent[int(ed["_vid"])] = ed
	var cull_sq := _lowspec_cull * _lowspec_cull
	for a_v in _em._active:
		var a: Dictionary = a_v
		var ent: Dictionary = vid_ent.get(int(a.get("owner", -1)), {})
		if ent.is_empty():
			continue
		var node: Node3D = a.get("node", null)
		if node == null:
			continue
		var ex := float(ent.get("x", 0.0)) - pp_x
		var ey := float(ent.get("y", 0.0)) - pp_y
		var ez := float(ent.get("z", 0.0)) - pp_z
		if ex * ex + ey * ey + ez * ez > cull_sq:
			node.visible = false
			var vid_c := int(a.get("owner", -1))
			if _em._beam_nodes.has(vid_c):
				(_em._beam_nodes[vid_c] as MeshInstance3D).visible = false
			continue
		if _lowspec_lod_bias <= 0:
			continue
		var cur := int(a.get("_lod", -1))
		if cur < 0:
			continue
		var biased := clampi(cur + _lowspec_lod_bias, 0, 2)
		if biased == int(a.get("_lod_applied", -1)):
			continue
		a["_lod_applied"] = biased
		var body := node.get_node_or_null("model_body") as MeshInstance3D
		if body == null:
			continue
		var part := EnemyModelCls.lod_part(String(a.get("vtype", "delta")), biased)
		body.mesh = part.mesh
		var s := float(part.s)
		body.scale = Vector3(s, s, s) if s < 1.0 else Vector3.ONE

func _p2d_post_tick(delta: float, held: Dictionary, just: Dictionary, prev_agl: float) -> void:
	var p: Dictionary = _combat.st["player"]
	# 地形 guard 拉起跳变 → hurtPlayer（上游 updateTerrainGuard 同位调用）
	var post_agl := float(_fc_st["ra"])
	if post_agl - prev_agl > 20.0:
		_hurt_player(12.0)
		_audio.play("hurt")
	_regen_shield(delta)
	# 过载显示值（上游 updatePlayer：1 + |pit|·pitchRate·speed/55）
	var pit := (1.0 if held.get("move_pitch_up", false) else 0.0) - \
		(1.0 if held.get("move_pitch_down", false) else 0.0)
	_gload = 1.0 + absf(pit) * 1.25 * float(_fc_st["speed"]) / 55.0
	# SFX 触发：轮询 combat 状态变化
	var nb: int = (_combat.st["p_bullets"] as Array).size()
	_shot_sfx_cd = maxf(0.0, _shot_sfx_cd - delta)
	if nb > _last_bullets and _shot_sfx_cd <= 0.0:
		_audio.play("shoot")
		_shot_sfx_cd = 0.05
	_last_bullets = nb
	var nm: int = (_combat.st["missiles"] as Array).size()
	if nm > _last_missiles:
		_audio.play("msl")
	_last_missiles = nm
	if _combat.st["msl_target"] != null:
		if not _lock_prev:
			_audio.play("lock")
		_lock_prev = true
	else:
		_lock_prev = false
	# 敌机死亡边沿 → bigboom；玩家 hp 归零边沿 → boom（上游 killEnemy/坠毁同位）
	for e_v in _combat.st["enemies"]:
		var e: Dictionary = e_v
		var ed := float(e.get("dying", 0.0))
		var prev_ed := float(_prev_dying.get(e, 0.0))
		if ed > 0.0 and prev_ed <= 0.0:
			_audio.play("bigboom")
		_prev_dying[e] = ed
	var hp_now := float(_combat.st["player"].get("hp", 100.0))
	if hp_now <= 0.0 and not _dead_prev:
		_audio.play("boom")
		_respawn_pending = true          # W1：2s 后 faf_respawn 于重定位机场
		_respawn_t = 2.0
	_dead_prev = true
	if _respawn_pending:
		_respawn_t -= delta
		if _respawn_t <= 0.0:
			_respawn_pending = false
			if _glue != null:
				var revs: Array = _glue.faf_respawn()
				for r_v in revs:
					var re: Dictionary = r_v
					if str(re.get("kind", "")) == "respawned":
						_fc_st["pos"] = Vector3(float(re.get("x", 0.0)), float(re.get("y", 0.0)), float(re.get("z", 0.0)))
				var p2: Dictionary = _combat.st["player"]
				p2["hp"] = 100.0
				p2["shield"] = 50.0
				p2["alive"] = true
				p2["inv"] = 1.0
				_dead_prev = false
	# 引擎声调制（上游 updateEngineSound）
	_audio.update_engine(delta, float(_fc_st["speed"]), bool(_fc_st["ab"]), true, true, false)
	# M 静音（InputBus mute 动作）
	if just.get("mute", false):
		_muted = not _muted
		_audio.set_muted(_muted)
	# R 救援计时（上游 rescueT 5640/5785/5895：arm 后逐帧 tick，归零发事件）
	if _combat != null:
		var rev: Dictionary = EnvEventsCls.tick_rescue(_combat.st, delta)
		if bool(rev.get("rescue_end", false)):
			_push_comm("SYS", "救援结束 // 归队", "dim")
	# HUD 快照（活值）+ feed
	_last_hud = _hud_snapshot()
	_hud.feed(_last_hud, _combat.radio)
	# U6 战术覆盖层：相机基字典（pos/forward/right/up/fov）+ 活值快照 + extras
	var b: Basis = _camera.global_basis
	var cam: Dictionary = {
		"pos": {"x": _camera.global_position.x, "y": _camera.global_position.y, "z": _camera.global_position.z},
		"forward": {"x": -b.z.x, "y": -b.z.y, "z": -b.z.z},
		"right": {"x": b.x.x, "y": b.x.y, "z": b.x.z},
		"up": {"x": b.y.x, "y": b.y.y, "z": b.y.z},
		"fov": float(_camera.fov),
	}
	var vp := get_viewport()
	var enemies: Array = _combat.st["enemies"]
	var extras := {
		"vp_w": float(vp.size.x), "vp_h": float(vp.size.y),
		"cam": cam,
		"player": {"x": _fc_st["pos"].x, "y": _fc_st["pos"].y, "z": _fc_st["pos"].z},
		"lock_target": _combat.st["msl_target"],
		"scan_target": enemies[0] if enemies.size() > 0 else null,
		"kill_marks": _combat.st["kill_marks"],
		"world_texts": _combat.st["texts"],
	}
	_overlay.feed(_last_hud, extras)

	# ---- W5：FAF 世界 tick（updateFafWorld 12111 组装）+ 机场雷达 ----
	if _glue != null and bool(_glue.faf_active) and _mf_state.get("faf", null) != null:
		var fheld := {
			"pitch_up": bool(held.get("move_pitch_up", false)),
			"pitch_down": bool(held.get("move_pitch_down", false)),
			"roll_left": bool(held.get("move_roll_left", false)),
			"roll_right": bool(held.get("move_roll_right", false)),
			"yaw_left": bool(held.get("yaw_left", false)),
			"yaw_right": bool(held.get("yaw_right", false)),
			"ab": bool(held.get("afterburner", false)),
			"brake": bool(held.get("brake", false)),
			"fire": bool(held.get("gun", false)),
			"flare": bool(held.get("flare", false)),
		}
		_mouse_aim_tick(delta)          # G4：鼠标瞄准杆量先于 faf flight 律
		var fe: Dictionary = FafModeCls.update_faf_world(_mf_state, delta, fheld)
		var fp: Dictionary = _mf_state["player"]
		fp["x"] = float(fp["pos"].x)       # HUD/kill-mark 读 x/y/z 浮点键
		fp["y"] = float(fp["pos"].y)
		fp["z"] = float(fp["pos"].z)
		_fc_st["pos"] = fp.get("pos", _fc_st["pos"])
		_fc_st["quat"] = fp.get("quat", _fc_st["quat"])
		_fc_st["speed"] = fp.get("speed", _fc_st["speed"])
		var ffe: Dictionary = fe.get("flight", {})
		for t_v in ffe.get("text", []):
			_push_comm("WSO", str(t_v), "chat")
		for r_v in ffe.get("radio", []):
			var rr: Dictionary = r_v
			_push_comm(str(rr.get("callsign", "塔台")), str(rr.get("text", "")),
				str(rr.get("kind", "chat")))
		if bool(ffe.get("crash", false)):
			_respawn_pending = true
			_respawn_t = 2.0
		for ph_v in fe.get("player_hits", []):
			var ph: Dictionary = ph_v
			_damage_player(float(ph.get("dmg", 12.0)))
		for sv_v in fe.get("salvos", []):
			var sv: Dictionary = sv_v
			var spos: Vector3 = sv.get("pos", Vector3.INF)
			if spos.distance_to(_fc_st["pos"]) < 900.0:
				_damage_player(float(sv.get("dmg", 14.0)))
		for kj_v in fe.get("kills", []):
			var kj: Dictionary = kj_v
			_mf_state["score"] = int(_mf_state.get("score", 0)) + int(kj.get("score", 500))
		if _af_root != null:
			AirfieldModelCls.update_airfield(delta, _af_root)
	# ---- W7：女妖 tick（banshee_model 未落地 → 占位盒随动）----
	if _glue != null and _glue.banshee != null:
		# tick_banshee 内部负责 spawn（mf.banshee 边沿）；current 空时自返回
		var bne: Array = _glue.tick_banshee(_combat.st, delta)
		for be_v in bne:
			var be: Dictionary = be_v
			match str(be.get("kind", "")):
				"comm":
					_push_comm("BANSHEE", str(be.get("text", "")), "info")
				"boom":
					var bp: Vector3 = be.get("pos", _fc_st["pos"])
					_audio.play("boom")
				"finish":
					_mf_state["score"] = int(_mf_state.get("score", 0)) + int(be.get("score", 9000))
					_push_comm("WSO", "BANSHEE DOWN / 女妖击坠", "chat")
	if _glue != null and _glue.banshee != null:
		if not _glue.banshee.current.is_empty():
			var ban: Dictionary = _glue.banshee.current
			if _demo == 6:
				# 截图用：把女妖拉到玩家前方近距，占位盒入画
				ban["z"] = float(_combat.st["player"].get("z", 0.0)) - 3000.0
				ban["y"] = float(_combat.st["player"].get("y", 0.0))
			if _ban_visual == null:
				# W9：真实女妖模型（X 形舰体/引擎舱/机翼；VIS_SCALE 根缩放内置）
				_ban_visual = BansheeModelCls.build_banshee_obj(false)
				add_child(_ban_visual)
				if _glue != null:
					_glue.register_visual(_ban_visual)
			_ban_visual.visible = true
			_ban_visual.global_position = Vector3(float(ban.get("x", 0.0)),
				float(ban.get("y", 0.0)), float(ban.get("z", 0.0)))
		elif _ban_visual != null:
			_ban_visual.visible = false
	# ---- W9：AWACS 雷达旋转 / B4 跟随 / 尾焰 perfLevel 律 ----
	var perf_level := 2
	if _fps_avg >= 34.0:
		perf_level = 1 if _fps_avg < 48.0 else 0
	perf_level = maxi(perf_level, _lowspec_perf_floor)   # 低配 floor（max 律，handoff 步骤 4）
	if _awacs_node != null:
		if _awacs_radar == null:
			_awacs_radar = _awacs_node.find_child(AwacsModelCls.RADAR_SPIN_NAME, true, false)
		if _awacs_radar != null:
			_awacs_radar.rotation.y = float(_awacs_radar.rotation.y) + 0.5 * delta
	if _b4_node != null:
		_b4_node.global_position = Vector3(float(_fc_st["pos"].x) - 260.0,
			float(_fc_st["pos"].y) - 30.0, float(_fc_st["pos"].z) + 320.0)
	if not _flame_p.is_empty():
		var thr_p := clampf(float(_fc_st["speed"]) / 450.0 \
			+ (0.25 if bool(held.get("afterburner", false)) else 0.0), 0.0, 1.0)
		JetFlameCls.update_flame(_flame_p, thr_p, delta, perf_level,
			_camera.global_position, _gtime)
	if not _flame_b4.is_empty():
		JetFlameCls.update_flame(_flame_b4, 0.8, delta, perf_level,
			_camera.global_position, _gtime)
	if _em != null:
		var ent_by_vid: Dictionary = {}
		for e_v in _em.st.get("enemies", []):
			var e2: Dictionary = e_v
			ent_by_vid[int(e2.get("_vid", -1))] = e2
		var live_vids: Dictionary = {}
		for a_v in _em._active:
			var a: Dictionary = a_v
			var vid: int = int(a.get("owner", 0))
			live_vids[vid] = true
			var enode: Node3D = a.get("node", null)
			if not _flame_enemy.has(vid):
				if enode != null:
					_flame_enemy[vid] = JetFlameCls.attach_flame(enode,
						[{"x": 0.0, "y": 0.0, "z": 4.6}], "jam", 0.8, 1.0, float(vid))
				continue
			var ent: Dictionary = ent_by_vid.get(vid, {})
			var ethr := clampf(float(ent.get("spd", 250.0)) / 400.0, 0.2, 1.0)
			JetFlameCls.update_flame(_flame_enemy[vid], ethr, delta, perf_level,
				_camera.global_position, _gtime)
		for kv in _flame_enemy.keys():
			if not live_vids.has(kv):
				_flame_enemy.erase(kv)
	# ---- W11：教程靶机击落跳过（子弹近距 → tutorial_kill）----
	if _tut != null:
		var tt: Dictionary = _combat.st.get("tut_target", {})
		if not tt.is_empty() and bool(tt.get("alive", false)):
			var ttp := Vector3(float(tt.get("x", 0.0)), float(tt.get("y", 0.0)),
				float(tt.get("z", 0.0)))
			for b_v in _combat.st.get("p_bullets", []):
				var bt: Dictionary = b_v
				var bp: Vector3 = bt.get("pos", Vector3(float(bt.get("x", 0.0)),
					float(bt.get("y", 0.0)), float(bt.get("z", 0.0))))
				if bp.distance_to(ttp) < 60.0:
					_photo_events(_tut.tutorial_kill(_combat.st, 2.0))
					break
	# ---- W8：环境音频触发（上游冷却 0.55/2.5/0.2）----
	_audio_triggers(delta)

func _hud_snapshot() -> Dictionary:
	var p: Dictionary = _combat.st["player"]
	var f: Vector3 = _fc_st["quat"] * Vector3(0.0, 0.0, -1.0)
	var st: Dictionary = {
		"mode": "recon",
		"player": {
			"x": _fc_st["pos"].x, "y": _fc_st["pos"].y, "z": _fc_st["pos"].z,
			"vx": _fc_st["vel"].x, "vy": _fc_st["vel"].y, "vz": _fc_st["vel"].z,
			"forward": {"x": f.x, "y": f.y, "z": f.z},
			"speed": _fc_st["speed"], "ab": _fc_st["ab"],
			"hp": p.get("hp", 100.0), "hpMax": p.get("hpMax", 100.0),
			"shield": p.get("shield", 50.0), "shieldMax": p.get("shieldMax", 50.0),
			"msl": p.get("msl", 0), "mslRegen": p.get("msl_regen", 0.0),
			"gunHeat": 0.0, "gunHot": false,
			"scanDone": 0, "flareN": p.get("flare_n", 128),
			"_gLoad": _gload,
		},
		"enemies": _combat.st["enemies"],
		"friendlies": [],
		"rng_seed": 20261225,
		"combat_stats": _combat.st.get("combat_stats", {}),
		"score": int(_mf_state.get("score", 0)),   # 活 score 家在 mf_state（combat st 无写者）
		"mission_t": _gtime,
		"flare_cd": _combat.st.get("flare_cd_t", 0.0),
	}
	return HudData.build_hud_data(st)

func _process(delta: float) -> void:
	_demo_t += delta
	if _demo == 5 and not _game_built and _demo_t >= 1.0:
		_on_mode_start("faf", false)
	elif _demo == 6 and not _game_built and _demo_t >= 1.0:
		_on_mode_start("banshee", true)
	if _demo == 4 and not _game_built and _demo_t >= 1.0:
		_on_mode_start("recon", false)     # DEMO=4：标题 1s 后脚本点 recon
	if _sky:
		SkyDomeMod.update_for_frame(_sky, _camera, delta, _sky_state)
	_perf_tick(delta)
	_step_flight(delta)
	if _shot_pending:
		_shot_frames -= 1
		if _shot_frames <= 0:
			_shot_pending = false
			_capture_shot()