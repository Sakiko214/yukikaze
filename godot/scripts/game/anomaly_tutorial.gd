# anomaly_tutorial.gd — 残差缺口 G5（异常体 post-spawn 行为）+ G7（教程文本端到端）纯逻辑移植。
# 上游锚点（index.html）：updateAnomalies 9663-9671（spin/tilt/bob 律）、updateRoadAnchor 9684-9687、
#   scan consider 6308（异常体为扫描候选）、world-wrap 随移 10050（WorldWrap 已移植）、
#   tutorialShown 状态 5601-5607、recon 教学文本 11525-11530、faf 教学 11846-11852、
#   spawnTutTarget 11561-11577、教学靶机 t>25 离场 8395-8397。
# Godot 契约对齐：spawn_system.TUTORIAL_EXIT_T=25（敌机 tick 已移植离场）、
#   mission_flow st["tutorial_recon_shown"] 锁存位；本模块补 G5 行为律 + G7 文本序列事件。
# 纯逻辑：状态注入（st 字典），视觉/文本/无线电以事件数组返回，接线方消费。
class_name AnomalyTutorial
extends RefCounted

# ---- 异常体律（上游 updateAnomalies 9663-9671）----
const ANOM_SPIN_RATE := 0.5          # rotation.y = t*0.5
const ANOM_TILT_AMP := 0.3           # rotation.x = sin(t*0.3)*0.3
const ANOM_TILT_RATE := 0.3
const ANOM_BOB_AMP := 14.0           # y + sin(t*0.8)*14
const ANOM_BOB_RATE := 0.8
# ---- 道路锚点律（上游 updateRoadAnchor 9684-9687）----
const ROAD_SPIN_RATE := 0.1
# ---- 扫描候选锥（上游 updateScan consider：吊舱 12000/0.985，非吊舱 2800/0.90）----
const POD_RANGE := 12000.0
const POD_DOT := 0.985
const NONPOD_RANGE := 2800.0
const NONPOD_DOT := 0.90
# ---- 教程（上游 11525-11530 / 11846-11852 / 11561-11577 / 8395-8397）----
const TUT_EXIT_T := 25.0
const TUT_TARGET_HP := 4.0
const TUT_TEXT_RECON := [
	["教学 // 3 吊舱下视扫描 · 100% 后自动上传数据", 3.2, "hudAmber"],
	["教学 // Tab 锁定 · J 导弹 · H 隐显 HUD · O 观察目标", 3.2, "hud"],
]
const TUT_TEXT_FAF := [
	["教学 // 机炮击落前方慢速靶机（任意开火跳过）", 3.2, "hudAmber"],
	["教学 // Shift 加力 · 右键开镜 · 1 导弹 · 2 干扰弹 · F 鼠标控制", 3.2, "hud"],
]
const TUT_RADIO := {"callsign": "僚机",
	"text": "长机，先拿前方靶机练练机炮，跟着感觉走", "radio_kind": "chat"}

# ---- G5：异常体 post-spawn 行为（spin/tilt/bob；无寿命——上游持久实体，回绕随移由 WorldWrap 负责）----
func update_anomalies(st: Dictionary, dt: float) -> Array:
	var events: Array = []
	for i in st.get("anomalies", []).size():
		var a: Dictionary = st["anomalies"][i]
		if not bool(a.get("alive", false)):
			continue
		a["t"] = float(a.get("t", 0.0)) + dt
		var t := float(a["t"])
		events.append({"kind": "anomaly_visual", "id": int(a.get("id", i)),
			"rot_y": t * ANOM_SPIN_RATE,
			"rot_x": sin(t * ANOM_TILT_RATE) * ANOM_TILT_AMP,
			"pos": Vector3(float(a.get("x", 0.0)),
				float(a.get("y", 0.0)) + sin(t * ANOM_BOB_RATE) * ANOM_BOB_AMP,
				float(a.get("z", 0.0)))})
	return events

func update_road_anchor(st: Dictionary, dt: float) -> Array:
	var ra: Dictionary = st.get("road_anchor", {})
	if ra.is_empty():
		return []
	ra["t"] = float(ra.get("t", 0.0)) + dt
	return [{"kind": "road_anchor_visual", "rot_y": float(ra["t"]) * ROAD_SPIN_RATE}]

# ---- G5 交互：异常体为扫描候选（上游 updateScan consider 6308；锥参数同 pod_scan）----
func anomaly_scan_candidate(st: Dictionary, a: Dictionary) -> bool:
	var pl: Dictionary = st.get("player", {})
	var d3 := Vector3(float(a.get("x", 0.0)) - float(pl.get("x", 0.0)),
		float(a.get("y", 0.0)) - float(pl.get("y", 0.0)),
		float(a.get("z", 0.0)) - float(pl.get("z", 0.0)))
	var d := maxf(d3.length(), 1.0)
	var pod_on := bool(st.get("pod_on", false))
	var rng := POD_RANGE if pod_on else NONPOD_RANGE
	var dot_min := POD_DOT if pod_on else NONPOD_DOT
	if d > rng:
		return false
	var f: Vector3 = pl.get("fwd", Vector3(0.0, 0.0, -1.0))
	return d3.dot(f) / d >= dot_min

# ---- G7：教程序列（锁存位与 mission_flow/spawn_system 契约对齐）----
func _flag_key(mode: String) -> String:
	return "tutorial_recon_shown" if mode == "recon" else "tutorial_faf_shown"

func tutorial_arm(st: Dictionary, mode: String) -> Array:
	var key := _flag_key(mode)
	if bool(st.get(key, false)):
		return []                      # 锁存：单次会话内不重发（上游 localStorage 语义）
	st[key] = true
	var events: Array = []
	var texts := TUT_TEXT_RECON if mode == "recon" else TUT_TEXT_FAF
	for row in texts:
		events.append({"kind": "text", "text": row[0], "life": row[1], "color": row[2]})
	if mode == "faf":
		events.append({"kind": "radio", "callsign": TUT_RADIO["callsign"],
			"text": TUT_RADIO["text"], "radio_kind": TUT_RADIO["radio_kind"]})
		events.append({"kind": "tutorial_target_spawn", "spec": _tut_target_spec(st)})
		st["tut_target"] = _tut_target_spec(st)
	return events

static func _tut_target_spec(st: Dictionary) -> Dictionary:
	# 上游 spawnTutTarget 11561-11577：和平慢速靶机（delta 型、hp4、tutorial 旗、玩家前 1400m）
	var pl: Dictionary = st.get("player", {})
	var f: Vector3 = pl.get("fwd", Vector3(0.0, 0.0, -1.0))
	return {"type": "delta", "alive": true, "hp": TUT_TARGET_HP, "hp_max": TUT_TARGET_HP,
		"x": float(pl.get("x", 0.0)) + f.x * 1400.0,
		"y": float(pl.get("y", 0.0)) - 30.0,
		"z": float(pl.get("z", 0.0)) + f.z * 1400.0,
		"spd": 60.0, "r": 14.0, "t": 0.0, "tutorial": true, "peaceful": true,
		"ai": "jam", "dying": 0.0}

# ---- G7：教程靶机 tick（t>25 离场 = 上游 8395-8397 / spawn_system TUTORIAL_EXIT_T）----
func tutorial_tick(st: Dictionary, dt: float) -> Array:
	var events: Array = []
	var t: Dictionary = st.get("tut_target", {})
	if t.is_empty():
		return events
	t["t"] = float(t.get("t", 0.0)) + dt
	if not bool(t.get("alive", false)):
		events.append({"kind": "tutorial_target_exit", "reason": "killed", "t": float(t["t"])})
		st["tut_target"] = {}
		return events
	if float(t["t"]) > TUT_EXIT_T:
		t["alive"] = false
		events.append({"kind": "tutorial_target_exit", "reason": "timeout", "t": float(t["t"])})
		st["tut_target"] = {}
	return events

# ---- G7：任意开火跳过（上游 11845 注释"任意开火跳过"= 击落 hp4 靶机）----
func tutorial_kill(st: Dictionary, dmg: float) -> Array:
	var events: Array = []
	var t: Dictionary = st.get("tut_target", {})
	if t.is_empty() or not bool(t.get("alive", false)):
		return events
	t["hp"] = float(t.get("hp", 0.0)) - dmg
	if float(t["hp"]) <= 0.0:
		t["alive"] = false
		events.append({"kind": "tutorial_target_exit", "reason": "killed", "t": float(t.get("t", 0.0))})
		st["tut_target"] = {}
	return events

# ---- 完成条件：锁存位已置 且（recon 无靶机 / faf 靶机已离场）----
func is_complete(st: Dictionary, mode: String) -> bool:
	if not bool(st.get(_flag_key(mode), false)):
		return false
	if mode == "recon":
		return true
	var t: Dictionary = st.get("tut_target", {})
	return t.is_empty() or not bool(t.get("alive", false))

func reset_for_game(st: Dictionary) -> void:
	# 锁存位保留（上游 localStorage 跨局锁存）；仅清靶机与异常体计时无关项
	st["tut_target"] = {}
