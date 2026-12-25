# facilities.gd — P4-FACILITIES：地面设施/SAM/机场 CIWS 纯逻辑移植（index.html 现锚点：
# facHash ~941 / FAC 常数 ~953-975 / createGroundFacility userData ~1490-1505 / initFacilities ~1506 /
# afWrapD+afDistRect ~711-724 / SAM ~1769-1816 / facilityHitCheck+destroyFacility+updateFacilities+
# updateFacBullets ~1817-1990 / CIWS ~9327-9640（solveLeadIntercept 9497 起））。
# 纯逻辑 over 注入状态字典；视觉请求以数据发出（节点生成延后到集成单元）：
#   spin 角、muzzle fx、boom 参数、flash/heat、radio 消息文本均在返回事件/字段中。
# 记录在案：rand 调用（facFireSam 散布 / JAM SAM fireCd / CIWS 弹速散布）走注入的 RandomNumberGenerator；
#   上游 Math.random 共享流 → 测试以 seed 固定。
class_name Facilities
extends RefCounted

const GeometryHelpers := preload("res://scripts/model/geometry_helpers.gd")

const FAC_PALETTE := {
	"FAF": {
		"iron": 0x6f7a85, "ironLight": 0x919ca6, "ironDark": 0x4f5a66, "slate": 0x424c58,
		"concrete": 0x747a82, "concreteLight": 0x8e949b, "olive": 0x4f5f52, "oliveLight": 0x62735e,
		"camoPurple": 0x4e4a66, "sand": 0x8a8472, "sandDark": 0x6f6a5a, "dark": 0x343c46,
		"cavity": 0x222830, "white": 0xd8e0e6, "glass": 0x1c3444, "metal": 0x707b87,
		"cyan": 0x67d8cc, "cyanDim": 0x3f8f89, "amber": 0xd89a43, "red": 0xd94b55,
		"jamPurple": 0x8a5fd0, "jamPurpleDim": 0x5d4192,
	},
	"JAM": {
		"iron": 0x3d3038, "ironLight": 0x5c4750, "ironDark": 0x2a1a2e, "slate": 0x362730,
		"concrete": 0x473640, "concreteLight": 0x58434b, "olive": 0x46323a, "oliveLight": 0x59404a,
		"camoPurple": 0x3c2942, "sand": 0x5f4a42, "sandDark": 0x493832, "dark": 0x251722,
		"cavity": 0x190f1c, "white": 0x96838e, "glass": 0x2a1626, "metal": 0x4a363e,
		"cyan": 0x3fae9e, "cyanDim": 0x2c6e66, "amber": 0xc83a7a, "red": 0xd94b55,
		"jamPurple": 0x8a5fd0, "jamPurpleDim": 0x5d4192,
	},
}
const FAC_BASIC := { "cyan": 1, "cyanDim": 1, "amber": 1, "red": 1, "jamPurple": 1, "jamPurpleDim": 1 }
const FAC_HP := { "radar": 600, "jammer": 450, "sam": 500, "comm": 300, "bunker": 500 }
const FAC_KIND_NAME := { "radar": "雷达站", "jammer": "干扰塔", "sam": "SAM 阵地", "comm": "通信塔", "bunker": "掩体/油库" }
const FAC_SCALE := 4.5
const FAC_H := { "radar": 49.0, "jammer": 77.0, "sam": 10.0, "comm": 44.0, "bunker": 14.0 }
const FAC_PLAN: Array = [
	["radar", "JAM"], ["jammer", "JAM"], ["sam", "JAM"], ["bunker", "JAM"], ["comm", "JAM"],
	["radar", "FAF"], ["jammer", "FAF"], ["comm", "FAF"], ["bunker", "FAF"],
]
const AF_NODES: Array = [["comm", 300.0, 780.0], ["bunker", -320.0, 420.0]]
const SAM_RANGE := 10000.0
const SAM_SALVO := 4
const SAM_CD := 4.0
const FAC_BULLET_MAX := 80
const CIWS_SCALE := 13.5
const CIWS_VB := 2000.0
const CIWS_MIN_RANGE := 180.0
const CIWS_MAX_RANGE := 5000.0
const CIWS_AIM_TOL := 0.021
const CIWS_SPOTS: Array = [[-680.0, -460.0], [680.0, -460.0], [-680.0, 460.0], [680.0, 460.0]]

# ---- 上游 facHash：uint32 语义（JS (i*2654435761)%2^32 → xorshift13 → *1597334677%2^32 → /100000）----
static func fac_hash(i: int) -> float:
	var h: int = (i * 2654435761) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1597334677) & 0xFFFFFFFF
	return float(h % 100000) / 100000.0

static func af_wrap_d(d: float, t_l: float) -> float:
	return d - t_l * round(d / t_l)

static func af_dist_rect(x: float, z: float, x0: float, x1: float, z0: float, z1: float) -> float:
	var dx: float = maxf(maxf(x0 - x, 0.0), x - x1)
	var dz: float = maxf(maxf(z0 - z, 0.0), z - z1)
	return sqrt(dx * dx + dz * dz)

static func facility_radii(kind: String) -> Dictionary:
	return {
		"scanRadius": 3200.0 if kind == "radar" else (2400.0 if kind == "jammer" else (1800.0 if kind == "sam" else (2000.0 if kind == "comm" else 1500.0))),
		"jamRadius": 3500.0 if kind == "jammer" else 0.0,
		"threatRadius": 2600.0 if kind == "sam" else 0.0,
		"dataLinkRadius": 4500.0 if kind == "comm" else 0.0,
	}

static func make_facility(kind: String, faction: String, x: float, z: float,
		terrain_fn: Callable, confirmed: bool = false, dish_t: float = 0.0, fire_cd: float = 8.0) -> Dictionary:
	var radii := facility_radii(kind)
	return {
		"kind": kind, "faction": faction, "x": x, "y": float(terrain_fn.call(x, z)), "z": z,
		"alive": true, "hp": float(FAC_HP[kind]), "maxHp": float(FAC_HP[kind]),
		"scan": 0.0, "confirmed": confirmed, "dishT": dish_t, "fireCd": fire_cd, "flash": 0.0,
		"scanRadius": radii.scanRadius, "jamRadius": radii.jamRadius,
		"threatRadius": radii.threatRadius, "dataLinkRadius": radii.dataLinkRadius,
		"destroyed": false,
	}

# 9 座 hash 设施（避机场足迹 + 最小间距 500）+ 机场 FAF 节点（固定、已确认）
static func init_facilities(terrain_fn: Callable, af_x: float, af_z: float, t_l: float) -> Dictionary:
	var facs: Array = []
	var placed: Array = []
	for i in range(FAC_PLAN.size()):
		var x := 0.0
		var z := 0.0
		var tries := 0
		var ok := false
		while tries < 60 and not ok:
			x = (fac_hash(i * 3 + 1) - 0.5) * 40000.0 + float(tries % 5) * 900.0
			z = (fac_hash(i * 3 + 2) - 0.5) * 40000.0 + float(tries % 3) * 700.0
			tries += 1
			ok = true
			var lx := af_wrap_d(x - af_x, t_l)
			var lz := af_wrap_d(z - af_z, t_l)
			if af_dist_rect(lx, lz, -350.0, 850.0, -1850.0, 1350.0) < 300.0:
				ok = false
			for j in range(placed.size()):
				var p: Array = placed[j]
				if sqrt((x - float(p[0])) * (x - float(p[0])) + (z - float(p[1])) * (z - float(p[1]))) < 500.0:
					ok = false
					break
		placed.append([x, z])
		var f := make_facility(str(FAC_PLAN[i][0]), str(FAC_PLAN[i][1]), x, z, terrain_fn,
			false, fmod(float(i) * 0.7, 6.0), 8.0 + float(i % 5) * 3.0)
		facs.append(f)
	for i in range(AF_NODES.size()):
		var n: Array = AF_NODES[i]
		var nx := af_x + float(n[1])
		var nz := af_z + float(n[2])
		facs.append(make_facility(str(n[0]), "FAF", nx, nz, terrain_fn, true,
			fmod(float(i) * 0.9, 6.0), 20.0))
	return { "facilities": facs, "placed": placed,
		"stats": { "n": facs.size(), "swapN": 0, "destroyed": 0, "scanDone": 0, "samFire": 0 } }

static func init_sam_sites(af_x: float, af_z: float, terrain_fn: Callable) -> Array:
	var sites: Array = []
	for i in range(3):
		var off: Array = _af_site_offs(i)
		var x := af_x + float(off[0])
		var z := af_z + float(off[1])
		sites.append({ "x": x, "y": float(terrain_fn.call(x, z)), "z": z, "cd": 1.0 + i * 0.7,
			"spin_y": 0.0 })
	return sites

static func _af_site_offs(i: int) -> Array:
	match i:
		1: return [727.0, 40.0]
		2: return [350.0, -420.0]
	return [300.0, 440.0]

# ---- FAF SAM 阵地：仅锁普通 JAM；10km；4 发/4s ----
static func update_sam_sites(dt: float, sites: Array, enemies: Array) -> Dictionary:
	var events := { "salvos": [], "fx": [] }
	for s_v in sites:
		var s: Dictionary = s_v
		s.spin_y = float(s.spin_y) + dt * 1.35
		s.cd = float(s.cd) - dt
		if float(s.cd) > 0.0:
			continue
		var best: Variant = null
		var bd := SAM_RANGE * SAM_RANGE
		for e_v in enemies:
			var e: Dictionary = e_v
			if not bool(e.get("alive", false)) or float(e.get("dying", 0.0)) > 0.0 \
					or str(e.get("ai", "")) != "jam" or bool(e.get("special", false)) \
					or bool(e.get("tutorial", false)):
				continue
			var dx := float(e.get("x", 0.0)) - float(s.x)
			var dz := float(e.get("z", 0.0)) - float(s.z)
			var d2 := dx * dx + dz * dz
			if d2 < bd:
				bd = d2
				best = e
		if best == null:
			s.cd = 0.5
			continue
		events.salvos.append(_launch_salvo(s, best))
		events.fx.append({ "x": float(s.x), "y": float(s.y) + 45.0, "z": float(s.z), "scale": 0.7 })
		s.cd = SAM_CD
	return events

static func _launch_salvo(s: Dictionary, tgt: Dictionary) -> Dictionary:
	var missiles: Array = []
	for k in range(SAM_SALVO):
		var ox := 17.33 if k % 2 == 0 else 27.68
		var oz := -36.0 if k < 2 else 27.0
		var mx := float(s.x) + ox
		var my := float(s.y) + 30.0
		var mz := float(s.z) + oz
		var dx := float(tgt.get("x", 0.0)) - mx
		var dy := float(tgt.get("y", 0.0)) - my
		var dz := float(tgt.get("z", 0.0)) - mz
		var dl := maxf(sqrt(dx * dx + dy * dy + dz * dz), 1.0)
		var spd := 700.0
		missiles.append({
			"x": mx, "y": my, "z": mz,
			"vx": dx / dl * spd * 0.35, "vy": spd * 0.72, "vz": dz / dl * spd * 0.35,
			"hostile": false, "turn": 2.2, "spd": spd, "life": 16.0, "t": 0.0, "boost": 0.5,
			"target": tgt, "sam": true, "alive": true,
		})
	return { "missiles": missiles, "target_x": float(tgt.get("x", 0.0)) }

# ---- JAM SAM 设施（facFireSam）+ updateFacilities 主循环 ----
static func fac_fire_sam(f: Dictionary, player: Dictionary, rng: RandomNumberGenerator, fac_bullets: Array) -> void:
	for k in range(2):
		var b: Dictionary
		if fac_bullets.size() < FAC_BULLET_MAX:
			b = {}
		else:
			b = fac_bullets.pop_front()
		var dx := float(player.get("x", 0.0)) - float(f.x) + rng.randf_range(-350.0, 350.0)
		var dy := float(player.get("y", 0.0)) - float(f.y) + rng.randf_range(-100.0, 350.0)
		var dz := float(player.get("z", 0.0)) - float(f.z) + rng.randf_range(-350.0, 350.0)
		var d := maxf(sqrt(dx * dx + dy * dy + dz * dz), 1.0)
		b.x = float(f.x)
		b.y = float(f.y) + 20.0
		b.z = float(f.z)
		b.vx = dx / d * 380.0
		b.vy = dy / d * 380.0
		b.vz = dz / d * 380.0
		b.t = 0.0
		b.life = 9.0
		b.alive = true
		b.tgtPlayer = true
		b.tgtJam = false
		fac_bullets.append(b)

static func update_facilities(dt: float, st: Dictionary) -> Dictionary:
	var facs: Array = st.get("facilities", [])
	var player: Dictionary = st.get("player", {})
	var rng: RandomNumberGenerator = st.get("rng", null)
	var fac_bullets: Array = st.get("fac_bullets", [])
	var any_jam := false
	var sam_fires: Array = []
	for f_v in facs:
		var f: Dictionary = f_v
		if not bool(f.get("alive", false)):
			continue
		f.dishT = float(f.dishT) + dt
		if float(f.flash) > 0.0:
			f.flash = float(f.flash) - dt
		var kind := str(f.kind)
		f.spin_angle = float(f.dishT) * (0.95 if kind == "radar" else (0.75 if kind == "jammer" else (0.6 if kind == "comm" else 1.35)))
		if kind == "jammer" and str(f.faction) == "JAM" \
				and sqrt(pow(float(player.get("x", 0.0)) - float(f.x), 2.0) + pow(float(player.get("z", 0.0)) - float(f.z), 2.0)) < 4000.0:
			any_jam = true
		if kind == "sam" and str(f.faction) == "JAM":
			var ds: float = sqrt(pow(float(player.get("x", 0.0)) - float(f.x), 2.0) + pow(float(player.get("z", 0.0)) - float(f.z), 2.0))
			if ds < 2600.0 and absf(float(player.get("y", 0.0)) - float(f.y)) < 1200.0 and bool(player.get("alive", true)):
				f.fireCd = float(f.fireCd) - dt
				if float(f.fireCd) <= 0.0:
					f.fireCd = rng.randf_range(9.0, 16.0) if rng != null else 12.0
					var n_before := fac_bullets.size()
					fac_fire_sam(f, player, rng if rng != null else _fallback_rng(), fac_bullets)
					sam_fires.append({ "x": float(f.x), "y": float(f.y) + 20.0, "z": float(f.z),
						"bullets": fac_bullets.slice(maxi(0, n_before)) })
	player.jamming = any_jam
	return { "jamming": any_jam, "sam_fires": sam_fires }

static var _fb_rng: RandomNumberGenerator = null
static func _fallback_rng() -> RandomNumberGenerator:
	if _fb_rng == null:
		_fb_rng = RandomNumberGenerator.new()
		_fb_rng.seed = 12345
	return _fb_rng

# ---- 设施防空弹（对象池语义 + 玩家溅射 130m / 对普通 JAM 110m）----
static func update_fac_bullets(dt: float, st: Dictionary) -> Dictionary:
	var fac_bullets: Array = st.get("fac_bullets", [])
	var player: Dictionary = st.get("player", {})
	var enemies: Array = st.get("enemies", [])
	var events := { "player_hits": [], "jam_hits": [], "kills": [] }
	for i in range(fac_bullets.size() - 1, -1, -1):
		var b: Dictionary = fac_bullets[i]
		if not bool(b.get("alive", false)):
			fac_bullets.remove_at(i)
			continue
		b.t = float(b.t) + dt
		b.life = float(b.life) - dt
		b.x = float(b.x) + float(b.vx) * dt
		b.y = float(b.y) + float(b.vy) * dt
		b.z = float(b.z) + float(b.vz) * dt
		if float(b.life) <= 0.0:
			b.alive = false
			fac_bullets.remove_at(i)
			continue
		if bool(b.get("tgtPlayer", false)) and bool(player.get("alive", true)):
			var dx := float(b.x) - float(player.get("x", 0.0))
			var dy := float(b.y) - float(player.get("y", 0.0))
			var dz := float(b.z) - float(player.get("z", 0.0))
			if dx * dx + dy * dy + dz * dz < 130.0 * 130.0:
				b.alive = false
				fac_bullets.remove_at(i)
				events.player_hits.append({ "x": float(b.x), "y": float(b.y), "z": float(b.z), "scale": 1.1 })
				continue
		if bool(b.get("tgtJam", false)):
			for e_v in enemies:
				var en: Dictionary = e_v
				if not bool(en.get("alive", false)) or float(en.get("dying", 0.0)) > 0.0 \
						or str(en.get("ai", "")) != "jam" or bool(en.get("special", false)) or bool(en.get("mimic", false)):
					continue
				var ex := float(b.x) - float(en.get("x", 0.0))
				var ey := float(b.y) - float(en.get("y", 0.0))
				var ez := float(b.z) - float(en.get("z", 0.0))
				if ex * ex + ey * ey + ez * ez < 110.0 * 110.0:
					b.alive = false
					fac_bullets.remove_at(i)
					en.hp = float(en.get("hp", 0.0)) - 12.0
					events.jam_hits.append({ "index": enemies.find(en), "hp": float(en.hp) })
					if float(en.hp) <= 0.0 and not bool(en.get("special", false)):
						events.kills.append(enemies.find(en))
					break
	while fac_bullets.size() > FAC_BULLET_MAX:
		fac_bullets.pop_front()
	return events

# ---- 设施受击/摧毁（FAF 免误伤；半径 32×4.5；中心 y+fh×0.27）----
static func facility_hit_check(facs: Array, x: float, y: float, z: float, dmg: float, st: Dictionary = {}) -> Dictionary:
	for f_v in facs:
		var f: Dictionary = f_v
		if not bool(f.get("alive", false)) or str(f.get("faction", "")) == "FAF":
			continue
		var fh := float(FAC_H[str(f.kind)]) * FAC_SCALE
		var dx := x - float(f.x)
		var dy := y - (float(f.y) + fh * 0.27)
		var dz := z - float(f.z)
		var rr := 32.0 * FAC_SCALE
		if dx * dx + dy * dy + dz * dz < rr * rr:
			f.hp = float(f.hp) - dmg
			f.flash = 0.1
			if float(f.hp) <= 0.0:
				return { "hit": true, "destroyed": destroy_facility(f, st) }
			return { "hit": true, "destroyed": null }
	return { "hit": false, "destroyed": null }

static func destroy_facility(f: Dictionary, st: Dictionary) -> Dictionary:
	f.alive = false
	f.destroyed = true
	var fh := float(FAC_H[str(f.kind)]) * FAC_SCALE
	var big := str(f.kind) == "bunker"
	var fx_y := float(f.y) + fh * 0.3
	var area_kills: Array = []
	if big:
		for e_v in st.get("enemies", []):
			var e: Dictionary = e_v
			if not bool(e.get("alive", false)) or float(e.get("dying", 0.0)) > 0.0:
				continue
			var ex := float(e.get("x", 0.0)) - float(f.x)
			var ey := float(e.get("y", 0.0)) - fx_y
			var ez := float(e.get("z", 0.0)) - float(f.z)
			if ex * ex + ey * ey + ez * ez < 320.0 * 320.0:
				e.hp = float(e.get("hp", 0.0)) - 80.0
				e.flash = 0.15
				if float(e.hp) <= 0.0 and not bool(e.get("special", false)):
					area_kills.append(e)
	var score_gain := 0.0
	if str(f.faction) == "JAM":
		score_gain = 500.0
		st.score = float(st.get("score", 0.0)) + 500.0
	var kind := str(f.kind)
	var message: String
	if str(f.faction) == "JAM":
		if kind == "radar":
			message = "JAM 雷达站已摧毁，敌方预警降级"
		elif kind == "jammer":
			message = "JAM 干扰塔已摧毁，数据链/锁定恢复"
		elif kind == "bunker":
			message = "JAM 油库殉爆，范围杀伤"
		else:
			message = str(FAC_KIND_NAME[kind]) + " 已摧毁"
	else:
		message = str(FAC_KIND_NAME[kind]) + " 损毁"
	return {
		"kind": kind, "faction": str(f.faction), "x": float(f.x), "y": fx_y, "z": float(f.z),
		"big": big, "scale": 4.5 if big else 2.2, "score_gain": score_gain, "message": message,
		"area_kills": area_kills.size(), "shake": 12.0 if big else 0.0,
	}

# ---- 前置拦截解：二次方程最小正根 + 4 次重力补偿迭代（上游 9497 逐行）----
static func solve_lead_intercept(p0: Dictionary, tp: Dictionary, tv: Dictionary, vb: float,
		opts: Dictionary = {}) -> Variant:
	var max_tof := float(opts.get("maxTOF", 6.0))
	var gravity := float(opts.get("gravity", 0.0))
	var px := float(tp.get("x", 0.0)) - float(p0.get("x", 0.0))
	var py := float(tp.get("y", 0.0)) - float(p0.get("y", 0.0))
	var pz := float(tp.get("z", 0.0)) - float(p0.get("z", 0.0))
	var vt2 := float(tv.get("x", 0.0)) ** 2 + float(tv.get("y", 0.0)) ** 2 + float(tv.get("z", 0.0)) ** 2
	var vb2 := vb * vb
	var a := vt2 - vb2
	var b := 2.0 * (px * float(tv.get("x", 0.0)) + py * float(tv.get("y", 0.0)) + pz * float(tv.get("z", 0.0)))
	var c := px * px + py * py + pz * pz
	var t: float = -1.0
	var found := false
	if absf(a) < 1e-6:
		if b < -1e-9:
			t = -c / b
			found = true
	else:
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var sq := sqrt(disc)
			var t1 := (-b - sq) / (2.0 * a)
			var t2 := (-b + sq) / (2.0 * a)
			if t1 > 1e-4 and t2 > 1e-4:
				t = minf(t1, t2)
				found = true
			elif t1 > 1e-4:
				t = t1
				found = true
			elif t2 > 1e-4:
				t = t2
				found = true
	if not found or not is_finite(t) or t <= 0.0 or t > max_tof:
		return null
	for i in range(4):
		var ax := float(tp.get("x", 0.0)) + float(tv.get("x", 0.0)) * t
		var ay := float(tp.get("y", 0.0)) + float(tv.get("y", 0.0)) * t + 0.5 * gravity * t * t
		var az := float(tp.get("z", 0.0)) + float(tv.get("z", 0.0)) * t
		var ddx := ax - float(p0.get("x", 0.0))
		var ddy := ay - float(p0.get("y", 0.0))
		var ddz := az - float(p0.get("z", 0.0))
		var nt := sqrt(ddx * ddx + ddy * ddy + ddz * ddz) / vb
		if not is_finite(nt) or nt <= 0.0 or nt > max_tof:
			return null
		if absf(nt - t) < 1e-4:
			t = nt
			break
		t = t * 0.5 + nt * 0.5
	var aim_x := float(tp.get("x", 0.0)) + float(tv.get("x", 0.0)) * t
	var aim_y := float(tp.get("y", 0.0)) + float(tv.get("y", 0.0)) * t + 0.5 * gravity * t * t
	var aim_z := float(tp.get("z", 0.0)) + float(tv.get("z", 0.0)) * t
	return { "t": t, "aim": { "x": aim_x, "y": aim_y, "z": aim_z } }

static func approach_angle(cur: float, target: float, max_delta: float) -> float:
	var d := target - cur
	while d > PI:
		d -= PI * 2.0
	while d < -PI:
		d += PI * 2.0
	return cur + clampf(d, -max_delta, max_delta)

static func ciws_muzzle_world(c: Dictionary) -> Dictionary:
	var s := CIWS_SCALE
	var py := float(c.y) + 1.42 * s
	var px := float(c.x)
	var pz := float(c.z) - 1.28 * s
	var yaw := float(c.get("yaw", 0.0))
	var pitch := float(c.get("pitch", 0.0))
	var cp := cos(pitch)
	var sp := sin(pitch)
	var cy := cos(yaw)
	var sy := sin(yaw)
	var ln := 1.875 * s
	return { "x": px - sy * cp * ln, "y": py + sp * ln, "z": pz - cy * cp * ln }

static func ciws_pick_target(c: Dictionary, st: Dictionary) -> Variant:
	# 优先级 1：来袭导弹（hostile、4.5km 内、威胁时间 = d/接近率 最近）
	var best: Variant = null
	var bd := 1e18
	for m_v in st.get("missiles", []):
		var m: Dictionary = m_v
		if not bool(m.get("alive", false)) or not bool(m.get("hostile", false)):
			continue
		var dx := float(m.get("x", 0.0)) - float(c.x)
		var dy := float(m.get("y", 0.0)) - float(c.y)
		var dz := float(m.get("z", 0.0)) - float(c.z)
		var d := sqrt(dx * dx + dy * dy + dz * dz)
		if d > 4500.0:
			continue
		var closing := -(float(m.get("vx", 0.0)) * dx + float(m.get("vy", 0.0)) * dy + float(m.get("vz", 0.0)) * dz) / maxf(d, 1.0)
		var threat := d / maxf(1.0, closing)
		if threat < bd:
			bd = threat
			best = { "kind": "msl", "x": float(m.x), "y": float(m.y), "z": float(m.z),
				"vx": float(m.get("vx", 0.0)), "vy": float(m.get("vy", 0.0)), "vz": float(m.get("vz", 0.0)),
				"r": 4.0, "ref": m }
	if best != null:
		return best
	# 优先级 2：banTargets 白名单（JAM 阵营；excl. host/banshee/mimic 未确认；10km 粗筛）最近 ≤CIWS_MAX_RANGE
	var cx := float(c.x)
	var cy2 := float(c.y)
	var cz := float(c.z)
	var near: Variant = null
	var nd := CIWS_MAX_RANGE * CIWS_MAX_RANGE
	for e_v in st.get("enemies", []):
		var e: Dictionary = e_v
		if not bool(e.get("alive", false)) or float(e.get("dying", 0.0)) > 0.0:
			continue
		if str(e.get("type", "")) == "banshee":
			continue
		if str(e.get("ai", "")) != "jam" and not bool(e.get("special", false)):
			continue
		if bool(e.get("mimic", false)) and not bool(e.get("mimicDone", false)):
			continue
		var ex := float(e.get("x", 0.0)) - cx
		var ey := float(e.get("y", 0.0)) - cy2
		var ez := float(e.get("z", 0.0)) - cz
		var d2 := ex * ex + ey * ey + ez * ez
		if d2 > 10000.0 * 10000.0:
			continue
		if d2 < nd:
			nd = d2
			near = e
	if near != null:
		return { "kind": "air", "x": float(near.x), "y": float(near.y), "z": float(near.z),
			"vx": float(near.get("vx", 0.0)), "vy": float(near.get("vy", 0.0)), "vz": float(near.get("vz", 0.0)),
			"r": float(near.get("r", 30.0)), "ref": near }
	return null

static func update_ciws(c: Dictionary, dt: float, st: Dictionary) -> Dictionary:
	var events := { "fired": 0, "bullets": [], "flash": false, "radio": false }
	c.scanCd = float(c.get("scanCd", 0.0)) - dt
	c.burstT = float(c.get("burstT", 0.0)) - dt
	c.pauseT = float(c.get("pauseT", 0.0)) - dt
	c.fireCd = float(c.get("fireCd", 0.0)) - dt
	c.radioCd = float(c.get("radioCd", 0.0)) - dt
	c.flashT = float(c.get("flashT", 0.0)) - dt
	c.heat = maxf(0.0, float(c.get("heat", 0.0)) - dt * 0.35)
	if float(c.scanCd) <= 0.0:
		c.scanCd = 0.3
		c.tgt = ciws_pick_target(c, st)
	var tgt: Variant = c.get("tgt", null)
	if tgt != null:
		var tgd: Dictionary = tgt
		var obj_alive := true
		var ref: Variant = tgd.get("ref", null)
		if ref != null:
			# 上游每帧从 c.tgt.obj 同步实时位置/速度；此处 ref 即 st 列表中的活引用（字典引用语义），
			# 位置/速度天然同步；仅存活性检查对齐上游 obj.alive / obj.dying 语义
			obj_alive = bool(ref.get("alive", true))
			if str(tgd.get("kind", "")) == "air":
				obj_alive = obj_alive and float(ref.get("dying", 0.0)) <= 0.0
				tgd.x = float(ref.get("x", tgd.x))
				tgd.y = float(ref.get("y", tgd.y))
				tgd.z = float(ref.get("z", tgd.z))
				tgd.vx = float(ref.get("vx", tgd.vx))
				tgd.vy = float(ref.get("vy", tgd.vy))
				tgd.vz = float(ref.get("vz", tgd.vz))
			else:
				tgd.x = float(ref.get("x", tgd.x))
				tgd.y = float(ref.get("y", tgd.y))
				tgd.z = float(ref.get("z", tgd.z))
				tgd.vx = float(ref.get("vx", tgd.vx))
				tgd.vy = float(ref.get("vy", tgd.vy))
				tgd.vz = float(ref.get("vz", tgd.vz))
		if not obj_alive:
			c.tgt = null
			tgt = null
	c.muzzle = ciws_muzzle_world(c)
	var lead: Variant = null
	if tgt != null:
		var tgd: Dictionary = tgt
		var dd: float = sqrt(pow(float(tgd.x) - float(c.x), 2.0) + pow(float(tgd.y) - float(c.y), 2.0) + pow(float(tgd.z) - float(c.z), 2.0))
		lead = solve_lead_intercept(c.muzzle, tgd, { "x": float(tgd.vx), "y": float(tgd.vy), "z": float(tgd.vz) },
			CIWS_VB, { "maxTOF": CIWS_MAX_RANGE / CIWS_VB + 1.0 })
		if dd < CIWS_MIN_RANGE or dd > CIWS_MAX_RANGE:
			lead = null
	var want_yaw := 0.6
	var want_pitch := 0.20
	var dir: Variant = null
	if lead != null:
		var ld: Dictionary = lead
		var aim: Dictionary = ld.aim
		var vx := float(aim.x) - float(c.muzzle.x)
		var vy := float(aim.y) - float(c.muzzle.y)
		var vz := float(aim.z) - float(c.muzzle.z)
		var vl := maxf(sqrt(vx * vx + vy * vy + vz * vz), 1e-9)
		dir = { "x": vx / vl, "y": vy / vl, "z": vz / vl }
		want_yaw = -atan2(float(dir.x), -float(dir.z))
		want_pitch = clampf(asin(clampf(float(dir.y), -1.0, 1.0)), -0.05, 1.25)
	c.yaw = approach_angle(float(c.yaw), want_yaw, 2.6 * dt)
	c.pitch = approach_angle(float(c.pitch), want_pitch, 1.6 * dt)
	var err := 99.0
	if dir != null:
		var acp := cos(float(c.pitch))
		var asp := sin(float(c.pitch))
		var acy := cos(float(c.yaw))
		var asy := sin(float(c.yaw))
		var bx := -asy * acp
		var by := asp
		var bz := -acy * acp
		var bl := maxf(sqrt(bx * bx + by * by + bz * bz), 1e-9)
		var dot := (bx * float(dir.x) + by * float(dir.y) + bz * float(dir.z)) / bl
		err = acos(clampf(dot, -1.0, 1.0))
	c.state = "SEARCH" if tgt == null else ("TRACK_NOSOLUTION" if lead == null else ("ENGAGE" if err < CIWS_AIM_TOL else "TRACK"))
	var can_fire := lead != null and err < CIWS_AIM_TOL and float(c.heat) < 1.0
	if can_fire:
		if float(c.radioCd) <= 0.0:
			c.radioCd = 25.0
			events.radio = true
		if float(c.pauseT) <= 0.0:
			c.burstT = 0.45
			c.pauseT = 0.7
	if float(c.burstT) > 0.0 and can_fire:
		var ciws_bullets: Array = st.get("ciws_bullets", [])
		while float(c.fireCd) <= 0.0:
			c.fireCd = float(c.fireCd) + 0.025
			var spd := CIWS_VB + (st.get("rng") as RandomNumberGenerator).randf_range(-15.0, 15.0) if st.get("rng") != null else CIWS_VB
			var b := {
				"x": float(c.muzzle.x), "y": float(c.muzzle.y), "z": float(c.muzzle.z),
				"px": float(c.muzzle.x), "py": float(c.muzzle.y), "pz": float(c.muzzle.z),
				"vx": float(dir.x) * spd, "vy": float(dir.y) * spd, "vz": float(dir.z) * spd,
				"t": 0.0, "life": minf(3.0, CIWS_MAX_RANGE / CIWS_VB + 0.3), "alive": true, "dmg": 2.0,
			}
			ciws_bullets.append(b)
			events.bullets.append(b)
			c.flashT = 0.055
			c.heat = minf(1.2, float(c.heat) + 0.012)
			events.fired += 1
			if ciws_bullets.size() > 1600:
				ciws_bullets.pop_front()
	var spin_target := 20.0 if (float(c.burstT) > 0.0 and can_fire) else 0.0
	c.spinVel = float(c.spinVel) + (spin_target - float(c.spinVel)) * minf(1.0, dt * 3.2)
	if float(c.spinVel) < 0.02:
		c.spinVel = 0.0
	c.barrelSpin = float(c.get("barrelSpin", 0.0)) + float(c.spinVel) * dt
	if float(c.flashT) > 0.0:
		events.flash = true
	return events

static func init_ciws(terrain_fn: Callable, af_x: float, af_z: float) -> Array:
	var ents: Array = []
	for i in range(CIWS_SPOTS.size()):
		var sp: Array = CIWS_SPOTS[i]
		var x := af_x + float(sp[0])
		var z := af_z + float(sp[1])
		var br := 1.44 * CIWS_SCALE
		var y := maxf(terrain_fn.call(x, z),
			maxf(terrain_fn.call(x - br, z), maxf(terrain_fn.call(x + br, z),
			maxf(terrain_fn.call(x, z - br), terrain_fn.call(x, z + br))))) + 0.05
		ents.append({
			"x": x, "z": z, "y": y, "r": 14.5, "alive": true, "tgt": null,
			"scanCd": float(i) * 0.1, "burstT": 0.0, "pauseT": 0.0, "fireCd": 0.0,
			"radioCd": 0.0, "spinVel": 0.0, "flashT": 0.0, "heat": 0.0,
			"yaw": 0.6, "pitch": 0.20, "muzzle": { "x": 0.0, "y": 0.0, "z": 0.0 }, "state": "SEARCH",
		})
	return ents

# == W16b 设施视觉合并（df2f807 CIWS 按材质合并先例；GeometryHelpers.build_bucket_mesh） ==
# 每设施一个合并桶网格（单 surface）替代逐 primitive 节点；死/剔除设施隐藏合并网格
# （可见性切换，不 free）。活接线 handoff：main.gd owner 将内联 per-facility BoxMesh 循环
# （main.gd ~519-534）替换为 build_facility_visuals + register_visual(root) + 每帧
# set_visual_alive/cull_visuals（本单元 main.gd 归 yuki-unity-probe，未动）。
const FAC_VIS_SIZES := {
	"radar": Vector3(48, 49, 48), "jammer": Vector3(20, 77, 20), "sam": Vector3(20, 10, 20),
	"comm": Vector3(20, 44, 20), "bunker": Vector3(20, 14, 20),
}
const FAC_VIS_COLS := {"FAF": Color(0.44, 0.48, 0.52), "JAM": Color(0.24, 0.19, 0.22)}
const FAC_VIS_DEFAULT_COL := Color(0.4, 0.4, 0.4)
const FAC_CULL_DIST := 20000.0

# 盒 primitive 12 三角形（CCW 外法线，y-up）；局部坐标（中心原点）。
static func _fac_box_tris(out: Array, s: Vector3) -> void:
	var h := s * 0.5
	var p := [
		Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
		Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z),
	]
	for t in [
		[0, 2, 3], [0, 1, 2], [4, 6, 5], [4, 7, 6], [0, 4, 5], [0, 5, 1],
		[3, 2, 6], [3, 6, 7], [0, 3, 7], [0, 7, 4], [1, 6, 2], [1, 5, 6],
	]:
		out.append([p[int(t[0])], p[int(t[1])], p[int(t[2])]])

# 每设施一个合并网格（子节点序 == facs 序，名 "fac_<i>"）。
static func build_facility_visuals(facs: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "FacilityVisuals"
	for i in range(facs.size()):
		var f: Dictionary = facs[i]
		var tris: Array = []
		_fac_box_tris(tris, FAC_VIS_SIZES.get(String(f.get("kind", "")), Vector3(20, 20, 20)))
		var mi := MeshInstance3D.new()
		mi.name = "fac_%d" % i
		mi.mesh = GeometryHelpers.build_bucket_mesh(tris)
		var mm := StandardMaterial3D.new()
		mm.albedo_color = FAC_VIS_COLS.get(String(f.get("faction", "")), FAC_VIS_DEFAULT_COL)
		mi.material_override = mm
		mi.position = Vector3(float(f.get("x", 0.0)), float(f.get("y", 0.0)), float(f.get("z", 0.0)))
		root.add_child(mi)
	return root

# 死/destroyed 设施隐藏其合并网格（可见性切换；活设施恢复可见）。
static func set_visual_alive(root: Node3D, facs: Array) -> void:
	for i in range(mini(root.get_child_count(), facs.size())):
		var f: Dictionary = facs[i]
		root.get_child(i).visible = bool(f.get("alive", true)) and not bool(f.get("destroyed", false))

# 距离剔除 + 存活过滤：player 位置外 FAC_CULL_DIST 或已死 → 隐藏。
static func cull_visuals(root: Node3D, facs: Array, player: Vector3, cull_dist: float = FAC_CULL_DIST) -> void:
	for i in range(mini(root.get_child_count(), facs.size())):
		var f: Dictionary = facs[i]
		var alive := bool(f.get("alive", true)) and not bool(f.get("destroyed", false))
		var d := Vector3(float(f.get("x", 0.0)), float(f.get("y", 0.0)), float(f.get("z", 0.0))) - player
		root.get_child(i).visible = alive and d.length_squared() <= cull_dist * cull_dist