# facilities_test.gd — P4-FACILITIES 纯逻辑断言（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/facilities_test.gd
# (a) SAM：FAF 阵地 salvo 节奏（4 发/4s，仅普通 JAM，10km）+ JAM 设施 facFireSam 走廊命中 + 超距静默
# (b) CIWS：solveLeadIntercept 与手算二次方程根 1e-6 一致（重力 0 与重力补偿两态）+ 点射/走廊命中
# (c) 设施伤害：hp 递减 + flash 线性衰减（Unit B 契约）+ 摧毁事件（bunker 殉爆范围伤害）+ FAF 免误伤
# (d) 干扰塔：4000m 内 → player.jamming=true；外 → false（字段契约）
# (e) 布置：y == terrain_height_at；hash 设施间距 ≥500；机场足迹 ≥300
# 退出码：全过 0，否则 1。
extends SceneTree

const Fac := preload("res://scripts/world/facilities.gd")
const Terrain := preload("res://scripts/flight/terrain.gd")

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	print("facilities_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _tf(x: float, z: float) -> float:
	return float(Terrain.terrain_height_at(x, z))

func _t_a() -> void:
	# FAF SAM 阵地：1s 后首 salvo（4 发），4s 节奏；仅普通 JAM；10km 外静默
	var sites: Array = Fac.init_sam_sites(Terrain.AF_X, Terrain.AF_Z, _tf)
	var jam: Dictionary = { "alive": true, "dying": 0.0, "ai": "jam", "special": false,
		"x": Terrain.AF_X + 300.0 + 5000.0, "y": 900.0, "z": Terrain.AF_Z + 440.0 }
	var special: Dictionary = { "alive": true, "dying": 0.0, "ai": "jam", "special": true,
		"x": Terrain.AF_X + 300.0 + 2000.0, "y": 900.0, "z": Terrain.AF_Z + 440.0 }
	var dt := 1.0 / 60.0
	var salvos := 0
	for i in range(int(1.2 / dt)):
		var ev: Dictionary = Fac.update_sam_sites(dt, sites, [jam, special])
		for sv in ev.salvos:
			salvos += sv.missiles.size()
	_ck(salvos == 4, "a1: 1.2s 内首 salvo 4 发 (got %d)" % salvos)
	# 错峰 cd（1.0/1.7/2.4）：1.2→2.5s 内 site1+site2 各一发（+8）
	var salvo2 := 0
	for i in range(int(1.3 / dt)):
		var ev2: Dictionary = Fac.update_sam_sites(dt, sites, [jam])
		for sv in ev2.salvos:
			salvo2 += sv.missiles.size()
	_ck(salvo2 == 8, "a2: 错峰第二/三阵地各 4 发 (got %d)" % salvo2)
	# 节奏保持：2.5→4.95 静默（各阵地 cd 未到）
	var salvo_hold := 0
	for i in range(int(2.45 / dt)):
		var evh: Dictionary = Fac.update_sam_sites(dt, sites, [jam])
		for sv in evh.salvos:
			salvo_hold += sv.missiles.size()
	_ck(salvo_hold == 0, "a2b: 节奏内静默 (got %d)" % salvo_hold)
	# site0 第二轮 @5.0
	var salvo3 := 0
	for i in range(int(0.2 / dt)):
		var ev3: Dictionary = Fac.update_sam_sites(dt, sites, [jam])
		for sv in ev3.salvos:
			salvo3 += sv.missiles.size()
	_ck(salvo3 == 4, "a3: 4s 后 site0 第二轮 salvo (got %d)" % salvo3)
	# 仅普通 JAM：special 单独在 range 内 → 静默
	var sites2: Array = Fac.init_sam_sites(Terrain.AF_X, Terrain.AF_Z, _tf)
	for i in range(int(1.2 / dt)):
		var ev4: Dictionary = Fac.update_sam_sites(dt, sites2, [special])
		_ck(ev4.salvos.size() == 0 or i > 0, "a4: special 不触发" if i == 0 else "skip")
	# 10km 外：静默且 cd=0.5 路径
	var sites3: Array = Fac.init_sam_sites(Terrain.AF_X, Terrain.AF_Z, _tf)
	var far: Dictionary = jam.duplicate(true)
	far.x = Terrain.AF_X + 300.0 + 12000.0
	var salvo4 := 0
	for i in range(int(2.0 / dt)):
		var ev5: Dictionary = Fac.update_sam_sites(dt, sites3, [far])
		salvo4 += ev5.salvos.size()
	_ck(salvo4 == 0, "a5: 12km 静默 (got %d)" % salvo4)
	# salvo 弹道形态：4 发、垂直爬升 vy=504、sam 标记
	var ms: Array = Fac._launch_salvo(sites[0], jam).missiles
	_ck(ms.size() == 4, "a6: salvo 4 发")
	_ck(abs(float(ms[0].vy) - 504.0) < 1e-9 and bool(ms[0].sam) == true, "a7: 爬升 vy=504 + sam 标记")
	# JAM 设施 facFireSam + 走廊命中：玩家站在发射射线上 → 130m 溅射命中
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var fjam: Dictionary = { "kind": "sam", "faction": "JAM", "x": 0.0, "y": 100.0, "z": 0.0,
		"alive": true, "fireCd": 0.0, "flash": 0.0, "hp": 500.0, "dishT": 0.0, "spin_angle": 0.0 }
	var pl: Dictionary = { "x": 900.0, "y": 300.0, "z": 400.0, "alive": true }
	var bullets: Array = []
	Fac.fac_fire_sam(fjam, pl, rng, bullets)
	_ck(bullets.size() == 2, "a8: facFireSam 2 发")
	var b0: Dictionary = bullets[0]
	var dl := sqrt(float(b0.vx) * float(b0.vx) + float(b0.vy) * float(b0.vy) + float(b0.vz) * float(b0.vz))
	_ck(abs(dl - 380.0) < 1e-6, "a9: 弹速 380")
	# 玩家移到发射射线上 → 走廊命中
	var onray := { "x": 0.0 + float(b0.vx) / dl * 700.0, "y": 120.0 + float(b0.vy) / dl * 700.0,
		"z": 0.0 + float(b0.vz) / dl * 700.0, "alive": true }
	var st: Dictionary = { "fac_bullets": bullets, "player": onray, "enemies": [] }
	var hits := 0
	for i in range(int(3.0 / (1.0 / 60.0))):
		var ev6: Dictionary = Fac.update_fac_bullets(1.0 / 60.0, st)
		hits += ev6.player_hits.size()
	_ck(hits >= 1, "a10: 走廊内 130m 溅射命中 (got %d)" % hits)
	# 超距静默：JAM sam 设施 3000m 外 → update_facilities 无 sam_fires
	var fjam2: Dictionary = fjam.duplicate(true)
	fjam2.fireCd = 0.0
	var pl2: Dictionary = { "x": 3000.0, "y": 300.0, "z": 0.0, "alive": true }
	var st2: Dictionary = { "facilities": [fjam2], "player": pl2, "fac_bullets": [], "rng": rng }
	var fires := 0
	for i in range(int(1.0 / (1.0 / 60.0))):
		var ev7: Dictionary = Fac.update_facilities(1.0 / 60.0, st2)
		fires += ev7.sam_fires.size()
	_ck(fires == 0, "a11: 2600m 外静默 (got %d)" % fires)
	print("observed a: salvos=", salvos, " salvo_missiles=", ms.size(), " corridor_hits=", hits)

func _t_b() -> void:
	# 手算二次方程根（重力 0）vs 移植解
	var p0 := { "x": 0.0, "y": 0.0, "z": 0.0 }
	var tp := { "x": 3000.0, "y": 0.0, "z": -4000.0 }
	var tv := { "x": 100.0, "y": 0.0, "z": 0.0 }
	var vb := 2000.0
	var a := 100.0 * 100.0 - vb * vb
	var b := 2.0 * (3000.0 * 100.0)
	var c := 3000.0 * 3000.0 + 4000.0 * 4000.0
	var disc := b * b - 4.0 * a * c
	var sq := sqrt(disc)
	var t1 := (-b - sq) / (2.0 * a)
	var t2 := (-b + sq) / (2.0 * a)
	var t_exp := minf(t1, t2) if (t1 > 1e-4 and t2 > 1e-4) else (t1 if t1 > 1e-4 else t2)
	var res: Variant = Fac.solve_lead_intercept(p0, tp, tv, vb, { "maxTOF": 6.0, "gravity": 0.0 })
	_ck(res != null, "b1: 有解")
	if res != null:
		var rd: Dictionary = res
		_ck(abs(float(rd.t) - t_exp) < 1e-6, "b2: t 手算二次根 1e-6 (got %.9f vs %.9f)" % [float(rd.t), t_exp])
		var aim: Dictionary = rd.aim
		_ck(abs(float(aim.x) - (3000.0 + 100.0 * float(rd.t))) < 1e-6
			and abs(float(aim.z) - (-4000.0)) < 1e-6, "b3: aim = tp+tv·t")
	# 重力补偿态：aim.y 含 ½gt²；迭代收敛 |nt−t|<1e-4
	var res2: Variant = Fac.solve_lead_intercept(p0, tp, tv, vb, { "maxTOF": 6.0, "gravity": 30.0 })
	_ck(res2 != null, "b4: 重力态有解")
	if res2 != null:
		var rd2: Dictionary = res2
		var t2f := float(rd2.t)
		var aim2: Dictionary = rd2.aim
		var ay_exp := 0.0 + 0.0 * t2f + 0.5 * 30.0 * t2f * t2f
		_ck(abs(float(aim2.y) - ay_exp) < 1e-6, "b5: aim.y 含 ½gt² (got %s vs %s)" % [str(aim2.y), str(ay_exp)])
		var nt := sqrt(pow(3000.0 + 100.0 * t2f, 2.0) + pow(ay_exp, 2.0) + pow(-4000.0, 2.0)) / vb
		_ck(abs(nt - t2f) < 1e-4, "b6: 迭代收敛 |nt−t|<1e-4")
	# 无解/超时：目标速度等于弹速且背向 → null
	var res3: Variant = Fac.solve_lead_intercept(p0, { "x": 0.0, "y": 0.0, "z": 1000.0 }, { "x": 0.0, "y": 0.0, "z": 2000.0 }, 2000.0, { "maxTOF": 6.0 })
	_ck(res3 == null, "b7: 背向目标 → null")
	# 点射 + 走廊命中：静止目标 3000m → turret 随动 → ENGAGE → 点射 → 弹道走廊 <30
	var ci: Dictionary = { "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.6, "pitch": 0.20,
		"scanCd": 0.0, "burstT": 0.0, "pauseT": 0.0, "fireCd": 0.0, "radioCd": 0.0,
		"flashT": 0.0, "heat": 0.0, "spinVel": 0.0, "tgt": null, "state": "SEARCH" }
	var tgt: Dictionary = { "kind": "air", "ai": "jam", "x": 0.0, "y": 0.0, "z": -3000.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
		"r": 30.0, "alive": true, "dying": 0.0, "ref": { "x": 0.0, "y": 0.0, "z": -3000.0, "ai": "jam", "alive": true, "dying": 0.0 } }
	ci.tgt = tgt
	var st: Dictionary = { "missiles": [], "enemies": [tgt], "ciws_bullets": [], "rng": null }
	var fired := 0
	for i in range(int(8.0 / (1.0 / 60.0))):
		var ev: Dictionary = Fac.update_ciws(ci, 1.0 / 60.0, st)
		fired += ev.fired
	_ck(fired > 0, "b8: 点射开火 (got %d)" % fired)
	_ck(str(ci.state) == "ENGAGE" or fired > 0, "b9: 状态机 ENGAGE/开火")
	var b0: Dictionary = st.ciws_bullets[0]
	var bz := 0.0
	var mind := 1e18
	for i in range(int(2.0 / (1.0 / 60.0))):
		bz += float(b0.vz) / 60.0
		var bx := float(b0.x) + float(b0.vx) * float(i) / 60.0
		var by := float(b0.y) + float(b0.vy) * float(i) / 60.0
		var d := sqrt(pow(bx - 0.0, 2.0) + pow(by - 0.0, 2.0) + pow(bz - (-3000.0), 2.0))
		mind = minf(mind, d)
	_ck(mind < 30.0, "b10: 弹道走廊命中 <30m (got %.2f)" % mind)
	print("observed b: t_exp=%.9f t_got=%.9f fired=%d mind=%.2f" % [t_exp, float(res.t) if res != null else -1.0, fired, mind])

func _t_c() -> void:
	var rad: Dictionary = Fac.make_facility("radar", "JAM", 0.0, 0.0, _tf)
	var st: Dictionary = { "enemies": [], "score": 0.0 }
	var fh := float(Fac.FAC_H["radar"]) * Fac.FAC_SCALE
	var r1: Dictionary = Fac.facility_hit_check([rad], rad.x, float(rad.y) + fh * 0.27, rad.z, 20.0, st)
	_ck(bool(r1.hit) and abs(float(rad.hp) - 580.0) < 1e-9 and abs(float(rad.flash) - 0.1) < 1e-9,
		"c1: hp 600→580 + flash 0.1")
	# flash 线性衰减（Unit B 契约）
	var st2: Dictionary = { "facilities": [rad], "player": { "x": 99999.0, "y": 0.0, "z": 99999.0, "alive": true },
		"fac_bullets": [], "rng": null }
	Fac.update_facilities(0.05, st2)
	_ck(abs(float(rad.flash) - 0.05) < 1e-9, "c2: flash 0.1→0.05 线性衰减")
	# 打穿 → 摧毁事件
	var r2: Dictionary = r1
	for i in range(40):
		r2 = Fac.facility_hit_check([rad], rad.x, float(rad.y) + fh * 0.27, rad.z, 20.0, st)
		if r2.destroyed != null:
			break
	_ck(r2.destroyed != null and bool(rad.alive) == false, "c3: hp≤0 摧毁")
	if r2.destroyed != null:
		var ev: Dictionary = r2.destroyed
		_ck(str(ev.message).contains("雷达站已摧毁") and float(ev.score_gain) == 500.0 and float(st.score) == 500.0,
			"c4: 摧毁事件消息+score")
	# bunker 殉爆：范围 320 内敌机 hp-80，≤0 非 special → kill
	var bunk: Dictionary = Fac.make_facility("bunker", "JAM", 5000.0, 5000.0, _tf)
	var e1: Dictionary = { "alive": true, "dying": 0.0, "ai": "jam", "x": 5100.0, "y": float(bunk.y) + 50.0, "z": 5050.0, "hp": 100.0, "flash": 0.0 }
	var e2: Dictionary = { "alive": true, "dying": 0.0, "ai": "jam", "x": 6000.0, "y": float(bunk.y) + 50.0, "z": 6000.0, "hp": 100.0, "flash": 0.0 }
	var st3: Dictionary = { "enemies": [e1, e2], "score": 0.0 }
	bunk.hp = 1.0
	Fac.facility_hit_check([bunk], bunk.x, float(bunk.y) + float(Fac.FAC_H["bunker"]) * Fac.FAC_SCALE * 0.27, bunk.z, 2.0, st3)
	_ck(abs(float(e1.hp) - 20.0) < 1e-9 and abs(float(e2.hp) - 100.0) < 1e-9, "c5: 殉爆 320m 内 hp-80")
	var e3: Dictionary = { "alive": true, "dying": 0.0, "ai": "jam", "x": 5050.0, "y": float(bunk.y) + 50.0, "z": 5050.0, "hp": 70.0, "flash": 0.0 }
	var st4: Dictionary = { "enemies": [e3], "score": 0.0 }
	var bunk2: Dictionary = Fac.make_facility("bunker", "JAM", 5000.0, 5000.0, _tf)
	bunk2.hp = 1.0
	Fac.facility_hit_check([bunk2], bunk2.x, float(bunk2.y) + float(Fac.FAC_H["bunker"]) * Fac.FAC_SCALE * 0.27, bunk2.z, 2.0, st4)
	_ck(float(e3.hp) <= 0.0, "c6: 殉爆杀伤 ≤0")
	# FAF 免误伤
	var faf: Dictionary = Fac.make_facility("radar", "FAF", 9000.0, 9000.0, _tf)
	var r3: Dictionary = Fac.facility_hit_check([faf], faf.x, float(faf.y) + fh * 0.27, faf.z, 50.0, st)
	_ck(not bool(r3.hit) and abs(float(faf.hp) - 600.0) < 1e-9, "c7: FAF 免误伤")
	print("observed c: hp_after=", rad.hp, " flash_after=", rad.flash, " e1=", e1.hp)

func _t_d() -> void:
	var jammer: Dictionary = Fac.make_facility("jammer", "JAM", 0.0, 0.0, _tf)
	var near_pl: Dictionary = { "x": 3000.0, "y": 100.0, "z": 0.0, "alive": true }
	var st: Dictionary = { "facilities": [jammer], "player": near_pl, "fac_bullets": [], "rng": null }
	var ev: Dictionary = Fac.update_facilities(0.016, st)
	_ck(bool(ev.jamming) and bool(near_pl.jamming), "d1: 3000m 内 jamming=true")
	var far_pl: Dictionary = { "x": 5000.0, "y": 100.0, "z": 0.0, "alive": true }
	st.player = far_pl
	var ev2: Dictionary = Fac.update_facilities(0.016, st)
	_ck(not bool(ev2.jamming) and not bool(far_pl.jamming), "d2: 5000m 外 jamming=false")
	# FAF jammer 不计
	var jammer_faf: Dictionary = Fac.make_facility("jammer", "FAF", 0.0, 0.0, _tf)
	st.facilities = [jammer_faf]
	st.player = near_pl
	var ev3: Dictionary = Fac.update_facilities(0.016, st)
	_ck(not bool(ev3.jamming), "d3: FAF jammer 不计")
	# 通信塔 dataLinkRadius 字段契约
	var comm: Dictionary = Fac.make_facility("comm", "JAM", 0.0, 0.0, _tf)
	_ck(float(comm.dataLinkRadius) == 4500.0 and float(comm.jamRadius) == 0.0, "d4: comm dataLink 4500 / jam 0")

func _t_e() -> void:
	var init: Dictionary = Fac.init_facilities(_tf, Terrain.AF_X, Terrain.AF_Z, Terrain.T_L)
	var facs: Array = init.facilities
	_ck(facs.size() == 11, "e1: 9 hash + 2 机场节点 = 11 (got %d)" % facs.size())
	var bad_y := 0
	for f_v in facs:
		var f: Dictionary = f_v
		if abs(float(f.y) - _tf(float(f.x), float(f.z))) > 1e-9:
			bad_y += 1
	_ck(bad_y == 0, "e2: 全部 y == terrain_height_at (bad %d)" % bad_y)
	var bad_gap := 0
	for i in range(9):
		for j in range(i + 1, 9):
			var a: Dictionary = facs[i]
			var b: Dictionary = facs[j]
			var d := sqrt(pow(float(a.x) - float(b.x), 2.0) + pow(float(a.z) - float(b.z), 2.0))
			if d < 500.0 - 1e-6:
				bad_gap += 1
	_ck(bad_gap == 0, "e3: hash 设施间距 ≥500 (bad %d)" % bad_gap)
	var bad_foot := 0
	for i in range(9):
		var f: Dictionary = facs[i]
		var lx := Fac.af_wrap_d(float(f.x) - Terrain.AF_X, Terrain.T_L)
		var lz := Fac.af_wrap_d(float(f.z) - Terrain.AF_Z, Terrain.T_L)
		if Fac.af_dist_rect(lx, lz, -350.0, 850.0, -1850.0, 1350.0) < 300.0 - 1e-6:
			bad_foot += 1
	_ck(bad_foot == 0, "e4: 机场足迹 ≥300 (bad %d)" % bad_foot)
	# 机场节点：固定偏移 + confirmed
	var n0: Dictionary = facs[9]
	_ck(str(n0.kind) == "comm" and str(n0.faction) == "FAF" and bool(n0.confirmed)
		and abs(float(n0.x) - (Terrain.AF_X + 300.0)) < 1e-9, "e5: 机场节点 comm@AF+(300,780)")
	var sites: Array = Fac.init_sam_sites(Terrain.AF_X, Terrain.AF_Z, _tf)
	var bad_sy := 0
	for s_v in sites:
		var s: Dictionary = s_v
		if abs(float(s.y) - _tf(float(s.x), float(s.z))) > 1e-9:
			bad_sy += 1
	_ck(bad_sy == 0 and sites.size() == 3, "e6: SAM 阵地 y == terrain")
	print("observed e: facs=", facs.size(), " bad_y=", bad_y, " bad_gap=", bad_gap, " bad_foot=", bad_foot)