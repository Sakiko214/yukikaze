# low_spec_test.gd — 低配模式配置模块测试（纯逻辑；headless）。
# 运行：C:/pinoeer/tools/godot/godot_console.exe --headless --path godot
#       -s tests/low_spec_test.gd   （退出码 0 当且仅当全过）
# 断言：
#  (a) config(true) == 文档化低配 dict（mode 2 / factor 0.6 / grid 65 / perf 1 /
#      cull_scale 0.75 / lod_bias 1；6 键契约）。
#  (b) config(false) == W16a/W16b 基线（mode 0 / 1.0 / 129 / 0 / 1.0 / 0）。
#  (c) from_env_values/from_env 解析 1/true/0/false/缺省（大小写/空白不敏感）+
#      SCALE 覆盖（生效/强制 mode/钳制/无效忽略）+ OS.set_environment 真 env 回环。
#  (d) 收紧律：cull_dist(config(true)) == 15000；基线 == 20000。
#  (e) 确定性：重复调用深相等；返回 dict 新鲜（变更不泄漏）。
extends SceneTree

const LowSpecMode := preload("res://scripts/game/low_spec.gd")

var _fails := 0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	print("low_spec_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _t_a() -> void:
	var c := LowSpecMode.config(true)
	_ck(c.size() == 6, "a: key contract 6 keys (got %d)" % c.size())
	_ck(int(c.get("content_scale_mode", -1)) == 2, "a: content_scale_mode == 2 (VIEWPORT)")
	_ck(absf(float(c.get("content_scale_factor", 0.0)) - 0.6) < 1e-12, "a: factor == 0.6")
	_ck(int(c.get("terrain_grid", 0)) == 65, "a: terrain_grid == 65")
	_ck(int(c.get("perf_level_target", -1)) == 1, "a: perf_level_target == 1")
	_ck(absf(float(c.get("cull_dist_scale", 0.0)) - 0.75) < 1e-12, "a: cull_dist_scale == 0.75")
	_ck(int(c.get("lod_bias", -1)) == 1, "a: lod_bias == 1")

func _t_b() -> void:
	var c := LowSpecMode.config(false)
	_ck(c.size() == 6, "b: key contract 6 keys (got %d)" % c.size())
	_ck(int(c.get("content_scale_mode", -1)) == 0, "b: content_scale_mode == 0 (DISABLED)")
	_ck(absf(float(c.get("content_scale_factor", 0.0)) - 1.0) < 1e-12, "b: factor == 1.0")
	_ck(int(c.get("terrain_grid", 0)) == 129, "b: terrain_grid == 129")
	_ck(int(c.get("perf_level_target", -1)) == 0, "b: perf_level_target == 0")
	_ck(absf(float(c.get("cull_dist_scale", 0.0)) - 1.0) < 1e-12, "b: cull_dist_scale == 1.0")
	_ck(int(c.get("lod_bias", -1)) == 0, "b: lod_bias == 0")

func _t_c() -> void:
	# 纯解析核
	var low := LowSpecMode.from_env_values("1", "")
	_ck(int(low.get("content_scale_mode", -1)) == 2 and absf(float(low.get("content_scale_factor", 0.0)) - 0.6) < 1e-12,
		"c: '1' → low dict")
	var low2 := LowSpecMode.from_env_values("true", "")
	_ck(int(low2.get("content_scale_mode", -1)) == 2, "c: 'true' → low")
	var low3 := LowSpecMode.from_env_values("TRUE", "")
	_ck(int(low3.get("content_scale_mode", -1)) == 2, "c: 'TRUE' (case) → low")
	var low4 := LowSpecMode.from_env_values(" 1 ", "")
	_ck(int(low4.get("content_scale_mode", -1)) == 2, "c: ' 1 ' (whitespace) → low")
	var base1 := LowSpecMode.from_env_values("0", "")
	_ck(int(base1.get("content_scale_mode", -1)) == 0, "c: '0' → baseline")
	var base2 := LowSpecMode.from_env_values("false", "")
	_ck(int(base2.get("content_scale_mode", -1)) == 0, "c: 'false' → baseline")
	var base3 := LowSpecMode.from_env_values("", "")
	_ck(int(base3.get("content_scale_mode", -1)) == 0, "c: absent → baseline")
	var base4 := LowSpecMode.from_env_values("yes", "")
	_ck(int(base4.get("content_scale_mode", -1)) == 0, "c: arbitrary → baseline")
	# SCALE 覆盖
	var ov1 := LowSpecMode.from_env_values("1", "0.25")
	_ck(absf(float(ov1.get("content_scale_factor", 0.0)) - 0.25) < 1e-12, "c: override 0.25 applied")
	var ov2 := LowSpecMode.from_env_values("", "0.5")
	_ck(int(ov2.get("content_scale_mode", -1)) == 2 and absf(float(ov2.get("content_scale_factor", 0.0)) - 0.5) < 1e-12,
		"c: scale-only override forces mode 2 + factor")
	var ov3 := LowSpecMode.from_env_values("1", "abc")
	_ck(absf(float(ov3.get("content_scale_factor", 0.0)) - 0.6) < 1e-12, "c: invalid override ignored")
	var ov4 := LowSpecMode.from_env_values("1", "0")
	_ck(absf(float(ov4.get("content_scale_factor", 0.0)) - 0.6) < 1e-12, "c: zero override ignored")
	var ov5 := LowSpecMode.from_env_values("1", "2.0")
	_ck(absf(float(ov5.get("content_scale_factor", 0.0)) - 1.0) < 1e-12, "c: override clamped to 1.0")
	var ov6 := LowSpecMode.from_env_values("1", "0.01")
	_ck(absf(float(ov6.get("content_scale_factor", 0.0)) - 0.05) < 1e-12, "c: override clamped to 0.05")
	# 真 env 回环（OS.set_environment）
	OS.set_environment("YUKIKAZE_LOWSPEC", "1")
	var e1 := LowSpecMode.from_env()
	_ck(int(e1.get("content_scale_mode", -1)) == 2, "c: env '1' → low via from_env")
	OS.set_environment("YUKIKAZE_LOWSPEC", "true")
	var e2 := LowSpecMode.from_env()
	_ck(int(e2.get("content_scale_mode", -1)) == 2, "c: env 'true' → low via from_env")
	OS.set_environment("YUKIKAZE_LOWSPEC", "0")
	var e3 := LowSpecMode.from_env()
	_ck(int(e3.get("content_scale_mode", -1)) == 0, "c: env '0' → baseline via from_env")
	OS.set_environment("YUKIKAZE_LOWSPEC", "false")
	var e4 := LowSpecMode.from_env()
	_ck(int(e4.get("content_scale_mode", -1)) == 0, "c: env 'false' → baseline via from_env")
	OS.set_environment("YUKIKAZE_LOWSPEC", "")
	var e5 := LowSpecMode.from_env()
	_ck(int(e5.get("content_scale_mode", -1)) == 0, "c: env empty → baseline via from_env")
	OS.set_environment("YUKIKAZE_LOWSPEC", "1")
	OS.set_environment("YUKIKAZE_LOWSPEC_SCALE", "0.25")
	var e6 := LowSpecMode.from_env()
	_ck(absf(float(e6.get("content_scale_factor", 0.0)) - 0.25) < 1e-12, "c: env scale override via from_env")
	OS.set_environment("YUKIKAZE_LOWSPEC", "")
	OS.set_environment("YUKIKAZE_LOWSPEC_SCALE", "")

func _t_d() -> void:
	_ck(absf(LowSpecMode.cull_dist(LowSpecMode.config(true)) - 15000.0) < 1e-9,
		"d: low cull_dist == 15000 (0.75 × 20000)")
	_ck(absf(LowSpecMode.cull_dist(LowSpecMode.config(false)) - 20000.0) < 1e-9,
		"d: baseline cull_dist == 20000")

func _t_e() -> void:
	var c1 := LowSpecMode.config(true)
	var c2 := LowSpecMode.config(true)
	_ck(c1 == c2, "e: config(true) deterministic (deep equal)")
	var b1 := LowSpecMode.config(false)
	var b2 := LowSpecMode.config(false)
	_ck(b1 == b2, "e: config(false) deterministic (deep equal)")
	c1["terrain_grid"] = 999
	_ck(int(LowSpecMode.config(true).get("terrain_grid", 0)) == 65,
		"e: fresh dict per call (mutation isolation)")
	var v1 := LowSpecMode.from_env_values("1", "0.25")
	var v2 := LowSpecMode.from_env_values("1", "0.25")
	_ck(v1 == v2, "e: from_env_values deterministic (deep equal)")