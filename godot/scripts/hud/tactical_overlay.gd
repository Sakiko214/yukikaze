# tactical_overlay.gd — P2b-U6：战术 HUD 覆盖层（heading-up 雷达 + 世界锚定标记）。
# index.html drawTacticalHUD §5/§5b/§8/§9 + drawHUD 世界锚定段（扫描框/锁定框/击杀标记/浮动文字/
# 受伤红晕）的移植；逻辑/绘制分层（可测）：
#   纯变换静态函数：to_screen（注入相机基 {pos,forward,right,up,fov}）、radar_xy（rel 坐标→雷达像素，
#   含上游 radarXY 的 yaw 二次旋转与 ±(rr-4) 钳制、sc=rr/range）、contact_style（kind→形状/色）、
#   jam_gate（interf>0.25 || glitch || emp>0 || ewNear→0.45 的 strength=max 公式）、
#   vignette_alpha（低 HP 稳态 + hurt 闪光叠加，钳 0..0.55）、kill_marks_active（t>2 过期）、
#   scan_box_r（3200/d×22 钳 14..46）。
#   _draw_content：雷达方框/内半框/十字、双轴扫描线（渐隐拖尾→步进 band 近似）、blip（faF 青方块/
#   jam 红方块/boss 琥珀菱形/锁定目标圆环/设施菱形按 faction/假目标空心三角）、本机箭头、旁读数、
#   JAMMING/电子战/BANSHEE 区标签、TERRAIN MASKING 条、僚机指令、SHOTS/HITS/KILLS、jam 雪花 26 条、
#   SIGNAL DEGRADED 乱码、BLOOD ROAD、EMP 白闪、HIGH G、扫描框+标签、锁定菱形+LOCK 文本（干扰抖动）、
#   击杀标记菱形+KILL/HIT 淡出、浮动世界文字、红晕（径向渐变→同心步进 band 近似）。
# Canvas2D→Godot 映射记录同 U5：measureText→Font.get_string_size；linear/radial gradient→步进 band；
# arc→draw_polyline 近似；draw_string 实参序 (font,pos,text,alignment,width,font_size,modulate)。
# to_screen 公式记录：d=world−pos；depth=dot(d,forward)；depth<1.0 → behind（上游 _pv.z>−1 同义）；
#   ndc_x=dot(d,right)/depth/(tan(fov/2)·aspect)；ndc_y=dot(d,up)/depth/tan(fov/2)；
#   screen=((ndc_x+1)/2·W, (1−ndc_y)/2·H)（上游 offX/offY 默认 0）。
class_name TacticalOverlay
extends CanvasLayer

const M := 18
const COL := {
	"main": Color(0xa8, 0xf0, 0xff),
	"teal": Color(0x58, 0xd6, 0xc2),
	"dim": Color(0x6f, 0x9a, 0xa8),
	"amber": Color(0xff, 0xb3, 0x47),
	"red": Color(0xff, 0x5a, 0x5a),
	"hudRed": Color(1.0, 107.0 / 255.0, 94.0 / 255.0, 0.95),
	"hudAmber": Color(1.0, 180.0 / 255.0, 84.0 / 255.0, 0.95),
	"cyan": Color(0x58, 0xd6, 0xc2),
	"bg": Color(4.0 / 255.0, 14.0 / 255.0, 20.0 / 255.0, 0.55),
	"grid": Color(88.0 / 255.0, 214.0 / 255.0, 194.0 / 255.0, 0.28),
	"kill": Color(1.0, 120.0 / 255.0, 60.0 / 255.0),
	"hit": Color(1.0, 210.0 / 255.0, 90.0 / 255.0),
}
const RADAR_R := 78.0
const LABEL_DY_SHOTS := 12.0    # SHOTS/HITS/KILLS 标签相对雷达圆底（rcy+rr）偏移
const LABEL_DY_WING := 36.0     # 僚机指令标签相对雷达圆底偏移（双行标签栈，9px 文本）
const RADAR_RANGE_M := 50000.0

var _ctrl: Control = null
var _display: Dictionary = {}
var _extras: Dictionary = {}
var _src_D: Dictionary = {}
var _src_radar: Dictionary = {}

func _ready() -> void:
	_ctrl = OverlayDrawControl.new()
	_ctrl.overlay = self
	add_child(_ctrl)
	_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE

func feed(snapshot: Dictionary, extras: Dictionary = {}) -> void:
	_extras = extras
	_src_D = snapshot
	_src_radar = snapshot.get("radar", {})
	_display = transform(snapshot, extras)
	if _ctrl != null:
		_ctrl.queue_redraw()

# ================= 纯变换层（测试对象）=================

# 相机基 → 屏幕坐标（上游 toScreen 的纯函数等价）
static func to_screen(world: Dictionary, cam: Dictionary, vp_w: float, vp_h: float) -> Dictionary:
	var p: Dictionary = cam.get("pos", {})
	var f: Dictionary = cam.get("forward", { "x": 0.0, "y": 0.0, "z": -1.0 })
	var r: Dictionary = cam.get("right", { "x": 1.0, "y": 0.0, "z": 0.0 })
	var u: Dictionary = cam.get("up", { "x": 0.0, "y": 1.0, "z": 0.0 })
	var dx := float(world.get("x", 0.0)) - float(p.get("x", 0.0))
	var dy := float(world.get("y", 0.0)) - float(p.get("y", 0.0))
	var dz := float(world.get("z", 0.0)) - float(p.get("z", 0.0))
	var depth := dx * float(f.get("x", 0.0)) + dy * float(f.get("y", 0.0)) + dz * float(f.get("z", -1.0))
	if depth < 1.0:                                   # 上游 _pv.z > -1 → 相机背后
		return { "visible": false, "behind": true, "x": 0.0, "y": 0.0 }
	var aspect := vp_w / maxf(vp_h, 1.0)
	var tf: float = tan(deg_to_rad(float(cam.get("fov", 60.0))) * 0.5)
	var ndc_x := (dx * float(r.get("x", 0.0)) + dy * float(r.get("y", 0.0)) + dz * float(r.get("z", 0.0))) / depth / (tf * aspect)
	var ndc_y := (dx * float(u.get("x", 0.0)) + dy * float(u.get("y", 0.0)) + dz * float(u.get("z", 0.0))) / depth / tf
	return { "visible": true, "behind": false,
		"x": (ndc_x * 0.5 + 0.5) * vp_w, "y": (-ndc_y * 0.5 + 0.5) * vp_h }

# 上游 radarXY：rel 坐标二次 yaw 旋转 + sc=rr/range + ±(rr-4) 钳制
static func radar_xy(rel: Dictionary, yaw: float, rcx: float, rcy: float,
		rr: float = RADAR_R, range_m: float = RADAR_RANGE_M) -> Dictionary:
	var dx := float(rel.get("dx", 0.0))
	var dz := float(rel.get("dz", 0.0))
	var cyw := cos(yaw)
	var syw := sin(yaw)
	var fx := dx * cyw - dz * syw
	var fz := dx * syw + dz * cyw
	var sc := rr / maxf(range_m, 1.0)
	var lim := rr - 4.0
	return { "x": rcx + clampf(fx * sc, -lim, lim), "y": rcy - clampf(fz * sc, -lim, lim) }

static func radar_layout(vp_w: float, vp_h: float) -> Dictionary:
	# 底边距 32（原 8）：雷达圆下双行标签栈（rcy+rr+12/+36）须完整落在视口内——
	# 僚机指令标签原 rcy+rr+36 = vp_h+10 跨底边裁切（全高度皆然，800×600 最甚）；
	# 改 32 后双行底边 = vp_h-9.5 / vp_h-33.5，全高度不裁切（window_size_test 回归）。
	return { "rr": RADAR_R, "rcx": vp_w - M - RADAR_R - 86.0, "rcy": vp_h - M - RADAR_R - 32.0 }

# 接触/标记形状与配色选择
static func contact_style(c: Dictionary) -> Dictionary:
	var kind := str(c.get("kind", ""))
	match kind:
		"boss": return { "shape": "diamond", "col": "amber", "size": 5.0 }
		"tgt": return { "shape": "circle", "col": "main", "size": 7.0 }
		"fac": return { "shape": "diamond", "col": "red" if str(c.get("faction", "")) == "JAM" else "cyan", "size": 4.0 }
		"fake": return { "shape": "triangle", "col": "red", "size": 5.0 }
		"faf": return { "shape": "square", "col": "teal", "size": 5.0 }
		_: return { "shape": "square", "col": "red", "size": 5.0 }   # jam/默认

# jam 雪花门控与强度（上游 §8）
static func jam_gate(D: Dictionary) -> Dictionary:
	var interf := float(D.get("interf", 0.0))
	var g_int := 1.0 if float(D.get("glitch", 0.0)) > 0.0 else 0.0
	var emp := float(D.get("emp", 0.0))
	var ew := 0.45 if bool(D.get("ewNear", false)) else 0.0
	var gate := interf > 0.25 or g_int > 0.0 or emp > 0.0 or ew > 0.0
	return { "gate": gate, "strength": maxf(interf, maxf(g_int * 0.8, maxf(emp * 1.2, ew))) }

# 受伤红晕 alpha：低 HP 稳态 + hurt 闪光（上游 hurtT*0.55 径向渐变的外缘 alpha）
static func vignette_alpha(hp_frac: float, hurt_t: float) -> float:
	return clampf(clampf((0.35 - hp_frac) / 0.35, 0.0, 1.0) * 0.55 + hurt_t * 0.55, 0.0, 0.55)

static func kill_marks_active(marks: Array, life: float = 2.0) -> Array:
	var out: Array = []
	for m_v in marks:
		var m: Dictionary = m_v
		if float(m.get("t", 0.0)) <= life:
			out.append(m)
	return out

static func scan_box_r(dist: float) -> float:
	return clampf(3200.0 / maxf(dist, 1.0) * 22.0, 14.0, 46.0)

static func fmt_dist(m: float) -> String:
	if m < 1000.0:
		return str(int(floor(m + 0.5))) + " m"
	return str(snappedf(m / 1000.0, 0.1)) + " km"

# 快照 + 注入 extras（cam/vp/scan_target/lock_target/kill_marks/world_texts/hurt_t）→ 显示结构
static func transform(D: Dictionary, extras: Dictionary = {}) -> Dictionary:
	var vp_w := float(extras.get("vp_w", 1152.0))
	var vp_h := float(extras.get("vp_h", 648.0))
	var lay := radar_layout(vp_w, vp_h)
	var rcx := float(lay.rcx)
	var rcy := float(lay.rcy)
	var yaw := float(D.get("radar", {}).get("yaw", 0.0))
	var out := { "lay": lay, "radar": [], "facs": [], "fakes": [], "tgt": null, "jam": jam_gate(D),
		"vignette": 0.0, "kills": [], "world_texts": [], "scan": null, "lock": null }
	var R: Dictionary = D.get("radar", {})
	for c_v in R.get("faf", []):
		var c: Dictionary = c_v
		out.radar.append({ "pt": radar_xy(c, yaw, rcx, rcy), "style": contact_style({ "kind": "faf" }) })
	for c_v in R.get("jam", []):
		var c: Dictionary = c_v
		out.radar.append({ "pt": radar_xy(c, yaw, rcx, rcy), "style": contact_style({ "kind": "jam" }) })
	if R.get("boss", null) != null:
		out.radar.append({ "pt": radar_xy(R.boss, yaw, rcx, rcy), "style": contact_style({ "kind": "boss" }) })
	if R.get("tgt", null) != null:
		out.radar.append({ "pt": radar_xy(R.tgt, yaw, rcx, rcy), "style": contact_style({ "kind": "tgt" }) })
	for f_v in R.get("facs", []):
		var f: Dictionary = f_v
		out.facs.append({ "pt": radar_xy(f, yaw, rcx, rcy),
			"col": "red" if str(f.get("faction", "")) == "JAM" else "cyan" })
	for k_v in R.get("fakes", []):
		var k: Dictionary = k_v
		out.fakes.append({ "pt": radar_xy(k, yaw, rcx, rcy) })
	out.vignette = vignette_alpha(float(D.get("hp", 0.0)), float(extras.get("hurt_t", 0.0)))
	for m_v in kill_marks_active(extras.get("kill_marks", [])):
		var m: Dictionary = m_v
		var ts := to_screen(m, extras.get("cam", {}), vp_w, vp_h)
		if bool(ts.visible):
			out.kills.append({ "pt": ts, "label": str(m.get("label", "KILL")),
				"alpha": 1.0 - float(m.get("t", 0.0)) / 2.0,
				"col": "kill" if str(m.get("label", "")) == "KILL" else "hit" })
	for t_v in extras.get("world_texts", []):
		var t: Dictionary = t_v
		var ts := to_screen(t, extras.get("cam", {}), vp_w, vp_h)
		if bool(ts.visible):
			out.world_texts.append({ "pt": ts, "str": str(t.get("str", "")),
				"alpha": clampf(float(t.get("life", 0.0)), 0.0, 1.0),
				"col": str(t.get("color", "cyan")) })
	var st_v: Variant = extras.get("scan_target", null)
	if st_v != null:
		var st: Dictionary = st_v
		var ts := to_screen(st, extras.get("cam", {}), vp_w, vp_h)
		if bool(ts.visible):
			var ddx := float(st.get("x", 0.0)) - float(extras.get("player", {}).get("x", 0.0))
			var ddy := float(st.get("y", 0.0)) - float(extras.get("player", {}).get("y", 0.0))
			var ddz := float(st.get("z", 0.0)) - float(extras.get("player", {}).get("z", 0.0))
			out.scan = { "pt": ts, "r": scan_box_r(sqrt(ddx * ddx + ddy * ddy + ddz * ddz)),
				"label": str(extras.get("scan_label", "目标")),
				"dist_str": "DIST " + fmt_dist(sqrt(ddx * ddx + ddy * ddy + ddz * ddz)) +
					" / ΔH " + str(int(ddy)) + " m" }
	var lt_v: Variant = extras.get("lock_target", null)
	if lt_v != null:
		var lt: Dictionary = lt_v
		var ts := to_screen(lt, extras.get("cam", {}), vp_w, vp_h)
		if bool(ts.visible):
			var ddx := float(lt.get("x", 0.0)) - float(extras.get("player", {}).get("x", 0.0))
			var ddy := float(lt.get("y", 0.0)) - float(extras.get("player", {}).get("y", 0.0))
			var ddz := float(lt.get("z", 0.0)) - float(extras.get("player", {}).get("z", 0.0))
			out.lock = { "pt": ts, "r": 22.0,
				"kind": "MSL" if bool(lt.get("hostile", false)) else ("BANSHEE" if str(lt.get("type", "")) == "banshee" else ("JAM" if str(lt.get("ai", "")) == "jam" else "FAF")),
				"dist_str": fmt_dist(sqrt(ddx * ddx + ddy * ddy + ddz * ddz)) }
	return out

# ================= 绘制层 =================

class OverlayDrawControl extends Control:
	var overlay: TacticalOverlay = null
	func _draw() -> void:
		if overlay != null:
			overlay._draw_content(self)

func _draw_content(c: Control) -> void:
	var vp := c.get_viewport()
	if vp == null:
		return
	var W := vp.get_visible_rect().size.x
	var H := vp.get_visible_rect().size.y
	var t := float(Time.get_ticks_msec()) / 1000.0
	var D := _display
	if D.is_empty():
		return
	var lay: Dictionary = D.lay
	var rr := float(lay.rr)
	var rcx := float(lay.rcx)
	var rcy := float(lay.rcy)
	# 雷达方框 + 内半框 + 十字
	c.draw_rect(Rect2(rcx - rr, rcy - rr, rr * 2.0, rr * 2.0), COL.bg, true)
	c.draw_rect(Rect2(rcx - rr, rcy - rr, rr * 2.0, rr * 2.0), COL.grid, false, 1.0)
	c.draw_rect(Rect2(rcx - rr / 2.0, rcy - rr / 2.0, rr, rr), COL.grid, false, 1.0)
	c.draw_line(Vector2(rcx - rr, rcy), Vector2(rcx + rr, rcy), COL.grid, 1.0)
	c.draw_line(Vector2(rcx, rcy - rr), Vector2(rcx, rcy + rr), COL.grid, 1.0)
	# 双轴扫描线（渐隐拖尾→8 段步进 band 近似）
	var sv := sin(t * 1.6)
	var sh := sin(t * 1.25 + 1.9)
	var sx := rcx + sv * (rr - 3.0)
	var syc := rcy + sh * (rr - 3.0)
	var dir_v := -1.0 if cos(t * 1.6) >= 0.0 else 1.0
	var dir_h := -1.0 if cos(t * 1.25 + 1.9) >= 0.0 else 1.0
	for k in range(8):
		var a := 0.22 * float(k + 1) / 8.0
		var off0 := dir_v * 34.0 * float(8 - k) / 8.0
		c.draw_rect(Rect2(minf(sx + off0, sx), rcy - rr + 2.0, 34.0 / 8.0, rr * 2.0 - 4.0),
			COL.teal * Color(1, 1, 1, a), true)
	c.draw_line(Vector2(sx, rcy - rr + 2.0), Vector2(sx, rcy + rr - 2.0), COL.teal * Color(1, 1, 1, 0.6), 1.0)
	for k in range(8):
		var a := 0.22 * float(k + 1) / 8.0
		var off0 := dir_h * 34.0 * float(8 - k) / 8.0
		c.draw_rect(Rect2(rcx - rr + 2.0, minf(syc + off0, syc), rr * 2.0 - 4.0, 34.0 / 8.0),
			COL.teal * Color(1, 1, 1, a), true)
	c.draw_line(Vector2(rcx - rr + 2.0, syc), Vector2(rcx + rr - 2.0, syc), COL.teal * Color(1, 1, 1, 0.6), 1.0)
	# blips
	for e_v in D.radar:
		var e: Dictionary = e_v
		var st: Dictionary = e.style
		var pt: Dictionary = e.pt
		var col: Color = COL.get(str(st.col), COL.red)
		match str(st.shape):
			"diamond":
				c.draw_colored_polygon(PackedVector2Array([
					Vector2(pt.x, pt.y - 5.0), Vector2(pt.x + 5.0, pt.y),
					Vector2(pt.x, pt.y + 5.0), Vector2(pt.x - 5.0, pt.y)]), col)
			"circle":
				_ring(c, pt.x, pt.y, 7.0, col, 0.0, TAU)
			_:
				c.draw_rect(Rect2(pt.x - 2.5, pt.y - 2.5, 5.0, 5.0), col, true)
	for f_v in D.facs:
		var f: Dictionary = f_v
		var pt: Dictionary = f.pt
		var col: Color = COL.get(str(f.col), COL.red)
		c.draw_colored_polygon(PackedVector2Array([
			Vector2(pt.x, pt.y - 4.0), Vector2(pt.x + 4.0, pt.y),
			Vector2(pt.x, pt.y + 4.0), Vector2(pt.x - 4.0, pt.y)]), col)
	for k_v in D.fakes:
		var k: Dictionary = k_v
		var pt: Dictionary = k.pt
		c.draw_polyline(PackedVector2Array([
			Vector2(pt.x, pt.y - 5.0), Vector2(pt.x + 5.0, pt.y + 4.0),
			Vector2(pt.x - 5.0, pt.y + 4.0), Vector2(pt.x, pt.y - 5.0)]), COL.red, 1.0)
	# 本机箭头（恒指前）
	c.draw_colored_polygon(PackedVector2Array([
		Vector2(rcx, rcy - 8.0), Vector2(rcx - 5.5, rcy + 6.0),
		Vector2(rcx, rcy + 2.5), Vector2(rcx + 5.5, rcy + 6.0)]), COL.main)
	# 旁读数
	var rx2 := rcx + rr + 10.0
	var R: Dictionary = _src_radar
	_label(c, rx2, rcy - 34.0, "FAF " + str(int(R.get("fafN", 0))), COL.teal, 9)
	_label(c, rx2, rcy - 18.0, "JAM " + str(int(R.get("jamN", 0))), COL.red, 9)
	var Dfull: Dictionary = _src_D
	_label(c, rx2, rcy - 2.0, "DOGFIGHT" if str(Dfull.get("mode", "")) == "faf" else "SCAN " + str(int(Dfull.get("scanDone", 0))) + "/" + str(int(Dfull.get("scanTotal", 12))), COL.main, 9)
	_label(c, rx2, rcy + 14.0, "ALTΔ " + ("+" if int(R.get("altDiff", 0)) >= 0 else "") + str(int(R.get("altDiff", 0))), COL.dim, 9)
	if bool(R.get("jamming", false)):
		_label_c(c, rcx, rcy - rr - 30.0, "JAMMING // 数据链受扰", COL.red, 9)
	if bool(Dfull.get("ewNear", false)):
		_label_c(c, rcx, rcy - rr - 30.0, "电子战干扰 // 锁定距离下降", COL.red, 9)
	if bool(R.get("banZone", false)):
		_label_c(c, rcx, rcy - rr - 44.0, "BANSHEE 防空识别区 // 中继可用", COL.amber, 9)
	var mask: Dictionary = Dfull.get("mask", {})
	if float(mask.get("agl", 99999.0)) < 1500.0:
		var mkv: Variant = mask.get("mask", 0.0)
		var mk: float = float(mkv) if typeof(mkv) == TYPE_FLOAT or typeof(mkv) == TYPE_INT else 0.0
		_label_c(c, rcx, rcy - rr - 16.0, "TERRAIN MASKING " + str(int(round(mk * 100.0))) + "% // AGL " + str(int(round(float(mask.get("agl", 0.0))))) + "m",
			COL.teal if mk > 0.5 else COL.dim, 9)
		var mcol: Color = COL.teal if mk > 0.5 else COL.dim
		var mon := int(round(mk * 10.0))
		for k in range(10):
			c.draw_rect(Rect2(rcx - 60.0 + k * 12.0, rcy - rr - 8.0, 10.0, 5.0),
				mcol if k < mon else COL.bg * Color(1, 1, 1, 0.4), true)
	var wing: Dictionary = Dfull.get("wing", {})
	_label_c(c, rcx, rcy + rr + LABEL_DY_WING, "僚机指令 " + str(wing.get("name", "跟随编队")) + (" → " + str(wing.get("tgt", "")) if wing.get("tgt", null) != null else ""), COL.teal, 9)
	_label_c(c, rcx, rcy + rr + LABEL_DY_SHOTS, "SHOTS " + str(int(Dfull.get("shots", 0))) + "  HITS " + str(int(Dfull.get("hits", 0))) + "  KILLS " + str(int(Dfull.get("kills", 0))), COL.dim, 9)
	# jam 雪花（26 条步进 band 噪声）
	var jg: Dictionary = D.jam
	if bool(jg.gate):
		var strength := float(jg.strength)
		var seed_t := int(floor(t * 18.0))
		for gi in range(26):
			var gx := float((gi * 977 + seed_t * 131) % 1000) / 1000.0 * W
			var gy := float((gi * 613 + seed_t * 271) % 1000) / 1000.0 * H
			var gw := 12.0 + float((gi * 37 + seed_t * 17) % 80)
			var ga := 0.05 + 0.22 * strength * (float((gi * 29 + seed_t * 7) % 10) / 10.0)
			var gcol: Color = COL.red if gi % 3 == 0 else (COL.teal if gi % 3 == 1 else COL.dim)
			c.draw_rect(Rect2(gx, gy, gw, 1.0 + float(gi % 2)), gcol * Color(1, 1, 1, ga), true)
		if float(Dfull.get("glitch", 0.0)) > 0.0:
			var gch := "▓▒░#@%&*"
			_label_c(c, W / 2.0, H * 0.42, gch.substr(seed_t % 8, 1) + gch.substr((seed_t * 3) % 8, 1) + " SIGNAL DEGRADED " + gch.substr((seed_t * 7) % 8, 1), COL.amber, 10)
		if float(Dfull.get("interf", 0.0)) > 0.5:
			_label_c(c, W / 2.0, H * 0.46, "BLOOD ROAD // 鲜血路干扰区", COL.red, 9)
	if float(Dfull.get("emp", 0.0)) > 0.0:
		c.draw_rect(Rect2(0, 0, W, H), Color(223.0 / 255.0, 246.0 / 255.0, 1.0, minf(0.32, float(Dfull.get("emp", 0.0)) * 0.32)), true)
		_label_c(c, W / 2.0, H * 0.52, "EMP // 电磁脉冲", COL.red, 9)
	if float(Dfull.get("g", 0.0)) > 6.0:
		_label_c(c, W / 2.0, H / 3.0, "HIGH G // 过载 " + str(snappedf(float(Dfull.get("g", 0.0)), 0.1)) + "G", COL.hudRed, 16)
	# 世界锚定：扫描框
	var sc_v: Variant = D.scan
	if sc_v != null:
		var sc: Dictionary = sc_v
		var pt: Dictionary = sc.pt
		var r2 := float(sc.r)
		c.draw_rect(Rect2(pt.x - r2, pt.y - r2, r2 * 2.0, r2 * 2.0), COL.amber, false, 1.0)
		_label_c(c, pt.x, pt.y - r2 - 8.0, str(sc.label) + "  " + str(sc.dist_str), COL.amber, 10)
	# 世界锚定：锁定菱形（干扰抖动）
	var lk_v: Variant = D.lock
	if lk_v != null:
		var lk: Dictionary = lk_v
		var pt: Dictionary = lk.pt
		var jit := 2.5 if float(Dfull.get("glitch", 0.0)) > 0.0 else (1.2 if float(Dfull.get("interf", 0.0)) > 0.3 else 0.0)
		var jx: float = float(pt.x) + sin(t * 37.0) * jit
		var jy: float = float(pt.y) + cos(t * 41.0) * jit
		var lr := float(lk.r)
		c.draw_polyline(PackedVector2Array([
			Vector2(jx, jy - lr), Vector2(jx + lr, jy), Vector2(jx, jy + lr),
			Vector2(jx - lr, jy), Vector2(jx, jy - lr)]), COL.hudRed, 1.0)
		_label_c(c, pt.x, pt.y - lr - 6.0, "LOCK · " + str(lk.kind) + " · " + str(lk.dist_str), COL.hudRed, 10)
	# 世界锚定：击杀标记
	for k_v in D.kills:
		var k: Dictionary = k_v
		var pt: Dictionary = k.pt
		var a := float(k.alpha)
		var col: Color = COL.get(str(k.col), COL.kill) * Color(1, 1, 1, a)
		var kr := 9.0
		c.draw_polyline(PackedVector2Array([
			Vector2(pt.x, pt.y - kr), Vector2(pt.x + kr, pt.y), Vector2(pt.x, pt.y + kr),
			Vector2(pt.x - kr, pt.y), Vector2(pt.x, pt.y - kr)]), col, 1.0)
		_label_c(c, pt.x, pt.y - kr - 4.0, str(k.label), col, 11)
	# 世界锚定：浮动文字
	for t_v in D.world_texts:
		var w: Dictionary = t_v
		_label_a_c(c, float(w.pt.x), float(w.pt.y), str(w.str), COL.get(str(w.col), COL.teal), 11, float(w.alpha))
	# 受伤红晕（径向渐变→同心步进 band）
	var va := float(D.vignette)
	if va > 0.01:
		var cx := W / 2.0
		var cy2 := H / 2.0
		var band := H * 0.42 / 10.0 + 2.0
		for k in range(10):
			var a2 := va * float(k + 1) / 10.0
			var rad1 := H * (0.30 + 0.42 * float(k + 1) / 10.0)
			c.draw_rect(Rect2(cx - rad1, cy2 - rad1, rad1 * 2.0, rad1 * 2.0),
				Color(140.0 / 255.0, 12.0 / 255.0, 8.0 / 255.0, a2), false, band)

# ---- 绘制基元 ----

func _label(c: Control, x: float, y: float, s: String, col: Color, size: int) -> void:
	_ds(c, Vector2(x, y - size * 0.5), s, col, size, 1.0)

func _label_c(c: Control, x: float, y: float, s: String, col: Color, size: int) -> void:
	var w := c.get_theme_default_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_ds(c, Vector2(x - w / 2.0, y - size * 0.5), s, col, size, 1.0)

func _label_a_c(c: Control, x: float, y: float, s: String, col: Color, size: int, alpha: float) -> void:
	var w := c.get_theme_default_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_ds(c, Vector2(x - w / 2.0, y - size * 0.5), s, col, size, alpha)

func _ds(c: Control, pos: Vector2, s: String, col: Color, size: int, alpha: float) -> void:
	c.draw_string(c.get_theme_default_font(), pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, col * Color(1, 1, 1, alpha))

func _ring(c: Control, cx: float, cy: float, r: float, col: Color, a0: float, a1: float, width: float = 1.0) -> void:
	var pts := PackedVector2Array()
	for i in range(33):
		var a := a0 + (a1 - a0) * float(i) / 32.0
		pts.append(Vector2(cx + cos(a) * r, cy + sin(a) * r))
	c.draw_polyline(pts, col, width)