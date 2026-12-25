extends SceneTree
## P3-AI-2 spawn systems / friendlies / DK / director / recon events behavior tests.
## Run headless:
##   godot_console.exe --headless --path <godot dir> -s tests/spawn_test.gd
##
## 行为契约测试（rng 注入确定化）。覆盖：(a) Unit-C y 契约（尊重调用方 y/地形下限/
## 缺省带）；(b) 侦察事件 10.5km 巡航存活（dd>5200 删除不误触发）；(c) 僚机指令
## （follow 编队带/focus 优先级+回退/evade 分散/幂等）；(d) DK 召唤→激光→击落 +
## Unit B5 beam/obj 清除；(e) 导演节奏（600s 种子模拟 + 变体门直测）；(f) 全生成态有限。
## Exit 0 iff all pass.

const SP := preload("res://scripts/ai/spawn_system.gd")

var failures := 0
var results: Array = []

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
	_print_constants()
	_test_unit_c_y_contract()
	_test_recon_event_survival()
	_test_friendlies()
	_test_dancing_knight()
	_test_director_cadence()
	_test_finiter()
	print("spawn_test: ", results.size() - failures, "/", results.size(), " passed")
	quit(0 if failures == 0 else 1)

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _print_constants() -> void:
	print("== ported cadence/spawn constants (record) ==")
	print("  caps: JAM_MAX=", SP.JAM_MAX, " FAF_MAX=", SP.FAF_MAX, " INGRESS_MAX=", SP.INGRESS_MAX,
			" FAF_SOFT_CAP=", SP.FAF_SOFT_CAP, " DK_MAX=", SP.DK_MAX)
	print("  spawn y: default 3000±", SP.Y_DEFAULT_SPAN, " floor +", SP.TERRAIN_FLOOR,
			" ingress floor +", SP.INGRESS_TERRAIN_FLOOR, " anomaly floor +", SP.ANOMALY_TERRAIN_FLOOR,
			" recon bands A ", SP.RECON_A_Y_MIN, "-", SP.RECON_A_Y_MAX,
			" B ", SP.RECON_B_Y_MIN, "-", SP.RECON_B_Y_MAX,
			" C ", SP.RECON_C_Y_MIN, "-", SP.RECON_C_Y_MAX)
	print("  airport clear: <", SP.AF_CLEAR_R, " → push ", SP.AF_PUSH_R,
			" af (", 12200.0, ", ", -6800.0, ") t_l 48000; special-JAM clear ", SP.SPECIAL_JAM_CLEAR_R)
	print("  director: jam cd rand(", SP.JAM_CD_MIN, ",", SP.JAM_CD_MIN + SP.JAM_CD_SPAN,
			")×", SP.JAM_RADAR_MUL, " radar; types r>", SP.CRYSTAL_R, "@t>", SP.CRYSTAL_T,
			"/ r>", SP.DIAMOND_R, "/ elite r<", SP.ELITE_R, "@t>", SP.ELITE_T,
			"; ew r<", SP.EW_R, "@t>", SP.EW_T, "; swarm r<", SP.SWARM_R, "@t>", SP.SWARM_T)
	print("  faf cd rand(", SP.FAF_CD_MIN, ",", SP.FAF_CD_MIN + SP.FAF_CD_SPAN, ")×(1+", SP.FAF_LINK_MUL,
			" link); faf cap ", SP.FAF_FAF_CAP, "(faf mode)/", SP.FAF_MAX, "; overcap +", SP.FAF_OVERCAP,
			"; event cd rand(", SP.EVENT_CD_MIN, ",", SP.EVENT_CD_MIN + SP.EVENT_CD_SPAN, ") pick=eventN%3")
	print("  recon: cd init rand(", SP.RECON_CD_INIT_MIN, ",", SP.RECON_CD_INIT_MIN + SP.RECON_CD_INIT_SPAN,
			") end rand(", SP.RECON_CD_END_MIN, ",", SP.RECON_CD_END_MIN + SP.RECON_CD_END_SPAN,
			") fail ", SP.RECON_CD_FAIL, "; gates y>", SP.RECON_HIGH_Y, " high≤", SP.RECON_HIGH_MAX,
			"; delete dd>", SP.RECON_DD_MAX, " stateT>", SP.RECON_ENT_T_MAX, " t>", SP.RECON_T_MAX,
			"; A r<", SP.RECON_A_R, " B r<", SP.RECON_B_R)
	print("  DK: search ", 3500.0, "² ew×", SP.DK_EW_WEIGHT, "; cone cos ", SP.DK_CONE_DOT, " <", SP.DK_CONE_RANGE,
			"; lock ", SP.DK_LOCK_TIME, " laser ", SP.DK_LASER_T, "/cd ", SP.DK_LASER_CD,
			"; dps ", SP.DK_DPS, "; leave ", SP.DK_LEAVE_DIST, "/", SP.DK_LEAVE_T, "s; min spd ", SP.DK_MIN_SPD)
	print("  JAM long-range missile vs player: lockT rand(", SP.JAM_LOCKT_INIT_MIN, ",",
			SP.JAM_LOCKT_INIT_MIN + SP.JAM_LOCKT_INIT_SPAN, ")/reset rand(", SP.JAM_LOCKT_RESET_MIN, ",",
			SP.JAM_LOCKT_RESET_MIN + SP.JAM_LOCKT_RESET_SPAN, ") p=", SP.JAM_LR_P,
			" hostile<", SP.JAM_LR_HOSTILE_CAP, "; missile turn ", SP.JAM_LR_TURN, " spd ", SP.JAM_LR_SPD,
			" life ", SP.JAM_LR_LIFE)

func _make_state(player_y: float = 3000.0, rng_val: float = -1.0) -> Dictionary:
	var st := {
		"player": {"x": 0.0, "y": player_y, "z": 0.0, "q": Quaternion.IDENTITY},
		"enemies": [], "friendlies": [], "missiles": [], "e_bullets": [],
		"facilities": [], "anomalies": [],
		"mode": "recon", "banshee_mode": false, "link_penalty": false,
		"terrain_h": func(_x: float, _z: float) -> float: return 0.0,
		"t_l": 48000.0, "af_x": 12200.0, "af_z": -6800.0, "special_jam": null,
		"director": {"t": 0.0, "faf_cd": 4.0, "event_cd": 40.0, "event_n": 0},
		"jam_spawn_cd": 0.0, "ai_radio_cd": 0.0,
		"wing_cmd": {"mode": "follow", "tgt": null}, "msl_target": null,
		"recon_ev": {"cd": 0.0, "active": null, "t": 0.0, "ents": []},
		"dk_stats": {"n": 0, "box": 0, "fire": 0, "hit": 0, "friendlyHit": 0, "specialHit": 0,
				"cone": false, "newObjs": 0},
		"combat_stats": {"shots": 0, "kills": 0}, "fac_stats": {"destroyed": 0},
		"ai_debug": {}, "ai_mnv_count": {},
	}
	if rng_val >= 0.0:
		st["rng"] = func() -> float: return rng_val
	return st

func _finite_ent(e: Dictionary) -> bool:
	var q: Quaternion = e.get("q", Quaternion.IDENTITY)
	return is_finite(float(e.get("x", 0.0))) and is_finite(float(e.get("y", 0.0))) \
			and is_finite(float(e.get("z", 0.0))) and is_finite(float(e.get("spd", 0.0))) \
			and is_finite(float(e.get("vx", 0.0))) and is_finite(float(e.get("vy", 0.0))) \
			and is_finite(float(e.get("vz", 0.0))) \
			and is_finite(float(e.get("heading", {"x": 0.0}).get("x", 0.0))) \
			and is_finite(q.x + q.y + q.z + q.w)

# ---------------------------------------------------------------------------
# (a) Unit-C y contract
# ---------------------------------------------------------------------------

func _test_unit_c_y_contract() -> void:
	var st := _make_state(3000.0, 0.5)
	# caller y respected at low terrain
	var e1: Variant = SP.spawn_jam(st, "delta", 0.0, 8000.0, 0.0)
	_check(e1 != null and absf(float((e1 as Dictionary).get("y", 0.0)) - 8000.0) < 1e-9,
			"a.jam_y_respected", "y " + str((e1 as Dictionary).get("y", "?")) + " != 8000")
	# omitted y → 3000±150 band
	var e2: Variant = SP.spawn_jam(st, "delta", 500.0, null, 500.0)
	var y2 := float((e2 as Dictionary).get("y", 0.0))
	_check(y2 >= 2850.0 and y2 <= 3150.0, "a.jam_y_default_band", "y " + str(y2) + " outside 2850-3150")
	# y below terrain+320 → lifted
	var e3: Variant = SP.spawn_jam(st, "delta", 900.0, 100.0, 900.0)
	_check(absf(float((e3 as Dictionary).get("y", 0.0)) - 320.0) < 1e-9,
			"a.jam_y_floor_lift", "y " + str((e3 as Dictionary).get("y", "?")) + " != 320")
	# high terrain → lifted above it
	var st_hi := _make_state(3000.0, 0.5)
	st_hi["terrain_h"] = func(_x: float, _z: float) -> float: return 5000.0
	var e4: Variant = SP.spawn_jam(st_hi, "delta", 950.0, 4000.0, 950.0)
	_check(absf(float((e4 as Dictionary).get("y", 0.0)) - 5320.0) < 1e-9,
			"a.jam_y_high_terrain", "y " + str((e4 as Dictionary).get("y", "?")) + " != 5320")
	# friendly same contract
	var f1: Variant = SP.spawn_friendly(st, 1000.0, 8000.0, 1000.0)
	_check(f1 != null and absf(float((f1 as Dictionary).get("y", 0.0)) - 8000.0) < 1e-9,
			"a.friendly_y_respected", "y " + str((f1 as Dictionary).get("y", "?")) + " != 8000")
	var f2: Variant = SP.spawn_friendly(st, null, null, null)
	var yf := float((f2 as Dictionary).get("y", 0.0))
	_check(yf >= 2850.0 and yf <= 3150.0, "a.friendly_y_default_band", "y " + str(yf))
	var f3: Variant = SP.spawn_friendly(st, 1100.0, 50.0, 1100.0)
	_check(absf(float((f3 as Dictionary).get("y", 0.0)) - 320.0) < 1e-9,
			"a.friendly_y_floor_lift", "y " + str((f3 as Dictionary).get("y", "?")) + " != 320")
	# airport clearance: 5km from AF anchor → pushed to 10.5km
	var st_af := _make_state(3000.0, 0.5)
	var e_af: Variant = SP.spawn_jam(st_af, "delta", 12200.0 + 5000.0, 3000.0, -6800.0)
	var ad := absf(float((e_af as Dictionary).get("x", 0.0)) - 12200.0)
	_check(absf(ad - 10500.0) < 1.0, "a.airport_clearance", "dist from AF " + str(ad) + " != 10500")
	# special JAM 10km clearance → null near, spawned far
	var st_sj := _make_state(3000.0, 0.5)
	st_sj["special_jam"] = {"x": 0.0, "y": 3000.0, "z": 0.0, "alive": true}
	var e_near: Variant = SP.spawn_jam(st_sj, "delta", 3000.0, 3000.0, 0.0)
	_check(e_near == null, "a.special_jam_clear_near", "spawned within 10km of special JAM")
	var e_far: Variant = SP.spawn_jam(st_sj, "delta", 15000.0, 3000.0, 0.0)
	_check(e_far != null, "a.special_jam_clear_far", "blocked beyond 10km")
	# soft cap
	var st_cap := _make_state(3000.0, 0.5)
	for i in 14:
		SP.spawn_friendly(st_cap, null, null, null)
	var f_cap: Variant = SP.spawn_friendly(st_cap, null, null, null)
	_check(f_cap == null and (st_cap.get("friendlies", []) as Array).size() == 14,
			"a.friendly_soft_cap", "cap not enforced: " + str((st_cap.get("friendlies", []) as Array).size()))

# ---------------------------------------------------------------------------
# (b) recon events survive at cruise (dd>5200 deletion does NOT fire)
# ---------------------------------------------------------------------------

func _test_recon_event_survival() -> void:
	# type C (jam_probe): rng 0.8 ≥ 0.70 → C; nm2 = 2 (0.8 ≥ 0.6)
	var st := _make_state(10500.0, 0.8)
	st["recon_ev"]["cd"] = 0.0
	var dt := 1.0 / 60.0
	var kind: Variant = SP.spawn_recon_event(st)
	_check(kind == "jam_probe", "b.recon_type_c", "kind " + str(kind))
	var re: Dictionary = st.get("recon_ev", {})
	var ents: Array = re.get("ents", [])
	_check(ents.size() == 2, "b.recon_c_count", str(ents.size()) + " != 2")
	# y band 7000-10600 respected (Unit C)
	var band_ok := true
	for e in ents:
		var ey := float((e as Dictionary).get("y", 0.0))
		if ey < 7000.0 or ey > 10600.0:
			band_ok = false
	_check(band_ok, "b.recon_c_y_band", "entity y outside 7000-10600")
	# 120 updateReconEvents ticks at cruise → entities SURVIVE (dd>5200 must not fire)
	st["recon_ev"]["active"] = "jam_probe"
	st["recon_ev"]["t"] = 0.0
	for i in 120:
		SP.update_recon_events(st, dt)
	re = st.get("recon_ev", {})
	_check(re.get("active", null) == "jam_probe", "b.recon_active_holds", "active " + str(re.get("active")))
	_check((re.get("ents", []) as Array).size() == 2, "b.recon_survives_120_ticks",
			"ents " + str((re.get("ents", []) as Array).size()) + " != 2 (dd>5200 misfire?)")
	_check(absf(float(re.get("t", 0.0)) - 2.0) < 0.02, "b.recon_t_accumulates", "t " + str(re.get("t")))
	# discrimination: teleport one entity far → dd>5200 → deleted next tick
	# (capture refs BEFORE the update: remove_at(0) shifts the array)
	var ents2: Array = re.get("ents", [])
	var e0_ref: Dictionary = ents2[0]
	var e1_ref: Dictionary = ents2[1]
	e0_ref["x"] += 10000.0
	SP.update_recon_events(st, dt)
	re = st.get("recon_ev", {})
	_check((re.get("ents", []) as Array).size() == 1 and not bool(e0_ref.get("alive", true)),
			"b.recon_far_deleted", "far entity not deleted")
	e1_ref["x"] += 10000.0
	SP.update_recon_events(st, dt)
	re = st.get("recon_ev", {})
	_check(re.get("active", null) == null and (re.get("ents", []) as Array).is_empty()
			and float(re.get("cd", 0.0)) >= 25.0,
			"b.recon_end_event", "endReconEvent not fired: active=" + str(re.get("active"))
			+ " cd=" + str(re.get("cd")))
	# type A (faf_flyby): rng 0.2 < 0.38 → 3 peaceful friendlies, survive cruise
	var st_a := _make_state(10500.0, 0.2)
	var kind_a: Variant = SP.spawn_recon_event(st_a)
	_check(kind_a == "faf_flyby", "b.recon_type_a", "kind " + str(kind_a))
	var fr_a: Array = st_a.get("friendlies", [])
	_check(fr_a.size() == 3, "b.recon_a_count", str(fr_a.size()) + " != 3")
	var peaceful_ok := true
	for f in fr_a:
		var fd: Dictionary = f
		if not bool(fd.get("peaceful", false)) or float(fd.get("hp", 0.0)) < 1e8 \
				or String(fd.get("state", "")) != "ingress":
			peaceful_ok = false
	_check(peaceful_ok, "b.recon_a_peaceful", "flyby not marked peaceful/ingress")
	st_a["recon_ev"]["active"] = "faf_flyby"
	for i in 120:
		SP.update_recon_events(st_a, dt)
	_check((st_a.get("recon_ev", {}).get("ents", []) as Array).size() == 3,
			"b.recon_a_survives", "flyby entities deleted at cruise")
	# high-entity gate: >4 high entities → spawn_recon_event null → cd=8
	var st_g := _make_state(10500.0, 0.2)
	for i in 5:
		SP.spawn_jam(st_g, "delta", 100.0 * float(i), 6000.0, 100.0)
	var kind_g: Variant = SP.spawn_recon_event(st_g)
	_check(kind_g == null, "b.recon_high_gate", "spawned with >4 high entities")
	st_g["recon_ev"]["cd"] = 0.005
	SP.update_recon_events(st_g, dt)
	_check(absf(float(st_g.get("recon_ev", {}).get("cd", 0.0)) - 8.0) < 1e-9,
			"b.recon_fail_cd", "fail cd " + str(st_g.get("recon_ev", {}).get("cd")))
	# mode/y gates: faf mode or low player → no spawn
	var st_m := _make_state(3000.0, 0.2)
	st_m["mode"] = "faf"
	st_m["recon_ev"]["cd"] = 0.0
	SP.update_recon_events(st_m, dt)
	_check(st_m.get("recon_ev", {}).get("active", null) == null, "b.recon_faf_gate", "spawned in faf mode")

# ---------------------------------------------------------------------------
# (c) friendlies: follow band / focus / evade / idempotence / dying
# ---------------------------------------------------------------------------

func _test_friendlies() -> void:
	var dt := 1.0 / 60.0
	# follow: formation band around player over 600 steps
	var st := _make_state(3000.0, 0.5)
	var f: Variant = SP.spawn_friendly(st, 1000.0, 3000.0, 0.0)
	var band_ok := true
	var max_dist := 0.0
	for i in 600:
		SP.update_friendlies(st, dt)
		var fd: Dictionary = f
		var d := sqrt(pow(float(fd.get("x", 0.0)), 2.0) + pow(float(fd.get("y", 0.0)) - 3000.0, 2.0)
				+ pow(float(fd.get("z", 0.0)), 2.0))
		max_dist = maxf(max_dist, d)
		if d > 2500.0 or not _finite_ent(fd):
			band_ok = false
	_check(band_ok, "c.follow_band", "left 2500 band or non-finite (max " + str(max_dist) + ")")
	_check(String(f.get("state", "")) != "patrol" or max_dist < 2500.0, "c.follow_state", "state stuck")
	# focus: marks priority target (msl_target), persists through dogfight
	var st2 := _make_state(3000.0, 0.5)
	var jam1: Variant = SP.spawn_jam(st2, "delta", 2000.0, 3000.0, 0.0)
	var jam2: Variant = SP.spawn_jam(st2, "delta", 4000.0, 3000.0, 0.0)
	(jam1 as Dictionary)["mimic"] = false
	(jam2 as Dictionary)["mimic"] = false
	st2["msl_target"] = jam2
	var f2: Variant = SP.spawn_friendly(st2, 800.0, 3000.0, 0.0)
	(f2 as Dictionary)["state"] = "dogfight"
	(f2 as Dictionary)["tgt"] = jam1
	(f2 as Dictionary)["stateT"] = 0.5
	SP.set_wing_cmd(st2, "focus")
	_check(st2.get("wing_cmd", {}).get("tgt", null) == jam2, "c.focus_marks_target",
			"wing_cmd.tgt != msl_target")
	SP.update_friendlies(st2, dt)
	_check(f2.get("tgt", null) == jam2, "c.focus_overrides_tgt", "friendly tgt " + str(f2.get("tgt")))
	# idempotence: second focus call returns early (tgt unchanged)
	SP.set_wing_cmd(st2, "focus")
	_check(st2.get("wing_cmd", {}).get("tgt", null) == jam2, "c.focus_idempotent", "tgt changed on repeat")
	# free clears tgt; focus re-selects
	SP.set_wing_cmd(st2, "free")
	_check(st2.get("wing_cmd", {}).get("tgt", null) == null, "c.free_clears_tgt", "tgt not cleared")
	SP.set_wing_cmd(st2, "focus")
	_check(st2.get("wing_cmd", {}).get("tgt", null) == jam2, "c.focus_reselects", "no re-selection")
	# special/mimic fallback → nearest normal JAM
	var st3 := _make_state(3000.0, 0.5)
	var sp_jam: Variant = SP.spawn_jam(st3, "delta", 1000.0, 3000.0, 0.0)
	(sp_jam as Dictionary)["special"] = true
	(sp_jam as Dictionary)["mimic"] = false
	var n1: Variant = SP.spawn_jam(st3, "delta", 5000.0, 3000.0, 0.0)
	(n1 as Dictionary)["mimic"] = false
	var n2: Variant = SP.spawn_jam(st3, "delta", 6000.0, 3000.0, 0.0)
	(n2 as Dictionary)["mimic"] = false
	st3["msl_target"] = sp_jam
	SP.set_wing_cmd(st3, "focus")
	_check(st3.get("wing_cmd", {}).get("tgt", null) == n1, "c.focus_fallback_nearest",
			"fallback tgt " + str(st3.get("wing_cmd", {}).get("tgt")))
	# evade: disperses (state evade, tgt null, fireT suppressed ≥1.2)
	var st4 := _make_state(3000.0, 0.5)
	var f4: Variant = SP.spawn_friendly(st4, 900.0, 3000.0, 0.0)
	(f4 as Dictionary)["fireT"] = 0.1
	SP.set_wing_cmd(st4, "evade")
	SP.update_friendlies(st4, dt)
	_check(String(f4.get("state", "")) == "evade" and f4.get("tgt", null) == null
			and float(f4.get("fireT", 0.0)) >= 1.2,
			"c.evade_disperses", "state " + str(f4.get("state")) + " tgt " + str(f4.get("tgt"))
			+ " fireT " + str(f4.get("fireT")))
	# dying countdown → alive=false + obj/beam cleared (Unit B5 contract)
	var st5 := _make_state(3000.0, 0.5)
	var f5: Variant = SP.spawn_friendly(st5, 900.0, 3000.0, 0.0)
	(f5 as Dictionary)["dying"] = 0.5
	(f5 as Dictionary)["obj"] = {}
	(f5 as Dictionary)["beam"] = {}
	for i in 31:
		SP.update_friendlies(st5, dt)
	_check(not bool(f5.get("alive", true)) and f5.get("obj", null) == null
			and f5.get("beam", null) == null,
			"c.dying_clears_obj_beam", "alive " + str(f5.get("alive")) + " obj " + str(f5.get("obj")))

# ---------------------------------------------------------------------------
# (d) DK: summon → laser → kill + Unit B5 beam/obj clearing
# ---------------------------------------------------------------------------

func _test_dancing_knight() -> void:
	var dt := 1.0 / 60.0
	# summon + cap
	var st := _make_state(3000.0, 0.5)
	var dk1: Variant = SP.dk_summon(st)
	_check(dk1 != null and bool((dk1 as Dictionary).get("dk", false))
			and String((dk1 as Dictionary).get("state", "")) == "join"
			and float((dk1 as Dictionary).get("hp", 0.0)) == 40.0,
			"d.dk_summon_fields", str(dk1))
	var dk2: Variant = SP.spawn_dancing_knight(st)
	_check(dk2 != null, "d.dk_second", "second summon failed")
	var dk3: Variant = SP.spawn_dancing_knight(st)
	_check(dk3 == null, "d.dk_cap", "cap >2 not enforced")
	# second summon via dk_summon → leave mode (no third spawn)
	var res: Variant = SP.dk_summon(st)
	_check(res == dk1 and String((dk1 as Dictionary).get("mode", "")) == "leave"
			and (dk1 as Dictionary).get("leaveDir", null) != null
			and float((dk1 as Dictionary).get("leaveDist", -1.0)) == 0.0,
			"d.dk_summon_leave", "dk_summon didn't switch to leave: " + str(res))
	# laser lifecycle: DK chases a JAM in follow... use free mode; cone → lock → laser → kill
	var st2 := _make_state(3000.0, 0.5)
	st2["wing_cmd"]["mode"] = "free"
	var jam: Variant = SP.spawn_jam(st2, "delta", 0.0, 3000.0, -500.0)
	(jam as Dictionary)["mimic"] = false
	var dk: Dictionary = SP.spawn_dancing_knight(st2)
	dk["x"] = 0.0
	dk["y"] = 3000.0
	dk["z"] = 0.0
	dk["heading"] = {"x": 0.0, "y": 0.0, "z": -1.0}
	dk["q"] = Quaternion.IDENTITY        # nose (0,0,-1)*identity = (0,0,-1) → faces jam
	dk["vx"] = 0.0
	dk["vy"] = 0.0
	dk["vz"] = 0.0
	var ds: Dictionary = st2.get("dk_stats", {})
	var fired_at := -1
	var killed_at := -1
	for i in 180:
		SP.update_dancing_knight(st2, dk, dt)
		if fired_at < 0 and int(ds.get("fire", 0)) > 0:
			fired_at = i + 1
		if killed_at < 0 and (float(jam.get("hp", 1.0)) <= 0.0 or float(jam.get("dying", 0.0)) > 0.0):
			killed_at = i + 1
			break
	_check(fired_at > 0, "d.dk_laser_fires", "no laser within 3s (fire=" + str(ds.get("fire", 0)) + ")")
	_check(killed_at > 0, "d.dk_kills_jam", "jam not killed within 3s (hp " + str(jam.get("hp")) + ")")
	_check(int(ds.get("hit", 0)) >= 1, "d.dk_hit_stat", "dk_stats.hit " + str(ds.get("hit")))
	_check(dk.get("beam", null) != null and int(ds.get("newObjs", 0)) == 1,
			"d.dk_beam_reuse", "beam " + str(dk.get("beam")) + " newObjs " + str(ds.get("newObjs")))
	_check(int((st2.get("combat_stats", {}) as Dictionary).get("kills", 0)) == 1,
			"d.dk_kill_enemy_path", "combat_stats.kills " + str((st2.get("combat_stats", {}) as Dictionary).get("kills")))
	# lock timing: lockT reaches 0.3 → laser (within ~0.3-0.4s)
	_check(fired_at > 15 and fired_at < 40, "d.dk_lock_window",
			"fire at step " + str(fired_at) + " outside ~[0.25,0.67]s window")
	# Unit B5: leave-mode despawn clears beam + obj
	dk["mode"] = "leave"
	dk["leaveDir"] = {"x": 0.0, "z": 1.0}
	dk["leaveDist"] = 4999.5
	dk["stateT"] = 1.0
	SP.update_dancing_knight(st2, dk, dt)
	_check(not bool(dk.get("alive", true)) and dk.get("obj", null) == null
			and dk.get("beam", null) == null,
			"d.dk_leave_clears", "alive " + str(dk.get("alive")) + " obj " + str(dk.get("obj"))
			+ " beam " + str(dk.get("beam")))
	# follow-mode formation: DK keeps slot band behind player
	var st3 := _make_state(3000.0, 0.5)
	st3["player"]["y"] = 3000.0
	var dkf: Dictionary = SP.spawn_dancing_knight(st3)
	dkf["x"] = 0.0
	dkf["y"] = 3000.0
	dkf["z"] = 2000.0        # 2000 behind player → converge to formation
	var band_ok := true
	for i in 300:
		SP.update_dancing_knight(st3, dkf, dt)
		var pd := sqrt(pow(float(dkf.get("x", 0.0)), 2.0) + pow(float(dkf.get("y", 0.0)) - 3000.0, 2.0)
				+ pow(float(dkf.get("z", 0.0)), 2.0))
		if pd > 2500.0 or not _finite_ent(dkf):
			band_ok = false
	_check(band_ok, "d.dk_follow_converges", "DK didn't converge to formation band")

# ---------------------------------------------------------------------------
# (e) director cadence (600s seeded sim + variant-gate direct tests)
# ---------------------------------------------------------------------------

func _test_director_cadence() -> void:
	var dt := 1.0 / 60.0
	# 600s sim: low altitude (normal spawners active), player (0,3000,0)
	var st := _make_state(3000.0)          # default LCG rng (seeded deterministically)
	var first_jam_t := -1.0
	var first_faf_t := -1.0
	var prev_enemies := 0
	var prev_friendly := 0
	var jam_events := 0
	var spawn_times: Array = []
	for i in 600 * 60:
		SP.update_director(st, dt)
		var t := float(i + 1) * dt
		var en := (st.get("enemies", []) as Array).size()
		var fr := (st.get("friendlies", []) as Array).size()
		if en > prev_enemies:
			jam_events += 1
			spawn_times.append(t)
			if first_jam_t < 0:
				first_jam_t = t
		if fr > prev_friendly and first_faf_t < 0:
			first_faf_t = t
		prev_enemies = en
		prev_friendly = fr
	print("  director 600s: jam spawn events=", jam_events, " first@=", first_jam_t,
			" faf first@=", first_faf_t, " enemies=", prev_enemies, " friendlies=", prev_friendly,
			" anomalies=", (st.get("anomalies", []) as Array).size())
	_check(first_jam_t >= 0.0 and first_jam_t < 0.1, "e.first_jam_spawn",
			"first jam spawn at " + str(first_jam_t) + " (jam_spawn_cd starts 0)")
	_check(first_faf_t >= 3.9 and first_faf_t < 4.3, "e.first_faf_spawn",
			"first faf ingress at " + str(first_faf_t) + " (faf_cd starts 4.0)")
	_check(jam_events >= 2, "e.jam_events", "only " + str(jam_events) + " jam spawn events in 600s")
	# intervals between spawn events respect the cd floor (~24s, radar-off)
	var intervals_ok := true
	for i in range(1, spawn_times.size()):
		var gap: float = spawn_times[i] - spawn_times[i - 1]
		if gap < 23.9 and gap > 0.001:
			intervals_ok = false
	_check(intervals_ok, "e.spawn_intervals", "gap < 23.9s between spawn events")
	# anomaly event by t≈120-180 (eventN=3 → pick 0)
	_check((st.get("anomalies", []) as Array).size() >= 1, "e.anomaly_event",
			"no anomaly spawned in 600s (event cd " + str(SP.EVENT_CD_MIN) + "-" + str(SP.EVENT_CD_MIN + SP.EVENT_CD_SPAN) + ")")
	# all spawned entities finite
	var finite_ok := true
	for e in st.get("enemies", []):
		if not _finite_ent(e as Dictionary):
			finite_ok = false
	for f in st.get("friendlies", []):
		if not _finite_ent(f as Dictionary):
			finite_ok = false
	for a in st.get("anomalies", []):
		if not is_finite(float((a as Dictionary).get("x", 0.0))) or not is_finite(float((a as Dictionary).get("y", 0.0))):
			finite_ok = false
	_check(finite_ok, "e.spawned_finite", "non-finite spawned entity")
	# variant gates (direct): director.t=200, constant rng
	# ew: r=0.1 → type delta, elite (0.1<0.14 @t>150), variant ew (0.1<0.16 @t>60, no ew present)
	var st_ew := _make_state(3000.0, 0.1)
	st_ew["director"]["t"] = 200.0
	SP.update_director(st_ew, dt)
	var has_ew := false
	for e in st_ew.get("enemies", []):
		if bool((e as Dictionary).get("ew", false)):
			has_ew = true
	_check(has_ew, "e.ew_variant", "no ew enemy spawned (r=0.1 @t=200)")
	# swarm: r=0.17 → ew no (0.17≥0.16), swarm yes (0.17<0.18 @t>100) → 3-4 swarm
	var st_sw := _make_state(3000.0, 0.17)
	st_sw["director"]["t"] = 200.0
	SP.update_director(st_sw, dt)
	var swarm_n := 0
	for e in st_sw.get("enemies", []):
		if bool((e as Dictionary).get("swarm", false)):
			swarm_n += 1
	_check(swarm_n >= 1, "e.swarm_variant", "swarm_n " + str(swarm_n))
	# default ingress: r=0.5 → delta via spawnIngress (2-4 ships)
	var st_d := _make_state(3000.0, 0.5)
	st_d["director"]["t"] = 200.0
	SP.update_director(st_d, dt)
	_check((st_d.get("enemies", []) as Array).size() >= 2, "e.default_ingress",
			"enemies " + str((st_d.get("enemies", []) as Array).size()) + " < 2")
	# ew uniqueness: second ew spawn blocked while one alive
	var st_ew2 := _make_state(3000.0, 0.1)
	st_ew2["director"]["t"] = 200.0
	SP.update_director(st_ew2, dt)
	st_ew2["jam_spawn_cd"] = 0.0
	SP.update_director(st_ew2, dt)
	var ew_n := 0
	for e in st_ew2.get("enemies", []):
		if bool((e as Dictionary).get("ew", false)):
			ew_n += 1
	_check(ew_n == 1, "e.ew_unique", "ew_n " + str(ew_n) + " != 1 (uniqueness gate)")
	# recon branch: high player → normal spawner off, recon events on
	# (cd=100 isolates the no-jam assertion from the immediate recon spawn)
	var st_r := _make_state(6000.0, 0.5)
	st_r["jam_spawn_cd"] = 0.0
	st_r["recon_ev"]["cd"] = 100.0
	SP.update_director(st_r, dt)
	_check((st_r.get("enemies", []) as Array).is_empty(), "e.recon_branch_no_jam",
			"jam spawned in recon high branch")
	st_r["recon_ev"]["cd"] = 0.0
	SP.update_director(st_r, dt)
	_check(st_r.get("recon_ev", {}).get("active", null) != null, "e.recon_branch_events",
			"no recon event in high branch")
	# JAM long-range missile vs player (update_jam): lockT gate + hostile cap
	var st_m := _make_state(3000.0, 0.1)
	var jam_p: Variant = SP.spawn_jam(st_m, "delta", 0.0, 3000.0, 3000.0)
	(jam_p as Dictionary)["mimic"] = false
	(jam_p as Dictionary)["lockT"] = 0.001
	SP.update_jam(st_m, dt)
	_check((st_m.get("missiles", []) as Array).size() == 1, "e.jam_lr_missile",
			"missiles " + str((st_m.get("missiles", []) as Array).size()) + " != 1")
	var msl: Dictionary = (st_m.get("missiles", []) as Array)[0]
	_check(bool(msl.get("hostile", false)) and float(msl.get("turn", 0.0)) == 1.2
			and float(msl.get("spd", 0.0)) == 500.0 and float(msl.get("life", 0.0)) == 26.0
			and msl.get("target", null) == st_m.get("player", null),
			"e.jam_lr_missile_shape", str(msl))
	# cooldown: immediate second call → lockT reset rand(50,90) → no new missile
	SP.update_jam(st_m, dt)
	_check((st_m.get("missiles", []) as Array).size() == 1, "e.jam_lr_cooldown",
			"second missile within cooldown")
	# hostile cap: add a hostile missile → no further spawns
	var st_h := _make_state(3000.0, 0.1)
	var jam_h: Variant = SP.spawn_jam(st_h, "delta", 0.0, 3000.0, 3000.0)
	(jam_h as Dictionary)["mimic"] = false
	(jam_h as Dictionary)["lockT"] = 0.001
	st_h["missiles"] = [{"hostile": true, "alive": true, "target": null, "x": 0.0, "y": 0.0, "z": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "turn": 2.0, "spd": 400.0, "life": 5.0, "t": 0.0,
			"boost": 0.0, "trail": []}]
	SP.update_jam(st_h, dt)
	_check((st_h.get("missiles", []) as Array).size() == 1, "e.jam_lr_hostile_cap",
			"missile spawned despite hostile cap")

# ---------------------------------------------------------------------------
# (f) all spawned states finite + update_jam lifecycle (tutorial/dying)
# ---------------------------------------------------------------------------

func _test_finiter() -> void:
	var dt := 1.0 / 60.0
	var st := _make_state(3000.0, 0.5)
	# spawn everything
	var jam1: Variant = SP.spawn_jam(st, "delta", 500.0, 3000.0, 500.0)
	var jam2: Variant = SP.spawn_jam(st, "diamond", -800.0, 3200.0, 300.0)
	var jam3: Variant = SP.spawn_jam(st, "crystal", null, null, null)
	var jam4: Variant = SP.spawn_jam(st, "elite", 1200.0, 3500.0, -600.0)
	var jam5: Variant = SP.spawn_jam(st, "ew", -1500.0, 2800.0, 900.0)
	var jam6: Variant = SP.spawn_jam(st, "swarm", 700.0, 3100.0, -1200.0)
	SP.spawn_mimic(st, 200.0, 3000.0, -300.0)
	SP.spawn_ingress(st, true, 3)
	SP.spawn_ingress(st, false, 2)
	var dk: Dictionary = SP.spawn_dancing_knight(st)
	SP.spawn_anomaly(st)
	SP.spawn_recon_event(st)
	var all := []
	all.append_array(st.get("enemies", []))
	all.append_array(st.get("friendlies", []))
	var finite_ok := true
	for e in all:
		if not _finite_ent(e as Dictionary):
			finite_ok = false
			print("  non-finite entity: ", e)
	for a in st.get("anomalies", []):
		var ad: Dictionary = a
		if not is_finite(float(ad.get("x", 0.0))) or not is_finite(float(ad.get("y", 0.0))) \
				or not is_finite(float(ad.get("z", 0.0))):
			finite_ok = false
	_check(finite_ok, "f.all_spawns_finite", "non-finite entity after spawn sweep")
	# 300 steps of every update path → still finite
	var ent_list: Array = all.duplicate()
	for i in 300:
		SP.update_jam(st, dt)
		SP.update_friendlies(st, dt)
		SP.update_director(st, dt)
		if bool(dk.get("alive", false)):
			SP.update_dancing_knight(st, dk, dt)
		for e in st.get("recon_ev", {}).get("ents", []):
			if e != null:
				(e as Dictionary)["stateT"] = float((e as Dictionary).get("stateT", 0.0)) + dt
	var finite2 := true
	for e in ent_list:
		var ed: Dictionary = e
		if bool(ed.get("alive", false)) and not _finite_ent(ed):
			finite2 = false
			print("  non-finite after updates: ", ed)
	_check(finite2, "f.updates_finite", "non-finite entity after 300 update steps")
	# e_bullets/missiles produced by AI fire paths are finite
	for b in st.get("e_bullets", []):
		var bd: Dictionary = b
		if not (is_finite(float(bd.get("x", 0.0))) and is_finite(float(bd.get("vx", 0.0)))):
			finite2 = false
	for m in st.get("missiles", []):
		var md: Dictionary = m
		if not (is_finite(float(md.get("x", 0.0))) and is_finite(float(md.get("vx", 0.0)))):
			finite2 = false
	_check(finite2, "f.projectiles_finite", "non-finite projectile")
	# update_jam lifecycle: tutorial exit + dying countdown
	var st2 := _make_state(3000.0, 0.5)
	var tut: Dictionary = {"type": "delta", "alive": true, "tutorial": true, "t": 25.1,
			"x": 0.0, "y": 3000.0, "z": 0.0, "spd": 300.0, "r": 14.0, "dying": 0.0,
			"heading": {"x": 0.0, "y": 0.0, "z": 1.0}, "ai": "jam", "noseZ": 1,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "fireT": 1.0, "mslT": 10.0, "tgt": null,
			"state": "patrol", "stateT": 0.0, "flash": 0.0, "obj": {}, "hitR": 12.0}
	st2["enemies"] = [tut]
	SP.update_jam(st2, dt)
	_check(not bool(tut.get("alive", true)), "f.tutorial_exit", "tutorial entity not exited at t>25")
	var dyg: Dictionary = {"type": "delta", "alive": true, "t": 0.0,
			"x": 0.0, "y": 3000.0, "z": 0.0, "spd": 300.0, "r": 14.0, "dying": 0.3,
			"heading": {"x": 0.0, "y": 0.0, "z": 1.0}, "ai": "jam", "noseZ": 1,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "fireT": 1.0, "mslT": 10.0, "tgt": null,
			"state": "patrol", "stateT": 0.0, "flash": 0.0, "obj": {}, "hitR": 12.0}
	st2["enemies"] = [dyg]
	for i in 20:
		SP.update_jam(st2, dt)
	_check(not bool(dyg.get("alive", true)) and dyg.get("obj", null) == null,
			"f.dying_countdown", "dying entity not cleared")
	# non-jam ai skipped by update_jam
	var st3 := _make_state(3000.0, 0.5)
	var nonjam: Dictionary = dyg.duplicate()
	nonjam["ai"] = "faf"
	nonjam["alive"] = true
	nonjam["dying"] = 0.0
	st3["enemies"] = [nonjam]
	SP.update_jam(st3, dt)
	_check(bool(nonjam.get("alive", true)), "f.non_jam_skipped", "non-jam entity consumed by update_jam")
