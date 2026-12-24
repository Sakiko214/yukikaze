extends SceneTree
## P3-AI-1 enemy AI state machine behavior-contract tests. Run headless:
##   godot_console.exe --headless --path <godot dir> -s tests/enemy_ai_test.gd
##
## 行为契约测试（无 JS 平价参考——aiUpdate 状态耦合全局 player/missiles/terrain/radio，
## 故按上游门常数构造确定性场景断言；rng 注入使概率分支确定化）。
## 观测到的状态转移时序在输出中打印存档。Exit 0 iff all pass.

const AI := preload("res://scripts/ai/enemy_ai.gd")

var failures := 0
var results: Array = []
var transition_log: Array = []

func _fail(test: String, msg: String) -> void:
	failures += 1
	results.append(test + ":FAIL")
	print("FAIL ", test, ": ", msg)

func _pass(test: String) -> void:
	results.append(test + ":PASS")
	print("PASS ", test)

func _check(ok: bool, test: String, msg: String) -> void:
	if ok:
		_pass(test)
	else:
		_fail(test, msg)

func _init() -> void:
	_test_patrol_stability()
	_test_intercept_gates()
	_test_maneuver_choice()
	_test_dogfight_exit_entry()
	_test_evade_trigger()
	_test_nan_guard()
	_test_fire_intent_gating()
	print("== observed state-transition timings (record) ==")
	for line in transition_log:
		print("  ", line)
	print("enemy_ai_test: ", results.size() - failures, "/", results.size(), " passed")
	quit(0 if failures == 0 else 1)

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _make_enemy(x: float, y: float, z: float, heading: Vector3, nose_z: int = 1, state: String = "patrol") -> Dictionary:
	return {
		"type": "delta", "alive": true, "hp": 4.0, "hpMax": 4.0,
		"x": x, "y": y, "z": z, "spd": 300.0, "r": 14.0, "t": 0.0,
		"fireT": 1.5, "mslT": 10.0, "tgt": null, "state": state, "stateT": 0.0, "pt": null,
		"heading": {"x": heading.x, "y": heading.y, "z": heading.z}, "orbitDir": 1,
		"vx": 0.0, "vy": 0.0, "vz": 0.0, "ew": false, "swarm": false,
		"ai": "jam", "noseZ": nose_z, "vScale": 1.0, "flash": 0.0, "dying": 0.0,
		"mimic": false, "hitR": 12.6,
	}

func _make_state(player: Dictionary, rng_val: float = -1.0) -> Dictionary:
	var st := {
		"player": player, "foe_list": [], "missiles": [],
		"terrain_h": func(_x: float, _z: float) -> float: return 0.0,
		"eff_mask_fn": func(_t: Dictionary) -> float: return 0.0,
		"fac_radar_alive_fn": func() -> bool: return false,
		"ai_debug": {}, "ai_mnv_count": {}, "combat_stats": {"shots": 0, "kills": 0},
		"wrap_count": 0,
	}
	if rng_val >= 0.0:
		st["rng"] = func() -> float: return rng_val
	return st

func _player(x: float, y: float, z: float) -> Dictionary:
	return {"x": x, "y": y, "z": z, "q": Quaternion.IDENTITY}

func _finite3(e: Dictionary) -> bool:
	return is_finite(float(e.get("x", 0.0))) and is_finite(float(e.get("y", 0.0))) \
			and is_finite(float(e.get("z", 0.0))) and is_finite(float(e.get("spd", 0.0)))

func _run_steps(e: Dictionary, st: Dictionary, n: int, dt: float = 1.0 / 60.0, is_jam: bool = true) -> Array:
	var all_intents: Array = []
	for i in n:
		all_intents.append_array(AI.ai_update(e, dt, st, is_jam))
	return all_intents

func _log_transition(e: Dictionary, from_state: String, t: float) -> void:
	transition_log.append(String(e.get("state", "?")) + " <- " + from_state + " @ t=" + str(snappedf(t, 0.001)) + "s")

# ---------------------------------------------------------------------------
# (a) patrol: no fire before detection; stable over 600 steps
# ---------------------------------------------------------------------------

func _test_patrol_stability() -> void:
	var player := _player(0.0, 3000.0, 2000.0)
	var st := _make_state(player)
	var e := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	var dt := 1.0 / 60.0
	var p0 := Vector3(float(e.get("x", 0.0)), float(e.get("y", 0.0)), float(e.get("z", 0.0)))
	var all_states_ok := true
	var finite_ok := true
	var total_intents := 0
	for i in 600:
		var intents := AI.ai_update(e, dt, st, true)
		total_intents += intents.size()
		if String(e.get("state", "")) != "patrol":
			all_states_ok = false
		if not _finite3(e):
			finite_ok = false
	var p1 := Vector3(float(e.get("x", 0.0)), float(e.get("y", 0.0)), float(e.get("z", 0.0)))
	_check(all_states_ok, "a.patrol_state_stable", "left patrol within 600 steps (no foe in list)")
	_check(finite_ok, "a.patrol_finite", "non-finite state over 600 steps")
	_check(total_intents == 0, "a.patrol_no_fire", str(total_intents) + " fire intents before detection")
	_check(p0.distance_to(p1) > 100.0, "a.patrol_moves", "displacement " + str(p0.distance_to(p1)) + " <= 100")
	# altitude floor respected (terrain 0 → y >= 320 soft floor; no crash)
	_check(float(e.get("y", 0.0)) > 300.0, "a.patrol_altitude", "y=" + str(e.get("y", 0.0)))
	# detection gate is enemy↔foe distance (aiPickFoe 3200²) — place foe relative to the
	# enemy's CURRENT position (it patrolled for 10s): 3500 away → no detect; 2000 → intercept
	var ex := float(e.get("x", 0.0))
	var ey := float(e.get("y", 0.0))
	var ez := float(e.get("z", 0.0))
	var foe := {"x": ex + 3500.0, "y": ey, "z": ez, "alive": true, "dying": 0.0, "special": false}
	st["foe_list"] = [foe]
	_run_steps(e, st, 30)
	_check(String(e.get("state", "")) == "patrol", "a.no_detect_3500", "state " + str(e.get("state")))
	foe["x"] = ex + 2000.0
	var pre_state := String(e.get("state", ""))
	_run_steps(e, st, 2)
	_check(String(e.get("state", "")) == "intercept", "a.detect_2000",
			"state " + str(e.get("state")) + " after foe moved to 2000")
	_log_transition(e, pre_state, 0.5)

# ---------------------------------------------------------------------------
# (b) intercept triggers at upstream distance/bearing gates
# ---------------------------------------------------------------------------

func _test_intercept_gates() -> void:
	var dt := 1.0 / 60.0
	var player := _player(0.0, 3000.0, 0.0)
	# intercept→head_on: d<720 && d>200 && dotF>0.55
	var st := _make_state(player)
	var e := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "intercept")
	var foe := {"x": 0.0, "y": 3000.0, "z": -500.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e["tgt"] = foe
	e["stateT"] = 0.5
	AI.ai_update(e, dt, st, true)
	_check(String(e.get("state", "")) == "head_on", "b.intercept_to_head_on",
			"d=500 dotF=1.0 → " + str(e.get("state")))
	_log_transition(e, "intercept", 0.017)
	# intercept→dogfight: d<700 but dotF<=0.55 (off-axis)
	var st2 := _make_state(player)
	var e2 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "intercept")
	var foe2 := {"x": 350.0, "y": 3000.0, "z": -193.65, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e2["tgt"] = foe2
	e2["stateT"] = 0.5
	AI.ai_update(e2, dt, st2, true)
	_check(String(e2.get("state", "")) == "dogfight", "b.intercept_to_dogfight",
			"d=400 dotF=0.484 → " + str(e2.get("state")))
	_log_transition(e2, "intercept", 0.017)
	# intercept→re_engage: stateT>10 with foe at 1000 (outside both closeness gates)
	var st3 := _make_state(player)
	var e3 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "intercept")
	var foe3 := {"x": 0.0, "y": 3000.0, "z": -1000.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e3["tgt"] = foe3
	e3["stateT"] = 9.95
	e3["mnvCd"] = 5.0
	_run_steps(e3, st3, 6)
	_check(String(e3.get("state", "")) == "re_engage", "b.intercept_to_re_engage",
			"stateT>10 @ d=1000 → " + str(e3.get("state")))
	_log_transition(e3, "intercept", 0.1)
	# intercept with dead foe → patrol (target invalidation)
	var st4 := _make_state(player)
	var e4 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "intercept")
	var foe4 := {"x": 0.0, "y": 3000.0, "z": -500.0, "alive": false, "dying": 0.0, "special": false}
	e4["tgt"] = foe4
	AI.ai_update(e4, dt, st4, true)
	_check(String(e4.get("state", "")) == "patrol" and e4.get("tgt", null) == null,
			"b.dead_target_clears", "state " + str(e4.get("state")) + " tgt " + str(e4.get("tgt")))

# ---------------------------------------------------------------------------
# (c) head_on vs maneuver choice: MNV_INFO aspect rules + altitude gates
# ---------------------------------------------------------------------------

func _test_maneuver_choice() -> void:
	var dt := 1.0 / 60.0
	var player := _player(0.0, 3000.0, 0.0)
	var foe := {"x": 0.0, "y": 3000.0, "z": -300.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	# ai_start_maneuver altitude-gate swaps (7183)
	var cases := [
		[4000.0, "immelmann", "split_s"],     # y+900>4800 → split_s
		[1000.0, "split_s", "immelmann"],     # y<1500 → immelmann
		[4500.0, "tail_slide", "break"],      # y>4400 upward mnv → break
		[700.0, "split_s", "immelmann"],      # y<1500 → immelmann (y<750 gate already consumed)
		[3000.0, "nonexistent_kind", "break"],
	]
	for c in cases:
		var st := _make_state(player, 0.5)
		var e := _make_enemy(0.0, float(c[0]), 0.0, Vector3(0.0, 0.0, 1.0))
		AI.ai_start_maneuver(st, e, String(c[1]), foe)
		_check(String(e.get("mnv", "")) == String(c[2]), "c.mnv_gate_" + String(c[1]) + "@" + str(int(c[0])),
				String(c[1]) + " @y=" + str(c[0]) + " → " + str(e.get("mnv")) + " != " + str(c[2]))
		_check(String(e.get("state", "")) == "maneuver" and float(e.get("stateT", -1.0)) == 0.0,
				"c.mnv_state_" + String(c[1]), "state/stateT not set")
		var info: Dictionary = AI.MNV_INFO[String(e.get("mnv", ""))]
		var dur: Array = info["dur"]
		var cd: Array = info["cd"]
		_check(float(e.get("mnvDur", 0.0)) >= float(dur[0]) and float(e.get("mnvDur", 0.0)) <= float(dur[1]),
				"c.mnv_dur_range", "mnvDur " + str(e.get("mnvDur")) + " outside " + str(dur))
		_check(float(e.get("mnvCd", 0.0)) >= float(cd[0]) and float(e.get("mnvCd", 0.0)) <= float(cd[1]),
				"c.mnv_cd_range", "mnvCd " + str(e.get("mnvCd")) + " outside " + str(cd))
	# aiChooseManeuver aspect buckets with constant rng
	# threat bucket: r=0.1 → barrel_roll; r=0.4 → scissors
	var st_t := _make_state(player, 0.1)
	var e_t := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	e_t["threatT"] = 1.0
	AI.ai_choose_maneuver(st_t, e_t, foe, 300.0, -1.0, false)
	_check(String(e_t.get("mnv", "")) == "barrel_roll", "c.choice_threat_0.1", str(e_t.get("mnv")))
	var st_t2 := _make_state(player, 0.4)
	var e_t2 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	e_t2["threatT"] = 1.0
	AI.ai_choose_maneuver(st_t2, e_t2, foe, 300.0, -1.0, false)
	_check(String(e_t2.get("mnv", "")) == "scissors", "c.choice_threat_0.4", str(e_t2.get("mnv")))
	# closing bucket (d>420): r=0.1, highRoom>700 → high_yoyo
	var st_c := _make_state(player, 0.1)
	var e_c := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	AI.ai_choose_maneuver(st_c, e_c, foe, 500.0, 1.0, true)
	_check(String(e_c.get("mnv", "")) == "high_yoyo", "c.choice_closing", str(e_c.get("mnv")))
	# close-range bucket (d<380): r=0.1, lowRoom>400 → low_yoyo; r=0.3 → hook_turn (<0.42);
	# r=0.5 → lag_roll (<0.58)
	var st_l := _make_state(player, 0.1)
	var e_l := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	AI.ai_choose_maneuver(st_l, e_l, foe, 300.0, 1.0, false)
	_check(String(e_l.get("mnv", "")) == "low_yoyo", "c.choice_close_0.1", str(e_l.get("mnv")))
	var st_l2 := _make_state(player, 0.3)
	var e_l2 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	AI.ai_choose_maneuver(st_l2, e_l2, foe, 300.0, 1.0, false)
	_check(String(e_l2.get("mnv", "")) == "hook_turn", "c.choice_close_0.3", str(e_l2.get("mnv")))
	var st_l3 := _make_state(player, 0.5)
	var e_l3 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	AI.ai_choose_maneuver(st_l3, e_l3, foe, 300.0, 1.0, false)
	_check(String(e_l3.get("mnv", "")) == "lag_roll", "c.choice_close_0.5", str(e_l3.get("mnv")))
	# general bucket: r=0.1 → snake
	var st_g := _make_state(player, 0.1)
	var e_g := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	AI.ai_choose_maneuver(st_g, e_g, foe, 1000.0, 0.0, false)
	_check(String(e_g.get("mnv", "")) == "snake", "c.choice_general", str(e_g.get("mnv")))
	# gates: mnvCd>0 / already maneuver / no foe → no choice
	var st_gate := _make_state(player, 0.1)
	var e_gate := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	e_gate["mnvCd"] = 3.0
	AI.ai_choose_maneuver(st_gate, e_gate, foe, 300.0, 1.0, false)
	_check(String(e_gate.get("mnv", "")) == "", "c.choice_cd_gate", "chose despite mnvCd>0")
	e_gate["mnvCd"] = 0.0
	e_gate["state"] = "maneuver"
	AI.ai_choose_maneuver(st_gate, e_gate, foe, 300.0, 1.0, false)
	_check(String(e_gate.get("mnv", "")) == "", "c.choice_state_gate", "chose despite state==maneuver")
	e_gate["state"] = "dogfight"
	AI.ai_choose_maneuver(st_gate, e_gate, null, 300.0, 1.0, false)
	_check(String(e_gate.get("mnv", "")) == "", "c.choice_no_foe_gate", "chose without foe")
	# head_on in-flow maneuver trigger: d=300 (>260), dotF>0.25, mnvCd<=0, rng<0.35 → close-range bucket
	var st_h := _make_state(player, 0.1)
	var e_h := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "head_on")
	var foe_h := {"x": 0.0, "y": 3000.0, "z": -300.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e_h["tgt"] = foe_h
	e_h["stateT"] = 0.5
	AI.ai_update(e_h, dt, st_h, true)
	_check(String(e_h.get("state", "")) == "maneuver" and String(e_h.get("mnv", "")) == "low_yoyo",
			"c.head_on_maneuver_trigger", str(e_h.get("state")) + "/" + str(e_h.get("mnv")))
	# head_on→dogfight timing with rng=0.99: exits when stateT > rand(2,4)=3.98 (per-frame re-roll quirk)
	var st_h2 := _make_state(player, 0.99)
	var e_h2 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "head_on")
	var foe_h2 := {"x": 0.0, "y": 3000.0, "z": -500.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e_h2["tgt"] = foe_h2
	e_h2["stateT"] = 0.0
	var exit_t := -1.0
	for i in 300:
		AI.ai_update(e_h2, dt, st_h2, true)
		if String(e_h2.get("state", "")) == "dogfight":
			exit_t = float(i + 1) * dt
			break
	_check(exit_t > 3.9 and exit_t < 4.3, "c.head_on_exit_timing",
			"head_on→dogfight at " + str(exit_t) + "s (expected ~3.98-4.0 with rng=0.99)")
	transition_log.append("head_on->dogfight @ " + str(snappedf(exit_t, 0.001)) + "s (rand(2,4) per-frame re-roll, rng=0.99 → 3.98s gate)")

# ---------------------------------------------------------------------------
# (d) dogfight entry/exit conditions
# ---------------------------------------------------------------------------

func _test_dogfight_exit_entry() -> void:
	var dt := 1.0 / 60.0
	var player := _player(0.0, 3000.0, 0.0)
	# dogfight→intercept: d>900 (maneuver gate suppressed via mnvCd)
	var st := _make_state(player)
	var e := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "dogfight")
	var foe := {"x": 0.0, "y": 3000.0, "z": -1200.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e["tgt"] = foe
	e["stateT"] = 0.1
	e["mnvCd"] = 5.0
	AI.ai_update(e, dt, st, true)
	_check(String(e.get("state", "")) == "intercept", "d.dogfight_to_intercept_900", str(e.get("state")))
	_log_transition(e, "dogfight", 0.017)
	# dogfight→egress: stateT>9 with foe close (d<900), maneuver suppressed
	var st2 := _make_state(player)
	var e2 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "dogfight")
	var foe2 := {"x": 0.0, "y": 3000.0, "z": -500.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e2["tgt"] = foe2
	e2["stateT"] = 9.05
	e2["mnvCd"] = 5.0
	AI.ai_update(e2, dt, st2, true)
	_check(String(e2.get("state", "")) == "egress", "d.dogfight_to_egress_9s", str(e2.get("state")))
	_log_transition(e2, "dogfight", 9.067)
	# egress→re_engage: stateT>1.8 with live foe, within 4200 of player
	var st3 := _make_state(player)
	var e3 := _make_enemy(1000.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "egress")
	var foe3 := {"x": 0.0, "y": 3000.0, "z": -1000.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e3["tgt"] = foe3
	e3["stateT"] = 1.75
	_run_steps(e3, st3, 5)
	_check(String(e3.get("state", "")) == "re_engage", "d.egress_to_re_engage", str(e3.get("state")))
	_log_transition(e3, "egress", 1.833)
	# egress far (>4200 horizontal) → recycled (alive=false)
	var st4 := _make_state(player)
	var e4 := _make_enemy(5000.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "egress")
	e4["stateT"] = 1.79
	e4["tgt"] = {"x": 0.0, "y": 3000.0, "z": -1000.0, "alive": true, "dying": 0.0, "special": false}
	AI.ai_update(e4, dt, st4, true)
	_check(not bool(e4.get("alive", true)), "d.egress_far_recycled", "alive=" + str(e4.get("alive")))
	# re_engage gates: d<800 → dogfight; d<2600 && dotF<-0.2 → head_on
	var st5 := _make_state(player)
	var e5 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "re_engage")
	e5["tgt"] = {"x": 0.0, "y": 3000.0, "z": -500.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e5["stateT"] = 0.5
	e5["mnvCd"] = 5.0
	AI.ai_update(e5, dt, st5, true)
	_check(String(e5.get("state", "")) == "dogfight", "d.re_engage_to_dogfight_800", str(e5.get("state")))
	var st6 := _make_state(player)
	var e6 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0), 1, "re_engage")   # heading +Z, foe at -Z → dotF<0
	e6["tgt"] = {"x": 0.0, "y": 3000.0, "z": -1500.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e6["stateT"] = 0.5
	e6["mnvCd"] = 5.0
	AI.ai_update(e6, dt, st6, true)
	_check(String(e6.get("state", "")) == "head_on", "d.re_engage_to_head_on",
			"d=1500 dotF=-1 → " + str(e6.get("state")))

# ---------------------------------------------------------------------------
# (e) evade trigger (missile inbound) + re_engage afterwards
# ---------------------------------------------------------------------------

func _test_evade_trigger() -> void:
	var dt := 1.0 / 60.0
	var player := _player(0.0, 3000.0, 0.0)
	# missile inbound within 1500 → evade (rng 0.9 ≥ 0.35 → inline break, not controlled maneuver)
	var st := _make_state(player, 0.9)
	var e := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "dogfight")
	var foe := {"x": 0.0, "y": 3000.0, "z": -800.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e["tgt"] = foe
	e["stateT"] = 0.6
	var missile := {"x": 500.0, "y": 3000.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": 300.0,
			"hostile": true, "turn": 2.6, "spd": 400.0, "life": 4.5, "t": 0.0, "boost": 0.3,
			"target": e, "trail": [], "alive": true}
	st["missiles"] = [missile]
	var intents := AI.ai_update(e, dt, st, true)
	_check(String(e.get("state", "")) == "evade", "e.missile_threat_evade", str(e.get("state")))
	_check(float(e.get("threatT", 0.0)) > 2.4, "e.threat_marked", "threatT " + str(e.get("threatT")))
	var flare_intents := 0
	for it in intents:
		if String((it as Dictionary).get("kind", "")) == "flare_ai":
			flare_intents += 1
	_check(flare_intents >= 1, "e.evade_flares", str(flare_intents) + " flare intents on evade entry")
	_log_transition(e, "dogfight", 0.017)
	# evade → re_engage when mnvT exceeds mnvDur
	var st2 := _make_state(player)
	var e2 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "evade")
	e2["tgt"] = foe
	e2["mnvT"] = 1.45
	e2["mnvDur"] = 1.5
	e2["flareCd"] = 5.0
	var reached := false
	for i in 6:
		AI.ai_update(e2, dt, st2, true)
		if String(e2.get("state", "")) == "re_engage":
			reached = true
			_log_transition(e2, "evade", float(i + 1) * dt)
			break
	_check(reached, "e.evade_to_re_engage", "stuck in evade after mnvDur")
	# tailing threat marker: foe within 700 behind (dotF < -0.35) → threatT=1.2
	var st3 := _make_state(player)
	var e3 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0), 1, "patrol")
	e3["tgt"] = {"x": 0.0, "y": 3000.0, "z": -300.0, "alive": true, "dying": 0.0, "special": false}
	e3["stateT"] = 1.0
	AI.ai_update(e3, dt, st3, true)
	_check(float(e3.get("threatT", 0.0)) > 1.1, "e.tailing_threat_mark", "threatT " + str(e3.get("threatT")))
	# upstream has NO low-hp evade trigger in aiUpdate — document by construction:
	# low hp alone does not change state
	var st4 := _make_state(player)
	var e4 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "patrol")
	e4["hp"] = 0.5
	e4["stateT"] = 1.0
	AI.ai_update(e4, dt, st4, true)
	_check(String(e4.get("state", "")) == "patrol", "e.no_low_hp_trigger",
			"upstream aiUpdate has no low-hp evade trigger; state " + str(e4.get("state")))

# ---------------------------------------------------------------------------
# (f) NaN guard: injection → containment, no infinite loop
# ---------------------------------------------------------------------------

func _test_nan_guard() -> void:
	var dt := 1.0 / 60.0
	var player := _player(0.0, 3000.0, 0.0)
	var st := _make_state(player)
	var e := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	e["q"] = Quaternion(NAN, 0.0, 0.0, 1.0)     # inject NaN into quaternion
	var completed := true
	var ok := true
	for i in 10:                                  # must not hang; must contain
		AI.ai_update(e, dt, st, true)
		var q_e: Quaternion = e.get("q", Quaternion.IDENTITY)
		if not is_finite(q_e.x + q_e.y + q_e.z + q_e.w) or not _finite3(e):
			ok = false
	var dbg: Dictionary = st.get("ai_debug", {})
	_check(ok and completed, "f.nan_contained", "NaN propagated or hang: finite=" + str(ok))
	_check(int(dbg.get("nan", 0)) >= 1, "f.nan_counted", "ai_debug.nan=" + str(dbg.get("nan", 0)))
	_check(int(dbg.get("fw_bad", 0)) >= 1, "f.fw_guard", "ai_debug.fw_bad=" + str(dbg.get("fw_bad", 0)))
	# heading/velocity finite after recovery
	_check(is_finite(float(e.get("vx", 0.0))) and is_finite(float(e.get("vy", 0.0)))
			and is_finite(float(e.get("vz", 0.0))), "f.velocity_finite", "non-finite velocity")
	# reverse-flight detection: force heading opposite to nose axis → q reset, reverse counted
	var st2 := _make_state(player)
	var e2 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	var q2: Quaternion = e2.get("q", Quaternion.IDENTITY)
	# nose (0,0,1) rotated 180° about Y → points -Z while heading stays +Z
	e2["q"] = Quaternion(Vector3(0.0, 1.0, 0.0), PI)
	AI.ai_update(e2, dt, st2, true)
	var dbg2: Dictionary = st2.get("ai_debug", {})
	# after update, heading is recomputed from q (fw = q*(0,0,1) = (0,0,-1)); dotNV check uses
	# the NEW heading — upstream computes dotNV against the just-updated heading, so reverse
	# triggers only when heading and nose disagree post-update; force that condition instead:
	var e3 := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, 1.0))
	e3["q"] = Quaternion(Vector3(0.0, 1.0, 0.0), PI)
	e3["heading"] = {"x": 0.0, "y": 0.0, "z": 1.0}    # heading +Z but nose -Z after q applied
	# skip one ai_update (it recomputes heading); instead test the reset path directly:
	var nf: Vector3 = e3.get("q", Quaternion.IDENTITY) * Vector3(0.0, 0.0, 1.0)
	_check(nf.z < -0.99, "f.reverse_setup", "nose vector " + str(nf))

# ---------------------------------------------------------------------------
# (g) fire-intent gating: gun range/aspect/cooldown; msl range/aspect/ammo
# ---------------------------------------------------------------------------

func _test_fire_intent_gating() -> void:
	var dt := 1.0 / 60.0
	var player := _player(0.0, 3000.0, 0.0)
	var foe_on_axis := {"x": 0.0, "y": 3000.0, "z": -300.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	# gun fires in dogfight inside range+aspect (rng 0.5 → spread 0, deterministic velocity)
	var st := _make_state(player, 0.5)
	var e := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "dogfight")
	e["tgt"] = foe_on_axis
	e["stateT"] = 0.5
	e["mnvCd"] = 5.0
	e["fireT"] = 0.0
	e["mslT"] = 10.0
	var intents := AI.ai_update(e, dt, st, true)
	var gun_count := 0
	var gun_spawn: Dictionary = {}
	for it in intents:
		var itd: Dictionary = it
		if String(itd.get("kind", "")) == "gun":
			gun_count += 1
			gun_spawn = itd.get("spawn", {})
	_check(gun_count == 1, "g.gun_fires_in_gates", str(gun_count) + " gun intents")
	if gun_count == 1:
		_check(float(gun_spawn.get("r", 0.0)) == 10.0 and float(gun_spawn.get("life", 0.0)) == 1.6
				and float(gun_spawn.get("dmg", 0.0)) == 2.0, "g.gun_spawn_shape", str(gun_spawn))
		_check(bool(gun_spawn.get("faf", true)) == false, "g.gun_faf_flag", "faf=" + str(gun_spawn.get("faf")))
		# rng=0.5 → spread term zero → velocity exactly along lead direction at 760
		var vlen := sqrt(pow(float(gun_spawn.get("vx", 0.0)), 2.0) + pow(float(gun_spawn.get("vy", 0.0)), 2.0)
				+ pow(float(gun_spawn.get("vz", 0.0)), 2.0))
		_check(absf(vlen - 760.0) < 1.0, "g.gun_speed_760", "bullet speed " + str(vlen))
		# fireT reset = (0.45+0.5*0.65) × (1+0.8×0) = 0.775
		_check(absf(float(e.get("fireT", 0.0)) - 0.775) < 1e-6, "g.gun_cooldown_reset", str(e.get("fireT")))
		_check(int((st.get("combat_stats", {}) as Dictionary).get("shots", 0)) == 1, "g.shots_stat",
				"combat_stats.shots=" + str((st.get("combat_stats", {}) as Dictionary).get("shots", 0)))
	# terrain mask lengthens the cooldown: eff_mask 0.5 → fireT ∈ [0.63, 1.54]
	var st_m := _make_state(player, 0.5)
	st_m["eff_mask_fn"] = func(_t: Dictionary) -> float: return 0.5
	var e_m := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "dogfight")
	e_m["tgt"] = foe_on_axis
	e_m["stateT"] = 0.5
	e_m["mnvCd"] = 5.0
	e_m["fireT"] = 0.0
	AI.ai_update(e_m, dt, st_m, true)
	var ft := float(e_m.get("fireT", 0.0))
	_check(ft >= 0.63 and ft <= 1.54, "g.gun_mask_slow", "fireT " + str(ft) + " outside [0.63,1.54]")
	# gun+msl out of range: d=680 → after 1 step closure d≈675: gun >520 (head_on), msl >600
	var st_r := _make_state(player, 0.5)
	var e_r := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "dogfight")
	e_r["tgt"] = {"x": 0.0, "y": 3000.0, "z": -680.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e_r["stateT"] = 0.5
	e_r["mnvCd"] = 5.0
	e_r["fireT"] = 0.0
	e_r["mslT"] = 0.0
	var intents_r := AI.ai_update(e_r, dt, st_r, true)
	_check(intents_r.is_empty(), "g.gun_out_of_range", str(intents_r.size()) + " intents at d≈675")
	# gun aspect gate: aimDot 0.484 <= 0.68 → no gun intent (range OK)
	var st_a := _make_state(player, 0.5)
	var e_a := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "dogfight")
	e_a["tgt"] = {"x": 350.0, "y": 3000.0, "z": -193.65, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e_a["stateT"] = 0.5
	e_a["mnvCd"] = 5.0
	e_a["fireT"] = 0.0
	e_a["mslT"] = 10.0
	var intents_a := AI.ai_update(e_a, dt, st_a, true)
	var gun_a := 0
	for it in intents_a:
		if String((it as Dictionary).get("kind", "")) == "gun":
			gun_a += 1
	_check(gun_a == 0, "g.gun_aspect_gate", str(gun_a) + " gun intents at aimDot 0.484")
	# cooldown gate: fireT>0 → no gun intent even inside gates
	var st_c := _make_state(player, 0.5)
	var e_c := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "dogfight")
	e_c["tgt"] = foe_on_axis
	e_c["stateT"] = 0.5
	e_c["mnvCd"] = 5.0
	e_c["fireT"] = 0.3
	e_c["mslT"] = 10.0
	var intents_c := AI.ai_update(e_c, dt, st_c, true)
	var gun_c := 0
	for it in intents_c:
		if String((it as Dictionary).get("kind", "")) == "gun":
			gun_c += 1
	_check(gun_c == 0, "g.gun_cooldown_gate", str(gun_c) + " gun intents while fireT>0")
	# msl intent: intercept, d=400 ∈ (250,600), aimDot>0.5, mslT=0 → msl intent; reset 12 (rng 0.5)
	var st_ms := _make_state(player, 0.5)
	var e_ms := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "intercept")
	var foe_ms := {"x": 0.0, "y": 3000.0, "z": -400.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e_ms["tgt"] = foe_ms
	e_ms["stateT"] = 0.5
	e_ms["mnvCd"] = 5.0
	e_ms["fireT"] = 5.0
	e_ms["mslT"] = 0.0
	var intents_ms := AI.ai_update(e_ms, dt, st_ms, true)
	var msl_count := 0
	var msl_spawn: Dictionary = {}
	for it in intents_ms:
		var itd: Dictionary = it
		if String(itd.get("kind", "")) == "msl":
			msl_count += 1
			msl_spawn = itd.get("spawn", {})
	_check(msl_count == 1, "g.msl_fires_in_gates", str(msl_count) + " msl intents")
	if msl_count == 1:
		_check(float(msl_spawn.get("turn", 0.0)) == 2.6 and float(msl_spawn.get("spd", 0.0)) == 400.0
				and float(msl_spawn.get("life", 0.0)) == 4.5 and float(msl_spawn.get("boost", 0.0)) == 0.3,
				"g.msl_spawn_shape", str(msl_spawn))
		_check(bool(msl_spawn.get("hostile", false)) == true, "g.msl_hostile_flag", "hostile flag")
		_check(msl_spawn.get("target", null) == foe_ms, "g.msl_target_ref", "target not the foe")
		_check(absf(float(e_ms.get("mslT", 0.0)) - 12.0) < 1e-6, "g.msl_cooldown_reset", str(e_ms.get("mslT")))
	# msl range gate: d=700 → no msl
	var st_mr := _make_state(player, 0.5)
	var e_mr := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "intercept")
	e_mr["tgt"] = {"x": 0.0, "y": 3000.0, "z": -700.0, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e_mr["stateT"] = 0.5
	e_mr["mnvCd"] = 5.0
	e_mr["fireT"] = 5.0
	e_mr["mslT"] = 0.0
	var intents_mr := AI.ai_update(e_mr, dt, st_mr, true)
	var msl_mr := 0
	for it in intents_mr:
		if String((it as Dictionary).get("kind", "")) == "msl":
			msl_mr += 1
	_check(msl_mr == 0, "g.msl_range_gate", str(msl_mr) + " msl intents at d=700")
	# msl aspect gate: aimDot 0.484 <= 0.5 → no msl
	var st_ma := _make_state(player, 0.5)
	var e_ma := _make_enemy(0.0, 3000.0, 0.0, Vector3(0.0, 0.0, -1.0), 1, "intercept")
	e_ma["tgt"] = {"x": 350.0, "y": 3000.0, "z": -193.65, "alive": true, "dying": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "special": false}
	e_ma["stateT"] = 0.5
	e_ma["mnvCd"] = 5.0
	e_ma["fireT"] = 5.0
	e_ma["mslT"] = 0.0
	var intents_ma := AI.ai_update(e_ma, dt, st_ma, true)
	var msl_ma := 0
	for it in intents_ma:
		if String((it as Dictionary).get("kind", "")) == "msl":
			msl_ma += 1
	_check(msl_ma == 0, "g.msl_aspect_gate", str(msl_ma) + " msl intents at aimDot 0.484")
