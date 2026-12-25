# boundary_probe_test.gd — boundary probes closing the mutation-check coverage gaps
# (see Temp/yukikaze-godot-ref/suite_effectiveness.md, clusters 1-3). Each probe
# PASSES on unmutated code and FAILS under the corresponding mutation:
#   cluster 1 weapons : MSL_TURN 2.4->2.3 (guidance integration), MSL_HIT_R_BASE 30->20 (hit boundary)
#   cluster 2 enemy_ai: PATROL_FOE_R2 3200^2->3100^2 (gate ring), DOGFIGHT_LEAD_MUL 0.9->1.0 (lead point)
#   cluster 3 flight  : MAX_PITCH_RATE/MAX_ROLL_RATE const pins (dead in tick path; live rates are
#                       FlightModel.FL literals), pit clamp lo -1.0->-0.9 (clamped full-down rate)
extends SceneTree

const Weapons := preload("res://scripts/combat/weapons.gd")
const EnemyAI := preload("res://scripts/ai/enemy_ai.gd")
const FlightControl := preload("res://scripts/flight/flight_control.gd")
const EnemyManagerS := preload("res://scripts/game/enemy_manager.gd")

const DT := 1.0 / 60.0
const MSL_SPD := 640.0
const LEAD_DIV := 760.0

var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

static func _ang_to(v: Vector3, d: Vector3) -> float:
	var vn := v.normalized()
	var dn := d.normalized()
	return acos(clampf(vn.dot(dn), -1.0, 1.0))

static func _wst(missiles: Array, target: Dictionary) -> Dictionary:
	return {
		"missiles": missiles,
		"player": { "x": 0.0, "y": 3000.0, "z": 0.0, "alive": true,
			"q": Quaternion.IDENTITY, "jamming": false, "shield": 50.0, "shieldMax": 50.0 },
		"flares": [],
		"terrain_h": func(_x: float, _z: float) -> float: return 0.0,
		"eff_mask_fn": func(_t: Dictionary) -> float: return 0.0,
		"fac_radar_alive_fn": func() -> bool: return false,
		"mask_stats": {}, "combat_stats": { "shots": 0, "kills": 0 },
	}

# ---------------------------------------------------------------------------
# 1a missile guidance integration (catches MSL_TURN 2.4->2.3): observed velocity
#    rotation must match a reference integration at turn=2.4, not at 2.3.
# ---------------------------------------------------------------------------
static func _ref_angle(turn: float, steps: int, dt: float, st: Dictionary, m: Dictionary, target: Dictionary) -> float:
	var mm := m.duplicate(true)
	var vx := float(mm.vx)
	var vy := float(mm.vy)
	var vz := float(mm.vz)
	var px := float(mm.x)
	var py := float(mm.y)
	var pz := float(mm.z)
	for i in steps:
		var dx := float(target.x) - px
		var dy := float(target.y) - py
		var dz := float(target.z) - pz
		var dl := sqrt(dx * dx + dy * dy + dz * dz)
		if dl == 0.0:
			dl = 1.0
		var turn_eff := float(turn) \
				* (2.2 if dl < 300.0 else 1.0) \
				* (1.0 - 0.55 * Weapons.eff_mask(st, target))
		var k2 := minf(1.0, turn_eff * dt)
		vx += (dx / dl * MSL_SPD - vx) * k2
		vy += (dy / dl * MSL_SPD - vy) * k2
		vz += (dz / dl * MSL_SPD - vz) * k2
		px += vx * dt
		py += vy * dt
		pz += vz * dt
	var v := Vector3(vx, vy, vz)
	var d := Vector3(float(target.x) - px, float(target.y) - py, float(target.z) - pz)
	return _ang_to(v, d)

func _probe_guidance() -> void:
	var target := { "x": 0.0, "y": 3000.0, "z": 2000.0, "alive": true, "dying": 0.0,
		"special": false, "hp": 100.0 }
	var m := {
		"x": 0.0, "y": 3000.0, "z": 0.0,
		"vx": MSL_SPD, "vy": 0.0, "vz": 0.0,
		"hostile": false, "turn": 2.4, "spd": MSL_SPD,
		"life": 10.0, "t": 0.0, "boost": 0.0,
		"target": target, "trail": [], "alive": true,
	}
	var m0 := m.duplicate(true)   # pristine initial state for the reference integrations
	var st := _wst([m], target)
	for i in 20:
		Weapons.update_missiles(st, 0.1)
	var ang_obs := _ang_to(Vector3(float(m.vx), float(m.vy), float(m.vz)),
		Vector3(float(target.x) - float(m.x), float(target.y) - float(m.y),
			float(target.z) - float(m.z)))
	var a24 := _ref_angle(2.4, 20, 0.1, st, m0, target)
	var a23 := _ref_angle(2.3, 20, 0.1, st, m0, target)
	_ck(absf(ang_obs - a24) < absf(ang_obs - a23),
		"guidance rotation matches MSL_TURN=2.4 not 2.3 (obs=%.6f ref24=%.6f ref23=%.6f)"
				% [ang_obs, a24, a23])

# ---------------------------------------------------------------------------
# 1b hit outcome at boundary distance (catches MSL_HIT_R_BASE 30->20): rr =
#    MSL_HIT_R_BASE + 40 = 70 unmutated / 60 mutated; missile at 65 m must hit.
# ---------------------------------------------------------------------------
func _probe_hit_boundary() -> void:
	var target := { "x": 0.0, "y": 3000.0, "z": 0.0, "hp": 100.0, "ai": "jam",
		"special": false, "alive": true, "dying": 0.0 }
	var m := {
		"x": 0.0, "y": 3000.0, "z": 65.0,
		"vx": 0.0, "vy": 0.0, "vz": 0.0,
		"hostile": false, "turn": 2.4, "spd": MSL_SPD,
		"life": 10.0, "t": 0.0, "boost": 0.0,
		"target": target, "trail": [], "alive": true,
	}
	var st := _wst([m], target)
	Weapons.update_missiles(st, DT)
	_ck((st["missiles"] as Array).size() == 0,
		"missile hits at 65 m (rr=70 unmutated; rr=60 under MSL_HIT_R_BASE 30->20)")
	_ck(absf(float(target["hp"]) - 70.0) < 1e-9,
		"target took MSL_DMG=30 at boundary distance (hp=%s)" % str(target["hp"]))

# ---------------------------------------------------------------------------
# 2a patrol gate ring (catches PATROL_FOE_R2 3200^2->3100^2): foe at 3150 m is
#    inside the 3200 ring and outside a 3100 ring -> patrol must flip to intercept.
# ---------------------------------------------------------------------------
static func _mk_enemy(x: float, y: float, z: float, state: String) -> Dictionary:
	return {
		"type": "delta", "alive": true, "hp": 4.0, "hpMax": 4.0,
		"x": x, "y": y, "z": z, "spd": 300.0, "r": 14.0, "t": 0.0,
		"tgt": null, "state": state, "stateT": 0.0, "pt": null,
		"heading": { "x": 0.0, "y": 0.0, "z": -1.0 }, "orbitDir": 1,
		"vx": 0.0, "vy": 0.0, "vz": 0.0, "ew": false, "swarm": false,
		"ai": "jam", "noseZ": 1, "vScale": 1.0, "flash": 0.0, "dying": 0.0,
		"mimic": false, "hitR": 12.6, "high": false, "peaceful": false,
	}

static func _est(foe: Dictionary, player: Dictionary) -> Dictionary:
	return {
		"player": player, "foe_list": [foe], "missiles": [],
		"terrain_h": func(_x: float, _z: float) -> float: return 500.0,
		"eff_mask_fn": func(_t: Dictionary) -> float: return 0.0,
		"fac_radar_alive_fn": func() -> bool: return false,
		"ai_debug": {}, "ai_mnv_count": {}, "combat_stats": { "shots": 0, "kills": 0 },
		"wrap_count": 0,
	}

func _probe_patrol_gate() -> void:
	var enemy := _mk_enemy(0.0, 3000.0, 0.0, "patrol")
	enemy["pt"] = { "x": 10.0, "y": 3000.0, "z": 0.0 }   # inside PATROL_PT_R2
	var foe := { "x": 3150.0, "y": 3000.0, "z": 0.0, "alive": true, "dying": 0.0,
		"special": false }
	var player := { "x": 0.0, "y": 3000.0, "z": 0.0, "alive": true,
		"q": Quaternion.IDENTITY, "jamming": false, "shield": 50.0, "shieldMax": 50.0 }
	var st := _est(foe, player)
	EnemyAI.ai_update(enemy, DT, st, true)
	_ck(String(enemy.get("state", "")) == "intercept",
		"patrol->intercept at 3150 m (inside 3200 ring; outside mutated 3100 ring) got=%s"
				% str(enemy.get("state", "")))

# ---------------------------------------------------------------------------
# 2b dogfight lead point (catches DOGFIGHT_LEAD_MUL 0.9->1.0): after full
#    convergence the heading must track the 0.9 lead point, not the 1.0 point.
# ---------------------------------------------------------------------------
func _probe_dogfight_lead() -> void:
	var enemy := _mk_enemy(0.0, 3000.0, 0.0, "dogfight")
	enemy["mnvCd"] = 5.0
	# head straight at the foe (no-lead direction): the 0.9-vs-1.0 lead points sit
	# ~2 deg off that heading, so any positive steering discriminates them.
	enemy["heading"] = { "x": 0.0, "y": 0.0, "z": 1.0 }
	var foe := { "x": 0.0, "y": 3000.0, "z": 500.0, "vx": 300.0, "vy": 0.0, "vz": 0.0,
		"alive": true, "dying": 0.0, "special": false }
	enemy["tgt"] = foe
	var player := { "x": 0.0, "y": 3000.0, "z": 0.0, "alive": true,
		"q": Quaternion.IDENTITY, "jamming": false, "shield": 50.0, "shieldMax": 50.0 }
	var st := _est(foe, player)
	for i in 60:
		EnemyAI.ai_update(enemy, DT, st, true)
	var epos := Vector3(float(enemy.x), float(enemy.y), float(enemy.z))
	var h: Dictionary = enemy["heading"]
	var hv := Vector3(float(h.x), float(h.y), float(h.z))
	var d := float(foe.x - float(enemy.x)) * 0.0 + 500.0   # enemy->foe distance = 500
	var l09 := Vector3(float(foe.x) + float(foe.vx) * (d / LEAD_DIV * 0.9),
		float(foe.y), float(foe.z) + float(foe.vz) * (d / LEAD_DIV * 0.9))
	var l10 := Vector3(float(foe.x) + float(foe.vx) * (d / LEAD_DIV * 1.0),
		float(foe.y), float(foe.z) + float(foe.vz) * (d / LEAD_DIV * 1.0))
	var a09 := _ang_to(hv, l09 - epos)
	var a10 := _ang_to(hv, l10 - epos)
	_ck(a09 < a10,
		"dogfight aim tracks DOGFIGHT_LEAD_MUL=0.9 lead point (a09=%.6f a10=%.6f)" % [a09, a10])

# ---------------------------------------------------------------------------
# 3 flight response magnitude + clamp (catches MAX_PITCH_RATE/MAX_ROLL_RATE
#    const nudge and pit clamp lo -1.0->-0.9). Live rates are FlightModel.FL
#    literals (pitchRate 1.25); the flight_control consts are documented FAF
#    full-stick constants (currently dead in the tick path) -> pinned by value.
# ---------------------------------------------------------------------------
static func _fst() -> Dictionary:
	# make_initial puts the craft at y=10500 (clear_y > 45) so the tick's terrain
	# guard (_local_rot(QX, 0.55) when below terrain) does not mask the input rate.
	return FlightControl.make_initial()

static func _qrate(q0: Quaternion, q1: Quaternion) -> float:
	var rel := q1 * q0.inverse()
	return 2.0 * atan2(Vector3(rel.x, rel.y, rel.z).length(), rel.w) / DT

func _probe_flight() -> void:
	var st_up := _fst()
	var q0: Quaternion = st_up["quat"]
	FlightControl.tick(DT, st_up, { "move_pitch_up": true }, false)
	var r_up := _qrate(q0, st_up["quat"])
	_ck(r_up > 1.2, "full-up pitch rate ~FL pitchRate 1.25 (got %.4f)" % r_up)
	var st_dn := _fst()
	var q1: Quaternion = st_dn["quat"]
	FlightControl.tick(DT, st_dn, { "move_pitch_down": true }, false)
	var r_dn := _qrate(q1, st_dn["quat"])
	_ck(absf(r_dn) > 1.2,
		"full-down clamps at -1.0 not -0.9 (|rate|=%.4f; 0.9*1.25=1.125 would fail)" % absf(r_dn))
	_ck(absf(FlightControl.MAX_PITCH_RATE - 1.15) < 1e-9,
		"MAX_PITCH_RATE pinned 1.15 (got %s)" % str(FlightControl.MAX_PITCH_RATE))
	_ck(absf(FlightControl.MAX_ROLL_RATE - 2.9) < 1e-9,
		"MAX_ROLL_RATE pinned 2.9 (got %s)" % str(FlightControl.MAX_ROLL_RATE))

# ---------------------------------------------------------------------------
# Expanded-battery gap probes (second mutation round): CIWS range ring, radio
# row-fade boundary, hud scan-fraction boundary, wrap half-boundary, LOD tier
# boundary. Each passes unmutated and fails under its mutation.
# ---------------------------------------------------------------------------
func _probe_ciws_range() -> void:
	var c := { "x": 0.0, "y": 0.0, "z": 0.0 }
	var foe := { "alive": true, "dying": 0.0, "type": "delta", "ai": "jam",
		"mimic": false, "x": 0.0, "y": 0.0, "z": 4700.0 }
	var st := { "missiles": [], "enemies": [foe] }
	var pick: Variant = Facilities.ciws_pick_target(c, st)
	_ck(pick != null,
		"CIWS picks air target at 4700 m (inside 5000 ring; outside mutated 4500 ring)")

func _probe_row_alpha() -> void:
	var bus := RadioBus.new()
	var m := { "age": 1.0, "fade": 0.5 }
	var a := bus.row_alpha(m, 0)
	bus.free()
	_ck(a > 0.05,
		"row alpha at fade=0.5 > 0 (FADE_OUT=0.6; mutated 0.4 would zero it, got %.4f)" % a)

func _probe_scan_frac() -> void:
	var st := {
		"player": { "x": 0.0, "z": 0.0, "forward": { "x": 0.0, "y": 0.0, "z": -1.0 },
			"scanT": 1.8, "scanTarget": { "x": 0.0, "y": 3000.0, "z": 100.0, "type": "delta" } },
		"pod": { "on": true, "fov": 0.5, "pitch": 0.1, "cam": true },
	}
	var out: Dictionary = HudData.build_hud_data(st)
	var sf := float((out.get("pod", {}) as Dictionary).get("scanFrac", -1.0))
	_ck(sf < 0.95,
		"pod scanFrac at scanT=1.8 is 0.9 not clamped 1.0 (SCAN_TIME=2.0; mutated 1.6 clamps, got %.4f)" % sf)

func _probe_wrap_half() -> void:
	var st := { "player": { "x": 23700.0, "y": 0.0, "z": 0.0 } }
	var ww := WorldWrap.new()
	ww.wrap_world(st)   # RefCounted: auto-released
	var px := float((st["player"] as Dictionary).get("x", 0.0))
	_ck(absf(px - 23700.0) < 1e-6,
		"player at 23700 stays inside HALF=24000 (mutated 23500 would wrap it, got %.1f)" % px)

func _probe_lod_tier() -> void:
	var tier: int = EnemyManagerS._lod_tier(11500.0)
	_ck(tier == 1,
		"LOD tier at 11500 m is 1 (inside LOD_T2_NEAR=12000; mutated 11000 gives 2, got %d)" % tier)

func _init() -> void:
	_probe_guidance()
	_probe_hit_boundary()
	_probe_patrol_gate()
	_probe_dogfight_lead()
	_probe_flight()
	_probe_ciws_range()
	_probe_row_alpha()
	_probe_scan_frac()
	_probe_wrap_half()
	_probe_lod_tier()
	print("boundary_probe_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)