# flight_test.gd — P1b 平价测试：flight_model.gd vs tests/refs/flight_ref.json。
# 运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/flight_test.gd
# 复放规则（flight_ref.json replayRules）：dt=1/60；每场景前 _thrSmState[smKey]=0；
# o={smKey, engineOn:true}；逐步比对 v/sm/thrustAccel/dragAccel/netAccel 与平滑态平价。
# 另含：常数平价（THRUST_*/DRAG_K/V_*/FL/P_SCALE）+ 每场景三遍确定性复放。
# 退出码：全过 0，否则 1。
extends SceneTree

const FM := preload("res://scripts/flight/flight_model.gd")
const TOL := 1e-9

func _init() -> void:
	var f := FileAccess.open("res://tests/refs/flight_ref.json", FileAccess.READ)
	if f == null:
		print("FAIL: cannot open res://tests/refs/flight_ref.json")
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		print("FAIL: flight_ref.json parse error")
		quit(1)
		return

	# --- 常数平价（移植侧 vs 参考 constants 块） ---
	var consts: Dictionary = parsed.get("constants", {})
	var const_fail := 0
	const_fail += _check_const("THRUST_MIL", FM.THRUST_MIL, consts.get("THRUST_MIL"))
	const_fail += _check_const("THRUST_AB", FM.THRUST_AB, consts.get("THRUST_AB"))
	const_fail += _check_const("DRAG_K", FM.DRAG_K, consts.get("DRAG_K"))
	const_fail += _check_const("V_MIN", FM.V_MIN, consts.get("V_MIN"))
	const_fail += _check_const("V_MAX", FM.V_MAX, consts.get("V_MAX"))
	const_fail += _check_const("V_MIN_GROUND", FM.V_MIN_GROUND, consts.get("V_MIN_GROUND"))
	const_fail += _check_const("P_SCALE", FM.P_SCALE, 6.0)
	var fl_ref: Dictionary = consts.get("FL", {})
	var fl_gd: Dictionary = FM.FL
	for key in fl_ref:
		if not fl_gd.has(key):
			print("FAIL FL: missing key ", key)
			const_fail += 1
			continue
		const_fail += _check_const("FL." + key, fl_gd.get(key), fl_ref.get(key))
	if const_fail != 0:
		print("FAIL flight_test constants: ", const_fail, " mismatches")
		quit(1)
		return
	print("constants parity OK (THRUST_MIL/THRUST_AB/DRAG_K/V_MIN/V_MAX/V_MIN_GROUND/P_SCALE/FL)")

	# --- 三场景复放 ---
	var scenarios: Array = parsed.get("scenarios", [])
	if scenarios.size() != 3:
		print("FAIL: expected 3 scenarios, got ", scenarios.size())
		quit(1)
		return
	var all_ok := true
	var last_steps := 0
	for sc_v in scenarios:
		var sc: Dictionary = sc_v
		var name_s := String(sc.get("name"))
		var init_d: Dictionary = sc.get("initial", {})
		var v0 := float(init_d.get("v"))
		var boost: bool = init_d.get("boost")
		var o_init: Dictionary = init_d.get("o", {})
		var dt := float(sc.get("dt"))
		var steps := int(sc.get("steps"))
		var trace: Array = sc.get("trace", [])
		var sm_key := String(o_init.get("smKey", ""))
		last_steps = steps

		# 复放规则：复位 + _thrSmState[smKey] = 0
		FM.reset_statics()
		FM.thr_sm_state[sm_key] = 0.0
		var o := {"smKey": sm_key, "engineOn": bool(o_init.get("engineOn", true))}
		var v := v0
		var max_d := 0.0
		var first_div := -1
		var n_fail := 0
		var vs1: Array = [v0]        # 第一遍逐步速度/平滑态（确定性复放对比基准）
		var sm1: Array = [float(FM.thr_sm_state.get(sm_key, 0.0))]
		# trace[0]：初始状态平价
		var t0: Dictionary = trace[0]
		var d0: float = abs(v - float(t0.get("v"))) + abs(float(FM.thr_sm_state.get(sm_key, 0.0)) - float(t0.get("sm")))
		if d0 >= TOL:
			n_fail += 1
			first_div = 0
		for i in range(1, steps + 1):
			var r: Dictionary = FM.integrate_flight_speed(dt, boost, v, o)
			v = float(r.get("v"))
			vs1.append(v)
			sm1.append(float(FM.thr_sm_state.get(sm_key, 0.0)))
			var tr: Dictionary = trace[i]
			var d_v: float = abs(v - float(tr.get("v")))
			var d_sm: float = abs(float(r.get("sm")) - float(tr.get("sm")))
			# 平滑态平价：函数副作用写入的状态必须与参考 trace 一致
			var d_state: float = abs(float(FM.thr_sm_state.get(sm_key, 0.0)) - float(tr.get("sm")))
			var d_th: float = abs(float(r.get("thrustAccel")) - float(tr.get("thrustAccel")))
			var d_dr: float = abs(float(r.get("dragAccel")) - float(tr.get("dragAccel")))
			var d_ne: float = abs(float(r.get("netAccel")) - float(tr.get("netAccel")))
			var d: float = max(d_v, max(d_sm, max(d_state, max(d_th, max(d_dr, d_ne)))))
			if d > max_d:
				max_d = d
			if d >= TOL and first_div < 0:
				first_div = i
				print("  first divergence [", name_s, "] step ", i,
					": d_v=", d_v, " d_sm=", d_sm, " d_state=", d_state,
					" d_thrust=", d_th, " d_drag=", d_dr, " d_net=", d_ne,
					" v_gd=", v, " v_ref=", float(tr.get("v")))
			if d_v >= TOL or d_sm >= TOL or d_state >= TOL:
				n_fail += 1

		# 确定性：同场景再复放两遍，与第一遍逐步逐位一致
		var det_ok := true
		for rep in 2:
			FM.reset_statics()
			FM.thr_sm_state[sm_key] = 0.0
			var v2 := v0
			for i in range(1, steps + 1):
				var r2: Dictionary = FM.integrate_flight_speed(dt, boost, v2, o)
				v2 = float(r2.get("v"))
				if v2 != float(vs1[i]) or float(FM.thr_sm_state.get(sm_key, 0.0)) != float(sm1[i]):
					det_ok = false
					break
			if not det_ok:
				break

		var ok := n_fail == 0 and det_ok
		all_ok = all_ok and ok
		print(("PASS" if ok else "FAIL"), " [", name_s, "] steps=", steps,
			" max delta=", max_d, " first divergence step=", first_div,
			" failures=", n_fail, " determinism=", ("OK" if det_ok else "BROKEN"))

	if all_ok:
		print("PASS flight_test: 3 scenarios x ", last_steps + 1, " steps within ", TOL)
		quit(0)
	else:
		print("FAIL flight_test: see per-scenario lines above")
		quit(1)

static func _check_const(label: String, got: Variant, want: Variant) -> int:
	var d: float = abs(float(got) - float(want))
	if d >= TOL:
		print("FAIL const ", label, ": got ", got, " want ", want, " delta ", d)
		return 1
	return 0
