# perf_harness.gd — W16a 低配性能测量 harness（ledger v2 W16a）。
# 窗口化运行（fps 需真实渲染；Node 场景，-s 脚本模式无渲染循环）：
#   C:\pinoeer\tools\godot\godot.exe --path <godot dir> res://tools/perf_harness.tscn
# 环境：YUKIKAZE_PERF_MODE=title|recon|faf|banshee（默认 title）
#       YUKIKAZE_PERF_SECONDS=<n 默认 10>
#       YUKIKAZE_PERF_OUT=<json 输出路径>
# 复用 main.gd 的模式启动路径：main.tscn 实例化 deferred 入 root（_ready 期间 root
#   正在 setup children，直接 add_child 会 "Parent node is busy"），首帧 is_node_ready 后
#   _main._on_mode_start(mode, mode=="banshee")（title 模式不触发，标题即基线）。
# 度量（Godot 4.8 实测发现，见 README PERF）：窗口化运行时 Performance 的
#   TIME_FPS / RENDER_TOTAL_PRIMITIVES_IN_FRAME / RENDER_TOTAL_DRAW_CALLS_IN_FRAME /
#   OBJECT_COUNT monitor 停留在初始值（box+camera 探针实证：prim 恒 12、dc 恒 13、
#   fps 恒 0，而 frames_drawn 实跑 ~119/s）→ 自测：
#   fps = ΔEngine.get_frames_drawn() / Δt（每秒采样）；
#   primitives = 可见 MeshInstance3D 网格三角形和（surface_get_array_len/3，mesh 级缓存；
#     树内可见上界代理，不做视锥剔除）；
#   draw_calls 代理 = 可见 MeshInstance3D 实例数；monitor 原值一并记录并标 stale。
#   nodes = SceneTree.get_node_count()（live）；objects = OBJECT_COUNT monitor（标 stale）。
# 输出 JSON：{mode, seconds, fps_avg, fps_min, fps_p95, primitives_avg, nodes_avg,
#   objects_avg, draw_calls_avg, visible_instances_avg, monitors_stale, notes}，随后 quit。
extends Node

var _mode := "title"
var _seconds := 10.0
var _out := ""
var _main: Node = null
var _started := false
var _t := 0.0
var _acc := 0.0
var _last_fd := -1.0
var _samples: Array = []
var _mesh_tris_cache := {}

func _ready() -> void:
	_mode = OS.get_environment("YUKIKAZE_PERF_MODE")
	if _mode == "":
		_mode = "title"
	var s := OS.get_environment("YUKIKAZE_PERF_SECONDS")
	if s != "":
		_seconds = float(s)
	_out = OS.get_environment("YUKIKAZE_PERF_OUT")
	if _out == "":
		_out = "perf_" + _mode + ".json"
	var ps: PackedScene = load("res://scenes/main.tscn")
	_main = ps.instantiate()
	get_tree().root.add_child.call_deferred(_main)

func _mon(name_v: String) -> float:
	var v = Performance.get(StringName(name_v))
	if v == null:
		return 0.0
	return float(v)

func _mesh_tris(mi: MeshInstance3D) -> int:
	var key := mi.get_instance_id()
	if _mesh_tris_cache.has(key):
		return int(_mesh_tris_cache[key])
	var total := 0
	var mesh := mi.mesh
	if mesh != null:
		for si in mesh.get_surface_count():
			total += int(mesh.surface_get_array_len(si) / 3)
	_mesh_tris_cache[key] = total
	return total

func _visible_stats(node: Node) -> Array:
	# [tri_sum, instance_count] 树内可见（不做视锥剔除）
	var tris := 0
	var n := 0
	var stack: Array = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi: MeshInstance3D = cur
			if mi.visible and mi.is_visible_in_tree():
				tris += _mesh_tris(mi)
				n += 1
		for c in cur.get_children():
			stack.append(c)
	return [tris, n]

func _process(delta: float) -> void:
	_t += delta
	_acc += delta
	if not _started and _main != null and _main.is_node_ready():
		_started = true
		if _mode != "title" and _main.has_method("_on_mode_start"):
			_main.call("_on_mode_start", _mode, _mode == "banshee")
	if _acc >= 1.0:
		var interval := _acc
		_acc = 0.0
		var fd := float(Engine.get_frames_drawn())
		if _last_fd >= 0.0 and interval > 0.0:
			# 首秒为 boot 间隔，不计入样本
			var fps_inst := (fd - _last_fd) / interval
			_last_fd = fd
			var vs := _visible_stats(get_tree().root)
			_samples.append({
				"fps": fps_inst,
				"prim": float(vs[0]),
				"vis": float(vs[1]),
				"dc_mon": _mon("RENDER_TOTAL_DRAW_CALLS_IN_FRAME"),
				"nodes": float(get_tree().get_node_count()),
				"objects": _mon("OBJECT_COUNT"),
			})
		else:
			_last_fd = fd
	if _t >= _seconds and _samples.size() > 0:
		_emit()

func _avg(a: Array) -> float:
	var s := 0.0
	for v in a:
		s += float(v)
	return s / float(a.size()) if a.size() > 0 else 0.0

func _emit() -> void:
	var fps: Array = []
	var prim: Array = []
	var vis: Array = []
	var dc: Array = []
	var nodes: Array = []
	var objects: Array = []
	for s in _samples:
		fps.append(float(s.fps))
		prim.append(float(s.prim))
		vis.append(float(s.vis))
		dc.append(float(s.dc_mon))
		nodes.append(float(s.nodes))
		objects.append(float(s.objects))
	fps.sort()
	var n: int = fps.size()
	var p95: float = fps[maxi(0, mini(n - 1, int(0.95 * float(n - 1))))] if n > 0 else 0.0
	var out := {
		"mode": _mode,
		"seconds": _seconds,
		"fps_avg": _avg(fps),
		"fps_min": fps[0] if n > 0 else 0.0,
		"fps_p95": p95,
		"primitives_avg": _avg(prim),
		"nodes_avg": _avg(nodes),
		"objects_avg": _avg(objects),
		"draw_calls_avg": _avg(dc),
		"visible_instances_avg": _avg(vis),
		"monitors_stale": ["TIME_FPS", "RENDER_TOTAL_PRIMITIVES_IN_FRAME",
			"RENDER_TOTAL_DRAW_CALLS_IN_FRAME", "OBJECT_COUNT"],
		"notes": "4.8 windowed: monitors stale at init (box+camera probe); fps self-measured "
			+ "from Engine.get_frames_drawn deltas; primitives = visible-mesh triangle sum "
			+ "(tree-visible upper bound, no frustum cull); draw_calls_avg = stale monitor.",
	}
	var f := FileAccess.open(_out, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out))
		f.close()
	print("perf_harness: ", _out, " ", JSON.stringify(out))
	get_tree().quit()
