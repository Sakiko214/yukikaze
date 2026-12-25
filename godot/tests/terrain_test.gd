# terrain_test.gd — P1b 平价测试：terrain.gd vs tests/refs/terrain_ref.json（1889 点）。
# 运行（yuki-unity-probe P1a 验证的 SceneTree 形态 + --path 使 res:// 生效）：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/terrain_test.gd
# 断言：全部 |h_gdscript − h_ref| < 1e-9；另跑两遍（静态量保留 / 显式复位）验证确定性。
# 退出码：全过 0，否则 1。
extends SceneTree

const Terrain := preload("res://scripts/flight/terrain.gd")
const TOL := 1e-9

func _init() -> void:
	var f := FileAccess.open("res://tests/refs/terrain_ref.json", FileAccess.READ)
	if f == null:
		print("FAIL: cannot open res://tests/refs/terrain_ref.json")
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		print("FAIL: terrain_ref.json parse error")
		quit(1)
		return
	var rows: Array = parsed.get("rows", [])
	if rows.size() != 1889:
		print("FAIL: expected 1889 rows, got ", rows.size())
		quit(1)
		return

	# --- 第 1 遍：显式复位静态量后全量比对 ---
	Terrain.reset_statics()
	var max_delta := 0.0
	var worst_x := 0.0
	var worst_z := 0.0
	var worst_ref := 0.0
	var worst_got := 0.0
	var n_fail := 0
	for row_v in rows:
		var row: Dictionary = row_v
		var x := float(row.get("x"))
		var z := float(row.get("z"))
		var h_ref := float(row.get("h"))
		var h_gd: float = Terrain.terrain_height_at(x, z)
		var d: float = abs(h_gd - h_ref)
		if d > max_delta:
			max_delta = d
			worst_x = x
			worst_z = z
			worst_ref = h_ref
			worst_got = h_gd
		if d >= TOL:
			n_fail += 1

	# --- 第 2 遍：静态量保留（af_base_ready 已 true，惰性初始化路径不再触发）---
	var max_delta_run2 := 0.0
	for row_v in rows:
		var row: Dictionary = row_v
		var d: float = abs(Terrain.terrain_height_at(float(row.get("x")), float(row.get("z"))) - float(row.get("h")))
		if d > max_delta_run2:
			max_delta_run2 = d

	# --- 第 3 遍：再次显式复位（afInitBase 幂等性）---
	Terrain.reset_statics()
	var max_delta_run3 := 0.0
	for row_v in rows:
		var row: Dictionary = row_v
		var d: float = abs(Terrain.terrain_height_at(float(row.get("x")), float(row.get("z"))) - float(row.get("h")))
		if d > max_delta_run3:
			max_delta_run3 = d

	var ok := n_fail == 0 and max_delta_run2 < TOL and max_delta_run3 < TOL
	if ok:
		print("PASS terrain_test: 1889/1889 points within ", TOL)
	else:
		print("FAIL terrain_test: ", n_fail, " points >= ", TOL)
	print("  max delta run1 = ", max_delta, "  at (", worst_x, ", ", worst_z, ")  ref=", worst_ref, "  gd=", worst_got)
	print("  max delta run2 (statics kept) = ", max_delta_run2)
	print("  max delta run3 (after reset)  = ", max_delta_run3)
	quit(0 if ok else 1)
