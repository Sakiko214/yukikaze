# env_events_test.gd — W2 环境事件+救援计时断言（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/env_events_test.gd
# (a) 道路走廊干扰：轴上 interf=1、2600m 垂距手算 interf=0.5、4000m 外 0；EMP 种子 rng 触发
# (b) EMP 冷却门控：触发后 emp 期间不重触发；cd 到期才允许下一次
# (c) 救援计时：playing 臂起 1.2、计数、跨零 rescue_end、解除置 0、非 playing 拒臂
# (d) 种子确定性：同种子两遍 EMP 触发序列一致
# 退出码：全过 0，否则 1。
extends SceneTree

const Env := preload("res://scripts/game/env_events.gd")

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	print("env_events_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _mk(seed_v: int, emp_cd: float = 50.0) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var st := {
		"player": { "pos": Vector3(0.0, 9000.0, 0.0), "jamming": false },
		"game_state": "playing",
		"env_i": { "interf": 0.0, "road_dist": 99999.0, "emp": 0.0, "emp_cd": emp_cd },
		"rescue_t": 0.0,
	}
	st.rng = func() -> float: return rng.randf()
	return st

# 垂距 2600 的点：垂直于归一化 ROAD_DIR(xz) 的方向
func _perp_point(dist: float) -> Vector3:
	var l := sqrt(Env.ROAD_DIR_X * Env.ROAD_DIR_X + Env.ROAD_DIR_Z * Env.ROAD_DIR_Z)
	var rdx := Env.ROAD_DIR_X / l
	var rdz := Env.ROAD_DIR_Z / l
	return Vector3(dist * -rdz, 9000.0, dist * rdx)

func _t_a() -> void:
	var st := _mk(11)
	# 轴上：垂距 0 → interf 1
	var ev: Dictionary = Env.update_env(st, 1.0 / 60.0)
	_ck(abs(float(ev.road_dist)) < 1e-9 and abs(float(ev.interf) - 1.0) < 1e-9, "a1: 轴上 interf=1")
	# 垂距 2600：ss(1200,4000,2600)=0.5 → interf 0.5（手算）
	st.player.pos = _perp_point(2600.0)
	ev = Env.update_env(st, 1.0 / 60.0)
	_ck(abs(float(ev.road_dist) - 2600.0) < 0.5 and abs(float(ev.interf) - 0.5) < 0.01,
		"a2: 2600m 垂距 interf=0.5 (rd=%.2f interf=%.4f)" % [float(ev.road_dist), float(ev.interf)])
	# 垂距 4000+：interf 0
	st.player.pos = _perp_point(4500.0)
	ev = Env.update_env(st, 1.0 / 60.0)
	_ck(abs(float(ev.interf)) < 1e-9, "a3: 4500m interf=0")
	# 派生消费数据：interf 0.5 → lock_rate_mul 0.725 / hud_noise 27.5 / jitter 1.2 / jammed false
	st.player.pos = _perp_point(2600.0)
	ev = Env.update_env(st, 1.0 / 60.0)
	_ck(abs(float(ev.lock_rate_mul) - 0.725) < 0.01 and abs(float(ev.hud_noise) - 27.5) < 0.6,
		"a4: 派生 lock_rate/hud_noise")
	# interf 0.5 > 0.35 → link_jammed true（上游 6953）；jitter 1.2（11364）
	_ck(bool(ev.lock_jitter > 0.0) and bool(ev.link_jammed), "a5: interf>0.35 → jammed+jitter")
	# 3600m 垂距 interf≈0.055 → 未 jammed、无 jitter
	st.player.pos = _perp_point(3600.0)
	ev = Env.update_env(st, 1.0 / 60.0)
	_ck(abs(float(ev.interf) - 0.0555) < 0.01
		and not bool(ev.link_jammed) and abs(float(ev.lock_jitter)) < 1e-9, "a5b: 3600m 无 jammed/jitter")
	# jamming 叠加 → link_jammed true
	st.player.pos = _perp_point(4500.0)
	st.player.jamming = true
	ev = Env.update_env(st, 1.0 / 60.0)
	_ck(bool(ev.link_jammed), "a6: jamming → link_jammed")
	# EMP 种子触发：emp_cd 0.01 → 触发 + radio/sfx + cd 落 [55,95]
	st.player.jamming = false
	st.env_i.emp_cd = 0.01
	ev = Env.update_env(st, 1.0 / 60.0)
	_ck(bool(ev.emp_fired) and float(st.env_i.emp) == 1.0, "a7: EMP 触发")
	_ck(float(st.env_i.emp_cd) >= 55.0 and float(st.env_i.emp_cd) <= 95.0, "a8: empCd ∈ [55,95] (got %.2f)" % float(st.env_i.emp_cd))
	_ck((ev.radio as Array).size() == 1 and str((ev.radio as Array)[0].get("callsign", "")) == "AWACS 预警机"
		and (ev.sfx as Array).size() == 1 and str((ev.sfx as Array)[0]) == "warn", "a9: radio+sfx 数据事件")
	print("observed a: rd=%.1f interf=%.4f emp_cd=%.2f" % [float(ev.road_dist), float(ev.interf), float(st.env_i.emp_cd)])

func _t_b() -> void:
	var st := _mk(12, 0.01)
	var dt := 1.0 / 60.0
	var fired := 0
	# 触发第一波
	Env.update_env(st, dt)
	fired = 1
	# emp=1.0 期间 1.2s：emp 减到 0，不重触发（cd 未到期）
	for i in range(int(1.2 / dt)):
		var ev: Dictionary = Env.update_env(st, dt)
		if bool(ev.emp_fired):
			fired += 1
	_ck(fired == 1, "b1: emp 期间不重触发 (fired=%d)" % fired)
	_ck(float(st.env_i.emp) == 0.0, "b2: emp 减到 0")
	# cd（55-95）远未到：再 4s 不触发
	for i in range(int(4.0 / dt)):
		var ev2: Dictionary = Env.update_env(st, dt)
		if bool(ev2.emp_fired):
			fired += 1
	_ck(fired == 1, "b3: cd 未到期不触发")
	# 手动把 cd 压到 0.05 → 到期触发第二波
	st.env_i.emp_cd = 0.05
	for i in range(int(0.2 / dt)):
		var ev3: Dictionary = Env.update_env(st, dt)
		if bool(ev3.emp_fired):
			fired += 1
	_ck(fired == 2, "b4: cd 到期触发第二波")
	_ck(float(st.env_i.emp_cd) >= 55.0 and float(st.env_i.emp_cd) <= 95.0, "b5: 第二波 cd 重置")
	print("observed b: fired=", fired, " emp_cd=%.2f" % float(st.env_i.emp_cd))

func _t_c() -> void:
	var st := _mk(13)
	st.game_state = "menu"
	st.rescue_t = 0.0
	_ck(not bool(Env.arm_rescue(st)) and float(st.rescue_t) == 0.0, "c1: menu 拒臂")
	st.game_state = "playing"
	_ck(bool(Env.arm_rescue(st)) and abs(float(st.rescue_t) - 1.2) < 1e-9, "c3: playing 臂起 1.2")
	var dt := 1.0 / 60.0
	var ev: Dictionary = Env.tick_rescue(st, dt)
	_ck(bool(ev.armed) and abs(float(ev.rescue_t) - (1.2 - dt)) < 1e-9 and abs(float(ev.assist_rate) - 4.0 * dt) < 1e-9,
		"c4: 计数+assist 速率 4·dt")
	var ends := 0
	var end_t := -1.0
	for i in range(int(1.5 / dt)):
		var e: Dictionary = Env.tick_rescue(st, dt)
		if bool(e.rescue_end):
			ends += 1
			end_t = float(e.rescue_t)
	_ck(ends == 1 and abs(end_t) < 1e-9 and float(st.rescue_t) == 0.0, "c5: 跨零 rescue_end 一次且置 0")
	var e2: Dictionary = Env.tick_rescue(st, dt)
	_ck(not bool(e2.armed) and not bool(e2.rescue_end), "c6: 零后无事件")
	st.rescue_t = 0.9
	Env.disarm_rescue(st)
	_ck(float(st.rescue_t) == 0.0, "c7: 解除置 0")
	print("observed c: ends=", ends)

func _t_d() -> void:
	var a: Array = _env_run(42)
	var b: Array = _env_run(42)
	_ck(str(a) == str(b), "d1: 同种子两遍一致")
	_ck((a as Array).size() == 200, "d2: 记录完整")
	var fired_a := 0
	for r_v in a:
		if bool((r_v as Array)[0]):
			fired_a += 1
	_ck(fired_a >= 1, "d3: 200 tick 内至少一次触发 (got %d)" % fired_a)
	print("observed d: fired=", fired_a)

func _env_run(seed_v: int) -> Array:
	var st := _mk(seed_v, 0.01)
	var log := []
	for i in range(200):
		var ev: Dictionary = Env.update_env(st, 1.0 / 30.0)
		log.append([bool(ev.emp_fired), float(st.env_i.emp_cd), float(st.env_i.emp)])
	return log