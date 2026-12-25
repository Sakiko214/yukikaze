# world_wrap_test.gd — 48 km 世界回绕移植合成测试（无渲染/无引擎时间依赖）。
# 运行（README-godot.md 已验证的调用形态）：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     -s tests/world_wrap_test.gd
# 断言 (a) 越过 +24000 → 全部实体类 −48000 平移（逐类抽样）
#  (b) 屏幕文本（无 x）不产生 NaN（Unit-B3 守卫）
#  (c) ciwsEnts/机场随移；fafRespawn 落重定位机场（非裸 AF_X/AF_Z）
#  (d) fakeEchoes/killMarks 随移 + 过期清理（t>life / t>2）
#  (e) 双次回绕稳定（相对距离不变、计数累加、无 NaN）
#  (f) 回绕后周期距离 ≤ 24000+margin
# 退出码：全过 0，否则 1。
extends SceneTree

const T_L := 48000.0
const HALF := 24000.0
const MARGIN := 1500.0
var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _wrapd(a: float, b: float) -> float:
	var d := a - b
	return d - T_L * round(d / T_L)

func _mk() -> Dictionary:
	return {
		"player": {"x": 24001.0, "y": 10000.0, "z": 1000.0},
		"camera": {"x": 24001.0, "y": 10026.0, "z": 910.0},
		"enemies": [{"id": 1, "x": 25000.0, "y": 9000.0, "z": 2000.0,
			"type": "jam", "alive": true, "dying": 0.0}],
		"friendlies": [{"id": 2, "x": 23500.0, "y": 10000.0, "z": 1500.0}],
		"p_bullets": [{"id": 3, "x": 24500.0, "y": 10000.0, "z": 1200.0}],
		"e_bullets": [{"id": 4, "x": 24500.0, "y": 10000.0, "z": 1200.0}],
		"missiles": [{"id": 5, "x": 24500.0, "y": 10000.0, "z": 1500.0,
			"trail": [[24400.0, 10000.0, 1600.0]]}],
		"flares": [{"id": 6, "x": 24300.0, "y": 10000.0, "z": 1400.0}],
		"parts": [{"id": 7, "x": 24300.0, "y": 10000.0, "z": 1400.0}],
		"texts": [{"str": "world", "x": 24500.0, "y": 9000.0, "z": 1500.0, "life": 1.0},
			{"str": "screen", "life": 1.0}],
		"anomalies": [{"id": 10, "x": 24600.0, "y": 10000.0, "z": 1600.0}],
		"banshee": {"x": 24000.0, "y": 4200.0, "z": 1000.0},
		"bg_banshee": {"x": 24000.0, "y": 4200.0, "z": 30000.0},
		"awacs": {"x": 24000.0, "y": 9000.0, "z": 1000.0},
		"b4": {"x": 24000.0, "y": 9000.0, "z": 1000.0},
		"road_anchor": {"x": 24000.0, "y": 1000.0, "z": 1000.0},
		"airport": {"x": 12200.0, "y": 0.0, "z": -6800.0},
		"sam_sites": [{"id": 11, "x": 12500.0, "y": 0.0, "z": -6400.0}],
		"clouds": [{"x": 10000.0, "y": 6000.0, "z": 5000.0}],
		"sea_clouds": [{"x": 9000.0, "y": 300.0, "z": 4000.0}],
		"ban_pool": [{"id": 12, "x": 24500.0, "y": 9000.0, "z": 1500.0,
			"px": 24400.0, "py": 9000.0, "pz": 1400.0, "life": 10.0, "alive": true}],
		"facilities": [{"id": 13, "x": 12600.0, "y": 0.0, "z": -6700.0}],
		"fac_bullets": [{"id": 14, "x": 12600.0, "y": 0.0, "z": -6700.0}],
		"ciws_ents": [{"id": 15, "x": 12300.0, "y": 0.0, "z": -6750.0}],
		"fake_echoes": [{"id": 9, "x": 25000.0, "y": 10000.0, "z": 1500.0,
			"t": 0.0, "life": 10.0, "alive": true}],
		"kill_marks": [{"id": 8, "x": 25000.0, "y": 9000.0, "z": 1500.0, "t": 0.0}],
	}

func _sample_pairs(st: Dictionary) -> Array:
	# [name, get_x(), get_z()] 逐类抽样（回绕平移核对用）
	var p: Dictionary = st["player"]
	return [
		["player", p["x"], p["z"]],
		["enemies", st["enemies"][0]["x"], st["enemies"][0]["z"]],
		["friendlies", st["friendlies"][0]["x"], st["friendlies"][0]["z"]],
		["p_bullets", st["p_bullets"][0]["x"], st["p_bullets"][0]["z"]],
		["e_bullets", st["e_bullets"][0]["x"], st["e_bullets"][0]["z"]],
		["missiles", st["missiles"][0]["x"], st["missiles"][0]["z"]],
		["missile_trail", st["missiles"][0]["trail"][0][0], st["missiles"][0]["trail"][0][2]],
		["flares", st["flares"][0]["x"], st["flares"][0]["z"]],
		["parts", st["parts"][0]["x"], st["parts"][0]["z"]],
		["texts_world", st["texts"][0]["x"], st["texts"][0]["z"]],
		["anomalies", st["anomalies"][0]["x"], st["anomalies"][0]["z"]],
		["banshee", st["banshee"]["x"], st["banshee"]["z"]],
		["bg_banshee", st["bg_banshee"]["x"], st["bg_banshee"]["z"]],
		["awacs", st["awacs"]["x"], st["awacs"]["z"]],
		["b4", st["b4"]["x"], st["b4"]["z"]],
		["road_anchor", st["road_anchor"]["x"], st["road_anchor"]["z"]],
		["airport", st["airport"]["x"], st["airport"]["z"]],
		["sam_sites", st["sam_sites"][0]["x"], st["sam_sites"][0]["z"]],
		["clouds", st["clouds"][0]["x"], st["clouds"][0]["z"]],
		["sea_clouds", st["sea_clouds"][0]["x"], st["sea_clouds"][0]["z"]],
		["ban_pool", st["ban_pool"][0]["x"], st["ban_pool"][0]["z"]],
		["ban_pool_px", st["ban_pool"][0]["px"], st["ban_pool"][0]["pz"]],
		["facilities", st["facilities"][0]["x"], st["facilities"][0]["z"]],
		["fac_bullets", st["fac_bullets"][0]["x"], st["fac_bullets"][0]["z"]],
		["ciws_ents", st["ciws_ents"][0]["x"], st["ciws_ents"][0]["z"]],
		["fake_echoes", st["fake_echoes"][0]["x"], st["fake_echoes"][0]["z"]],
		["kill_marks", st["kill_marks"][0]["x"], st["kill_marks"][0]["z"]],
	]

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	_t_f()
	print("world_wrap_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _t_a() -> void:
	var w = WorldWrap.new()
	var st := _mk()
	var before := {}
	for pair in _sample_pairs(st):
		before[pair[0]] = [float(pair[1]), float(pair[2])]
	var ev: Array = w.wrap_world(st)
	_ck(ev.size() == 1 and ev[0].get("kind") == "world_shifted", "a: world_shifted event")
	_ck(absf(float(st["player"]["x"]) - (-23999.0)) < 1e-6, "a: player wrapped to -23999")
	_ck(int(w.wrap_count) == 1 and absf(float(w.last_dx) + 48000.0) < 1e-6,
		"a: wrap count/dx recorded")
	var bad := 0
	for pair in _sample_pairs(st):
		var b: Array = before[pair[0]]
		if absf(float(pair[1]) - (b[0] - 48000.0)) > 1e-6 or absf(float(pair[2]) - (b[1])) > 1e-6:
			bad += 1
			print("  shift mismatch: ", pair[0], " ", pair[1], " vs ", b[0] - 48000.0)
	_ck(bad == 0, "a: all classes shifted by -48000 in x (bad %d)" % bad)

func _t_b() -> void:
	var w = WorldWrap.new()
	var st := _mk()
	w.wrap_world(st)
	var screen_text: Dictionary = st["texts"][1]
	_ck(not screen_text.has("x"), "b: screen text untouched (no NaN x)")
	_ck(str(screen_text.get("x", "none")) == "none", "b: screen text x absent")

func _t_c() -> void:
	var w = WorldWrap.new()
	var st := _mk()
	w.wrap_world(st)
	_ck(absf(float(st["ciws_ents"][0]["x"]) - (12300.0 - 48000.0)) < 1e-6,
		"c: ciws ents shifted with wrap")
	_ck(absf(float(st["airport"]["x"]) - (12200.0 - 48000.0)) < 1e-6,
		"c: airport relocated")
	var ev: Array = w.faf_respawn(st)
	var pl: Dictionary = st["player"]
	_ck(ev.size() == 1 and ev[0].get("kind") == "respawned", "c: respawn event")
	_ck(absf(float(pl["x"]) - float(st["airport"]["x"])) < 1e-6,
		"c: respawn at relocated airport x")
	_ck(absf(float(pl["z"]) - (float(st["airport"]["z"]) + 650.0)) < 1e-6,
		"c: respawn z = airport.z + 650")
	_ck(absf(float(pl["x"]) - 12200.0) > 1.0, "c: not raw AF_X")

func _t_d() -> void:
	var w = WorldWrap.new()
	var st := _mk()
	w.wrap_world(st)
	_ck(absf(float(st["fake_echoes"][0]["x"]) - (25000.0 - 48000.0)) < 1e-6,
		"d: fake echoes shifted")
	_ck(absf(float(st["kill_marks"][0]["x"]) - (25000.0 - 48000.0)) < 1e-6,
		"d: kill marks shifted")
	# 过期清理
	st["fake_echoes"][0]["t"] = 11.0   # > life 10
	st["kill_marks"][0]["t"] = 2.5     # > 2
	var ev: Array = w.prune_expired(st)
	_ck(st["fake_echoes"].size() == 0, "d: expired fake echo pruned")
	_ck(st["kill_marks"].size() == 0, "d: expired kill mark pruned")
	_ck(ev.size() == 2, "d: prune events emitted")
	# 未过期不删
	st["fake_echoes"] = [{"id": 9, "x": 0.0, "y": 0.0, "z": 0.0, "t": 0.0, "life": 10.0, "alive": true}]
	st["kill_marks"] = [{"id": 8, "x": 0.0, "y": 0.0, "z": 0.0, "t": 1.0}]
	w.prune_expired(st)
	_ck(st["fake_echoes"].size() == 1 and st["kill_marks"].size() == 1, "d: live entries kept")

func _t_e() -> void:
	var w = WorldWrap.new()
	var st := _mk()
	var rel0 := float(st["enemies"][0]["x"]) - float(st["player"]["x"])
	w.wrap_world(st)
	var rel1 := float(st["enemies"][0]["x"]) - float(st["player"]["x"])
	_ck(absf(rel1 - rel0) < 1e-6, "e: relative distance preserved after wrap 1")
	st["player"]["x"] = 24001.0
	st["camera"]["x"] = 24001.0
	var rel_mid := float(st["enemies"][0]["x"]) - float(st["player"]["x"])
	w.wrap_world(st)
	var rel2 := float(st["enemies"][0]["x"]) - float(st["player"]["x"])
	_ck(absf(rel2 - rel_mid) < 1e-6, "e: relative distance preserved across wrap 2")
	_ck(int(w.wrap_count) == 2, "e: double wrap counted")
	var nan := false
	for pair in _sample_pairs(st):
		if is_nan(float(pair[1])) or is_nan(float(pair[2])):
			nan = true
	_ck(not nan, "e: no NaN after double wrap")

func _t_f() -> void:
	var w = WorldWrap.new()
	var st := _mk()
	w.wrap_world(st)
	var pl: Dictionary = st["player"]
	var worst := 0.0
	for pair in _sample_pairs(st):
		var d := absf(_wrapd(float(pair[1]), float(pl["x"])))
		if d > worst:
			worst = d
	_ck(worst <= HALF + MARGIN, "f: periodic distance ≤ 24000+margin (worst %.0f)" % worst)
	var dz := absf(_wrapd(float(pl["z"]), 1000.0))
	_ck(dz <= MARGIN, "f: z band bounded")
