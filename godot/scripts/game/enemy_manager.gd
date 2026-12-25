# enemy_manager.gd — P3-integration：敌机/僚机/DK 管理器 Node（scripts/game/）。
#
# 职责（combat_manager.gd 模式沿用——_vid 池同步 + 表现节点回收）：
#   · 持有 spawn_system 契约状态字典（enemies/friendlies/anomalies/director/recon_ev/
#     wing_cmd/dk_stats + e_bullets/missiles 武器数组）；attach_state() 可与 CombatManager
#     共享同一字典（字段形状兼容——集成方接线；main.gd 接线属后续单元，本 Node 独立可用）；
#   · 每帧：SpawnSystem.update_jam（敌机 AI 分派 + fire_intents → st.e_bullets/missiles
#     接线，spawn_system._wire_intents 已提交）→ update_friendlies（僚机编队 + DK 激光）→
#     update_director（生成节奏）→ _sync_visuals（池化 Node3D 同步/回收）；
#   · DK 激光束节点（每架一个，复用；Unit B5：实体死亡 → beam+obj 清除/回收）；
#   · 异常体动画（updateAnomalies 9667：t 旋转 + 浮动）。
#
# headless 安全：MeshInstance3D/Node3D 为 CPU 侧构造，无渲染查询；global_position/
# quaternion 赋值为纯数据。测试用 SceneTree.root.add_child(mgr) 即可驱动。
#
# == 世界回绕：跳过（documented）==
#   上游 shiftWorld 平移 player/camera/enemies/friendlies/弹体/特效全体 ±T_L——需要
#   main.gd 持有的 player/camera/wrapState（P2d 在改）——本管理器不做回绕，位置为绝对
#   坐标；集成接线时由 main.gd 统一平移（或后续单元补 shift 接口）。
#
# == 状态字典契约 ==
#   spawn_system.gd 全契约（文件头）+ 追加：
#   e_bullets/p_bullets: Array（fire_intents 接线目标；combat_manager 的
#     Weapons.update_bullets 消费——集成方运行或本管理器可选代跑）
#   player: {x,y,z,q:Quaternion, alive:=true}（set_player 镜像）
extends Node

const SpawnSystem := preload("res://scripts/ai/spawn_system.gd")
const EnemyModel := preload("res://scripts/model/enemy_model.gd")
const EnemyAI := preload("res://scripts/ai/enemy_ai.gd")

const VALID_TYPES := ["delta", "diamond", "crystal", "elite", "faf", "anomaly", "ew", "swarm", "dk", "mimic"]
const BEAM_COLOR := Color(1.0, 0.227, 0.227, 0.85)      # 0xff3a3a α0.85（dkBeamMat）
# W16b 敌机/友机视觉距离剔除阈值（米）：>~15km 敌机轮廓已亚像素（默认 FOV），
# 20km 取任务书示例值；仅隐藏池化视觉节点，AI/锁定（≤50km）不受影响。
const CULL_DIST := 20000.0
const CULL_DIST_SQ := CULL_DIST * CULL_DIST
# W19 距离 LOD：<5km tier0 / 5-12km tier1 / 12-20km tier2 / >20km 剔除（CULL_DIST 外界）；
# 换档迟滞 ±500m（阈值带两侧各 500m 内不换档防边界抖动）；节流 0.5s 防换档 thrash。
const LOD_T1_NEAR := 5000.0
const LOD_T2_NEAR := 12000.0
const LOD_HYST := 500.0
const LOD_THROTTLE := 0.5

var st: Dictionary = {}
var _pools: Dictionary = {}                # visual type → Array[Node3D]（free）
var _active: Array = []                    # [{node, owner(vid), kind}]
var _beam_nodes: Dictionary = {}           # vid → MeshInstance3D（DK 激光束，每架复用）
var _beam_free: Array = []
var _vid_next := 1
var _lod_timer := 0.0

func _ready() -> void:
	_ensure_state()

# 惰性状态初始化：-s headless 脚本的 _init 期间 root 尚未入树 → add_child 的 _ready
# 不会触发；每个公共入口都必须保证 st 已初始化（否则 st.get("enemies", []) 的
# append 落在临时数组上——实体丢失）。
func _ensure_state() -> void:
	if st.is_empty():
		st = _default_state()

func ensure_state() -> void:
	_ensure_state()

func _default_state() -> Dictionary:
	return {
		"player": {"x": 0.0, "y": 3000.0, "z": 0.0, "q": Quaternion.IDENTITY, "alive": true},
		"enemies": [], "friendlies": [], "missiles": [], "e_bullets": [], "p_bullets": [],
		"facilities": [], "anomalies": [], "fake_echoes": [],
		"mode": "recon", "banshee_mode": false, "link_penalty": false,
		"terrain_h": func(_x: float, _z: float) -> float: return 0.0,
		"t_l": 48000.0, "af_x": 12200.0, "af_z": -6800.0, "special_jam": null,
		"director": {"t": 0.0, "faf_cd": 4.0, "event_cd": 40.0, "event_n": 0},
		"jam_spawn_cd": 0.0, "ai_radio_cd": 0.0,
		"wing_cmd": {"mode": "follow", "tgt": null}, "msl_target": null,
		"recon_ev": {"cd": 0.0, "active": null, "t": 0.0, "ents": []},
		"dk_stats": {"n": 0, "box": 0, "fire": 0, "hit": 0, "friendlyHit": 0,
				"specialHit": 0, "cone": false, "newObjs": 0},
		"combat_stats": {"shots": 0, "kills": 0}, "fac_stats": {"destroyed": 0},
		"mask_stats": {"los_blocks": 0, "misses": 0, "crashes": 0},
		"ai_debug": {}, "ai_mnv_count": {},
		"_rng_state": 0x2545F491,
	}

## 与 CombatManager 共享状态字典（字段形状兼容；集成方接线用）。
func attach_state(other: Dictionary) -> void:
	st = other

## 玩家镜像（combat_manager.tick 同款）。
func set_player(x: float, y: float, z: float, q: Quaternion, alive: bool = true) -> void:
	_ensure_state()
	var p: Dictionary = st.get("player", {})
	st["player"] = p
	p["x"] = x
	p["y"] = y
	p["z"] = z
	p["q"] = q
	p["alive"] = alive

## 注入地形高度函数（spawn_system 契约 terrain_h）。
func set_terrain(fn: Callable) -> void:
	_ensure_state()
	st["terrain_h"] = fn

## 每帧驱动：敌机 AI → 僚机/DK → 导演 → 视觉同步。
func tick(delta: float) -> void:
	_ensure_state()
	SpawnSystem.update_jam(st, delta)
	SpawnSystem.update_friendlies(st, delta)
	SpawnSystem.update_director(st, delta)
	_sync_visuals(delta)
	_lod_timer += delta
	if _lod_timer >= LOD_THROTTLE:
		_lod_timer = 0.0
		_apply_lod()

# ---------------------------------------------------------------------------
# W19 距离 LOD 换档（节流 0.5s；迟滞 ±500m；换 mesh 资源、节点池化保留）
# ---------------------------------------------------------------------------

static func _lod_tier(d: float) -> int:
	if d < LOD_T1_NEAR:
		return 0
	if d < LOD_T2_NEAR:
		return 1
	if d < CULL_DIST:
		return 2
	return 2

static func _lod_tier_hyst(d: float, cur: int) -> int:
	if cur <= 0:
		return 1 if d > LOD_T1_NEAR + LOD_HYST else 0
	if cur == 1:
		if d < LOD_T1_NEAR - LOD_HYST:
			return 0
		return 2 if d > LOD_T2_NEAR + LOD_HYST else 1
	if d < LOD_T2_NEAR - LOD_HYST:
		return 1
	return 2

func _apply_lod() -> void:
	var pp_ref: Dictionary = st.get("player", {})
	var pp_x := float(pp_ref.get("x", 0.0))
	var pp_y := float(pp_ref.get("y", 0.0))
	var pp_z := float(pp_ref.get("z", 0.0))
	var vid_ent := {}
	for gk in ["enemies", "friendlies"]:
		for ent_v in st.get(gk, []):
			var ed: Dictionary = ent_v
			if bool(ed.get("alive", true)) and ed.has("_vid"):
				vid_ent[int(ed["_vid"])] = ed
	for e_v in _active:
		var e: Dictionary = e_v
		var ent: Dictionary = vid_ent.get(int(e["owner"]), {})
		if ent.is_empty():
			continue
		var ex := float(ent.get("x", 0.0)) - pp_x
		var ey := float(ent.get("y", 0.0)) - pp_y
		var ez := float(ent.get("z", 0.0)) - pp_z
		var d := sqrt(ex * ex + ey * ey + ez * ez)
		if d > CULL_DIST:
			continue
		var cur := int(e.get("_lod", -1))
		var nxt := _lod_tier_hyst(d, cur) if cur >= 0 else _lod_tier(d)
		if nxt == cur:
			continue
		e["_lod"] = nxt
		var node: Node3D = e["node"]
		var body := node.get_node_or_null("model_body") as MeshInstance3D
		if body == null:
			continue
		var part := EnemyModel.lod_part(String(e.get("vtype", "delta")), nxt)
		body.mesh = part.mesh
		var s := float(part.s)
		body.scale = Vector3(s, s, s) if s < 1.0 else Vector3.ONE

# 测试/集成观测：vid → 当前 LOD 档
func lod_tiers() -> Dictionary:
	var out := {}
	for e_v in _active:
		var e: Dictionary = e_v
		out[int(e["owner"])] = int(e.get("_lod", 0))
	return out

# ---------------------------------------------------------------------------
# 视觉类型映射 + 池
# ---------------------------------------------------------------------------

func _visual_type(ent: Dictionary) -> String:
	if bool(ent.get("dk", false)):
		return "dk"
	if bool(ent.get("mimic", false)):
		return "mimic"
	var t := String(ent.get("type", "delta"))
	return t if t in VALID_TYPES else "delta"

func _acquire(vtype: String) -> Node3D:
	var pool: Array = _pools.get(vtype, [])
	_pools[vtype] = pool
	var node: Node3D
	if pool.size() > 0:
		node = pool.pop_back()
	else:
		node = EnemyModel.build(vtype)
	node.visible = true
	if node.get_parent() == null:            # 池复用节点已是子节点（回收时移出树会破坏 global 语义）
		add_child(node)
	return node

func _release_node(node: Node3D, vtype: String) -> void:
	node.visible = false
	var pool: Array = _pools.get(vtype, [])
	pool.append(node)
	_pools[vtype] = pool

func _make_beam() -> MeshInstance3D:
	if _beam_free.size() > 0:
		var bn: MeshInstance3D = _beam_free.pop_back()
		bn.visible = true
		if bn.get_parent() == null:
			add_child(bn)
		return bn
	var root := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.22
	cyl.bottom_radius = 0.22
	cyl.height = 1.0
	cyl.radial_segments = 5
	root.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = BEAM_COLOR
	root.material_override = mat
	root.name = "DkBeam"
	add_child(root)
	return root

# ---------------------------------------------------------------------------
# 视觉同步（combat_manager _sync_list/_sync_visuals 模式）
# ---------------------------------------------------------------------------

# 树外（-s headless 测试）global_position 赋值每tick触发 get_global_transform
# "!is_inside_tree()" ERROR——树外用 local position（父链 Identity 时等价）。
static func _set_node_pos(node: Node3D, p: Vector3) -> void:
	if node.is_inside_tree():
		node.global_position = p
	else:
		node.position = p

func _entity_pose(ent: Dictionary) -> Quaternion:
	var qv: Variant = ent.get("q", null)
	if qv is Quaternion:
		return qv
	# q 缺失（首帧前）：由 heading 构造
	var hd: Dictionary = ent.get("heading", {"x": 0.0, "y": 0.0, "z": -1.0})
	var h := Vector3(float(hd.get("x", 0.0)), float(hd.get("y", 0.0)), float(hd.get("z", -1.0)))
	var nz := int(EnemyAI._js_or_f(ent.get("noseZ", null), 1.0))
	if nz == 0:
		nz = 1
	if h.length_squared() > 0.0:
		h = h.normalized()
	return EnemyAI._quat_from_unit_vectors(Vector3(0.0, 0.0, float(nz)), h)

func _sync_visuals(delta: float) -> void:
	var alive_vids := {}
	# W16b 距离剔除参照点（player 位置，set_player 镜像）。
	var pp_ref: Dictionary = st.get("player", {})
	var pp_x := float(pp_ref.get("x", 0.0))
	var pp_y := float(pp_ref.get("y", 0.0))
	var pp_z := float(pp_ref.get("z", 0.0))
	# --- enemies / friendlies / anomalies ---
	var groups := [
		["enemies", st.get("enemies", [])],
		["friendlies", st.get("friendlies", [])],
		["anomalies", st.get("anomalies", [])],
	]
	for g in groups:
		var gd: Array = g
		var kind := String(gd[0])
		var list: Array = gd[1]
		for ent in list:
			var ed: Dictionary = ent
			if not bool(ed.get("alive", true)):
				continue
			if not ed.has("_vid"):
				ed["_vid"] = _vid_next
				_vid_next += 1
			var vid := int(ed["_vid"])
			alive_vids[vid] = true
			var vtype := _visual_type(ed)
			var entry := _find_active(vid)
			var node: Node3D
			if entry.is_empty():
				node = _acquire(vtype)
				_active.append({"node": node, "owner": vid, "kind": kind, "vtype": vtype, "_lod": -1})
				ed["obj"] = node
			else:
				node = entry["node"]
			# W16b 距离剔除：超 CULL_DIST 隐藏池化视觉节点（仅可见性切换，节点留池；
			# 跳过位姿/光束同步）。上游可见性切换纪律（index.html 1842 设施 obj.visible、
			# 1935-1962 子弹池）复用；异象世界锚定、数量少，不剔除。
			if kind != "anomalies":
				var ex := float(ed.get("x", 0.0)) - pp_x
				var ey := float(ed.get("y", 0.0)) - pp_y
				var ez := float(ed.get("z", 0.0)) - pp_z
				if ex * ex + ey * ey + ez * ez > CULL_DIST_SQ:
					node.visible = false
					if _beam_nodes.has(vid):
						(_beam_nodes[vid] as MeshInstance3D).visible = false
					continue
				node.visible = true
			_set_node_pos(node, Vector3(float(ed.get("x", 0.0)), float(ed.get("y", 0.0)), float(ed.get("z", 0.0))))
			if kind == "anomalies":
				# updateAnomalies（9667）：旋转 + 浮动
				ed["t"] = float(ed.get("t", 0.0)) + delta
				var t := float(ed["t"])
				node.rotation = Vector3(sin(t * 0.3) * 0.3, t * 0.5, 0.0)
				_set_node_pos(node, Vector3(float(ed.get("x", 0.0)),
						float(ed.get("y", 0.0)) + sin(t * 0.8) * 14.0, float(ed.get("z", 0.0))))
			else:
				node.quaternion = _entity_pose(ed)
			# DK 激光束同步（Unit B5：beam 哨兵 + laserT>0 → 束节点可见）
			if bool(ed.get("dk", false)):
				_sync_beam(ed, vid)
	# --- 回收：active 中实体已死/已移除 → 节点回池（Unit B5：beam+obj 清除）---
	for i in range(_active.size() - 1, -1, -1):
		var e: Dictionary = _active[i]
		var vid := int(e["owner"])
		if not alive_vids.has(vid):
			var node: Node3D = e["node"]
			_release_node(node, String(e.get("vtype", "delta")))
			_active.remove_at(i)
			if _beam_nodes.has(vid):
				var bn: MeshInstance3D = _beam_nodes[vid]
				bn.visible = false
				_beam_free.append(bn)
				_beam_nodes.erase(vid)

func _find_active(vid: int) -> Dictionary:
	for e in _active:
		if int((e as Dictionary)["owner"]) == vid:
			return e
	return {}

func _sync_beam(ent: Dictionary, vid: int) -> void:
	# 上游 beam.visible=true 仅在 `laserT>0 && tgt && tgt.alive` 块内；else 分支隐藏
	# （目标死亡即隐藏——laserT 停减是上游怪癖，保留；可见性由本函数镜像）。
	var tgt_alive := false
	var tgt_v: Variant = ent.get("tgt", null)
	if tgt_v != null:
		tgt_alive = bool((tgt_v as Dictionary).get("alive", false))
	var has_beam := ent.get("beam", null) != null and float(ent.get("laserT", 0.0)) > 0.0 \
			and tgt_alive
	var bn: MeshInstance3D = _beam_nodes.get(vid, null)
	if not has_beam:
		if bn != null:
			bn.visible = false
		return
	if bn == null:
		bn = _make_beam()
		_beam_nodes[vid] = bn
	bn.visible = true
	# 机头下方炮口（上游 my2 = e.y + fw2.y*6 − 1.4）
	var q := _entity_pose(ent)
	var nz := int(EnemyAI._js_or_f(ent.get("noseZ", null), -1.0))
	if nz == 0:
		nz = 1
	var fw: Vector3 = q * Vector3(0.0, 0.0, float(nz))
	var muzzle := Vector3(float(ent.get("x", 0.0)), float(ent.get("y", 0.0)), float(ent.get("z", 0.0))) \
			+ fw * 6.0 + Vector3(0.0, -1.4, 0.0)
	var tgt: Variant = ent.get("tgt", null)
	if tgt == null:
		return
	var td: Dictionary = tgt
	var bv := Vector3(float(td.get("x", 0.0)), float(td.get("y", 0.0)), float(td.get("z", 0.0))) - muzzle
	var bl := bv.length()
	if bl < 1e-6:
		return
	# 束几何：底在原点沿 +Y 的单位圆柱 → 中点放置 + Y 轴对齐 + 长度缩放（上游 base-at-origin 等价）
	_set_node_pos(bn, muzzle + bv / bl * bl * 0.5)
	bn.quaternion = EnemyAI._quat_from_unit_vectors(Vector3(0.0, 1.0, 0.0), bv / bl)
	bn.scale = Vector3(1.0, bl, 1.0)

# ---------------------------------------------------------------------------
# 查询接口（测试/集成）
# ---------------------------------------------------------------------------

func active_count() -> int:
	return _active.size()

func pool_sizes() -> Dictionary:
	var out := {}
	for k in _pools:
		out[k] = (_pools[k] as Array).size()
	out["beam_free"] = _beam_free.size()
	out["beam_active"] = _beam_nodes.size()
	return out

func summon_dk() -> Variant:
	_ensure_state()
	return SpawnSystem.dk_summon(st)

func set_wing_cmd(mode: String) -> void:
	_ensure_state()
	SpawnSystem.set_wing_cmd(st, mode)
