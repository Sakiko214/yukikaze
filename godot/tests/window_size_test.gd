# window_size_test.gd — 窗口尺寸回归测试（僚机指令标签底边裁切修复，issue-1）。
# 运行：C:/pinoeer/tools/godot/godot_console.exe --headless --path godot
#       -s tests/window_size_test.gd   （退出码 0 当且仅当全过）
# 断言：
#  (a) 雷达圆下双行标签栈（SHOTS/HITS/KILLS + 僚机指令，9px 文本）底边 < vp_h，
#      于 800×600 / 1280×720 / 1920×1080（radar_layout 静态合成视口注入 +
#      LABEL_DY_* 常量；修复前僚机指令 = rcy+rr+36 = vp_h+10 跨底边）。
#  (b) 1280×720  intended position 保留：双行标签中心 == vp_h-38 / vp_h-14（1e-6），
#      行间距 24 保留、僚机指令在 SHOTS 之下（顺序保留）。
#  (c) 合成视口注入（与 tactical_overlay_test 同律：feed extras vp_w/vp_h）三尺寸
#      feed 不崩 + 根含 Control 子节点。
extends SceneTree

const TO := preload("res://scripts/hud/tactical_overlay.gd")
const HP := preload("res://scripts/hud/hud_panel.gd")

const CAM := {
	"pos": { "x": 0.0, "y": 0.0, "z": 0.0 },
	"forward": { "x": 0.0, "y": 0.0, "z": -1.0 },
	"right": { "x": 1.0, "y": 0.0, "z": 0.0 },
	"up": { "x": 0.0, "y": 1.0, "z": 0.0 },
}

const TEXT_H := 9.0          # _label_c 字号（9px）；底边 = 中心 + TEXT_H/2
const RADAR_BOTTOM_PAD := 32.0   # 修复后 radar_layout 底边距（原 8）

var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_t_a()
	_t_b()
	_t_d()
	# CanvasLayer _ready 延迟到首帧——_t_c 内部 add_child 后等一帧（scene_test 同律）
	await _t_c()
	print("window_size_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _t_a() -> void:
	for size in [[800.0, 600.0], [1280.0, 720.0], [1920.0, 1080.0]]:
		var vp_w := float(size[0])
		var vp_h := float(size[1])
		var lay: Dictionary = TO.radar_layout(vp_w, vp_h)
		var rr := float(lay.rr)
		var rcy := float(lay.rcy)
		var rcx := float(lay.rcx)
		var wing_bottom := rcy + rr + TO.LABEL_DY_WING + TEXT_H * 0.5
		var shots_bottom := rcy + rr + TO.LABEL_DY_SHOTS + TEXT_H * 0.5
		_ck(wing_bottom < vp_h,
			"a: 僚机指令 label bottom %.1f < vp_h %.0f at %dx%d" % [wing_bottom, vp_h, int(vp_w), int(vp_h)])
		_ck(shots_bottom < vp_h,
			"a: SHOTS label bottom %.1f < vp_h %.0f at %dx%d" % [shots_bottom, vp_h, int(vp_w), int(vp_h)])
		# 雷达圆 + 标签栈右锚保留（不溢出右/下边界）
		_ck(rcx + rr + 86.0 <= vp_w + 1e-6, "a: radar right anchor inside at %dx%d" % [int(vp_w), int(vp_h)])
		_ck(rcy - rr > 0.0, "a: radar circle top inside at %dx%d" % [int(vp_w), int(vp_h)])

func _t_b() -> void:
	# 1280×720 intended position 保留（修复后设计值：双行完整可见于雷达圆下）
	var lay: Dictionary = TO.radar_layout(1280.0, 720.0)
	var rr := float(lay.rr)
	var rcy := float(lay.rcy)
	_ck(absf((rcy + rr + TO.LABEL_DY_SHOTS) - (720.0 - 38.0)) < 1e-6,
		"b: SHOTS label center == 682 (vp_h-38) at 1280x720 (got %.4f)" % (rcy + rr + TO.LABEL_DY_SHOTS))
	_ck(absf((rcy + rr + TO.LABEL_DY_WING) - (720.0 - 14.0)) < 1e-6,
		"b: 僚机指令 label center == 706 (vp_h-14) at 1280x720 (got %.4f)" % (rcy + rr + TO.LABEL_DY_WING))
	_ck(absf((TO.LABEL_DY_WING - TO.LABEL_DY_SHOTS) - 24.0) < 1e-6,
		"b: label stack gap preserved 24 (got %.4f)" % (TO.LABEL_DY_WING - TO.LABEL_DY_SHOTS))
	_ck(TO.LABEL_DY_WING > TO.LABEL_DY_SHOTS, "b: 僚机指令 below SHOTS (order preserved)")
	# 底边距常量与修复值一致（回归护栏：误改回 8 即红）
	_ck(absf(rcy - (720.0 - 18.0 - 78.0 - RADAR_BOTTOM_PAD)) < 1e-6,
		"b: radar_layout bottom pad == 32 (got %.4f)" % (720.0 - rcy - 18.0 - 78.0))

func _t_d() -> void:
	# gap-1：顶栏邻接修复——800×600 最坏 case status/mission/armament 互不接触；
	# ≥900 intended position 保留（默认宽 340 居中不变）；800 收缩宽 == 300。
	var r8: Dictionary = HP.top_panel_rects(800.0)
	var s8: Rect2 = r8.status
	var m8: Rect2 = r8.mission
	var a8: Rect2 = r8.armament
	_ck(s8.end.x < m8.position.x,
		"gap-1: status/mission touch-free at 800 (status end %.1f vs mission start %.1f)" % [s8.end.x, m8.position.x])
	_ck(m8.end.x < a8.position.x,
		"gap-1: mission/armament touch-free at 800 (mission end %.1f vs armament start %.1f)" % [m8.end.x, a8.position.x])
	_ck(absf(float(r8.mw) - 300.0) < 1e-9,
		"gap-1: mission shrunk to 300 at 800 (got %.1f)" % float(r8.mw))
	for w in [900.0, 1280.0, 1920.0]:
		var r: Dictionary = HP.top_panel_rects(w)
		var m: Rect2 = r.mission
		_ck(absf(float(r.mw) - 340.0) < 1e-9 and absf(m.position.x - (w / 2.0 - 170.0)) < 1e-9,
			"gap-1: intended mission position preserved at %.0f (mw %.1f mx %.1f)" % [w, float(r.mw), m.position.x])

func _t_c() -> void:
	# 合成视口注入（与 tactical_overlay_test 同律：feed extras vp_w/vp_h）
	var ov: Node = TO.new()
	root.add_child(ov)
	await process_frame
	for size in [[800.0, 600.0], [1280.0, 720.0], [1920.0, 1080.0]]:
		ov.feed({}, { "cam": CAM, "vp_w": float(size[0]), "vp_h": float(size[1]),
			"player": { "x": 0.0, "y": 10500.0, "z": 0.0 } })
		_ck(ov.get_child_count() >= 1,
			"c: feed at %dx%d builds control children" % [int(size[0]), int(size[1])])
	root.remove_child(ov)
	ov.free()