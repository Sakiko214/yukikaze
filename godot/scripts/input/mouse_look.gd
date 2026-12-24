extends Node
## Mouse-look for FAF mode: relative mouse motion -> yaw/pitch deltas.
## Upstream D2 decision: sensitivity clamp [0.5, 2.5] applied to EVERY look
## path; invert-Y option supported. Options persist via ConfigFile at
## user://yukikaze_options.cfg (chosen over JSON: Godot-native, versioned
## sections, no extra parsing code).
## Active only when InputBus mode == FAF AND pointer is locked
## (Input.mouse_mode == MOUSE_MODE_CAPTURED).
## Deltas are raw pixels x sensitivity; consumer applies rad-per-pixel scale.

const SENS_MIN := 0.5
const SENS_MAX := 2.5
const OPTIONS_PATH := "user://yukikaze_options.cfg"

var options: Dictionary = {"sensitivity": 1.0, "invert_y": false}
var _enabled := false
var _yaw_delta := 0.0
var _pitch_delta := 0.0

static func clamp_sens(v: float) -> float:
	return clampf(v, SENS_MIN, SENS_MAX)

## Pure function: raw motion -> scaled delta. invert_y flips the pitch axis.
static func apply_look(raw: Vector2, sens: float, invert_y: bool) -> Vector2:
	var s := clamp_sens(sens)
	var y_dir := -1.0 if invert_y else 1.0
	return Vector2(raw.x * s, raw.y * s * y_dir)

func set_active(v: bool) -> void:
	_enabled = v

func is_look_active() -> bool:
	if not _enabled:
		return false
	var bus := get_node_or_null("/root/InputBus")
	if bus != null and bus.current_mode != bus.Mode.FAF:
		return false
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

func set_sensitivity(v: float) -> void:
	options["sensitivity"] = clamp_sens(v)

func set_invert_y(v: bool) -> void:
	options["invert_y"] = v

func load_options() -> void:
	var cf := ConfigFile.new()
	if cf.load(OPTIONS_PATH) == OK:
		set_sensitivity(float(cf.get_value("look", "sensitivity", 1.0)))
		set_invert_y(bool(cf.get_value("look", "invert_y", false)))

func save_options() -> void:
	var cf := ConfigFile.new()
	cf.set_value("look", "sensitivity", float(options["sensitivity"]))
	cf.set_value("look", "invert_y", bool(options["invert_y"]))
	cf.save(OPTIONS_PATH)

## Per-frame accumulation; consume with take_deltas().
func _input(event: InputEvent) -> void:
	if not is_look_active():
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var d := apply_look(mm.relative, float(options["sensitivity"]), bool(options["invert_y"]))
		_yaw_delta += d.x
		_pitch_delta += d.y

func take_deltas() -> Vector2:
	var d := Vector2(_yaw_delta, _pitch_delta)
	_yaw_delta = 0.0
	_pitch_delta = 0.0
	return d