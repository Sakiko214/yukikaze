extends SceneTree
## P2a-2 model + chase-camera test suite. Run headless:
##   godot_console.exe --headless --path <godot dir> -s tests/model_test.gd
## Model: buildPlayerObj-equivalent tree structure, transform finiteness, normalizeGroup
## bbox contract, triangle counts, unit normals.
## Chase camera: 3 synthetic scenarios (level cruise / 30° bank / pull-up) × 300 steps,
## convergence to the ported trailing target, FOV clamps, basis facing; plus a
## landscape+boost+ab+shake+huge push-out stress scenario (finiteness only).
## Exit 0 iff all tests pass.

const PlayerModel := preload("res://scripts/model/player_model.gd")
const ChaseCamera := preload("res://scripts/camera/chase_camera.gd")
const GH := preload("res://scripts/model/geometry_helpers.gd")

var failures := 0
var results: Array = []

func _fail(test: String, msg: String) -> void:
	failures += 1
	results.append(test + ":FAIL")
	print("FAIL ", test, ": ", msg)

func _pass(test: String) -> void:
	results.append(test + ":PASS")
	print("PASS ", test)

func _init() -> void:
	_test_model()
	_test_chase_camera()
	print("model_test: ", results.size() - failures, "/", results.size(), " passed")
	quit(0 if failures == 0 else 1)

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _collect(node: Node, nodes: Array, meshes: Array) -> void:
	nodes.append(node)
	if node is MeshInstance3D:
		meshes.append(node)
	for c in node.get_children():
		_collect(c, nodes, meshes)

# world-space AABB over all mesh vertices (corners of each mesh local AABB
# transformed by the mesh's global transform — exact for axis-aligned chains)
func _world_aabb(root: Node3D) -> Dictionary:
	var nodes: Array = []
	var meshes: Array = []
	_collect(root, nodes, meshes)
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	for m in meshes:
		var mi: MeshInstance3D = m
		var am: ArrayMesh = mi.mesh
		if am == null or am.get_surface_count() == 0:
			continue
		var la: AABB = am.get_aabb()
		var gt := GH.global_transform_of(mi)
		for gx in 2:
			for gy in 2:
				for gz in 2:
					var corner := la.position + la.size * Vector3(gx, gy, gz)
					var w: Vector3 = gt * corner
					mn = mn.min(w)
					mx = mx.max(w)
	if mn.x == INF:
		return {"size": Vector3.ZERO, "min": Vector3.ZERO, "max": Vector3.ZERO, "nodes": nodes, "meshes": meshes}
	return {"size": mx - mn, "min": mn, "max": mx, "nodes": nodes, "meshes": meshes}

func _transforms_finite(root: Node3D) -> bool:
	var nodes: Array = []
	var meshes: Array = []
	_collect(root, nodes, meshes)
	for n in nodes:
		var nd: Node3D = n
		var t := GH.global_transform_of(nd)
		if not (is_finite(t.origin.x) and is_finite(t.origin.y) and is_finite(t.origin.z)):
			return false
		for col in [t.basis.x, t.basis.y, t.basis.z]:
			if not (is_finite(col.x) and is_finite(col.y) and is_finite(col.z)):
				return false
	return true

# ---------------------------------------------------------------------------
# model section
# ---------------------------------------------------------------------------

func _test_model() -> void:
	# --- raw model structure ---
	var raw := PlayerModel.build()
	if raw.name == "yukikaze14":
		_pass("model.name == yukikaze14")
	else:
		_fail("model.name", "got " + raw.name)

	var raw_box: Dictionary = _world_aabb(raw)
	var raw_size: Vector3 = raw_box["size"]
	print("  raw model bbox size = (", raw_size.x, ", ", raw_size.y, ", ", raw_size.z, ")")
	if raw_size.x > 0.0 and raw_size.y > 0.0 and raw_size.z > 0.0:
		_pass("raw model bbox positive")
	else:
		_fail("raw model bbox", str(raw_size))

	# --- buildPlayerObj equivalent (normalizeGroup(g, 5, 2.2, 6)) ---
	var model := PlayerModel.build_player_obj()
	var box: Dictionary = _world_aabb(model)
	var nodes: Array = box["nodes"]
	var meshes: Array = box["meshes"]
	var size: Vector3 = box["size"]
	print("  normalized bbox size = (", size.x, ", ", size.y, ", ", size.z, ")")
	print("  root scale = ", model.scale)

	if nodes.size() > 1:
		_pass("node count > 0 (" + str(nodes.size()) + ")")
	else:
		_fail("node count", str(nodes.size()))
	if meshes.size() > 0:
		_pass("mesh count > 0 (" + str(meshes.size()) + ")")
	else:
		_fail("mesh count", str(meshes.size()))

	if _transforms_finite(model):
		_pass("all transforms finite")
	else:
		_fail("transforms finite", "NaN/Inf found")

	# normalizeGroup contract: world bbox within (2*5, 2*2.2, 2*6) + epsilon
	var env := Vector3(10.01, 4.41, 12.01)
	if size.x <= env.x and size.y <= env.y and size.z <= env.z:
		_pass("normalized bbox within (10.01, 4.41, 12.01)")
	else:
		_fail("normalized bbox", str(size) + " > " + str(env))

	# world x P_SCALE (initFxGeo2 setScalar(6) overwrites the normalize scale upstream;
	# report both the normalized-world and the x6 envelope)
	var size6 := size * PlayerModel.P_SCALE
	print("  world x P_SCALE(6) bbox = (", size6.x, ", ", size6.y, ", ", size6.z, ")")
	var env6 := Vector3(60.5, 27.0, 75.5)
	if size6.x <= env6.x and size6.y <= env6.y and size6.z <= env6.z:
		_pass("world x6 bbox within (60.5, 27, 75.5)")
	else:
		_fail("world x6 bbox", str(size6) + " > " + str(env6))

	# --- triangle counts + unit normals on samples ---
	var total_tris := 0
	var normal_bad := 0
	var sampled := 0
	for m in meshes:
		var mi: MeshInstance3D = m
		var am: ArrayMesh = mi.mesh
		var vlen := am.surface_get_array_len(0)
		total_tris += vlen / 3
		if vlen < 3 or vlen % 3 != 0:
			_fail("mesh triangle count", mi.name + ": vertex len " + str(vlen))
			continue
		var arrs := am.surface_get_arrays(0)
		var norms: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL]
		if norms.size() != vlen:
			_fail("mesh normals present", mi.name + ": " + str(norms.size()) + " != " + str(vlen))
			continue
		var sample_idx := [0, vlen / 2, vlen - 1]
		var step := maxi(1, vlen / 64)
		var i := 0
		while i < vlen:
			sample_idx.append(i)
			i += step
		for si in sample_idx:
			var n: Vector3 = norms[si]
			sampled += 1
			if absf(n.length() - 1.0) > 1e-5:
				normal_bad += 1
	if total_tris > 0:
		_pass("triangle counts > 0 (total " + str(total_tris) + ")")
	else:
		_fail("triangle counts", "0 triangles")
	if sampled > 0 and normal_bad == 0:
		_pass("sampled normals unit-length (" + str(sampled) + " samples)")
	else:
		_fail("sampled normals", str(normal_bad) + " bad of " + str(sampled))

# ---------------------------------------------------------------------------
# chase camera section
# ---------------------------------------------------------------------------

func _run_scenario(label: String, q: Quaternion, pos: Vector3, extra: Dictionary, dt: float, steps: int, expect_converge: bool) -> void:
	var cam := ChaseCamera.new(1234)
	var st := {"pos": pos, "quat": q}
	st.merge(extra)
	var last: Dictionary = {}
	var finite_ok := true
	for i in steps:
		last = cam.update(dt, st)
		var p: Vector3 = last["position"]
		if not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z)) or not is_finite(last["fov"]):
			finite_ok = false
			break
	if finite_ok:
		_pass(label + ": positions/fov finite over " + str(steps) + " steps")
	else:
		_fail(label + ": finite", "NaN/Inf during simulation")
		return

	var p: Vector3 = last["position"]
	var fov: float = last["fov"]
	var up: Vector3 = last["up"]
	var basis: Basis = last["basis"]
	var look_target: Vector3 = last["look_target"]
	var target: Vector3 = last["target_position"]

	# expected trailing target from the ported constants: pos - f*90 + 26*Y
	var f: Vector3 = q * Vector3(0.0, 0.0, -1.0)
	var back_mul: float = ChaseCamera.LANDSCAPE_BACK_MUL if bool(extra.get("landscape", false)) else 1.0
	var expected := pos - f * (ChaseCamera.CAM_BACK * back_mul) + Vector3(0.0, ChaseCamera.CAM_UP, 0.0)
	var conv_err := (p - expected).length()
	print("  ", label, ": pos=(", p.x, ", ", p.y, ", ", p.z, ")  expected=(", expected.x, ", ", expected.y, ", ", expected.z, ")  err=", conv_err, "  fov=", fov)
	# 收敛容差：Godot 4.8 官方构建为单精度（real_t=float32），目标坐标 ~10526 处
	# ulp ≈ 0.000977，指数平滑的 float32 平衡误差实测 ~6 ulp（≈0.006）。容差 0.02
	# ≈ 20 ulp——相对初始误差 10526 仍是 >1.5e6 倍收敛；实际误差逐例打印。
	if expect_converge:
		if conv_err < 0.02:
			_pass(label + ": converges to trailing target (err " + str(conv_err) + ", float32 floor)")
		else:
			_fail(label + ": convergence", "err " + str(conv_err) + " >= 0.02")

	# FOV clamps: base 62; landscape +5; boost +4 → max 71; dead zone keeps it in range
	var fov_hi := ChaseCamera.CAM_FOV + (ChaseCamera.LANDSCAPE_FOV_ADD if bool(extra.get("landscape", false)) else 0.0) + 4.0 * float(extra.get("boost_t", 0.0)) + 1e-4
	if fov >= ChaseCamera.CAM_FOV - 1e-6 and fov <= fov_hi:
		_pass(label + ": fov within [62, " + str(fov_hi) + "]")
	else:
		_fail(label + ": fov clamp", str(fov))

	# basis faces the look target (camera -Z toward target)
	var dir := (look_target - p).normalized()
	var fwd: Vector3 = basis * Vector3(0.0, 0.0, -1.0)
	var facing := dir.dot(fwd)
	if facing > 0.999:
		_pass(label + ": basis faces look target (dot " + str(facing) + ")")
	else:
		_fail(label + ": basis facing", "dot " + str(facing))

	# up vector: unit + finite
	if is_finite(up.length()) and absf(up.length() - 1.0) < 1e-5:
		_pass(label + ": up unit-length")
	else:
		_fail(label + ": up vector", str(up))

	# huge push-out (only when huges supplied): final position on/above the 520 sphere
	var huges: Array = extra.get("huges", [])
	if huges.size() > 0:
		var hu: Vector3 = huges[0]
		var d := (p - hu).length()
		if d >= ChaseCamera.HUGE_RADIUS - 1e-6:
			_pass(label + ": huge push-out holds r>=520 (d " + str(d) + ")")
		else:
			_fail(label + ": huge push-out", "d " + str(d) + " < 520")

func _test_chase_camera() -> void:
	var dt := 1.0 / 60.0
	var steps := 300
	# level cruise: q = identity, f = (0,0,-1) → trailing target (0, 10526, 90)
	_run_scenario("chase.cruise", Quaternion.IDENTITY, Vector3(0.0, 10500.0, 0.0), {}, dt, steps, true)
	# 30° bank (roll about forward): f unchanged → same trailing target
	_run_scenario("chase.bank30", Quaternion(Vector3(0.0, 0.0, -1.0), deg_to_rad(30.0)), Vector3(0.0, 10500.0, 0.0), {}, dt, steps, true)
	# pull-up +30° pitch about +X: f = (0, 0.5, -0.866) → target (0, 10481, 77.942)
	_run_scenario("chase.pullup30", Quaternion(Vector3(1.0, 0.0, 0.0), deg_to_rad(30.0)), Vector3(0.0, 10500.0, 0.0), {}, dt, steps, true)
	# stress: landscape + full boost + ab jitter + shake + huge at the trailing spot
	_run_scenario("chase.stress", Quaternion.IDENTITY, Vector3(0.0, 10500.0, 0.0),
		{"landscape": true, "boost_t": 1.0, "ab": true, "shake": 3.0, "huges": [Vector3(0.0, 10526.0, 90.0)]},
		dt, 120, false)
