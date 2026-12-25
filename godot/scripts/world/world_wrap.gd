# world_wrap.gd — 48 km 周期世界回绕纯逻辑移植（上游 index.html）：
#   wrapState 10034、shiftWorld 10035-10066、wrapWorld 10068-10075（边界 ±T_L/2=±24000）、
#   fafRespawn 12084-12100、killMarks 寿命 8980、假回波移除 6064-6068、
#   Unit-B3 审计修补（texts 未定义-x 守卫、ciwsEnts 随移、机场重定位重生契约、
#   fakeEchoes/killMarks 随移）——其中 texts 守卫/机场重定位契约按审计图实现
#   （当前 index.html shiftWorld 未含后两者，见 README WORLD-WRAP 注记）。
# 纯逻辑：状态由调用方注入（state dict 的各实体数组/单例），视觉节点以事件数据随移；
# 不依赖引擎时间/场景树。坐标单位 1=1 米。
class_name WorldWrap
extends RefCounted

const T_L := 48000.0
const HALF := 24000.0          # 回绕边界 ±T_L/2
const RESPAWN_Z_OFF := 650.0   # fafRespawn 跑道进近端偏移（上游 12091）
const RESPAWN_Y_OFF := 150.0
const KILLMARK_LIFE := 2.0     # 上游 8980：killMarks t>2 移除

var wrap_count := 0
var last_dx := 0.0
var last_dz := 0.0
var last_t := -1.0

func _is_dict(v) -> bool:
	return v is Dictionary and not (v as Dictionary).is_empty()

func _shift_dict(d: Dictionary, dx: float, dz: float) -> void:
	d["x"] = float(d.get("x", 0.0)) + dx
	d["z"] = float(d.get("z", 0.0)) + dz

func _shift_pos_dict(d: Dictionary, dx: float, dz: float) -> void:
	# 视觉节点位置字典（clouds/seaClouds 等）：仅 x/z
	d["x"] = float(d.get("x", 0.0)) + dx
	d["z"] = float(d.get("z", 0.0)) + dz

# ---- 统一回绕平移（上游 shiftWorld + Unit-B3 增补）----
# 返回事件：world_shifted（含逐类计数与重定位后机场坐标）。
func shift_world(state: Dictionary, dx: float, dz: float) -> Array:
	var events: Array = []
	var shifted := {}
	# 玩家 + 相机
	_shift_dict(state.get("player", {}), dx, dz)
	if _is_dict(state.get("camera", {})):
		_shift_pos_dict(state["camera"], dx, dz)
	# 实体类数组
	for key in ["enemies", "friendlies", "p_bullets", "e_bullets", "flares",
			"parts", "anomalies", "sam_sites", "fac_bullets", "facilities",
			"ciws_ents", "fake_echoes", "kill_marks"]:
		for e in state.get(key, []):
			_shift_dict(e, dx, dz)
			shifted[key] = int(shifted.get(key, 0)) + 1
	# 导弹 + 烟迹点
	for m in state.get("missiles", []):
		_shift_dict(m, dx, dz)
		for tr in m.get("trail", []):
			tr[0] = float(tr[0]) + dx
			tr[2] = float(tr[2]) + dz
		shifted["missiles"] = int(shifted.get("missiles", 0)) + 1
	# texts：Unit-B3 守卫——仅世界文本（有 x）随移；屏幕文本（addTextP 无 x）不触碰（防 NaN）
	for t in state.get("texts", []):
		if t.has("x"):
			t["x"] = float(t["x"]) + dx
			if t.has("z"):
				t["z"] = float(t["z"]) + dz
			shifted["texts"] = int(shifted.get("texts", 0)) + 1
	# 单例实体
	for key in ["banshee", "bg_banshee", "awacs", "b4", "road_anchor"]:
		if _is_dict(state.get(key, {})):
			_shift_dict(state[key], dx, dz)
			shifted[key] = 1
	# 机场位置（重定位追踪器）：fafRespawn 契约使用重定位后坐标，非裸 AF_X/AF_Z
	if _is_dict(state.get("airport", {})):
		_shift_dict(state["airport"], dx, dz)
		shifted["airport"] = 1
	# 云/海云（视觉位置）
	for key in ["clouds", "sea_clouds"]:
		for c in state.get(key, []):
			_shift_pos_dict(c, dx, dz)
			shifted[key] = int(shifted.get(key, 0)) + 1
	# CIWS 曳光池（x/z + 扫掠 prev px/pz）
	for b in state.get("ban_pool", []):
		b["x"] = float(b.get("x", 0.0)) + dx
		b["z"] = float(b.get("z", 0.0)) + dz
		b["px"] = float(b.get("px", 0.0)) + dx
		b["pz"] = float(b.get("pz", 0.0)) + dz
		shifted["ban_pool"] = int(shifted.get("ban_pool", 0)) + 1
	# 回绕状态记录（上游 10065-10066）
	wrap_count += 1
	last_dx = dx
	last_dz = dz
	events.append({"kind": "world_shifted", "dx": dx, "dz": dz, "count": wrap_count,
		"shifted": shifted,
		"airport": {"x": float(state.get("airport", {}).get("x", 0.0)),
			"z": float(state.get("airport", {}).get("z", 0.0))}})
	return events

# ---- 回绕判定（上游 wrapWorld 10068-10075）----
func wrap_world(state: Dictionary) -> Array:
	var pl: Dictionary = state.get("player", {})
	var dx := 0.0
	var dz := 0.0
	if float(pl.get("x", 0.0)) > HALF:
		dx = -T_L
	elif float(pl.get("x", 0.0)) < -HALF:
		dx = T_L
	if float(pl.get("z", 0.0)) > HALF:
		dz = -T_L
	elif float(pl.get("z", 0.0)) < -HALF:
		dz = T_L
	if dx != 0.0 or dz != 0.0:
		return shift_world(state, dx, dz)
	return []

# ---- 重生契约（上游 fafRespawn 12084-12100 + Unit-B3 重定位机场）----
func faf_respawn(state: Dictionary) -> Array:
	var ap: Dictionary = state.get("airport", {})
	var pl: Dictionary = state.get("player", {})
	pl["x"] = float(ap.get("x", 0.0))
	pl["z"] = float(ap.get("z", 0.0)) + RESPAWN_Z_OFF
	var y := float(ap.get("y", 0.0)) + RESPAWN_Y_OFF
	var tfn: Callable = state.get("terrain_height_fn", Callable())
	if tfn.is_valid():
		y = maxf(y, float(tfn.call(float(pl["x"]), float(pl["z"]))) + 140.0)
	pl["y"] = y
	pl["alive"] = true
	return [{"kind": "respawned", "x": float(pl["x"]), "y": y, "z": float(pl["z"])}]

# ---- 过期清理（镜像上游移除规则：假回波 t>life/!alive 6064-6068；killMarks t>2 8980）----
func prune_expired(state: Dictionary) -> Array:
	var events: Array = []
	var fe: Array = state.get("fake_echoes", [])
	for i in range(fe.size() - 1, -1, -1):
		var f: Dictionary = fe[i]
		if float(f.get("t", 0.0)) > float(f.get("life", 0.0)) or not bool(f.get("alive", true)):
			fe.remove_at(i)
			events.append({"kind": "pruned", "cls": "fake_echoes", "id": int(f.get("id", -1))})
	var km: Array = state.get("kill_marks", [])
	for i in range(km.size() - 1, -1, -1):
		var k: Dictionary = km[i]
		if float(k.get("t", 0.0)) > KILLMARK_LIFE:
			km.remove_at(i)
			events.append({"kind": "pruned", "cls": "kill_marks", "id": int(k.get("id", -1))})
	return events

func reset_for_game(state: Dictionary) -> void:
	wrap_count = 0
	last_dx = 0.0
	last_dz = 0.0
	last_t = -1.0
