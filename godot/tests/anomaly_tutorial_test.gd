# anomaly_tutorial_test.gd — G5 异常体行为 + G7 教程序列合成测试（纯逻辑）。
# 运行（README-godot.md 已验证的调用形态）：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     -s tests/anomaly_tutorial_test.gd
# 断言 (a) 异常体 spin/tilt/bob 律逐式精确、300 步有限、持久不 expire、扫描候选锥、道路锚点律
#  (b) 教程序列按上游顺序/文案/时长发射 + 锁存不重发 + 靶机 t>25 离场
#  (c) 完成条件（锁存 + 靶机离场；recon 无靶机即完成）
#  (d) 确定性（双跑事件序列逐字一致）
# 退出码：全过 0，否则 1。
extends SceneTree

const DT := 1.0 / 30.0
var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _st() -> Dictionary:
	return {"state": "playing",
		"player": {"x": 0.0, "y": 10000.0, "z": 0.0,
			"fwd": Vector3(0.0, 0.0, -1.0), "right": Vector3(1.0, 0.0, 0.0), "alive": true},
		"anomalies": [{"id": 1, "x": 1000.0, "y": 2000.0, "z": -3000.0,
			"alive": true, "t": 0.0, "type": "anomaly", "r": 200.0}],
		"road_anchor": {"x": 0.0, "y": 1500.0, "z": -3200.0, "t": 0.0, "alive": true},
		"enemies": [], "pod_on": false}

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	print("anomaly_tutorial_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _t_a() -> void:
	var m := AnomalyTutorial.new()
	var st := _st()
	var ok := true
	var why := ""
	var t := 0.0
	for _i in 300:
		t += DT
		var ev: Array = m.update_anomalies(st, DT)
		var ra: Array = m.update_road_anchor(st, DT)
		if ev.size() != 1:
			ok = false
			why = "evsize@%d" % _i
			break
		var e: Dictionary = ev[0]
		var a: Dictionary = st["anomalies"][0]
		var tm := float(a["t"])
		if absf(float(e["rot_y"]) - tm * 0.5) > 1e-9:
			ok = false
			why = "roty@%d" % _i
			break
		if absf(float(e["rot_x"]) - sin(tm * 0.3) * 0.3) > 1e-9:
			ok = false
			why = "rotx@%d" % _i
			break
		var p: Vector3 = e["pos"]
		if absf(float(a["y"]) + sin(tm * 0.8) * 14.0 - p.y) > 1e-4:
			ok = false
			why = "posy@%d" % _i
			break
		if absf(p.x - 1000.0) > 1e-9 or absf(p.z + 3000.0) > 1e-9:
			ok = false
			why = "posxz@%d" % _i
			break
		if not p.is_finite() or is_nan(float(e["rot_x"])):
			ok = false
			why = "finite@%d" % _i
			break
		if ra.size() != 1 or absf(float(ra[0]["rot_y"]) - tm * 0.1) > 1e-9:
			ok = false
			why = "road@%d" % _i
			break
	_ck(ok, "a: spin/tilt/bob + road-anchor laws exact over 300 steps, finite (%s)" % why)
	_ck(bool(st["anomalies"][0]["alive"]), "a: anomaly persistent (no lifetime upstream)")
	# 扫描候选锥（非吊舱 2800/0.90）
	var near: Dictionary = {"x": 0.0, "y": 10000.0, "z": -2000.0, "alive": true, "t": 0.0}
	_ck(m.anomaly_scan_candidate(st, near), "a: in-cone 2000m anomaly is scan candidate")
	var far: Dictionary = {"x": 0.0, "y": 10000.0, "z": -5000.0, "alive": true, "t": 0.0}
	_ck(not m.anomaly_scan_candidate(st, far), "a: 5000m beyond 2800 rejected")
	var off: Dictionary = {"x": 1000.0, "y": 10000.0, "z": -1732.0, "alive": true, "t": 0.0}
	# dot = 1732/hypot(1000,1732)=0.866 < 0.90
	_ck(not m.anomaly_scan_candidate(st, off), "a: 30° off-axis (dot 0.866) rejected")
	st["pod_on"] = true
	var pod_far: Dictionary = {"x": 0.0, "y": 10000.0, "z": -11000.0, "alive": true, "t": 0.0}
	_ck(m.anomaly_scan_candidate(st, pod_far), "a: pod cone 11000m within 12000")
	st["pod_on"] = false

func _t_b() -> void:
	var m := AnomalyTutorial.new()
	var st := _st()
	var ev1: Array = m.tutorial_arm(st, "recon")
	_ck(ev1.size() == 2, "b: recon arm emits 2 texts")
	_ck(String(ev1[0].get("text", "")) == "教学 // 3 吊舱下视扫描 · 100% 后自动上传数据"
		and float(ev1[0].get("life", 0.0)) == 3.2 and String(ev1[0].get("color", "")) == "hudAmber",
		"b: recon text 1 verbatim")
	_ck(String(ev1[1].get("text", "")) == "教学 // Tab 锁定 · J 导弹 · H 隐显 HUD · O 观察目标"
		and String(ev1[1].get("color", "")) == "hud",
		"b: recon text 2 verbatim")
	_ck(m.tutorial_arm(st, "recon").is_empty(), "b: recon latched (no re-fire)")
	var ev2: Array = m.tutorial_arm(st, "faf")
	_ck(ev2.size() == 4, "b: faf arm emits 2 texts + radio + target spawn")
	_ck(String(ev2[2].get("callsign", "")) == "僚机" and ev2[2].get("kind") == "radio",
		"b: faf radio line")
	_ck(ev2[3].get("kind") == "tutorial_target_spawn", "b: faf target spawn event")
	var tt: Dictionary = st["tut_target"]
	_ck(float(tt.get("hp", 0.0)) == 4.0 and bool(tt.get("tutorial", false))
		and absf(float(tt["z"]) + 1400.0) < 1e-9, "b: target spec hp4/tutorial/fwd×1400")
	# t>25 离场
	var exit_ev: Array = []
	for _i in 300:
		for e in m.tutorial_tick(st, 0.1):
			exit_ev.append(e)
	_ck(exit_ev.size() == 1 and exit_ev[0].get("kind") == "tutorial_target_exit"
		and String(exit_ev[0].get("reason", "")) == "timeout", "b: timeout exit at t>25")
	_ck(st.get("tut_target", {}).is_empty(), "b: target cleared after exit")

func _t_c() -> void:
	var m := AnomalyTutorial.new()
	var st := _st()
	_ck(not m.is_complete(st, "faf") and not m.is_complete(st, "recon"), "c: incomplete before arm")
	m.tutorial_arm(st, "faf")
	_ck(not m.is_complete(st, "faf"), "c: incomplete while target alive")
	var ev: Array = m.tutorial_kill(st, 4.0)
	_ck(ev.size() == 1 and String(ev[0].get("reason", "")) == "killed", "c: kill → exit killed")
	_ck(m.is_complete(st, "faf"), "c: complete after kill")
	_ck(m.tutorial_arm(st, "faf").is_empty(), "c: faf latched")
	m.tutorial_arm(st, "recon")
	_ck(m.is_complete(st, "recon"), "c: recon complete on latch (no target)")

func _t_d() -> void:
	var run := func() -> String:
		var m := AnomalyTutorial.new()
		var st := _st()
		var log := []
		log.append_array(m.tutorial_arm(st, "recon"))
		log.append_array(m.tutorial_arm(st, "faf"))
		for _i in 100:
			log.append_array(m.update_anomalies(st, DT))
			log.append_array(m.tutorial_tick(st, DT))
		log.append_array(m.tutorial_kill(st, 2.0))
		return str(log)
	_ck(run.call() == run.call(), "d: determinism — identical event sequences")
