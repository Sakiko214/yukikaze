# pod_scan.gd — RECON 吊舱/扫描系统纯逻辑移植（上游 index.html：
#   pod 状态 5629、togglePod 5688-5698、Z/X+滚轮 FOV 5766-5770/11683-11685、
#   每帧 pan/tilt 5883-5884、podRay/scanValue/scanLabel/updateScan 6260-6360、
#   假回波 updateFakeEchoes ~6013-6075、yuki 自动解耦指向 6646-6672）。
# 纯逻辑：状态由调用方注入（player/targets 为 Dictionary），事件以数据返回；
# 不依赖引擎时间/场景树。随机仅假回波生成使用，seed_rng() 注入以保确定性。
class_name PodScan
extends RefCounted

# ---- 上游常数（index.html 6260）----
const SCAN_TIME := 2.0          # 确认耗时(s)
const SCAN_RANGE := 2800.0      # 非吊舱扫描距离(m)
const SCAN_DOT := 0.90          # 非吊舱锥阈值
const POD_RANGE := 12000.0      # 吊舱扫描距离(m)（可扫下方 9000+ 目标）
const POD_DOT_MIN := 0.985      # 吊舱细锥 ±10°
const FE_CD_INIT := 22.0        # 假回波首生成冷却(s)
const FE_JAMDAPT_MIN := 25.0    # 假回波出现的 jamAdapt 门槛
const FE_CONFIRM := 1.2         # 吊舱锥内假回波确认(s)
const FE_DISSIPATE := 900.0     # 近距自消散(m)
# ---- 控制钳制（上游 5696/5768/11684/5883-5884/6650-6651）----
const FOV_MIN := 24.0
const FOV_MAX := 45.0
const FOV_DEFAULT := 28.0
const PITCH_DEFAULT := -1.25
const YAW_LIMIT := 0.85
const PITCH_MIN := -1.5         # ≈-86°
const PITCH_MAX := -0.55        # ≈-31°
const PAN_RATE := 0.6           # yaw rad/s
const TILT_RATE := 0.7          # pitch rad/s

# ---- pod 状态（上游 5629）----
var on := false
var cam := false
var yaw := 0.0
var pitch := PITCH_DEFAULT
var fov := FOV_DEFAULT

# ---- 扫描状态（上游 player.scan* 子集）----
var scan_target_id := -1
var scan_t := 0.0
var scan_type: String = ""
var scan_done := 0
var mimic_state: String = ""   # ""=null / unknown / jam / faf
var scan_fx := 0.0
var score := 0
var data_buf := 0.0
var data_lost := 0
var jam_adapt := 0.0

# ---- 假回波状态（上游 6010-6012）----
var _fe_cd := FE_CD_INIT
var _fe_list: Array = []
var _fe_seq := 0
var _rng := RandomNumberGenerator.new()

func seed_rng(s: int) -> void:
	_rng.seed = s

# ---- 控制逻辑（消费已移植的 INPUT action）----
func toggle_pod() -> void:
	on = not on
	cam = on                      # 玩家切换：传感器+相机视图同步
	if on:
		yaw = 0.0
		pitch = PITCH_DEFAULT
		fov = FOV_DEFAULT

func pan_tilt(yaw_in: float, pit_in: float, dt: float) -> void:
	yaw = clamp(yaw + yaw_in * PAN_RATE * dt, -YAW_LIMIT, YAW_LIMIT)
	pitch = clamp(pitch - pit_in * TILT_RATE * dt, PITCH_MIN, PITCH_MAX)

func zoom_key(zoom_in: bool) -> void:
	fov = clamp(fov + (-2.0 if zoom_in else 2.0), FOV_MIN, FOV_MAX)

func zoom_wheel(scroll_down: bool) -> void:
	fov = clamp(fov + (3.0 if scroll_down else -3.0), FOV_MIN, FOV_MAX)

# yuki/autopilot 解耦指向（上游 6646-6651/6667-6672）
func auto_aim(seek: Vector3, player_pos: Vector3, fwd: Vector3) -> void:
	var d := seek - player_pos
	var syaw: float = atan2(d.x, d.z) - atan2(fwd.x, fwd.z)
	syaw = fposmod(syaw + PI * 3.0, TAU) - PI
	yaw = clamp(syaw, -YAW_LIMIT, YAW_LIMIT)
	pitch = clamp(-atan2(abs(d.y), sqrt(d.x * d.x + d.z * d.z) + 1.0), PITCH_MIN, PITCH_MAX)

# ---- 吊舱射线（上游 podRay 6263-6268）----
func pod_ray(fwd: Vector3) -> Vector3:
	var yaw0: float = atan2(fwd.x, fwd.z) + yaw
	var cp := cos(pitch)
	var sp := sin(pitch)
	return Vector3(sin(yaw0) * cp, sp, cos(yaw0) * cp)

# ---- 侦察数据值/标签（上游 scanValue/scanLabel 6269-6288）----
func scan_value(t: String) -> int:
	match t:
		"faf": return 150
		"delta", "diamond", "crystal": return 300
		"elite": return 700
		"anomaly": return 800
		"special": return 1200
		"banshee": return 2000
		"road": return 600
	return 100

func scan_label(t: String) -> String:
	match t:
		"faf": return "FAF 友军"
		"delta", "diamond", "crystal": return "JAM 机体"
		"elite": return "JAM 精英"
		"anomaly": return "异常目标"
		"special": return "SPECIAL JAM / LRM PLATFORM"
		"banshee": return "巨型航母 BANSHEE"
		"road": return "鲜血路天象"
	return "目标"

# ---- 扫描主逻辑（上游 updateScan 6289-6360）----
# player: {x,y,z:float, fwd:Vector3, alive:bool}
# targets: Array[Dictionary] {x,y,z:float, type:String, id:int, ref:=Variant,
#   alive:=true, dying:=0.0, mimic:=false, r:=60.0}；mimic_done 回写进 target dict。
# 返回事件数组（数据）：target_switch / mimic_confirm / intel / scan_clear。
func update_scan(dt: float, player: Dictionary, targets: Array) -> Array:
	var events: Array = []
	scan_fx = max(0.0, scan_fx - dt)
	if not bool(player.get("alive", true)):
		scan_target_id = -1
		scan_t = 0.0
		events.append({"kind": "scan_clear", "why": "dead"})
		return events
	var fwd: Vector3 = player.get("fwd")
	var px := float(player.get("x", 0.0))
	var py := float(player.get("y", 0.0))
	var pz := float(player.get("z", 0.0))
	var f := pod_ray(fwd) if on else fwd
	var rng := POD_RANGE if on else SCAN_RANGE
	var dot_min := POD_DOT_MIN if on else SCAN_DOT
	# 候选评分：s = d/(0.5+dot)，取最小（上游 consider）
	var best_id := -1
	var best: Dictionary = {}
	var bd := 1e18
	for t in targets:
		if not bool(t.get("alive", true)):
			continue
		if float(t.get("dying", 0.0)) > 0.0:
			continue
		var d3 := Vector3(float(t.get("x", 0.0)) - px, float(t.get("y", 0.0)) - py,
			float(t.get("z", 0.0)) - pz)
		var dist := d3.length()
		if dist <= 0.0:
			dist = 1.0
		if dist > rng:
			continue
		var dot := d3.dot(f) / dist
		if dot < dot_min:
			continue
		var s := dist / (0.5 + dot)
		if s < bd:
			bd = s
			best_id = int(t.get("id", -1))
			best = t
	# 目标切换/丢失/无候选 → 进度重置（上游 !best || ref!==scanTarget）
	if best_id < 0 or best_id != scan_target_id:
		if scan_target_id >= 0 and scan_t > 0.4:
			events.append({"kind": "target_switch", "from": scan_target_id, "to": best_id})
		scan_target_id = best_id
		scan_t = 0.0
		scan_type = String(best.get("type", "")) if best_id >= 0 else ""
		return events
	scan_type = String(best.get("type", ""))
	scan_t += dt
	# 拟态识别（上游 6322-6336）
	var mimic: bool = bool(best.get("mimic", false))
	if mimic and not bool(best.get("mimic_done", false)):
		if scan_t < 1.2:
			mimic_state = "unknown"
		else:
			best["mimic_done"] = true
			var is_jam := scan_type != "faf"
			mimic_state = "jam" if is_jam else "faf"
			jam_adapt = min(100.0, jam_adapt + (6.0 if is_jam else 2.0))
			events.append({"kind": "mimic_confirm", "state": mimic_state,
				"jam_adapt_add": 6.0 if is_jam else 2.0,
				"radio": {"callsign": "JAM 干扰" if is_jam else "FAF 友军",
					"text": "拟态信号确认：JAM MIMIC" if is_jam else "信号确认为 TRUE FAF",
					"kind": "warn" if is_jam else "info"}})
	elif bool(best.get("mimic_done", false)):
		mimic_state = "jam" if scan_type != "faf" else "faf"
	else:
		mimic_state = ""
	# 确认完成 → 数据回传（上游 6337-6352）
	if scan_t >= SCAN_TIME:
		var val := scan_value(scan_type)
		score += val
		var add_b := val / 12.0
		var overflow := false
		if data_buf + add_b > 100.0:
			data_lost += int(round(data_buf + add_b - 100.0))
			data_buf = 100.0
			overflow = true
		else:
			data_buf += add_b
		var jam_add := 0.0
		if scan_type != "faf":
			jam_add = 3.0
			jam_adapt = min(100.0, jam_adapt + jam_add)
		mimic_state = ""
		scan_done += 1
		var tr: Vector3 = Vector3(float(best.get("x", 0.0)), float(best.get("y", 0.0)),
			float(best.get("z", 0.0)))
		events.append({"kind": "intel", "type": scan_type, "value": val,
			"label": scan_label(scan_type), "buf_add": add_b, "overflow": overflow,
			"jam_adapt_add": jam_add, "score_add": val, "target_id": best_id,
			"world_text": "DATA +" + str(val),
			"radio": {"callsign": "WSO 武器官",
				"text": "目标数据已记录，" + scan_label(scan_type) + " DATA+" + str(val),
				"kind": "chat"},
			"text3d_pos": tr + Vector3(0.0, float(best.get("r", 60.0)) + 40.0, 0.0)})
		scan_target_id = -1
		scan_t = 0.0
		scan_fx = 1.0
	return events

# ---- 假回波（上游 updateFakeEchoes ~6013-6075；扫描相关：吊舱锥确认/近距消散）----
# ray: 吊舱射线（Vector3，on 时有效；否则传 fwd）；返回事件数组。
func update_fake_echoes(dt: float, player: Dictionary, ray: Vector3) -> Array:
	var events: Array = []
	var px := float(player.get("x", 0.0))
	var py := float(player.get("y", 0.0))
	var pz := float(player.get("z", 0.0))
	_fe_cd -= dt
	if _fe_cd <= 0.0:
		_fe_cd = _rng.randf_range(28.0, 55.0)
		if jam_adapt > FE_JAMDAPT_MIN:
			var n := 1 + (1 if _rng.randf() < 0.4 else 0)
			for _i in n:
				var a := _rng.randf() * TAU
				var r := _rng.randf_range(3000.0, 6500.0)
				_fe_seq += 1
				_fe_list.append({"id": _fe_seq, "alive": true, "revealed": false,
					"t": 0.0, "life": _rng.randf_range(8.0, 15.0),
					"confirm_t": 0.0,
					"x": px + cos(a) * r, "y": py + _rng.randf_range(-500.0, 500.0),
					"z": pz + sin(a) * r})
				events.append({"kind": "fake_echo_spawn", "id": _fe_seq,
					"radio": {"callsign": "HQ 指挥中心", "text": "雷达出现不明回波，注意甄别",
						"kind": "warn"}})
	for i in range(_fe_list.size() - 1, -1, -1):
		var fk: Dictionary = _fe_list[i]
		fk["t"] = float(fk["t"]) + dt
		if float(fk["t"]) > float(fk["life"]) or not bool(fk["alive"]):
			_fe_list.remove_at(i)
			continue
		if bool(fk["revealed"]):
			_fe_list.remove_at(i)
			continue
		var d3 := Vector3(float(fk["x"]) - px, float(fk["y"]) - py, float(fk["z"]) - pz)
		var dist := d3.length()
		if dist <= 0.0:
			dist = 1.0
		# 吊舱确认：锥内 1.2s → 识别（上游 6052-6062）
		if dist < POD_RANGE:
			var dot := d3.dot(ray) / dist
			if dot > POD_DOT_MIN:
				fk["confirm_t"] = float(fk["confirm_t"]) + dt
				if float(fk["confirm_t"]) > FE_CONFIRM:
					fk["revealed"] = true
					score += 80
					events.append({"kind": "fake_echo_revealed", "id": int(fk["id"]),
						"score_add": 80})
			else:
				fk["confirm_t"] = 0.0
		else:
			fk["confirm_t"] = 0.0
		# 近距自消散（上游 6064-6068）
		if Vector3(float(fk["x"]) - px, float(fk["y"]) - py,
			float(fk["z"]) - pz).length() < FE_DISSIPATE:
			fk["alive"] = false
			events.append({"kind": "fake_echo_dissipated", "id": int(fk["id"])})
	return events

func reset_for_game() -> void:
	scan_target_id = -1
	scan_t = 0.0
	scan_type = ""
	scan_done = 0
	mimic_state = ""
	scan_fx = 0.0
	data_buf = 0.0
	data_lost = 0
	jam_adapt = 0.0
	_fe_cd = FE_CD_INIT
	_fe_list.clear()
	on = false
	cam = false
	yaw = 0.0
	pitch = PITCH_DEFAULT
	fov = FOV_DEFAULT
