# jet_flame_test.gd — 喷焰模块断言（headless）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/jet_flame_test.gd
# (a) attach 每喷口节点数：core×3 + glow×1 + plume×3 + mach×4 = 11
# (b) perfLevel 0 全可见；1/2 隐 plume+mach 保 core+glow；可见性仅在状态变化时切换
# (c) odim 律：odim_for 随距离单调；羽流透明度随相机距离单调（上游近距降透明度防糊屏）
# (d) B15-5 世界位置派生：旋转母链下手算 Transform3D·nozzle 与事件 world 一致
# (e) 全部变换有限
# 退出码：全过 0，否则 1。
extends SceneTree

const Jet := preload("res://scripts/visual/jet_flame.gd")

var _fails := 0

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	_t_h()
	print("jet_flame_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _mk_owner() -> Node3D:
	var owner := Node3D.new()
	owner.name = "flameOwner"
	Jet.attach_flame(owner, Jet.NOZZLES_YUKI, "faf", 1.0, 1.0)
	return owner

func _t_a() -> void:
	var owner := _mk_owner()
	_ck(owner.get_child_count() == 2, "a0: 双喷口 grp (got %d)" % owner.get_child_count())
	for gi in owner.get_child_count():
		var grp: Node3D = owner.get_child(gi)
		var core := 0
		var plume := 0
		var mach := 0
		var glow := 0
		for c in grp.get_children():
			if c.name.begins_with("core_"):
				core += 1
				_ck(c is MeshInstance3D, "a1: core 为网格")
			elif c.name.begins_with("plume_"):
				plume += 1
				_ck(c is MeshInstance3D, "a2: plume 为网格")
			elif c.name.begins_with("mach_"):
				mach += 1
				_ck(c is Sprite3D, "a3: mach 为 sprite")
			elif c.name == "glow":
				glow += 1
				_ck(c is Sprite3D, "a4: glow 为 sprite")
		_ck(core == 3 and plume == 3 and mach == 4 and glow == 1,
			"a5: grp%d 节点数 core3/plume3/mach4/glow1 (got %d/%d/%d/%d)" % [gi, core, plume, mach, glow])
		# 交叉角：core k·60°、plume k·60°+30°
		var c0: MeshInstance3D = grp.get_child(0)
		_ck(absf(c0.rotation.z) < 1e-6, "a6: core0 角 0")
	print("observed a: grps=", owner.get_child_count())

func _t_b() -> void:
	var owner := _mk_owner()
	var ref2 := Jet.attach_flame(owner, [], "faf", 1.0, 1.0)
	_ck((ref2.parts as Array).size() == 0, "b0: 空喷口表")
	var owner2 := Node3D.new()
	var r := Jet.attach_flame(owner2, Jet.NOZZLES_YUKI, "faf", 1.0, 1.0)
	var ps: Array = r.parts
	# perf 0：全可见
	var e0: Dictionary = Jet.update_flame(r, 0.0, 0.016, 0, Vector3(0.0, 0.0, 0.0), 1.0)
	for p_v in ps:
		var p: Dictionary = p_v
		for m_v in p.plume:
			_ck((m_v as MeshInstance3D).visible, "b1: perf0 plume 可见")
		for m_v in p.mach:
			_ck((m_v as Sprite3D).visible, "b2: perf0 mach 可见")
		for m_v in p.core:
			_ck((m_v as MeshInstance3D).visible, "b3: perf0 core 可见")
		_ck((p.glow as Sprite3D).visible, "b4: perf0 glow 可见")
	# perf 1：plume+mach 隐，core+glow 可见；toggled 一次
	var e1: Dictionary = Jet.update_flame(r, 0.0, 0.016, 1, Vector3(0.0, 0.0, 0.0), 2.0)
	_ck((e1.toggled as Array).size() == ps.size(), "b5: 状态变化 toggled 一次/部件 (got %d)" % (e1.toggled as Array).size())
	for p_v in ps:
		var p: Dictionary = p_v
		for m_v in p.plume:
			_ck(not (m_v as MeshInstance3D).visible, "b6: perf1 plume 隐")
		for m_v in p.mach:
			_ck(not (m_v as Sprite3D).visible, "b7: perf1 mach 隐")
		for m_v in p.core:
			_ck((m_v as MeshInstance3D).visible, "b8: perf1 core 保")
		_ck((p.glow as Sprite3D).visible, "b9: perf1 glow 保")
	# perf 1 再调用：不再 toggled
	var e2: Dictionary = Jet.update_flame(r, 0.0, 0.016, 1, Vector3(0.0, 0.0, 0.0), 3.0)
	_ck((e2.toggled as Array).size() == 0, "b10: 同状态不重复切换")
	# perf 2 同隐
	var e3: Dictionary = Jet.update_flame(r, 0.0, 0.016, 2, Vector3(0.0, 0.0, 0.0), 4.0)
	_ck((e3.toggled as Array).size() == 0, "b11: perf2 不再切换")
	for p_v in ps:
		var p: Dictionary = p_v
		for m_v in p.plume:
			_ck(not (m_v as MeshInstance3D).visible, "b12: perf2 plume 隐")
	# 回 perf 0：再切换一次并复现可见
	var e4: Dictionary = Jet.update_flame(r, 0.0, 0.016, 0, Vector3(0.0, 0.0, 0.0), 5.0)
	_ck((e4.toggled as Array).size() == ps.size(), "b13: 回 perf0 再切换")
	for p_v in ps:
		var p: Dictionary = p_v
		for m_v in p.plume:
			_ck((m_v as MeshInstance3D).visible, "b14: 回 perf0 plume 可见")
	print("observed b: toggled=", (e1.toggled as Array).size())

func _t_c() -> void:
	_ck(absf(Jet.odim_for(26.0) - 0.62) < 1e-9, "c1: odim(26)=0.62")
	_ck(absf(Jet.odim_for(200.0) - 1.0) < 1e-9, "c2: odim(200)=1")
	# clamp 地板 0.62 覆盖 cd≤54.5：非严格单调 + 60→120 严格增
	_ck(Jet.odim_for(26.0) <= Jet.odim_for(50.0) and Jet.odim_for(50.0) <= Jet.odim_for(60.0)
		and Jet.odim_for(60.0) < Jet.odim_for(120.0), "c3: odim 单调（地板 0.62 内平台）")
	var owner := Node3D.new()
	var r := Jet.attach_flame(owner, Jet.NOZZLES_YUKI, "faf", 1.0, 1.0)
	# 近相机 vs 远相机：羽流透明度单调（上游近距降透明度防糊屏：odim 近小远大）
	var en: Dictionary = Jet.update_flame(r, 0.0, 0.016, 0, Vector3(0.0, 0.0, -5.0), 1.0)
	var ef: Dictionary = Jet.update_flame(r, 0.0, 0.016, 0, Vector3(0.0, 0.0, 300.0), 2.0)
	_ck((en.plume_opacity as Array).size() > 0 and (ef.plume_opacity as Array).size() > 0, "c4: 事件有羽流透明度")
	var near_op := float((en.plume_opacity as Array)[0])
	var far_op := float((ef.plume_opacity as Array)[0])
	_ck(far_op > near_op, "c5: 远相机羽流更亮（odim 单调放大）(near %.4f far %.4f)" % [near_op, far_op])
	var odim_near := float((en.odims as Array)[0])
	var odim_far := float((ef.odims as Array)[0])
	_ck(odim_far > odim_near, "c6: odim 远大于近")
	print("observed c: near_op=%.4f far_op=%.4f" % [near_op, far_op])

func _t_d() -> void:
	var owner := Node3D.new()
	Jet.attach_flame(owner, Jet.NOZZLES_YUKI, "faf", 1.0, 1.0)
	# 母链：Y 轴 90° 旋转 + 平移 (10,20,30)
	var bas := Basis(Vector3(0.0, 0.0, -1.0), Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.0, 0.0))
	owner.global_transform = Transform3D(bas, Vector3(10.0, 20.0, 30.0))
	var expected := Vector3(4.30 + 10.0, -0.092 + 20.0, -0.96 + 30.0)
	var refd := _rebuild_ref(owner)
	refd.root_transform = Transform3D(bas, Vector3(10.0, 20.0, 30.0))
	var ev: Dictionary = Jet.update_flame(refd, 0.0, 0.016, 0, Vector3(0.0, 0.0, 0.0), 1.0)
	var got: Vector3 = (ev.world as Array)[0]
	_ck((got - expected).length() < 1e-4, "d1: 世界位置=手算母链 (got %s expected %s)" % [str(got), str(expected)])
	print("observed d: got=", got)

func _rebuild_ref(owner: Node3D) -> Dictionary:
	# attach 的 ref 不透明暴露——重新 attach 到同 owner 会叠 grp；改用 owner 子节点重建 part 引用
	var parts: Array = []
	for gi in owner.get_child_count():
		var grp: Node3D = owner.get_child(gi)
		if not grp.name.begins_with("flame_grp_"):
			continue
		var core: Array = []
		var plume: Array = []
		var mach: Array = []
		var glow: Sprite3D = null
		for c in grp.get_children():
			if c.name.begins_with("core_"):
				core.append(c)
			elif c.name.begins_with("plume_"):
				plume.append(c)
			elif c.name.begins_with("mach_"):
				mach.append(c)
			elif c.name == "glow":
				glow = c
		parts.append({
			"grp": grp, "glow": glow, "core": core, "plume": plume, "mach": mach,
			"phase": 0.0, "_hid": false,
			"glow_dim": Jet.GeometryHelpers.hex_color(Jet.GLOW_DIM.faf),
			"glow_ab": Jet.GeometryHelpers.hex_color(Jet.GLOW_AB.faf),
		})
	return {"parts": parts, "thr": 0.0, "size": 1.0, "root": owner}

func _t_e() -> void:
	var owner := _mk_owner()
	Jet.update_flame(_rebuild_ref(owner), 1.0, 0.5, 0, Vector3(10.0, 10.0, 10.0), 7.0)
	Jet.update_flame(_rebuild_ref(owner), 1.0, 0.5, 1, Vector3(10.0, 10.0, 10.0), 8.0)
	var bad := 0
	var stack: Array = [owner]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is Node3D:
			var n3: Node3D = n
			var o: Vector3 = n3.position
			var s: Vector3 = n3.scale
			if not is_finite(o.x) or not is_finite(o.y) or not is_finite(o.z):
				bad += 1
			if not is_finite(s.x) or not is_finite(s.y) or not is_finite(s.z):
				bad += 1
			var cols: Array = [n3.basis.x, n3.basis.y, n3.basis.z]
			for bv_v in cols:
				var bv: Vector3 = bv_v
				if not is_finite(bv.x) or not is_finite(bv.y) or not is_finite(bv.z):
					bad += 1
	_ck(bad == 0, "e1: 全部变换有限 (bad=%d)" % bad)
	print("observed e: bad=", bad)

func _t_h() -> void:
	# D9 保真：纹理 stop 与上游 canvas 渐变对齐（index.html 7257-7326）。
	# 采样点 (16,16)/(16,0) 相对纹素中心偏半像素：期望值按同一 d/u 用 stop 表手算。
	var d_off := sqrt(0.5) / 15.5   # (16,16) 径向偏置
	var glow_img: Image = Jet._tex("glow").get_image()
	var cg: Color = glow_img.get_pixel(16, 16)
	var cg_exp: Color = Jet._grad(Jet.STOP_GLOW, d_off)
	_ck(_cdist(cg, cg_exp) < 2e-3, "h1: glow 中心=stop 律 (got %s exp %s)" % [str(cg), str(cg_exp)])
	var outer_img: Image = Jet._tex("outer").get_image()
	var co: Color = outer_img.get_pixel(16, 0)
	var co_exp := Jet._grad(Jet.STOP_OUTER, 0.0)
	var mo := Jet._grad_mask_h(16.0 / 31.0)
	_ck(_cdist(co, Color(co_exp.r, co_exp.g, co_exp.b, co_exp.a * mo)) < 2e-3,
		"h2: outer 根部中心=stop0×mask (got %s)" % str(co))
	var ce: Color = outer_img.get_pixel(0, 0)
	_ck(ce.a < 0.01, "h3: outer 边缘羽化 0 (got %.3f)" % ce.a)
	var core_img: Image = Jet._tex("core").get_image()
	var cc: Color = core_img.get_pixel(16, 16)
	var cc_exp: Color = Jet._grad(Jet.STOP_CORE, d_off)
	_ck(_cdist(cc, cc_exp) < 2e-3, "h4: core 中心=stop 律 (got %s)" % str(cc))
	var dia_img: Image = Jet._tex("diamond").get_image()
	var cd: Color = dia_img.get_pixel(16, 16)
	_ck(cd.a > 0.8 and cd.r > 0.9, "h5: diamond 中心白 0.85 source-over (got %s)" % str(cd))
	print("observed h: glow=%s outer=%s" % [str(cg), str(co)])

func _cdist(a: Color, b: Color) -> float:
	var d := a - b
	return sqrt(d.r * d.r + d.g * d.g + d.b * d.b + d.a * d.a)