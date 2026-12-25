extends SceneTree
# tests/audio_test.gd — P4-AUDIO 验证（headless SceneTree）。
# 运行：godot_console.exe --headless --path <godot> -s tests/audio_test.gd
# (a) 全 sfx 案例烘焙：有限样本 + 时长 ±10% + 峰值 ≤ 组件增益和；
# (b) 噪声确定性：同种子逐样本一致，异种子不同；
# (c) setMasterVol/mute：gain→dB 映射、ramp 收敛、mute→-80dB、恢复；
# (d) 引擎调制律：纯函数采样点 + 平滑收敛 + bus.update_engine 状态收敛。
# Exit 0 iff all pass.
const SFX := preload("res://scripts/audio/sfx_synth.gd")
const AudioBus := preload("res://scripts/audio/audio_bus.gd")

var failures := 0
var results: Array = []

func _fail(t: String, m: String) -> void:
	failures += 1
	results.append(t + ":FAIL")
	print("FAIL ", t, ": ", m)

func _pass(t: String) -> void:
	results.append(t + ":PASS")
	print("PASS ", t)

func t_a_bake_all() -> void:
	var keys := SFX.SFX_TABLE.keys()
	var bad := ""
	for k in keys:
		var comps: Array = SFX.SFX_TABLE[k]
		var expect_dur := 0.0
		var expect_peak := 0.0
		for c in comps:
			var cd: Dictionary = c
			if cd.has("tone"):
				var t: Array = cd["tone"]
				expect_dur = maxf(expect_dur, float(t[5]) + float(t[2]) + SFX.TAIL)
				expect_peak += float(t[4])
			else:
				var nz: Array = cd["noise"]
				expect_dur = maxf(expect_dur, float(nz[0]) + SFX.TAIL)
				expect_peak += float(nz[1])
		var smp: PackedFloat32Array = SFX.mix_sfx(String(k))
		var dur := float(smp.size()) / float(SFX.SAMPLE_RATE)
		var peak := 0.0
		var finite := true
		for v in smp:
			if not is_finite(v):
				finite = false
				break
			peak = maxf(peak, absf(v))
		if not finite:
			bad += String(k) + ":nonfinite "
		elif absf(dur - expect_dur) > expect_dur * 0.10:
			bad += String(k) + ":dur %f vs %f " % [dur, expect_dur]
		elif peak > expect_peak + 1e-6:
			bad += String(k) + ":peak %f vs %f " % [peak, expect_peak]
	if bad != "":
		_fail("T-a", bad)
	else:
		_pass("T-a (%d sfx cases baked: finite, dur ±10%%, peak ≤ Σvols)" % keys.size())

func t_b_noise_determinism() -> void:
	var a := SFX.noise_samples(42, 4096)
	var b := SFX.noise_samples(42, 4096)
	var c := SFX.noise_samples(43, 4096)
	var same := true
	var diff := false
	for i in 4096:
		if a[i] != b[i]:
			same = false
		if a[i] != c[i]:
			diff = true
	var in_range := true
	for v in a:
		if v < -1.0 or v > 1.0:
			in_range = false
	if not same:
		_fail("T-b", "same seed differs")
	elif not diff:
		_fail("T-b", "different seeds identical")
	elif not in_range:
		_fail("T-b", "sample out of [-1,1]")
	else:
		_pass("T-b (seeded noise deterministic, in range)")

func t_c_master_vol(root: Node) -> void:
	var db06 := SFX.gain_to_db(0.6)
	if absf(db06 - (-4.43699)) > 0.01:
		_fail("T-c", "gain_to_db(0.6)=%f expected -4.437" % db06)
		return
	if absf(SFX.gain_to_db(0.0) - (-80.0)) > 1e-9 or absf(SFX.target_gain(-1.0)) != 0.0:
		_fail("T-c", "mute/negative mapping wrong")
		return
	var bus: Node = AudioBus.new()
	root.add_child(bus)
	for i in 4:
		await process_frame
	bus.set_master_vol(0.3, 0.2)
	for i in 150:
		await process_frame
	if absf(bus.master_gain() - 0.3) > 0.001:
		_fail("T-c", "ramp to 0.3 failed: %f" % bus.master_gain())
		return
	bus.set_muted(true)
	for i in 150:
		await process_frame
	if bus.master_gain() != 0.0:
		_fail("T-c", "mute not zeroed: %f" % bus.master_gain())
		return
	var p0: AudioStreamPlayer = bus.get_child(1)
	if absf(p0.volume_db - (-80.0)) > 1e-9:
		_fail("T-c", "muted player volume_db=%f expected -80" % p0.volume_db)
		return
	bus.set_muted(false)
	for i in 150:
		await process_frame
	if absf(bus.master_gain() - 0.3) > 0.001:
		_fail("T-c", "unmute restore failed: %f" % bus.master_gain())
	else:
		_pass("T-c (dB mapping, ramp converge, mute→-80dB, restore)")

func t_d_engine_law(root: Node) -> void:
	var f0 := SFX.engine_target_freq(0.0, false)
	var f1 := SFX.engine_target_freq(600.0, false)
	var f2 := SFX.engine_target_freq(600.0, true)
	var g1 := SFX.engine_target_gain(true, true, false, false, false)
	var g2 := SFX.engine_target_gain(true, true, false, false, true)
	var g3 := SFX.engine_target_gain(false, true, false, false, false)
	if absf(f0 - 46.0) > 1e-9 or absf(f1 - 76.0) > 1e-9 or absf(f2 - 102.0) > 1e-9:
		_fail("T-d", "freq law %f/%f/%f expected 46/76/102" % [f0, f1, f2])
		return
	if absf(g1 - 0.045) > 1e-9 or absf(g2 - 0.075) > 1e-9 or g3 != 0.0:
		_fail("T-d", "gain law %f/%f/%f expected .045/.075/0" % [g1, g2, g3])
		return
	# 平滑收敛（纯函数）
	var fq := 46.0
	var gn := 0.0
	for i in 300:
		var r := SFX.engine_step(fq, gn, 1.0 / 60.0, 76.0, 0.045)
		fq = float(r[0])
		gn = float(r[1])
	if absf(fq - 76.0) > 0.5 or absf(gn - 0.045) > 0.001:
		_fail("T-d", "smooth converge freq=%f gain=%f" % [fq, gn])
		return
	# bus.update_engine 状态收敛
	var bus: Node = AudioBus.new()
	root.add_child(bus)
	for i in 2:
		await process_frame
	bus.start_engine()
	for i in 240:
		bus.update_engine(1.0 / 60.0, 600.0, true, true, true, false)
	var es: Dictionary = bus.engine_state()
	if absf(float(es["freq"]) - 102.0) > 1.0 or absf(float(es["gain"]) - 0.075) > 0.002:
		_fail("T-d", "bus engine state freq=%f gain=%f" % [es["freq"], es["gain"]])
	else:
		_pass("T-d (engine law sample points + smooth convergence + bus state)")

func _init():
	print("=== P4-AUDIO tests — Godot ", Engine.get_version_info().string, " ===")
	call_deferred("_run_tests")

func _run_tests() -> void:
	t_a_bake_all()
	t_b_noise_determinism()
	await t_c_master_vol(root)
	await t_d_engine_law(root)
	if results.size() != 4:
		failures += 1
		print("FAIL harness: only %d/4 recorded: %s" % [results.size(), str(results)])
	if failures == 0:
		print("ALL PASS (4 tests)")
		quit(0)
	else:
		print("FAILURES: ", failures)
		quit(1)