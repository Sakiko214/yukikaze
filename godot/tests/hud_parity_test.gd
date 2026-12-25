# hud_parity_test.gd — STRICT parity: hud_ref.json (gen_ref2.js, Three.js original) vs the
# committed hud_data.gd build_hud_data, field-by-field with float tolerance.
# 运行：C:\pinoeer\tools\godot\godot_console.exe --headless --path <godot> -s tests/hud_parity_test.gd
# 快照：empty / five（5 敌 + 锁定 + pod + tgtCam + 文本）/ jam（glitch+噪点抖动，LCG 复算对 ref 校验）。
# 偏差文档在案：
#  · 池化分配：上游原字面量、移植 _rel_alloc/_log_alloc 池——值必须一致、分配剖面可不同
#    （双跑确定性断言）；
#  · contacts range/bearing 为移植附加（上游 rel() 仅 dx/dz）——law: range=hypot, bearing=atan2(dx,dz)；
#  · uplink/link 区分：上游原 `link` 重复键（对象被字符串 shadow，09c14ef 前），移植镜像修复后形态
#    （link 对象 + uplink 字符串）——断言 port.link==ref.link 对象 且 port.uplink==输入字符串；
#  · log life<=0：上游保留（alpha 0 不可见行），移植丢弃——比较时 ref 侧过滤 life>0；
#  · mask/ewNear：移植为调用方预计算透传（state.mask_agl/mask/ew_near），用 ref 值回喂断言透传；
#  · RNG 隔离：glitch/噪点抖动上游 Math.random（ref=seeded LCG），移植 Godot RNG（rng_seed）——
#    jam 快照对 ref 用 LCG 复算校验上游律；移植侧断言计数/确定性/边界。
extends SceneTree

const TOL := 1e-6
var _fails := 0
var _lcg_s := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _lcg_init(seed_v: int) -> void:
	_lcg_s = seed_v & 0xFFFFFFFF

func _lcg_rand() -> float:
	_lcg_s = (_lcg_s * 1664525 + 1013904223) & 0xFFFFFFFF
	return float(_lcg_s) / 4294967296.0

func _jc(a: float, b: float) -> bool:
	return absf(a - b) <= TOL

func _i(v: Variant) -> int:
	return int(float(v)) if v != null else -999999

func _player_base() -> Dictionary:
	return {"x": 0.0, "y": 10000.0, "z": 0.0,
		"forward": {"x": 0.0, "y": 0.0, "z": -1.0},
		"hp": 100.0, "hpMax": 100.0, "shield": 50.0, "shieldMax": 50.0,
		"speed": 320.0, "vx": 0.0, "vy": 0.0, "vz": -120.0,
		"ab": false, "_gLoad": 1.2, "gunHeat": 0.3, "gunHot": false,
		"msl": 6, "mslRegen": 0.0, "scanT": 0.0, "scanTarget": null, "scanDone": 0,
		"mimicState": null, "_grounded": false, "_engOn": true}

func _five_state(ref: Dictionary) -> Dictionary:
	var f = ref.snapshots.five
	var p := _player_base()
	p["scanT"] = 1.0
	p["scanTarget"] = {"x": 100.0, "y": 9000.0, "z": -2000.0, "type": "jam"}
	var st := {
		"mode": "recon", "player": p,
		"friendlies": [
			{"x": 500.0, "y": 10000.0, "z": -1500.0, "alive": true, "type": "faf"},
			{"x": -800.0, "y": 9800.0, "z": 300.0, "alive": true, "type": "faf"},
			{"x": 100.0, "y": 10000.0, "z": 100.0, "alive": false, "type": "faf"},
		],
		"enemies": [
			{"x": 0.0, "y": 10000.0, "z": -3000.0, "alive": true, "dying": 0.0, "ai": "jam", "type": "delta", "r": 14.0},
			{"x": 2000.0, "y": 9000.0, "z": -4000.0, "alive": true, "dying": 0.0, "ai": "jam", "type": "delta", "special": true, "r": 20.0},
			{"x": -3000.0, "y": 10000.0, "z": -2000.0, "alive": true, "dying": 0.0, "ai": "jam", "type": "delta", "mimic": true, "r": 14.0},
			{"x": 1000.0, "y": 8000.0, "z": 1000.0, "alive": true, "dying": 0.0, "ai": "none", "type": "faf", "faction": "FAF", "r": 14.0},
			{"x": 5000.0, "y": 9000.0, "z": -6000.0, "alive": false, "dying": 0.0, "ai": "jam", "type": "delta", "r": 14.0},
		],
		"missiles": [{"x": 0.0, "y": 10200.0, "z": -2500.0, "hostile": true, "alive": true, "vx": 0.0, "vy": 0.0, "vz": -300.0}],
		"texts": [
			{"str": "world one", "world": true, "x": 0.0, "y": 10000.0, "z": -1000.0, "life": 0.8, "color": "#a8f0ff"},
			{"str": "screen warn", "life": 0.9, "color": "rgba(255, 107, 94, 0.95)"},
			{"str": "screen amber", "life": 0.7, "color": "rgba(255, 180, 84, 0.95)"},
			{"str": "screen expired", "life": 0.0, "color": "#a8f0ff"},
			{"str": "screen chat", "life": 1.0, "color": "#a8f0ff"},
		],
		"jam_glitch": 0.0, "gtime": 0.0,
		"env": {"interf": 0.0, "emp": 0.0}, "jam_adapt": 0.0,
		"data_buf": 62.5, "data_lost": 0.0, "uplink": "uploading",
		"wing_cmd": {"mode": "focus", "tgt": {"type": "delta", "alive": true}},
		"link": {"state": "LINK", "sig": 0.7, "node": "AWACS", "dB4": 3.0, "dAwacs": 12000.0, "lostT": 0.0, "jammed": false},
		"b4_ent": null, "yuki": {"active": true, "mode": "SCAN_POD", "blend": 0.5},
		"banshee_ref": null, "bg_banshee": null, "facilities": [], "fake_echoes": [],
		"msl_target": {"x": 0.0, "y": 10000.0, "z": -3000.0, "alive": true, "hp": 30.0, "maxHp": 60.0, "vx": 0.0, "vy": 0.0, "vz": -200.0, "ai": "jam"},
		"lock_t": 0.8, "alt_warn": false,
		"pod": {"on": true, "cam": false, "fov": 30.0, "pitch": -1.0},
		"tgt_cam": {"on": true, "tgt": {"x": 0.0, "y": 10000.0, "z": -3000.0, "alive": true, "hp": 30.0, "maxHp": 60.0, "vx": 0.0, "vy": 0.0, "vz": -200.0}, "blend": 0.4},
		"combat_stats": {"shots": 40, "hits": 12, "kills": 3},
		"score": 1500.0, "mission_t": 300.0, "flare_cd": 0.0,
		"faf_zoom_held": false, "faf_look_on": false,
		"mask_agl": float(f.mask.agl), "mask": f.mask, "ew_near": bool(f.ewNear),
		"rng_seed": null,
	}
	return st

func _init() -> void:
	var ref = JSON.parse_string(FileAccess.get_file_as_string("res://tests/parity/hud_ref.json"))
	_ck(ref != null, "hud_ref.json parses")
	if ref == null:
		quit(1)
		return
	_t_empty(ref)
	_t_five(ref)
	_t_jam(ref)
	print("hud_parity_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _cmp_contact(ck_id: String, got_v, ref_v) -> void:
	var g: Dictionary = got_v
	var r: Dictionary = ref_v
	_ck(_jc(float(g.dx), float(r.dx)) and _jc(float(g.dz), float(r.dz)),
		"hud %s rel dx/dz (%s vs %s)" % [ck_id, str(g), str(r)])
	# 移植附加 range/bearing law（上游 rel() 仅 dx/dz）
	_ck(_jc(float(g.range), sqrt(float(g.dx) * float(g.dx) + float(g.dz) * float(g.dz))),
		"hud %s range law" % ck_id)
	_ck(_jc(float(g.bearing), atan2(float(g.dx), float(g.dz))),
		"hud %s bearing law" % ck_id)

func _t_empty(ref: Dictionary) -> void:
	var f = ref.snapshots.empty
	var st := {
		"mode": "recon", "player": _player_base(),
		"friendlies": [], "enemies": [], "missiles": [], "texts": [],
		"jam_glitch": 0.0, "gtime": 0.0, "env": {"interf": 0.0, "emp": 0.0},
		"jam_adapt": 0.0, "data_buf": 0.0, "data_lost": 0.0, "uplink": "idle",
		"wing_cmd": {"mode": "follow", "tgt": null},
		"link": {"state": "BUFFER", "sig": 0.0, "node": "", "dB4": 0.0, "dAwacs": 0.0, "lostT": 0.0, "jammed": false},
		"b4_ent": null, "yuki": {"active": false, "mode": "", "blend": 0.0},
		"banshee_ref": null, "bg_banshee": null, "facilities": [], "fake_echoes": [],
		"msl_target": null, "lock_t": 0.0, "alt_warn": false,
		"pod": {"on": false, "cam": false, "fov": 28.0, "pitch": -1.25},
		"tgt_cam": null, "combat_stats": {"shots": 0, "hits": 0, "kills": 0},
		"score": 0.0, "mission_t": 300.0, "flare_cd": 0.0,
		"faf_zoom_held": false, "faf_look_on": false,
		"mask_agl": float(f.mask.agl), "mask": f.mask, "ew_near": bool(f.ewNear),
		"rng_seed": null,
	}
	var out = HudData.build_hud_data(st)
	_ck(str(out.warn) == str(f.warn), "hud empty warn (%s vs %s)" % [str(out.warn), str(f.warn)])
	_ck(out.radar.faf.size() == 0 and out.radar.jam.size() == 0, "hud empty radar empty")
	_ck(out.log.size() == 0, "hud empty log empty")
	_ck(_jc(float(out.heading), float(f.heading)), "hud empty heading")
	_ck(str(out.uplink) == "idle" and out.link.state == "BUFFER", "hud empty uplink/link distinction")

func _t_five(ref: Dictionary) -> void:
	var f = ref.snapshots.five
	var st := _five_state(ref)
	var out = HudData.build_hud_data(st)
	# 池化分配偏差：双跑确定性
	var out2 = HudData.build_hud_data(st)
	_ck(str(out) == str(out2), "hud five pooling determinism (double run identical)")
	for key in ["mode", "warn"]:
		_ck(str(out[key]) == str(f[key]), "hud five %s (%s vs %s)" % [key, str(out[key]), str(f[key])])
	for key in ["hp", "hpNum", "shd", "shdNum", "spd", "alt", "g", "gunHeat",
			"msl", "mslMax", "mslReady", "flares", "flaresMax", "flareCd", "flareCdMax",
			"missionT", "data", "scanDone", "scanTotal", "heading",
			"buffer", "lost", "adapt", "glitch", "interf", "emp"]:
		_ck(_jc(float(out[key]), float(f[key])), "hud five %s (%s vs %s)" % [key, str(out[key]), str(f[key])])
	for i in out.radar.faf.size():
		_cmp_contact("five faf[%d]" % i, out.radar.faf[i], f.radar.faf[i])
	for i in out.radar.jam.size():
		_cmp_contact("five jam[%d]" % i, out.radar.jam[i], f.radar.jam[i])
	_ck(out.radar.fafN == _i(f.radar.fafN) and out.radar.jamN == _i(f.radar.jamN),
		"hud five radar counts")
	_ck(_jc(float(out.radar.altDiff), float(f.radar.altDiff)) and _jc(float(out.radar.yaw), float(f.radar.yaw)),
		"hud five radar altDiff/yaw")
	# mslWarn / lock / pod / tgtCam 块
	var mw = out.mslWarn
	_ck(mw != null and _jc(float(mw.brg), float(f.mslWarn.brg)) and _jc(float(mw.dist), float(f.mslWarn.dist)),
		"hud five mslWarn")
	var lk = out.lock
	_ck(lk != null and _jc(float(lk.dist), float(f.lock.dist)) and str(lk.type) == str(f.lock.type)
		and _jc(float(lk.hpFrac), float(f.lock.hpFrac)) and _jc(float(lk.lx), float(f.lock.lx))
		and _jc(float(lk.ly), float(f.lock.ly)) and _jc(float(lk.lz), float(f.lock.lz)),
		"hud five lock block")
	var pd = out.pod
	_ck(pd != null and _jc(float(pd.fov), float(f.pod.fov)) and _i(pd.pitchDeg) == _i(f.pod.pitchDeg)
		and _jc(float(pd.scanFrac), float(f.pod.scanFrac)) and _jc(float(pd.tgtDist), float(f.pod.tgtDist))
		and _i(pd.tgtAltDiff) == _i(f.pod.tgtAltDiff) and str(pd.tgtType) == str(f.pod.tgtType),
		"hud five pod block")
	var tc = out.tgtCam
	_ck(bool(tc.on) and _jc(float(tc.dist), float(f.tgtCam.dist)) and _i(tc.altDiff) == _i(f.tgtCam.altDiff)
		and _i(tc.relV) == _i(f.tgtCam.relV) and _jc(float(tc.hpFrac), float(f.tgtCam.hpFrac))
		and bool(tc.scanOk) == bool(f.tgtCam.scanOk), "hud five tgtCam block")
	# log 双侧律校验：ref = 原始律（life<=0 保留、cap3、world 排除）；
	# port = 移植律（life<=0 丢弃——偏差文档在案）+ warn law + life 钳制 + cap 3。
	var port_log: Array = []
	for i in range(st.texts.size() - 1, -1, -1):
		if port_log.size() >= 3:
			break
		var tv = st.texts[i]
		if bool(tv.get("world", false)):
			continue
		var tl := float(tv.get("life", 1.0))
		if tl <= 0.0:
			continue
		port_log.append({"text": String(tv.get("str", "")),
			"warn": bool(tv.get("warn", false)), "life": clampf(tl, 0.0, 1.0)})
	_ck(str(out.log) == str(port_log), "hud five log port law (%s vs %s)" % [str(out.log), str(port_log)])
	var ref_log_law: Array = []
	for i in range(st.texts.size() - 1, -1, -1):
		if ref_log_law.size() >= 3:
			break
		var rv2 = st.texts[i]
		if bool(rv2.get("world", false)):
			continue
		ref_log_law.append({"text": String(rv2.get("str", "")),
			"warn": String(rv2.get("color", "")) == "rgba(255, 107, 94, 0.95)"
				or String(rv2.get("color", "")) == "rgba(255, 180, 84, 0.95)",
			"life": clampf(float(rv2.get("life", 1.0)), 0.0, 1.0)})
	_ck(str(f.log) == str(ref_log_law), "hud five log ref law (original keeps life<=0)")
	# uplink/link 区分
	_ck(str(out.uplink) == "uploading", "hud five uplink string passthrough (B2)")
	_ck(str(out.link.state) == "LINK" and _jc(float(out.link.sig), 0.7) and str(out.link.node) == "AWACS",
		"hud five link object passthrough")
	_ck(not f.has("uplink"), "hud five ref lacks uplink key (shadowed duplicate, pre-09c14ef)")
	# wing / engOff / mimic / yuki / autorun / relay
	_ck(str(out.wing.mode) == "focus" and _jc(float(out.relay.dist), float(f.relay.dist)), "hud five wing/relay")
	_ck(bool(out.engOff) == bool(f.engOff) and str(out.yuki.mode) == "SCAN_POD", "hud five engOff/yuki")
	_ck((out.mimic == null) == (f.mimic == null), "hud five mimic null-law")

func _t_jam(ref: Dictionary) -> void:
	var f = ref.snapshots.jam
	var st := _five_state(ref)
	st["mode"] = "recon"
	st["player"] = _player_base()
	st["friendlies"] = []
	st["enemies"] = [
		{"x": 1500.0, "y": 9500.0, "z": -2500.0, "alive": true, "dying": 0.0, "ai": "jam", "type": "delta", "r": 14.0},
		{"x": -1500.0, "y": 9500.0, "z": -2500.0, "alive": true, "dying": 0.0, "ai": "jam", "type": "delta", "special": true, "r": 20.0},
	]
	st["missiles"] = []
	st["texts"] = [{"str": "jam warn", "life": 0.5, "color": "rgba(255, 107, 94, 0.95)"}]
	st["jam_glitch"] = 1.0
	st["gtime"] = 0.01
	st["env"] = {"interf": 0.5, "emp": 0.0}
	st["jam_adapt"] = 40.0
	st["alt_warn"] = true
	st["msl_target"] = null
	st["lock_t"] = 0.0
	st["uplink"] = "idle"
	var out = HudData.build_hud_data(st)
	_ck(str(out.warn) == "alt", "hud jam warn=alt law")
	_ck(out.radar.jam.size() == f.radar.jam.size(), "hud jam contact count vs ref (%d vs %d)" % [out.radar.jam.size(), f.radar.jam.size()])
	# LCG 复算对 ref 校验上游 glitch+噪点律（seed 0x51ed2701）
	_lcg_init(0x51ed2701)
	var noise := 0.5 * 55.0 + 40.0
	var base: Array = []
	var fs := 0.0
	var fc := 1.0   # yaw=atan2(0,-1)=pi → fc=cos(pi)=-1, fs=sin(pi)=0 → 用公式重算
	var yaw := atan2(0.0, -1.0)
	fc = cos(yaw)
	fs = sin(yaw)
	for e in st["enemies"]:
		var ddx := float(e.z) - 0.0
		var ddz := float(e.x) - 0.0
		if str(e.get("ai", "")) == "jam":
			base.append({"dx": ddx * fs - ddz * fc, "dz": ddz * fs + ddx * fc})
		if bool(e.get("special", false)):
			base.append({"dx": ddx * fs - ddz * fc, "dz": ddz * fs + ddx * fc})
	# glitch 2 点（sin(0.01*20)>0）
	var glitch: Array = []
	for k in 2:
		glitch.append({"dx": -2600.0 + _lcg_rand() * 5200.0, "dz": -2600.0 + _lcg_rand() * 5200.0})
	var all_pts: Array = []
	all_pts.append_array(base)
	all_pts.append_array(glitch)
	for c in all_pts:
		c.dx += -noise + _lcg_rand() * noise * 2.0
		c.dz += -noise + _lcg_rand() * noise * 2.0
	var ok_law := true
	for i in min(all_pts.size(), f.radar.jam.size()):
		if not (_jc(float(all_pts[i].dx), float(f.radar.jam[i].dx))
			and _jc(float(all_pts[i].dz), float(f.radar.jam[i].dz))):
			ok_law = false
	_ck(ok_law, "hud jam LCG replication matches ref glitch+noise law")
	# 移植侧：rng 隔离 → 计数/确定性/边界
	var out2 = HudData.build_hud_data(st)
	_ck(str(out) == str(out2), "hud jam determinism (double run identical)")
	var bound := 6500.0 + noise + 2600.0
	for c in out.radar.jam:
		_ck(absf(float(c.dx)) <= bound and absf(float(c.dz)) <= bound, "hud jam bounds under rng isolation")
