extends SceneTree
# tests/flight_control_test.gd — P2a-3 飞行控制确定性复放（headless SceneTree）。
# 运行（已验证形态）：godot_console.exe --headless --path <godot> -s tests/flight_control_test.gd
# (a) 中立 300 步：直飞+平飞，高度稳定；(b) 拉杆 300：爬升 + 俯仰角速度上限；
# (c) 滚转 30° + 拉杆：航向变化 + 坡度角；(d) 地形 guard：撞山拉起；
# (e) AB 加速带 / brake 衰减。全部有限性断言；exit 0 iff all pass。
const FC := preload("res://scripts/flight/flight_control.gd")
const FM := preload("res://scripts/flight/flight_model.gd")
const TM := preload("res://scripts/flight/terrain.gd")

const DT := 1.0 / 60.0
const STEPS := 300

var failures := 0
var results: Array = []

func _fail(t: String, m: String) -> void:
	failures += 1
	results.append(t + ":FAIL")
	print("FAIL ", t, ": ", m)

func _pass(t: String) -> void:
	results.append(t + ":PASS")
	print("PASS ", t)

func _reset() -> void:
	FM.reset_statics()

func _finite(st: Dictionary) -> bool:
	var p: Vector3 = st["pos"]
	var q: Quaternion = st["quat"]
	return is_finite(p.x) and is_finite(p.y) and is_finite(p.z) \
		and is_finite(q.x) and is_finite(q.y) and is_finite(q.z) and is_finite(q.w) \
		and is_finite(float(st["speed"]))

func _quat_angle_deg(q: Quaternion, ref: Quaternion) -> float:
	var d := absf(q.x * ref.x + q.y * ref.y + q.z * ref.z + q.w * ref.w)
	d = clampf(d, -1.0, 1.0)
	return rad_to_deg(2.0 * acos(d))

func _heading_deg(f: Vector3) -> float:
	return rad_to_deg(atan2(f.x, -f.z))

func t_a_neutral() -> void:
	_reset()
	var st := FC.make_initial(Vector3(0.0, 10500.0, 0.0))
	var y0: float = st["pos"].y
	for i in STEPS:
		FC.tick(DT, st, {}, false)
		if not _finite(st):
			_fail("T-a", "non-finite at step " + str(i))
			return
	var q: Quaternion = st["quat"]
	var rot_deg := _quat_angle_deg(q, Quaternion.IDENTITY)
	var dy := absf(float(st["pos"].y) - y0)
	var dx := absf(float(st["pos"].x))
	var spd := float(st["speed"])
	print("  [T-a] quat_rot=", snappedf(rot_deg, 0.001), " dy=", snappedf(dy, 0.001),
		" dx=", snappedf(dx, 0.001), " speed=", snappedf(spd, 0.01),
		" z=", snappedf(float(st["pos"].z), 0.1))
	if rot_deg > 0.01 or dy > 1.0 or dx > 1.0:
		_fail("T-a", "not straight+level: rot=%f dy=%f dx=%f" % [rot_deg, dy, dx])
	elif spd < 180.0 or spd > 480.0:
		_fail("T-a", "speed out of band: %f" % spd)
	elif float(st["pos"].z) > -500.0:
		_fail("T-a", "did not fly forward: z=%f" % float(st["pos"].z))
	else:
		_pass("T-a (neutral straight+level, alt stable, speed in band)")

func t_b_pitch_up() -> void:
	_reset()
	var st := FC.make_initial(Vector3(0.0, 10500.0, 0.0))
	var held := {"move_pitch_up": true}
	var max_rate := 0.0            # deg/s（_quat_angle_deg 返回度/步；/DT → 度/秒）
	var prev_q: Quaternion = st["quat"]
	for i in 60:                   # 1s：避免 300 步整周回航稀释爬升量
		FC.tick(DT, st, held, false)
		if not _finite(st):
			_fail("T-b", "non-finite at step " + str(i))
			return
		var ang := _quat_angle_deg(st["quat"], prev_q)
		max_rate = maxf(max_rate, ang / DT)
		prev_q = st["quat"]
	var climb := float(st["pos"].y) - 10500.0
	var cap_recon_deg := rad_to_deg(float(FM.FL["pitchRate"]))
	print("  [T-b] climb=", snappedf(climb, 0.1), " max_pitch_rate_deg_s=", snappedf(max_rate, 0.1),
		" cap_recon_deg_s=", snappedf(cap_recon_deg, 0.1), " MAX_PITCH_RATE=", FC.MAX_PITCH_RATE, " rad/s")
	if climb < 50.0:
		_fail("T-b", "no climb: %f" % climb)
	elif max_rate > cap_recon_deg * 1.001 + 1e-6:
		_fail("T-b", "pitch rate %f deg/s exceeds cap %f deg/s" % [max_rate, cap_recon_deg])
	else:
		_pass("T-b (climbs, rate <= FL.pitchRate cap; MAX_PITCH_RATE=%f rad/s is FAF-branch const)" % FC.MAX_PITCH_RATE)

func t_c_roll_pitch() -> void:
	_reset()
	var st := FC.make_initial(Vector3(0.0, 10500.0, 0.0))
	# 滚转到 ~30°：2.6 rad/s × 0.2s = 0.52 rad = 29.8°
	for i in 12:
		FC.tick(DT, st, {"move_roll_left": true}, false)
	var right: Vector3 = FC._right(st["quat"])
	var bank_deg := rad_to_deg(asin(clampf(right.y, -1.0, 1.0)))
	var hdg0 := _heading_deg(FC._forward(st["quat"]))
	for i in 60:
		FC.tick(DT, st, {"move_roll_left": true, "move_pitch_up": true}, false)
		if not _finite(st):
			_fail("T-c", "non-finite")
			return
	var f: Vector3 = FC._forward(st["quat"])
	right = FC._right(st["quat"])
	var bank1 := rad_to_deg(asin(clampf(right.y, -1.0, 1.0)))
	var hdg1 := _heading_deg(f)
	print("  [T-c] bank_after_roll=", snappedf(bank_deg, 0.1), " bank_after=", snappedf(bank1, 0.1),
		" heading0=", snappedf(hdg0, 0.1), " heading1=", snappedf(hdg1, 0.1))
	if absf(bank_deg - 30.0) > 2.0:
		_fail("T-c", "bank after 0.2s roll = %f expected ~30" % bank_deg)
	elif absf(hdg1 - hdg0) < 0.05:
		_fail("T-c", "no heading change: %f -> %f" % [hdg0, hdg1])
	else:
		# 注：持续按住 roll 会继续滚转（上游同），故 bank1 仅记录不断言。
		_pass("T-c (roll ~30deg + pitch turns heading; bank1=%f informational)" % bank1)

func t_d_terrain_guard() -> void:
	_reset()
	var ground0 := TM.terrain_height_at(0.0, 0.0)
	var st := FC.make_initial(Vector3(0.0, ground0 + 5.0, 0.0))   # 低高度进入 guard 带
	var min_agl := 1e18
	var lifted := false
	var warned := false
	for i in 150:
		# 俯冲需持续进入下一山脊（(0,0) 沿 -Z 先下坡后上坡）：90 步俯冲保证穿越 clear<0
		var held: Dictionary = {"move_pitch_down": true} if i < 90 else {}
		var pre_agl := float(st["pos"].y) - TM.terrain_height_at(float(st["pos"].x), float(st["pos"].z))
		FC.tick(DT, st, held, false)
		if not _finite(st):
			_fail("T-d", "non-finite")
			return
		var post_agl := float(st["pos"].y) - TM.terrain_height_at(float(st["pos"].x), float(st["pos"].z))
		min_agl = minf(min_agl, post_agl)
		# guard 在同一 tick 内拉起（pre 仍可为正）——以跳变检测：post-pre > 20
		if post_agl - pre_agl > 20.0:
			lifted = true
		if bool(st["alt_warn"]):
			warned = true
	print("  [T-d] ground0=", snappedf(ground0, 0.1), " min_post_agl=", snappedf(min_agl, 0.1),
		" lifted=", lifted, " alt_warn=", warned)
	if min_agl < -0.001:
		_fail("T-d", "sank below ground: %f" % min_agl)
	elif not lifted:
		_fail("T-d", "guard never lifted (pre<0 -> post>=55)")
	elif not warned:
		_fail("T-d", "alt_warn never set")
	else:
		_pass("T-d (terrain guard lifts, AGL floor holds, alt_warn)")

func t_e_ab_brake() -> void:
	_reset()
	var st_ab := FC.make_initial(Vector3(0.0, 10500.0, 0.0))
	for i in STEPS:
		FC.tick(DT, st_ab, {"afterburner": true}, false)
		if not _finite(st_ab):
			_fail("T-e", "AB non-finite")
			return
	var spd_ab := float(st_ab["speed"])
	_reset()
	var st_br := FC.make_initial(Vector3(0.0, 10500.0, 0.0))
	for i in STEPS:
		FC.tick(DT, st_br, {"brake": true}, false)
		if not _finite(st_br):
			_fail("T-e", "brake non-finite")
			return
	var spd_br := float(st_br["speed"])
	print("  [T-e] speed_ab=", snappedf(spd_ab, 0.1), " speed_brake=", snappedf(spd_br, 0.1),
		" V_MIN=", FM.FL["speedMin"], " V_MAX=480 (flight_model)")
	if spd_ab <= 360.0 or spd_ab > 480.0:
		_fail("T-e", "AB speed not in V_MAX band: %f" % spd_ab)
	elif spd_br >= 310.0 or spd_br <= 180.0:
		_fail("T-e", "brake did not decay into band: %f" % spd_br)
	else:
		_pass("T-e (AB rises into band, brake decays)")

func _init():
	print("=== P2a-3 flight control tests — Godot ", Engine.get_version_info().string, " ===")
	print("  [const] FL=", FM.FL)
	print("  [const] MAX_PITCH_RATE=", FC.MAX_PITCH_RATE, " MAX_ROLL_RATE=", FC.MAX_ROLL_RATE)
	call_deferred("_run_tests")

func _run_tests() -> void:
	t_a_neutral()
	t_b_pitch_up()
	t_c_roll_pitch()
	t_d_terrain_guard()
	t_e_ab_brake()
	if results.size() != 5:
		failures += 1
		print("FAIL harness: only %d/5 recorded: %s" % [results.size(), str(results)])
	if failures == 0:
		print("ALL PASS (5 tests)")
		quit(0)
	else:
		print("FAILURES: ", failures)
		quit(1)