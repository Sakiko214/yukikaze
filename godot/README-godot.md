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

## P1b — terrain heightfield + flight model 1:1 port (DONE, parity tests green)

`scripts/flight/` — `terrain.gd`（terrainHeightAt 闭包静态移植：T_L/T_BASE/SAND_*/AF_* 常数、
terrainF 域扭曲高度场、sandHash/sandNoise 的 JS int32/float64 语义逐步模拟、afInitBase 5 采样基准、
机场+阵地双层压平混合——全 double，运算顺序与 JS 源一致）、`flight_model.gd`
（integrateFlightSpeed 闭包 + THRUST_*/DRAG_K/V_* 常数 + FL + P_SCALE + _thrSmState 平滑态）、
`player_stub.gd`（玩家桩：位置占位 + 积分器接线演示，无视觉模型）。

`tests/refs/` — 地面真值入库（版本化）：`gen_ref.js`（从 index.html 提取 34 符号闭包并在
vm 沙箱求值，零依赖）+ `terrain_ref.json`（1889 点 = 1681 网格 + 200 LCG + 8 机场探针）+
`flight_ref.json`（3 场景 × 301 步，dt=1/60）+ `meta.json`（34 个符号源码哈希）。

`scripts/main.gd` + `scenes/main.tscn` — 最小可运行场景（已注册 run/main_scene）：
129² 粗地形网格（高度取自 terrain.gd，逐面法线平面着色占位材质）、机场上空 Camera3D
（near=1/far=60000 与 index.html 构造值一致）、Player 桩。

### 平价测试命令（exit 0 当且仅当全过）

```bat
C:\pinoeer\tools\godot\godot_console.exe --headless --path "C:\pinoeer\自制游戏-wt\godot" -s tests/terrain_test.gd
C:\pinoeer\tools\godot\godot_console.exe --headless --path "C:\pinoeer\自制游戏-wt\godot" -s tests/flight_test.gd
```

结果（2026-12-25）：terrain **1889/1889 < 1e-9，max delta 1.93e-12**（sin/cos ulp 级）；
确定性 ×3（静态量保留 / 显式复位后重跑）逐位一致。flight 常数平价 OK（含 FL 全字段与 P_SCALE）；
3 场景 × 301 步 **< 1e-9，max delta 6e-14**；逐步平滑态平价（函数副作用 vs 参考 trace）+
两份额外复放逐位一致。复放规则按 flight_ref.json：dt=1/60，每场景前 `_thrSmState[smKey]=0`。

### 哈希增量说明（ground truth vs 当前树）

refs 已从仓库副本对当前树重生成（`node tests/refs/gen_ref.js <sha>`，输出写自身目录）：
functionSourceHashes 对比已提交 meta **0/34 差异**；terrain_ref/flight_ref 字节一致
（sha256 `97f1e2b4…` / `8d6d1b67…`）。重生成时 index.html 带未提交的兄弟改动
（触摸/开火相关，远离闭包——哈希验证未触及）。注意 gen_ref.js 的 `sourceCleanVsHead`
字段硬编码 true；index.html  dirty 时以 meta 的 commitSHA 字段为准。

### 4.8.stable 工具链怪癖（实证，影响本目录所有 GDScript）

- `SurfaceTool.commit()` 直接返回 **ArrayMesh**（非 Array）——用 `var am: ArrayMesh = st.commit()`；
  `add_surface_from_arrays` 要求 7 槽 Array（喂 ArrayMesh 报 `p_arrays.size() != ARRAY_MAX`）。
- `abs()`/`max()`/`min()` 内建破坏 `:=` 类型推断（"doesn't have a set type" / "inferred from
  Variant" 警告在 --check-only 下升级为错误）——显式 `: float` / `: Dictionary` 标注。
- 测试形态：`extends SceneTree` + `_init()` 内完成工作 + `quit(code)`；autoload 在 _init 时
  不在树中（P1a 结论对 P1b 测试同样成立——P1b 测试不用 autoload）。
- `--headless --quit --path godot` 现已可用（main scene 已注册）：_ready 跑完后 exit 0；
  地形网格构建（16641 次高度求值 + 32768 三角形）< 1 s。

## Phased plan

| Phase | Scope | Status |
|---|---|---|
| P1a | input layer (键位绑定/鼠标操控) | **DONE** — 6/6 tests, commit on loop |
| P1b | flight model port (integrateFlightSpeed + attitude) | **DONE** — terrain+speed 1:1 ports, parity tests green, commit on loop |
| P2 | HUD + weapons | pending |
| P3 | AI + modes | pending |
| P4 | audio + facilities | pending |

## Layout

- `scripts/` — GDScript sources (`scripts/input/` = P1a, `scripts/flight/` = P1b, `scripts/main.gd` = 场景根)
- `scenes/` — `.tscn` scenes (`main.tscn` = P1b 最小可运行场景，run/main_scene)
- `tests/` — headless test scripts (`input_test.gd` = P1a, `terrain_test.gd`/`flight_test.gd` = P1b 平价)
- `tests/refs/` — 版本化地面真值（gen_ref.js + terrain/flight/meta JSON）
- `.godot/` — engine cache, git-ignored