# pod_scan_test.gd — RECON 吊舱/扫描移植合成时钟测试（无渲染/无引擎时间依赖）。
# 运行（README-godot.md 已验证的调用形态）：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     -s tests/pod_scan_test.gd
# 断言 (a) 锥几何 8°/11°/13km + 非吊舱 2800m/0.90 规则  (b) 2.0s 确认 ±0.1 + 断覆盖重置
#  (c) FOV 24..45 / pan·tilt 钳制 / auto_aim 钳制  (d) intel 事件形状（字段名对齐上游）
#  (e) seeded rng 确定性（假回波生成序列一致）  (f) 假回波 1.2s 确认 + 近距消散
# 退出码：全过 0，否则 1。
extends SceneTree

const DT := 0.05
var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _player() -> Dictionary:
	return {"x": 0.0, "y": 10000.0, "z": 0.0,
		"fwd": Vector3(0.0, 0.0, -1.0), "alive": true}

func _target(id: int, x: float, y: float, z: float, typ: String = "delta") -> Dictionary:
	return {"id": id, "x": x, "y": y, "z": z, "type": typ,
		"alive": true, "dying": 0.0, "mimic": false, "r": 60.0}

# 水平吊舱射线（pitch=0）下与 -Z 轴夹角 deg 度、距离 d 的目标位置
func _off_axis(deg: float, d: float) -> Vector3:
	var r := deg_to_rad(deg)
	return Vector3(0.0, 0.0, 0.0) + Vector3(sin(r), 0.0, -cos(r)) * d

func _run(ps: PodScan, pl: Dictionary, tg: Array, secs: float) -> Array:
	var out: Array = []
	var n := int(round(secs / DT))
	for _i in n:
		for e in ps.update_scan(DT, pl, tg):
			out.append(e)
	return out

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	_t_f()
	print("pod_scan_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _t_a() -> void:
	# (a) 吊舱细锥：8° off / 5km → 可扫并确认；11° off → 不可；13km → 不可
	var ps := PodScan.new()
	ps.toggle_pod()
	_ck(ps.on and ps.cam, "a: toggle_pod on+cam")
	_ck(ps.fov == 28.0 and ps.pitch == -1.25 and ps.yaw == 0.0, "a: toggle reset state")
	ps.pitch = 0.0  # 水平射线，纯测锥角
	var pl := _player()
	var t8 := _target(1, _off_axis(8.0, 5000.0).x, 10000.0 + _off_axis(8.0, 5000.0).y,
		_off_axis(8.0, 5000.0).z)
	var ev8 := _run(ps, pl, [t8], 2.5)
	_ck(ev8.any(func(e): return e.get("kind") == "intel"), "a: 8deg/5km scanned")
	var ps2 := PodScan.new()
	ps2.toggle_pod()
	ps2.pitch = 0.0
	var t11 := _target(2, _off_axis(11.0, 5000.0).x, 10000.0, _off_axis(11.0, 5000.0).z)
	var ev11 := _run(ps2, pl, [t11], 3.0)
	_ck(ps2.scan_target_id == -1 and ev11.is_empty(), "a: 11deg not in ±10° cone")
	var ps3 := PodScan.new()
	ps3.toggle_pod()
	ps3.pitch = 0.0
	var t13 := _target(3, 0.0, 10000.0, -13000.0)
	var ev13 := _run(ps3, pl, [t13], 3.0)
	_ck(ps3.scan_target_id == -1 and ev13.is_empty(), "a: 13km beyond 12000")
	# 非吊舱模式：2800m / dot 0.90
	ps.toggle_pod()  # on -> off
	_ck(not ps.on, "a: toggle off")
	ps2.toggle_pod()
	var near := _target(4, 0.0, 10000.0, -2500.0)
	var ev_near := _run(ps, pl, [near], 2.5)
	_ck(ev_near.any(func(e): return e.get("kind") == "intel"), "a: non-pod 2500m scanned")
	var far := _target(5, 0.0, 10000.0, -3000.0)
	var ev_far := _run(ps2, pl, [far], 2.5)
	_ck(ps2.scan_target_id == -1 and ev_far.is_empty(), "a: non-pod 3000m out of 2800")

func _t_b() -> void:
	# (b) 连续覆盖 → ~2.0s ±0.1 出 intel；断覆盖 → 计时重置后重新 ~2.0s
	var ps := PodScan.new()
	ps.toggle_pod()
	ps.pitch = 0.0
	var pl := _player()
	var t := _target(1, 0.0, 10000.0, -5000.0)
	var elapsed := 0.0
	var got := false
	for _i in 80:
		elapsed += DT
		for e in ps.update_scan(DT, pl, [t]):
			if e.get("kind") == "intel":
				got = true
		if got:
			break
	_ck(got, "b: intel emitted")
	_ck(absf(elapsed - 2.0) <= 0.1, "b: confirm at 2.0±0.1 (got %.2f)" % elapsed)
	# 断覆盖
	t["alive"] = false
	for e in ps.update_scan(DT, pl, [t]):
		_ck(e.get("kind") == "scan_clear" or e.get("kind") == "target_switch",
			"b: coverage loss resets (event %s)" % str(e.get("kind")))
	_ck(ps.scan_target_id == -1 and ps.scan_t == 0.0, "b: target/ timer cleared")
	# 重新覆盖 → 重新计时
	var t2 := _target(2, 0.0, 10000.0, -5000.0)
	elapsed = 0.0
	got = false
	for _i in 80:
		elapsed += DT
		for e in ps.update_scan(DT, pl, [t2]):
			if e.get("kind") == "intel":
				got = true
		if got:
			break
	_ck(got and absf(elapsed - 2.0) <= 0.15,
		"b: re-cover re-confirms ~2.0 (got %.2f)" % elapsed)

func _t_c() -> void:
	# (c) FOV 24..45、pan/tilt 钳制、auto_aim 钳制
	var ps := PodScan.new()
	ps.toggle_pod()
	for _i in 20:
		ps.zoom_key(true)
	_ck(ps.fov == 24.0, "c: fov clamps at 24 (got %.1f)" % ps.fov)
	for _i in 20:
		ps.zoom_key(false)
	_ck(ps.fov == 45.0, "c: fov clamps at 45 (got %.1f)" % ps.fov)
	for _i in 20:
		ps.zoom_wheel(true)
	_ck(ps.fov == 45.0, "c: wheel clamps at 45")
	for _i in 20:
		ps.zoom_wheel(false)
	_ck(ps.fov == 24.0, "c: wheel clamps at 24")
	for _i in 5:
		ps.pan_tilt(10.0, 10.0, 1.0)
	# pit_in>0 → pitch 向下钳至 -1.5（上游 pitch - pit*rate）；yaw_in>0 → +0.85
	_ck(absf(ps.yaw - 0.85) < 1e-9 and absf(ps.pitch + 1.5) < 1e-9,
			"c: yaw/pitch down clamps (%.3f %.3f)" % [ps.yaw, ps.pitch])
	for _i in 5:
		ps.pan_tilt(-10.0, -10.0, 1.0)
	_ck(absf(ps.yaw + 0.85) < 1e-9 and absf(ps.pitch + 0.55) < 1e-9,
			"c: yaw/pitch up clamps (%.3f %.3f)" % [ps.yaw, ps.pitch])
	var pl := _player()
	ps.auto_aim(Vector3(50000.0, 10000.0, 0.0), Vector3(0.0, 10000.0, 0.0), Vector3(0.0, 0.0, -1.0))
	_ck(absf(ps.yaw + 0.85) < 1e-9, "c: auto_aim yaw clamp (syaw=-pi/2 per upstream formula)")
	ps.auto_aim(Vector3(0.0, 1000.0, 0.0), Vector3(0.0, 10000.0, 0.0), Vector3(0.0, 0.0, -1.0))
	_ck(absf(ps.pitch + 1.5) < 1e-9, "c: auto_aim pitch clamp straight-down")

func _t_d() -> void:
	# (d) intel 事件形状：字段名/值对齐上游 updateScan 6337-6352
	var ps := PodScan.new()
	ps.toggle_pod()
	ps.pitch = 0.0
	var pl := _player()
	var t := _target(1, 0.0, 10000.0, -5000.0, "delta")
	var intel: Dictionary = {}
	for _i in 60:
		for e in ps.update_scan(DT, pl, [t]):
			if e.get("kind") == "intel":
				intel = e
		if not intel.is_empty():
			break
	_ck(not intel.is_empty(), "d: intel event captured")
	if intel.is_empty():
		return
	_ck(intel.get("kind") == "intel", "d: kind")
	_ck(intel.get("value") == 300, "d: value=scanValue(delta)=300")
	_ck(intel.get("label") == "JAM 机体", "d: label=scanLabel(delta)")
	_ck(is_equal_approx(float(intel.get("buf_add", -1)), 25.0), "d: buf_add=value/12=25")
	_ck(intel.get("overflow") == false, "d: overflow false")
	_ck(intel.get("jam_adapt_add") == 3.0, "d: jam_adapt_add=3 (non-faf)")
	var radio = intel.get("radio", {})
	_ck(radio.get("callsign") == "WSO 武器官", "d: radio callsign")
	_ck(radio.get("kind") == "chat", "d: radio kind chat")
	_ck(ps.scan_done == 1 and ps.scan_t == 0.0 and ps.scan_target_id == -1,
		"d: post-confirm state reset")
	_ck(ps.data_buf > 24.0 and ps.data_buf < 26.0, "d: dataBuf += 25")

func _t_e() -> void:
	# (e) seeded rng 确定性：同种子同输入 → 假回波生成序列完全一致
	var mk := func() -> Array:
		var ps := PodScan.new()
		ps.seed_rng(7)
		ps.jam_adapt = 50.0
		var pl := _player()
		var out: Array = []
		for _i in 600:
			for e in ps.update_fake_echoes(DT, pl, Vector3(0.0, 0.0, -1.0)):
				out.append(e)
		return out
	var a: Array = mk.call()
	var b: Array = mk.call()
	_ck(not a.is_empty(), "e: echoes spawned")
	_ck(a.size() == b.size(), "e: spawn count equal (%d vs %d)" % [a.size(), b.size()])
	_ck(str(a) == str(b), "e: spawn sequences identical under seed")

func _t_f() -> void:
	# (f) 假回波：吊舱锥 1.2s 确认 +80 分；近距 <900m 自消散
	var ps := PodScan.new()
	ps.seed_rng(3)
	ps.jam_adapt = 50.0
	var pl := _player()
	var ray := Vector3(0.0, 0.0, -1.0)
	var spawned: Dictionary = {}
	for _i in 700:
		for e in ps.update_fake_echoes(DT, pl, ray):
			if e.get("kind") == "fake_echo_spawn" and spawned.is_empty():
				spawned = e
		if not spawned.is_empty():
			break
	_ck(not spawned.is_empty(), "f: fake echo spawned (jamAdapt>25)")
	if spawned.is_empty():
		return
	# 直接布放一个未识别假回波到锥内 5km → 1.2s 确认
	ps._fe_list.clear()
	ps._fe_list.append({"id": 99, "alive": true, "revealed": false, "t": 0.0,
		"life": 20.0, "confirm_t": 0.0, "x": 0.0, "y": 10000.0, "z": -5000.0})
	var revealed := false
	for _i in 40:
		for e in ps.update_fake_echoes(DT, pl, ray):
			if e.get("kind") == "fake_echo_revealed":
				revealed = true
				_ck(int(e.get("score_add", 0)) == 80, "f: reveal score +80")
		if revealed:
			break
	_ck(revealed, "f: cone confirm at 1.2s")
	# 近距消散
	ps._fe_list.clear()
	ps._fe_list.append({"id": 98, "alive": true, "revealed": false, "t": 0.0,
		"life": 20.0, "confirm_t": 0.0, "x": 0.0, "y": 10000.0, "z": -800.0})
	var diss := false
	for _i in 4:
		for e in ps.update_fake_echoes(DT, pl, ray):
			if e.get("kind") == "fake_echo_dissipated":
				diss = true
	_ck(diss, "f: <900m dissipation")
