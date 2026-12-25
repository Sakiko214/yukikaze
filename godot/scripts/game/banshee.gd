# banshee.gd — 班西女妖（巨型空中母舰）纯逻辑移植（上游 index.html 锚点）：
#   BAN_WING/BAN_ENGINES 5010-5016、BAN_PARTS/BAN_TURRETS 6313-6340（当前树锚点）、
#   bansheeHit 8984-8995（1.5× 部位命中球）、spawnBanshee 8996-9014、
#   bansheeFlak 9015-9030、updateBanshee 9031-9078、finishBanshee 9079-9088、
#   spawnBgBanshee/updateBgBanshee 9089-9120、updateBansheeEnv 9139-9176、
#   banPool/CIWS/AAM 防御 9192-9294、updateBanBullets 9295-9320、
#   killEnemy banshee 分支 8546-8549（dying=3.2）、announce 横幅 11517-11518。
# 结束条件（移植设计）：整船 hp ≤ 0，或全部"可达部位"（中心×1.5 在 hull 球 14500 内；
#   外翼梢 ×1.5 偏移超球不可命中，同上游 bansheeHit 门）destroyed → dying 3.2s → finish。
# 纯逻辑：状态由调用方注入（state dict），视觉/音频/弹体生成以事件数据发出；
# 部位 hp/destroyed 为移植设计（上游仅有整船 hp + 部位类别倍率 1/2/3）：
#   part.hp = PART_HP_BASE × cat；命中伤害 = base_dmg × cat（机炮 base 1 / 导弹 30，对齐上游）。
class_name BansheeSystem
extends RefCounted

const HULL_SPHERE := 14500.0
const PART_SCALE := 1.5
const PART_HP_BASE := 60.0
const DYING_TIME := 3.2
const FLAK_RANGE := 11000.0
const FLAK_SPEED := 700.0
const FLAK_BULLET := {"r": 14.0, "life": 3.0, "dmg": 6.0}
const CIWS_RANGE := 5000.0
const AAM_RANGE := 10000.0
const AAM_MAX := 8
const BAN_POOL_MAX := 1600
const CRUISE_ALT := 4200.0
const CRUISE_MIN := 3800.0
const CRUISE_MAX := 4600.0
const CRUISE_SPEED := 55.0
const CRUISE_VS := 14.0
const BG_SPEED := 42.0
const BG_TURN_BACK := 30000.0
const E_BULLETS_MAX := 48
const ANNOUNCE_TEXT := "WARNING // 巨型空中航母 BANSHEE"

const BAN_WING := {
	"upper": {"rootZ": 1400.0, "tipZ": 4600.0, "halfSpan": 9800.0},
	"lower": {"rootZ": -600.0, "tipZ": -4200.0, "halfSpan": 9000.0},
	"mid": {"rootZ": 3200.0, "tipZ": 5200.0, "halfSpan": 5200.0},
}
const BAN_ENGINES := [
	[-5400.0, 890.0, 3050.0], [5400.0, 890.0, 3050.0],
	[-8300.0, 960.0, 4210.0], [8300.0, 960.0, 4210.0],
	[-4950.0, -10.0, -2010.0], [4950.0, -10.0, -2010.0],
	[-7650.0, 40.0, -3450.0], [7650.0, 40.0, -3450.0],
]
const BAN_TURRETS := [
	[400.0, 620.0, 3400.0], [-400.0, 620.0, 3400.0],
	[400.0, 620.0, -1200.0], [-400.0, 620.0, -1200.0],
	[400.0, 620.0, -3400.0], [-400.0, 620.0, -3400.0],
]
const WING_STOPS := [
	["upper", [2500.0, 6000.0, 9500.0, 12500.0], 700.0, 780.0, 980.0],
	["lower", [2500.0, 5500.0, 8500.0, 10200.0], 600.0, -80.0, 60.0],
	["mid", [2200.0, 5000.0, 7800.0], 550.0, 900.0, 1100.0],
]

var current: Dictionary = {}
var bg: Dictionary = {}
var ban_pool: Array = []
var ban_stats := {"ciwsFire": 0, "ciwsHit": 0, "mslFire": 0, "mslHit": 0, "tgtN": 0}
var _rng := RandomNumberGenerator.new()
# 防御节奏计时器（上游 9194 全局量）
var _ban_scan_cd := 0.0
var _ban_burst_t := 0.0
var _ban_pause_t := 0.0
var _ban_fire_cd := 0.0
var _ban_msl_cd := 6.0
var _ban_radio_cd := 0.0
var _ban_msl_radio_cd := 0.0
var _ban_tgt_list: Array = []
var _env_cd := 0.0
var _env_radio_cd := 0.0
var _env_hud_cd := 0.0

func seed_rng(s: int) -> void:
	_rng.seed = s

# ---- 部位数据表（上游 BAN_PARTS 5441-5462）----
func build_parts() -> Array:
	var p: Array = []
	for e3 in BAN_ENGINES:
		p.append(_part(e3[0], e3[1], e3[2], 250.0, 2))
	p.append(_part(0.0, 700.0, 2600.0, 520.0, 1))
	p.append(_part(0.0, 500.0, 4200.0, 560.0, 1))
	# 上游 6317：[0, 500, -1200, 540, 1]——原移植误写 oy=300（与尾部 [0,300,±5000] 混淆），已校正。
	p.append(_part(0.0, 500.0, -1200.0, 540.0, 1))
	p.append(_part(0.0, 700.0, 3000.0, 330.0, 3))
	p.append(_part(0.0, 300.0, 5000.0, 620.0, 1))
	p.append(_part(0.0, 300.0, -5000.0, 660.0, 1))
	for ws in WING_STOPS:
		var wg: Dictionary = BAN_WING[ws[0]]
		var stops: Array = ws[1]
		var wr: float = ws[2]
		var y_root: float = ws[3]
		var y_tip: float = ws[4]
		for sx in stops:
			var t2: float = sx / float(wg["halfSpan"])
			var wy: float = (1.0 - t2) * y_root + t2 * y_tip
			var wz: float = (1.0 - t2) * float(wg["rootZ"]) + t2 * float(wg["tipZ"])
			p.append(_part(sx, wy, wz, wr, 1))
			p.append(_part(-sx, wy, wz, wr, 1))
	return p

func _part(ox: float, oy: float, oz: float, r: float, cat: int) -> Dictionary:
	return {"ox": ox, "oy": oy, "oz": oz, "r": r, "cat": cat,
		"hp": PART_HP_BASE * float(cat), "destroyed": false}

# ---- 生成（上游 spawnBanshee 8996-9014 + announce 11517-11518）----
# 返回事件数组（含 announce，每次生成恰一条）。
func spawn_banshee(state: Dictionary, n: int = 1) -> Array:
	var pl: Dictionary = state.get("player", {})
	var e := {
		"type": "banshee", "huge": true, "ai": "none",
		"x": float(pl.get("x", 0.0)) + _rng.randf_range(-700.0, 700.0),
		"y": CRUISE_ALT + _rng.randf_range(-200.0, 200.0),
		"z": float(pl.get("z", 0.0)) - 16000.0,
		"yaw": 0.0, "pitch": 0.0, "roll": 0.0, "vx": 0.0, "spd": 0.0, "r": 780.0,
		"hp": 800.0 + float(n - 1) * 220.0, "maxHp": 0.0, "t": 0.0,
		"fireT": 2.5, "mslT": 6.0, "score": 9000.0, "flash": 0.0,
		"alive": true, "dying": 0.0, "state": "cruise", "smokeT": 0.0,
		"parts": build_parts(), "lights_on": false,
	}
	e["maxHp"] = e["hp"]
	current = e
	return [{"kind": "announce", "text": ANNOUNCE_TEXT, "duration": 3.0, "spawn_n": n}]

func spawn_bg_banshee(state: Dictionary) -> Array:
	if not bg.is_empty():
		return []
	bg = {"obj": null, "x": float(state.get("bg_x", 0.0)), "y": CRUISE_ALT,
		"z": float(state.get("bg_z", 60000.0)), "yaw": 0.25, "t": 0.0,
		"type": "banshee", "r": 2000.0, "alive": true, "scale": 0.21,
		"lights_on": false}
	return [{"kind": "bg_banshee_spawned"}]

# ---- 部位命中球（上游 bansheeHit 8984-8995；跳过已毁部位）----
# 返回命中部位类别（1/2/3），0=未命中/仅 hull 球内无部位。
func part_category_at(point: Vector3) -> int:
	if current.is_empty():
		return 0
	var d3 := point - Vector3(float(current["x"]), float(current["y"]), float(current["z"]))
	if d3.length_squared() > HULL_SPHERE * HULL_SPHERE:
		return 0
	var c := float(current["x"]) * PART_SCALE
	for p in current["parts"]:
		if bool(p["destroyed"]):
			continue
		var pc := Vector3(float(current["x"]) + float(p["ox"]) * PART_SCALE,
			float(current["y"]) + float(p["oy"]) * PART_SCALE,
			float(current["z"]) + float(p["oz"]) * PART_SCALE)
		var rr := float(p["r"]) * PART_SCALE + 12.0
		if point.distance_squared_to(pc) < rr * rr:
			return int(p["cat"])
	return 0

# 命中应用：伤害 = base_dmg × cat（对齐上游 机炮 hp-=cat、导弹 hp-=30×cat）。
func apply_part_damage(point: Vector3, base_dmg: float) -> int:
	var cat := part_category_at(point)
	if cat > 0:
		var d3 := point - Vector3(float(current["x"]), float(current["y"]), float(current["z"]))
		for p in current["parts"]:
			if bool(p["destroyed"]):
				continue
			var pc := Vector3(float(current["x"]) + float(p["ox"]) * PART_SCALE,
				float(current["y"]) + float(p["oy"]) * PART_SCALE,
				float(current["z"]) + float(p["oz"]) * PART_SCALE)
			var rr := float(p["r"]) * PART_SCALE + 12.0
			if point.distance_squared_to(pc) < rr * rr:
				p["hp"] = float(p["hp"]) - base_dmg * float(cat)
				if float(p["hp"]) <= 0.0:
					p["destroyed"] = true
				break
	current["hp"] = float(current["hp"]) - base_dmg * float(cat)
	current["flash"] = 0.12
	_check_finish_trigger()
	return cat

func _check_finish_trigger() -> void:
	if not bool(current.get("alive", true)):
		return
	# 可达集 = 部位中心 ×1.5 在 hull 球 14500 内（上游 bansheeHit 同门：
	# 外翼梢 ×1.5 偏移超出 hull 球，物理上不可命中）；全部可达部位毁 → 结束。
	var all_dead := true
	for p in current["parts"]:
		if bool(p["destroyed"]):
			continue
		var oc := Vector3(float(p["ox"]), float(p["oy"]), float(p["oz"])) * PART_SCALE
		if oc.length() <= HULL_SPHERE and float(p["hp"]) > 0.0:
			all_dead = false
			break
	if float(current["hp"]) <= 0.0 or all_dead:
		if float(current["dying"]) <= 0.0:
			current["dying"] = DYING_TIME   # 上游 killEnemy banshee 分支

# ---- 主更新（上游 updateBanshee 9031-9078）----
func update_banshee(state: Dictionary, dt: float) -> Array:
	var events: Array = []
	if current.is_empty():
		return events
	var e := current
	if float(e["flash"]) > 0.0:
		e["flash"] -= dt
	if float(e["dying"]) > 0.0:
		e["dying"] -= dt
		if _rng.randf() < 0.55:
			events.append({"kind": "boom", "scale": 3.0,
				"pos": Vector3(float(e["x"]) + _rng.randf_range(-1600.0, 1600.0),
					float(e["y"]) + _rng.randf_range(-250.0, 350.0),
					float(e["z"]) + _rng.randf_range(-3200.0, 3200.0))})
		if float(e["dying"]) <= 0.0:
			events.append_array(finish_banshee(e, state))
		return events
	e["t"] = float(e["t"]) + dt
	e["yaw"] = sin(float(e["t"]) * 0.045) * 0.14
	e["pitch"] = sin(float(e["t"]) * 0.03) * 0.02
	e["roll"] = sin(float(e["t"]) * 0.05) * -0.06
	var f := Vector3(sin(float(e["yaw"])), 0.0, cos(float(e["yaw"])))
	e["x"] = float(e["x"]) + f.x * CRUISE_SPEED * dt
	e["z"] = float(e["z"]) + f.z * CRUISE_SPEED * dt
	if float(e["y"]) < CRUISE_MIN:
		e["y"] = float(e["y"]) + CRUISE_VS * dt
	elif float(e["y"]) > CRUISE_MAX:
		e["y"] = float(e["y"]) - CRUISE_VS * dt
	var tfn: Callable = state.get("terrain_height_fn", Callable())
	if tfn.is_valid():
		var gY := float(tfn.call(float(e["x"]), float(e["z"]))) + 320.0
		if float(e["y"]) < gY:
			e["y"] = gY
	e["smokeT"] = float(e["smokeT"]) - dt
	if float(e["hp"]) < float(e["maxHp"]) * 0.5 and float(e["smokeT"]) <= 0.0:
		e["smokeT"] = 0.5
		events.append({"kind": "smoke", "scale": 1.6})
	var ratio := float(e["hp"]) / float(e["maxHp"])
	var ph := 1 if ratio > 0.66 else (2 if ratio > 0.33 else 3)
	e["phase"] = ph
	e["fireT"] = float(e["fireT"]) - dt
	if float(e["fireT"]) <= 0.0:
		e["fireT"] = 0.8 if ph == 3 else (1.0 if ph == 2 else 1.2)
		events.append(_flak(e, ph, state))
	if ph >= 2:
		e["mslT"] = float(e["mslT"]) - dt
		if float(e["mslT"]) <= 0.0:
			e["mslT"] = 4.5 if ph == 3 else 6.5
			var hostile_n := 0
			for m in state.get("missiles", []):
				if bool(m.get("hostile", false)) and bool(m.get("alive", true)):
					hostile_n += 1
			if hostile_n < 4:
				var pl2: Dictionary = state.get("player", {})
				var msl: Array = []
				for i in 2:
					var side := -1.0 if i == 0 else 1.0
					var mx := float(e["x"]) + side * 900.0
					var my := float(e["y"]) + 200.0
					var mz := float(e["z"]) + _rng.randf_range(-2200.0, 2200.0)
					var dv := Vector3(float(pl2.get("x", 0.0)) - mx,
						float(pl2.get("y", 0.0)) - (my - 24.0),
						float(pl2.get("z", 0.0)) - mz)
					var dl := maxf(dv.length(), 1.0)
					msl.append({"x": mx, "y": my - 24.0, "z": mz,
						"vx": dv.x / dl * 300.0, "vy": dv.y / dl * 300.0, "vz": dv.z / dl * 300.0,
						"hostile": true, "turn": 1.6, "spd": 300.0, "life": 7.0,
						"t": 0.0, "boost": 0.2, "alive": true})
				events.append({"kind": "ban_missiles", "missiles": msl,
					"warning": "MISSILE WARNING"})
	events.append_array(update_banshee_defense(state, dt))
	events.append_array(update_banshee_env(state, dt, e))
	return events

# ---- 女妖 flak 炮（玩家方向，提前量 lead=d/700*0.6；上游 bansheeFlak 9015-9030）----
func _flak(e: Dictionary, ph: int, state: Dictionary) -> Dictionary:
	var pl: Dictionary = state.get("player", {})
	var bullets: Array = []
	for tr in BAN_TURRETS:
		var tx: float = float(e["x"]) + float(tr[0])
		var ty: float = float(e["y"]) + float(tr[1])
		var tz: float = float(e["z"]) + float(tr[2])
		var dv := Vector3(float(pl.get("x", 0.0)) - tx, float(pl.get("y", 0.0)) - ty,
			float(pl.get("z", 0.0)) - tz)
		var d := maxf(dv.length(), 1.0)
		if d > FLAK_RANGE:
			continue
		var lead := d / FLAK_SPEED * 0.6
		var dir := dv / d
		var vel := dir * FLAK_SPEED + Vector3(float(pl.get("vx", 0.0)),
			float(pl.get("vy", 0.0)), float(pl.get("vz", 0.0))) * lead
		var n := 3 if ph == 3 else 2
		for k in n:
			bullets.append({"x": tx, "y": ty, "z": tz,
				"vx": vel.x + _rng.randf_range(-25.0, 25.0),
				"vy": vel.y + _rng.randf_range(-25.0, 25.0),
				"vz": vel.z + _rng.randf_range(-25.0, 25.0),
				"r": 14.0, "life": 3.0, "dmg": 6.0, "t": 0.0, "alive": true})
	return {"kind": "flak_burst", "phase": ph, "turrets_in_range": true, "bullets": bullets}

# ---- 自动防御（只攻击 JAM 阵营；上游 banTargets/updateBansheeDefense 9195-9294）----
func ban_targets(host: Dictionary, state: Dictionary) -> Array:
	var list: Array = []
	for e in state.get("enemies", []):
		if not bool(e.get("alive", true)):
			continue
		if float(e.get("dying", 0.0)) > 0.0:
			continue
		if e.get("type") == "banshee" or e.get("id") == host.get("id"):
			continue
		if not (e.get("ai") == "jam" or bool(e.get("special", false))):
			continue
		if bool(e.get("mimic", false)) and not bool(e.get("mimic_done", false)):
			continue
		var d3 := Vector3(float(e["x"]), float(e["y"]), float(e["z"])) - \
			Vector3(float(host["x"]), float(host["y"]), float(host["z"]))
		if d3.length_squared() > AAM_RANGE * AAM_RANGE:
			continue
		list.append(e)
	return list

func _ban_pick(host: Dictionary, list: Array, max_d: float) -> Dictionary:
	var best: Dictionary = {}
	var bd := max_d * max_d
	for e in list:
		if not bool(e.get("alive", true)) or float(e.get("dying", 0.0)) > 0.0:
			continue
		var d3 := Vector3(float(e["x"]), float(e["y"]), float(e["z"])) - \
			Vector3(float(host["x"]), float(host["y"]), float(host["z"]))
		var dd := d3.length_squared()
		if dd < bd:
			bd = dd
			best = e
	return best

var _ban_aam_count := 0

func update_banshee_defense(state: Dictionary, dt: float) -> Array:
	var events: Array = []
	var host := current if not current.is_empty() else bg
	if host.is_empty() or not bool(host.get("alive", true)):
		return events
	if state.get("mode") != null and state.get("mode") != "playing":
		return events
	_ban_scan_cd -= dt
	_ban_burst_t -= dt
	_ban_pause_t -= dt
	_ban_msl_cd -= dt
	_ban_radio_cd -= dt
	_ban_msl_radio_cd -= dt
	if _ban_scan_cd <= 0.0:
		_ban_scan_cd = 0.25
		_ban_tgt_list = ban_targets(host, state)
		ban_stats["tgtN"] = _ban_tgt_list.size()
	var near := _ban_pick(host, _ban_tgt_list, CIWS_RANGE)
	var far := _ban_pick(host, _ban_tgt_list, AAM_RANGE)
	if not near.is_empty():
		if _ban_radio_cd <= 0.0:
			_ban_radio_cd = 20.0
			events.append({"kind": "radio", "callsign": "BANSHEE",
				"text": "BANSHEE CIWS ACTIVE / 近防系统接战", "radio_kind": "info"})
		if _ban_pause_t <= 0.0:
			_ban_burst_t = 0.45
			_ban_pause_t = 0.7
		if _ban_burst_t > 0.0:
			_ban_fire_cd -= dt
			while _ban_fire_cd <= 0.0:
				_ban_fire_cd += 0.025
				_fire_ciws(host, near)
				events.append({"kind": "ciws_shot", "stats_ciws": int(ban_stats["ciwsFire"])})
	if not far.is_empty() and _ban_msl_cd <= 0.0:
		_ban_msl_cd = _rng.randf_range(4.0, 7.0)
		var n := 1 + (1 if _rng.randf() < 0.5 else 0)
		for _i in n:
			if _ban_aam_count < AAM_MAX:
				_fire_aam(host, far)
				_ban_aam_count += 1
				if _ban_msl_radio_cd <= 0.0:
					_ban_msl_radio_cd = 12.0
					events.append({"kind": "radio", "callsign": "BANSHEE",
						"text": "BANSHEE MISSILE LAUNCH / 格斗弹发射", "radio_kind": "info"})
	return events

func _fire_ciws(host: Dictionary, tgt: Dictionary) -> void:
	var ms := float(host.get("r", 520.0))
	var dv := Vector3(float(tgt["x"]), float(tgt["y"]), float(tgt["z"])) - \
		Vector3(float(host["x"]), float(host["y"]), float(host["z"]))
	var dl := maxf(dv.length(), 1.0)
	var mi := int(float(ban_stats["ciwsFire"]) / 4.0) % 10
	var a := float(mi) / 10.0 * TAU
	var sx := float(host["x"]) + cos(a) * ms * 0.72
	var sy := float(host["y"]) + ms * 0.06
	var sz := float(host["z"]) + sin(a) * ms * 0.9
	var lead := dl / 2000.0 * 0.9
	var tp := Vector3(float(tgt["x"]) + float(tgt.get("vx", 0.0)) * lead,
		float(tgt["y"]) + float(tgt.get("vy", 0.0)) * lead,
		float(tgt["z"]) + float(tgt.get("vz", 0.0)) * lead)
	var tv := tp - Vector3(sx, sy, sz)
	var tl := maxf(tv.length(), 1.0)
	# 上游语义（9231-9235）：池满 shift 复用旧对象，否则新对象，随后 push
	var b: Dictionary = {}
	if ban_pool.size() >= BAN_POOL_MAX:
		b = ban_pool.pop_front()
	b["x"] = sx
	b["y"] = sy
	b["z"] = sz
	b["px"] = sx
	b["py"] = sy
	b["pz"] = sz
	b["vx"] = tv.x / tl * 2000.0
	b["vy"] = tv.y / tl * 2000.0
	b["vz"] = tv.z / tl * 2000.0
	b["t"] = 0.0
	b["life"] = minf(3.0, dl / 2000.0 + 0.3)
	b["alive"] = true
	b["dmg"] = 2.0
	b["tgt"] = tgt.get("id", -1)
	ban_pool.push_back(b)
	ban_stats["ciwsFire"] = int(ban_stats["ciwsFire"]) + 1

func _fire_aam(host: Dictionary, tgt: Dictionary) -> void:
	var ms := float(host.get("r", 520.0))
	var a := _rng.randf() * TAU
	var sx := float(host["x"]) + cos(a) * ms * 0.85
	var sy := float(host["y"]) - ms * 0.05
	var sz := float(host["z"]) + sin(a) * ms * 0.85
	var dv := Vector3(float(tgt["x"]), float(tgt["y"]), float(tgt["z"])) - Vector3(sx, sy, sz)
	var d := maxf(dv.length(), 1.0)
	_ban_aam_live.append({"x": sx, "y": sy, "z": sz,
		"vx": dv.x / d * 300.0, "vy": dv.y / d * 300.0 + 40.0, "vz": dv.z / d * 300.0,
		"ban_aam": true, "turn": 1.8, "spd": 650.0, "life": 15.0, "t": 0.0,
		"boost": 0.3, "tgt": tgt.get("id", -1), "alive": true})
	ban_stats["mslFire"] = int(ban_stats["mslFire"]) + 1

var _ban_aam_live: Array = []

# ---- CIWS 曳光弹池更新（上游 updateBanBullets 9295-9320）----
func update_ban_bullets(dt: float, targets: Array) -> Array:
	var events: Array = []
	for i in range(ban_pool.size() - 1, -1, -1):
		var b: Dictionary = ban_pool[i]
		if not bool(b["alive"]):
			ban_pool.remove_at(i)
			continue
		b["t"] = float(b["t"]) + dt
		b["life"] = float(b["life"]) - dt
		b["px"] = b["x"]
		b["py"] = b["y"]
		b["pz"] = b["z"]
		b["x"] = float(b["x"]) + float(b["vx"]) * dt
		b["y"] = float(b["y"]) + float(b["vy"]) * dt
		b["z"] = float(b["z"]) + float(b["vz"]) * dt
		if float(b["life"]) <= 0.0:
			b["alive"] = false
			ban_pool.remove_at(i)
			continue
		var tgt := {}
		for t in targets:
			if int(t.get("id", -2)) == int(b["tgt"]):
				tgt = t
				break
		if not tgt.is_empty() and bool(tgt.get("alive", true)) \
			and float(tgt.get("dying", 0.0)) <= 0.0:
			var rr := 30.0 + float(tgt.get("hitR", tgt.get("r", 30.0)))
			if _seg_dist2(float(b["px"]), float(b["py"]), float(b["pz"]),
				float(b["x"]), float(b["y"]), float(b["z"]),
				float(tgt["x"]), float(tgt["y"]), float(tgt["z"])) < rr * rr:
				b["alive"] = false
				ban_pool.remove_at(i)
				ban_stats["ciwsHit"] = int(ban_stats["ciwsHit"]) + 1
				if not tgt.has("hp"):
					tgt["alive"] = false
					events.append({"kind": "ciws_hit_missile", "tgt": int(b["tgt"])})
				else:
					tgt["hp"] = float(tgt["hp"]) - float(b["dmg"])
					tgt["flash"] = 0.1
					events.append({"kind": "ciws_hit", "tgt": int(b["tgt"]),
						"hp": float(tgt["hp"])})
					if float(tgt["hp"]) <= 0.0 and not bool(tgt.get("special", false)):
						tgt["alive"] = false
						events.append({"kind": "enemy_killed", "tgt": int(b["tgt"])})
	if ban_pool.size() > BAN_POOL_MAX:
		ban_pool.resize(BAN_POOL_MAX)
	return events

func _seg_dist2(ax: float, ay: float, az: float, bx: float, by: float, bz: float,
		px: float, py: float, pz: float) -> float:
	var abx := bx - ax
	var aby := by - ay
	var abz := bz - az
	var apx := px - ax
	var apy := py - ay
	var apz := pz - az
	var ll := abx * abx + aby * aby + abz * abz
	var t: float = 0.0
	if ll > 0.0:
		t = clamp((apx * abx + apy * aby + apz * abz) / ll, 0.0, 1.0)
	var cx := ax + abx * t - px
	var cy := ay + aby * t - py
	var cz := az + abz * t - pz
	return cx * cx + cy * cy + cz * cz

# ---- 结束序列（上游 finishBanshee 9079-9088）----
func finish_banshee(e: Dictionary, state: Dictionary) -> Array:
	e["alive"] = false
	e["state"] = "done"
	state["score"] = float(state.get("score", 0.0)) + float(e["score"])
	current = {}
	return [{"kind": "banshee_finished", "score": e["score"], "shake": 18.0, "flash": 0.7}]

# ---- 环境互动（上游 updateBansheeEnv 9139-9176）----
func update_banshee_env(state: Dictionary, dt: float, e: Dictionary) -> Array:
	var events: Array = []
	if e.is_empty() or not bool(e.get("alive", true)):
		return events
	e["lights_on"] = fmod(float(e["t"]), 1.4) < 0.9
	var pl: Dictionary = state.get("player", {})
	var dp := Vector3(float(e["x"]), float(e["y"]), float(e["z"])) - \
		Vector3(float(pl.get("x", 0.0)), float(pl.get("y", 0.0)), float(pl.get("z", 0.0)))
	_env_cd -= dt
	_env_radio_cd -= dt
	_env_hud_cd -= dt
	if dp.length() < 9000.0 and _env_hud_cd <= 0.0:
		_env_hud_cd = 14.0
		events.append({"kind": "adiz_hud", "text": "BANSHEE 防空识别区 // 中继可用"})
	if _env_cd <= 0.0:
		var tgt: Dictionary = {}
		var bd := 4200.0 * 4200.0
		for en in state.get("enemies", []):
			if not bool(en.get("alive", true)) or float(en.get("dying", 0.0)) > 0.0:
				continue
			if en.get("ai") != "jam" or bool(en.get("special", false)) or bool(en.get("mimic", false)):
				continue
			var dx := float(en["x"]) - float(e["x"])
			var dz := float(en["z"]) - float(e["z"])
			var dd := dx * dx + dz * dz
			if dd < bd:
				bd = dd
				tgt = en
		if not tgt.is_empty():
			_env_cd = _rng.randf_range(18.0, 30.0)
			var salvo: Array = []
			for k in 5:
				var dv := Vector3(float(tgt["x"]) - float(e["x"]) + _rng.randf_range(-500.0, 500.0),
					float(tgt["y"]) - float(e["y"]) + _rng.randf_range(-150.0, 250.0),
					float(tgt["z"]) - float(e["z"]) + _rng.randf_range(-500.0, 500.0))
				var dl := maxf(dv.length(), 1.0)
				salvo.append({"x": float(e["x"]) + _rng.randf_range(-600.0, 600.0),
					"y": float(e["y"]) + 40.0,
					"z": float(e["z"]) + _rng.randf_range(-1500.0, 1500.0),
					"vx": dv.x / dl * 420.0, "vy": dv.y / dl * 420.0, "vz": dv.z / dl * 420.0,
					"life": 10.0, "alive": true, "tgt_jam": true})
			events.append({"kind": "intercept_salvo", "bullets": salvo,
				"text": "BANSHEE 拦截弹幕"})
	if _env_radio_cd <= 0.0:
		for en in state.get("enemies", []):
			if not bool(en.get("alive", true)) or en.get("ai") != "jam" \
				or bool(en.get("special", false)) or bool(en.get("mimic", false)):
				continue
			if Vector2(float(en["x"]) - float(e["x"]), float(en["z"]) - float(e["z"])).length() < 3200.0:
				_env_radio_cd = 22.0
				events.append({"kind": "radio", "callsign": "FAF 友军",
					"text": "Banshee 遭 JAM 逼近，近防系统交战中", "radio_kind": "warn"})
				break
	return events

# ---- 背景女妖（环境存在，无对玩家战斗；上游 updateBgBanshee 9104-9120）----
func update_bg(state: Dictionary, dt: float) -> Array:
	if bg.is_empty():
		return []
	bg["t"] = float(bg["t"]) + dt
	bg["yaw"] = float(bg["yaw"]) + 0.006 * dt
	var ang := float(bg["yaw"])
	bg["x"] = float(bg["x"]) + sin(ang) * BG_SPEED * dt
	bg["z"] = float(bg["z"]) + cos(ang) * BG_SPEED * dt
	var tfn: Callable = state.get("terrain_height_fn", Callable())
	var floor_y := 0.0
	if tfn.is_valid():
		floor_y = float(tfn.call(float(bg["x"]), float(bg["z"]))) + 320.0
	bg["y"] = maxf(CRUISE_ALT, floor_y)
	var pl: Dictionary = state.get("player", {})
	var bdx := float(bg["x"]) - float(pl.get("x", 0.0))
	var bdz := float(bg["z"]) - float(pl.get("z", 0.0))
	if bdx * bdx + bdz * bdz > BG_TURN_BACK * BG_TURN_BACK:
		bg["yaw"] = atan2(-bdx, -bdz)
	bg["bob"] = sin(float(bg["t"]) * 0.05) * 20.0
	var events := update_banshee_defense(state, dt)
	events.append_array(update_banshee_env(state, dt, bg))
	return events

func reset_for_game() -> void:
	current = {}
	bg = {}
	ban_pool.clear()
	_ban_aam_live.clear()
	_ban_aam_count = 0
	ban_stats = {"ciwsFire": 0, "ciwsHit": 0, "mslFire": 0, "mslHit": 0, "tgtN": 0}
