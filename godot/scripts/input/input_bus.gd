extends Node
## InputBus autoload — mode-gated input state machine for the Yukikaze Godot port.
##
## Design decisions baked in from the Three.js input audit:
##  - B1: every key compared by PHYSICAL keycode (layout/IME independent).
##  - B2: ALL toggle actions ignore key-repeat/echo events (upstream only
##    guarded flares; this bus guards every action).
##  - B6: on WINDOW_EVENT_OUT_OF_FOCUS game code calls clear_all_state().
##
## Contracts:
##  - press_count(action): cumulative count of NON-ECHO presses that passed
##    mode gating. Echo events never increment.
##  - just(action): consume-on-read — returns true once per non-echo press,
##    until consumed. One call per press per consumer.
##  - is_held(action) / held_actions(): bus-owned held set (survives engine
##    action-state quirks; cleared wholesale by clear_all_state()).
##  - clear_all_state(): clears held + just-pending; cumulative press_count
##    is a metric and is NOT cleared.

enum Mode { TITLE, RECON, FAF }

## Empirically resolved on Godot 4.8.stable (Key enum is NOT enumerable via
## ClassDB — values resolved by direct identifier reference; KEY_BACKQUOTE
## does not exist, the ` key is KEY_QUOTELEFT=96).
const KEYCODE_TABLE := {
	"SHIFT": 4194325, "CTRL": 4194326, "ALT": 4194328, "META": 4194327,
	"TAB": 4194306, "ESCAPE": 4194305, "SPACE": 32, "ENTER": 4194309,
	"BACKSPACE": 4194308, "QUOTELEFT": 96, "APOSTROPHE": 39,
	"MINUS": 45, "EQUAL": 61, "SEMICOLON": 59, "COMMA": 44, "PERIOD": 46,
	"SLASH": 47, "BACKSLASH": 92, "BRACELEFT": 123, "BRACERIGHT": 125,
	"UP": 4194320, "DOWN": 4194322, "LEFT": 4194319, "RIGHT": 4194321,
	"HOME": 4194317, "END": 4194318, "PAGEUP": 4194323, "PAGEDOWN": 4194324,
	"INSERT": 4194311, "DELETE": 4194312, "MENU": 4194370, "PLUS": 43,
	"QUOTELEFT_NOTE": "` key = KEY_QUOTELEFT; KEY_BACKQUOTE absent in 4.8",
}

## action -> allowed modes. Aligned to the upstream Three.js input audit's
## branch-by-branch key inventory (post-fix tree):
##  RECON branch: wing 4/5/6/9, Tab lock-cycle, Backquote dk-summon, KeyT
##    target-cam, KeyX yuki, KeyG autorun, KeyB b4, KeyN assist, pod V/3,
##    C flares_alt, rescue R.
##  FAF branch: wing 4/5/6/9, Tab, Backquote, KeyT, KeyC free-look, KeyF
##    mouse-aim, 1 missile, 2 flares, KeyM; V/G/B swallowed as recon-only;
##    X/N/R fall through to unused held-state (NOT game actions in FAF).
##  Mode-gated dual binding: C = flares_alt (RECON) / free_look (FAF).
var action_mode_table: Dictionary = {
	"move_pitch_up": [Mode.RECON, Mode.FAF],
	"move_pitch_down": [Mode.RECON, Mode.FAF],
	"move_roll_left": [Mode.RECON, Mode.FAF],
	"move_roll_right": [Mode.RECON, Mode.FAF],
	"yaw_left": [Mode.RECON, Mode.FAF],
	"yaw_right": [Mode.RECON, Mode.FAF],
	"afterburner": [Mode.RECON, Mode.FAF],
	"brake": [Mode.RECON, Mode.FAF],
	"assist_toggle": [Mode.RECON],
	"missile": [Mode.RECON, Mode.FAF],
	"flares": [Mode.RECON, Mode.FAF],
	"flares_alt": [Mode.RECON],
	"free_look": [Mode.FAF],
	"rescue": [Mode.RECON],
	"hud_toggle": [Mode.RECON, Mode.FAF],
	"photo_cam": [Mode.RECON, Mode.FAF],
	"obs_cam": [Mode.RECON, Mode.FAF],
	"screenshot": [Mode.RECON, Mode.FAF],
	"pause": [Mode.RECON, Mode.FAF],
	"mute": [Mode.RECON, Mode.FAF],
	"autorun_toggle": [Mode.RECON],
	"pod_toggle": [Mode.RECON],
	"pod_zoom_in": [Mode.RECON],
	"pod_zoom_out": [Mode.RECON],
	"yuki_toggle": [Mode.RECON],
	"b4_toggle": [Mode.RECON],
	"target_cam": [Mode.RECON, Mode.FAF],
	"mouse_aim": [Mode.FAF],
	"wing_cmd_follow": [Mode.RECON, Mode.FAF],
	"wing_cmd_free": [Mode.RECON, Mode.FAF],
	"wing_cmd_focus": [Mode.RECON, Mode.FAF],
	"wing_cmd_evade": [Mode.RECON, Mode.FAF],
	"lock_cycle": [Mode.RECON, Mode.FAF],
	"dk_summon": [Mode.RECON, Mode.FAF],
}

var current_mode: int = Mode.TITLE

var _press_counts: Dictionary = {}   # action -> cumulative non-echo gated presses
var _just_pending: Dictionary = {}   # action -> unconsumed just-presses
var _held: Dictionary = {}           # action -> true while held

func set_mode(mode: int) -> void:
	current_mode = mode

func is_game_action(action: String) -> bool:
	var modes: Array = action_mode_table.get(action, [])
	return current_mode in modes

func press_count(action: String) -> int:
	return int(_press_counts.get(action, 0))

func just(action: String) -> bool:
	var n: int = int(_just_pending.get(action, 0))
	if n > 0:
		_just_pending[action] = n - 1
		return true
	return false

func is_held(action: String) -> bool:
	return _held.has(action)

func held_actions() -> Array:
	return _held.keys()

func clear_all_state() -> void:
	_just_pending.clear()
	_held.clear()

func debug_state() -> Dictionary:
	return {
		"press_counts": _press_counts.duplicate(),
		"just_pending": _just_pending.duplicate(),
		"held": _held.keys(),
	}

## B1+B2: physical-keycode matching; echo events filtered from counts/just.
## Uses _input (not _unhandled_input) so bus state never depends on GUI
## consumption order — the bus must see EVERY key event.
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ev := event as InputEventKey
	for action in action_mode_table.keys():
		for cfg_ev in InputMap.action_get_events(action):
			if not (cfg_ev is InputEventKey):
				continue
			if cfg_ev.physical_keycode != ev.physical_keycode:
				continue
			if ev.pressed:
				if ev.echo:
					if is_game_action(action):
						_held[action] = true          # B2: echo keeps held, never counts
				else:
					if is_game_action(action):
						_press_counts[action] = int(_press_counts.get(action, 0)) + 1
						_just_pending[action] = int(_just_pending.get(action, 0)) + 1
						_held[action] = true
			else:
				_held.erase(action)