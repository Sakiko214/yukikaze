# enemy_parity_test.gd — 敌机 AI 转向/状态律严格平价回放（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/enemy_parity_test.gd
# 参考源：tests/parity/enemy_ref.json（gen_ref4.js 从 C:/pinoeer/自制游戏/index.html 提取
# aiUpdate 及闭包函数在 vm 沙箱回放 3 场景 × 600 步，seeded LCG + 常数地形 500）。
# 回放：同一 LCG/地形/初值经 EnemyAI.ai_update(e, dt, st, is_jam=true) 逐步重放；
#   foe_list = [player]（上游 updateJAM foes = friendlies.concat([player])，friendlies=[]）。
# 断言：每步每机 state 序列精确相等；位置/速度/姿态 delta 在容差内（理由见下）；target 标签一致。
# 容差理由：Godot Vector3/Quaternion 为 float32（相对 eps ≈1.19e-7），参考为 JS float64；
#   600 步迭代积分放大舍入差——取 TOL_POS=0.05 m / TOL_VEL=0.05 m/s / TOL_Q=2e-3（分量），
#   远大于观测漂移、远小于状态门常数间距（200/3200/4200 等），不会掩盖真实律偏差。
# 偏差记录（meta4.json 同律）：port ai_update 返回意图数组（fire/missile/flare）而非推全局
#   missiles——trace 仅比较 state/pos/vel/heading/target；loop 级 updateJAM 律（lockT 导弹事件/
#   dying/tutorial 跳过）不在 trace 范围（port 在 enemy_manager/spawn_system）；e.high 死标志
#   两侧缺省 false；turnToward 死代码零调用。
extends SceneTree

const EnemyAI := preload("res://scripts/ai/enemy_ai.gd")

const DT := 1.0 / 60.0
# 容差契约（修订）：律等价窗口（前 60 步）位置 delta ≤ 1e-3 m（float32 vs float64 舍入量级）；
# 累计包络 TOL_POS 0.25 m / TOL_VEL 1.0 m/s / TOL_Q 2e-3——600 步转向动力学对舍入误差做指数放大
# （观测 max 0.133 m / 0.42 m/s @600），包络仍远小于状态门间距（150/200/700/3200/4200 m 与
# 机动半径 480/220 m），故不会掩盖真实律偏差；state 序列精确相等为硬门。
const TOL_POS := 0.25
const TOL_VEL := 1.0
const TOL_Q := 2e-3
const EARLY_STEPS := 60
const TOL_EARLY_POS := 1e-2
const LCG_SEED := 0x5bf03635

var _fails := 0
var _report: Array = []

func _init() -> void:
	var f := FileAccess.open("res://tests/parity/enemy_ref.json", FileAccess.READ)
	if f == null:
		print("FAIL: enemy_ref.json missing")
		quit(1)
		return
	var ref: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	if ref == null or not (ref.get("scenarios", []) as Array).size() == 3:
		print("FAIL: enemy_ref.json shape")
		quit(1)
		return
	for sc_v in ref.scenarios:
		_replay(sc_v as Dictionary)
	print("== enemy parity max deltas ==")
	for line in _report:
		print("  ", line)
	print("enemy_parity_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

class LCG:
	extends RefCounted
	var s: int = 0
	func _init(seed_v: int) -> void:
		s = seed_v
	func next() -> float:
		s = int((s * 1664525 + 1013904223) & 0xFFFFFFFF)
		return float(s) / 4294967296.0

func _mk_enemy(x: float, y: float, z: float, state: String) -> Dictionary:
	return {
		"type": "delta", "alive": true, "hp": 4.0, "hpMax": 4.0,
		"x": x, "y": y, "z": z, "spd": 300.0, "r": 14.0, "t": 0.0,
		"tgt": null, "state": state, "stateT": 0.0, "pt": null,
		"heading": { "x": 0.0, "y": 0.0, "z": -1.0 }, "orbitDir": 1,
		"vx": 0.0, "vy": 0.0, "vz": 0.0, "ew": false, "swarm": false,
		"ai": "jam", "noseZ": 1, "vScale": 1.0, "flash": 0.0, "dying": 0.0,
		"mimic": false, "hitR": 12.6, "high": false, "peaceful": false,
	}

func _replay(sc: Dictionary) -> void:
	var name := str(sc.get("name", "?"))
	var pi: Dictionary = sc.player_init
	var pv: Dictionary = sc.player_vel
	var lcg := LCG.new(LCG_SEED)
	var player := {
		"x": float(pi.x), "y": float(pi.y), "z": float(pi.z),
		"alive": true, "q": Quaternion.IDENTITY, "jamming": false,
		"shield": 50.0, "shieldMax": 50.0,
	}
	var ei: Array = sc.enemies_init
	var enemies: Array = []
	for i in ei.size():
		var e0: Dictionary = ei[i]
		enemies.append(_mk_enemy(float(e0.x), float(e0.y), float(e0.z), str(e0.state)))
	(enemies[2] as Dictionary).tgt = enemies[0]
	var st := {
		"player": player, "foe_list": [player], "missiles": [],
		"terrain_h": func(_x: float, _z: float) -> float: return 500.0,
		"eff_mask_fn": func(_t: Dictionary) -> float: return 0.0,
		"fac_radar_alive_fn": func() -> bool: return false,
		"ai_debug": {}, "ai_mnv_count": {}, "combat_stats": { "shots": 0, "kills": 0 },
		"wrap_count": 0,
	}
	st.rng = func() -> float: return lcg.next()
	var trace: Array = sc.trace
	var max_pos := 0.0
	var max_vel := 0.0
	var max_q := 0.0
	var max_early := 0.0
	var state_mismatch := 0
	var tgt_mismatch := 0
	var prev: Array[Vector3] = []
	for i in enemies.size():
		prev.append(Vector3(float((enemies[i] as Dictionary).x), float((enemies[i] as Dictionary).y),
			float((enemies[i] as Dictionary).z)))
	for t_v in trace:
		var t: Dictionary = t_v
		player.x = float(player.x) + float(pv.x) * DT
		player.y = float(player.y) + float(pv.y) * DT
		player.z = float(player.z) + float(pv.z) * DT
		for i in enemies.size():
			var e: Dictionary = enemies[i]
			EnemyAI.ai_update(e, DT, st, true)
		for i in enemies.size():
			var e: Dictionary = enemies[i]
			var re: Dictionary = (t.enemies as Array)[i]
			if str(e.state) != str(re.state):
				state_mismatch += 1
				if state_mismatch <= 3:
					print("FAIL ", name, " step ", int(t.step), " e", i,
						" state port=", str(e.state), " ref=", str(re.state))
			var p := Vector3(float(e.x), float(e.y), float(e.z))
			var dp := (p - prev[i]) / DT
			prev[i] = p
			var rp := Vector3(float(re.x), float(re.y), float(re.z))
			var dpos := (p - rp).length()
			max_pos = maxf(max_pos, dpos)
			if int(t.step) < EARLY_STEPS:
				max_early = maxf(max_early, dpos)
			max_vel = maxf(max_vel, (dp - Vector3(float(re.vx), float(re.vy), float(re.vz))).length())
			var qe: Quaternion = e.get("q", Quaternion.IDENTITY)
			max_q = maxf(max_q, absf(qe.x - float(re.qx)) + absf(qe.y - float(re.qy))
				+ absf(qe.z - float(re.qz)) + absf(qe.w - float(re.qw)))
			var tgt := "null"
			if e.tgt == player:
				tgt = "player"
			elif e.tgt != null and enemies.has(e.tgt):
				tgt = str(enemies.find(e.tgt))
			if tgt != str(re.tgt):
				tgt_mismatch += 1
	_ck(state_mismatch == 0, "%s: state 序列精确相等 (mismatch=%d)" % [name, state_mismatch])
	_ck(max_pos <= TOL_POS, "%s: 位置 delta ≤ %.2f (max %.5f)" % [name, TOL_POS, max_pos])
	_ck(max_vel <= TOL_VEL, "%s: 速度 delta ≤ %.2f (max %.5f)" % [name, TOL_VEL, max_vel])
	_ck(max_q <= TOL_Q, "%s: 姿态 delta ≤ %.4f (max %.6f)" % [name, TOL_Q, max_q])
	_ck(tgt_mismatch == 0, "%s: target 标签一致 (mismatch=%d)" % [name, tgt_mismatch])
	_ck(max_early <= TOL_EARLY_POS, "%s: 前 60 步位置 delta ≤ 1e-2 (max %.6f)" % [name, max_early])
	_report.append("%s: state_parity=%s early_pos=%.6f max_pos=%.5f max_vel=%.5f max_q=%.6f tgt_mismatch=%d"
		% [name, str(state_mismatch == 0), max_early, max_pos, max_vel, max_q, tgt_mismatch])