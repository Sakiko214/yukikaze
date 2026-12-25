# hud_panel.gd — P2b-U5：HUD 静态面板 + 无线电行渲染（CanvasLayer+Control 根）。
# 逻辑/绘制分层（可测）：
#   transform(snapshot, bus) 纯函数：HudData 快照 → 显示结构（格式化字符串/条比例/横幅选择/
#   日志行/无线电行 alpha）。无引擎时间依赖（ Blink 由绘制层用 OS.get_ticks_msec 计算）。
#   _draw_content()：draw_rect/draw_line/draw_string/draw_colored_polygon/draw_polyline 复刻
#   index.html drawHUD/drawTacticalHUD §1-§4b2/§6/§7a + radio draw() 的布局与配色。
# Canvas2D→Godot 映射记录：
#   - measureText → Font.get_string_size（fitText 截断以字符循环 + get_string_size 复核）。
#   - 分段能量条（上游 segBar 本就是 n 段离散竖条）→ 步进 band（逐段 draw_rect），无像素渐变；
#     无线电行"渐变"= 上游即逐行 alpha 堆叠（ROW_ALPHA_STEP×slot + 淡入淡出乘子），非像素渐变。
#   - arc（装填环/准星圆）→ 32 点 draw_polyline 近似（CanvasItem 无 draw_arc）。
#   - textBaseline=middle → draw_string 位置 y − size/2 近似。
#   - 面板角括号/1px 边框 → draw_line 段复刻（panel()/cornerBrackets 同构）。
# CJK：HUD 文案中文；Godot 4 默认字体无 CJK，依赖引擎系统字体回退（Windows 有中文字体）。
#   截图验证无豆腐块；若回退失败见 README 的 YUKIKAZE_HUD_ASCII=1 备用英文标签路径。
class_name HudPanel
extends CanvasLayer

const M := 18

## 顶三面板几何（gap-1 回归参照——window_size_test 断言 800×600 不接触 / ≥900 位置
## 保留；绘制路径与测试同源）。status 固定 (M, M, 224, 104)；armament 右锚
## (W-M-190, M, 190, 96)；mission 顶中默认宽 340——W < 840 时收缩至
## W-2*(M+224)-16（floor 240），保证 status 右缘 (M+224) 与 mission 左缘 ≥8px 间距；
## W ≥ 900 默认保留（intended position 不变）；W < 740 为已知 cosmetic 限制。
static func top_panel_rects(vp_w: float) -> Dictionary:
	var status := Rect2(float(M), float(M), 224.0, 104.0)
	var mw := 340.0
	var mw_max := vp_w - 2.0 * (float(M) + 224.0) - 16.0
	if mw_max < mw:
		mw = maxf(mw_max, 240.0)
	var mission := Rect2(vp_w / 2.0 - mw / 2.0, float(M), mw, 44.0)
	var armament := Rect2(vp_w - float(M) - 190.0, float(M), 190.0, 96.0)
	return { "status": status, "mission": mission, "armament": armament, "mw": mw }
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
	"segOff": Color(0x6f, 0x9a, 0xa8, 0.22),
	"body": Color(0xa8, 0xf0, 0xff),
}
const KIND_COLOR := {
	"warn": Color(1.0, 0x5a, 0x5a),
	"info": Color(1.0, 0xb3, 0x47),
	"chat": Color(0x58, 0xd6, 0xc2),
	"dim": Color(0x6f, 0x9a, 0xa8),
}
const LINE_H := 18
const PAD_X := 12
const PAD_Y := 9

var _ctrl: Control = null
var _display: Dictionary = {}
var _bus: RadioBus = null
var _ascii := false

func _ready() -> void:
	_ascii = OS.get_environment("YUKIKAZE_HUD_ASCII") == "1"
	_ctrl = HudDrawControl.new()
	_ctrl.panel = self
	add_child(_ctrl)
	_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE

# 持有 bus 时每帧重绘：无线电行 alpha 为活值（上游 draw 每帧重算的等价物）
func _process(_delta: float) -> void:
	if _bus != null and _ctrl != null:
		_ctrl.queue_redraw()

func feed(snapshot: Dictionary, bus: RadioBus = null) -> void:
	_display = transform(snapshot, bus)
	_bus = bus
	if _ctrl != null:
		_ctrl.queue_redraw()

# 无线电行 alpha 为活值：上游 draw() 每帧按行 age/fade 重算；本面板 _display 仅在 feed 时冻结，
# 故绘制层若持有 bus 则按 bus.rows 实时重算 radio_rows（淡入/淡出/梯度动画成立）。
static func _radio_rows(bus: RadioBus) -> Array:
	var out: Array = []
	var rows: Array = bus.rows
	for i in range(rows.size()):
		var m: Dictionary = rows[i]
		var slot := rows.size() - 1 - i
		out.append({
			"callsign": str(m.get("callsign", "")),
			"text": str(m.get("text", "")),
			"kind": str(m.get("kind", "chat")),
			"alpha": bus.row_alpha(m, slot),
		})
	return out

# ================= 纯变换层（测试对象）=================

static func _clamp01(v: float) -> float:
	return clampf(v, 0.0, 1.0)

static func _js_round(v: float) -> int:
	return int(floor(v + 0.5))

static func _pad3(v: int) -> String:
	var s := str(abs(v))
	while s.length() < 3:
		s = "0" + s
	return s

static func _fmt_dist(m: float) -> String:
	if m >= 1000.0:
		return str(snappedf(m / 1000.0, 0.1)) + "km"
	return str(_js_round(m)) + "m"

# 变换：HudData 快照（+可选 RadioBus 提供无线电行）→ 显示结构
static func transform(D: Dictionary, bus: RadioBus = null) -> Dictionary:
	var mode := str(D.get("mode", "chase"))
	var faf := mode == "faf"
	var hp := _clamp01(float(D.get("hp", 0.0)))
	var shd := _clamp01(float(D.get("shd", 0.0)))
	var spd_mps := float(D.get("spd", 0.0))
	var spd_kmh := _js_round(spd_mps * 3.6)
	var ab := bool(D.get("ab", false))
	var warn := str(D.get("warn", "none"))
	var warn_text := ""
	var warn_col := "red"
	if warn == "missile":
		warn_text = "!! MISSILE WARNING !!"
	elif warn == "lock":
		warn_text = "!! LOCK !!"
	elif warn == "alt":
		warn_text = "!! ALT WARNING !!"
		warn_col = "amber"
	var hdg := fposmod(float(D.get("heading", 0.0)), 360.0)
	var yuki: Dictionary = D.get("yuki", {})
	var ar: Dictionary = D.get("autorun", {})
	var link: Dictionary = D.get("link", {})
	var relay: Dictionary = D.get("relay", {})
	# 任务/威胁横幅（recon vs faf 两套文案）
	var mission_title := "RECON // 侦察观测"
	var mission_left := "DATA " + str(_js_round(float(D.get("data", 0.0))))
	var mt_secs := int(floor(float(D.get("missionT", 0.0))))
	var mission_right := "T-" + str(int(floor(float(mt_secs) / 60.0))) + ":" + ("%02d" % (mt_secs % 60))
	var mission_sub := "SCAN " + str(int(D.get("scanDone", 0))) + "/" + str(int(D.get("scanTotal", 12)))
	if faf:
		mission_title = "FAF // 低空空战 450~1050"
		mission_left = "SCORE " + str(_js_round(float(D.get("data", 0.0))))
		mission_right = "KILLS " + str(int(D.get("kills", 0)))
		var rd: Dictionary = D.get("radar", {})
		mission_sub = "FAF " + str(int(rd.get("fafN", 0))) + " · JAM " + str(int(rd.get("jamN", 0)))
	# 无线电行：bus.rows + row_alpha（上游 radio draw 同构：slot=rows-1-i，0=最新在底）
	var radio_rows: Array = _radio_rows(bus) if bus != null else []
	# 通信日志行：alpha = clamp(life,0,1)（上游 §6 globalAlpha）
	var log_lines: Array = []
	for l_v in D.get("log", []):
		var l: Dictionary = l_v
		log_lines.append({ "text": str(l.get("text", "")), "warn": bool(l.get("warn", false)),
			"alpha": _clamp01(float(l.get("life", 0.0))) })
	var tc: Dictionary = D.get("tgtCam", {})
	return {
		"title": "FFR-31 // FAF DOGFIGHT" if faf else "FFR-31MR // SUPER SYLPH",
		"hp_frac": hp,
		"hp_num": str(_js_round(float(D.get("hpNum", 0.0)))),
		"hp_low": hp < 0.3,
		"shd_frac": shd,
		"shd_num": str(_js_round(float(D.get("shdNum", 0.0)))),
		"spd_kmh_str": str(spd_kmh),
		"alt_str": str(_js_round(float(D.get("alt", 0.0)))),
		"spd_tape_cur": spd_kmh,
		"alt_tape_cur": _js_round(float(D.get("alt", 0.0))),
		"ab": ab,
		"power_label": ("AFTERBURNER" if ab else "MILITARY POWER") + ("  ·  G " + str(snappedf(float(D.get("g", 1.0)), 0.1)) if faf else ""),
		"thr_col": "amber" if ab else "teal",
		"gun_label": "GUN(LMB)" if faf else "GUN",
		"gun_heat_frac": _clamp01(float(D.get("gunHeat", 0.0))),
		"gun_hot": bool(D.get("gunHot", false)),
		"msl_label": "MSL(1)" if faf else "MSL",
		"msl_str": str(int(D.get("msl", 0))) + "/" + str(int(D.get("mslMax", 12))),
		"msl_ready_frac": _clamp01(float(D.get("mslReady", 0.0))),
		"msl_reload_ring": float(D.get("mslReady", 0.0)) > 0.0 and int(D.get("msl", 0)) < int(D.get("mslMax", 12)),
		"flr_label": "FLR(2)" if faf else "FLR",
		"flr_str": str(int(D.get("flares", 0))) + "/" + str(int(D.get("flaresMax", 128))),
		"flr_cd_frac": 1.0 - _clamp01(float(D.get("flareCd", 0.0)) / maxf(0.0001, float(D.get("flareCdMax", 0.3)))),
		"mission_title": mission_title,
		"mission_left": mission_left,
		"mission_right": mission_right,
		"mission_sub": mission_sub,
		"heading_deg": hdg,
		"heading_str": _pad3(_js_round(hdg)),
		"warn_text": warn_text,
		"warn_col": warn_col,
		"yuki_active": bool(yuki.get("active", false)),
		"yuki_mode_label": "自律规避 EVASIVE MANEUVER" if str(yuki.get("mode", "")) == "evade" else (
			"吊舱稳姿 STABILIZE · 最佳扫描角" if str(yuki.get("mode", "")) == "stabilize" else "自动巡航 AUTO CRUISE"),
		"yuki_blend_label": "MANUAL // 交还控制中",
		"yuki_blend": float(yuki.get("blend", 0.0)),
		"autorun_on": bool(ar.get("on", false)),
		"autorun_label": "YUKIKAZE CONTROL // " + ("OVERRIDE" if str(ar.get("authority", "")) == "OVERRIDE" else "FULL AUTHORITY"),
		"autorun_state_label": "STATE " + str(ar.get("state", "")).to_upper() + " // " + str(ar.get("maneuver", "-")) + " · G / 主操控键夺回",
		"relay_str": "RELAY ▸ " + _fmt_dist(float(relay.get("dist", 0.0))),
		"uplink_str": {"uploading": "UPLINK ▲ 上传中", "slow": "UPLINK ▼ 干扰减速",
			"hold": "UPLINK · 等待中继/高空"}.get(str(D.get("uplink", "idle")), "UPLINK · 空闲"),
		"b4_active": bool(link.get("b4Active", false)),
		"log_lines": log_lines,
		"radio_rows": radio_rows,
		"tgtcam_on": bool(tc.get("on", false)),
		"tgtcam_type": str(tc.get("type", "")),
		"tgtcam_dist_str": "DIST " + _fmt_dist(float(tc.get("dist", 0.0))) + "  ΔH " + str(int(tc.get("altDiff", 0))) + "m  REL V " + str(int(tc.get("relV", 0))) + " km/h",
		"tgtcam_hp_frac": _clamp01(float(tc.get("hpFrac", 1.0))),
		"tgtcam_scan_ok": bool(tc.get("scanOk", false)),
		"crosshair": D.get("crosshair", { "cx": 0.5, "cy": 0.5, "visible": true, "behind": false }),
	}

# ================= 绘制层 =================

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
	if _bus != null:
		D = D.duplicate(true)
		D["radio_rows"] = _radio_rows(_bus)
	_panel(c, M, M, 224.0, 104.0)
	_label(c, M + 10.0, M + 16.0, str(D.get("title", "")), COL.main, 9)
	_label(c, M + 10.0, M + 34.0, "HP", COL.dim, 9)
	_segbar(c, M + 34.0, M + 26.0, 118.0, 9.0, float(D.get("hp_frac", 0.0)), 12,
		COL.red if bool(D.get("hp_low", false)) else COL.teal)
	_value(c, M + 160.0, M + 35.0, str(D.get("hp_num", "0")), COL.red if bool(D.get("hp_low", false)) else COL.main, 12)
	_label(c, M + 10.0, M + 52.0, "SHD", COL.dim, 9)
	_segbar(c, M + 34.0, M + 44.0, 118.0, 9.0, float(D.get("shd_frac", 0.0)), 12, COL.main)
	_value(c, M + 160.0, M + 53.0, str(D.get("shd_num", "0")), COL.main, 12)
	var thr_col: Color = COL.amber if bool(D.get("ab", false)) else COL.teal
	_value(c, M + 10.0, M + 74.0, "SPD km/h", COL.dim, 9)
	_value(c, M + 58.0, M + 74.0, str(D.get("spd_kmh_str", "0")), thr_col, 13)
	_value(c, M + 118.0, M + 74.0, "ALT m", COL.dim, 9)
	_value(c, M + 156.0, M + 74.0, str(D.get("alt_str", "0")), COL.main, 13)
	_value_r(c, M + 196.0, M + 74.0, "AB" if bool(D.get("ab", false)) else "MIL", thr_col, 11)
	_label(c, M + 10.0, M + 92.0, str(D.get("power_label", "")), thr_col, 9)
	# 左中刻度带
	_vtape(c, M + 34.0, M + 104.0 + 14.0, float(D.get("spd_tape_cur", 0.0)), 100.0,
		COL.amber if bool(D.get("ab", false)) else COL.teal, "km/h")
	_vtape(c, M + 108.0, M + 104.0 + 14.0, float(D.get("alt_tape_cur", 0.0)), 100.0, COL.main, "ALT m")
	# 右上武器
	var rw := 190.0
	var rx := W - M - rw
	_panel(c, rx, M, rw, 96.0)
	_label(c, rx + 10.0, M + 16.0, "ARMAMENT // 自卫", COL.main, 9)
	_label(c, rx + 10.0, M + 34.0, str(D.get("gun_label", "GUN")), COL.dim, 9)
	var gh := float(D.get("gun_heat_frac", 0.0))
	_segbar(c, rx + 42.0, M + 26.0, 92.0, 8.0, gh, 10,
		COL.red if bool(D.get("gun_hot", false)) else (COL.amber if gh > 0.7 else COL.teal))
	if bool(D.get("gun_hot", false)) and sin(t * 14.0) > 0.0:
		_value_r(c, W - M - 10.0, M + 35.0, "OVERHEAT", COL.red, 9)
	_label(c, rx + 10.0, M + 54.0, str(D.get("msl_label", "MSL")), COL.dim, 9)
	_value(c, rx + 42.0, M + 55.0, str(D.get("msl_str", "")), COL.main if int(D.get("msl", 0)) > 0 else COL.dim, 13)
	# 装填环（polyline 近似 arc）
	_ring(c, W - M - 24.0, M + 49.0, 9.0, COL.dim * Color(1, 1, 1, 0.35), 0.0, TAU)
	if bool(D.get("msl_reload_ring", false)):
		_ring(c, W - M - 24.0, M + 49.0, 9.0, COL.teal, -PI / 2.0, -PI / 2.0 + float(D.get("msl_ready_frac", 0.0)) * TAU)
	_label(c, rx + 10.0, M + 74.0, str(D.get("flr_label", "FLR")), COL.dim, 9)
	_value(c, rx + 42.0, M + 75.0, str(D.get("flr_str", "")), COL.dim if float(D.get("flareCd", 0.0)) > 0.0 else COL.main, 11)
	_segbar(c, rx + 42.0, M + 81.0, 92.0, 4.0, float(D.get("flr_cd_frac", 0.0)), 10, COL.amber)
	_label(c, rx + 10.0, M + 88.0, "自由开火 // FREE FIRE", COL.amber, 9)
	# 顶部中央任务/航向/警告（gap-1：几何经 top_panel_rects——窄宽收缩 mw 避让
	# 左上 status 面板；W ≥ 900 默认 340 保留）
	var tr_m: Dictionary = top_panel_rects(W)
	var mw := float(tr_m.mw)
	var mx := float((tr_m.mission as Rect2).position.x)
	var my := float(M)
	_panel(c, mx, my, mw, 44.0)
	_label(c, mx + 10.0, my + 16.0, str(D.get("mission_title", "")), COL.main, 9)
	_value(c, mx + 10.0, my + 34.0, str(D.get("mission_left", "")), COL.teal, 12)
	_value_r(c, mx + mw - 10.0, my + 16.0, str(D.get("mission_right", "")), COL.main, 12)
	_label_r(c, mx + mw - 10.0, my + 32.0, str(D.get("mission_sub", "")), COL.dim, 9)
	var hy := my + 56.0
	c.draw_line(Vector2(mx, hy), Vector2(mx + mw, hy), COL.grid, 1.0)
	var hdg := float(D.get("heading_deg", 0.0))
	var px_per_deg := mw / 90.0
	for d0 in range(-60, 61, 15):
		var deg := int(round((hdg + float(d0)) / 15.0)) * 15
		var off := float(deg) - hdg
		if off > 180.0:
			off -= 360.0
		if off < -180.0:
			off += 360.0
		if absf(off) > 50.0:
			continue
		var hx := W / 2.0 + off * px_per_deg
		var major := deg % 90 == 0
		c.draw_line(Vector2(hx, hy), Vector2(hx, hy + (10.0 if major else 6.0)), COL.main if major else COL.grid, 1.0)
		if major:
			var nm: String = { 0: "N", 90: "E", 180: "S", 270: "W" }.get(int(fposmod(float(deg), 360.0)), str(int(fposmod(float(deg), 360.0))))
			_value_c(c, hx, hy + 22.0, nm, COL.main, 10)
	c.draw_colored_polygon(PackedVector2Array([
		Vector2(W / 2.0, hy - 5.0), Vector2(W / 2.0 - 4.0, hy), Vector2(W / 2.0 + 4.0, hy)]), COL.amber)
	_value_c(c, W / 2.0, hy - 8.0, str(D.get("heading_str", "000")), COL.amber, 10)
	if str(D.get("warn_text", "")) != "" and sin(t * 12.0) > -0.2:
		_value_c(c, W / 2.0, my + 104.0, str(D.get("warn_text", "")),
			COL.amber if str(D.get("warn_col", "red")) == "amber" else COL.red, 15)
	# 4b 雪风接管 / 4b2 全权
	if bool(D.get("yuki_active", false)):
		var yw := 278.0
		var yx := W / 2.0 - yw / 2.0
		var yy := my + 116.0
		_panel(c, yx, yy, yw, 30.0)
		c.draw_rect(Rect2(yx + 0.5, yy + 0.5, yw - 1.0, 29.0), COL.amber, false, 1.0)
		_label(c, yx + 10.0, yy + 12.0, "AUTOPILOT // YUKIKAZE CONTROL", COL.amber, 9)
		_label(c, yx + 10.0, yy + 24.0, str(D.get("yuki_mode_label", "")), COL.main, 9)
		if sin(t * 8.0) > 0.0:
			c.draw_rect(Rect2(yx + yw - 16.0, yy + 10.0, 6.0, 10.0), COL.amber, true)
	elif float(D.get("yuki_blend", 0.0)) > 0.0:
		_value_c(c, W / 2.0, my + 130.0, str(D.get("yuki_blend_label", "")), COL.dim, 9)
	if bool(D.get("autorun_on", false)):
		var aw := 306.0
		var ax := W / 2.0 - aw / 2.0
		var ay := my + 152.0
		_panel(c, ax, ay, aw, 27.0)
		c.draw_rect(Rect2(ax + 0.5, ay + 0.5, aw - 1.0, 26.0), COL.red, false, 1.0)
		_label(c, ax + 10.0, ay + 12.0, str(D.get("autorun_label", "")), COL.hudAmber if str(D.get("autorun_label", "")).ends_with("OVERRIDE") else COL.red, 9)
		_label(c, ax + 10.0, ay + 22.0, str(D.get("autorun_state_label", "")), COL.dim, 9)
	# 右缘 relay/uplink/B4
	_value_r(c, W - M, M + 116.0, str(D.get("relay_str", "")), COL.dim, 9)
	_value_r(c, W - M, M + 132.0, str(D.get("uplink_str", "")),
		COL.teal if str(D.get("uplink_str", "")).contains("上传中") else (COL.amber if str(D.get("uplink_str", "")).contains("干扰") else COL.dim), 9)
	if bool(D.get("b4_active", false)):
		_value_r(c, W - M, M + 148.0, "B4 RELAY ACTIVE // 中继中", COL.teal, 9)
	# tgtCam 遥测条（U5 静态部分：面板+文本+血条）
	if bool(D.get("tgtcam_on", false)):
		var tcw := 352.0
		var tcx := W / 2.0 - tcw / 2.0
		var tcy := M + 190.0
		_panel(c, tcx, tcy, tcw, 60.0)
		c.draw_rect(Rect2(tcx + 0.5, tcy + 0.5, tcw - 1.0, 59.0), COL.teal, false, 1.0)
		_label(c, tcx + 10.0, tcy + 12.0, "TARGET CAM // " + str(D.get("tgtcam_type", "")), COL.teal, 9)
		_label(c, tcx + 10.0, tcy + 26.0, str(D.get("tgtcam_dist_str", "")), COL.main, 9)
		_segbar(c, tcx + 10.0, tcy + 38.0, 150.0, 5.0, float(D.get("tgtcam_hp_frac", 1.0)), 10,
			COL.red if float(D.get("tgtcam_hp_frac", 1.0)) > 0.4 else COL.hudAmber)
		_label_r(c, tcx + tcw - 10.0, tcy + 26.0,
			"目标在吊舱扫描范围" if bool(D.get("tgtcam_scan_ok", false)) else "超出吊舱扫描范围",
			COL.teal if bool(D.get("tgtcam_scan_ok", false)) else COL.dim, 9)
		_label(c, tcx + 10.0, tcy + 52.0, "T 退出 // 目标丢失自动切换", COL.dim, 9)
	# 底部左：通信日志
	var li := 0
	for l_v in D.get("log_lines", []):
		var l: Dictionary = l_v
		var a := float(l.get("alpha", 0.0))
		if a > 0.01:
			var col := COL.amber if bool(l.get("warn", false)) else COL.teal
			_label_a(c, M + 6.0, H - M - 12.0 - li * 15.0, "> " + str(l.get("text", "")), col * Color(1, 1, 1, a), 9)
		li += 1
	# 底部中：无线电行（上游 radio draw 同构）
	var rr: Array = D.get("radio_rows", [])
	if rr.size() > 0:
		var pw := minf(W * 0.62, 720.0)
		var ph := float(PAD_Y) * 2.0 + LINE_H * rr.size()
		var px := (W - pw) / 2.0
		var py := H * 0.885 - ph / 2.0
		var accent: Color = KIND_COLOR.get(str(rr[rr.size() - 1].get("kind", "chat")), COL.teal)
		c.draw_rect(Rect2(px, py, pw, ph), COL.bg, true)
		c.draw_rect(Rect2(px + 0.5, py + 0.5, pw - 1.0, ph - 1.0), accent * Color(1, 1, 1, 0.55), false, 1.0)
		_brackets(c, px, py, pw, ph, 8.0, accent)
		for i in range(rr.size()):
			var r: Dictionary = rr[i]
			var slot := rr.size() - 1 - i
			var a2 := float(r.get("alpha", 0.0))
			if a2 <= 0.01:
				continue
			var cy2 := py + PAD_Y + slot * LINE_H + LINE_H / 2.0
			var kc: Color = KIND_COLOR.get(str(r.get("kind", "chat")), COL.teal)
			var lbl := "[" + str(r.get("callsign", "")) + "]"
			var lw2 := c.get_theme_default_font().get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 7.0
			_draw_str_a(c, Vector2(px + PAD_X, cy2 - 6.0), lbl, kc, 12, a2, true)
			var body := _fit_text(c, str(r.get("text", "")), pw - PAD_X * 2.0 - lw2, 12)
			_draw_str_a(c, Vector2(px + PAD_X + lw2, cy2 - 6.0), body, COL.body, 12, a2, false)
	# 准星
	var ch: Dictionary = D.get("crosshair", {})
	if bool(ch.get("visible", true)):
		var cx := float(ch.get("cx", 0.5)) * W
		var cy3 := float(ch.get("cy", 0.5)) * H
		if not bool(ch.get("behind", false)):
			_ring(c, cx, cy3, 14.0, COL.teal, 0.0, TAU)
			c.draw_line(Vector2(cx - 24.0, cy3), Vector2(cx - 16.0, cy3), COL.teal, 1.0)
			c.draw_line(Vector2(cx + 16.0, cy3), Vector2(cx + 24.0, cy3), COL.teal, 1.0)
			c.draw_line(Vector2(cx, cy3 - 24.0), Vector2(cx, cy3 - 16.0), COL.teal, 1.0)
			c.draw_line(Vector2(cx, cy3 + 16.0), Vector2(cx, cy3 + 24.0), COL.teal, 1.0)
			_ring(c, cx, cy3, 30.0, COL.main * Color(1, 1, 1, 0.4), 0.0, TAU)

# ---- 绘制基元 ----

class HudDrawControl extends Control:
	var panel: HudPanel = null
	func _draw() -> void:
		if panel != null:
			panel._draw_content(self)

func _panel(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.draw_rect(Rect2(x, y, w, h), COL.bg, true)
	_brackets(c, x, y, w, h, 9.0, COL.grid)

func _brackets(c: Control, x: float, y: float, w: float, h: float, ln: float, col: Color) -> void:
	var o := 2.5
	var a := col * Color(1, 1, 1, 0.9)
	c.draw_line(Vector2(x - o + ln, y - o), Vector2(x - o, y - o), a, 1.0)
	c.draw_line(Vector2(x - o, y - o), Vector2(x - o, y - o + ln), a, 1.0)
	c.draw_line(Vector2(x + w + o - ln, y - o), Vector2(x + w + o, y - o), a, 1.0)
	c.draw_line(Vector2(x + w + o, y - o), Vector2(x + w + o, y - o + ln), a, 1.0)
	c.draw_line(Vector2(x - o, y + h + o - ln), Vector2(x - o, y + h + o), a, 1.0)
	c.draw_line(Vector2(x - o, y + h + o), Vector2(x - o + ln, y + h + o), a, 1.0)
	c.draw_line(Vector2(x + w + o, y + h + o - ln), Vector2(x + w + o, y + h + o), a, 1.0)
	c.draw_line(Vector2(x + w + o, y + h + o), Vector2(x + w + o - ln, y + h + o), a, 1.0)

func _segbar(c: Control, x: float, y: float, w: float, h: float, frac: float, n: int, col: Color) -> void:
	var gap := 2.0
	var sw := (w - gap * float(n - 1)) / float(n)
	var on := int(round(frac * float(n)))
	for k in range(n):
		c.draw_rect(Rect2(x + k * (sw + gap), y, sw, h), col if k < on else COL.segOff, true)
	c.draw_rect(Rect2(x - 0.5, y - 0.5, w + 1.0, h + 1.0), COL.grid, false, 1.0)

func _label(c: Control, x: float, y: float, s: String, col: Color, size: int) -> void:
	_draw_str_a(c, Vector2(x, y - size * 0.5), s, col, size, 1.0, false)

func _label_a(c: Control, x: float, y: float, s: String, col: Color, size: int) -> void:
	_draw_str_a(c, Vector2(x, y - size * 0.5), s, col, size, 1.0, false)

func _label_r(c: Control, x: float, y: float, s: String, col: Color, size: int) -> void:
	var w := c.get_theme_default_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_draw_str_a(c, Vector2(x - w, y - size * 0.5), s, col, size, 1.0, false)

func _value(c: Control, x: float, y: float, s: String, col: Color, size: int) -> void:
	_draw_str_a(c, Vector2(x, y - size * 0.5), s, col, size, 1.0, false)

func _value_r(c: Control, x: float, y: float, s: String, col: Color, size: int) -> void:
	_label_r(c, x, y, s, col, size)

func _value_c(c: Control, x: float, y: float, s: String, col: Color, size: int) -> void:
	var w := c.get_theme_default_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_draw_str_a(c, Vector2(x - w / 2.0, y - size * 0.5), s, col, size, 1.0, false)

# Godot 4 draw_string 无 bold 变体参数 → 呼号标签以同尺寸常规字重近似（上游 bold 12px；记录在案）
func _draw_str_a(c: Control, pos: Vector2, s: String, col: Color, size: int, alpha: float, _bold: bool) -> void:
	c.draw_string(c.get_theme_default_font(), pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, col * Color(1, 1, 1, alpha))

func _fit_text(c: Control, s: String, max_w: float, size: int) -> String:
	if max_w <= 0.0:
		return ""
	var f := c.get_theme_default_font()
	if f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= max_w:
		return s
	var t := s
	while t.length() > 0 and f.get_string_size(t + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > max_w:
		t = t.substr(0, t.length() - 1)
	return t + "…"

func _vtape(c: Control, x: float, tape_y: float, cur: float, step: float, col: Color, tag: String) -> void:
	var tape_h := 150.0
	c.draw_line(Vector2(x, tape_y), Vector2(x, tape_y + tape_h), COL.grid, 1.0)
	for k in range(7):
		var yy := tape_y + tape_h * float(k) / 6.0
		var v := cur + float(3 - k) * step
		var major := int(round(v / step)) % 2 == 0
		c.draw_line(Vector2(x, yy), Vector2(x + (10.0 if major else 5.0), yy), COL.grid, 1.0)
		if major:
			_label_a(c, x + 13.0, yy, str(_js_round(v)), COL.dim, 8)
	c.draw_colored_polygon(PackedVector2Array([
		Vector2(x + 1.0, tape_y + tape_h / 2.0 - 4.0),
		Vector2(x + 7.0, tape_y + tape_h / 2.0),
		Vector2(x + 1.0, tape_y + tape_h / 2.0 + 4.0)]), col)
	_label_r(c, x - 4.0, tape_y + tape_h / 2.0, str(_js_round(cur)), col, 13)
	_label_r(c, x - 4.0, tape_y - 4.0, tag, COL.dim, 9)

func _ring(c: Control, cx: float, cy: float, r: float, col: Color, a0: float, a1: float) -> void:
	var pts := PackedVector2Array()
	var n := 32
	for i in range(n + 1):
		var a := a0 + (a1 - a0) * float(i) / float(n)
		pts.append(Vector2(cx + cos(a) * r, cy + sin(a) * r))
	c.draw_polyline(pts, col, 1.0)