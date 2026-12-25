# integration_glue.gd — P5 最终集成会话胶层：持有每局会话的子系统实例并做每帧 tick。
# 接线对象（均 committed 或已落地）：PodScan（8b46f0a）、Facilities（1ded2c9）、
# EnemyManager（WIP 但测试绿 → 接线）、FafMode（c31e249）。Banshee（WIP parse error）→
# 标题按钮 "coming online" 注记（main.gd 侧，记录偏差）。World-wrap → defer（记录）。
# 扫描确认事件 = PodScan.update_scan 返回 {"kind":"intel",...} 且 scan_done 递增。
extends RefCounted

const PodScanCls := preload("res://scripts/recon/pod_scan.gd")
const FacilitiesCls := preload("res://scripts/world/facilities.gd")
const FafModeCls := preload("res://scripts/game/faf_mode.gd")
const TerrainCls := preload("res://scripts/flight/terrain.gd")

var pod = null                    # PodScan 实例
var fac_data: Dictionary = {}
var sam_sites: Array = []
var em: Node = null               # EnemyManager 节点（main 创建并 attach_state）
var combat_st: Dictionary = {}
var faf_state: Dictionary = {}
var faf_active := false
var demo_enemy: Dictionary = {}   # DEMO=4 脚本靶（静态敌字典）
var _confirm_pending := false

func start_recon(st: Dictionary) -> void:
	combat_st = st
	pod = PodScanCls.new()
	pod.seed_rng(20261225)
	pod.reset_for_game()
	var tf := func(x: float, z: float) -> float:
		return TerrainCls.terrain_height_at(x, z)
	fac_data = FacilitiesCls.init_facilities(tf, TerrainCls.AF_X, TerrainCls.AF_Z, 48000.0)
	sam_sites = FacilitiesCls.init_sam_sites(TerrainCls.AF_X, TerrainCls.AF_Z, tf)
	st["facilities"] = fac_data["facilities"]
	# 设施视觉节点由 main.gd 依 fac_data 生成（简单 primitive per type）

func start_faf(st: Dictionary) -> void:
	faf_active = true
	faf_state = {
		"player": {
			"x": 0.0, "y": 725.0, "z": 0.0, "hp": 100.0, "hpMax": 100.0,
			"shield": 50.0, "shieldMax": 50.0,
		},
		"af_y": 725.0,
		"af_x": TerrainCls.AF_X, "af_z": TerrainCls.AF_Z,
	}
	FafModeCls.faf_enter(faf_state)

func _player_dict(flight_st: Dictionary) -> Dictionary:
	var q: Quaternion = flight_st["quat"]
	var f: Vector3 = q * Vector3(0.0, 0.0, -1.0)
	var p: Vector3 = flight_st["pos"]
	return {"alive": true, "fwd": f, "x": p.x, "y": p.y, "z": p.z}

## 每帧子系统 tick。返回 {"confirm": bool, "intel": Dictionary|null}。
func tick(dt: float, held: Dictionary, just: Dictionary, flight_st: Dictionary) -> Dictionary:
	var out := {"confirm": false, "intel": null}
	if pod == null:
		return out
	# 吊舱控制（InputBus held/just）
	if just.get("pod_toggle", false):
		pod.toggle_pod()
	if just.get("pod_zoom_in", false):
		pod.zoom_key(true)
	if just.get("pod_zoom_out", false):
		pod.zoom_key(false)
	if pod.on and pod.cam:
		var yi := (1.0 if held.get("yaw_left", false) else 0.0) - (1.0 if held.get("yaw_right", false) else 0.0)
		var pi := (1.0 if held.get("move_pitch_up", false) else 0.0) - (1.0 if held.get("move_pitch_down", false) else 0.0)
		pod.pan_tilt(yi, pi, dt)
	# 扫描锥 against 活敌机（含 DEMO 脚本靶）
	var targets: Array = combat_st.get("enemies", [])
	if not demo_enemy.is_empty():
		targets = targets.duplicate()
		targets.append(demo_enemy)
	var pl := _player_dict(flight_st)
	var evs: Array = pod.update_scan(dt, pl, targets)
	for e_v in evs:
		var e: Dictionary = e_v
		if str(e.get("kind", "")) == "intel":
			out["confirm"] = true
			out["intel"] = e
	# 设施：SAM 站点 + 设施逻辑 tick
	var enemies_live: Array = combat_st.get("enemies", [])
	FacilitiesCls.update_sam_sites(dt, sam_sites, enemies_live)
	FacilitiesCls.update_facilities(dt, combat_st)
	# 敌我管理器（AI/生成/视觉）
	if em != null:
		var pp: Vector3 = flight_st["pos"]
		em.set_player(pp.x, pp.y, pp.z, flight_st["quat"], true)
		em.tick(dt)
	# FAF 相位
	if faf_active:
		FafModeCls.update_faf_world(faf_state, dt, held)
	return out

## DEMO=4 脚本靶：玩家前方 1500 m 静态敌机（type delta → 可扫）。
func spawn_demo_enemy(flight_st: Dictionary) -> Dictionary:
	var q: Quaternion = flight_st["quat"]
	var f: Vector3 = q * Vector3(0.0, 0.0, -1.0)
	var p: Vector3 = flight_st["pos"]
	# 地面靶（吊舱俯仰钳制 -31°..-86° → 水平目标在锥外；上游吊舱扫下方）
	var ex := p.x + f.x * 900.0
	var ez := p.z + f.z * 900.0
	var ey := TerrainCls.terrain_height_at(ex, ez) + 60.0
	demo_enemy = {
		"id": 9001, "type": "delta", "alive": true, "dying": 0.0, "mimic": false,
		"mimic_done": false, "x": ex, "y": ey, "z": ez,
		"hp": 4, "hpMax": 4, "ai": "jam", "peaceful": true, "tutorial": true,
	}
	return demo_enemy

func pod_state() -> Dictionary:
	if pod == null:
		return {}
	return {"on": pod.on, "cam": pod.cam, "fov": pod.fov, "scan_done": pod.scan_done,
		"scan_t": pod.scan_t, "data_buf": pod.data_buf, "score": pod.score}