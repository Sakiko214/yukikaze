# hud_data_test.gd — P2b-U2：HudData.build_hud_data 合成状态断言（SceneTree 形态，无渲染依赖）。
# 运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/hud_data_test.gd
# 断言 (a) 空状态→合法空快照  (b) 5 合成敌机→5 接触且 rel 字段手算核对
#  (c) uplink 字符串 vs link 对象（B2 契约）  (d) log 过滤（world 跳过/过期丢弃/cap 3/life 钳制）
#  (e) 同输入两次→同输出（无 jitter 状态）
# 退出码：全过 0，否则 1；观察值打印在 stdout 供记录。
extends SceneTree

const HudDataS := preload("res://scripts/hud/hud_data.gd")

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	print("hud_data_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _t_a() -> void:
	# (a) 空状态：不崩溃 + 零值形态
	var D: Dictionary = HudDataS.build_hud_data({})
	_ck(D.radar is Dictionary, "a1: radar 应为对象")
	_ck((D.radar as Dictionary).faf is Array and (D.radar as Dictionary).faf.size() == 0, "a2: faf 空")
	_ck((D.radar as Dictionary).jam.size() == 0, "a3: jam 空")
	_ck((D.radar as Dictionary).boss == null, "a4: boss null")
	_ck((D.radar as Dictionary).tgt == null, "a5: tgt null")
	_ck((D.radar as Dictionary).facs.size() == 0 and (D.radar as Dictionary).fakes.size() == 0, "a6: facs/fakes 空")
	_ck(D.lock == null, "a7: lock null")
	_ck(D.pod == null, "a8: pod null")
	_ck(D.mslWarn == null, "a9: mslWarn null")
	_ck(D.log is Array and D.log.size() == 0, "a10: log 空")
	_ck((D.tgtCam as Dictionary).on == false, "a11: tgtCam.on false")
	_ck(D.warn == "none", "a12: warn none")
	_ck(D.uplink == "idle", "a13: uplink 默认 idle")
	_ck(D.link is Dictionary, "a14: link 始终为对象")
	_ck(D.hp == 0.0 and D.shd == 0.0, "a15: 空状态 hp/shd 0（除零守卫）")
	_ck(D.flares == 128 and D.mslMax == 12, "a16: 常数形态")
	print("observed a: empty-state heading=", D.heading, " warn=", D.warn)

func _t_b() -> void:
	# (b) 5 个 ai='jam' 活敌机 → jam 接触 5 条；rel/range/bearing 手算核对
	var px := 100.0
	var pz := 200.0
	var fw := { "x": 1.0, "y": 0.0, "z": 0.0 }        # 前向 +X → yaw=atan2(1,0)=PI/2
	var yaw := atan2(fw.x, fw.z)
	var fc := cos(yaw)
	var fs := sin(yaw)
	var enemies: Array = []
	var expect: Array = []
	for i in range(5):
		var ex := 100.0 + 300.0 * (i + 1)
		var ez := 200.0 + (-1.0) ** i * 400.0
		enemies.append({ "alive": true, "dying": 0.0, "ai": "jam", "special": false, "x": ex, "y": 10000.0, "z": ez })
		var dx := ex - px
		var dz := ez - pz
		expect.push_back({ "dx": dz * fs - dx * fc, "dz": dx * fs + dz * fc })
	var D: Dictionary = HudDataS.build_hud_data({
		"player": { "x": px, "y": 10000.0, "z": pz, "forward": fw },
		"enemies": enemies,
	})
	var jam: Array = D.radar.jam
	_ck(jam.size() == 5, "b1: 5 敌机 → 5 接触 (got %d)" % jam.size())
	_ck(D.radar.jamN == 5, "b2: jamN 5 (got %d)" % D.radar.jamN)
	var worst := 0.0
	for i in range(5):
		var c: Dictionary = jam[i]
		var e: Dictionary = expect[i]
		worst = max(worst, abs(float(c.dx) - float(e.dx)))
		worst = max(worst, abs(float(c.dz) - float(e.dz)))
		var wr: float = sqrt(pow(float(ex_w(enemies, i, px)), 2.0) + pow(float(ez_w(enemies, i, pz)), 2.0))
		worst = max(worst, abs(float(c.range) - wr))
		var wb: float = atan2(float(e.dx), float(e.dz))
		var db: float = abs(fposmod(float(c.bearing) - wb + PI, TAU) - PI)
		worst = max(worst, db)
	_ck(worst < 1e-9, "b3: rel/range/bearing 手算核对 max delta " + str(worst))
	print("observed b: contacts=" + str(jam.size()) + " worst_delta=" + str(worst) +
		" first_contact dx=" + str(float(jam[0].dx)) + " dz=" + str(float(jam[0].dz)) +
		" range=" + str(float(jam[0].range)) + " bearing=" + str(float(jam[0].bearing)))
	# 排除规则：dying>0 与 !alive 不入接触
	enemies[0]["dying"] = 1.0
	enemies[1]["alive"] = false
	var D2: Dictionary = HudDataS.build_hud_data({
		"player": { "x": px, "y": 10000.0, "z": pz, "forward": fw },
		"enemies": enemies,
	})
	_ck(D2.radar.jam.size() == 3, "b4: dying/非活排除后 3 接触 (got %d)" % D2.radar.jam.size())

func ex_w(enemies: Array, i: int, px: float) -> float:
	return float(enemies[i].x) - px

func ez_w(enemies: Array, i: int, pz: float) -> float:
	return float(enemies[i].z) - pz

func _t_c() -> void:
	# (c) B2 契约：uplink 字符串 + link 对象，永不合并
	var D: Dictionary = HudDataS.build_hud_data({
		"uplink": "uploading",
		"link": { "state": "BUFFER", "sig": 0.4, "node": "AWACS", "dB4": 12.0, "dAwacs": 900.0,
			"lostT": 0.0, "jammed": true },
		"b4_ent": { "active": true },
	})
	_ck(typeof(D.uplink) == TYPE_STRING and D.uplink == "uploading", "c1: uplink 为字符串 'uploading'")
	_ck(D.link is Dictionary, "c2: link 为对象")
	var L: Dictionary = D.link
	_ck(L.get("state") == "BUFFER" and float(L.get("dB4")) == 12.0 and bool(L.get("jammed")) == true, "c3: link 字段镜像")
	_ck(bool(L.get("b4Active")) == true, "c4: b4Active 来自 b4_ent")
	_ck(D.buffer == 0.0, "c5: buffer 默认")
	print("observed c: uplink=", D.uplink, " link=", str(L))

func _t_d() -> void:
	# (d) log 过滤：world-anchored 跳过；life<=0 过期丢弃；cap 3（新优先）；life 钳制 0..1
	var texts: Array = [
		{ "str": "old-1", "life": 0.9, "warn": false, "world": false },
		{ "str": "old-2", "life": 0.8, "warn": false, "world": false },
		{ "str": "old-3", "life": 0.7, "warn": true, "world": false },
		{ "str": "new-1", "life": 0.5, "warn": true, "world": false },
		{ "str": "new-2", "life": 1.7, "warn": false, "world": false },
		{ "str": "world-anchored", "life": 0.6, "warn": false, "world": true },
		{ "str": "expired", "life": -0.2, "warn": false, "world": false },
	]
	var D: Dictionary = HudDataS.build_hud_data({ "texts": texts })
	var log: Array = D.log
	_ck(log.size() == 3, "d1: cap 3 (got %d)" % log.size())
	_ck(String(log[0].text) == "new-2", "d2: 最新优先 (got %s)" % String(log[0].text))
	_ck(String(log[1].text) == "new-1" and String(log[2].text) == "old-3", "d3: 旧条目按 cap 丢弃 (got %s,%s)" % [String(log[1].text), String(log[2].text)])
	_ck(abs(float(log[0].life) - 1.0) < 1e-12, "d4: life 1.7 钳制到 1.0 (got %s)" % str(log[0].life))
	var has_expired := false
	for l_v in log:
		if String(l_v.text) == "expired" or String(l_v.text) == "world-anchored" or String(l_v.text) == "old-1" or String(l_v.text) == "old-2":
			has_expired = true
	_ck(not has_expired, "d5: 过期/world/cap 外条目不在 log")
	_ck(bool(log[1].warn) == true and bool(log[2].warn) == true, "d6: warn 标志透传")
	print("observed d: log=", str(log))

func _t_e() -> void:
	# (e) 同输入两次 → 同输出（无 jitter：interf=0 且 jam_glitch=0；池复用不破坏值相等）
	var state: Dictionary = {
		"player": { "x": 0.0, "y": 10000.0, "z": 0.0, "forward": { "x": 0.0, "y": 0.0, "z": -1.0 },
			"hp": 80.0, "hpMax": 100.0, "shield": 30.0, "shieldMax": 50.0, "speed": 320.0,
			"msl": 5, "scanDone": 3 },
		"enemies": [
			{ "alive": true, "dying": 0.0, "ai": "jam", "x": 500.0, "y": 10000.0, "z": -800.0 },
			{ "alive": true, "dying": 0.0, "ai": "jam", "special": true, "x": -900.0, "y": 9800.0, "z": 400.0 },
		],
		"friendlies": [ { "alive": true, "x": 100.0, "y": 10000.0, "z": 100.0 } ],
		"missiles": [ { "hostile": true, "alive": true, "x": 200.0, "y": 10000.0, "z": -300.0 } ],
		"msl_target": { "alive": true, "type": "delta", "ai": "jam", "x": 1200.0, "y": 10000.0, "z": -2400.0, "hp": 40.0, "maxHp": 100.0 },
		"lock_t": 1.0,
		"pod": { "on": true, "cam": true, "fov": 28.0, "pitch": -1.25 },
		"texts": [ { "str": "t1", "life": 0.5, "warn": true, "world": false } ],
		"uplink": "slow",
		"link": { "state": "BUFFER", "sig": 0.2 },
		"relay": { "dist": 6300.0, "bearing": 1.2 },
		"env": { "interf": 0.0, "emp": 0.0 },
		"jam_glitch": 0.0,
		"mission_t": 250.0,
		"score": 42.0,
	}
	var s1: String = JSON.stringify(HudDataS.build_hud_data(state))
	var s2: String = JSON.stringify(HudDataS.build_hud_data(state))
	_ck(s1 == s2, "e1: 同输入两次输出应相同")
	var D: Dictionary = HudDataS.build_hud_data(state)
	_ck(D.warn == "missile", "e2: 来袭导弹优先 warn (got %s)" % D.warn)
	_ck(D.mslWarn != null and abs(float(D.mslWarn.dist) - sqrt(200.0 * 200.0 + 300.0 * 300.0)) < 1e-9, "e3: mslWarn.dist 手算核对")
	_ck(D.lock != null and abs(float(D.lock.dist) - sqrt(1200.0 * 1200.0 + 2400.0 * 2400.0)) < 1e-9, "e4: lock.dist 手算核对")
	_ck(D.lock.get("type") == "JAM 机体" or D.lock.get("type") == "JAM", "e5: lock.type 形态 (got %s)" % String(D.lock.get("type")))
	_ck(D.pod != null and float(D.pod.fov) == 28.0, "e6: pod 块透传")
	# 上游平价：ai='jam' 且 special 的敌机被 push 两次（jam 分支 + special 分支）；jamN 只计 ai='jam'
	_ck(D.radar.jam.size() == 3, "e7: jam 接触=3（special 双推平价）(got %d)" % D.radar.jam.size())
	_ck(D.radar.jamN == 2, "e8: jamN 只计 ai=jam (got %d)" % D.radar.jamN)
	_ck(D.radar.faf.size() == 1 and D.radar.fafN == 1, "e9: faf 接触")
	_ck(D.tgtCam.on == false, "e10: 未注入 tgt_cam → on false")
	print("observed e: determinism ok; warn=", D.warn, " lock.type=", String(D.lock.get("type")))