# mission_flow.gd — TITLE/MISSION-FLOW 纯逻辑移植（index.html 当前树实证锚点）。
# 源锚点（grep 实证，2026-12-25 当前树）：
#   resetGame   11460  跨局清理全集（Unit F 清单：dataBuf/dataLost/upState/upT/jamAdapt/
#                      jamLvl/jamInterf/jamGlitch/wingCmd/manualLockTgt/pod/FL.assist/yuki/
#                      autorun(全字段)/fakeEchoes/link(全字段+lastLinkState)/relay(含 siegeCd 55)/
#                      envI(含 roadDist 99999/empCd 50)/player.ab/brake/rescueT/
#                      photoCam/obsCam/restoreCam/hudVisible=gameOpts.hud + 实体数组清空 +
#                      bgBanshee/bansheeRef/bossRef/mslTarget/lockT + player.scan* +
#                      director(t 0/fafCd 3.0/eventCd 40/eventN 0)/jamSpawnCd 0。
#                      保留项（上游注释）：jamInterfCd/fakeEchoCd/upGain/player.flareN。
#   startGame   11497  spawnAwacs/spawnB4/createRadio → resetGame → bansheeMode/score/kills/
#                      player(0,10500,0)/q identity/speed 320/hp 100/shield 50/tgtCam off/
#                      msl 12/alive/inv 1.0/fireCd/gunHeat/gunHot/v(0,0,-120)/
#                      missionT 480|360/missionMax/gameoverTimer 0/spawnFriendly×2/
#                      spawnAirportCiws/banshee? spawnBanshee(1)+banner : banner/
#                      spawnBgBanshee/addTextP×2/tutorial(state='playing')/syncState/hideOverlay。
#   setMode     11886  photoCam/obsCam off + restoreCam + hudVisible + setMasterVol(vol,0.4)；
#                      faf → fafRestore+fafEnter；recon → fafRestore+MODE='recon'+startGame(banshee)。
#   endGame     11535  state='over' + 结算文案（score/scanDone/kills/时长/detail per reason）+ best。
#   toMenu      11563  fafRestore + MODE='title' + state='menu' + setScreen('start')。
#   togglePause 11581  playing↔paused；setMasterVol(vol*0.25|vol, 0.3)；exitPointerLock。
#   gameOpts    5600   {sens,vol,diff,hud,invertY}；diffMul easy 0.7/hard 1.35/normal 1.0。
#
# 事件以数据发出（state["events"] 追加）：spawn/banner/text/set_master_vol/
# exit_pointer_lock/screen/mode/start/tutorial —— 表现层（main.gd 集成单元）消费。
extends RefCounted

const MODES := ["title", "recon", "faf", "banshee"]

static func make_state() -> Dictionary:
	return {
		"state": "menu", "mode": "title",
		"events": [],
		"score": 0, "kills": 0, "best": 0,
		"mission_t": 0.0, "mission_max": 0.0, "gameover_timer": 0.0,
		"player": {"x": 0.0, "y": 10500.0, "z": 0.0, "speed": 320.0,
			"hp": 100.0, "shield": 50.0, "alive": true, "inv": 0.0,
			"ab": false, "brake": false, "msl": 12, "fire_cd": 0.0,
			"gun_heat": 0.0, "gun_hot": false, "scan_target": null, "scan_t": 0.0, "scan_done": 0,
			"vx": 0.0, "vy": 0.0, "vz": -120.0},
		"pod": {"on": false, "cam": false},
		"photo_cam": {"on": false}, "obs_cam": {"on": false},
		"tgt_cam": {"on": false, "tgt": null, "blend": 0.0},
		"wing_cmd": {"mode": "follow", "tgt": null},
		"yuki": {"active": false, "t": 0.0, "dur": 0.0, "cool": 0.0, "blend": 0.0, "mode": "", "msl": null},
		"autorun": {"on": false, "authority": "YUKIKAZE", "state": "PATROL_HIGH", "state_t": 0.0,
			"t": 0.0, "override_t": 0.0, "blend": 0.0, "stick_t": 0.0, "threat": null,
			"threat_d": 1e18, "scan_tgt": null, "scan_d": 1e18, "gcas": 0.0, "gcas_t": 0.0,
			"swim": "", "swim_t": 0.0, "maneuver": "", "flare_t": 0.0, "radio_t": 0.0},
		"link": {"state": "BUFFER", "sig": 0.0, "relay_t": 0.0, "lost_t": 0.0, "ok_t": 0.0,
			"node": "", "jammed": false, "penalty": 0.0},
		"relay": {"dist": 0.0, "bearing": 0.0, "siege_cd": 55.0},
		"env_i": {"interf": 0.0, "road_dist": 99999.0, "emp": 0.0, "emp_cd": 50.0},
		"director": {"t": 0.0, "faf_cd": 3.0, "event_cd": 40.0, "event_n": 0},
		"data_buf": 0.0, "data_lost": 0.0, "up_state": "idle", "up_t": 0.0,
		"jam_adapt": 0.0, "jam_lvl": 0.0, "jam_interf": 0.0, "jam_glitch": 0.0,
		"jam_spawn_cd": 0.0, "rescue_t": 0.0, "hud_visible": true,
		"manual_lock_tgt": null, "msl_target": null, "lock_t": 0.0,
		"bg_banshee": null, "banshee_ref": null, "boss_ref": null,
		"fl_assist": false, "last_link_state": "BUFFER",
		"enemies": [], "friendlies": [], "missiles": [], "flares": [],
		"anomalies": [], "parts": [], "p_bullets": [], "e_bullets": [], "texts": [],
		"fake_echoes": [],
		"game_opts": {"sens": 1.0, "vol": 0.6, "diff": "normal", "hud": true, "invert_y": false},
		"tutorial_recon_shown": false,
	}

static func _ev(st: Dictionary, type: String, extra: Dictionary = {}) -> void:
	var e := extra.duplicate()
	e["t"] = type
	(st["events"] as Array).append(e)

## resetGame 11460 移植：跨局清理全集 + 实体数组清空。
static func reset_game(st: Dictionary) -> void:
	(st["enemies"] as Array).clear()
	(st["friendlies"] as Array).clear()
	(st["missiles"] as Array).clear()
	(st["flares"] as Array).clear()
	(st["anomalies"] as Array).clear()
	(st["parts"] as Array).clear()
	(st["p_bullets"] as Array).clear()
	(st["e_bullets"] as Array).clear()
	(st["texts"] as Array).clear()
	(st["fake_echoes"] as Array).clear()
	st["bg_banshee"] = null
	st["banshee_ref"] = null
	st["boss_ref"] = null
	st["msl_target"] = null
	st["lock_t"] = 0.0
	st["manual_lock_tgt"] = null
	var p: Dictionary = st["player"]
	p["scan_target"] = null
	p["scan_t"] = 0.0
	p["scan_done"] = 0
	var d: Dictionary = st["director"]
	d["t"] = 0.0
	d["faf_cd"] = 3.0
	d["event_cd"] = 40.0
	d["event_n"] = 0
	st["jam_spawn_cd"] = 0.0
	# Unit F 跨局清理集
	st["data_buf"] = 0.0
	st["data_lost"] = 0.0
	st["up_state"] = "idle"
	st["up_t"] = 0.0
	st["jam_adapt"] = 0.0
	st["jam_lvl"] = 0.0
	st["jam_interf"] = 0.0
	st["jam_glitch"] = 0.0
	var w: Dictionary = st["wing_cmd"]
	w["mode"] = "follow"
	w["tgt"] = null
	var pod: Dictionary = st["pod"]
	pod["on"] = false
	pod["cam"] = false
	st["fl_assist"] = false
	var y: Dictionary = st["yuki"]
	y["active"] = false
	y["t"] = 0.0
	y["dur"] = 0.0
	y["cool"] = 0.0
	y["blend"] = 0.0
	y["mode"] = ""
	y["msl"] = null
	var a: Dictionary = st["autorun"]
	a["on"] = false
	a["authority"] = "YUKIKAZE"
	a["state"] = "PATROL_HIGH"
	a["state_t"] = 0.0
	a["t"] = 0.0
	a["override_t"] = 0.0
	a["blend"] = 0.0
	a["stick_t"] = 0.0
	a["threat"] = null
	a["threat_d"] = 1e18
	a["scan_tgt"] = null
	a["scan_d"] = 1e18
	a["gcas"] = 0.0
	a["gcas_t"] = 0.0
	a["swim"] = ""
	a["swim_t"] = 0.0
	a["maneuver"] = ""
	a["flare_t"] = 0.0
	a["radio_t"] = 0.0
	var l: Dictionary = st["link"]
	l["state"] = "BUFFER"
	l["sig"] = 0.0
	l["relay_t"] = 0.0
	l["lost_t"] = 0.0
	l["ok_t"] = 0.0
	l["node"] = ""
	l["jammed"] = false
	l["penalty"] = 0.0
	st["last_link_state"] = "BUFFER"
	var rl: Dictionary = st["relay"]
	rl["dist"] = 0.0
	rl["bearing"] = 0.0
	rl["siege_cd"] = 55.0
	var ei: Dictionary = st["env_i"]
	ei["interf"] = 0.0
	ei["road_dist"] = 99999.0
	ei["emp"] = 0.0
	ei["emp_cd"] = 50.0
	p["ab"] = false
	p["brake"] = false
	st["rescue_t"] = 0.0
	var pc: Dictionary = st["photo_cam"]
	pc["on"] = false
	var oc: Dictionary = st["obs_cam"]
	oc["on"] = false
	st["hud_visible"] = bool(st["game_opts"].get("hud", true))

## startGame 11497 + setMode 11886 移植：mode 路由（recon/banshee → startGame；
## faf → fafEnter 事件）。 spawns/banner/text 以事件发出。
static func start_game(st: Dictionary, mode: String, banshee: bool = false) -> void:
	if mode == "faf":
		# setMode('faf')：相机/HUD 复位 + 音量恢复 + fafRestore/fafEnter
		(st["events"] as Array).clear()
		_ev(st, "restore_cam")
		_ev(st, "hud_visible", {"v": bool(st["game_opts"].get("hud", true))})
		var go: Dictionary = st["game_opts"]
		_ev(st, "set_master_vol", {"v": float(go.get("vol", 0.6)), "ramp": 0.4})
		_ev(st, "mode", {"mode": "faf"})
		_ev(st, "screen", {"screen": "game"})
		st["mode"] = "faf"
		st["state"] = "playing"
		return
	var is_banshee: bool = banshee or mode == "banshee"
	(st["events"] as Array).clear()
	_ev(st, "spawn", {"what": "awacs"})
	_ev(st, "spawn", {"what": "b4"})
	_ev(st, "radio_reset")
	reset_game(st)
	st["mode"] = "recon" if not is_banshee else "banshee"
	var p: Dictionary = st["player"]
	p["x"] = 0.0
	p["y"] = 10500.0
	p["z"] = 0.0
	p["speed"] = 320.0
	p["hp"] = 100.0
	p["shield"] = 50.0
	p["alive"] = true
	p["inv"] = 1.0
	p["fire_cd"] = 0.0
	p["gun_heat"] = 0.0
	p["gun_hot"] = false
	p["vx"] = 0.0
	p["vy"] = 0.0
	p["vz"] = -120.0
	st["score"] = 0
	st["kills"] = 0
	var tc: Dictionary = st["tgt_cam"]
	tc["on"] = false
	tc["tgt"] = null
	tc["blend"] = 0.0
	p["msl"] = 12
	st["mission_t"] = 480.0 if is_banshee else 360.0
	st["mission_max"] = st["mission_t"]
	st["gameover_timer"] = 0.0
	_ev(st, "spawn", {"what": "friendly", "n": 2})
	_ev(st, "spawn", {"what": "ciws"})
	if is_banshee:
		_ev(st, "spawn", {"what": "banshee", "n": 1})
		_ev(st, "banner", {"text": "WARNING // 巨型空中航母 BANSHEE", "dur": 3.0})
	else:
		_ev(st, "banner", {"text": "任务开始 // 扫描并回传数据", "dur": 2.5})
	_ev(st, "spawn", {"what": "bg_banshee"})
	_ev(st, "text", {"text": "FAF 中队已进入空域", "color": "hud"})
	_ev(st, "text", {"text": "保持准星在目标上完成扫描", "color": "hudAmber"})
	if not bool(st["tutorial_recon_shown"]):
		st["tutorial_recon_shown"] = true
		_ev(st, "tutorial", {"key": "recon"})
		_ev(st, "text", {"text": "教学 // 3 吊舱下视扫描 · 100% 后自动上传数据", "color": "hudAmber"})
		_ev(st, "text", {"text": "教学 // Tab 锁定 · J 导弹 · H 隐显 HUD · O 观察目标", "color": "hud"})
	st["state"] = "playing"
	_ev(st, "screen", {"screen": "game"})

## endGame 11535 移植。
static func end_game(st: Dictionary, success: bool, reason: String = "") -> void:
	if str(st["state"]) != "playing":
		return
	st["state"] = "over"
	var p: Dictionary = st["player"]
	var elapsed := float(st["mission_max"]) - float(st["mission_t"])
	var detail := "机体损毁，数据部分回收"
	if reason == "timeout":
		detail = "任务超时，观测数据未完整回传"
	elif success:
		detail = "观测数据已回传 FAF 情报部"
	var res := {
		"score": int(st["score"]), "scan_done": int(p.get("scan_done", 0)),
		"kills": int(st["kills"]),
		"time_str": "%02d:%02d" % [int(elapsed / 60.0), int(elapsed) % 60],
		"detail": detail,
	}
	if int(st["score"]) > int(st["best"]):
		st["best"] = int(st["score"])
	_ev(st, "screen", {"screen": "over", "title": "侦察任务完成" if success else "任务失败",
		"sub": "MISSION COMPLETE" if success else "MISSION FAILED", "result": res})

## toMenu 11563 移植。
static func to_menu(st: Dictionary) -> void:
	_ev(st, "restore_cam")
	st["mode"] = "title"
	st["state"] = "menu"
	_ev(st, "screen", {"screen": "start"})

## togglePause 11581 移植（含指针锁释放请求为数据事件）。
static func toggle_pause(st: Dictionary) -> void:
	if str(st["state"]) == "playing":
		st["state"] = "paused"
		var go: Dictionary = st["game_opts"]
		_ev(st, "set_master_vol", {"v": float(go.get("vol", 0.6)) * 0.25, "ramp": 0.3})
		_ev(st, "exit_pointer_lock")
		_ev(st, "screen", {"screen": "pause"})
	elif str(st["state"]) == "paused":
		st["state"] = "playing"
		var go2: Dictionary = st["game_opts"]
		_ev(st, "set_master_vol", {"v": float(go2.get("vol", 0.6)), "ramp": 0.3})
		_ev(st, "screen", {"screen": "game"})

## diffMul / shieldRegenMul（gameOpts.diff 驱动；上游消费点在敌机伤害/护盾回充）。
static func diff_mul(st: Dictionary) -> float:
	match str(st["game_opts"].get("diff", "normal")):
		"easy":
			return 0.7
		"hard":
			return 1.35
	return 1.0

static func shield_regen_mul(st: Dictionary) -> float:
	match str(st["game_opts"].get("diff", "normal")):
		"easy":
			return 1.7
		"hard":
			return 0.5
	return 1.0