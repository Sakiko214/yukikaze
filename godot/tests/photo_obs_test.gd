# photo_obs_test.gd — W6(G4) 拍照/观察/追踪相机行为合成测试（纯逻辑，无渲染）。
# 运行（README-godot.md 已验证的调用形态）：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     -s tests/photo_obs_test.gd
# 断言 (a) 拍照环绕：ang 速率 0.22/s、半径 90/高度 22 恒定、look 定点、300 步有限、FOV→50
#  (b) 观察：相机按 camR=80+min(140,d×0.08) 环绕锁定目标、高度 +34、look=目标、FOV→46
#  (c) 追踪：收敛于玩家侧后方锚点（zoomK 律）、朝向 slerp 收敛目标、目标死→切换/退出
#  (d) 模式互斥 + 退出恢复（CAM_FOV 62）+ camClearOther 清键
#  (e) KeyK 在拍照模式发截图请求事件（repeat/非 playing/非拍照 → 无）
# 退出码：全过 0，否则 1。
extends SceneTree

const DT := 1.0 / 60.0
var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _st() -> Dictionary:
	return {"state": "playing",
		"player": {"x": 0.0, "y": 10000.0, "z": 0.0,
			"fwd": Vector3(0.0, 0.0, -1.0), "right": Vector3(1.0, 0.0, 0.0), "alive": true},
		"enemies": [{"x": 0.0, "y": 10000.0, "z": -3000.0,
			"alive": true, "dying": 0.0, "type": "jam"}],
		"friendlies": [], "keys": {},
		"faf_look_on": false, "faf_zoom_held": false, "pod_on": false, "pod_cam": false}

func _cam() -> Dictionary:
	return {"pos": Vector3(0.0, 10026.0, 90.0), "fov": 62.0,
		"quat": Quaternion(Basis.IDENTITY), "up": Vector3(0.0, 1.0, 0.0),
		"look": Vector3.ZERO}

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	print("photo_obs_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _t_a() -> void:
	var m := PhotoObs.new()
	var st := _st()
	var cam := _cam()
	m.toggle_photo(st, cam)
	_ck(m.photo_on and not m.obs_on and not m.tgt_on, "a: photo mode on, others off")
	_ck(absf(m.photo_ang) < 1e-9, "a: ang initialized from camera azimuth (0)")
	var ang0 := m.photo_ang
	var g := 0.0
	var ok_geo := true
	var ok_look := true
	for _i in 300:
		g += DT
		m.update(st, cam, DT, g)
		var p: Vector3 = cam["pos"]
		if absf(sqrt(p.x * p.x + p.z * p.z) - 90.0) > 1e-4 or absf((p.y - 10000.0) - 22.0) > 1e-6:
			ok_geo = false
		var lk: Vector3 = cam["look"]
		if absf(lk.x) > 1e-9 or absf(lk.y - 10006.0) > 1e-6 or absf(lk.z) > 1e-9:
			ok_look = false
		var qv: Quaternion = cam["quat"]
		if not p.is_finite() or is_nan(qv.x) or is_inf(qv.x) or is_nan(qv.w) or is_inf(qv.w):
			ok_geo = false
	_ck(ok_geo, "a: orbit radius 90 / height 22 constant, finite over 300 steps")
	_ck(ok_look, "a: look point fixed at player+(0,6,0)")
	_ck(absf((m.photo_ang - ang0) - 0.22 * (300.0 * DT)) < 1e-3,
		"a: orbit rate 0.22 rad/s (delta %.4f)" % (m.photo_ang - ang0))
	_ck(absf(float(cam["fov"]) - 50.0) < 0.1, "a: fov converges to 50 (got %.2f)" % float(cam["fov"]))

func _t_b() -> void:
	var m := PhotoObs.new()
	var st := _st()
	st["msl_target"] = {"x": 5000.0, "y": 10000.0, "z": 3000.0,
		"alive": true, "fake": false, "type": "jam"}
	var cam := _cam()
	m.toggle_obs(st, cam)
	_ck(m.obs_on and m.obs_tgt == st["msl_target"], "b: obs locks msl_target (priority)")
	var t: Dictionary = st["msl_target"]
	var d := sqrt(float(t["x"]) * float(t["x"]) + float(t["z"]) * float(t["z"]))
	var cam_r := 80.0 + minf(140.0, d * 0.08)
	var g := 3.0
	var ok := true
	for _i in 240:
		m.update(st, cam, DT, g)
		var p: Vector3 = cam["pos"]
		var want := Vector3(float(t["x"]) + sin(g * 0.14) * cam_r,
			float(t["y"]) + 34.0, float(t["z"]) + cos(g * 0.14) * cam_r)
		if p.distance_to(want) > 1e-4:
			ok = false
		var lk: Vector3 = cam["look"]
		if lk.distance_to(Vector3(float(t["x"]), float(t["y"]), float(t["z"]))) > 1e-6:
			ok = false
		g += DT
	_ck(ok, "b: obs orbit camR=80+min(140,d*0.08), height +34, look=target")
	_ck(absf(float(cam["fov"]) - 46.0) < 0.1, "b: fov converges to 46 (got %.2f)" % float(cam["fov"]))
	# 目标死 → 退出观察并恢复
	t["alive"] = false
	m.update(st, cam, DT, g)
	_ck(not m.obs_on, "b: obs exits when target dies")

func _t_c() -> void:
	var m := PhotoObs.new()
	var st := _st()
	st["enemies"] = [
		{"x": 0.0, "y": 10000.0, "z": -3000.0, "alive": true, "dying": 0.0, "type": "jam"},
		{"x": 0.0, "y": 10000.0, "z": -6000.0, "alive": true, "dying": 0.0, "type": "jam"}]
	var cam := _cam()
	m.toggle_tgt(st, cam)
	_ck(m.tgt_on and m.tgt == st["enemies"][0], "c: tgt-cam locks cone target")
	for _i in 400:
		m.update(st, cam, DT, 0.0)
	var anchor := Vector3(60.0, 10028.0, 90.0)   # zoomK=1: side 60 / up 28 / back 90
	var p: Vector3 = cam["pos"]
	_ck(p.distance_to(anchor) < 1.0, "c: converges behind-target anchor (got %s)" % str(p))
	var fwd_cam: Vector3 = (cam["quat"] as Quaternion) * Vector3(0.0, 0.0, -1.0)
	var to_tgt: Vector3 = (Vector3(0.0, 10000.0, -3000.0) - p).normalized()
	_ck(fwd_cam.dot(to_tgt) > 0.999, "c: orientation slerps to target (dot %.4f)" % fwd_cam.dot(to_tgt))
	_ck(absf(float(cam["fov"]) - 45.0) < 0.2, "c: fov 45 at 3km (got %.2f)" % float(cam["fov"]))
	# 目标死 → 切换下一目标
	(st["enemies"][0] as Dictionary)["alive"] = false
	var ev: Array = m.update(st, cam, DT, 0.0)
	_ck(m.tgt == st["enemies"][1] and m.tgt_blend < 0.1,
		"c: dies → switches to next (blend re-arms same tick per upstream)")
	_ck(ev.any(func(e): return String(e.get("text", "")).begins_with("目标丢失")), "c: switch text event")
	# 再无目标 → 平滑退出
	(st["enemies"][1] as Dictionary)["alive"] = false
	ev = m.update(st, cam, DT, 0.0)
	_ck(not m.tgt_on, "c: no candidate → force off")
	_ck(ev.any(func(e): return String(e.get("text", "")).contains("TARGET CAM OFF")), "c: force-off text")

func _t_d() -> void:
	var m := PhotoObs.new()
	var st := _st()
	st["keys"] = {"KeyW": true}
	st["faf_look_on"] = true
	st["pod_cam"] = true
	st["banshee"] = {"x": 0.0, "y": 4200.0, "z": -9000.0, "alive": true, "type": "banshee"}
	var cam := _cam()
	m.toggle_tgt(st, cam)
	_ck(m.tgt_on, "d: tgt on")
	m.toggle_photo(st, cam)
	_ck(m.photo_on and not m.tgt_on, "d: photo forces tgt off")
	m.toggle_obs(st, cam)
	_ck(m.obs_on and not m.photo_on, "d: obs forces photo off (banshee picked)")
	m.toggle_tgt(st, cam)
	_ck(m.tgt_on and not m.obs_on, "d: tgt forces obs off")
	m.toggle_tgt(st, cam)
	_ck(not m.tgt_on, "d: tgt off")
	m.toggle_photo(st, cam)
	m.toggle_photo(st, cam)
	_ck(not m.photo_on and absf(float(cam["fov"]) - 62.0) < 1e-9,
		"d: restore-on-exit recovers CAM_FOV 62 (got %.2f)" % float(cam["fov"]))
	# camClearOther 清互斥输入状态（重新置位后单次 toggle 验证）
	st["keys"] = {"KeyW": true}
	st["faf_look_on"] = true
	st["pod_cam"] = true
	m.toggle_photo(st, cam)
	_ck(not bool(st["keys"].size() > 0) and not bool(st["faf_look_on"]) and not bool(st["pod_cam"]),
		"d: camClearOther clears keys/faf_look/pod_cam")

func _t_e() -> void:
	var m := PhotoObs.new()
	var st := _st()
	var cam := _cam()
	m.toggle_photo(st, cam)
	var ev: Array = m.key_k(st)
	_ck(ev.any(func(e): return e.get("kind") == "screenshot_request"), "e: K in photo → screenshot request")
	_ck(m.key_k(st, true).is_empty(), "e: repeat suppressed")
	st["state"] = "menu"
	_ck(m.key_k(st).is_empty(), "e: non-playing suppressed")
	st["state"] = "playing"
	m.toggle_photo(st, cam)   # off
	_ck(m.key_k(st).is_empty(), "e: photo off → no request")
	# 全模式关 → update 不接管（交还追尾），相机不动
	var before: Vector3 = cam["pos"]
	m.update(st, cam, DT, 0.0)
	_ck(cam["pos"].distance_to(before) < 1e-12, "e: all modes off → chase owns camera")
