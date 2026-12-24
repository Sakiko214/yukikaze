extends SceneTree
## P1a input-layer test suite. Run headless:
##   godot_console.exe --headless --path <godot dir> -s tests/input_test.gd
## Synthetic InputEventKey injection goes through Input.parse_input_event
## (real engine path); TouchStick/MouseLook pure functions tested directly.
## Exit 0 iff all tests pass.

const InputBusScript := preload("res://scripts/input/input_bus.gd")
const MouseLookScript := preload("res://scripts/input/mouse_look.gd")
const TouchStickScript := preload("res://scripts/input/touch_stick.gd")

var failures := 0
var results: Array = []

func _fail(test: String, msg: String) -> void:
	failures += 1
	results.append(test + ":FAIL")
	print("FAIL ", test, ": ", msg)

func _pass(test: String) -> void:
	results.append(test + ":PASS")
	print("PASS ", test)

func _key(code: int, echo: bool = false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.device = -1
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = true
	ev.echo = echo
	return ev

func _inject(bus: Node, ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func t1_echo_filter(bus: Node) -> void:
	bus.set_mode(bus.Mode.RECON)
	bus.clear_all_state()
	_inject(bus, _key(KEY_H))
	for i in 3:
		_inject(bus, _key(KEY_H, true))
	# Engine-behaviour finding (reported, not asserted): does the engine's
	# is_action_just_pressed re-fire on echo events in 4.8?
	var engine_just := Input.is_action_just_pressed("hud_toggle")
	var engine_pressed := Input.is_action_pressed("hud_toggle")
	print("  [finding] engine is_action_just_pressed after echoes=", engine_just,
		" is_action_pressed=", engine_pressed)
	if bus.press_count("hud_toggle") != 1:
		_fail("T1", "press_count=%d expected 1 (echo must not count)" % bus.press_count("hud_toggle"))
	elif bus.just("hud_toggle") and not bus.just("hud_toggle"):
		_pass("T1 (echo filter: 1 press + 3 echoes -> just 1x, consume-on-read)")
	else:
		_fail("T1", "just() consume-on-read contract broken")

func t2_mode_gating(bus: Node) -> void:
	# Corrected contract per upstream branch-by-branch key inventory:
	# wing 4/5/6/9 + Tab + Backquote + KeyT in BOTH modes; yuki X, b4 B,
	# assist N are RECON-only (FAF: unused held-state); pod_*/flares_alt
	# RECON-only; free_look/mouse_aim FAF-only.
	var checks := [
		["pod_toggle", bus.Mode.RECON, true],
		["pod_toggle", bus.Mode.FAF, false],
		["flares_alt", bus.Mode.RECON, true],
		["flares_alt", bus.Mode.FAF, false],
		["free_look", bus.Mode.RECON, false],
		["free_look", bus.Mode.FAF, true],
		["wing_cmd_follow", bus.Mode.RECON, true],
		["wing_cmd_follow", bus.Mode.FAF, true],
		["lock_cycle", bus.Mode.RECON, true],
		["lock_cycle", bus.Mode.FAF, true],
		["yuki_toggle", bus.Mode.RECON, true],
		["yuki_toggle", bus.Mode.FAF, false],
		["assist_toggle", bus.Mode.RECON, true],
		["assist_toggle", bus.Mode.FAF, false],
	]
	var bad := 0
	for c in checks:
		bus.set_mode(c[1])
		if bus.is_game_action(c[0]) != c[2]:
			_fail("T2", "%s in mode %d expected %s got %s" % [c[0], c[1], str(c[2]), str(bus.is_game_action(c[0]))])
			bad += 1
	if bad != 0:
		return
	# gating must also filter the counting path (FAF context)
	bus.set_mode(bus.Mode.FAF)
	bus.clear_all_state()
	_inject(bus, _key(KEY_V))   # pod_toggle: FAF-off -> not counted
	_inject(bus, _key(KEY_C))   # free_look:  FAF-on  -> counted
	_inject(bus, _key(KEY_N))   # assist_toggle: FAF-off (corrected) -> not counted
	_inject(bus, _key(KEY_X))   # yuki_toggle: FAF-off (corrected) -> not counted
	_inject(bus, _key(KEY_4))   # wing_cmd_follow: FAF-on -> counted
	if bus.press_count("pod_toggle") != 0 or bus.press_count("free_look") != 1 \
			or bus.press_count("assist_toggle") != 0 or bus.press_count("yuki_toggle") != 0 \
			or bus.press_count("wing_cmd_follow") != 1:
		_fail("T2", "mode-gated counting wrong: pod=%d free_look=%d assist=%d yuki=%d wing=%d" % [
			bus.press_count("pod_toggle"), bus.press_count("free_look"),
			bus.press_count("assist_toggle"), bus.press_count("yuki_toggle"),
			bus.press_count("wing_cmd_follow")])
	else:
		_pass("T2 (mode gating: upstream-aligned tables + gated counting)")

func t3_sens_clamp() -> void:
	if MouseLookScript.clamp_sens(99.0) != 2.5:
		_fail("T3", "clamp(99) should be 2.5")
	elif MouseLookScript.clamp_sens(0.01) != 0.5:
		_fail("T3", "clamp(0.01) should be 0.5")
	else:
		var d_inv := MouseLookScript.apply_look(Vector2(100, 100), 1.0, true)
		var d_norm := MouseLookScript.apply_look(Vector2(100, 100), 1.0, false)
		if d_inv.y != -100.0 or d_inv.x != 100.0:
			_fail("T3", "invert-Y sign flip wrong: %s" % str(d_inv))
		elif d_norm != Vector2(100, 100):
			_fail("T3", "non-invert look wrong: %s" % str(d_norm))
		else:
			_pass("T3 (sens clamp [0.5,2.5] + invert-Y sign flip)")

func t4_dead_zone() -> void:
	var ts = TouchStickScript.new()
	if ts.stick_vector(Vector2(3, 4)) != Vector2.ZERO:
		_fail("T4", "|v|=5 < 8px dead-zone should be zero")
	elif abs(ts.stick_vector(Vector2(0, 10)).length() - 1.0) > 1e-6:
		_fail("T4", "|v|=10 should normalize to magnitude 1")
	elif ts.stick_vector(Vector2(8, 0)) != Vector2(1, 0):
		_fail("T4", "|v|=8 (edge) should normalize to magnitude 1")
	else:
		_pass("T4 (radial 8px dead-zone + unit normalization)")

func t5_multitouch() -> void:
	var ts = TouchStickScript.new()
	ts.pointer_down(0)
	ts.pointer_down(1)
	if ts.fire_count() != 2:
		_fail("T5", "two pointer-downs should count 2")
	else:
		ts.pointer_up(0)
		if ts.fire_count() != 1:
			_fail("T5", "one up should count 1")
		else:
			ts.pointer_up(1)
			if ts.fire_count() != 0:
				_fail("T5", "both up should count 0")
			else:
				_pass("T5 (multi-touch fire Set: 2 -> 1 -> 0)")

func t6_focus_clear(bus: Node) -> void:
	bus.set_mode(bus.Mode.RECON)
	bus.clear_all_state()
	_inject(bus, _key(KEY_H))
	if not bus.is_held("hud_toggle") or not bus.just("hud_toggle"):
		_fail("T6", "precondition: state should be set")
		return
	bus.clear_all_state()
	if not bus.held_actions().is_empty():
		_fail("T6", "held not empty after clear_all_state: %s" % str(bus.held_actions()))
	elif bus.just("hud_toggle"):
		_fail("T6", "just still pending after clear_all_state")
	else:
		_pass("T6 (focus-loss clear_all_state empties held + just)")

func _init():
	print("=== P1a input tests — Godot ", Engine.get_version_info().string, " ===")
	call_deferred("_run_tests")

func _run_tests() -> void:
	# Autoloads may not exist yet at -s script _init time; prefer the real
	# autoload, fall back to direct instantiation of the same script.
	var bus: Node = root.get_node_or_null("InputBus")
	if bus == null:
		bus = InputBusScript.new()
		bus.name = "InputBus"
		root.add_child(bus)
		print("  [note] autoload absent at test time; instantiated InputBus directly")
	t1_echo_filter(bus)
	t2_mode_gating(bus)
	t3_sens_clamp()
	t4_dead_zone()
	t5_multitouch()
	t6_focus_clear(bus)
	# Guard against false green: every test must have recorded a result
	# (a runtime SCRIPT ERROR would skip the record).
	if results.size() != 6:
		failures += 1
		print("FAIL harness: only ", results.size(), "/6 tests recorded: ", str(results))
	if failures == 0:
		print("ALL PASS (6 tests)")
		quit(0)
	else:
		print("FAILURES: ", failures)
		quit(1)