# combat_manager.gd — P2c：战斗集成节点（scripts/game/）。可飞场景的武器/锁定/无线电接入层。
# 职责：
#   · 持有 weapons.gd 状态字典（player 镜像自飞行状态 + 敌人/设施/弹体数组）；
#   · 每帧读 InputBus held/just（gun=Space 物理键、missile、flares/flares_alt、lock_cycle）
#     驱动 Weapons.tick_gun/fire_missile/drop_flare/update_bullets/update_missiles/
#     update_flares/tick_ammo + LockSys.cycle_lock/update_lock；
#   · 表现层（最小可验证）：池化 MeshInstance3D——tracer（拉伸盒+枪色自发光）、
#     missile（锥= CylinderMesh top_radius 0，橙色自发光）、flare（小球，亮黄白自发光），
#     发射点生成、按逻辑状态每帧同步、过期/命中回收；
#   · DUMMY 靶：静态敌人字典 + 盒体节点（玩家起点前方 ~5 km），演示导弹有物可追；
#   · RadioBus 实例：锁定/导弹/热诱弹事件播报（radio.tick 每帧）。
# headless 安全：池节点为 MeshInstance3D（CPU 侧），无渲染依赖查询。
extends Node

const Weapons := preload("res://scripts/combat/weapons.gd")
const LockSys := preload("res://scripts/combat/lock_system.gd")
const RadioBusClass := preload("res://scripts/radio/radio_bus.gd")

const TRACER_PREWARM := 32
const MISSILE_PREWARM := 8
const FLARE_PREWARM := 12

var st: Dictionary = {}
var radio: Node
var _tracer_free: Array = []
var _missile_free: Array = []
var _flare_free: Array = []
var _active_nodes: Array = []          # [{node, owner(vid), kind}]
var _vid_next := 1
var _dummy: Dictionary = {}
var _dummy_node: MeshInstance3D

func _ready() -> void:
	_init_state()
	_build_visuals()

func _init_state() -> void:
	st = {
		"player": {"x": 0.0, "y": 0.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
			"fire_cd": 0.0, "gun_hot": false, "msl": 6, "alive": true, "jamming": false},
		"f": Vector3(0, 0, -1), "r": Vector3(1, 0, 0), "fr": Vector3(0, 0, -1),
		"p_bullets": [], "missiles": [], "flares": [],
		"enemies": [], "friendlies": [], "facilities": [], "fake_echoes": [], "e_bullets": [],
		"pod_on": false,
		"msl_target": null, "lock_t": 0.0, "manual_lock_tgt": null,
		"game_state": "playing", "env_interf": 0.0, "jam_interf": 0.0,
		"flare_cd_t": 0.0, "flare_pool": [],
		"_rng_state": 0x2545F491,
	}
	for i in Weapons.FLARE_MAX:
		var tr: Array = []
		for j in Weapons.FLARE_TRAIL:
			tr.append({"alive": false, "t": 0.0})
		st["flare_pool"].append({"alive": false, "t": 0.0, "trail": tr})
	radio = RadioBusClass.new()
	radio.name = "RadioBus"
	add_child(radio)

# ---------------- 表现层：池 + dummy ----------------
func _make_tracer() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.2, 1.2, 7.0)
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.66, 0.94, 1.0, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.66, 0.94, 1.0, 1.0)
	# 4.8 实证：3.8 km 天空穹顶会遮挡其外物体（P2c 对照实验）——战斗视觉关深度测试
	mi.material_override = mat
	add_child(mi)
	return mi

func _make_missile() -> MeshInstance3D:
	# 锥 = CylinderMesh(top_radius 0)；子节点预旋 -90°X 使锥尖朝父 -Z（look_at 轴向）
	var root := MeshInstance3D.new()
	var holder := Node3D.new()
	holder.basis = Basis(Vector3(1.0, 0.0, 0.0), -PI / 2.0)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0
	cyl.bottom_radius = 2.2
	cyl.height = 12.0
	var mi := MeshInstance3D.new()
	mi.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.55, 0.25, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.2, 1.0)
	mi.material_override = mat
	holder.add_child(mi)
	root.add_child(holder)
	root.name = "MissileVis"
	add_child(root)
	return root

func _make_flare() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 3.0
	sm.height = 6.0
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.95, 0.75, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.95, 0.8, 1.0)
	mi.material_override = mat
	add_child(mi)
	return mi

func _build_visuals() -> void:
	for i in TRACER_PREWARM:
		_tracer_free.append(_make_tracer())
	for i in MISSILE_PREWARM:
		_missile_free.append(_make_missile())
	for i in FLARE_PREWARM:
		_flare_free.append(_make_flare())
	# dummy 靶（位置由 setup() 放置）
	_dummy_node = MeshInstance3D.new()
	_dummy_node.name = "DummyTarget"
	var bm := BoxMesh.new()
	bm.size = Vector3(80.0, 40.0, 60.0)
	_dummy_node.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.54, 0.37, 0.82, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.4, 0.25, 0.65, 1.0)
	_dummy_node.material_override = mat
	_dummy_node.visible = false
	add_child(_dummy_node)

## 玩家起点 + 机头方向：dummy 置于前方 ~5 km 并进入 enemies 候选表。
func setup(start_pos: Vector3, forward: Vector3, dist: float = 5000.0) -> void:
	var d := forward.normalized() * dist
	_dummy = {
		"x": start_pos.x + d.x, "y": start_pos.y + d.y, "z": start_pos.z + d.z,
		"alive": true, "dying": 0.0, "hp": 60.0, "score": 100,
		"special": false, "ew": false, "hostile": false,
	}
	(st["enemies"] as Array).append(_dummy)
	_dummy_node.global_position = Vector3(_dummy["x"], _dummy["y"], _dummy["z"])
	_dummy_node.visible = true

# ---------------- 池同步 ----------------
func _acquire(kind: String, owner_vid: int) -> MeshInstance3D:
	var pool: Array = _tracer_free if kind == "tracer" else (_missile_free if kind == "missile" else _flare_free)
	var node: MeshInstance3D
	if pool.size() > 0:
		node = pool.pop_back()
	else:
		node = _make_tracer() if kind == "tracer" else (_make_missile() if kind == "missile" else _make_flare())
	node.visible = true
	_active_nodes.append({"node": node, "owner": owner_vid, "kind": kind})
	return node

## 右键导弹入口（上游 6654/12385 fireMissiles()）：与 just("missile") 同一路径
## （锁定价门：lock_t>=0.5 且有目标 → 制导；否则无制导）。
func fire_missile_now() -> void:
	var tgt: Variant = st["msl_target"] if (float(st["lock_t"]) >= 0.5 and st["msl_target"] != null) else null
	var spawned: Array = Weapons.fire_missile(st, tgt)
	if spawned.size() > 0:
		radio.push("WSO", "导弹离架 MISSILE AWAY", "info")

func _find_active(vid: int) -> Dictionary:
	for e in _active_nodes:
		if int((e as Dictionary)["owner"]) == vid:
			return e
	return {}

func _sync_list(list: Array, kind: String) -> void:
	for d in list:
		var dd: Dictionary = d
		if not bool(dd.get("alive", true)):
			continue
		if not dd.has("_vid"):
			dd["_vid"] = _vid_next
			_vid_next += 1
			_acquire(kind, int(dd["_vid"]))
		else:
			var e := _find_active(int(dd["_vid"]))
			if e.is_empty():
				_acquire(kind, int(dd["_vid"]))
			else:
				var node: MeshInstance3D = (e as Dictionary)["node"]
				var p := Vector3(float(dd.get("x", 0.0)), float(dd.get("y", 0.0)), float(dd.get("z", 0.0)))
				node.global_position = p
				if kind != "flare":
					var v := Vector3(float(dd.get("vx", 0.0)), float(dd.get("vy", 0.0)), float(dd.get("vz", 0.0)))
					if v.length_squared() > 1e-6:
						node.look_at(p + v, Vector3.UP)

func _sync_visuals() -> void:
	_sync_list(st["p_bullets"], "tracer")
	_sync_list(st["missiles"], "missile")
	_sync_list(st["flares"], "flare")
	for i in range(_active_nodes.size() - 1, -1, -1):
		var e: Dictionary = _active_nodes[i]
		var kind: String = e["kind"]
		var vid: int = e["owner"]
		var alive := false
		var list: Array = st["p_bullets"] if kind == "tracer" else (st["missiles"] if kind == "missile" else st["flares"])
		for d in list:
			if int((d as Dictionary).get("_vid", -1)) == vid and bool((d as Dictionary).get("alive", true)):
				alive = true
				break
		if not alive:
			var node: MeshInstance3D = e["node"]
			node.visible = false
			if kind == "tracer":
				_tracer_free.append(node)
			elif kind == "missile":
				_missile_free.append(node)
			else:
				_flare_free.append(node)
			_active_nodes.remove_at(i)
	# dummy 阵亡表现
	if not _dummy.is_empty():
		_dummy_node.visible = bool(_dummy.get("alive", false)) and float(_dummy.get("dying", 0.0)) <= 0.0

# ---------------- 每帧驱动 ----------------
## tick(delta, flight_st, held, just)：flight_st = flight_control 状态字典；
## held/just = 动作名→bool（gun 为物理 Space 键，由调用方注入）。
func tick(delta: float, flight_st: Dictionary, held: Dictionary, just: Dictionary) -> void:
	var p: Dictionary = st["player"]
	var pos: Vector3 = flight_st["pos"]
	var q: Quaternion = flight_st["quat"]
	p["x"] = pos.x
	p["y"] = pos.y
	p["z"] = pos.z
	var vel: Vector3 = flight_st["vel"]
	p["vx"] = vel.x
	p["vy"] = vel.y
	p["vz"] = vel.z
	st["f"] = q * Vector3(0.0, 0.0, -1.0)
	st["r"] = q * Vector3(1.0, 0.0, 0.0)
	st["fr"] = st["f"]
	# 锁定循环（Tab）
	if just.get("lock_cycle", false):
		LockSys.cycle_lock(st)
		if st["msl_target"] != null:
			radio.push("WSO", "目标锁定 LOCK", "chat")
	# 机炮（Space 连发由 fire_cd 门控）
	var nb0: int = (st["p_bullets"] as Array).size()
	Weapons.tick_gun(st, delta, bool(held.get("gun", false)))
	# 导弹（锁定价门：lock_t>=0.5 且有目标 → 制导；否则无制导）
	if just.get("missile", false):
		fire_missile_now()
	# 热诱弹
	if just.get("flares", false) or just.get("flares_alt", false):
		var fs: Array = Weapons.drop_flare(st)
		if fs.size() > 0:
			radio.push("WSO", "热诱弹释放 FLARES", "dim")
	# 逻辑更新
	LockSys.update_lock(st, delta)
	Weapons.update_bullets(st, delta)
	Weapons.update_missiles(st, delta)
	Weapons.update_flares(st, delta)
	Weapons.tick_ammo(st, delta)
	_sync_visuals()
	radio.tick(delta)

func pool_sizes() -> Dictionary:
	var act := {"tracer": 0, "missile": 0, "flare": 0}
	for e in _active_nodes:
		act[String((e as Dictionary)["kind"])] = int(act[String((e as Dictionary)["kind"])]) + 1
	return {
		"tracer_free": _tracer_free.size(), "missile_free": _missile_free.size(),
		"flare_free": _flare_free.size(),
		"tracer_active": act["tracer"], "missile_active": act["missile"],
		"flare_active": act["flare"],
	}

## scene_test 用：确定性合成 fire→update 循环（复现测试断言）。
func debug_cycle() -> Dictionary:
	st["_rng_state"] = 0x2545F491
	var p: Dictionary = st["player"]
	p["fire_cd"] = 0.0
	p["msl"] = 6
	var n0: int = (st["p_bullets"] as Array).size()
	Weapons.tick_gun(st, 1.0 / 60.0, true)
	var gun: int = (st["p_bullets"] as Array).size() - n0
	LockSys.cycle_lock(st)
	var locked: bool = st["msl_target"] != null
	var m0: int = (st["missiles"] as Array).size()
	Weapons.fire_missile(st, st["msl_target"] if locked else null)
	var msl: int = (st["missiles"] as Array).size() - m0
	var f0: int = (st["flares"] as Array).size()
	Weapons.drop_flare(st)
	var flare: int = (st["flares"] as Array).size() - f0
	Weapons.update_bullets(st, 1.0 / 60.0)
	Weapons.update_missiles(st, 1.0 / 60.0)
	Weapons.update_flares(st, 1.0 / 60.0)
	Weapons.tick_ammo(st, 1.0 / 60.0)
	_sync_visuals()
	return {
		"gun": gun, "missile": msl, "flare": flare, "locked": locked,
		"p_bullets": (st["p_bullets"] as Array).size(),
		"missiles": (st["missiles"] as Array).size(),
		"flares": (st["flares"] as Array).size(),
		"nodes": _active_nodes.size(),
		"msl_target_null": (st["missiles"] as Array).size() == 0 or (st["missiles"][0] as Dictionary).get("target", null) == null,
	}