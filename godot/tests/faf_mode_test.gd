# faf_mode_test.gd — FAF 模式纯逻辑断言（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/faf_mode_test.gd
# (a) faf_enter/restore 往返（cam.far 100000→60000 平价、模式字段、幂等）
# (b) 鼠标指向：sens 1.5 + invert → 手算 mstick 冲量；sens 钳制 0.5..2.5
# (c) FAF 飞行：平飞巡航收敛 + 满杆俯仰/滚转角速度 ≤ MAX_*_RATE
# (d) 自动锁定：视锥 0.86/3500m → 锁定 + lockT 爬坡；背向/超距 → 无锁；手动锁保活
# (e) 机场救援：坠毁 → respawnT 2.2 → 重生循环；撞地判定
# (f) 种子确定性：同种子两遍世界 tick 状态一致
# 退出码：全过 0，否则 1。
extends SceneTree

const Faf := preload("res://scripts/game/faf_mode.gd")
const Terrain := preload("res://scripts/flight/terrain.gd")
const MouseLook := preload("res://scripts/input/mouse_look.gd")
const FlightModel := preload("res://scripts/flight/flight_model.gd")

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	_t_f()
	print("faf_mode_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _tf(x: float, z: float) -> float:
	return float(Terrain.terrain_height_at(x, z))

func _mk_state(seed_v: int = 42) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var st := {
		"player": {
			"pos": Vector3(0.0, 10500.0, 0.0), "quat": Quaternion.IDENTITY,
			"speed": 320.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
			"hp": 100.0, "hpMax": 100.0, "shield": 50.0, "shieldMax": 50.0,
			"alive": true, "inv": 1.0, "dying": 0.0,
			"grounded": false, "eng_on": true, "ab": false, "brake": false,
			"_mPitch": 0.0, "_mRoll": 0.0, "_autoLvl": 0.0, "_thr": 0.5,
			"_lastSpd": 320.0, "_dvKmh": 0.0, "_gLoad": 1.0, "_rol": 0.0,
			"gunHeat": 0.0, "gunHot": false, "fireCd": 0.0,
			"flareN": 128, "flareR": 0.0, "msl": 12, "mslRegen": 0.0, "jamming": false,
		},
		"mode": "recon", "game_state": "menu",
		"cam": { "near": 1.0, "far": 60000.0, "fov": 67.0 },
		"fog": { "near": 12000.0, "far": 65000.0 },
		"mstick": { "rx": 0.0, "ry": 0.0, "x": 0.0, "y": 0.0, "hold": 0.0 },
		"faf": null, "fafLook": { "on": false, "yaw": 0.0, "pitch": 0.0 },
		"fafZoomHeld": false, "fireHeld": false, "flareHeld": false,
		"fafZoomT": 0.0, "fafAbT": 0.0,
		"msl_target": null, "lockT": 0.0, "manual_lock": null,
		"tgtCam": { "on": false, "tgt": null, "blend": 0.0 },
		"pod": { "on": false, "cam": false }, "photoCam": { "on": false }, "obsCam": { "on": false },
		"yuki": { "active": false, "blend": 0.0 }, "autorun": { "on": false },
		"altWarn": false, "lowT": 0.0,
		"enemies": [], "friendlies": [], "missiles": [], "fac_bullets": [], "facilities": [],
		"sam_sites": [], "ciws": [], "director": {}, "jam_spawn_cd": 0.0,
		"af_y": 725.0, "joy": { "dx": 0.0, "dy": 0.0 },
		"terrain_h": _tf, "keys": {}, "flareCdT": 0.0,
		"af_radar_spin": 0.0,
	}
	st.rng = func() -> float: return rng.randf()
	return st

func _t_a() -> void:
	var st := _mk_state(1)
	var ev: Dictionary = Faf.faf_enter(st)
	_ck(str(st.mode) == "faf" and str(st.game_state) == "playing", "a1: 进入 faf/playing")
	_ck(float(st.cam.far) == 100000.0 and float(st.cam.near) == 0.8, "a2: cam near/far 低空参数")
	_ck(float(st.fog.near) == 6000.0 and float(st.fog.far) == 48000.0, "a3: FAF 雾")
	var pl: Dictionary = st.player
	_ck(abs(float(pl.pos.x) - 12200.0) < 1e-6 and abs(float(pl.pos.z) - (-6800.0 + 650.0)) < 1e-6, "a4: 跑道出生点")
	_ck(abs(float(pl.pos.y) - (725.0 + 12.5)) < 1e-6 and bool(pl.grounded) and not bool(pl.eng_on), "a5: 地面滑跑+停机")
	_ck(abs(float(pl.speed)) < 1e-9 and int(pl.msl) == 12 and int(pl.flareN) == 128 and float(pl.inv) == 2.0, "a6: 初始武器/无敌")
	_ck(float(st.faf.spawnGrace) == 3.0 and (st.enemies as Array).size() >= 2, "a7: spawnGrace + JAM 生成")
	var ev2: Dictionary = Faf.faf_restore(st)
	_ck(bool(ev2.restored), "a8: restore 生效")
	_ck(float(st.cam.far) == 60000.0 and float(st.cam.near) == 1.0, "a9: cam.far 60000 平价（Unit E）")
	_ck(float(st.fog.near) == 12000.0 and float(st.fog.far) == 65000.0, "a10: recon 雾恢复")
	_ck(abs(float(pl.pos.y) - 10500.0) < 1e-6 and abs(float(pl.speed) - 320.0) < 1e-6, "a11: 回侦察层")
	_ck(st.faf == null, "a12: faf 运行态置空")
	var ev3: Dictionary = Faf.faf_restore(st)
	_ck(not bool(ev3.restored), "a13: 幂等（无 faf 态 no-op）")
	print("observed a: enter_spawned=", str(ev.spawned), " restored_far=", st.cam.far)

func _t_b() -> void:
	var st := _mk_state(2)
	# sens 1.5 + invert：raw (100,200) → scaled (150,−300)；g = clamp(72/67)=1.0
	# drx = 150×0.0021 = 0.315；dry = −300×0.0021 = −0.63 → ry 累加 −dry = +0.63
	var r1: Dictionary = Faf.apply_mouse_look(st, Vector2(100.0, 200.0), 1.5, true)
	_ck(abs(float(r1.delta_rx) - 0.315) < 1e-9, "b1: drx=0.315 (got %s)" % str(r1.delta_rx))
	_ck(abs(float(st.mstick.ry) - 0.63) < 1e-9, "b2: invert → ry=+0.63 (got %s)" % str(st.mstick.ry))
	# 非 invert：ry = −0.63
	var st2 := _mk_state(3)
	var r2: Dictionary = Faf.apply_mouse_look(st2, Vector2(100.0, 200.0), 1.5, false)
	_ck(abs(float(st2.mstick.ry) + 0.63) < 1e-9, "b3: 非 invert → ry=−0.63 (got %s)" % str(st2.mstick.ry))
	# sens 钳制：9 → 2.5 → drx = 100×2.5×0.0021 = 0.525
	var r3: Dictionary = Faf.apply_mouse_look(st, Vector2(100.0, 0.0), 9.0, false)
	_ck(abs(float(r3.delta_rx) - 0.525) < 1e-9, "b4: sens 9 钳 2.5 (got %s)" % str(r3.delta_rx))
	_ck(abs(float(MouseLook.clamp_sens(0.1)) - 0.5) < 1e-9 and abs(float(MouseLook.clamp_sens(9.0)) - 2.5) < 1e-9, "b5: clamp_sens 边界")
	# cam fov 比率：fov 67 → g=1；fov 33.5 → clamp(0.5)=0.5 → drx 减半
	st.cam = { "near": 1.0, "far": 60000.0, "fov": 33.5 }
	var r4: Dictionary = Faf.apply_mouse_look(st, Vector2(100.0, 0.0), 1.0, false)
	_ck(abs(float(r4.delta_rx) - 0.105) < 1e-9, "b6: fov 比率 0.5 (got %s)" % str(r4.delta_rx))
	print("observed b: drx=%.4f ry_inv=%.4f ry_norm=%.4f" % [float(r1.delta_rx), float(st.mstick.ry), float(st2.mstick.ry)])

func _t_c() -> void:
	var st := _mk_state(4)
	Faf.faf_enter(st)
	var pl: Dictionary = st.player
	pl.grounded = false
	pl.eng_on = true
	pl.pos.y = 3000.0
	pl.speed = 320.0
	pl._lastSpd = 320.0
	FlightModel.reset_statics()
	var dt := 1.0 / 60.0
	var held := {}
	for i in range(int(30.0 / dt)):
		Faf.update_faf_flight(st, dt, held)
	# 军用推力平衡 v=sqrt(THRUST_MIL/DRAG_K)≈300；30s 收敛
	_ck(abs(float(pl.speed) - 300.0) < 8.0 and float(pl.speed) < 320.0,
		"c1: 巡航收敛 ~300 (got %.1f)" % float(pl.speed))
	_ck(abs(float(pl._mPitch)) < 1e-3 and abs(float(pl._mRoll)) < 1e-3, "c2: 停杆杆量回零")
	# 满杆俯仰：1s 后 _mPitch → MAX_PITCH_RATE（k=9 → 1−e⁻⁹≈0.9998）
	var held_p := { "pitch_up": true }
	for i in range(int(1.0 / dt)):
		Faf.update_faf_flight(st, dt, held_p)
	_ck(float(pl._mPitch) <= Faf.MAX_PITCH_RATE + 1e-6 and float(pl._mPitch) > 1.0,
		"c3: 满杆俯仰 ≤1.15 且 >1.0 (got %.4f)" % float(pl._mPitch))
	# 满杆滚转
	var held_r := { "roll_left": true }
	for i in range(int(1.0 / dt)):
		Faf.update_faf_flight(st, dt, held_r)
	_ck(float(pl._mRoll) <= Faf.MAX_ROLL_RATE + 1e-6 and float(pl._mRoll) > 2.5,
		"c4: 满杆滚转 ≤2.9 且 >2.5 (got %.4f)" % float(pl._mRoll))
	print("observed c: cruise=%.1f mPitch=%.4f mRoll=%.4f" % [float(pl.speed), float(pl._mPitch), float(pl._mRoll)])

func _t_d() -> void:
	var st := _mk_state(5)
	Faf.faf_enter(st)
	var pl: Dictionary = st.player
	pl.pos = Vector3(0.0, 1000.0, 0.0)
	pl.quat = Quaternion.IDENTITY
	var e_in: Dictionary = { "alive": true, "dying": 0.0, "ai": "jam", "x": 0.0, "y": 1000.0, "z": -2000.0, "hp": 40.0 }
	st.enemies = [e_in]
	var ev: Dictionary = Faf.faf_auto_lock(st, 0.016)
	_ck(st.msl_target == e_in and float(st.lockT) == 0.0, "d1: 视锥内 → 锁定 lockT 0")
	Faf.faf_auto_lock(st, 0.5)
	_ck(abs(float(st.lockT) - 0.5) < 1e-9, "d2: lockT 爬坡 0.5")
	Faf.faf_auto_lock(st, 5.0)
	_ck(float(st.lockT) <= 2.0 + 1e-9, "d3: lockT 钳 2")
	# 背向（dot<0.86）→ 释放/无锁
	e_in.z = 2000.0
	st.enemies = [e_in]
	st.msl_target = null
	st.lockT = 0.0
	var ev2: Dictionary = Faf.faf_auto_lock(st, 0.016)
	_ck(st.msl_target == null, "d4: 背向无锁")
	# 超距 3500+
	e_in.z = -5000.0
	st.msl_target = null
	Faf.faf_auto_lock(st, 0.016)
	_ck(st.msl_target == null, "d5: 5km 无锁")
	# 手动锁保活：视锥外 JAM 不抢锁
	st.msl_target = e_in
	st.manual_lock = e_in
	st.lockT = 1.0
	Faf.faf_auto_lock(st, 0.016)
	_ck(st.msl_target == e_in and abs(float(st.lockT) - 1.0) < 1e-9, "d6: 手动锁保持")
	# 死亡释放
	e_in.alive = false
	Faf.faf_auto_lock(st, 0.016)
	_ck(st.msl_target == null, "d7: 手动锁目标死亡 → 清空")
	print("observed d: lockT_cap=", st.lockT)

func _t_e() -> void:
	var st := _mk_state(6)
	st.af_y = _tf(Faf.AF_X, Faf.AF_Z + 650.0)   # 上游 afInitBase：以机场地形采样为基高
	Faf.faf_enter(st)
	var pl: Dictionary = st.player
	pl.grounded = false
	pl.pos.y = 2.0                       # 撞地（gh≈af_y → y<gh+4）
	pl.speed = 300.0
	pl._lastSpd = 300.0
	var held := {}
	var ev: Dictionary = Faf.update_faf_flight(st, 1.0 / 60.0, held)
	_ck(bool(ev.crash) and not bool(pl.alive) and float(st.faf.respawnT) == 2.2, "e1: 撞地 → respawnT 2.2")
	# 重生循环
	var dt := 1.0 / 60.0
	var respawns := 0
	var grace_at_respawn := -1.0
	for i in range(int(3.0 / dt)):
		var ev2: Dictionary = Faf.update_faf_world(st, dt, held)
		if ev2.respawn != null:
			respawns += 1
			grace_at_respawn = float(st.faf.spawnGrace)
	_ck(respawns == 1 and bool(pl.alive) and abs(float(pl.speed) - 180.0) < 6.0, "e2: 重生循环一次 @180 (got %.1f)" % float(pl.speed))
	_ck(grace_at_respawn == 3.0 and int(pl.msl) == 12, "e3: 重生宽限+弹药重置 (grace=%s)" % str(grace_at_respawn))
	print("observed e: respawns=", respawns, " speed=", pl.speed)

func _t_f() -> void:
	var s1: Dictionary = _run_seed(777)
	var s2: Dictionary = _run_seed(777)
	_ck(str(s1) == str(s2), "f1: 同种子两遍一致")
	var s3: Dictionary = _run_seed(778)
	_ck(str(s1) != str(s3), "f2: 不同种子不同")
	print("observed f: ", str(s1))

func _run_seed(seed_v: int) -> Dictionary:
	FlightModel.reset_statics()
	var st := _mk_state(seed_v)
	Faf.faf_enter(st)
	var pl: Dictionary = st.player
	pl.grounded = false
	pl.eng_on = true
	pl.pos.y = 3000.0
	var held := { "ab": true, "pitch_up": true }
	for i in range(120):
		Faf.update_faf_world(st, 1.0 / 60.0, held)
	var tgt := "null"
	if st.msl_target != null:
		tgt = str((st.msl_target as Dictionary).get("x", "x"))
	var e0 := "none"
	if (st.enemies as Array).size() > 0:
		var e: Dictionary = (st.enemies as Array)[0]
		e0 = str(e.get("x", 0.0)) + "," + str(e.get("y", 0.0)) + "," + str(e.get("z", 0.0))
	return {
		"speed": float(pl.speed), "x": float(pl.pos.x), "y": float(pl.pos.y), "z": float(pl.pos.z),
		"qx": float(pl.quat.x), "qy": float(pl.quat.y), "qz": float(pl.quat.z), "qw": float(pl.quat.w),
		"enemies": (st.enemies as Array).size(), "friendlies": (st.friendlies as Array).size(),
		"lockT": float(st.lockT), "tgt": tgt, "e0": e0,
	}