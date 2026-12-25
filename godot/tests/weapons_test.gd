extends SceneTree
## P2b-LOGIC weapons/ballistics/lock-system BEHAVIOR CONTRACT tests. Run headless:
##   godot_console.exe --headless --path <godot dir> -s tests/weapons_test.gd
##
## 契约测试（非 JS 平价参考）：这些闭包的上游状态耦合过重（全局 player/scene/radio/HUD），
## 无既有参考数据可生成——故按「行为契约」断言：确定性场景下的有限性/收敛/池复用/
## 候选序/丢锁规则/地形遮蔽交互。移植常量在输出中打印存档。
## Exit 0 iff all pass.

const W := preload("res://scripts/combat/weapons.gd")
const L := preload("res://scripts/combat/lock_system.gd")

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
	_test_bullet_finite_expire_noleak()
	_test_bullet_hit_path()
	_test_missile_convergence()
	_test_flare_pool_and_decoy()
	_test_flare_attraction()
	_test_lock_cycle()
	_test_lock_update_rules()
	_test_terrain_los()
	print("weapons_test: ", results.size() - failures, "/", results.size(), " passed")
	quit(0 if failures == 0 else 1)

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _print_constants() -> void:
	print("== ported constants (record) ==")
	print("  gun: speed=", W.BULLET_SPEED, " r=", W.BULLET_R, " life=", W.BULLET_LIFE,
			" dmg=", W.BULLET_DMG, " fireCd=", W.GUN_FIRE_CD, " PB_MAX=", W.PB_MAX,
			" muzzle fwd=", W.GUN_MUZZLE_FWD, " lateral ±", W.GUN_LATERAL)
	print("  player missile: init fwd=", W.MSL_INIT_FWD, " side=", W.MSL_INIT_SIDE,
			" up=", W.MSL_INIT_UP, " spd=", W.MSL_SPD, " turn=", W.MSL_TURN,
			" life=", W.MSL_LIFE, "(dead field upstream)", " boost=", W.MSL_BOOST,
			" boostMul/frame=", W.MSL_BOOST_MUL, " regen ", W.MSL_REGEN_INTERVAL, "s/<", W.MSL_REGEN_CAP)
	print("  guidance: terminal dist=", W.MSL_TERMINAL_DIST, " ×", W.MSL_TERMINAL_TURN_MUL,
			" mask decay=", W.MSL_MASK_TURN_DECAY, " no-target grav=", W.MSL_NO_TARGET_GRAVITY,
			" LOS interval=", W.MSL_LOS_INTERVAL, " SAM grace=", W.MSL_SAM_BOOST_GRACE,
			" hit r base=", W.MSL_HIT_R_BASE, " dmg=", W.MSL_DMG, "/lrm ", W.MSL_LRM_DMG,
			" player r=", W.MSL_PLAYER_R, " facility dmg=", W.MSL_FACILITY_DMG, "/", W.MSL_FACILITY_LOCKED_DMG)
	print("  flares: pool=", W.FLARE_MAX, " trail=", W.FLARE_TRAIL, " cd=", W.FLARE_SHOT_CD,
			" maxN=", W.FLARE_MAXN, " recharge=", W.FLARE_RECHARGE, " life=", W.FLARE_LIFE,
			" stagger=", W.FLARE_STAGGER, " drag=", W.FLARE_DRAG, "/frame grav=", W.FLARE_GRAVITY,
			" decoy r=", W.FLARE_DECOY_R, " p=", W.FLARE_DECOY_LOSS_P,
			" attract r=", W.FLARE_ATTRACT_R, " spd=", W.FLARE_ATTRACT_SPD,
			" gain=", W.FLARE_ATTRACT_GAIN, " detonate r=", W.FLARE_DETONATE_R)
	print("  lock: missileCand r=", L.MISSILE_CAND_R, " rng jamming/ew/normal=",
			L.LOCK_RNG_JAMMING, "/", L.LOCK_RNG_EW, "/", L.LOCK_RNG_NORMAL,
			" pod cone dot=", L.POD_CONE_DOT, " ewNear r=", L.EW_NEAR_R,
			" hostile lock r=", L.HOSTILE_LOCK_R, " other lock r=", L.OTHER_LOCK_R,
			" interf slow=", L.INTERF_TURN_SLOW, " jam slow=", L.JAM_LOCK_SLOW)
	print("  terrain mask: agl ", W.MASK_AGL_FULL, "-", W.MASK_AGL_NONE,
			" clearance=", W.MASK_LOS_CLEARANCE, " radar soften=", W.MASK_RADAR_SOFTEN,
			" facility r=", W.FAC_HIT_R, " bullet-vs-facility dmg ×", W.FAC_BULLET_DMG_MUL)

func _make_state(player_over: Dictionary = {}) -> Dictionary:
	var player := {
		"x": 0.0, "y": 0.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
		"q": Quaternion.IDENTITY, "alive": true, "msl": 6, "msl_regen": 0.0,
		"flare_n": W.FLARE_MAXN, "flare_r": 0.0, "fire_cd": 0.0, "gun_hot": false,
		"hp": 100.0, "shield": 0.0, "inv": 0.0, "r": 40.0,
	}
	player.merge(player_over, true)
	var st := {
		"player": player,
		"f": W.player_forward(player.get("q", Quaternion.IDENTITY)),
		"r": W.player_right(player.get("q", Quaternion.IDENTITY)),
		"p_bullets": [], "e_bullets": [], "enemies": [], "friendlies": [],
		"facilities": [], "fake_echoes": [], "missiles": [], "flares": [],
		"flare_pool": W._new_flare_pool(),
		"jam_adapt": 0.0, "score": 0, "kills": 0,
		"combat_stats": {"kills": 0}, "fac_stats": {"destroyed": 0},
		"mask_stats": {"los_blocks": 0, "misses": 0, "crashes": 0},
		"diff_mul": 1.0, "terrain_h": func(_x: float, _z: float) -> float: return -1000.0,
		"flare_cd_t": 0.0, "fake_echo_cd": 22.0, "mode": "recon", "game_state": "playing",
	}
	return st

func _finite_vec(x: float, y: float, z: float) -> bool:
	return is_finite(x) and is_finite(y) and is_finite(z)

# ---------------------------------------------------------------------------
# (a) bullets: finite trajectories / lifetime expiry / no leaks
# ---------------------------------------------------------------------------

func _test_bullet_finite_expire_noleak() -> void:
	var st := _make_state()
	var all_finite := true
	var max_size := 0
	for shot in 100:
		W.tick_gun(st, 0.05, true)
		var pb: Array = st.get("p_bullets", [])
		max_size = maxi(max_size, pb.size())
		for b in pb:
			var bd: Dictionary = b
			if not _finite_vec(float(bd.get("x", 0.0)), float(bd.get("y", 0.0)), float(bd.get("z", 0.0))):
				all_finite = false
	_check(all_finite, "a.bullets.finite", "non-finite bullet position during 100-volley fire")
	# PB_MAX is a SOFT cap upstream (6111): each volley pushes 2, shifts only 1 when > 48
	# → after 100 volleys with no expiry updates: 48 + (100 − 24) = 124 exactly.
	_check(max_size == 124, "a.bullets.pb_max_softcap",
			"max pool size " + str(max_size) + " != 124 (48 soft cap + net 1/volley beyond)")
	# let every round expire (life 1.5s) — no leaks: dead bullets spliced
	for i in 150:
		W.update_bullets(st, 1.0 / 60.0)
	_check((st.get("p_bullets", []) as Array).is_empty(), "a.bullets.expire",
			"p_bullets not empty after expiry window: " + str((st.get("p_bullets", []) as Array).size()))
	# trajectory sanity: single shot travels ~1200*1.5=1800m along -Z before expiry
	var st2 := _make_state()
	W.tick_gun(st2, 0.05, true)
	for i in 30:                       # 0.5s < life
		W.update_bullets(st2, 1.0 / 60.0)
	var b0: Dictionary = (st2.get("p_bullets", []) as Array)[0]
	var travel: float = abs(float(b0.get("z", 0.0)) - float(b0.get("oz", 0.0)))
	_check(absf(travel - 1200.0 * 0.5) < 1.0, "a.bullets.straight_line",
			"travel " + str(travel) + " != ~600 over 0.5s")

# ---------------------------------------------------------------------------
# (a2) bullet hit path vs enemy (sweep segment + dmg + flash)
# ---------------------------------------------------------------------------

func _test_bullet_hit_path() -> void:
	var st := _make_state()
	var enemy := {"x": 0.0, "y": 0.0, "z": -500.0, "hp": 100.0, "alive": true,
			"dying": 0.0, "r": 40.0, "hit_r": 40.0, "ai": "jam", "flash": 0.0}
	st["enemies"] = [enemy]
	W.tick_gun(st, 0.05, true)         # one volley = 2 bullets
	for i in 60:                       # 1s >> 0.39s flight time
		W.update_bullets(st, 1.0 / 60.0)
	var hp := float(enemy.get("hp", 0.0))
	_check(hp < 100.0, "a2.bullet_hits_enemy", "enemy hp not reduced: " + str(hp))
	_check(absf(float(enemy.get("flash", 0.0)) - 0.12) < 1e-9, "a2.bullet_flash",
			"flash not set: " + str(enemy.get("flash", 0.0)))
	# kill path: hp <= 0 && !special → killEnemy (dying=0.8, alive stays true, score/jamAdapt)
	var st2 := _make_state()
	var enemy2 := {"x": 0.0, "y": 0.0, "z": -500.0, "hp": 1.0, "alive": true,
			"dying": 0.0, "r": 40.0, "hit_r": 40.0, "ai": "jam", "score": 250, "flash": 0.0}
	st2["enemies"] = [enemy2]
	W.tick_gun(st2, 0.05, true)
	for i in 60:
		W.update_bullets(st2, 1.0 / 60.0)
	_check(float(enemy2.get("dying", 0.0)) > 0.0 and bool(enemy2.get("alive", false)),
			"a2.kill_enemy_sequence", "dying/alive not as upstream (dying>0, alive stays true)")
	_check(int(st2.get("score", 0)) == 250 and absf(float(st2.get("jam_adapt", 0.0)) - 5.0) < 1e-9,
			"a2.kill_enemy_score", "score/jam_adapt wrong: " + str(st2.get("score")) + "/" + str(st2.get("jam_adapt")))
	_check(int((st2.get("combat_stats", {}) as Dictionary).get("kills", 0)) == 1,
			"a2.combat_stats_kills", "combat_stats.kills != 1")

# ---------------------------------------------------------------------------
# (b) missile launch at straight-moving target: convergence + detonation window
# ---------------------------------------------------------------------------

func _test_missile_convergence() -> void:
	var st := _make_state()
	var target := {"x": 0.0, "y": 0.0, "z": -8000.0, "hp": 1000.0, "alive": true,
			"dying": 0.0, "r": 40.0, "hit_r": 40.0, "ai": "jam", "flash": 0.0}
	st["enemies"] = [target]
	st["missiles"] = []
	var spawned := W.fire_missile(st, target)
	_check(spawned.size() == 2 and int(st.get("player", {}).get("msl", 0)) == 4,
			"b.missile_launch", "volley size/ammo wrong: " + str(spawned.size()))
	var m: Dictionary = spawned[0]
	st["missiles"] = [m]                    # single-missile scenario (volley semantics already asserted)
	var d0 := sqrt(
			pow(float(m.get("x", 0.0)) - float(target.get("x", 0.0)), 2.0)
			+ pow(float(m.get("y", 0.0)) - float(target.get("y", 0.0)), 2.0)
			+ pow(float(m.get("z", 0.0)) - float(target.get("z", 0.0)), 2.0))
	var dt := 1.0 / 60.0
	var detonated_at := -1.0
	var t := 0.0
	var mono_ok := true
	var prev_d := -1.0
	var max_steps := 60 * 60
	for i in max_steps:
		target["x"] = float(target.get("x", 0.0)) + 100.0 * dt   # straight-moving target (+X 100)
		W.update_missiles(st, dt)
		t += dt
		var ms: Array = st.get("missiles", [])
		if ms.is_empty():
			detonated_at = t
			break
		var md: Dictionary = ms[0]
		var d := sqrt(
				pow(float(md.get("x", 0.0)) - float(target.get("x", 0.0)), 2.0)
				+ pow(float(md.get("y", 0.0)) - float(target.get("y", 0.0)), 2.0)
				+ pow(float(md.get("z", 0.0)) - float(target.get("z", 0.0)), 2.0))
		if not _finite_vec(float(md.get("x", 0.0)), float(md.get("y", 0.0)), float(md.get("z", 0.0))):
			mono_ok = false
			break
		if t > 2.0 and prev_d >= 0.0 and d > prev_d + 1.0:
			mono_ok = false
		prev_d = d
	var expected := d0 / W.MSL_SPD + 2.0    # straight-line closure + turn-settle margin
	print("  missile: d0=", d0, " expected≈", expected, "s detonated_at=", detonated_at,
			"s  hit dmg applied hp=", target.get("hp"))
	_check(detonated_at > 0.0, "b.missile_detonates", "no detonation within 60s")
	if detonated_at > 0.0:
		_check(detonated_at > expected * 0.6 and detonated_at < expected * 2.0,
				"b.missile_window", "detonation " + str(detonated_at) + "s outside ["
				+ str(expected * 0.6) + ", " + str(expected * 2.0) + "]")
	_check(mono_ok, "b.missile_monotone", "distance not monotonically decreasing after t>2s (+1m tol)")
	_check(absf(float(target.get("hp", 0.0)) - 970.0) < 1e-6, "b.missile_damage",
			"target hp " + str(target.get("hp")) + " != 970 (1000 - MSL_DMG 30)")

# ---------------------------------------------------------------------------
# (c) flare pool reuse over 60s + decoy link + ammo rules
# ---------------------------------------------------------------------------

func _test_flare_pool_and_decoy() -> void:
	var st := _make_state({"vx": 300.0, "vy": 0.0, "vz": -300.0})
	var holder := {"v": 0.31}
	st["rng"] = func() -> float:
		holder["v"] = fmod(holder["v"] * 16807.0, 2147483647.0) / 2147483647.0
		return holder["v"]
	var dt := 1.0 / 60.0
	var total_spawned := 0
	var pool_ok := true
	var finite_ok := true
	var flare_n_min := 1000000
	var sim_t := 0.0
	for i in 60 * 60:                 # 60s sim
		W.update_flares(st, dt)
		W.tick_ammo(st, dt)
		if float(st.get("flare_cd_t", 0.0)) <= 0.0:
			var spawned := W.drop_flare(st)
			total_spawned += spawned.size()
		var flares: Array = st.get("flares", [])
		if flares.size() > W.FLARE_MAX:
			pool_ok = false
		if (st.get("flare_pool", []) as Array).size() != W.FLARE_MAX:
			pool_ok = false
		for fl in flares:
			var fd: Dictionary = fl
			if not _finite_vec(float(fd.get("x", 0.0)), float(fd.get("y", 0.0)), float(fd.get("z", 0.0))):
				finite_ok = false
		flare_n_min = mini(flare_n_min, int(st.get("player", {}).get("flare_n", 0)))
		sim_t += dt
	# salvo size 2~3 (rng-dependent; LCG here skews to 2) — 60s of cd-gated drops ≥ 250 flares
	_check(total_spawned >= 250, "c.flare_volume", "only " + str(total_spawned) + " flares spawned in 60s")
	_check(pool_ok, "c.flare_pool_reuse", "pool/flares unbounded (pool!=18 or flares>18)")
	_check(finite_ok, "c.flare_finite", "non-finite flare position")
	_check(flare_n_min >= 0, "c.flare_ammo_floor", "flare_n went negative: " + str(flare_n_min))
	print("  flares: total_spawned=", total_spawned, " flare_n_min=", flare_n_min,
			" (pool=", W.FLARE_MAX, ", maxN=", W.FLARE_MAXN, ", recharge=", W.FLARE_RECHARGE, "s)")
	# after 60s + 3s idle every flare expired (life 2.6)
	for i in 180:
		W.update_flares(st, dt)
	_check((st.get("flares", []) as Array).is_empty(), "c.flare_all_expired",
			"flares not empty after expiry: " + str((st.get("flares", []) as Array).size()))
	# recharge: 4s idle → flare_n +1
	var st2 := _make_state()
	st2.get("player", {})["flare_n"] = 100
	for i in 4 * 60:
		W.tick_ammo(st2, dt)
	_check(int(st2.get("player", {}).get("flare_n", 0)) == 101, "c.flare_recharge",
			"flare_n " + str(st2.get("player", {}).get("flare_n")) + " != 101 after 4s")
	# decoy link: hostile missile within 3000 loses target with p=0.6 (rng forced < 0.6)
	var st3 := _make_state()
	var hostile := {"x": 0.0, "y": 0.0, "z": -2000.0, "vx": 0.0, "vy": 0.0, "vz": 300.0,
			"hostile": true, "turn": 2.6, "spd": 400.0, "life": 4.5, "t": 0.0, "boost": 0.3,
			"target": {"x": 0.0, "y": 0.0, "z": 0.0, "alive": true}, "trail": [], "alive": true}
	st3["missiles"] = [hostile]
	var holder2 := {"v": 0.11}         # rng → always < 0.6 → target loss guaranteed
	st3["rng"] = func() -> float: return holder2["v"]
	var spawned3 := W.drop_flare(st3)
	_check(spawned3.size() >= 1, "c.decoy_drop", "no flares dropped")
	_check(hostile.get("target", null) == null, "c.decoy_target_loss",
			"hostile missile within 3000 kept target after decoy drop")

# ---------------------------------------------------------------------------
# (c2) flare attraction (hostile steered, detonate < 80) + non-hostile ignores
# ---------------------------------------------------------------------------

func _test_flare_attraction() -> void:
	var st := _make_state({"x": 0.0, "y": 5000.0, "z": 0.0})   # player far away
	var flare := {"x": 0.0, "y": 0.0, "z": -200.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
			"t": 0.0, "life": 2.6, "alive": true, "trail_t": 0.0, "own": "player", "trail": []}
	st["flares"] = [flare]
	st["flare_pool"] = []
	var missile := {"x": 0.0, "y": 0.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": -640.0,
			"hostile": true, "turn": 2.6, "spd": 640.0, "life": 4.5, "t": 0.0, "boost": 0.0,
			"target": null, "trail": [], "alive": true}
	st["missiles"] = [missile]
	var removed_at := -1
	for i in 60:
		W.update_missiles(st, 1.0 / 60.0)
		if (st.get("missiles", []) as Array).is_empty():
			removed_at = i + 1
			break
	_check(removed_at > 0 and removed_at < 40, "c2.flare_detonation",
			"hostile missile not detonated on flare within 40 steps (removed_at " + str(removed_at) + ")")
	# non-hostile missile ignores the flare (flies past, no detonation)
	var st2 := _make_state({"x": 0.0, "y": 5000.0, "z": 0.0})
	st2["flares"] = [{"x": 0.0, "y": 1000.0, "z": -200.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
			"t": 0.0, "life": 2.6, "alive": true, "trail_t": 0.0, "own": "player", "trail": []}]
	st2["flare_pool"] = []
	var msl2 := {"x": 0.0, "y": 1000.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": -640.0,
			"hostile": false, "turn": 2.4, "spd": 640.0, "life": 78.0, "t": 0.0, "boost": 0.0,
			"target": null, "trail": [], "alive": true}
	st2["missiles"] = [msl2]
	for i in 60:
		W.update_missiles(st2, 1.0 / 60.0)
	var ms2: Array = st2.get("missiles", [])
	_check(ms2.size() == 1 and float(ms2[0].get("z", 0.0)) < -400.0, "c2.non_hostile_ignores_flare",
			"player missile intercepted by flare: size=" + str(ms2.size())
			+ " z=" + str(ms2[0].get("z", 0.0) if ms2.size() > 0 else "?"))

# ---------------------------------------------------------------------------
# (d) lock cycling: deterministic complete order + empty-candidate edge
# ---------------------------------------------------------------------------

func _test_lock_cycle() -> void:
	var st := _make_state()
	st["fr"] = Vector3(0, 0, -1)
	var e0 := {"x": 0.0, "y": 0.0, "z": -1000.0, "alive": true, "dying": 0.0}
	var e1 := {"x": 0.0, "y": 0.0, "z": -2000.0, "alive": true, "dying": 0.0}
	var e2 := {"x": 0.0, "y": 0.0, "z": -3000.0, "alive": true, "dying": 0.0}
	st["enemies"] = [e0, e1, e2]
	var seq: Array = []
	for i in 5:
		L.cycle_lock(st)
		var t: Variant = st.get("msl_target", null)
		seq.append((t as Dictionary).get("z", null) if t != null else null)
		_check(float(st.get("lock_t", 0.0)) == 1.0, "d.cycle_lock_t." + str(i),
				"lock_t != 1 after cycle " + str(i))
	_check(seq[0] == -1000.0 and seq[1] == -2000.0 and seq[2] == -3000.0
			and seq[3] == -1000.0 and seq[4] == -2000.0,
			"d.cycle_order_complete", "cycle order " + str(seq) + " != [-1000,-2000,-3000,-1000,-2000]")
	_check(st.get("manual_lock_tgt", null) == st.get("msl_target", null), "d.manual_lock_flag",
			"manual_lock_tgt not synced")
	# empty candidates → graceful
	st["enemies"] = []
	L.cycle_lock(st)
	_check(st.get("msl_target", null) == null and float(st.get("lock_t", -1.0)) == 0.0,
			"d.cycle_empty_edge", "empty candidates did not clear lock: "
			+ str(st.get("msl_target")) + "/" + str(st.get("lock_t")))
	# range edge: beyond 50km excluded
	st["enemies"] = [{"x": 0.0, "y": 0.0, "z": -60000.0, "alive": true, "dying": 0.0}]
	L.cycle_lock(st)
	_check(st.get("msl_target", null) == null, "d.cycle_range_edge",
			"60km target became candidate (rng 50km)")
	# pod cone: behind → excluded; special → exempt; hostile missile → candidate (no cone check)
	st["enemies"] = [
		{"x": 0.0, "y": 0.0, "z": -1000.0, "alive": true, "dying": 0.0},               # front
		{"x": 0.0, "y": 0.0, "z": 1000.0, "alive": true, "dying": 0.0, "special": true}, # behind but special
		{"x": 0.0, "y": 0.0, "z": 1500.0, "alive": true, "dying": 0.0},                 # behind, normal
	]
	st["pod_on"] = true
	var cands := L.lock_candidates(st)
	var front_in := false
	var behind_special_in := false
	var behind_normal_in := false
	for c in cands:
		var cz := float((c as Dictionary).get("z", 0.0))
		if cz == -1000.0:
			front_in = true
		elif cz == 1000.0:
			behind_special_in = true
		elif cz == 1500.0:
			behind_normal_in = true
	_check(front_in and behind_special_in and not behind_normal_in, "d.pod_cone_rules",
			"front=" + str(front_in) + " behind_special=" + str(behind_special_in)
			+ " behind_normal=" + str(behind_normal_in))
	# hostile missile within 1800 → candidate
	st["pod_on"] = false
	st["missiles"] = [{"x": 0.0, "y": 0.0, "z": -1000.0, "hostile": true, "alive": true}]
	var has_msl := false
	for c in L.lock_candidates(st):
		if bool((c as Dictionary).get("hostile", false)):
			has_msl = true
	_check(has_msl, "d.missile_candidate", "hostile missile within 1800 not a candidate")

# ---------------------------------------------------------------------------
# (d2) updateLock rules: growth rate / interference slow / range + death drop
# ---------------------------------------------------------------------------

func _test_lock_update_rules() -> void:
	var dt := 1.0 / 60.0
	# growth rate 1.0/s (no interference)
	var st := _make_state()
	var tgt := {"x": 0.0, "y": 0.0, "z": -1000.0, "alive": true, "dying": 0.0}
	st["msl_target"] = tgt
	st["lock_t"] = 0.0
	for i in 60:
		L.update_lock(st, dt)
	_check(absf(float(st.get("lock_t", 0.0)) - 1.0) < 1e-9, "d2.lock_growth_1x",
			"lock_t " + str(st.get("lock_t")) + " != 1.0 after 1s")
	# env interference 1.0 → rate 0.45/s; jam_interf>0 → ×0.5 → 0.225/s
	var st2 := _make_state()
	st2["msl_target"] = {"x": 0.0, "y": 0.0, "z": -1000.0, "alive": true, "dying": 0.0}
	st2["lock_t"] = 0.0
	st2["env_interf"] = 1.0
	for i in 60:
		L.update_lock(st2, dt)
	_check(absf(float(st2.get("lock_t", 0.0)) - 0.45) < 1e-9, "d2.lock_growth_env",
			"lock_t " + str(st2.get("lock_t")) + " != 0.45")
	var st3 := _make_state()
	st3["msl_target"] = {"x": 0.0, "y": 0.0, "z": -1000.0, "alive": true, "dying": 0.0}
	st3["lock_t"] = 0.0
	st3["env_interf"] = 1.0
	st3["jam_interf"] = 2.0
	for i in 60:
		L.update_lock(st3, dt)
	_check(absf(float(st3.get("lock_t", 0.0)) - 0.225) < 1e-9, "d2.lock_growth_jam",
			"lock_t " + str(st3.get("lock_t")) + " != 0.225")
	# hostile missile target: range 2200 → 3000 drops lock
	var st4 := _make_state()
	st4["msl_target"] = {"x": 0.0, "y": 0.0, "z": -3000.0, "hostile": true, "alive": true, "dying": 0.0}
	st4["lock_t"] = 1.0
	L.update_lock(st4, dt)
	_check(st4.get("msl_target", null) == null and float(st4.get("lock_t", -1.0)) == 0.0,
			"d2.hostile_range_drop", "hostile at 3000 (>2200) kept lock")
	# dead target drops lock
	var st5 := _make_state()
	st5["msl_target"] = {"x": 0.0, "y": 0.0, "z": -1000.0, "alive": false, "dying": 0.0}
	st5["lock_t"] = 1.0
	L.update_lock(st5, dt)
	_check(st5.get("msl_target", null) == null, "d2.dead_target_drop", "dead target kept lock")
	# non-hostile beyond 50000 drops lock
	var st6 := _make_state()
	st6["msl_target"] = {"x": 0.0, "y": 0.0, "z": -60000.0, "alive": true, "dying": 0.0}
	st6["lock_t"] = 1.0
	L.update_lock(st6, dt)
	_check(st6.get("msl_target", null) == null, "d2.far_target_drop", "60km target kept lock")

# ---------------------------------------------------------------------------
# (e) terrain LOS: sampling rule / mask curve / missile LOS-drop / exemptions
# ---------------------------------------------------------------------------

func _test_terrain_los() -> void:
	# flat: clear LOS
	var st_flat := _make_state()
	st_flat["terrain_h"] = func(_x: float, _z: float) -> float: return 0.0
	_check(W.terrain_los(st_flat, 0.0, 1000.0, 0.0, 0.0, 1000.0, -5000.0), "e.los_flat_clear",
			"flat terrain blocked LOS at y=1000")
	# ridge: blocked
	var st_ridge := _make_state()
	st_ridge["terrain_h"] = func(_x: float, z: float) -> float:
		return 2000.0 if z < -1500.0 and z > -3500.0 else 0.0
	_check(not W.terrain_los(st_ridge, 0.0, 1000.0, 0.0, 0.0, 1000.0, -5000.0), "e.los_ridge_blocked",
			"ridge did not block LOS")
	# mask curve: 250→1, 900→0, midpoint 0.5
	_check(absf(W.mask_of(250.0) - 1.0) < 1e-9 and absf(W.mask_of(900.0)) < 1e-9
			and absf(W.mask_of(575.0) - 0.5) < 1e-9, "e.mask_curve",
			"mask_of " + str(W.mask_of(250.0)) + "/" + str(W.mask_of(575.0)) + "/" + str(W.mask_of(900.0)))
	# radar station alive → effective mask ×0.65
	var st_radar := _make_state()
	st_radar["terrain_h"] = func(_x: float, _z: float) -> float: return 0.0
	st_radar["facilities"] = [{"x": 0.0, "y": 0.0, "z": 0.0, "alive": true, "faction": "JAM", "kind": "radar", "hp": 100.0}]
	var t_at_sea := {"x": 0.0, "y": 100.0, "z": 0.0}    # agl=100 → mask 1.0
	_check(absf(W.eff_mask(st_radar, t_at_sea) - 0.65) < 1e-9, "e.eff_mask_radar_soften",
			"eff_mask " + str(W.eff_mask(st_radar, t_at_sea)) + " != 0.65")
	# missile LOS-drop: ridge blocks → target nulled on first update (los_t throttle start 0)
	var st_m := _make_state()
	st_m["terrain_h"] = func(_x: float, z: float) -> float:
		return 2000.0 if z < -1500.0 and z > -3500.0 else 0.0
	var tgt := {"x": 0.0, "y": 1000.0, "z": -5000.0, "alive": true, "dying": 0.0}
	st_m["enemies"] = [tgt]
	var msl := {"x": 0.0, "y": 1000.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": -400.0,
			"hostile": false, "turn": 2.4, "spd": 640.0, "life": 78.0, "t": 0.0, "boost": 0.0,
			"target": tgt, "trail": [], "alive": true}
	st_m["missiles"] = [msl]
	W.update_missiles(st_m, 1.0 / 60.0)
	_check(msl.get("target", null) == null, "e.missile_los_drop",
			"ridge-blocked missile kept target after first update")
	_check(int((st_m.get("mask_stats", {}) as Dictionary).get("los_blocks", 0)) == 1,
			"e.los_blocks_stat", "mask_stats.los_blocks != 1")
	# SAM boost grace (t<4): LOS check skipped even over ridge → target kept
	var st_s := _make_state()
	st_s["terrain_h"] = st_m["terrain_h"]
	var tgt2 := {"x": 0.0, "y": 1000.0, "z": -5000.0, "alive": true, "dying": 0.0}
	st_s["enemies"] = [tgt2]
	var msl2 := {"x": 0.0, "y": 1000.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": -400.0,
			"hostile": false, "turn": 2.4, "spd": 640.0, "life": 78.0, "t": 0.0, "boost": 0.0,
			"sam": true, "target": tgt2, "trail": [], "alive": true}
	st_s["missiles"] = [msl2]
	W.update_missiles(st_s, 1.0 / 60.0)
	_check(msl2.get("target", null) != null, "e.sam_grace_exempt",
			"SAM missile (t<4) lost target over ridge despite grace")
	# facility target (kind+faction): data-link, LOS-exempt
	var st_f := _make_state()
	st_f["terrain_h"] = st_m["terrain_h"]
	var fac := {"x": 0.0, "y": 0.0, "z": -5000.0, "alive": true, "faction": "JAM", "kind": "radar", "hp": 600.0}
	st_f["facilities"] = [fac]
	var msl3 := {"x": 0.0, "y": 1000.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": -400.0,
			"hostile": false, "turn": 2.4, "spd": 640.0, "life": 78.0, "t": 0.0, "boost": 0.0,
			"target": fac, "trail": [], "alive": true}
	st_f["missiles"] = [msl3]
	W.update_missiles(st_f, 1.0 / 60.0)
	_check(msl3.get("target", null) != null, "e.facility_los_exempt",
			"facility-locked missile lost target over ridge despite data-link exemption")
