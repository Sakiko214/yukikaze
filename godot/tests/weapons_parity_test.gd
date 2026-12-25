# weapons_parity_test.gd — 武器/导弹制导律严格平价回放（P2b-LOGIC 最后一块行为契约）。
#
# 参考源：tests/parity/weapons_ref.json（gen_ref3.js 从 C:/pinoeer/自制游戏/index.html
# 提取 updateBullets/updateMissiles/firePlayer/fireMissiles/dropFlares/updateFx 真源文本，
# vm 沙箱 + 桩化状态，dt=1/60 × 600 步 × 3 场景）。本测试以相同注入状态形状回放
# 已提交 weapons.gd（fire_bullet/fire_missile/drop_flare/update_bullets/update_missiles/
# update_flares），逐段比对。
#
# == 容差依据（TOL = 1e-3 绝对）==
#   本构建 real_t 为单精度：weapons.gd 的 f/r 经 Vector3 传入（f32 分量；本测试场景
#   f=(0,0,-1)/r=(1,0,0) 为 f32 精确值——identity 四元数）；标量字段为 GDScript float
#   （f64，实证与 JS 一致）。连续量（位置/速度/时间）的唯一 libm 差异源 = 热诱弹阻力
#   pow(0.94, dt*60)（JS Math.pow vs GDScript pow 可能 1 ulp）→ 1e-3 绝对容差吸收
#   （实测最大偏差远小于此；超出即真定律分歧 → FAIL）。离散量（hp/shield/inv/msl/
#   flareN/score/kills/jam_adapt/alive/dying/计数）精确相等。
#
# == 全局字段跳过 ==
#   ref globals[9] msWarnCd / globals[10] hurtT：移植略（weapons.gd 720 注释——
#   仅驱动 radio/表现层，无逻辑副作用）。其余 10 个全局字段精确比对。
#
# == 偏差记录（与 meta3.json 同步）==
#   1. m.life 死检查：参考源（main 检出）与移植均含（移植 1:1 保留，注释「死代码」）；
#      loop 分支 index.html（fdde0b3）已删除——三者行为恒等（life 全树无递减）。
#   2. updateMissiles 空 if 块（tgt 恒真 + 空体）：参考源含、移植含、loop 已删——中性。
#   3. 移植 update_bullets 不含 updateBanBullets 调用（参考源沙箱亦以 no-op 桩对称化；
#      banPool 全场景为空）。
#   4. 移植 hurt_player 略上游死亡分支（hp≤0 → alive=false + gameoverTimer）与
#      MODE/faf 重生分支——本测试场景玩家 hp 恒 >0（至多 12×命中数 < 100），不触发；
#      死亡分支由 weapons_test（49/49）覆盖。
#   5. f/r 经 Vector3 f32 量化（见容差依据）；两侧消费同值。
#
# 运行：C:/pinoeer/tools/godot/godot_console.exe --headless --path godot
#       -s tests/weapons_parity_test.gd   （退出码 0 当且仅当全过）
extends SceneTree

const Weapons := preload("res://scripts/combat/weapons.gd")

const DT := 1.0 / 60.0
const STEPS := 600
const TOL := 1e-3
# ref globals 布局：[score,kills,jamAdapt,combatKills,losBlocks,misses,crashes,
#   mslHit,mslSelf,msWarnCd,hurtT,facDestroyed]——9/10 移植略（见头注释）。
const GLOB_CMP := [0, 1, 2, 3, 4, 5, 6, 7, 8, 11]

var _fails := 0
var _max_delta := 0.0
var ref: Dictionary
var _lcg_box := {"s": 987654321}
var _rng_fn: Callable
var _terr_fn: Callable
var _next_id := 1000

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _init() -> void:
	ref = JSON.parse_string(FileAccess.get_file_as_string("res://tests/parity/weapons_ref.json"))
	if ref == null or not (ref is Dictionary):
		print("FAIL: weapons_ref.json parse")
		quit(1)
		return
	_ck(String(ref.get("format", "")) == "weapons_ref_v1", "ref format weapons_ref_v1")
	_ck(absf(float(ref.get("dt", 0.0)) - DT) < 1e-15, "ref dt == 1/60")
	_ck(int(ref.get("steps", 0)) == STEPS, "ref steps == 600")
	# JS 双精度 LCG 语义（fmod 路径——与 banshee_model.lcg 同律；vm 沙箱用真实 JS 运算）
	_rng_fn = func() -> float:
		var prod := float(_lcg_box.s) * 1103515245.0 + 12345.0
		var r: float = fmod(prod, 2147483648.0)
		_lcg_box.s = int(r)
		return float(_lcg_box.s) / float(0x7fffffff)
	_terr_fn = func(_x: float, _z: float) -> float:
		return 100.0
	var scens: Array = ref.get("scenarios", [])
	_ck(scens.size() == 3, "3 scenarios in ref")
	for scen in scens:
		var sd: Dictionary = scen
		var name := String(sd.get("scenario", ""))
		_next_id = 1000
		_lcg_box.s = 987654321
		if name == "straight_shot":
			_replay(sd, 0)
		elif name == "lead_shot":
			_replay(sd, 1)
		elif name == "missile_maneuver":
			_replay(sd, 2)
		else:
			_ck(false, "unknown scenario: " + name)
	print("weapons_parity_test: max_continuous_delta=" + str(_max_delta) + " fails=%d" % _fails)
	quit(0 if _fails == 0 else 1)

# ---------------------------------------------------------------------------
# 状态构建（weapons.gd state Dictionary 注入契约）
# ---------------------------------------------------------------------------

func _mk_state(enemy: Dictionary, msl: int) -> Dictionary:
	var q_id := Quaternion(0.0, 0.0, 0.0, 1.0)
	return {
		"player": {"x": 0.0, "y": 500.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
			"alive": true, "msl": msl, "flare_n": 128, "hp": 100.0, "shield": 0.0,
			"inv": 0.0, "r": 14.0, "hit_r": 14.0, "fire_cd": 0.0, "gun_hot": false,
			"scan_target": null, "scan_t": 0.0},
		"f": Weapons.player_forward(q_id),
		"r": Weapons.player_right(q_id),
		"p_bullets": [], "e_bullets": [], "enemies": [enemy], "friendlies": [],
		"facilities": [], "fake_echoes": [], "missiles": [], "flares": [],
		"flare_pool": Weapons._new_flare_pool(),
		"banshee": null, "jam_adapt": 0.0, "score": 0, "kills": 0,
		"combat_stats": {"kills": 0}, "fac_stats": {"destroyed": 0},
		"mask_stats": {"los_blocks": 0, "misses": 0, "crashes": 0},
		"ban_stats": {"msl_hit": 0, "msl_self": 0},
		"diff_mul": 1.0,
		"terrain_h": _terr_fn, "rng": _rng_fn,
		"flare_cd_t": 0.0, "flare_held": false,
		"mode": "recon", "game_state": "playing", "pod_on": false,
	}

func _mk_enemy(x: float, z: float, hp: float) -> Dictionary:
	return {"x": x, "y": 500.0, "z": z, "hp": hp, "alive": true, "dying": 0.0,
		"r": 14.0, "flash": 0.0, "type": "jam", "ai": "jam", "score": 100,
		"special": false, "__id": 0}

func _tag(arr: Array) -> void:
	for e in arr:
		var ed: Dictionary = e
		if not ed.has("__id"):
			ed["__id"] = _next_id
			_next_id += 1

# ---------------------------------------------------------------------------
# 快照（与 gen_ref3.js snap() 逐字段镜像）
# ---------------------------------------------------------------------------

func _snap(st: Dictionary) -> Dictionary:
	var pb: Array = []
	for b in st.get("p_bullets", []):
		var bd: Dictionary = b
		if bool(bd.get("alive", true)):
			pb.append([bd.get("__id"), bd.get("x"), bd.get("y"), bd.get("z"),
					bd.get("vx"), bd.get("vy"), bd.get("vz"), bd.get("t"), bd.get("life")])
	var eb: Array = []
	for b in st.get("e_bullets", []):
		var bd2: Dictionary = b
		if bool(bd2.get("alive", true)):
			eb.append([bd2.get("__id"), bd2.get("x"), bd2.get("y"), bd2.get("z"),
					bd2.get("vx"), bd2.get("vy"), bd2.get("vz"), bd2.get("t"), bd2.get("life")])
	var ms: Array = []
	for m in st.get("missiles", []):
		var md: Dictionary = m
		ms.append([md.get("__id"), md.get("x"), md.get("y"), md.get("z"),
				md.get("vx"), md.get("vy"), md.get("vz"), md.get("t"), md.get("boost"),
				1 if bool(md.get("alive", true)) else 0,
				1 if md.get("target", null) != null else 0])
	var fl: Array = []
	for f in st.get("flares", []):
		var fd: Dictionary = f
		var ta := 0
		var tt := -1.0
		for tp in fd.get("trail", []):
			var tpd: Dictionary = tp
			if bool(tpd.get("alive", false)):
				ta += 1
				if tt < 0.0:
					tt = float(tpd.get("t", 0.0))
		fl.append([fd.get("__id"), fd.get("x"), fd.get("y"), fd.get("z"),
				fd.get("vx"), fd.get("vy"), fd.get("vz"), fd.get("t"),
				1 if bool(fd.get("alive", true)) else 0, fd.get("trail_t"),
				String(fd.get("own", "")), ta, tt])
	var en: Array = []
	for e in st.get("enemies", []):
		var ed3: Dictionary = e
		en.append([ed3.get("__id"), ed3.get("x"), ed3.get("y"), ed3.get("z"),
				ed3.get("hp"), ed3.get("flash"),
				1 if bool(ed3.get("alive", true)) else 0, ed3.get("dying")])
	var p: Dictionary = st.get("player", {})
	var msx: Dictionary = st.get("mask_stats", {})
	var bsx: Dictionary = st.get("ban_stats", {})
	var csx: Dictionary = st.get("combat_stats", {})
	var fsx: Dictionary = st.get("fac_stats", {})
	return {
		"pBullets": pb, "eBullets": eb, "missiles": ms, "flares": fl, "enemies": en,
		"player": [p.get("hp"), p.get("shield"), p.get("inv"), p.get("msl"),
				p.get("flare_n"), 1 if bool(p.get("alive", true)) else 0],
		"globals": [st.get("score"), st.get("kills"), st.get("jam_adapt"),
				csx.get("kills"), msx.get("los_blocks"), msx.get("misses"),
				msx.get("crashes"), bsx.get("msl_hit"), bsx.get("msl_self"),
				0.0, 0.0, fsx.get("destroyed")],
	}

# ---------------------------------------------------------------------------
# 事件派生（与 gen_ref3.js 规则逐条镜像）
# ---------------------------------------------------------------------------

func _derive_events(prev: Dictionary, cur: Dictionary, step: int) -> Array:
	var ev: Array = []
	var pe: Dictionary = {}
	for e in prev.get("enemies", []):
		var ea: Array = e
		pe[int(ea[0])] = ea
	for e in cur.get("enemies", []):
		var ea2: Array = e
		var id := int(ea2[0])
		if not pe.has(id):
			continue
		var p0: Array = pe[id]
		if float(ea2[4]) < float(p0[4]):
			ev.append({"kind": "bullet_hit", "step": step, "target": id})
		if int(ea2[6]) == 0 and int(p0[6]) == 1:
			ev.append({"kind": "friendly_gone", "step": step, "target": id})
		if float(p0[7]) <= 0.0 and float(ea2[7]) > 0.0:
			ev.append({"kind": "kill", "step": step, "target": id})
	var pp: Array = prev.get("player", [])
	var cp: Array = cur.get("player", [])
	if float(cp[0]) < float(pp[0]) or float(cp[1]) < float(pp[1]):
		ev.append({"kind": "player_hit", "step": step})
	var pm: Dictionary = {}
	for m in prev.get("missiles", []):
		var ma: Array = m
		pm[int(ma[0])] = ma
	for m in cur.get("missiles", []):
		var ma2: Array = m
		var id2 := int(ma2[0])
		if pm.has(id2) and int(pm[id2][9]) == 1 and int(ma2[9]) == 0:
			ev.append({"kind": "missile_detonate", "step": step, "id": id2})
	for id3 in pm:
		var found := false
		for m in cur.get("missiles", []):
			if int((m as Array)[0]) == int(id3):
				found = true
				break
		if not found:
			ev.append({"kind": "missile_gone", "step": step, "id": int(id3)})
	var pf: Dictionary = {}
	for f in prev.get("flares", []):
		var fa: Array = f
		pf[int(fa[0])] = fa
	for f in cur.get("flares", []):
		var fa2: Array = f
		var id4 := int(fa2[0])
		if pf.has(id4) and int(pf[id4][8]) == 1 and int(fa2[8]) == 0:
			ev.append({"kind": "flare_expired", "step": step, "id": id4})
	for id5 in pf:
		var found2 := false
		for f in cur.get("flares", []):
			if int((f as Array)[0]) == int(id5):
				found2 = true
				break
		if not found2:
			ev.append({"kind": "flare_gone", "step": step, "id": int(id5)})
	var pg: Array = prev.get("globals", [])
	var cg: Array = cur.get("globals", [])
	if float(cg[4]) > float(pg[4]):
		ev.append({"kind": "los_block", "step": step})
	if float(cg[6]) > float(pg[6]):
		ev.append({"kind": "terrain_crash", "step": step})
	return ev

func _ev_key(e: Dictionary) -> String:
	var parts: Array = [String(e.get("kind", "")), str(int(e.get("step", -1)))]
	if e.has("id"):
		parts.append(str(int(e.get("id"))))
	if e.has("target"):
		parts.append(str(int(e.get("target"))))
	return "|".join(parts)

# ---------------------------------------------------------------------------
# 比对
# ---------------------------------------------------------------------------

func _cmp_cont(a: Variant, b: Variant, ctx_msg: String) -> void:
	var d := absf(float(a) - float(b))
	if d > _max_delta:
		_max_delta = d
	_ck(d <= TOL, ctx_msg + " delta " + str(d) + " > " + str(TOL))

func _cmp_exact(a: Variant, b: Variant, ctx_msg: String) -> void:
	_ck(a == b, "%s exact mismatch: %s vs %s" % [ctx_msg, str(a), str(b)])

func _cmp_entity_list(ref_list: Array, port_list: Array, ctx_msg: String,
		cont_from: int, cont_to: int, exact_idx: Array) -> void:
	var rm: Dictionary = {}
	for e in ref_list:
		var ea: Array = e
		rm[int(ea[0])] = ea
	var pm: Dictionary = {}
	for e in port_list:
		var ea2: Array = e
		pm[int(ea2[0])] = ea2
	_ck(rm.size() == pm.size(), "%s entity count %d vs %d" % [ctx_msg, rm.size(), pm.size()])
	for id in rm:
		if not pm.has(id):
			_ck(false, "%s entity %s missing in port" % [ctx_msg, str(id)])
			continue
		var r0: Array = rm[id]
		var p0: Array = pm[id]
		for i in range(cont_from, cont_to + 1):
			_cmp_cont(r0[i], p0[i], "%s entity %s field %d" % [ctx_msg, str(id), i])
		for i in exact_idx:
			_cmp_exact(r0[i], p0[i], "%s entity %s field %d" % [ctx_msg, str(id), i])

func _cmp_traces(ref_trace: Array, port_trace: Array, name: String) -> void:
	_ck(ref_trace.size() == port_trace.size(), "%s trace length" % name)
	var n := mini(ref_trace.size(), port_trace.size())
	for i in n:
		var rs: Dictionary = ref_trace[i]
		var ps: Dictionary = port_trace[i]
		var step := int(rs.get("step", i))
		_cmp_entity_list(rs.get("pBullets", []), ps.get("pBullets", []),
				"%s step %d pBullets" % [name, step], 1, 7, [])
		_cmp_entity_list(rs.get("eBullets", []), ps.get("eBullets", []),
				"%s step %d eBullets" % [name, step], 1, 7, [])
		_cmp_entity_list(rs.get("missiles", []), ps.get("missiles", []),
				"%s step %d missiles" % [name, step], 1, 8, [9, 10])
		_cmp_entity_list(rs.get("flares", []), ps.get("flares", []),
				"%s step %d flares" % [name, step], 1, 9, [10, 11])
		# flare trailT0（field 12）连续量
		var rfl: Array = rs.get("flares", [])
		var pfl: Array = ps.get("flares", [])
		var rfm: Dictionary = {}
		for e in rfl:
			var ea: Array = e
			rfm[int(ea[0])] = ea
		for e in pfl:
			var ea2: Array = e
			var id := int(ea2[0])
			if rfm.has(id) and float(rfm[id][12]) >= 0.0 and float(ea2[12]) >= 0.0:
				_cmp_cont(rfm[id][12], ea2[12], "%s step %d flare %d trailT0" % [name, step, id])
		_cmp_entity_list(rs.get("enemies", []), ps.get("enemies", []),
				"%s step %d enemies" % [name, step], 1, 3, [4, 5, 6, 7])
		# player：全离散精确
		var rp: Array = rs.get("player", [])
		var pp2: Array = ps.get("player", [])
		for j in 6:
			_cmp_exact(rp[j], pp2[j], "%s step %d player[%d]" % [name, step, j])
		# globals：GLOB_CMP 精确
		var rg: Array = rs.get("globals", [])
		var pg2: Array = ps.get("globals", [])
		for gi in GLOB_CMP:
			_cmp_exact(rg[gi], pg2[gi], "%s step %d globals[%d]" % [name, step, gi])

# ---------------------------------------------------------------------------
# 回放
# ---------------------------------------------------------------------------

func _replay(sd: Dictionary, mode: int) -> void:
	var name := String(sd.get("scenario", ""))
	var ref_trace: Array = sd.get("trace", [])
	var ref_events: Array = sd.get("events", [])
	var st: Dictionary
	if mode == 0:
		st = _mk_state(_mk_enemy(0.0, -1200.0, 300.0), 0)
	elif mode == 1:
		st = _mk_state(_mk_enemy(300.0, -1200.0, 300.0), 0)
	else:
		st = _mk_state(_mk_enemy(0.0, -2500.0, 60.0), 4)
	var port_trace: Array = []
	var port_events: Array = []
	var prev: Dictionary = {}
	for step in STEPS:
		var t := float(step) * DT
		# —— 场景驱动（更新前：输入事件位置，与 gen_ref3 镜像）——
		if mode == 0:
			if step % 3 == 0:
				_tag(Weapons.fire_bullet(st))
			if step == 60 or step == 130:
				_tag(Weapons.drop_flare(st))
		elif mode == 1:
			var e0: Dictionary = st["enemies"][0]
			e0["x"] = float(e0.get("x", 0.0)) + -300.0 * DT
			if step % 3 == 0:
				_tag(Weapons.fire_bullet(st))
		else:
			var e1: Dictionary = st["enemies"][0]
			e1["x"] = 300.0 if int(floor(t / 3.0)) % 2 == 0 else -300.0
			if step == 0 or step == 300:
				_tag(Weapons.fire_missile(st, st["enemies"][0]))
			if step == 120:
				var hm := {"x": 300.0, "y": 520.0, "z": 1800.0, "vx": -165.0,
					"vy": -11.0, "vz": -990.0, "hostile": true, "turn": 2.6,
					"spd": 400.0, "life": 4.5, "t": 0.0, "boost": 0.3,
					"target": st["player"], "trail": [], "alive": true, "faf": true}
				(st["missiles"] as Array).append(hm)
				_tag(st["missiles"])
			if step == 240:
				_tag(Weapons.drop_flare(st))
		_tag(st.get("missiles", []))
		_tag(st.get("p_bullets", []))
		_tag(st.get("flares", []))
		# —— 更新（上游主循环次序：updateBullets → updateMissiles → updateFx）——
		Weapons.update_bullets(st, DT)
		Weapons.update_missiles(st, DT)
		Weapons.update_flares(st, DT)
		# —— 快照 + 事件 ——
		var cur := _snap(st)
		if prev.is_empty() == false:
			for e in _derive_events(prev, cur, step):
				port_events.append(e)
		port_trace.append(cur)
		prev = cur
	# —— 比对 ——
	_cmp_traces(ref_trace, port_trace, name)
	var ref_keys: Array = []
	for e in ref_events:
		ref_keys.append(_ev_key(e as Dictionary))
	var port_keys: Array = []
	for e in port_events:
		port_keys.append(_ev_key(e as Dictionary))
	_ck(ref_keys == port_keys,
		"%s event sequence parity (ref %d vs port %d; first diff @%d)" % [
			name, ref_keys.size(), port_keys.size(),
			_first_diff(ref_keys, port_keys)])

func _first_diff(a: Array, b: Array) -> int:
	var n := mini(a.size(), b.size())
	for i in n:
		if a[i] != b[i]:
			return i
	return n