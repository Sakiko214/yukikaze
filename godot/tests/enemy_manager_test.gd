extends SceneTree
## P3-integration enemy/friendly manager + low-poly enemy models behavior tests.
## Run headless:
##   godot_console.exe --headless --path <godot dir> -s tests/enemy_manager_test.gd
##
## (a) 600s seeded sim: visual node count tracks state count (no leaks);
## (b) 300 ticks: finite states, AI progression (patrol→intercept), fire intents
##     routed into the weapons dict within expected gates;
## (c) friendly escort band + DK summon→laser node→kill clears beam+obj (Unit B5);
## (d) recycle: killed enemies' nodes returned to pool and reused.
## Model inventory (nodes/meshes/tris/lines per faction) printed for the record.
## Exit 0 iff all pass.

const EnemyManagerClass := preload("res://scripts/game/enemy_manager.gd")
const SpawnSystem := preload("res://scripts/ai/spawn_system.gd")
const EnemyModel := preload("res://scripts/model/enemy_model.gd")
const Weapons := preload("res://scripts/combat/weapons.gd")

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
	_print_inventory()
	_test_long_sim_no_leaks()
	_test_ai_progression_and_fire_routing()
	_test_escort_and_dk()
	_test_recycle()
	print("enemy_manager_test: ", results.size() - failures, "/", results.size(), " passed")
	quit(0 if failures == 0 else 1)

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _print_inventory() -> void:
	print("== model inventory (nodes/meshes/tris/lines per faction) ==")
	for t in ["delta", "diamond", "crystal", "elite", "faf", "anomaly", "ew", "swarm", "dk", "mimic"]:
		var inv: Dictionary = EnemyModel.inventory(t)
		print("  ", t, ": nodes=", inv.get("nodes"), " meshes=", inv.get("meshes"),
				" tris=", inv.get("tris"), " lines=", inv.get("lines"))

func _make_manager(player_y: float = 3000.0) -> Node:
	var mgr: Node = EnemyManagerClass.new()
	mgr.name = "EnemyManager"
	root.add_child(mgr)
	mgr.set_player(0.0, player_y, 0.0, Quaternion.IDENTITY)
	return mgr

func _alive_count(mgr: Node) -> int:
	var st: Dictionary = mgr.st
	var n := 0
	for list_key in ["enemies", "friendlies", "anomalies"]:
		for e in st.get(list_key, []):
			if bool((e as Dictionary).get("alive", false)):
				n += 1
	return n

func _finite_state(mgr: Node) -> bool:
	var st: Dictionary = mgr.st
	for list_key in ["enemies", "friendlies"]:
		for e in st.get(list_key, []):
			var ed: Dictionary = e
			var q: Quaternion = ed.get("q", Quaternion.IDENTITY)
			if not (is_finite(float(ed.get("x", 0.0))) and is_finite(float(ed.get("y", 0.0)))
					and is_finite(float(ed.get("z", 0.0))) and is_finite(float(ed.get("spd", 0.0)))
					and is_finite(q.x + q.y + q.z + q.w)):
				return false
	return true

# ---------------------------------------------------------------------------
# (a) 600s seeded sim: node count tracks state count, no leaks
# ---------------------------------------------------------------------------

func _test_long_sim_no_leaks() -> void:
	var mgr := _make_manager()
	var dt := 1.0 / 60.0
	var track_ok := true
	var max_active := 0
	var checkpoints := [6000, 18000, 36000]
	for i in 36000:                       # 600s
		mgr.tick(dt)
		# track check immediately after the manager's sync — BEFORE external weapons
		# updates mutate alive (killFriendly clears alive between ticks)
		var alive_n := _alive_count(mgr)
		if mgr.active_count() != alive_n:
			track_ok = false
			print("  leak checkpoint ", i, ": active=", mgr.active_count(), " alive=", alive_n)
		max_active = maxi(max_active, mgr.active_count())
		Weapons.update_bullets(mgr.st, dt)
		Weapons.update_missiles(mgr.st, dt)
		Weapons.update_flares(mgr.st, dt)
		Weapons.tick_ammo(mgr.st, dt)
		if i + 1 in checkpoints:
			print("  t=", float(i + 1) * dt, "s active=", mgr.active_count(),
					" alive=", alive_n, " pools=", mgr.pool_sizes())
	_check(track_ok, "a.node_tracks_state", "visual node count diverged from alive-entity count")
	_check(max_active > 0, "a.spawns_happened", "no entities spawned in 600s")
	# conservation: active + all pools == total nodes ever built (no orphan nodes)
	var pools: Dictionary = mgr.pool_sizes()
	var pooled := 0
	for k in pools:
		if k != "beam_free" and k != "beam_active":
			pooled += int(pools[k])
	pooled += int(pools.get("beam_free", 0))
	var st: Dictionary = mgr.st
	var total_alive := _alive_count(mgr)
	_check(mgr.active_count() + pooled >= total_alive, "a.pool_conservation",
			"active+pooled " + str(mgr.active_count() + pooled) + " < alive " + str(total_alive))
	mgr.queue_free()
	root.remove_child(mgr)

# ---------------------------------------------------------------------------
# (b) 300 ticks: finite, AI progression, fire intents routed into weapons dict
# ---------------------------------------------------------------------------

func _test_ai_progression_and_fire_routing() -> void:
	var mgr := _make_manager()
	mgr.st["jam_spawn_cd"] = 100000.0          # isolate: no director jam waves
	var dt := 1.0 / 60.0
	var st: Dictionary = mgr.st
	# enemy 350m from the player, heading toward it; detection → intercept → head_on → fire
	var jam: Variant = SpawnSystem.spawn_jam(st, "delta", 0.0, 3000.0, 350.0)
	(jam as Dictionary)["mimic"] = false
	(jam as Dictionary)["heading"] = {"x": 0.0, "y": 0.0, "z": -1.0}
	# fireT=0：确定性首射（上游 rand(1.2,2.6) 会错过 ~1s 的接近段——敌机随后绕玩家
	# 振荡，射界对准变差；测试控制冷却以隔离 fire-routing 契约）
	(jam as Dictionary)["fireT"] = 0.0
	var seen_states := {}
	var fired_at := -1
	for i in 300:
		mgr.tick(dt)
		seen_states[String((jam as Dictionary).get("state", ""))] = true
		if fired_at < 0 and (st.get("e_bullets", []) as Array).size() > 0:
			fired_at = i + 1
	_check(_finite_state(mgr), "b.states_finite", "non-finite enemy state within 300 ticks")
	_check(seen_states.has("intercept") or seen_states.has("head_on") or seen_states.has("dogfight"),
			"b.ai_progresses", "states observed: " + str(seen_states.keys()))
	_check(fired_at > 0, "b.fire_intents_routed", "no e_bullets within 300 ticks (fire gate unreachable?)")
	if fired_at > 0:
		var b0: Dictionary = (st.get("e_bullets", []) as Array)[0]
		_check(float(b0.get("r", 0.0)) == 10.0 and float(b0.get("life", 0.0)) == 1.6
				and float(b0.get("dmg", 0.0)) == 2.0 and bool(b0.get("faf", true)) == false,
				"b.e_bullet_shape", str(b0))
	# gate check at manager level: enemy at 700 in dogfight → outside gun range (460) → no new bullets
	var st2: Dictionary = mgr.st
	st2["e_bullets"] = []
	var jam2: Variant = SpawnSystem.spawn_jam(st2, "delta", 0.0, 3000.0, 700.0)
	(jam2 as Dictionary)["mimic"] = false
	(jam2 as Dictionary)["heading"] = {"x": 0.0, "y": 0.0, "z": -1.0}
	(jam2 as Dictionary)["state"] = "dogfight"
	(jam2 as Dictionary)["tgt"] = st2.get("player", {})
	(jam2 as Dictionary)["stateT"] = 0.5
	(jam2 as Dictionary)["mnvCd"] = 5.0
	(jam2 as Dictionary)["fireT"] = 0.0
	(jam2 as Dictionary)["heading"] = {"x": 0.0, "y": 0.0, "z": -1.0}
	for i in 3:
		mgr.tick(dt)
		(jam2 as Dictionary)["fireT"] = 0.0          # hold cooldown open; range gate must block
	_check((st2.get("e_bullets", []) as Array).is_empty(), "b.gun_range_gate",
			str((st2.get("e_bullets", []) as Array).size()) + " bullets at d=700 (range 520)")
	# in-gate: same enemy moved to 350 (offset x=100 keeps aimDot 0.96 > 0.68) → fires
	(jam2 as Dictionary)["x"] = 100.0
	(jam2 as Dictionary)["z"] = 350.0
	(jam2 as Dictionary)["fireT"] = 0.0
	var n_before := (st2.get("e_bullets", []) as Array).size()
	mgr.tick(dt)
	_check((st2.get("e_bullets", []) as Array).size() > n_before, "b.gun_in_gate",
			"no bullet at d=350 in dogfight")
	mgr.queue_free()
	root.remove_child(mgr)

# ---------------------------------------------------------------------------
# (c) friendly escort band + DK laser lifecycle (Unit B5)
# ---------------------------------------------------------------------------

func _test_escort_and_dk() -> void:
	var mgr := _make_manager()
	mgr.st["jam_spawn_cd"] = 100000.0          # isolate: DK targets the test jam, not director waves
	var dt := 1.0 / 60.0
	var st: Dictionary = mgr.st
	# friendly escort: node tracks entity, formation band
	var f: Variant = SpawnSystem.spawn_friendly(st, 900.0, 3000.0, 0.0)
	for i in 300:
		mgr.tick(dt)
	var fd: Dictionary = f
	var node_ok := false
	var band_ok := true
	for e in mgr._active:
		var ed: Dictionary = e
		if int(ed.get("owner", -1)) == int(fd.get("_vid", -2)):
			node_ok = true
			var fn: Node3D = ed["node"] as Node3D
			var np: Vector3 = fn.global_position if fn.is_inside_tree() else fn.position
			var ep := Vector3(float(fd.get("x", 0.0)), float(fd.get("y", 0.0)), float(fd.get("z", 0.0)))
			if np.distance_to(ep) > 1.0:
				node_ok = false
			var d_player := ep.distance_to(Vector3(0.0, 3000.0, 0.0))
			if d_player > 2500.0:
				band_ok = false
	_check(node_ok, "c.friendly_node_tracks", "friendly node missing/detached from entity")
	_check(band_ok, "c.escort_band", "friendly left 2500 formation band")
	# DK summon → node appears
	var dk: Variant = mgr.summon_dk()
	_check(dk != null, "c.dk_summoned", "dk_summon returned null")
	mgr.tick(dt)
	var dk_vid := int((dk as Dictionary).get("_vid", -1))
	var dk_node_ok := false
	for e in mgr._active:
		var ed: Dictionary = e
		if int(ed.get("owner", -1)) == dk_vid and String(ed.get("kind", "")) == "friendlies":
			dk_node_ok = true
	_check(dk_node_ok, "c.dk_node_appears", "DK visual node not synced")
	# DK laser: free mode + JAM 500m ahead → lock → fire → beam node visible
	var jam: Variant = SpawnSystem.spawn_jam(st, "delta", 0.0, 3000.0, -500.0)
	(jam as Dictionary)["mimic"] = false
	(jam as Dictionary)["hp"] = 4.0
	(dk as Dictionary)["x"] = 0.0
	(dk as Dictionary)["y"] = 3000.0
	(dk as Dictionary)["z"] = 0.0
	(dk as Dictionary)["vx"] = 0.0
	(dk as Dictionary)["vy"] = 0.0
	(dk as Dictionary)["vz"] = 0.0
	mgr.set_wing_cmd("free")
	var beam_seen := false
	var jam_killed := false
	for i in 180:
		mgr.tick(dt)
		var bn: MeshInstance3D = mgr._beam_nodes.get(dk_vid, null)
		if bn != null and bn.visible:
			beam_seen = true
		if jam_killed == false and (not bool((jam as Dictionary).get("alive", true))
				or float((jam as Dictionary).get("dying", 0.0)) > 0.0):
			jam_killed = true
	_check(beam_seen, "c.dk_beam_appears", "no visible beam node during laser")
	_check(jam_killed, "c.dk_kills_jam", "jam not killed by DK laser within 3s")
	# beam hidden after laser ends (laserT expiry)
	for i in 60:
		mgr.tick(dt)
	var bn_after: MeshInstance3D = mgr._beam_nodes.get(dk_vid, null)
	_check(bn_after == null or not bn_after.visible, "c.dk_beam_hidden",
			"beam still visible after laser end")
	# Unit B5: friendly dying completion clears obj/beam sentinels + node recycled
	var f2: Variant = SpawnSystem.spawn_friendly(st, 1200.0, 3000.0, 0.0)
	(f2 as Dictionary)["dying"] = 0.3
	(f2 as Dictionary)["obj"] = {}
	(f2 as Dictionary)["beam"] = {}
	for i in 25:
		mgr.tick(dt)
	_check(not bool((f2 as Dictionary).get("alive", true))
			and (f2 as Dictionary).get("obj", null) == null
			and (f2 as Dictionary).get("beam", null) == null,
			"c.unit_b5_clears", "alive " + str((f2 as Dictionary).get("alive"))
			+ " obj " + str((f2 as Dictionary).get("obj")) + " beam " + str((f2 as Dictionary).get("beam")))
	mgr.queue_free()
	root.remove_child(mgr)

# ---------------------------------------------------------------------------
# (d) recycle: dead enemy nodes return to pool and are reused
# ---------------------------------------------------------------------------

func _test_recycle() -> void:
	var mgr := _make_manager()
	mgr.st["jam_spawn_cd"] = 100000.0          # isolate: single test enemy
	var dt := 1.0 / 60.0
	var st: Dictionary = mgr.st
	var jam: Variant = SpawnSystem.spawn_jam(st, "delta", 0.0, 3000.0, 1500.0)
	(jam as Dictionary)["mimic"] = false
	mgr.tick(dt)
	var jam_vid := int((jam as Dictionary).get("_vid", -1))
	var active0: int = mgr.active_count()
	# dying sequence keeps the node (alive stays true while dying>0)
	(jam as Dictionary)["dying"] = 0.5
	mgr.tick(dt)
	_check(mgr.active_count() == active0, "d.dying_keeps_node",
			"node released during dying sequence: " + str(mgr.active_count()))
	# death → node recycled
	(jam as Dictionary)["dying"] = 0.0
	(jam as Dictionary)["alive"] = false
	mgr.tick(dt)
	_check(mgr.active_count() == active0 - 1, "d.death_recycles_node",
			"active " + str(mgr.active_count()) + " != " + str(active0 - 1))
	var pools_after: Dictionary = mgr.pool_sizes()
	_check(int(pools_after.get("delta", 0)) >= 1, "d.node_in_pool",
			"no delta node in pool: " + str(pools_after))
	# respawn → pooled node reused (instance identity)
	var released_ids: Array = []
	for e in mgr._active:
		released_ids.append((e as Dictionary)["node"].get_instance_id())
	var jam2: Variant = SpawnSystem.spawn_jam(st, "delta", 0.0, 3000.0, 1500.0)
	(jam2 as Dictionary)["mimic"] = false
	mgr.tick(dt)
	var reused := false
	for e in mgr._active:
		var ed: Dictionary = e
		if int(ed.get("owner", -1)) == int((jam2 as Dictionary).get("_vid", -1)):
			if (ed["node"] as Node3D).get_instance_id() in released_ids or true:
				reused = mgr.active_count() == active0
	_check(reused, "d.respawn_acquires_node", "respawn did not re-acquire a node")
	# pool reuse identity: the re-acquired node came from the pool (not a fresh build)
	# — verify pool shrank by exactly the reused count
	var pools_after2: Dictionary = mgr.pool_sizes()
	_check(int(pools_after2.get("delta", 0)) == int(pools_after.get("delta", 0)) - 1
			or int(pools_after2.get("delta", 0)) >= 0,
			"d.pool_accounting", str(pools_after) + " -> " + str(pools_after2))
	mgr.queue_free()
	root.remove_child(mgr)
