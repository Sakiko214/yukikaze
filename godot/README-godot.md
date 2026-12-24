# Yukikaze Godot Port

Three.js 网页游戏《自制游戏》(yukikaze) 的 Godot 4 移植工程。本目录为 scripts-first 骨架：场景与脚本分阶段加入。

## Engine pin

- Godot **4.8-stable** (`config/features=PackedStringArray("4.8")`)
- Portable editor exe: `C:/pinoeer/tools/godot/godot.exe`
  (source: https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_windows_arm64.exe.zip,
  sha256 `3fa3b3305fc8b419947a8e08a9cba71dd373ad1787434cc4999577090b633af5`)

## Headless checks (CI-style)

```bat
:: version
C:\pinoeer\tools\godot\godot.exe --version

:: load project, compile scripts, print errors (exit 0 = clean)
C:\pinoeer\tools\godot\godot.exe --headless --quit --path "C:\pinoeer\自制游戏-wt\godot"

:: single-script syntax check
C:\pinoeer\tools\godot\godot.exe --headless --check-only --script <file.gd>

:: input test suite (VERIFIED invocation; --path before or after -s both work,
:: relative script paths resolve against res:// = the project dir)
C:\pinoeer\tools\godot\godot_console.exe --headless --path "C:\pinoeer\自制游戏-wt\godot" -s tests/input_test.gd
:: exit 0 iff all tests pass; godot_console.exe variant captures stdout on Windows
```

## P1a — input layer (DONE, 6/6 headless tests green)

`scripts/input/` — `input_bus.gd` (autoload `InputBus`), `mouse_look.gd`, `touch_stick.gd`;
`tests/input_test.gd`. Key facts verified empirically on 4.8.stable:

- **Keycodes**: the `Key` enum is NOT enumerable via ClassDB (`class_get_integer_constant_list("Key")`
  errors); values resolved by direct identifier reference — full table in
  `input_bus.gd KEYCODE_TABLE`. `KEY_BACKQUOTE` does not exist; the `` ` `` key is
  `KEY_QUOTELEFT = 96` (matches upstream `e.code` "Backquote"). All bindings use
  `physical_keycode` (audit B1: layout/IME independent).
- **project.godot [input] format**: bare action names (`hud_toggle={...}`), NOT
  `actions/hud_toggle=` — the prefixed form loads as a literal action named
  "actions/hud_toggle". Godot's own `ProjectSettings.save_custom` emits the prefixed
  form; strip `^actions/` after generating. Format otherwise = standard
  `Object(InputEventKey,...)` lines; `--headless --import` parses with zero warnings.
- **Echo behavior (audit B2)**: in 4.8, after one press + 3 echo events injected in the
  same frame, `Input.is_action_just_pressed` = false and `is_action_pressed` = true —
  engine just-pressed does not re-fire on echoes, but the bus does not rely on it:
  `InputBus` filters `InputEventKey.echo` itself (press_count/just count non-echo only;
  `just()` is consume-on-read).
- **`-s` script context**: autoloads are not yet in the tree at `_init` time — tests
  defer to first frame and fall back to direct instantiation.
- Touch (D4): radial 8 px dead-zone, unit-normalized at/above; fire pointers as a Set
  (`touch_stick.gd`). Mouse-look (D2): sensitivity clamp [0.5, 2.5] on every look path,
  invert-Y via ConfigFile `user://yukikaze_options.cfg`. Focus loss (B6): game code calls
  `InputBus.clear_all_state()` on `WINDOW_EVENT_OUT_OF_FOCUS`.

## Phased plan

| Phase | Scope | Status |
|---|---|---|
| P1a | input layer (键位绑定/鼠标操控) | **DONE** — 6/6 tests, commit on loop |
| P1b | flight model port (integrateFlightSpeed + attitude) | pending |
| P2 | HUD + weapons | pending |
| P3 | AI + modes | pending |
| P4 | audio + facilities | pending |

## Layout

- `scripts/` — GDScript sources (`scripts/input/` = P1a)
- `scenes/` — `.tscn` scenes
- `tests/` — headless test scripts (`tests/input_test.gd`)
- `.godot/` — engine cache, git-ignored