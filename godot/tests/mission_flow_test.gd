extends SceneTree
# tests/mission_flow_test.gd — TITLE/MISSION-FLOW 验证（headless SceneTree）。
# 运行：godot_console.exe --headless --path <godot> -s tests/mission_flow_test.gd
# (a) 状态机全循环；(b) reset_game 清理集；(c) 选项持久化含钳制；
# (d) 难度乘数；(e) mode 选择事件。Exit 0 iff all pass.
const MF := preload("res://scripts/game/mission_flow.gd")
const TU := preload("res://scripts/game/title_ui.gd")

var failures := 0
var results: Array = []

func _fail(t: String, m: String) -> void:
	failures += 1
	results.append(t + ":FAIL")
	print("FAIL ", t, ": ", m)

func _pass(t: String) -> void:
	results.append(t + ":PASS")
	print("PASS ", t)

func _has_event(st: Dictionary, type: String, extra: Dictionary = {}) -> bool:
	for e_v in st["events"]:
		var e: Dictionary = e_v
		if str(e.get("t", "")) != type:
			continue
		var ok := true
		for k in extra.keys():
			if e.get(k, null) != extra[k]:
				ok = false
		if ok:
			return true
	return false

func t_a_cycle() -> void:
	var st := MF.make_state()
	if str(st["state"]) != "menu" or str(st["mode"]) != "title":
		_fail("T-a", "initial not menu/title")
		return
	MF.start_game(st, "recon")
	if str(st["state"]) != "playing" or str(st["mode"]) != "recon":
		_fail("T-a", "start_game recon: state=%s mode=%s" % [st["state"], st["mode"]])
		return
	MF.toggle_pause(st)
	if str(st["state"]) != "paused":
		_fail("T-a", "pause not paused")
		return
	if not _has_event(st, "set_master_vol", {"ramp": 0.3}) or not _has_event(st, "exit_pointer_lock"):
		_fail("T-a", "pause events missing")
		return
	MF.toggle_pause(st)
	if str(st["state"]) != "playing":
		_fail("T-a", "resume not playing")
		return
	MF.end_game(st, true, "")
	if str(st["state"]) != "over":
		_fail("T-a", "end_game not over")
		return
	if not _has_event(st, "screen", {"screen": "over"}):
		_fail("T-a", "over screen event missing")
		return
	MF.to_menu(st)
	if str(st["state"]) != "menu" or str(st["mode"]) != "title":
		_fail("T-a", "to_menu not menu/title")
		return
	# over 后 end_game 不重入（上游 state!=='playing' 门）
	MF.end_game(st, false, "timeout")
	if str(st["state"]) != "menu":
		_fail("T-a", "end_game re-entered from menu")
	else:
		_pass("T-a (menu→playing→paused→playing→over→menu, events per transition)")

func t_b_reset_cleanup() -> void:
	var st := MF.make_state()
	st["data_buf"] = 5.0
	st["data_lost"] = 2.0
	st["up_state"] = "busy"
	st["jam_adapt"] = 3.0
	st["jam_interf"] = 0.4
	st["wing_cmd"]["mode"] = "free"
	st["wing_cmd"]["tgt"] = {"x": 1.0}
	st["pod"]["on"] = true
	st["pod"]["cam"] = true
	st["fl_assist"] = true
	st["yuki"]["active"] = true
	st["autorun"]["on"] = true
	st["autorun"]["threat"] = {"x": 2.0}
	st["fake_echoes"].append({"alive": true})
	st["link"]["state"] = "LOST"
	st["link"]["jammed"] = true
	st["relay"]["siege_cd"] = 12.0
	st["env_i"]["emp"] = 1.0
	st["env_i"]["road_dist"] = 100.0
	st["player"]["ab"] = true
	st["player"]["brake"] = true
	st["rescue_t"] = 4.0
	st["photo_cam"]["on"] = true
	st["obs_cam"]["on"] = true
	st["hud_visible"] = false
	st["game_opts"]["hud"] = true
	st["msl_target"] = {"x": 3.0}
	st["lock_t"] = 2.0
	st["manual_lock_tgt"] = {"x": 4.0}
	st["enemies"].append({"alive": true})
	st["p_bullets"].append({"alive": true})
	st["player"]["scan_done"] = 7
	st["director"]["event_n"] = 9
	MF.reset_game(st)
	var bad := ""
	if float(st["data_buf"]) != 0.0 or float(st["data_lost"]) != 0.0 or str(st["up_state"]) != "idle":
		bad += "data/up "
	if float(st["jam_adapt"]) != 0.0 or float(st["jam_interf"]) != 0.0:
		bad += "jam "
	if str(st["wing_cmd"]["mode"]) != "follow" or st["wing_cmd"]["tgt"] != null:
		bad += "wing "
	if bool(st["pod"]["on"]) or bool(st["pod"]["cam"]) or bool(st["fl_assist"]):
		bad += "pod "
	if bool(st["yuki"]["active"]) or bool(st["autorun"]["on"]) or st["autorun"]["threat"] != null:
		bad += "yuki/autorun "
	if not (st["fake_echoes"] as Array).is_empty():
		bad += "fakes "
	if str(st["link"]["state"]) != "BUFFER" or bool(st["link"]["jammed"]):
		bad += "link "
	if float(st["relay"]["siege_cd"]) != 55.0 or float(st["env_i"]["emp"]) != 0.0 or float(st["env_i"]["road_dist"]) != 99999.0:
		bad += "relay/env "
	if bool(st["player"]["ab"]) or bool(st["player"]["brake"]) or float(st["rescue_t"]) != 0.0:
		bad += "player/rescue "
	if bool(st["photo_cam"]["on"]) or bool(st["obs_cam"]["on"]):
		bad += "cams "
	if bool(st["hud_visible"]) != bool(st["game_opts"]["hud"]):
		bad += "hud "
	if st["msl_target"] != null or float(st["lock_t"]) != 0.0 or st["manual_lock_tgt"] != null:
		bad += "lock "
	if not (st["enemies"] as Array).is_empty() or not (st["p_bullets"] as Array).is_empty():
		bad += "entities "
	if int(st["player"]["scan_done"]) != 0 or int(st["director"]["event_n"]) != 0:
		bad += "scan/dir "
	if bad != "":
		_fail("T-b", "unclean: " + bad)
	else:
		_pass("T-b (Unit-F cleanup set fully reset from dirty state)")

func t_c_opts_persistence() -> void:
	TU.opts_save({"sens": 9.0, "vol": 2.0, "diff": "bogus", "hud": false, "invert_y": true})
	var d := TU.opts_load()
	if absf(float(d["sens"]) - 2.5) > 1e-9:
		_fail("T-c", "sens clamp 9→%f expected 2.5" % float(d["sens"]))
		return
	if absf(float(d["vol"]) - 1.0) > 1e-9:
		_fail("T-c", "vol clamp 2→%f expected 1.0" % float(d["vol"]))
		return
	if str(d["diff"]) != "normal" or bool(d["hud"]) != false or bool(d["invert_y"]) != true:
		_fail("T-c", "roundtrip wrong: %s" % str(d))
		return
	TU.opts_save({"sens": 1.3, "vol": 0.45, "diff": "hard", "hud": true, "invert_y": false})
	var d2 := TU.opts_load()
	if absf(float(d2["sens"]) - 1.3) > 1e-9 or absf(float(d2["vol"]) - 0.45) > 1e-9 or str(d2["diff"]) != "hard":
		_fail("T-c", "exact roundtrip wrong: %s" % str(d2))
	else:
		_pass("T-c (ConfigFile round-trip incl. sens/vol clamps + bogus diff fallback)")

func t_d_difficulty() -> void:
	var st := MF.make_state()
	st["game_opts"]["diff"] = "easy"
	if absf(MF.diff_mul(st) - 0.7) > 1e-9 or absf(MF.shield_regen_mul(st) - 1.7) > 1e-9:
		_fail("T-d", "easy muls %f/%f" % [MF.diff_mul(st), MF.shield_regen_mul(st)])
		return
	st["game_opts"]["diff"] = "hard"
	if absf(MF.diff_mul(st) - 1.35) > 1e-9 or absf(MF.shield_regen_mul(st) - 0.5) > 1e-9:
		_fail("T-d", "hard muls %f/%f" % [MF.diff_mul(st), MF.shield_regen_mul(st)])
		return
	st["game_opts"]["diff"] = "normal"
	if absf(MF.diff_mul(st) - 1.0) > 1e-9 or absf(MF.shield_regen_mul(st) - 1.0) > 1e-9:
		_fail("T-d", "normal muls")
		return
	# 上游消费点（敌机伤害 ×diffMul、护盾回充 ×shieldRegenMul）在战斗/飞行单元接线；
	# 本单元仅移植乘数纯函数——记录于 README。
	_pass("T-d (diffMul 0.7/1.35/1.0 + shieldRegenMul 1.7/0.5/1.0; consumers wired elsewhere)")

func t_e_mode_selection() -> void:
	var st := MF.make_state()
	MF.start_game(st, "recon")
	if not _has_event(st, "spawn", {"what": "awacs"}) or not _has_event(st, "spawn", {"what": "b4"}) \
			or not _has_event(st, "radio_reset") or not _has_event(st, "banner", {"text": "任务开始 // 扫描并回传数据"}):
		_fail("T-e", "recon start events missing")
		return
	if float(st["mission_t"]) != 360.0 or str(st["state"]) != "playing":
		_fail("T-e", "recon mission/state wrong")
		return
	var st2 := MF.make_state()
	MF.start_game(st2, "faf")
	if str(st2["mode"]) != "faf" or _has_event(st2, "spawn", {"what": "awacs"}):
		_fail("T-e", "faf routing wrong")
		return
	if not _has_event(st2, "mode", {"mode": "faf"}) or not _has_event(st2, "restore_cam"):
		_fail("T-e", "faf events missing")
		return
	var st3 := MF.make_state()
	MF.start_game(st3, "recon", true)
	if float(st3["mission_t"]) != 480.0 or not _has_event(st3, "spawn", {"what": "banshee", "n": 1}):
		_fail("T-e", "banshee routing wrong")
		return
	if not _has_event(st3, "banner", {"text": "WARNING // 巨型空中航母 BANSHEE"}):
		_fail("T-e", "banshee banner missing")
		return
	# 标题按钮事件语义：btnBanshee → setMode('recon', true) == start_game("recon", true)
	var st4 := MF.make_state()
	st4["events"].clear()
	MF.start_game(st4, "recon", true)
	if float(st4["mission_t"]) != 480.0:
		_fail("T-e", "button-equivalent banshee wrong")
		return
	_pass("T-e (recon/faf/banshee routing + button-equivalent start events)")

func _init():
	print("=== MISSION-FLOW tests — Godot ", Engine.get_version_info().string, " ===")
	call_deferred("_run_tests")

func _run_tests() -> void:
	t_a_cycle()
	t_b_reset_cleanup()
	t_c_opts_persistence()
	t_d_difficulty()
	t_e_mode_selection()
	if results.size() != 5:
		failures += 1
		print("FAIL harness: only %d/5 recorded: %s" % [results.size(), str(results)])
	if failures == 0:
		print("ALL PASS (5 tests)")
		quit(0)
	else:
		print("FAILURES: ", failures)
		quit(1)