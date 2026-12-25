extends SceneTree
# tests/scene_test.gd — P2a-1 场景结构无头验证（headless SceneTree）。
# 运行（已验证形态）：
#   godot_console.exe --headless --path <godot-dir> -s tests/scene_test.gd
# 断言：
#   T1 地形网格顶点/三角形计数 = 2·N²·3 非索引（N=YUKIKAZE_TERRAIN_GRID 或默认 352）
#   T2 SkyDome + SeaClouds（26 Sprite3D）节点存在
#   T3 截图钩子参数解析（伪参数注入）：路径/帧数/默认 90/网格覆盖
#   TL 低配模式（YUKIKAZE_LOWSPEC）：基线实例中性（mode 0/grid 129/floor 0/cull 20km/
#   bias 0）+ 低配实例（viewport 0.6/grid 65/floor 1/cull 15km/bias 1）+ 后处理通
#   （synth 敌机 LOD 0→1 粗化 + 16km cull override）
# exit 0 iff all pass。
const MainScene := preload("res://scenes/main.tscn")
const EnemyModelTL := preload("res://scripts/model/enemy_model.gd")
const IG := preload("res://scripts/game/integration_glue.gd")
const BSC27 := preload("res://scripts/game/banshee.gd")
const PhotoObsR := 90.0
const TerrainClsT := preload("res://scripts/flight/terrain.gd")

var failures := 0
var results: Array = []

func _fail(test: String, msg: String) -> void:
	failures += 1
	results.append(test + ":FAIL")
	print("FAIL ", test, ": ", msg)

func _pass(test: String) -> void:
	results.append(test + ":PASS")
	print("PASS ", test)

func _init():
	print("=== P2a-1 scene tests — Godot ", Engine.get_version_info().string, " ===")
	call_deferred("_run_tests")

func _run_tests() -> void:
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	# T0 — P5：boot 建标题；mode_start 建 recon 子系统；title→game 转换
	var tlayer: Node = main.get_node_or_null("TitleLayer")
	var tinner: Node = main.get_node_or_null("TitleLayer/TitleUI")
	if tlayer == null or tinner == null or not tinner.visible:
		_fail("T0", "title layer missing/hidden at boot")
	else:
		main._on_mode_start("recon", false)
		for i in 3:
			await process_frame
		if main.get_node_or_null("TitleLayer/TitleUI").visible:
			_fail("T0", "title still visible after mode_start")
		elif main.get_node_or_null("HudLayer") == null or main.get_node_or_null("AudioBus") == null \
				or main.get_node_or_null("CombatManager") == null or main._glue == null:
			_fail("T0", "recon subsystems missing after mode_start")
		else:
			_pass("T0 (boot title → mode_start recon → HUD/audio/combat/pod live)")
	# T1 — terrain mesh counts
	var tm := main.get_node_or_null("TerrainMesh") as MeshInstance3D
	if tm == null or tm.mesh == null:
		_fail("T1", "TerrainMesh mesh missing")
	else:
		var am := tm.mesh as ArrayMesh
		var arr := am.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: int = main._grid_n
		var expected_verts := 6 * n * n
		var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		if verts.size() != expected_verts or normals.size() != expected_verts or uvs.size() != expected_verts:
			_fail("T1", "counts verts=%d normals=%d uvs=%d expected=%d (grid=%d)" % [
				verts.size(), normals.size(), uvs.size(), expected_verts, n])
		else:
			# 非平面性抽查：顶点高度应有变化（网格非零起伏）
			var h_min := 1e18
			var h_max := -1e18
			for i in range(0, verts.size(), 997):
				var y := verts[i].y
				h_min = minf(h_min, y)
				h_max = maxf(h_max, y)
			if h_max - h_min < 10.0:
				_fail("T1", "terrain looks flat: h range %.1f..%.1f" % [h_min, h_max])
			else:
				_pass("T1 (terrain %d verts = 6·%d², h range %.0f..%.0f)" % [expected_verts, n, h_min, h_max])
	# T2 — sky dome + sea clouds
	var sky := main.get_node_or_null("SkyDome")
	var clouds := main.get_node_or_null("SeaClouds")
	if sky == null or clouds == null:
		_fail("T2", "SkyDome or SeaClouds missing (sky=%s clouds=%s)" % [str(sky != null), str(clouds != null)])
	else:
		var sprite_count := 0
		for c in clouds.get_children():
			if c is Sprite3D:
				sprite_count += 1
		if sprite_count != 26:
			_fail("T2", "expected 26 cloud sprites, got %d" % sprite_count)
		else:
			_pass("T2 (SkyDome + 26 SeaCloud sprites)")
	# T3 — screenshot hook arg parsing (fake args)
	main._parse_shot_args(PackedStringArray(["YUKIKAZE_SHOT=C:/tmp/shot_a.png", "YUKIKAZE_SHOT_FRAMES=5"]), "")
	if main._shot_path != "C:/tmp/shot_a.png" or main._shot_frames != 5 or not main._shot_pending:
		_fail("T3", "explicit args wrong: path=%s frames=%d pending=%s" % [main._shot_path, main._shot_frames, str(main._shot_pending)])
	else:
		main._parse_shot_args(PackedStringArray(["YUKIKAZE_SHOT=C:/tmp/shot_b.png"]), "")
		if main._shot_frames != 90:
			_fail("T3", "default frames should be 90, got %d" % main._shot_frames)
		else:
			main._parse_shot_args(PackedStringArray(), "257")
			if main._grid_n != 257:
				_fail("T3", "env grid override failed: %d" % main._grid_n)
			else:
				_pass("T3 (shot args: path/frames/default-90/env-grid)")
	# T4 — combat manager：节点/dummy/池初始化/合成 fire→update 循环
	var cm: Node = main.get_node_or_null("CombatManager")
	if cm == null:
		_fail("T4", "CombatManager node missing")
	else:
		var enemies: Array = cm.st.get("enemies", [])
		var dummy_node := cm.get_node_or_null("DummyTarget")
		var ps: Dictionary = cm.pool_sizes()
		if enemies.size() != 1 or dummy_node == null or not bool((dummy_node as MeshInstance3D).visible):
			_fail("T4", "dummy target missing/hidden: enemies=%d node=%s" % [enemies.size(), str(dummy_node != null)])
		elif int(ps.get("tracer_free", 0)) < 20 or int(ps.get("missile_free", 0)) < 6 or int(ps.get("flare_free", 0)) < 8:
			_fail("T4", "pools not initialized: %s" % str(ps))
		else:
			var r: Dictionary = cm.debug_cycle()
			print("  [T4] cycle=", str(r))
			if int(r.get("gun", 0)) != 2:
				_fail("T4", "gun burst spawned %s expected 2 (double gate)" % str(r.get("gun")))
			elif int(r.get("missile", 0)) != 2:
				_fail("T4", "missile volley spawned %s expected 2" % str(r.get("missile")))
			elif int(r.get("flare", 0)) < 2 or int(r.get("flare", 0)) > 3:
				_fail("T4", "flare salvo %s expected 2..3" % str(r.get("flare")))
			elif not bool(r.get("locked", false)):
				_fail("T4", "cycle_lock did not acquire dummy target")
			elif bool(r.get("msl_target_null", true)):
				_fail("T4", "missile has no guiding target")
			elif int(r.get("nodes", 0)) != int(r.get("p_bullets", 0)) + int(r.get("missiles", 0)) + int(r.get("flares", 0)):
				_fail("T4", "pooled node count mismatch: %s" % str(r))
			else:
				_pass("T4 (combat manager: dummy+pools+synthetic cycle %d/%d/%d)" % [
					r.get("gun"), r.get("missile"), r.get("flare")])
	# T5 — P2d：HUD 层消费活值快照；audio bus 存在 + 引擎状态收敛
	var hud: CanvasLayer = main.get_node_or_null("HudLayer")
	var audio: Node = main.get_node_or_null("AudioBus")
	if hud == null or audio == null:
		_fail("T5", "HudLayer/AudioBus missing (hud=%s audio=%s)" % [str(hud != null), str(audio != null)])
	else:
		var snap: Dictionary = main._last_hud
		if snap.is_empty() or float(snap.get("spd", 0.0)) <= 0.0:
			_fail("T5", "HUD snapshot not live: spd=%s" % str(snap.get("spd", null)))
		else:
			for i in 240:
				audio.update_engine(1.0 / 60.0, 600.0, true, true, true, false)
			var es: Dictionary = audio.engine_state()
			if absf(float(es["freq"]) - 102.0) > 1.0 or absf(float(es["gain"]) - 0.075) > 0.002:
				_fail("T5", "engine state not converged: %s" % str(es))
			else:
				_pass("T5 (HUD live snapshot spd=%d; audio engine freq=%.1f gain=%.3f)" % [
					int(snap.get("spd", 0)), es["freq"], es["gain"]])
	# T6 — P2e：穹顶深度修正标志 + 战术覆盖层节点与相机基接收
	# 4.8 实证：ShaderMaterial 继承 Material（无 no_depth_test/depth_draw_mode 属性）——
	# 深度写关 = shader 源含 depth_draw_never；深度测试失效化 = sorting_offset 先绘（>0）。
	var dome: MeshInstance3D = main.get_node_or_null("SkyDome")
	if dome == null or dome.material_override == null:
		_fail("T6", "SkyDome or its material missing")
	else:
		var dm: ShaderMaterial = dome.material_override
		var shader_src := ""
		if dm.shader != null and dm.shader.resource_path != "":
			var f := FileAccess.open(dm.shader.resource_path, FileAccess.READ)
			if f != null:
				shader_src = f.get_as_text()
		var dome_r := float((dome.mesh as SphereMesh).radius) if dome.mesh is SphereMesh else 0.0
		if dome_r < 30000.0:
			_fail("T6", "dome radius %f < 30000 (occludes cruise terrain band)" % dome_r)
		elif int(dome.sorting_offset) >= 0:
			_fail("T6", "dome sorting_offset=%d expected <0 (draw-first in 4.8: lower offset = earlier)" % int(dome.sorting_offset))
		elif not shader_src.contains("depth_draw_never"):
			_fail("T6", "dome shader lacks depth_draw_never (depth write off)")
		else:
			var ov: CanvasLayer = main.get_node_or_null("TacticalOverlayLayer")
			if ov == null:
				_fail("T6", "TacticalOverlayLayer missing")
			else:
				var ex: Dictionary = ov.get("_extras")
				var cam_b: Dictionary = ex.get("cam", {}) if not ex.is_empty() else {}
				if ex.is_empty() or not cam_b.has("forward") or not cam_b.has("fov"):
					_fail("T6", "overlay received no camera basis: %s" % str(ex.keys()))
				else:
					_pass("T6 (dome draw-first offset=%d + depth_draw_never; overlay cam basis fov=%.1f)" % [int(dome.sorting_offset), float(cam_b.get("fov", 0.0))])
	# T8 — W1：合成回绕穿越（±24000）+ faf_respawn 落于重定位机场
	const WW := preload("res://scripts/world/world_wrap.gd")
	var wwx = main._glue.ww if main._glue != null else null
	if wwx == null:
		_fail("T8", "glue WorldWrap missing")
	else:
		var gst: Dictionary = main._glue.combat_st
		gst["player"]["x"] = WW.HALF + 500.0
		var evs: Array = wwx.wrap_world(gst)
		if evs.is_empty() or str(evs[0].get("kind", "")) != "world_shifted":
			_fail("T8", "wrap_world emitted no world_shifted at crossing")
		elif absf(float(gst["player"]["x"]) - (WW.HALF + 500.0 - WW.T_L)) > 1e-6:
			_fail("T8", "player not wrapped: %f" % float(gst["player"]["x"]))
		else:
			var revs: Array = wwx.faf_respawn(gst)
			if revs.is_empty() or str(revs[0].get("kind", "")) != "respawned":
				_fail("T8", "faf_respawn emitted nothing")
			elif absf(float(gst["player"]["x"]) - float(gst["airport"]["x"])) > 1e-6 \
					or absf(float(gst["player"]["z"]) - (float(gst["airport"]["z"]) + WW.RESPAWN_Z_OFF)) > 1e-6:
				_fail("T8", "respawn not at relocated airport: %f,%f" % [gst["player"]["x"], gst["player"]["z"]])
			else:
				_pass("T8 (wrap crossing ±24000 shifts world; faf_respawn at relocated airport)")
	# T9 — W5：FAF 入口（glue.start_faf + update_faf_world + 机场视觉）
	const AFM := preload("res://scripts/model/airfield_model.gd")
	const FM := preload("res://scripts/game/faf_mode.gd")
	var g9 = IG.new()
	var st9: Dictionary = {}
	g9.start_recon(st9)
	var mf9: Dictionary = {}
	var fevs9: Array = g9.start_faf(st9, mf9)
	if mf9.get("faf", null) == null:
		_fail("T9", "start_faf did not create faf state")
	else:
		var pl9: Dictionary = mf9["player"]
		if absf(float(pl9["pos"].z) - (TerrainClsT.AF_Z + 650.0)) > 1.0:
			_fail("T9", "faf player not at airport anchor")
		else:
			var fe9: Dictionary = FM.update_faf_world(mf9, 0.05, {})
			var af9: Node3D = AFM.build_airfield()
			AFM.sync_root_to_airport(af9, st9["airport"])
			if fe9.get("flight", null) == null or af9.get_child_count() == 0:
				_fail("T9", "update_faf_world flight missing or airfield empty")
			else:
				_pass("T9 (faf entry state + update_faf_world tick + airfield node)")
			af9.free()

	# T10 — W7：女妖 spawn + 部位命中路径
	var g10 = IG.new()
	var st10: Dictionary = {}
	g10.start_recon(st10)
	g10.mf = {"banshee": true}
	var bev10: Array = g10.tick_banshee(st10, 0.05)
	if g10.banshee.current.is_empty():
		_fail("T10", "banshee did not spawn")
	else:
		var ban10: Dictionary = g10.banshee.current
		var parts10: Array = ban10.get("parts", [])
		if parts10.is_empty():
			_fail("T10", "banshee has no parts")
		else:
			var p10: Dictionary = parts10[0]
			const BSC := preload("res://scripts/game/banshee.gd")
			st10["p_bullets"] = [{"alive": true, "pos": Vector3(
				float(ban10["x"]) + float(p10.get("ox", 0.0)) * BSC.PART_SCALE,
				float(ban10["y"]) + float(p10.get("oy", 0.0)) * BSC.PART_SCALE,
				float(ban10["z"]) + float(p10.get("oz", 0.0)) * BSC.PART_SCALE)}]
			var bev10b: Array = g10.tick_banshee(st10, 0.05)
			var hits := 0
			for e10 in bev10b:
				var e10d: Dictionary = e10
				if str(e10d.get("kind", "")) == "part_hit":
					hits += 1
			if hits == 0:
				_fail("T10", "bullet at part offset produced no part_hit")
			else:
				_pass("T10 (banshee spawn + part damage via bullet)")
	# T11 — W8：音频触发边沿（冷却置位）
	main._audio_cds = {"msl_pulse": 0.0, "banshee_rumble": 0.0, "laser_hum": 0.0}
	var pl11: Dictionary = main._combat.st["player"]
	main._combat.st["enemies"].append({"type": "missile", "alive": true,
		"x": float(pl11.get("x", 0.0)) + 100.0, "y": float(pl11.get("y", 0.0)),
		"z": float(pl11.get("z", 0.0))})
	if main._em != null:
		main._em.st["enemies"].append({"beam": true, "laserT": 1.0, "alive": true})
	main._audio_triggers(0.01)
	if float(main._audio_cds["msl_pulse"]) <= 0.0 or float(main._audio_cds["laser_hum"]) <= 0.0:
		_fail("T11", "msl_pulse/laser_hum cooldown not armed")
	else:
		_pass("T11 (msl_pulse + laser_hum edges armed; rumble needs banshee)")
	# T12 — W9：女妖真实模型节点（inner 子树，非占位盒）
	main._mf_state["banshee"] = true
	for i in 8:
		await process_frame
	if main._ban_visual == null:
		_fail("T12", "banshee visual node missing")
	else:
		if main._ban_visual.get_child_count() == 0:
			_fail("T12", "banshee visual empty")
		else:
			var inner12n: Node = main._ban_visual.get_child(0)
			if inner12n.name != "inner" or inner12n.get_child_count() < 3:
				_fail("T12", "banshee visual is placeholder, not BansheeModel: %s" % inner12n.name)
			else:
				_pass("T12 (BansheeModel object with inner subtree)")
	# T13 — W9：尾焰节点挂接（玩家 flame_grp_* + B4）
	if main._flame_p.is_empty():
		_fail("T13", "player flame ref empty")
	elif main._player.get_node_or_null("flame_grp_0") == null:
		_fail("T13", "flame_grp_0 not attached to player")
	else:
		main._spawn_support("b4")
		for i in 4:
			await process_frame
		if main._b4_node == null or main._flame_b4.is_empty():
			_fail("T13", "b4 node or flame missing")
		else:
			_pass("T13 (player + b4 flames attached)")
	# T14 — W9：AWACS/B4 节点 + 雷达 spin 节点
	main._spawn_support("awacs")
	for i in 4:
		await process_frame
	if main._awacs_node == null or main._awacs_node.find_child(
			preload("res://scripts/model/awacs_model.gd").RADAR_SPIN_NAME, true, false) == null:
		_fail("T14", "awacs node or radarSpin missing")
	elif main._b4_node == null:
		_fail("T14", "b4 node missing")
	else:
		_pass("T14 (awacs + radarSpin + b4 nodes live)")
	# T15 — W13：暂停覆盖层显隐（toggle_pause → screen 事件 → 覆盖层）
	const MFLOW := preload("res://scripts/game/mission_flow.gd")
	MFLOW.toggle_pause(main._mf_state)
	main._consume_mf_events()
	for i in 3:
		await process_frame
	if main._pause_layer == null or not main._pause_layer.visible:
		_fail("T15", "pause overlay not visible after toggle_pause")
	else:
		main._resume_from_pause()
		for i in 3:
			await process_frame
		if main._pause_layer.visible:
			_fail("T15", "pause overlay still visible after resume")
		else:
			_pass("T15 (pause overlay shows/hides on mf pause events)")
	# T16 — W14：触摸指针 → 开火集合 + 摇杆向量
	var ev_t := InputEventScreenTouch.new()
	ev_t.index = 1
	ev_t.pressed = true
	ev_t.position = Vector2(900.0, 600.0)
	Input.parse_input_event(ev_t)
	for i in 2:
		await process_frame
	if main._touch == null or main._touch.fire_count() != 1:
		_fail("T16", "touch fire set not armed by screen touch")
	else:
		var ev_d := InputEventScreenDrag.new()
		ev_d.index = 1
		ev_d.position = Vector2(900.0, 660.0)
		Input.parse_input_event(ev_d)
		for i in 2:
			await process_frame
		var ev_t2 := InputEventScreenTouch.new()
		ev_t2.index = 1
		ev_t2.pressed = false
		ev_t2.position = Vector2(900.0, 660.0)
		Input.parse_input_event(ev_t2)
		for i in 2:
			await process_frame
		if main._touch.fire_count() != 0:
			_fail("T16", "touch fire set not cleared")
		elif main._touch.stick_vector(Vector2(3.0, 0.0)).length() != 0.0 \
				or absf(main._touch.stick_vector(Vector2(20.0, 0.0)).x - 1.0) > 1e-3:
			_fail("T16", "dead-zone law wrong")
		else:
			_pass("T16 (touch fire set + dead-zone stick law)")
	# T17 — W10：拍照模式切换相机（环绕半径 ~90 / fov 50）
	if main._photo == null:
		_fail("T17", "photo module missing")
	else:
		main._photo_events(main._photo.toggle_photo(main._combat.st, main._photo_cam()))
		for i in 4:
			await process_frame
		var plc: Dictionary = main._combat.st["player"]
		var dcam := Vector3(float(plc.get("x", 0.0)), float(plc.get("y", 0.0)),
			float(plc.get("z", 0.0))).distance_to(main._camera.global_position)
		if not bool(main._photo.photo_on) or absf(dcam - PhotoObsR) > 30.0:
			_fail("T17", "photo mode camera not orbiting: d=%f" % dcam)
		else:
			main._photo_events(main._photo.toggle_photo(main._combat.st, main._photo_cam()))
			for i in 2:
				await process_frame
			_pass("T17 (photo orbit camera engages and releases)")
	# T18 — W11：教程 arm → 靶机 spawn（hp4 peaceful）→ 超时 exit
	if main._tut == null:
		_fail("T18", "tutorial module missing")
	else:
		var tev18: Array = main._tut.tutorial_arm(main._combat.st, "faf")
		var spawned := false
		for e18 in tev18:
			var e18d: Dictionary = e18
			if str(e18d.get("kind", "")) == "tutorial_target_spawn":
				spawned = true
		var tt18: Dictionary = main._combat.st.get("tut_target", {})
		if not spawned or tt18.is_empty():
			_fail("T18", "tutorial arm produced no target")
		elif float(tt18.get("hp", 0.0)) != 4.0 or not bool(tt18.get("peaceful", false)):
			_fail("T18", "tutorial target not hp4/peaceful")
		else:
			tt18["t"] = 26.0
			var tev18b: Array = main._tut.tutorial_tick(main._combat.st, 0.05)
			var exited := false
			for e18 in tev18b:
				var e18d: Dictionary = e18
				if str(e18d.get("kind", "")) == "tutorial_target_exit":
					exited = true
			if not exited or not main._combat.st.get("tut_target", {}).is_empty():
				_fail("T18", "tutorial target did not exit at timeout")
			else:
				_pass("T18 (tutorial target spawn hp4 peaceful + timeout exit)")
	# T19 — G1：世界文字生产/overlay 呈现/回绕平移/过期
	var pl19: Dictionary = main._combat.st["player"]
	var fx := float(pl19.get("x", 0.0))
	var fy := float(pl19.get("y", 0.0))
	var fz := float(pl19.get("z", 0.0)) - 800.0
	main._combat.st["enemies"].append({"id": 77, "alive": true, "dying": 0.01,
		"x": fx, "y": fy, "z": fz, "score": 150})
	main._glue._produce_kill_marks(main._combat.st)
	var rec19: Dictionary = {}
	for t19 in main._combat.st["texts"]:
		var t19d: Dictionary = t19
		if str(t19d.get("str", "")) == "+150":
			rec19 = t19d
	if rec19.is_empty():
		_fail("T19", "kill edge produced no world text record")
	else:
		for i in 3:
			await process_frame
		var ov19: CanvasLayer = main.get_node_or_null("TacticalOverlayLayer")
		var ex19: Dictionary = ov19.get("_extras") if ov19 != null else {}
		var seen := false
		for w19 in (ex19.get("world_texts", []) as Array):
			var w19d: Dictionary = w19
			if str(w19d.get("str", "")) == "+150":
				seen = true
		if not seen:
			_fail("T19", "overlay world_texts did not receive the record")
		else:
			# 回绕平移：玩家越过 ±24000 → 世界记录随移 -48000
			print("[t19dbg] fx=", fx, " recx0=", rec19.get("x"), " plx=", pl19.get("x"))
			pl19["x"] = 24500.0
			main._glue.tick(0.016, {}, {}, main._fc_st)
			if absf(float(rec19.get("x", 0.0)) - (fx - 48000.0)) > 1.0:
				_fail("T19", "world text not shifted on world_shifted: %f" % float(rec19.get("x", 0.0)))
			else:
				rec19["life"] = 0.05
				for i in 60:
					await process_frame
				var gone := true
				for t19 in main._combat.st["texts"]:
					var t19d: Dictionary = t19
					if str(t19d.get("str", "")) == "+150":
						gone = false
				if not gone:
					_fail("T19", "record did not expire per life law")
				else:
					_pass("T19 (world text produce → overlay → wrap shift → expiry)")
	# T20 — G4：mouse_aim 律（F 切换 / 杆量手算 / frozen 集 / 解锁重置）
	const MAL := preload("res://scripts/game/mouse_aim_law.gd")
	main._mf_state["mouse_aim"] = {"on": true}
	main._mouse_aim_toggle()
	if bool(main._mf_state.get("mouse_aim", {}).get("on", true)):
		_fail("T20", "F toggle did not flip mouse_aim off")
	else:
		main._mouse_aim_toggle()
		if not bool(main._mf_state["mouse_aim"]["on"]):
			_fail("T20", "F toggle did not flip mouse_aim on")
		else:
			main._mf_state["mode"] = "faf"
			main._mf_state["state"] = "playing"
			main._mf_state["mstick"] = {"rx": 0.0, "ry": 0.0, "x": 0.0, "y": 0.0, "hold": 0.0}
			var ev20: Dictionary = MAL.apply_mouse_aim(main._mf_state,
				Vector2(100.0, 50.0), true, "faf", "playing")
			var ms20: Dictionary = main._mf_state["mstick"]
			# sens 缩放随活 game_opts（标题配置持久化）：期望值按 sens 折算
			var go20: Dictionary = main._mf_state.get("game_opts", {})
			var sens20 := float(go20.get("sens", 1.0))
			var ydir20 := -1.0 if bool(go20.get("invert_y", false)) else 1.0
			if absf(float(ms20.get("rx", 0.0)) - 0.21 * sens20) > 1e-3 \
					or absf(float(ms20.get("ry", 0.0)) - (-0.105 * sens20 * ydir20)) > 1e-3 \
					or absf(float(ms20.get("hold", 0.0)) - 0.15) > 1e-6:
				_fail("T20", "stick law mismatch: %s" % str(ms20))
			else:
				main._mf_state["photo_cam"] = {"on": true}
				var ev20f: Dictionary = MAL.apply_mouse_aim(main._mf_state,
					Vector2(100.0, 50.0), true, "faf", "playing")
				if not bool(ev20f.get("frozen", false)):
					_fail("T20", "photo cam did not freeze mouse flight")
				else:
					main._mf_state["photo_cam"] = {"on": false}
					var ev20u: Dictionary = MAL.apply_mouse_aim(main._mf_state,
						Vector2(100.0, 50.0), false, "faf", "playing")
					if str(ev20u.get("gated", "")) != "unlocked":
						_fail("T20", "unlocked gate missing")
					else:
						var ev20r: Dictionary = MAL.pointerlock_law(main._mf_state,
							false, false, false, "faf", "playing")
						if not bool(ev20r.get("reset", false)) \
								or absf(float(main._mf_state["mstick"].get("rx", 0.0))) > 1e-9 \
								or absf(float(main._mf_state["mstick"].get("ry", 0.0))) > 1e-9:
							_fail("T20", "unlock did not reset stick")
						else:
							_pass("T20 (F toggle + stick law + frozen + unlock reset)")
	main._mf_state["mode"] = "recon"
	# T21 — W16b：设施合并视觉（merged mesh/销毁隐藏/距离剔除）
	if main._fac_root == null:
		_fail("T21", "facility visuals root missing")
	else:
		var facs21: Array = main._combat.st.get("facilities", [])
		if main._fac_root.get_child_count() != facs21.size():
			_fail("T21", "child count %d != facilities %d" % [
				main._fac_root.get_child_count(), facs21.size()])
		elif not (main._fac_root.get_child(0).mesh is ArrayMesh):
			_fail("T21", "facility mesh not merged bucket mesh: %s" %
				main._fac_root.get_child(0).mesh.get_class())
		else:
			facs21[0]["alive"] = false
			for i in 3:
				await process_frame
			if bool(main._fac_root.get_child(0).visible):
				_fail("T21", "destroyed facility still visible")
			else:
				var sx21 := float(facs21[1].get("x", 0.0))
				var sz21 := float(facs21[1].get("z", 0.0))
				var pl21: Dictionary = main._combat.st["player"]
				# 近距：应可见（若原本就超距，先拉近验证可见分支）
				facs21[1]["x"] = float(pl21.get("x", 0.0)) + 5000.0
				facs21[1]["z"] = float(pl21.get("z", 0.0))
				for i in 3:
					await process_frame
				if not bool(main._fac_root.get_child(1).visible):
					_fail("T21", "in-range facility not visible")
				else:
					facs21[1]["x"] = float(pl21.get("x", 0.0)) + 30000.0
					for i in 3:
						await process_frame
					if bool(main._fac_root.get_child(1).visible):
						_fail("T21", "over-distance facility not culled")
					else:
						facs21[1]["x"] = sx21
						facs21[1]["z"] = sz21
						facs21[0]["alive"] = true
						for i in 3:
							await process_frame
						_pass("T21 (merged facility visuals + destroy hide + 20km cull)")
	# ---- TL：低配模式（YUKIKAZE_LOWSPEC）双实例验证 ----
	# 基线实例（LOWSPEC 缺省）：配置全默认 → viewport 不触碰 / grid 129 / floor 0 /
	# cull 20000 / bias 0（行为与现状逐位一致）
	OS.set_environment("YUKIKAZE_LOWSPEC", "")
	OS.set_environment("YUKIKAZE_LOWSPEC_SCALE", "")
	var main_lb: Node = MainScene.instantiate()
	root.add_child(main_lb)
	await process_frame
	await process_frame
	if int(root.content_scale_mode) != 0 or int(main_lb._grid_n) != 129 \
			or bool(main_lb._lowspec_active) \
			or int(main_lb._lowspec_perf_floor) != 0 \
			or absf(float(main_lb._lowspec_cull) - 20000.0) > 1e-9 \
			or int(main_lb._lowspec_lod_bias) != 0:
		_fail("TL-baseline", "not neutral: mode=%d grid=%d active=%s floor=%d cull=%f bias=%d" % [
			int(root.content_scale_mode), int(main_lb._grid_n), str(main_lb._lowspec_active),
			int(main_lb._lowspec_perf_floor), float(main_lb._lowspec_cull),
			int(main_lb._lowspec_lod_bias)])
	else:
		_pass("TL-baseline (LOWSPEC absent → mode 0 / grid 129 / floor 0 / cull 20000 / bias 0)")
	root.remove_child(main_lb)
	main_lb.free()
	# 低配实例（LOWSPEC=1）：viewport 0.6 / grid 65 / floor 1 / cull 15km / bias 1
	OS.set_environment("YUKIKAZE_LOWSPEC", "1")
	var main_ls: Node = MainScene.instantiate()
	root.add_child(main_ls)
	await process_frame
	await process_frame
	var ws_ls := DisplayServer.window_get_size()
	var expect_css := Vector2i(int(float(ws_ls.x) * 0.6), int(float(ws_ls.y) * 0.6))
	if int(root.content_scale_mode) != 2 or absf(float(root.content_scale_factor) - 0.6) > 1e-6 \
			or root.content_scale_size != expect_css \
			or int(main_ls._grid_n) != 65 or not bool(main_ls._lowspec_active) \
			or int(main_ls._lowspec_perf_floor) != 1 \
			or absf(float(main_ls._lowspec_cull) - 15000.0) > 1e-9 \
			or int(main_ls._lowspec_lod_bias) != 1:
		_fail("TL-low", "low-spec values wrong: mode=%d factor=%f css=%s expect=%s grid=%d floor=%d cull=%f bias=%d" % [
			int(root.content_scale_mode), float(root.content_scale_factor),
			str(root.content_scale_size), str(expect_css), int(main_ls._grid_n),
			int(main_ls._lowspec_perf_floor), float(main_ls._lowspec_cull),
			int(main_ls._lowspec_lod_bias)])
	else:
		_pass("TL-low (viewport 0.6 / grid 65 / floor 1 / cull 15000 / bias 1)")
	# 后处理通功能验证：synth 敌机——3km 内 LOD 0→1 粗化（t2 封顶律）+ 16km cull override
	# （manager 20km 外界会保持可见 → 低配 15km 隐藏）
	main_ls._on_mode_start("recon", false)
	for i in 3:
		await process_frame
	var em_ls: Node = main_ls._em
	if em_ls == null or not em_ls.st.has("player"):
		_fail("TL-low-em", "em/player missing after mode start")
	else:
		var pl_ls: Dictionary = em_ls.st["player"]
		var pp_ls := Vector3(float(pl_ls.get("x", 0.0)), float(pl_ls.get("y", 0.0)), float(pl_ls.get("z", 0.0)))
		var sn1 := Node3D.new()
		var sb1 := MeshInstance3D.new()
		sb1.name = "model_body"
		sn1.add_child(sb1)
		em_ls.st["enemies"].append({"_vid": 999991, "x": pp_ls.x + 3000.0, "y": pp_ls.y,
			"z": pp_ls.z, "alive": true, "type": "delta", "ai": "none", "spd": 250.0})
		em_ls._active.append({"node": sn1, "owner": 999991, "kind": "enemies",
			"vtype": "delta", "_lod": 0, "_lod_applied": -1})
		var sn2 := Node3D.new()
		sn2.visible = true
		em_ls.st["enemies"].append({"_vid": 999992, "x": pp_ls.x, "y": pp_ls.y,
			"z": pp_ls.z + 16000.0, "alive": true, "type": "delta", "ai": "none", "spd": 250.0})
		em_ls._active.append({"node": sn2, "owner": 999992, "kind": "enemies",
			"vtype": "delta", "_lod": 2, "_lod_applied": 2})
		main_ls._lowspec_apply_em()
		var a1: Dictionary = {}
		var a2: Dictionary = {}
		for av in em_ls._active:
			var avd: Dictionary = av
			if int(avd.get("owner", 0)) == 999991:
				a1 = avd
			elif int(avd.get("owner", 0)) == 999992:
				a2 = avd
		var lod_ok := int(a1.get("_lod_applied", -1)) == 1
		var mesh_ok := sb1.mesh == (EnemyModelTL.lod_part("delta", 1).mesh as Mesh)
		var cull_ok := not sn2.visible and int(a2.get("_lod_applied", -1)) == 2
		# 清理 synth（st 实体 + _active 条目 + 节点）
		for vid_rm in [999991, 999992]:
			var rl: Array = em_ls.st["enemies"]
			for i in range(rl.size() - 1, -1, -1):
				if int((rl[i] as Dictionary).get("_vid", 0)) == vid_rm:
					rl.remove_at(i)
			for i in range(em_ls._active.size() - 1, -1, -1):
				if int((em_ls._active[i] as Dictionary).get("owner", 0)) == vid_rm:
					em_ls._active.remove_at(i)
		sn1.free()
		sn2.free()
		if lod_ok and mesh_ok and cull_ok:
			_pass("TL-low-em (LOD 0→1 biased + mesh applied + 16km cull override)")
		else:
			_fail("TL-low-em", "lod=%s mesh=%s cull=%s" % [str(lod_ok), str(mesh_ok), str(cull_ok)])
	OS.set_environment("YUKIKAZE_LOWSPEC", "")
	root.remove_child(main_ls)
	main_ls.free()
	# T25 — Windows QoL：分辨率选择器（存在/应用/持久化/全屏交互）
	const TUICLS := preload("res://scripts/game/title_ui.gd")
	var t25: Node = main.get_node_or_null("TitleLayer/TitleUI")
	var res_btn25: OptionButton = null
	if t25 != null:
		var stack25: Array = [t25]
		while not stack25.is_empty() and res_btn25 == null:
			var cur25: Node = stack25.pop_back()
			if cur25 is OptionButton and (cur25 as OptionButton).get_item_count() == 5:
				res_btn25 = cur25
			for c25 in cur25.get_children():
				stack25.append(c25)
	if t25 == null or res_btn25 == null:
		_fail("T25", "resolution selector OptionButton (5 items) missing on title")
	else:
		main._apply_title_resolution(3)     # 1920×1080 窗口态立即应用
		for i in 2:
			await process_frame
		if DisplayServer.window_get_size() != Vector2i(1920, 1080):
			_fail("T25", "window size not applied: %s" % str(DisplayServer.window_get_size()))
		else:
			# 持久化回环：存 res=2 → 启动应用函数还原 1600×900
			var od25: Dictionary = TUICLS.opts_load()
			od25["res"] = 2
			TUICLS.opts_save(od25)
			main._boot_apply_resolution()
			for i in 2:
				await process_frame
			if DisplayServer.window_get_size() != TUICLS.RES_SIZES[2]:
				_fail("T25", "boot-apply did not restore stored resolution")
			else:
				# 全屏交互：全屏中应用挂起；退出全屏还原新尺寸
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
				main._apply_title_resolution(1)      # 1280×720 挂起
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				for i in 2:
					await process_frame
				if DisplayServer.window_get_size() != TUICLS.RES_SIZES[1]:
					_fail("T25", "fullscreen-pending resolution not applied on exit: %s" %
						str(DisplayServer.window_get_size()))
				else:
					var od25b: Dictionary = TUICLS.opts_load()
					if int(od25b.get("res", -1)) != 2:
						_fail("T25", "persistence key res lost")
					else:
						od25b["res"] = 0
						TUICLS.opts_save(od25b)
						main._apply_title_resolution(0)
						for i in 2:
							await process_frame
						_pass("T25 (selector exists + apply + persist round-trip + fullscreen interaction)")
	# T26 — Windows UX：焦点丢失释放指针锁 + 点击重锁 + resize 参数解析
	# headless -s 下 Input.mouse_mode 读写为空操作——断言改在律层 + 可计数钩子：
	# (a) 失锁（焦点丢失等价 locked=false）→ pointerlock_law 重置杆量（防粘杆）；
	# (b) faf ∧ playing ∧ mouseAim.on ∧ click → request_lock（主场景 _relock_count 计数）；
	# (c) resize 参数解析。
	const MAL26 := preload("res://scripts/game/mouse_aim_law.gd")
	var st26: Dictionary = main._mf_state
	st26["mode"] = "faf"
	st26["state"] = "playing"
	st26["mouse_aim"] = {"on": true}
	var ple26a: Dictionary = MAL26.pointerlock_law(st26, false, false, false, "faf", "playing")
	var ple26b: Dictionary = MAL26.pointerlock_law(st26, false, false, true, "faf", "playing")
	var faf26 := bool(main._glue.faf_active)
	var rc0: int = main._relock_count
	main._glue.faf_active = true
	main._mouse_click = true
	main._mouse_aim_tick(0.016)
	var relock26: bool = main._relock_count > rc0
	main._glue.faf_active = faf26
	main._parse_shot_args(PackedStringArray(["YUKIKAZE_RESIZE=1600x900"]), "")
	if not bool(ple26a.get("reset", false)):
		_fail("T26", "unlock did not reset stick")
	elif not bool(ple26b.get("request_lock", false)):
		_fail("T26", "click-relock law did not request lock")
	elif not relock26:
		_fail("T26", "main tick did not act on relock request")
	elif main._resize_arg != "1600x900":
		_fail("T26", "resize arg not parsed: %s" % main._resize_arg)
	else:
		_pass("T26 (unlock stick reset + click relock law/tick + resize arg)")
	# T27 — GAP1 活形状：tick_banshee 必须读活 combat 键 p_bullets（live 循环无别名）
	var g27 = IG.new()
	var st27: Dictionary = {"player": {"x": 0.0, "y": 1000.0, "z": 0.0},
		"p_bullets": [], "enemies": [], "missiles": [], "bullets": null}
	g27.start_recon(st27)
	g27.mf = {"banshee": true, "mode": "banshee"}
	g27.tick_banshee(st27, 0.05)
	if g27.banshee.current.is_empty():
		_fail("T27", "banshee did not spawn")
	else:
		var ban27: Dictionary = g27.banshee.current
		var hp27 := float(ban27.get("hp", 0.0))
		var parts27: Array = ban27.get("parts", [])
		var p27: Dictionary = parts27[0]
		# 仅活键 p_bullets（无 "bullets" 别名）——修复前 tick_banshee 读 "bullets"
		st27["p_bullets"] = [{"alive": true, "pos": Vector3(
			float(ban27["x"]) + float(p27.get("ox", 0.0)) * BSC27.PART_SCALE,
			float(ban27["y"]) + float(p27.get("oy", 0.0)) * BSC27.PART_SCALE,
			float(ban27["z"]) + float(p27.get("oz", 0.0)) * BSC27.PART_SCALE)}]
		g27.tick_banshee(st27, 0.05)
		if float(ban27.get("hp", 0.0)) >= hp27:
			_fail("T27", "live-shape p_bullets did not damage banshee parts")
		else:
			_pass("T27 (live p_bullets key damages banshee parts)")
	# T28 — GAP2 活形状：glue 构建的 faf_state 必须携带 terrain_h，
	# 否则 update_faf_flight 在 typed-Callable 赋值处中断（飞行律半死）。
	var g28 = IG.new()
	var st28: Dictionary = {}
	g28.start_recon(st28)
	var mf28: Dictionary = {}
	g28.start_faf(st28, mf28)
	if mf28.get("faf", null) == null:
		_fail("T28", "start_faf produced no faf state")
	else:
		var fs28: Dictionary = g28.faf_state   # 活外层状态（update_faf_flight 的入参）
		const FM28 := preload("res://scripts/game/faf_mode.gd")
		var pl28: Dictionary = fs28["player"]
		var sp0 := float(pl28.get("speed", 0.0))
		for i in 240:
			FM28.update_faf_flight(fs28, 0.016, {"ab": true})
		if float(pl28.get("speed", 0.0)) <= sp0 or not is_finite(float(pl28.get("speed", 0.0))):
			_fail("T28", "faf flight law did not progress (terrain_h missing?): sp=%f" %
				float(pl28.get("speed", 0.0)))
		else:
			_pass("T28 (live faf_state terrain_h drives flight law to speed=%f)" %
				float(pl28.get("speed", 0.0)))
	# T29 — HUD score 读活 score 家（mf_state），combat st 无写者
	main._mf_state["score"] = 300
	var hd29: Dictionary = main._hud_snapshot()
	if float(hd29.get("data", -1.0)) != 300.0:
		_fail("T29", "hud score not from mf_state: %s" % str(hd29.get("data", null)))
	else:
		main._mf_state["score"] = 0
		_pass("T29 (hud score reads live mf_state score)")
	# T30 — faf 单驱动：glue.tick 不得再二次驱动 update_faf_world
	var main30: Node = MainScene.instantiate()
	root.add_child(main30)
	for i in 3:
		await process_frame
	main30._on_mode_start("faf", false)
	for i in 5:
		await process_frame
	if main30._glue == null or main30._mf_state.get("faf", null) == null:
		_fail("T30", "second main faf start failed")
	else:
		var t0 := float((main30._mf_state["faf"] as Dictionary).get("t", 0.0))
		main30._glue.tick(0.016, {}, {}, main30._fc_st)
		var t1 := float((main30._mf_state["faf"] as Dictionary).get("t", 0.0))
		if absf(t1 - t0) > 1e-9:
			_fail("T30", "glue.tick double-drives update_faf_world: dt=%f" % (t1 - t0))
		else:
			main30.free()
			_pass("T30 (single faf drive: glue.tick leaves faf t untouched)")
	# T31 — weapons 女妖分支活镜像：st["banshee"]/st["banshee_hit"] 由 glue 镜像；
	# weapons.update_bullets 消费活 p_bullets → 女妖 hp/部位 hp 下降。
	var g31 = IG.new()
	var st31: Dictionary = {"player": {"x": 0.0, "y": 1000.0, "z": 0.0},
		"p_bullets": [], "enemies": [], "missiles": [], "e_bullets": [],
		"friendlies": [], "facilities": [], "fake_echoes": [], "flares": [],
		"flares_alt": []}
	g31.start_recon(st31)
	g31.mf = {"banshee": true, "mode": "banshee"}
	g31.tick_banshee(st31, 0.05)
	if (st31.get("banshee", null) == null) or not (st31.get("banshee_hit", null) is Callable):
		_fail("T31", "glue did not mirror st[banshee]/st[banshee_hit]")
	else:
		var ban31: Dictionary = st31["banshee"]
		var hp31 := float(ban31.get("hp", 0.0))
		var p31: Dictionary = (ban31.get("parts", []) as Array)[0]
		st31["p_bullets"] = [{"alive": true, "x": float(ban31["x"]) + float(p31.get("ox", 0.0)) * 1.5,
			"y": float(ban31["y"]) + float(p31.get("oy", 0.0)) * 1.5,
			"z": float(ban31["z"]) + float(p31.get("oz", 0.0)) * 1.5,
			"px": 0.0, "py": 0.0, "pz": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
			"r": 14.0, "life": 1.0, "t": 0.0, "dmg": 1.0, "_vid": 901}]
		const W31 := preload("res://scripts/combat/weapons.gd")
		W31.update_bullets(st31, 0.016)
		if float(ban31.get("hp", 0.0)) >= hp31:
			_fail("T31", "weapons banshee branch did not damage: %f" % float(ban31.get("hp", 0.0)))
		else:
			_pass("T31 (weapons banshee branch live via glue mirror)")
	# T32 — scan confirm 给 mf score 加分（活路径 _on_scan_confirm）+ HUD 同步
	main._confirm_done = false
	var shot_save32: String = main._shot_path
	main._shot_path = ""   # 避免 T3 残留的 shot path 触发 _capture_shot 分支
	var sc0 := int(main._mf_state.get("score", 0))
	main._on_scan_confirm({"confirm": true,
		"intel": {"label": "T32", "score_add": 300, "radio": {}}})
	var sc1 := int(main._mf_state.get("score", 0))
	var hd32: Dictionary = main._hud_snapshot()
	main._shot_path = shot_save32
	if sc1 != sc0 + 300 or float(hd32.get("data", -1.0)) != float(sc1):
		_fail("T32", "confirm score/hud mismatch: %d->%d hud=%s" % [sc0, sc1,
			str(hd32.get("data", null))])
	else:
		_pass("T32 (confirm adds mf score and HUD reflects it)")
	# harness false-green guard
	if results.size() != 32:
		failures += 1
		print("FAIL harness: only %d tests recorded: %s" % [results.size(), str(results)])
	if failures == 0:
		print("ALL PASS (32 tests)")
		quit(0)
	else:
		print("FAILURES: ", failures)
		quit(1)