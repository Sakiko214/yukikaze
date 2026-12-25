# soak_test.gd — long-session leak/drift verification (accelerated simulated time).
# Design: headless SceneTree; accelerated simulated game-time — default 20 simulated
# minutes at dt=1/30 → 36000 manager ticks in bounded wall time (<60s in the suite
# loop). Override for longer manual soaks: YUKIKAZE_SOAK_MINUTES=<n> (e.g. 120).
# During the soak, Performance.OBJECT_COUNT and MEMORY_STATIC are sampled every
# 5% of the session. Assertions:
#   (1) plateau: object-count growth between session thirds is bounded (a leak
#       = steady unbounded growth; healthy = oscillation around steady state);
#   (2) static-memory growth bounded likewise;
#   (3) pool/beam regression: after mgr.free(), object count returns to the
#       pre-creation baseline + small tolerance (pooled/beam nodes are manager
#       children, so they must die with it — catches unparented-pool regressions).
extends SceneTree

const EnemyManagerC := preload("res://scripts/game/enemy_manager.gd")
const Weapons := preload("res://scripts/combat/weapons.gd")

const DT := 1.0 / 30.0

var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

static func _mean(a: Array) -> float:
	if a.size() == 0:
		return 0.0
	var s := 0.0
	for v in a:
		s += float(v)
	return s / float(a.size())

func _init() -> void:
	var minutes := 20.0
	var env := OS.get_environment("YUKIKAZE_SOAK_MINUTES")
	if env != "":
		minutes = maxf(float(env), 1.0)
	var steps := int(minutes * 60.0 / DT)
	var base := Performance.get_monitor(Performance.OBJECT_COUNT)
	var mgr: Node = EnemyManagerC.new()
	root.add_child(mgr)
	mgr.set_player(0.0, 3000.0, 0.0, Quaternion.IDENTITY)
	var samples: Array = []
	var mems: Array = []
	var sample_every := maxi(steps / 20, 1)
	var px := 0.0
	for i in steps:
		# transit + altitude-oscillation pattern: exercises spawns/combat/pools
		px += 40.0 * DT
		mgr.set_player(px, 3000.0 + 300.0 * sin(float(i) / 600.0), 0.0,
				Quaternion.IDENTITY)
		mgr.tick(DT)
		# mirror the real game loop: missile life/pruning lives in weapons update
		Weapons.update_missiles(mgr.st, DT)
		if i % sample_every == 0:
			samples.append(Performance.get_monitor(Performance.OBJECT_COUNT))
			mems.append(Performance.get_monitor(Performance.MEMORY_STATIC))
	var n := samples.size()
	var f_mean := _mean(samples.slice(0, maxi(n / 3, 1)))
	var l_mean := _mean(samples.slice(maxi(n - n / 3, 1), n))
	var growth := l_mean - f_mean
	var bound := maxf(64.0, 0.25 * f_mean)
	_ck(growth < bound,
		"object-count plateau: growth last-vs-first third = %.1f (bound %.1f; samples %d)"
				% [growth, bound, n])
	var mem_growth := _mean(mems.slice(maxi(mems.size() - mems.size() / 3, 1), mems.size())) \
			- _mean(mems.slice(0, maxi(mems.size() / 3, 1)))
	_ck(mem_growth < 8.0 * 1024.0 * 1024.0,
		"static-memory plateau: growth = %.2f MiB" % (mem_growth / 1048576.0))
	mgr.free()
	var after := Performance.get_monitor(Performance.OBJECT_COUNT)
	# Reclaim regression: freeing the manager must return the session's pooled/beam
	# children (they are manager children). Tolerance covers in-flight transients
	# at free time (~±12 objects); an unparented-pool leak would show in the hundreds.
	_ck(after <= base + 64.0,
		"pool/beam children freed with manager: after-free %d vs baseline %d"
				% [int(after), int(base)])
	_ck(after < l_mean - 50.0,
		"free reclaims session objects: after-free %d vs last-third mean %.1f"
				% [int(after), l_mean])
	print("soak_test: minutes=%.0f steps=%d samples=%d first=%.1f last=%.1f growth=%.1f mem=%.2fMiB"
			% [minutes, steps, n, f_mean, l_mean, growth, mem_growth / 1048576.0])
	quit(0 if _fails == 0 else 1)