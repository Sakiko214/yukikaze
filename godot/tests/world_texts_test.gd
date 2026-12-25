# world_texts_test.gd — W12 世界文本生产器断言（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/world_texts_test.gd
# (a) 生产→tick→过期生命周期（life 律 + alpha 淡出律 clamp(life,0,1)）
# (b) 默认寿命：世界 1.2 / 屏幕 1.0（上游 addText3D/addTextP 默认）
# (c) 世界文字上浮 y+=40·dt；屏幕文字无坐标
# (d) 上限 64（最旧丢弃；偏差记录：上游无上限）
# (e) 回绕平移仅作用世界文字
# (f) 同操作两遍快照一致
# 退出码：全过 0，否则 1。
extends SceneTree

const WT := preload("res://scripts/game/world_texts.gd")

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	_t_f()
	print("world_texts_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _mk() -> Dictionary:
	return {"texts": []}

func _t_a() -> void:
	var st := _mk()
	var rec := WT.produce_world_text(st, 100.0, 200.0, 300.0, "设施摧毁 +500", 1.2)
	_ck(float(rec.life) == 1.2 and str(rec.str) == "设施摧毁 +500", "a1: 记录字段")
	var e1: Dictionary = WT.tick(st, 0.6)
	_ck(int(e1.alive) == 1 and int(e1.expired) == 0, "a2: 0.6s 存活")
	_ck(absf(WT.fade_alpha(rec) - 0.6) < 1e-9, "a3: alpha=clamp(life)=0.6")
	var e2: Dictionary = WT.tick(st, 0.7)
	_ck(int(e2.expired) == 1 and int(e2.alive) == 0, "a4: life≤0 过期移除")
	_ck((st.texts as Array).size() == 0, "a5: texts 清空")
	# 屏幕文字同生命周期
	var st2 := _mk()
	WT.produce_screen_text(st2, "HUD 显示", 0.3)
	var e3: Dictionary = WT.tick(st2, 0.35)
	_ck(int(e3.expired) == 1, "a6: 屏幕文字过期")

func _t_b() -> void:
	var st := _mk()
	var rw := WT.produce_world_text(st, 0.0, 0.0, 0.0, "w")
	var rs := WT.produce_screen_text(st, "s")
	_ck(absf(float(rw.life) - 1.2) < 1e-9 and absf(float(rs.life) - 1.0) < 1e-9,
		"b1: 默认寿命 1.2/1.0 (got %.2f/%.2f)" % [float(rw.life), float(rs.life)])

func _t_c() -> void:
	var st := _mk()
	var rw := WT.produce_world_text(st, 10.0, 50.0, 20.0, "w", 5.0)
	var rs := WT.produce_screen_text(st, "s", 5.0)
	WT.tick(st, 0.5)
	_ck(absf(float(rw.y) - (50.0 + 40.0 * 0.5)) < 1e-9, "c1: 世界上浮 y+=40·dt (got %.2f)" % float(rw.y))
	_ck(not rs.has("y") and not rs.has("x"), "c2: 屏幕文字无坐标")

func _t_d() -> void:
	var st := _mk()
	for i in range(70):
		WT.produce_world_text(st, float(i), 0.0, 0.0, "t-%d" % i, 5.0)
	_ck((st.texts as Array).size() == 64, "d1: 上限 64 (got %d)" % (st.texts as Array).size())
	_ck(str((st.texts as Array)[0].str) == "t-6", "d2: 最旧丢弃 (first=%s)" % str((st.texts as Array)[0].str))

func _t_e() -> void:
	var st := _mk()
	var rw := WT.produce_world_text(st, 10.0, 0.0, 20.0, "w", 5.0)
	WT.produce_screen_text(st, "s", 5.0)
	WT.apply_world_shift(st, 48000.0, -24000.0)
	_ck(absf(float(rw.x) - 48010.0) < 1e-9 and absf(float(rw.z) - (-23980.0)) < 1e-9,
		"e1: 回绕平移世界文字 (x=%.1f z=%.1f)" % [float(rw.x), float(rw.z)])

func _t_f() -> void:
	var a: Array = _wt_run()
	var b: Array = _wt_run()
	_ck(str(a) == str(b), "f1: 同操作两遍一致")
	print("observed f: ", str(a))

func _wt_run() -> Array:
	var st := _mk()
	var rw := WT.produce_world_text(st, 1.0, 2.0, 3.0, "a", 1.0)
	var rs := WT.produce_screen_text(st, "b", 1.0)
	WT.tick(st, 0.25)
	WT.apply_world_shift(st, 10.0, 20.0)
	WT.tick(st, 0.8)
	return [str(rw.life), float(rw.y), float(rw.x), float(rw.z), str(rs.life)]