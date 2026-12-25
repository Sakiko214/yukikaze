# combinatorial_probe_test.gd — 跨系统交互/组合探针（residual-risk gap d；yuki-input）。
# 本项目历史 bug 反复藏于跨系统/活接线缝（tick_banshee 键、FAF terrain_h、HUD score、
# faf 双驱动、9 死键、[autoload]、鼠标轴）——单模块测试漏检缝。本测试以 LIVE 形状驱动
# 真 update 循环（main.tscn + _on_mode_start + await process_frame + 活状态变更），六组合：
#   P1 战斗中进行世界回绕：±24000 越界时全部已存在类一致平移（ww.last_dx 基准）；
#      在飞导弹/子弹/锁定幸存（无孤儿/误位实体、无 NaN、锁定目标同一对象）。
#      注：combat st 的 player 为 flight→combat 镜像——活玩家以 _fc_st["pos"] 驱动。
#   P2 战斗中低配翻转：cull/LOD bias 变更不腐化战斗状态（culled 敌不误解锁——锁保持律
#      为 alive+距离门，与 cull 正交；导弹不受影响；武器仍命中）。
#   P3 多导弹 + banshee 部位损伤同时：两系统独立推进无串扰。
#   P4 战斗中暂停/恢复：状态冻结/恢复正确（_gtime 暂停期冻结、恢复无漏 dt  lump）。
#   P5 战斗中救援计时：R 武装 mid-combat → tick_rescue 跑 + 跨零 rescue_end + 战斗不受扰。
#   P6 带状态模式转换：fresh-instance 模式门（bus RECON/FAF，2a18640）+ 活局内
#      glue.start_faf 缝的状态携带/清除正确（faf_state 为机场生成形状、无 recon  pos 泄漏）。
# 退出码：全过 0，否则 1。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless --path godot \
#     -s tests/combinatorial_probe_test.gd
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")
const WeaponsCls := preload("res://scripts/combat/weapons.gd")
const EnvEventsCls := preload("res://scripts/game/env_events.gd")
const LowSpecCls := preload("res://scripts/game/low_spec.gd")
const MissionFlowCls := preload("res://scripts/game/mission_flow.gd")
const BusCls := preload("res://scripts/input/input_bus.gd")
const TerrainCls := preload("res://scripts/flight/terrain.gd")

var fails := 0

func _fail(t: String, d: String) -> void:
	fails += 1
	print("FAIL %s: %s" % [t, d])

func _pass(t: String) -> void:
	print("PASS %s" % t)

func _ok(cond: bool, t: String, d: String) -> void:
	if cond:
		_pass(t)
	else:
		_fail(t, d)

# 递归 NaN 扫描（dict/array 嵌套 float 字段）
func _nan_scan(v) -> bool:
	if v is Dictionary:
		for k in v:
			if _nan_scan(v[k]):
				return true
	elif v is Array:
		for e in v:
			if _nan_scan(e):
				return true
	elif v is float:
		return is_nan(v)
	return false

func _spawn_main() -> Node:
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	return main

func _start(main: Node, mode: String, banshee: bool = false) -> void:
	main.call("_on_mode_start", mode, banshee)
	await process_frame
	await process_frame

func _press(btn: int) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = btn
	ev.pressed = true
	Input.parse_input_event(ev)

func _release(btn: int) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = btn
	ev.pressed = false
	Input.parse_input_event(ev)

func _enemy(x: float, z: float, tag: String) -> Dictionary:
	return {"x": x, "y": 800.0, "z": z, "hp": 200.0, "alive": true,
		"hostile": false, "dying": 0.0, "__tag": tag}

func _snapshot(st: Dictionary) -> Dictionary:
	var out := {}
	for key in ["enemies", "friendlies", "p_bullets", "e_bullets", "flares", "parts",
			"anomalies", "sam_sites", "fac_bullets", "facilities", "ciws_ents",
			"fake_echoes", "kill_marks", "missiles", "texts", "clouds", "sea_clouds", "ban_pool"]:
		var src: Array = st.get(key, [])
		var arr := []
		for e in src:
			if e is Dictionary:
				if key == "texts" and not e.has("x"):
					continue    # 屏幕文本无 x：shift_world 守卫不触碰（Unit-B3）
				arr.append({"x": float(e.get("x", 0.0)), "z": float(e.get("z", 0.0))})
		out[key] = arr
	return out

func _shift_consistent(pre: Dictionary, st: Dictionary, dx: float, dz: float) -> bool:
	for key in pre.keys():
		var a: Array = pre[key]
		var b: Array = st.get(key, [])
		if a.is_empty() or b.is_empty():
			continue
		if a.size() != b.size():
			return false
		for i in a.size():
			# 容差 300 m：吸收回绕前后一帧自身系统运动（导弹 ~800 m/s、敌 AI、子弹），
			# 相对 48000 m 回绕平移仍为强校验。
			if absf(float(a[i].get("x", 0.0)) + dx - float(b[i].get("x", 0.0))) > 300.0:
				return false
			if absf(float(a[i].get("z", 0.0)) + dz - float(b[i].get("z", 0.0))) > 300.0:
				return false
	return true

func _free(main: Node) -> void:
	main.queue_free()
	await process_frame

func _initialize() -> void:
	await _p1_wrap_during_combat()
	await _p2_lowspec_flip_during_combat()
	await _p3_missile_plus_banshee_parts()
	await _p4_pause_resume_during_combat()
	await _p5_rescue_during_combat()
	await _p6_mode_transition_with_state()
	print("combinatorial_probe_test: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)

# ---- P1 战斗中进行世界回绕 ----
func _p1_wrap_during_combat() -> void:
	var main: Node = await _spawn_main()
	await _start(main, "recon")
	var st: Dictionary = main._combat.st
	st["enemies"] = [_enemy(500.0, 900.0, "e0")]
	st["player"]["msl"] = 10
	WeaponsCls.fire_missile(st, st["enemies"][0])
	st["p_bullets"].append({"x": 1100.0, "y": 800.0, "z": 50.0,
		"vx": 0.0, "vy": 0.0, "vz": -800.0})
	st["msl_target"] = st["enemies"][0]
	st["lock_t"] = 0.6
	_press(MOUSE_BUTTON_LEFT)     # 活路径 gun：回绕时在飞子弹覆盖
	for i in 3:
		await process_frame
	_release(MOUSE_BUTTON_LEFT)
	var pre: Dictionary = _snapshot(st)
	_ok(st.get("p_bullets", []).size() >= 1, "P1 live gun bullets present pre-wrap", "no bullets")
	var fc: Vector3 = main._fc_st["pos"]
	main._fc_st["pos"] = Vector3(24001.0, fc.y, fc.z)
	await process_frame
	var ww = main._glue.ww
	_ok(int(ww.wrap_count) >= 1, "P1 wrap fired in live loop", "wrap_count=%d" % int(ww.wrap_count))
	var dx: float = float(ww.last_dx)
	var dz: float = float(ww.last_dz)
	_ok(absf(dx + 48000.0) < 1.0 and absf(dz) < 1.0, "P1 wrap shift = -48000 on x", "dx=%f dz=%f" % [dx, dz])
	_ok(_shift_consistent(pre, st, dx, dz), "P1 all shifted classes consistent (27-class law)", "shift mismatch")
	_ok(not _nan_scan(st), "P1 no NaN post-wrap", "NaN found")
	st["msl_target"]["__tag"] = "e0b"
	_ok(str(st["enemies"][0].get("__tag", "")) == "e0b", "P1 lock target identity survives wrap", "lock object diverged")
	_ok(float(st["msl_target"].get("x", 0.0)) <= 24000.0, "P1 locked enemy in-world post-wrap", "orphaned target")
	var post_msl: Array = st.get("missiles", [])
	_ok(post_msl.size() >= 1, "P1 missiles survive wrap", "missiles lost")
	# 全类一致性：回绕后 enemy x 应 = 500+dx（enemy 不回绕前快照 → 用已知初值）
	var ex: float = float(st["enemies"][0].get("x", 9.0))
	_ok(absf(ex - (500.0 + dx)) < 2.0, "P1 enemies shifted with world", "enemy x=%f expect %f" % [ex, 500.0 + dx])
	var bpost: Array = st.get("p_bullets", [])
	var bpre: Array = pre.get("p_bullets", [])
	if bpost.size() >= 1 and bpre.size() >= 1:
		var bdx: float = float(bpost[0].get("x", 0.0)) - float(bpre[0].get("x", 0.0))
		_ok(absf(bdx - dx) < 60.0, "P1 in-flight bullets shifted with world", "bullet dx=%f expect %f" % [bdx, dx])
	_free(main)

# ---- P2 战斗中低配翻转 ----
func _p2_lowspec_flip_during_combat() -> void:
	var main: Node = await _spawn_main()
	await _start(main, "recon")
	var st: Dictionary = main._combat.st
	st["enemies"] = [_enemy(500.0, 900.0, "e0")]
	st["player"]["msl"] = 10
	WeaponsCls.fire_missile(st, st["enemies"][0])
	st["msl_target"] = st["enemies"][0]
	st["lock_t"] = 0.6
	await process_frame
	var pre_count: int = st.get("missiles", []).size()
	main._lowspec_cfg = LowSpecCls.config(true)
	main._lowspec_cull = LowSpecCls.cull_dist(main._lowspec_cfg)
	main._lowspec_lod_bias = 1
	main._lowspec_active = true
	await process_frame
	await process_frame
	var post: Array = st.get("missiles", [])
	_ok(post.size() >= pre_count - 1, "P2 missiles unaffected by low-spec flip", "missiles lost %d->%d" % [pre_count, post.size()])
	_ok(not _nan_scan(st), "P2 no NaN after flip", "NaN found")
	st["msl_target"]["__tag"] = "e0b"
	_ok(str(st["enemies"][0].get("__tag", "")) == "e0b", "P2 lock identity survives cull flip", "lock diverged")
	# 远敌（>15km cull 环外、50km 锁保持环内）：cull 翻转不应解锁（锁保持律=alive+距离门）
	st["enemies"].append(_enemy(0.0, 31500.0, "far"))
	st["msl_target"] = st["enemies"][1]
	st["lock_t"] = 0.6
	await process_frame
	_ok(st.get("msl_target", null) != null and float(st["msl_target"].get("z", 0.0)) > 15000.0,
		"P2 far locked enemy not unlocked by cull", "lock dropped by cull flip")
	st["player"]["msl"] = 10
	var msl2: Array = WeaponsCls.fire_missile(st, st["msl_target"])
	_ok(msl2.size() >= 1, "P2 weapons still hit post-flip (lock gate passes)", "missile gate blocked")
	_free(main)

# ---- P3 多导弹 + banshee 部位损伤同时 ----
func _p3_missile_plus_banshee_parts() -> void:
	var main: Node = await _spawn_main()
	await _start(main, "banshee")
	var st: Dictionary = main._combat.st
	await process_frame
	await process_frame
	await process_frame
	var bnd: Dictionary = st.get("banshee", {})
	var parts: Array = bnd.get("parts", [])
	if parts.is_empty():
		_fail("P3 banshee parts present", "no parts spawned")
		_free(main)
		return
	_pass("P3 banshee parts present")
	if st.get("enemies", []).is_empty():
		st["enemies"] = [_enemy(600.0, 1200.0, "e0")]
	st["player"]["msl"] = 10
	var m1: Array = WeaponsCls.fire_missile(st, st["enemies"][0])
	st["msl_target"] = st["enemies"][0]
	st["lock_t"] = 0.6
	await process_frame
	st["player"]["msl"] = 10
	var m2: Array = WeaponsCls.fire_missile(st, st["enemies"][0])
	var pre_pos: float = float(parts[0].get("hp", 0.0))
	var f: Vector3 = st.get("f", Vector3(0, 0, -1))
	var pl: Dictionary = st["player"]
	# 部位世界坐标 = bnd.pos + (ox,oy,oz)*BSC_PART_SCALE；把玩家放到该点正后方 60 m，
	# 使活路径子弹沿 f 命中部位球（banshee_hit callable 半径 p.r*1.5+12）。
	var bsc := 1.5
	var pworld := Vector3(float(bnd.get("x", 0.0)) + float(parts[0].get("ox", 0.0)) * bsc,
		float(bnd.get("y", 0.0)) + float(parts[0].get("oy", 0.0)) * bsc,
		float(bnd.get("z", 0.0)) + float(parts[0].get("oz", 0.0)) * bsc)
	pl["x"] = pworld.x - f.x * 60.0
	pl["y"] = pworld.y - f.y * 60.0
	pl["z"] = pworld.z - f.z * 60.0
	# flight→combat 镜像每帧回写 player——活玩家以 _fc_st["pos"] 为源
	main._fc_st["pos"] = Vector3(pl["x"], pl["y"], pl["z"])
	st["f"] = f
	var pre_bul: int = st.get("p_bullets", []).size()
	_press(MOUSE_BUTTON_LEFT)
	for i in 8:
		await process_frame
	_release(MOUSE_BUTTON_LEFT)
	var post_pos: float = float(parts[0].get("hp", pre_pos))
	var post_bul: int = st.get("p_bullets", []).size()
	_ok(post_bul > pre_bul or post_pos < pre_pos, "P3 gun fires in banshee mode (bullets or part hit)",
		"bul %d->%d hp %f->%f" % [pre_bul, post_bul, pre_pos, post_pos])
	_ok(post_pos < pre_pos, "P3 part damage progresses during missile flight", "hp %f->%f" % [pre_pos, post_pos])
	var msl_n: int = st.get("missiles", []).size()
	_ok(m1.size() + m2.size() >= 2 and msl_n >= 2, "P3 multi-missile in flight", "missiles %d" % msl_n)
	await process_frame
	_ok(not _nan_scan(st), "P3 no NaN cross-system", "NaN found")
	_ok(st.get("missiles", []).size() >= msl_n - 1, "P3 missiles not corrupted by part damage", "missile count drift")
	_free(main)

# ---- P4 战斗中暂停/恢复 ----
func _p4_pause_resume_during_combat() -> void:
	var main: Node = await _spawn_main()
	await _start(main, "recon")
	var st: Dictionary = main._combat.st
	var mf: Dictionary = main._mf_state
	st["enemies"] = [_enemy(500.0, 900.0, "e0")]
	st["player"]["msl"] = 10
	WeaponsCls.fire_missile(st, st["enemies"][0])
	await process_frame
	await process_frame
	await process_frame
	var gt_pre: float = float(main._gtime)
	var msl_pre: float = float(st.get("missiles", [{}])[0].get("z", 0.0)) if st.get("missiles", []).size() > 0 else 0.0
	MissionFlowCls.toggle_pause(mf)
	_ok(str(mf.get("state", "")) == "paused", "P4 paused state set", "state=%s" % str(mf.get("state", "")))
	for i in 4:
		await process_frame
	var gt_paused: float = float(main._gtime)
	var msl_paused: float = float(st.get("missiles", [{}])[0].get("z", 0.0)) if st.get("missiles", []).size() > 0 else 0.0
	_ok(absf(gt_paused - gt_pre) < 0.001, "P4 game clock frozen during pause", "dt=%f" % (gt_paused - gt_pre))
	_ok(absf(msl_paused - msl_pre) < 0.001, "P4 missile frozen during pause", "dz=%f" % (msl_paused - msl_pre))
	MissionFlowCls.toggle_pause(mf)
	_ok(str(mf.get("state", "")) != "paused", "P4 resumed state", "still paused")
	await process_frame
	await process_frame
	var gt_post: float = float(main._gtime)
	var jumped: float = gt_post - gt_paused
	_ok(jumped > 0.0 and jumped < 0.2, "P4 resume advances by ~one frame dt (no missed-dt lump)", "jump=%f" % jumped)
	var msl_post: float = float(st.get("missiles", [{}])[0].get("z", 0.0)) if st.get("missiles", []).size() > 0 else 0.0
	_ok(absf(msl_post - msl_paused) < 15.0, "P4 missile resumes without teleport", "dz=%f" % (msl_post - msl_paused))
	_free(main)

# ---- P5 战斗中救援计时 ----
func _p5_rescue_during_combat() -> void:
	var main: Node = await _spawn_main()
	await _start(main, "recon")
	var st: Dictionary = main._combat.st
	st["enemies"] = [_enemy(500.0, 900.0, "e0")]
	st["player"]["msl"] = 10
	WeaponsCls.fire_missile(st, st["enemies"][0])
	await process_frame
	var armed: bool = EnvEventsCls.arm_rescue(st)
	_ok(armed and float(st.get("rescue_t", 0.0)) > 0.0, "P5 rescue armed mid-combat", "arm failed")
	var msl_n: int = st.get("missiles", []).size()
	st["rescue_t"] = 0.005
	for i in 4:
		await process_frame
	_ok(float(st.get("rescue_t", -1.0)) == 0.0, "P5 rescue_end fires at zero crossing", "rescue_t=%f" % float(st.get("rescue_t", -1.0)))
	_ok(st.get("missiles", []).size() >= msl_n - 1, "P5 combat undisturbed by rescue", "missiles %d->%d" % [msl_n, st.get("missiles", []).size()])
	_ok(not _nan_scan(st), "P5 no NaN rescue-during-combat", "NaN found")
	_free(main)

# ---- P6 带状态模式转换 ----
func _p6_mode_transition_with_state() -> void:
	var bus = root.get_node("/root/InputBus")
	var main_faf: Node = await _spawn_main()
	await _start(main_faf, "faf")
	_ok(int(bus.current_mode) == int(BusCls.Mode.FAF), "P6 bus mode-gate on faf mode-start", "mode=%d" % int(bus.current_mode))
	_ok(bool(main_faf._glue.faf_active), "P6 faf_active set on faf entry", "faf_active false")
	await _free(main_faf)
	var main_recon: Node = await _spawn_main()
	await _start(main_recon, "recon")
	_ok(int(bus.current_mode) == int(BusCls.Mode.RECON), "P6 bus mode-gate on recon mode-start", "mode=%d" % int(bus.current_mode))
	_ok(not bool(main_recon._glue.faf_active), "P6 no faf_active leak into recon", "faf_active stuck")
	# 活局内转换缝：recon 活局 + 变更 → glue.start_faf（main faf 分支同款调用）
	var st: Dictionary = main_recon._combat.st
	var mf: Dictionary = main_recon._mf_state
	st["enemies"] = [_enemy(500.0, 900.0, "e0")]
	st["player"]["msl"] = 10
	WeaponsCls.fire_missile(st, st["enemies"][0])
	mf["score"] = 777.0
	EnvEventsCls.arm_rescue(st)
	main_recon._glue.start_faf(st, mf)
	await process_frame
	await process_frame
	_ok(bool(main_recon._glue.faf_active), "P6 in-game start_faf activates faf", "faf_active false")
	var fs: Dictionary = main_recon._glue.faf_state
	_ok(fs.size() > 0, "P6 faf_state created", "empty faf_state")
	var fpl: Dictionary = fs.get("player", {})
	_ok(absf(float(fpl.get("pos", Vector3.ZERO).z) - (TerrainCls.AF_Z + 650.0)) < 1.0,
		"P6 faf_state player at airport spawn (no recon pos carryover)",
		"pos z=%f" % float(fpl.get("pos", Vector3.ZERO).z))
	_ok(absf(float(fpl.get("speed", -1.0))) < 0.001, "P6 faf_state speed zeroed (no recon speed leak)", "speed=%f" % float(fpl.get("speed", -1.0)))
	_ok(not _nan_scan(st), "P6 no NaN after in-game transition", "NaN found")
	_free(main_recon)