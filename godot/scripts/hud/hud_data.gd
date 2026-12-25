# hud_data.gd — P2b-U2：index.html buildHUDData()（~11155-11310，5a6a60e -era 锚点）的纯快照移植。
# build_hud_data(state: Dictionary) -> Dictionary：无引擎/无全局依赖，状态全注入。
#
# 输入契约（state 键，全部可缺省→零值形态）：
#   player{x,y,z,forward{x,y,z}(默认0,0,-1),hp,hpMax,shield,shieldMax,speed,ab,_gLoad,gunHeat,gunHot,
#         msl,mslRegen,flareN,scanDone,scanT,scanTarget{},jamming,_grounded,_engOn,vx,vy,vz,mimicState}
#   mode('recon'|'faf')  pod{on,cam,fov,pitch}  faf_zoom_held  faf_look_on
#   enemies[] friendlies[]{alive,dying,ai,special,type,x,y,z}  missiles[]{hostile,alive,x,y,z}
#   msl_target{}|null  lock_t  alt_warn
#   texts[]{str,life,warn,world}   facilities[]{alive,confirmed,x,z,kind,faction}
#   fake_echoes[]{alive,revealed,x,z}   banshee_ref{}|null  bg_banshee{}|null
#   env{interf,emp}  jam_glitch  jam_adapt  data_buf  data_lost  uplink(字符串,默认'idle')
#   link{state,sig,node,dB4,dAwacs,lostT,jammed}  b4_ent{}|null
#   wing_cmd{mode,tgt{alive,type}}  yuki{active,mode,blend}  autorun{on,state,authority,maneuver}
#   relay{dist,bearing}  combat_stats{shots,hits,kills}  ai_dbg  gtime  mask_agl  mask{}
#   ew_near  mission_t  score  flare_cd  tgt_cam{on,tgt{...}}  rng_seed(可选)
#
# B2 契约（上游已修，镜像保留）：D.uplink 为**字符串**（'uploading'/'slow'/'hold'/'done'/'idle'，
# drawTacticalHUD 10942-43 按字符串比较取色/取文案），D.link 为**对象**（state/sig/node/dB4/
# dAwacs/lostT/jammed/b4Active）——两者永不合并；drawTacticalHUD 不得对 D.link 做 identity 比较
# （tools/check.js 守卫 5c）。
#
# 池化决策（单一一致方案：镜像上游池集合，其余每帧新建）：
#   上游为抗 JS GC 每帧 churn 池化：rel() 接触对象池（_relPool 按需增长永不收缩）、log 条目池、
#   以及五个模块单例 _mslWarnS/_lockDS/_podDS/_tgtCamS（+ _logOut 复用数组）。本移植**逐族镜像**：
#   同五族用 static 池/单例（static var，按需增长、每调用重置游标、原地 mutate），其余字典/数组
#   每调用新建——与上游分配形态一一对应。理由：Godot Dictionary 为引用语义、Array 为值语义
#   （copy-on-write），新建成本低于 JS 但主循环每帧调用一次仍会持续分配；plan §6 明确要求
#   "mutate reused Dictionary/objects, not allocate"。消费契约同上游：快照仅帧内消费
#   （drawTacticalHUD 等价物在同一帧读取），跨帧持有引用会看到下一帧的 mutate——与上游同险。
#   偏差记录：接触对象在 {dx,dz} 之外**附加** range=sqrt(dx²+dz²) 与 bearing=atan2(dx,dz)
#   （船首相对、0=前、+右）——上游 UI 经 radarXY(dx,dz) 只读 dx/dz，附加字段供 Godot UI 单位
#   做标签/箭头，dx/dz 平价不变。
#
# 其他记录在案的偏差：
#   - 空状态守卫：hpMax/shieldMax 为 0 时 hp/shd 取 0（上游 0/0=NaN 直传）。
#   - Math.round 平价：js_round = floor(v+0.5)（GDScript round 为 half-away-from-zero）。
#   - log "过期"条目（life<=0）在快照层丢弃（上游保留 life=0 的隐形行由 draw 按 alpha<=0.01 跳过；
#     快照丢弃使 Godot UI 永不见死行）。cap=3 与 world-anchored 跳过规则不变。
#   - 抖动 RNG：上游消费与 gameplay 共享的 rand() 流（plan §6 RNG 耦合风险）；本移植隔离为
#     每调用新建 RNG——state.rng_seed 存在则种子化（确定性可测），否则 randomize()。
#     无 jitter 状态（interf=0 且 jam_glitch=0）下快照天然确定。
class_name HudData
extends RefCounted

const MAX_ROWS_LOG := 3
const SCAN_TIME := 2.0
const FLARE_MAXN := 128
const FLARE_CD_MAX := 0.3
const WING_CMD_NAME := {
	"follow": "跟随编队", "free": "自由交战", "focus": "集火当前锁定", "evade": "分散规避",
}
const FAC_KIND_NAME := {
	"radar": "雷达站", "jammer": "干扰塔", "sam": "SAM 阵地", "comm": "通信塔", "bunker": "掩体/油库",
}

# ---- 池/单例（镜像上游 _relPool/_logPool/_mslWarnS/_lockDS/_podDS/_tgtCamS）----
static var _rel_pool: Array = []
static var _rel_n: int = 0
static var _log_pool: Array = []
static var _log_n: int = 0
static var _msl_warn_s: Dictionary = { "brg": 0.0, "dist": 0.0 }
static var _lock_ds: Dictionary = { "dist": 0.0, "type": "", "hpFrac": 1.0, "lx": 0.0, "ly": 0.0, "lz": 0.0 }
static var _pod_ds: Dictionary = { "fov": 0.0, "pitchDeg": 0, "scanFrac": 0.0, "scanning": false,
	"tgtDist": 0.0, "tgtAltDiff": 0, "tgtType": "--", "mimic": null }
static var _tgt_cam_s: Dictionary = { "on": false, "type": "", "dist": 0.0, "altDiff": 0, "relV": 0.0,
	"hpFrac": 1.0, "scanOk": false }

static func _clamp(v: float, lo: float, hi: float) -> float:
	return lo if v < lo else (hi if v > hi else v)

static func _js_round(v: float) -> int:
	return int(floor(v + 0.5))

static func _scan_label(t: Variant) -> String:
	match str(t):
		"faf": return "FAF 友军"
		"delta", "diamond", "crystal": return "JAM 机体"
		"elite": return "JAM 精英"
		"anomaly": return "异常目标"
		"special": return "SPECIAL JAM / LRM PLATFORM"
		"banshee": return "巨型航母 BANSHEE"
		"road": return "鲜血路天象"
	return "目标"

# 上游 tgtCamTypeLabel(t)——作用于目标**对象**（非类型串），与 scanLabel 不同源，分别镜像
static func _tgt_cam_type_label(t: Dictionary) -> String:
	if not bool(t.get("special", false)) and not bool(t.get("mimic", false)):
		var kind_v: Variant = t.get("kind", null)
		if kind_v != null and str(kind_v) != "":
			return ("JAM " if str(t.get("faction", "")) == "JAM" else "FAF ") + str(FAC_KIND_NAME.get(str(kind_v), "设施"))
	if bool(t.get("special", false)):
		return "SPECIAL JAM"
	if bool(t.get("mimic", false)):
		return "UNKNOWN / MIMIC"
	if str(t.get("ai", "")) == "jam":
		return "JAM"
	if str(t.get("type", "")) == "faf" or str(t.get("faction", "")) == "FAF":
		return "FAF"
	var tv: Variant = t.get("type", null)
	return str(tv).to_upper() if tv != null and str(tv) != "" else "目标"

static func _rel_alloc() -> Dictionary:
	var o: Dictionary
	if _rel_n < _rel_pool.size():
		o = _rel_pool[_rel_n]
	else:
		o = { "dx": 0.0, "dz": 0.0, "range": 0.0, "bearing": 0.0 }
		_rel_pool.append(o)
	_rel_n += 1
	return o

static func _rel_shape(o: Dictionary, dx: float, dz: float) -> Dictionary:
	# 上游 rel()：o.dx = dz*fs - dx*fc; o.dz = dx*fs + dz*fc（调用方已做旋转）
	# 附加（记录在案）：range 旋转不变；bearing 船首相对（0=前，+右）
	o["range"] = sqrt(dx * dx + dz * dz)
	o["bearing"] = atan2(dx, dz)
	return o

static func _log_alloc() -> Dictionary:
	var o: Dictionary
	if _log_n < _log_pool.size():
		o = _log_pool[_log_n]
	else:
		o = { "text": "", "warn": false, "life": 0.0 }
		_log_pool.append(o)
	_log_n += 1
	return o

static func build_hud_data(state: Dictionary) -> Dictionary:
	_rel_n = 0
	_log_n = 0
	var P: Dictionary = state.get("player", {})
	var px := float(P.get("x", 0.0))
	var pz := float(P.get("z", 0.0))
	var fw: Dictionary = P.get("forward", { "x": 0.0, "y": 0.0, "z": -1.0 })
	var fx := float(fw.get("x", 0.0))
	var fz := float(fw.get("z", -1.0))
	var yaw := atan2(fx, fz)
	var fc := cos(yaw)
	var fs := sin(yaw)
	var rng := RandomNumberGenerator.new()
	var seed_v: Variant = state.get("rng_seed", null)
	if seed_v != null:
		rng.seed = int(seed_v)
	else:
		rng.randomize()

	# ---- 接触点（rel 旋转 + 附加 range/bearing）----
	var faf_pts: Array = []
	var jam_pts: Array = []
	var jam_n := 0
	for e_v in state.get("friendlies", []):
		var e: Dictionary = e_v
		if not bool(e.get("alive", false)):
			continue
		var o: Dictionary = _rel_alloc()
		var f_dx := float(e.get("x", 0.0)) - px      # 上游 dx
		var f_dz := float(e.get("z", 0.0)) - pz      # 上游 dz
		var rx := f_dz * fs - f_dx * fc
		var rz := f_dx * fs + f_dz * fc
		o["dx"] = rx
		o["dz"] = rz
		_rel_shape(o, rx, rz)
		faf_pts.append(o)
	for e_v in state.get("enemies", []):
		var e: Dictionary = e_v
		if not bool(e.get("alive", false)) or float(e.get("dying", 0.0)) > 0.0:
			continue
		if str(e.get("ai", "")) == "jam":
			var c: Dictionary = _rel_alloc()
			var ddx: float = float(e.get("z", 0.0)) - pz
			var ddz: float = float(e.get("x", 0.0)) - px
			var rx2: float = ddx * fs - ddz * fc
			var rz2: float = ddz * fs + ddx * fc
			c["dx"] = rx2
			c["dz"] = rz2
			_rel_shape(c, rx2, rz2)
			jam_pts.append(c)
			jam_n += 1
		if bool(e.get("special", false)):
			var s: Dictionary = _rel_alloc()
			var sdx: float = float(e.get("z", 0.0)) - pz
			var sdz: float = float(e.get("x", 0.0)) - px
			var rsx: float = sdx * fs - sdz * fc
			var rsz: float = sdz * fs + sdx * fc
			s["dx"] = rsx
			s["dz"] = rsz
			_rel_shape(s, rsx, rsz)
			jam_pts.append(s)
	# JAM 干扰假目标闪烁
	var jam_glitch := float(state.get("jam_glitch", 0.0))
	var gtime := float(state.get("gtime", 0.0))
	if jam_glitch > 0.0 and sin(gtime * 20.0) > 0.0:
		for k in range(2):
			var g: Dictionary = _rel_alloc()
			g["dx"] = rng.randf_range(-2600.0, 2600.0)
			g["dz"] = rng.randf_range(-2600.0, 2600.0)
			_rel_shape(g, g["dx"], g["dz"])
			jam_pts.append(g)
	# 干扰噪点抖动
	var env: Dictionary = state.get("env", {})
	var noise := float(env.get("interf", 0.0)) * 55.0 + (40.0 if jam_glitch > 0.0 else 0.0)
	if noise > 1.0:
		for arr in [faf_pts, jam_pts]:
			for c_v in arr:
				var c: Dictionary = c_v
				c["dx"] += rng.randf_range(-noise, noise)
				c["dz"] += rng.randf_range(-noise, noise)
				c["range"] = sqrt(float(c["dx"]) * float(c["dx"]) + float(c["dz"]) * float(c["dz"]))
				c["bearing"] = atan2(float(c["dx"]), float(c["dz"]))

	# ---- warn 优先级 + 来袭导弹数据 ----
	var warn := "none"
	var msl_warn: Variant = null
	var missiles: Array = state.get("missiles", [])
	var missiles_near := false
	for m_v in missiles:
		var m: Dictionary = m_v
		if bool(m.get("hostile", false)) and bool(m.get("alive", false)):
			missiles_near = true
			break
	if missiles_near:
		warn = "missile"
		var nd0 := 1e18
		var nm0: Variant = null
		for m_v in missiles:
			var m: Dictionary = m_v
			if not bool(m.get("hostile", false)) or not bool(m.get("alive", false)):
				continue
			var wdx := float(m.get("x", 0.0)) - px
			var wdy := float(m.get("y", 0.0)) - float(P.get("y", 0.0))
			var wdz := float(m.get("z", 0.0)) - pz
			var wd2 := wdx * wdx + wdy * wdy + wdz * wdz
			if wd2 < nd0:
				nd0 = wd2
				nm0 = m
		if nm0 != null:
			var nm: Dictionary = nm0
			_msl_warn_s["brg"] = atan2(float(nm.get("x", 0.0)) - px, float(nm.get("z", 0.0)) - pz) - atan2(fx, fz)
			_msl_warn_s["dist"] = sqrt(nd0)
			msl_warn = _msl_warn_s
	else:
		var mt: Variant = state.get("msl_target", null)
		var lock_t := float(state.get("lock_t", 0.0))
		if mt != null and lock_t >= 0.5 and bool((mt as Dictionary).get("alive", false)):
			warn = "lock"
		elif bool(state.get("alt_warn", false)):
			warn = "alt"

	# ---- lock 块 ----
	var lock_data: Variant = null
	var mt2: Variant = state.get("msl_target", null)
	if mt2 != null:
		var mtg: Dictionary = mt2
		var lock_t2 := float(state.get("lock_t", 0.0))
		if lock_t2 >= 0.5 and bool(mtg.get("alive", false)):
			var ldx := float(mtg.get("x", 0.0)) - px
			var ldy := float(mtg.get("y", 0.0)) - float(P.get("y", 0.0))
			var ldz := float(mtg.get("z", 0.0)) - pz
			var lk_dist := sqrt(ldx * ldx + ldy * ldy + ldz * ldz)
			var lead_t := lk_dist / 900.0
			var kind_v: Variant = mtg.get("kind", null)
			var type_str: String
			if kind_v != null and str(kind_v) != "":
				type_str = ("JAM " if str(mtg.get("faction", "")) == "JAM" else "FAF ") + str(FAC_KIND_NAME.get(str(kind_v), "设施"))
			elif bool(mtg.get("hostile", false)):
				type_str = "MSL"
			elif str(mtg.get("type", "")) == "banshee":
				type_str = "BANSHEE"
			elif str(mtg.get("ai", "")) == "jam":
				type_str = "JAM"
			else:
				type_str = "FAF"
			var max_hp := float(mtg.get("maxHp", 0.0))
			_lock_ds["dist"] = lk_dist
			_lock_ds["type"] = type_str
			_lock_ds["hpFrac"] = _clamp(float(mtg.get("hp", 0.0)) / max_hp, 0.0, 1.0) if max_hp > 0.0 else 1.0
			_lock_ds["lx"] = float(mtg.get("x", 0.0)) + float(mtg.get("vx", 0.0)) * lead_t
			_lock_ds["ly"] = float(mtg.get("y", 0.0)) + float(mtg.get("vy", 0.0)) * lead_t
			_lock_ds["lz"] = float(mtg.get("z", 0.0)) + float(mtg.get("vz", 0.0)) * lead_t
			lock_data = _lock_ds

	# ---- pod 块 ----
	var pod: Dictionary = state.get("pod", {})
	var pod_data: Variant = null
	if bool(pod.get("on", false)):
		var st_v: Variant = P.get("scanTarget", null)
		var tgt_dist := 0.0
		var tgt_alt := 0
		var tgt_type := "--"
		if st_v != null:
			var st: Dictionary = st_v
			var sdx := float(st.get("x", 0.0)) - px
			var sdy := float(st.get("y", 0.0)) - float(P.get("y", 0.0))
			var sdz := float(st.get("z", 0.0)) - pz
			tgt_dist = sqrt(sdx * sdx + sdy * sdy + sdz * sdz)
			tgt_alt = _js_round(float(st.get("y", 0.0)) - float(P.get("y", 0.0)))
			tgt_type = _scan_label(st.get("type", null))
		var scan_t := float(P.get("scanT", 0.0))
		_pod_ds["fov"] = float(pod.get("fov", 0.0))
		_pod_ds["pitchDeg"] = _js_round(-float(pod.get("pitch", 0.0)) * 180.0 / PI)
		_pod_ds["scanFrac"] = _clamp(scan_t / SCAN_TIME, 0.0, 1.0) if scan_t > 0.0 else (1.0 if st_v != null else 0.0)
		_pod_ds["scanning"] = scan_t > 0.0
		_pod_ds["tgtDist"] = tgt_dist
		_pod_ds["tgtAltDiff"] = tgt_alt
		_pod_ds["tgtType"] = tgt_type
		_pod_ds["mimic"] = P.get("mimicState", null)
		pod_data = _pod_ds

	# ---- comm log（world-anchored 跳过；life<=0 过期丢弃；cap 3；life 钳制）----
	var log_out: Array = []
	var texts: Array = state.get("texts", [])
	for i in range(texts.size() - 1, -1, -1):
		if log_out.size() >= MAX_ROWS_LOG:
			break
		var t: Dictionary = texts[i]
		if bool(t.get("world", false)):
			continue
		var life := float(t.get("life", 1.0))
		if life <= 0.0:
			continue
		var lo: Dictionary = _log_alloc()
		lo["text"] = str(t.get("str", ""))
		lo["warn"] = bool(t.get("warn", false))
		lo["life"] = _clamp(life, 0.0, 1.0)
		log_out.append(lo)

	var heading_deg := fposmod(360.0 - rad_to_deg(yaw), 360.0)
	var radar_yaw := atan2(fx, fz)

	# ---- radar 静态/动态子块 ----
	var br: Variant = state.get("bg_banshee", null)
	var ban_ref: Variant = state.get("banshee_ref", null)
	var ban_zone := false
	if br != null and bool((br as Dictionary).get("alive", false)):
		ban_zone = Vector2(float((br as Dictionary).get("x", 0.0)) - px, float((br as Dictionary).get("z", 0.0)) - pz).length() < 9000.0
	if ban_zone == false and ban_ref != null and bool((ban_ref as Dictionary).get("alive", false)):
		ban_zone = Vector2(float((ban_ref as Dictionary).get("x", 0.0)) - px, float((ban_ref as Dictionary).get("z", 0.0)) - pz).length() < 9000.0
	var facs: Array = []
	for f_v in state.get("facilities", []):
		var f: Dictionary = f_v
		if bool(f.get("alive", false)) and bool(f.get("confirmed", false)):
			facs.append({ "x": float(f.get("x", 0.0)) - px, "z": float(f.get("z", 0.0)) - pz,
				"kind": str(f.get("kind", "")), "faction": str(f.get("faction", "")) })
	var fakes: Array = []
	for k_v in state.get("fake_echoes", []):
		var k: Dictionary = k_v
		if bool(k.get("alive", false)) and not bool(k.get("revealed", false)):
			fakes.append({ "x": float(k.get("x", 0.0)) - px, "z": float(k.get("z", 0.0)) - pz })
	var boss_rel: Variant = null
	if ban_ref != null and bool((ban_ref as Dictionary).get("alive", false)):
		var b: Dictionary = ban_ref
		var bo: Dictionary = _rel_alloc()
		var bdx := float(b.get("z", 0.0)) - pz
		var bdz := float(b.get("x", 0.0)) - px
		var brx := bdx * fs - bdz * fc
		var brz := bdz * fs + bdx * fc
		bo["dx"] = brx
		bo["dz"] = brz
		_rel_shape(bo, brx, brz)
		boss_rel = bo
	var tgt_rel: Variant = null
	var mt3: Variant = state.get("msl_target", null)
	if mt3 != null and bool((mt3 as Dictionary).get("alive", false)):
		var tg: Dictionary = mt3
		var to: Dictionary = _rel_alloc()
		var tdx := float(tg.get("z", 0.0)) - pz
		var tdz := float(tg.get("x", 0.0)) - px
		var trx := tdx * fs - tdz * fc
		var trz := tdz * fs + tdx * fc
		to["dx"] = trx
		to["dz"] = trz
		_rel_shape(to, trx, trz)
		tgt_rel = to

	var mode_str := "faf" if str(state.get("mode", "recon")) == "faf" else ("pod" if bool(pod.get("cam", false)) else "chase")
	var hp_max := float(P.get("hpMax", 0.0))
	var shd_max := float(P.get("shieldMax", 0.0))
	var msl_n := int(P.get("msl", 0))
	var flare_v: Variant = P.get("flareN", null)
	var wing: Dictionary = state.get("wing_cmd", {})
	var wing_tgt_v: Variant = wing.get("tgt", null)
	var tgt_cam: Dictionary = _tgt_cam_s
	var tc_v: Variant = state.get("tgt_cam", null)
	tgt_cam["on"] = false
	if tc_v != null:
		var tc: Dictionary = tc_v
		var tct: Variant = tc.get("tgt", null)
		if bool(tc.get("on", false)) and tct != null and bool((tct as Dictionary).get("alive", false)):
			var tgg: Dictionary = tct
			var cdx := float(tgg.get("x", 0.0)) - px
			var cdy := float(tgg.get("y", 0.0)) - float(P.get("y", 0.0))
			var cdz := float(tgg.get("z", 0.0)) - pz
			var tc_dist := sqrt(cdx * cdx + cdy * cdy + cdz * cdz)
			if tc_dist == 0.0:
				tc_dist = 1.0
			var rvx := float(tgg.get("vx", 0.0)) - float(P.get("vx", 0.0))
			var rvy := float(tgg.get("vy", 0.0)) - float(P.get("vy", 0.0))
			var rvz := float(tgg.get("vz", 0.0)) - float(P.get("vz", 0.0))
			tgt_cam["on"] = true
			tgt_cam["type"] = _tgt_cam_type_label(tgg)
			tgt_cam["dist"] = tc_dist
			tgt_cam["altDiff"] = _js_round(float(tgg.get("y", 0.0)) - float(P.get("y", 0.0)))
			tgt_cam["relV"] = _js_round(sqrt(rvx * rvx + rvy * rvy + rvz * rvz) * 3.6)
			var t_max := float(tgg.get("maxHp", 0.0))
			if t_max > 0.0:
				tgt_cam["hpFrac"] = _clamp(float(tgg.get("hp", 0.0)) / t_max, 0.0, 1.0)
			elif tgg.has("hp"):
				tgt_cam["hpFrac"] = _clamp(float(tgg.get("hp", 0.0)) / 100.0, 0.0, 1.0)
			else:
				tgt_cam["hpFrac"] = 1.0
			tgt_cam["scanOk"] = tc_dist <= 12000.0

	var yuki: Dictionary = state.get("yuki", {})
	var autorun: Dictionary = state.get("autorun", {})
	var link: Dictionary = state.get("link", {})
	var b4: Variant = state.get("b4_ent", null)
	var relay: Dictionary = state.get("relay", {})
	var cs: Dictionary = state.get("combat_stats", {})

	return {
		"mode": mode_str,
		"hp": _clamp(float(P.get("hp", 0.0)) / hp_max, 0.0, 1.0) if hp_max > 0.0 else 0.0,
		"hpNum": _js_round(float(P.get("hp", 0.0))),
		"shd": _clamp(float(P.get("shield", 0.0)) / shd_max, 0.0, 1.0) if shd_max > 0.0 else 0.0,
		"shdNum": _js_round(float(P.get("shield", 0.0))),
		"spd": _js_round(float(P.get("speed", 0.0))),
		"alt": _js_round(float(P.get("y", 0.0))),
		"ab": bool(P.get("ab", false)),
		"g": float(P.get("_gLoad", 1.0)) if P.get("_gLoad", null) != null else 1.0,
		"zoom": str(state.get("mode", "recon")) == "faf" and bool(state.get("faf_zoom_held", false)),
		"freelook": str(state.get("mode", "recon")) == "faf" and bool(state.get("faf_look_on", false)),
		"gunHeat": _clamp(float(P.get("gunHeat", 0.0)), 0.0, 1.0),
		"gunHot": bool(P.get("gunHot", false)),
		"msl": msl_n,
		"mslMax": 12,
		"mslReady": 1.0 if msl_n > 0 else _clamp(float(P.get("mslRegen", 0.0)) / 7.0, 0.0, 1.0),
		"flares": int(flare_v) if flare_v != null else FLARE_MAXN,
		"flaresMax": FLARE_MAXN,
		"flareCd": float(state.get("flare_cd", 0.0)),
		"flareCdMax": FLARE_CD_MAX,
		"missionT": max(0, _js_round(float(state.get("mission_t", 0.0)))),
		"data": float(state.get("score", 0.0)),
		"scanDone": int(P.get("scanDone", 0)),
		"scanTotal": 12,
		"warn": warn,
		"mslWarn": msl_warn,
		"heading": heading_deg,
		"radar": {
			"faf": faf_pts,
			"jam": jam_pts,
			"boss": boss_rel,
			"tgt": tgt_rel,
			"fafN": faf_pts.size(),
			"jamN": jam_n,
			"altDiff": _js_round(float(P.get("y", 0.0)) - 750.0),
			"yaw": radar_yaw,
			"jamming": bool(P.get("jamming", false)),
			"banZone": ban_zone,
			"facs": facs,
			"fakes": fakes,
		},
		"ewNear": bool(state.get("ew_near", false)),
		"mask": { "agl": float(state.get("mask_agl", 0.0)), "mask": state.get("mask", {}) },
		"wing": {
			"mode": str(wing.get("mode", "follow")),
			"name": str(WING_CMD_NAME.get(str(wing.get("mode", "follow")), "")),
			"tgt": str(wing_tgt_v.get("type", "")) if wing_tgt_v != null and bool((wing_tgt_v as Dictionary).get("alive", false)) else null,
		},
		"shots": int(cs.get("shots", 0)),
		"hits": int(cs.get("hits", 0)),
		"kills": int(cs.get("kills", 0)),
		"lock": lock_data,
		"pod": pod_data,
		"log": log_out,
		"engOff": bool(P.get("_grounded", false)) and not bool(P.get("_engOn", false)),
		"tgtCam": tgt_cam,
		"yuki": { "active": bool(yuki.get("active", false)), "mode": str(yuki.get("mode", "")), "blend": float(yuki.get("blend", 0.0)) },
		"buffer": _clamp(float(state.get("data_buf", 0.0)), 0.0, 100.0),
		"lost": float(state.get("data_lost", 0.0)),
		"uplink": str(state.get("uplink", "idle")),          # B2：字符串，永不与 link 对象合并
		"adapt": float(state.get("jam_adapt", 0.0)),
		"glitch": jam_glitch,
		"interf": float(env.get("interf", 0.0)),
		"emp": float(env.get("emp", 0.0)),
		"relay": { "dist": float(relay.get("dist", 0.0)), "bearing": float(relay.get("bearing", 0.0)) },
		"aiDbg": state.get("ai_dbg", null),
		"autorun": { "on": bool(autorun.get("on", false)), "state": str(autorun.get("state", "")),
			"authority": str(autorun.get("authority", "")), "maneuver": str(autorun.get("maneuver", "")) },
		"link": {
			"state": str(link.get("state", "")),
			"sig": float(link.get("sig", 0.0)),
			"node": str(link.get("node", "")),
			"dB4": float(link.get("dB4", 0.0)),
			"dAwacs": float(link.get("dAwacs", 0.0)),
			"lostT": float(link.get("lostT", 0.0)),
			"jammed": bool(link.get("jammed", false)),
			"b4Active": bool((b4 as Dictionary).get("active", false)) if b4 != null else false,   # B2：对象
		},
		"mimic": P.get("mimicState", null),
	}