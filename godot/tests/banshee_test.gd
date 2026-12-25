# banshee_test.gd — 班西女妖移植合成测试（无渲染/无引擎时间依赖）。
# 运行（README-godot.md 已验证的调用形态）：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     -s tests/banshee_test.gd
# 断言 (a) 部位表注册（36 部位/半径/类别/炮塔 6）+ 生成放置规则
#  (b) 部位命中球 → hp 递减 → destroyed；毁后不再命中
#  (c) 全部位毁 / 整船 hp 尽 → dying 3.2s → banshee_finished + score
#  (d) flak 炮对玩家：射程内爆发、提前量合成、相位节奏 1.2/0.8、射程外空弹
#  (e) 背景女妖环境更新（42 m/s、返航转向、无对玩家战斗、单次生成）
#  (f) announce 事件每次生成恰一条、更新不重发
#  附：CIWS 曳光池上限 1600 trim + ciws_hit 伤害路径
# 退出码：全过 0，否则 1。
extends SceneTree

const DT := 0.05
var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _terr(_x: float, _z: float) -> float:
	return 0.0

func _state() -> Dictionary:
	return {"player": {"x": 0.0, "y": 10500.0, "z": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0},
		"missiles": [], "enemies": [], "score": 0.0,
		"terrain_height_fn": Callable(self, "_terr")}

func _new_sys(seed_v: int) -> BansheeSystem:
	var s := BansheeSystem.new()
	s.seed_rng(seed_v)
	return s

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	_t_f()
	_t_g()
	print("banshee_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _t_a() -> void:
	var s := _new_sys(7)
	var st := _state()
	var ev: Array = s.spawn_banshee(st, 1)
	var e: Dictionary = s.current
	_ck(e.get("type") == "banshee" and bool(e.get("huge", false)), "a: huge banshee entity")
	_ck(absf(float(e["y"]) - 4200.0) <= 200.0, "a: cruise alt 4200±200")
	_ck(absf(float(e["z"]) - (-16000.0)) < 1e-6, "a: z = player.z - 16000")
	_ck(absf(float(e["x"])) <= 700.0, "a: x within ±700 of player")
	_ck(float(e["hp"]) == 800.0 and float(e["score"]) == 9000.0, "a: hp/score n=1")
	var parts: Array = e["parts"]
	_ck(parts.size() == 36, "a: 36 parts (8 eng + 6 hull/core/tail + 22 wing), got %d" % parts.size())
	var eng := parts.filter(func(p): return int(p["cat"]) == 2)
	_ck(eng.size() == 8 and eng.all(func(p): return int(p["r"]) == 250),
		"a: 8 engine parts r250 cat2")
	var core: Dictionary = {}
	for p in parts:
		if int(p["cat"]) == 3:
			core = p
	_ck(int(core.get("r", 0)) == 330, "a: core part r330 cat3")
	var wing_hit := parts.any(func(p): return absf(float(p["ox"]) - 2500.0) < 1e-6 and int(p["r"]) == 700 and int(p["cat"]) == 1)
	_ck(wing_hit, "a: upper wing stop ±2500 r700 cat1")
	_ck(BansheeSystem.BAN_TURRETS.size() == 6, "a: 6 turrets")

func _t_b() -> void:
	var s := _new_sys(11)
	var st := _state()
	s.spawn_banshee(st, 1)
	var e: Dictionary = s.current
	var base := Vector3(float(e["x"]), float(e["y"]), float(e["z"]))
	# 取孤立发动机点（-7650,40,-3450）：邻近部位球均不覆盖，毁后不再命中
	var pt := base + Vector3(-7650.0, 40.0, -3450.0) * 1.5
	_ck(s.part_category_at(pt) == 2, "b: engine hit sphere cat2")
	var hp0 := 0.0
	for p in e["parts"]:
		if int(p["cat"]) == 2 and absf(float(p["ox"]) + 7650.0) < 1e-6:
			hp0 = float(p["hp"])
	_ck(absf(hp0 - 120.0) < 1e-6, "b: engine part hp = 60×2 = 120")
	_ck(s.apply_part_damage(pt, 1.0) == 2, "b: gun hit returns cat")
	var hp1 := 0.0
	var dep := {}
	for p in e["parts"]:
		if int(p["cat"]) == 2 and absf(float(p["ox"]) + 7650.0) < 1e-6:
			hp1 = float(p["hp"])
			dep = p
	_ck(absf(hp1 - 118.0) < 1e-6, "b: part hp -= 1×2 (118)")
	_ck(float(e["hp"]) == 798.0, "b: hull hp -= cat (798)")
	# 导弹级伤害直至 destroyed
	var guard := 0
	while not bool(dep["destroyed"]) and guard < 50:
		s.apply_part_damage(pt, 30.0)
		guard += 1
	_ck(bool(dep["destroyed"]), "b: destroyed flag at hp<=0")
	_ck(s.part_category_at(pt) == 0, "b: destroyed part no longer registers")

func _t_c() -> void:
	# 全部位毁 → finish
	var s := _new_sys(3)
	var st := _state()
	s.spawn_banshee(st, 1)
	var e: Dictionary = s.current
	e["hp"] = 1.0e9   # 隔离全部位路径（避免 hull-hp 先触发）
	var base := Vector3(float(e["x"]), float(e["y"]), float(e["z"]))
	var reached := 0
	for p in e["parts"]:
		var oc := Vector3(float(p["ox"]), float(p["oy"]), float(p["oz"])) * 1.5
		if oc.length() > 14500.0:
			continue   # 外翼梢在 hull 球外不可命中（上游同门）
		reached += 1
		s.apply_part_damage(base + oc, 1.0e6)
	# 36 部位中 8 个外翼梢（upper 9500/12500、lower 10200、mid 7800 各 ±）×1.5 超 hull 球
	_ck(reached == 28, "c: 28 reachable parts (got %d)" % reached)
	_ck(float(e["dying"]) > 0.0, "c: all-reachable-parts-dead triggers dying")
	var fin: Array = []
	for _i in 40:
		for ev in s.update_banshee(st, 0.1):
			if ev.get("kind") == "banshee_finished":
				fin = [ev]
		if not fin.is_empty():
			break
	_ck(not fin.is_empty(), "c: finished event emitted")
	_ck(not fin.is_empty() and not bool(e["alive"]), "c: alive false after finish")
	_ck(float(st["score"]) == 9000.0, "c: score += 9000 into state")
	# hull-hp 路径
	var s2 := _new_sys(5)
	var st2 := _state()
	s2.spawn_banshee(st2, 1)
	var e2: Dictionary = s2.current
	var base2 := Vector3(float(e2["x"]), float(e2["y"]), float(e2["z"]))
	# +Z 400 偏移：仍落在核心部位球(r507)内、退出前 hull 球(r792)→ 每击 cat3
	var core_pt := base2 + Vector3(0.0, 700.0, 3000.0) * 1.5 + Vector3(0.0, 0.0, 400.0)
	_ck(s2.part_category_at(core_pt) == 3, "c: core-only point cat3")
	# 整船 hp 尽 = 累计部位伤害（Σ 可达部位 hp ≈ 2640 ≥ 800）：逐部位中心连击
	var guard := 0
	for p in e2["parts"]:
		var oc := Vector3(float(p["ox"]), float(p["oy"]), float(p["oz"])) * 1.5
		if oc.length() > 14500.0:
			continue
		for _k in 4:
			s2.apply_part_damage(base2 + oc, 30.0)
			guard += 1
			if float(e2["dying"]) > 0.0:
				break
		if float(e2["dying"]) > 0.0:
			break
	_ck(float(e2["hp"]) <= 0.0 and float(e2["dying"]) > 0.0,
		"c: hp-exhaust triggers dying (hp %.0f guard %d)" % [float(e2["hp"]), guard])
	var fin2 := false
	for _i in 40:
		for ev in s2.update_banshee(st2, 0.1):
			if ev.get("kind") == "banshee_finished":
				fin2 = true
	_ck(fin2, "c: hp-path finishes")

func _t_d() -> void:
	var s := _new_sys(13)
	var st := _state()
	s.spawn_banshee(st, 1)
	var e: Dictionary = s.current
	# 玩家置于 -Z 3000m（射程内、静止）
	st["player"] = {"x": float(e["x"]), "y": float(e["y"]) - 200.0,
		"z": float(e["z"]) - 3000.0, "vx": 100.0, "vy": 0.0, "vz": 0.0}
	var burst_times: Array = []
	var mean_vel_ok := true
	var t := 0.0
	for _i in 160:
		t += DT
		for ev in s.update_banshee(st, DT):
			if ev.get("kind") == "flak_burst" and (ev["bullets"] as Array).size() > 0:
				burst_times.append(t)
				var sum := Vector3.ZERO
				var n := 0
				for b in ev["bullets"]:
					sum += Vector3(float(b["vx"]), float(b["vy"]), float(b["vz"]))
					n += 1
				var mv: Vector3 = sum / float(n)
				# 期望均值 = mean_turret(dir_t×700 + player.v×lead_t)（炮位偏移计入）
				var plr := Vector3(float(st["player"]["x"]), float(st["player"]["y"]),
					float(st["player"]["z"]))
				var epos := Vector3(float(e["x"]), float(e["y"]), float(e["z"]))
				var acc := Vector3.ZERO
				var cnt := 0
				for tr in BansheeSystem.BAN_TURRETS:
					var tp := epos + Vector3(float(tr[0]), float(tr[1]), float(tr[2]))
					var dvv := plr - tp
					var dd := maxf(dvv.length(), 1.0)
					if dd > 11000.0:
						continue
					acc += dvv.normalized() * 700.0 + Vector3(100.0, 0.0, 0.0) * (dd / 700.0 * 0.6)
					cnt += 1
				var want := acc / float(cnt)
				if (mv - want).length() > 40.0:
					mean_vel_ok = false
	_ck(burst_times.size() >= 3, "d: flak bursts in range (got %d)" % burst_times.size())
	_ck(mean_vel_ok, "d: bullet velocity = dir×700 + player.v×lead")
	# 相位节奏：ph1 间隔 1.2
	var gaps := []
	for i in range(1, burst_times.size()):
		gaps.append(burst_times[i] - burst_times[i - 1])
	_ck(gaps.size() > 0 and absf(float(gaps[0]) - 1.2) <= 0.1,
			"d: ph1 cadence 1.2s (got %.2f)" % (float(gaps[0]) if gaps.size() else -1.0))
	# ph3 节奏 0.8（fireT 归零对齐首个爆发）
	e["hp"] = float(e["maxHp"]) * 0.2
	e["fireT"] = 0.0
	var b2: Array = []
	t = 0.0
	for _i in 200:
		t += DT
		for ev in s.update_banshee(st, DT):
			if ev.get("kind") == "flak_burst" and (ev["bullets"] as Array).size() > 0:
				b2.append(t)
	var gaps2 := []
	for i in range(1, b2.size()):
		gaps2.append(b2[i] - b2[i - 1])
	_ck(gaps2.size() >= 2 and absf(float(gaps2[0]) - 0.8) <= 0.1,
			"d: ph3 cadence 0.8s (got %s)" % str(gaps2.slice(0, 2)))
	# 射程外：空弹
	var s2 := _new_sys(17)
	var st2 := _state()
	s2.spawn_banshee(st2, 1)
	var e2: Dictionary = s2.current
	st2["player"] = {"x": float(e2["x"]), "y": float(e2["y"]),
		"z": float(e2["z"]) - 16000.0, "vx": 0.0, "vy": 0.0, "vz": 0.0}
	var any_bullets := false
	for _i in 120:
		for ev in s2.update_banshee(st2, DT):
			if ev.get("kind") == "flak_burst" and (ev["bullets"] as Array).size() > 0:
				any_bullets = true
	_ck(not any_bullets, "d: out of 11km range → no flak bullets")

func _t_e() -> void:
	var s := _new_sys(19)
	var st := _state()
	st["player"] = {"x": 0.0, "y": 10500.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0}
	var ev0: Array = s.spawn_bg_banshee(st)
	_ck(ev0.size() == 1 and ev0[0].get("kind") == "bg_banshee_spawned", "e: bg spawn once")
	_ck(s.spawn_bg_banshee(st).is_empty(), "e: second spawn no-op")
	st["bg_x"] = 0.0
	var p0 := Vector3(float(s.bg["x"]), 0.0, float(s.bg["z"]))
	var t := 0.0
	var flak := false
	for _i in 40:
		t += DT
		for ev in s.update_bg(st, DT):
			if ev.get("kind") == "flak_burst":
				flak = true
	var p1 := Vector3(float(s.bg["x"]), 0.0, float(s.bg["z"]))
	_ck(p0.distance_to(p1) > 42.0 * t * 0.8, "e: bg cruises ~42 m/s")
	_ck(not flak, "e: bg ambient — no combat vs player")
	# 返航转向：超出 30km 半径
	s.bg["x"] = 40000.0
	s.bg["z"] = 0.0
	s.update_bg(st, DT)
	# 返航检查在移动之后执行 → bdz 含一步移动残量；容差 1e-2 弧度的 ±π/2 指向玩家
	_ck(absf(float(s.bg["yaw"]) + PI / 2.0) < 1e-2, "e: turn-back yaw toward player")

func _t_f() -> void:
	var s := _new_sys(23)
	var st := _state()
	var ev1: Array = s.spawn_banshee(st, 1)
	var ann: Array = ev1.filter(func(e): return e.get("kind") == "announce")
	_ck(ann.size() == 1, "f: exactly one announce per spawn")
	_ck(ann.size() == 1 and ann[0].get("text") == BansheeSystem.ANNOUNCE_TEXT
		and float(ann[0].get("duration", 0.0)) == 3.0, "f: announce text/duration")
	var t := 0.0
	var ann2 := 0
	for _i in 80:
		t += DT
		for ev in s.update_banshee(st, DT):
			if ev.get("kind") == "announce":
				ann2 += 1
	_ck(ann2 == 0, "f: update never re-announces")
	var ev2: Array = s.spawn_banshee(st, 2)
	_ck(ev2.filter(func(e): return e.get("kind") == "announce").size() == 1,
		"f: announce once per spawn (2nd)")

func _t_g() -> void:
	# CIWS 曳光池上限 trim + ciws_hit 伤害
	var s := _new_sys(29)
	for i in 1700:
		s.ban_pool.append({"x": 0.0, "y": 0.0, "z": 0.0, "px": 0.0, "py": 0.0, "pz": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "t": 0.0, "life": 10.0,
			"alive": true, "dmg": 2.0, "tgt": 1})
	var ev: Array = s.update_ban_bullets(DT, [])
	_ck(s.ban_pool.size() == 1600, "g: pool trimmed to 1600 (got %d)" % s.ban_pool.size())
	# ciws_hit：目标 hp 递减
	s.ban_pool.clear()
	s.ban_pool.append({"x": 0.0, "y": 0.0, "z": 0.0, "px": 0.0, "py": 0.0, "pz": 0.0,
		"vx": 0.0, "vy": 0.0, "vz": 0.0, "t": 0.0, "life": 10.0,
		"alive": true, "dmg": 2.0, "tgt": 42})
	var tgt := {"id": 42, "x": 0.0, "y": 0.0, "z": 0.0, "hp": 50.0,
		"alive": true, "r": 30.0}
	var hits: Array = []
	for e in s.update_ban_bullets(DT, [tgt]):
		if e.get("kind") == "ciws_hit":
			hits.append(e)
	_ck(hits.size() == 1 and float(tgt["hp"]) == 48.0, "g: ciws hit dmg 2 → hp 48")
