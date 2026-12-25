# Yukikaze Godot Port

Three.js 网页游戏《自制游戏》(yukikaze) 的 Godot 4 移植工程。本目录为 scripts-first 骨架：场景与脚本分阶段加入。
整合 pass（2026-12-25 @ 3062120；当前状态块刷新 @ aa1ceec）：顶部「当前状态」为单一事实源；
各阶段节为历史记录（陈旧内联事实已就地修正并标注）；偏差唯一索引见「偏差索引」；历史性能表
合并于文末「性能附录」；陈旧 phased-plan 表已删；Layout 按当前树重生成。

## 当前状态（整合块 @ aa1ceec；取代下文分散内联事实）

- **引擎钉**：Godot 4.8-stable（便携 exe + sha256 见 Engine pin 节）。
- **可玩模式**：标题屏 + 3  playable 模式 recon / faf / banshee（title_ui → mission_flow →
  integration_glue；W9/W10-W17 全接线）。
- **Windows QoL（已验证）**：F11 / Alt+Enter 全屏切换（main.gd `_toggle_fullscreen`，8ddc6f3；
  退全屏还原窗口尺寸/位置；全屏中 UI 经 CANVAS_ITEMS stretch 随分辨率缩放）；标题分辨率
  选择器五档 + ConfigFile 持久化（T25）；`YUKIKAZE_LOWSPEC=1` 低配开关。详见下文
  Windows-UX / WINDOWS QoL 节。
- **测试套件**：47 个 `*_test.gd`（`ls godot/tests/*_test.gd | wc -l` = 47；+window_size_test
  1c752e0、+presentation_interaction_test bf6df24、+boundary_probe_test 2608541 覆盖缺口闭合、
  7dc534f 扩展变异电池、+mouse_binding_test 106be95 鼠标轴接线、+live_input_routing_test
  2a18640 活输入路由补全、+soak_test 8790178 长会话泄漏、+title_ui_test 727a12d 标题活路由、
  +game_flow_test 2b3639e UX 流程缝、+combinatorial_probe_test 跨系统组合探针）；scene_test
  32 断言（TL-baseline/TL-low/TL-low-em 997b506、T25 分辨率选择器 df8a4fd、T26 Windows-UX
  8481b4a、T27/T28 玩法接线缺口 3e6908f、T29/T30 活状态形状审计 fc0c4b6、T31+ 复验断言
  0c6b4d2）；严格平价参考 gen_ref2/3/4
  （radio/hud/weapons/enemy-AI 回放）。各历史节的 "N/N green" 为该单元当时计数。
- **单一当前性能基线**（窗体 RTX Spark N1X；低配 = YUKIKAZE_LOWSPEC=1：content_scale 0.6 +
  terrain grid 65 + cull 15 km + lod_bias 1；vsync off 除注明）：

  | mode | 基线 prims/vis | 基线 fps | 低配 prims/vis | 低配 fps |
  |---|---|---|---|---|
  | title | 0 / 1 | 59.8 | 0 / 1 | 未测 |
  | recon | 43971 / 414 | 60.0 (min 60.0) | 18908 / 390 | 743.8（997b506，vsync off） |
  | faf | 39697 / 320 | 59.6 | 未测 | 未测 |
  | banshee | 56351 / 425 | 59.6 | 未测 | 未测 |

  历史表（W16a/W16b/W18/W19/PERF-LOWSPEC）合并于文末「性能附录」。
- **cull/LOD/低配律**：基线 cull 20000 m（敌机 CULL_DIST + FAC_CULL_DIST）；低配收紧 15000 m
  （LowSpecMode.cull_dist scale 0.75——覆盖律，非第二基线）。敌机 LOD 档 <5/5-12/12-20 km =
  tier 0/1/2、>20 km 剔除；迟滞 ±500 m；节流 0.5 s；低配 lod_bias +1（clamp 0..2）。
  terrain grid 基线 129 / 低配 65。content scale 基线 1.0 / 低配 0.6（mode 2 VIEWPORT +
  显式 css=窗口×factor）。
- **偏差索引**：见「偏差索引」节（D1-D10 唯一权威；各节偏差段指向该表）。
- **整合时在途**：yuki-unity-probe gameplay-progression 验证（报告未落地）+ yuki-audit
  post-LCG 检查；已落至 aa1ceec（低配接线 997b506、Android 工具链+APK 3062120、Windows 适配
  8481b4a、分辨率选择器 df8a4fd、标签裁切+window_size_test 1c752e0、缺口闭合 bf6df24、
  卫生扫查 9657688、LCG 统一 c3030e4+aa1ceec）。
- **已知陈旧头**：无——b4_model.gd 头注已于 c3030e4 刷新为当前状态（Sprite3D 3b084da +
  jet_flame W9 集成）；全树无待刷新头注。

## Gates（CI-style，exit 0 iff pass）

- Three.js：`node tools/check.js`；`SMOKE_MODE=title node tools/smoke.js`；
  `SMOKE_MODE=gameplay node tools/smoke.js`；`node tools/input-probe.js`。
- Godot 并行套件循环（CI godot job，4c59863）：xargs -P 4 遍历 godot/tests/*_test.gd，
  每实例独立 XDG_DATA_HOME 隔离，单套件 timeout 240，`SUITE <name> rc= duration=` 摘要行，
  任一非零 → 作业 exit 1。本地 47 套件墙时：并行 ~13-31 s vs 串行 ~34 s。
- 单套件：`godot_console.exe --headless --path godot -s tests/<name>.gd`。
- `--headless --quit --path godot` exit 0；`--headless --import` 零告警。

## 偏差索引（D1-D10 唯一权威；各节偏差段指向此表）

| # | 偏差 | 状态 | 证据 |
|---|------|------|------|
| D1 | 循环引擎声 vs 实时振荡器 | DOCUMENT | audio_bus.gd:6-9；调制律 1:1（update_engine） |
| D2 | 指数高度雾近似线性雾 | DOCUMENT | main.gd:329-333；density 1.2e-5 + 高度参数（P2d 修正后） |
| D3 | 低多边形 faf/dk/mimic 几何代配 | DOCUMENT | enemy_model.gd:24-36；规格驱动 |
| D4 | 上游怪癖保留（每帧重掷 / laserT 停减） | DOCUMENT | enemy_ai.gd:894；enemy_manager.gd:248 |
| D5 | X 键双重身份 | DOCUMENT | input_bus.gd:40-44 |
| D6 | 女妖可达集结束条件 | DOCUMENT | banshee.gd:8,182-183 |
| D7 | 世界回绕契约锁测试 | DOCUMENT | tests/world_wrap_test.gd |
| D8 | 地形边缘淡入雾色（未缩放世界单位） | DOCUMENT | terrain_visual.gd:198-200 ≡ 上游 840 |
| D9a | b4 标签 Label3D | FIXED 3b084da | Sprite3D+ImageTexture canvas 等价；b4_model.gd:53-105（头注陈旧待所有者刷新） |
| D9b | 喷焰相位确定性 | DOCUMENT | 上游 Math.random()·9/attach；port 暴露 phase 参数 |
| D9c | 程序化喷焰纹理 | FIXED 3b084da | stop 表逐字对齐上游 7257-7326；丝纹/噪声省略 |
| D10 | 女妖 "coming online" 残留注记 | RESOLVED 5fe7f19（W17） | 注记移除；W7 占位盒被 W9 BansheeModel 取代 |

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
- `Transform3D.xform()` 在 4.8 stable **不存在**（"Cannot find member xform"）——用 `*`
  运算符（`t * v`）。`Callable.call()` 返回 Variant → `:=` 推断失败，显式 `: Array` 标注。
- `Color.to_linear()` 在 4.8 **不存在**——sRGB→linear 需手写 three r128 convertSRGBToLinear
  公式（geometry_helpers.gd `_srgb_to_linear`）。
- `Node3D.get_global_transform()` 在**树外**返回 Identity 并打 ERROR
  （"Condition !is_inside_tree()"）——树外测全局变换须手动合成父链 local 变换
  （`geometry_helpers.global_transform_of`，等价 three updateMatrixWorld 自根向下传播）。
- 4.8 官方构建为**单精度**（real_t=float32）：坐标 ~1e4 处 ulp ≈ 1e-3；指数平滑类
  迭代的 float32 平衡误差 ~6 ulp（实测 0.00586@10526）——测试收敛容差须按 ulp 计，
  不能用 1e-3 级别的数学容差。
- `Array.erase_range()` 在 4.8 **不存在**（"Cannot find member erase_range in base Array"）
  ——用 `while arr.size() > cap: arr.remove_at(0)`。
- `Dictionary.merge(other)` 覆盖语义显式传 `merge(other, true)`（缺省参数在不同版本间有
  歧义，P2b 测试统一显式传 true）。
- 浮点 `%` 在 GDScript 4 仅整数——JS 浮点取模用 `fmod(a, b)`（P3-AI-1 bank-to-turn 角差）。
- **Quaternion xform 的 NaN 掩盖**：4.8 对非单位四元数 `q * v` 打 ERROR（"must be
  normalized"）并返回有限回退值——three.js 传播 NaN。移植含 NaN 守卫的代码须在乘法前
  显式检查 q 有限性（P3-AI-1 enemy_ai.gd 机头向量守卫即此模式），否则上游 NaN 守卫变死代码。
- **-s headless 脚本的 _init 期间 root 未入树**：`root.add_child(node)` 的 `_ready` 不触发
  （树在 _init 返回后才激活，而测试在 _init 内 quit）——Node 类须在每个公共入口惰性
  初始化状态（P3-integration enemy_manager `_ensure_state`；否则 `st.get("arr",[])` 的
  append 落在临时数组上——实体静默丢失）。树外节点的 global_position getter/setter 触发
  "!is_inside_tree()" ERROR（每 tick  spam 可达百万行）——树外用 local position 分支。
- `PrimitiveMesh`（SphereMesh 等）**无 surface_get_array_len**（仅 ArrayMesh 有）——
  清点图元三角形按参数估算（Sphere: radial_segments×(rings−1)×2）。

## P2a-1 — terrain visuals + sky + sea clouds + screenshot hook (DONE, 3/3 headless tests green)

`scripts/visual/` — `terrain_visual.gd`（terrainColorAt 1:1 → `terrain_color_at()` Color 移植；
512² 程序化细节纹理 = 上游 Canvas 绘制移植：砂糖颗粒/等高线/裂纹/战术网格，固定种子 xorshift32
（上游 Math.random 非确定 → 可复现截图）；`build_terrain_mesh()`：上游 R=42000、|u|^2.6 中心加密、
非索引 2×N² 三角形、每面法线、顶点色+外围淡入雾色、UV=x/620）、`sky_dome.gd`（SphereMesh r=3800
+ `shaders/bloody_road.gdshader` 1:1 GLSL 移植，跟随相机仅平移）、`sea_clouds.gd`（128² 径向渐变
贴图 + 26 个 Sprite3D，上游位置/尺度/透明度范围）。`scripts/main.gd` 集成：光照/环境近似上游
（sun DirectionalLight3D @(-400,900,-600)；HemisphereLight→AMBIENT_SOURCE_COLOR 0xcfe8ff×1.2；
线性 Fog(6000,30000)→指数雾 density 0.0001 近似；setClearColor 0x103f34→BG_COLOR）。
[整合修正：P2d 已改 density 1.2e-5 + fog_height 20000/height_density 1e-6，main.gd:333；
见偏差索引 D2。]

**截图钩子**（共享基础设施，`--` 后自定义参数）：
`YUKIKAZE_SHOT=<abs.png>`（必需才捕获）、`YUKIKAZE_SHOT_FRAMES=<n>`（默认 90）、
`YUKIKAZE_TERRAIN_GRID=<n>`（亦读同名环境变量）。调试开关：`YUKIKAZE_FOG=0`、
`YUKIKAZE_NOSKY=1`、`YUKIKAZE_NOCLOUDS=1`、`YUKIKAZE_NOTERRAIN=1`、`YUKIKAZE_CAM_TOP=1`、
`YUKIKAZE_PRODBOX=1`、`YUKIKAZE_DEBUG_RED=1`、`YUKIKAZE_CULLTEST=1`。
窗口模式捕获命令（Vulkan Forward+ 实证可用，RTX Spark N1X）：
```bat
C:\pinoeer\tools\godot\godot_console.exe --path "C:\pinoeer\自制游戏-wt\godot" -- ^
  "YUKIKAZE_SHOT=C:\...\shot.png" "YUKIKAZE_SHOT_FRAMES=120"
```
headless 场景测试：`godot_console.exe --headless --path <godot> -s tests/scene_test.gd`（3/3 green）。

**构建耗时实测**：352²=9.9s > 3s 目标 → 默认 129²（~1.1s）；`YUKIKAZE_TERRAIN_GRID=352`
恢复上游密度（~10s 一次性）。

**4.8 实证教训（全部经对照实验确认）**：
- fragment() 中 `COLOR` 只读（"Constants cannot be modified"）→ 写 `ALBEDO`（unshaded 通道基色）。
- 上游三角形绕序在 Godot 下为背面（CULL_BACK 全剔，CULL_DISABLED 对照确认）→ 发射时反转绕序、
  法线保持朝上。
- 漏 `surface_set_material(0, mat)` → 默认白材质（地形曾全白）。
- `render_priority` → `sorting_offset`；`SphereMesh.segments` → `radial_segments`；
  `Sprite3D.billboard_mode` → `billboard`（+`pixel_size=1/128` 使节点 scale=世界尺寸）；
  `BaseMaterial3D` 抽象不可 new → `StandardMaterial3D`；`Environment.AMBIENT_LIGHT_SOURCE_*`
  → `AMBIENT_SOURCE_*`；headless dummy renderer 与 Vulkan 均复现 COLOR 只读（非 dummy 假象）。

## P2a-2 — player model + chase camera standalone ports (DONE, 29/29 headless tests green)

**独立脚本移植；main.gd/scenes 集成属后续单元**（P2a-1 期间 main.gd/场景归 yuki-unity-probe）。

- `scripts/model/player_model.gd` — createYukikaze9（index.html 3144-3589）+ buildPlayerObj
  （3590）1:1 移植。JS 闭包结构 → `_JetBuilder` 内部类；part()/solid()/loft()/fin()/patch()/
  ribbon()/wingBadge()/bevelRing()/intake()/intakeShoulder()/rootBlend()/nozzle()/centerPod()/
  spine 逐段对应，数据表（palette/baseBody/各 sections）逐字转录。约定保留：机头 −Z、
  REAR_Z0/REAR_SQUASH 尾部 Z 压缩在 tri() 推点时生效、MODEL_ZS=1.24 收尾施加到部件组
  scale.z。材质：palette → StandardMaterial3D（albedo = `hex_color()`，即 three r128
  convertSRGBToLinear 公式；roughness=1/metallic=0 近似纯漫反射）；块面感由逐面法线几何
  实现（build_bucket_mesh），无 flatShading 属性——上游 r128 教训。
- `scripts/model/geometry_helpers.gd` — 共享助手静态类。**依赖追踪结论**：createYukikaze9
  唯一的外部共享依赖是 normalizeGroup（1977：NaN 顶点归零 + 世界 AABB + s=min(2max/sz,1)
  整组缩回）；其余全部为函数内局部闭包（随 _JetBuilder 移植）。Unit-G 死代码清除后的
  slabGeo/loftNZ/halfEgg/addEdgesTo 等旧助手 createYukikaze9 不使用。
  另含 build_bucket_mesh（BufferGeometry+computeVertexNormals 等价）、hex_color、
  ShapeUtils.Area/isClockWise/triangulateShape（ear clipping；绕向由 tri() outward 翻转自愈）、
  global_transform_of（树外手动合成父链变换，见怪癖节）。
- `scripts/camera/chase_camera.gd` — updateCamera recon 追尾分支（10244-10321）独立移植：
  纯数学 RefCounted，无 Node/场景树依赖。CAM{back:90,up:26,ahead:190,fov:62}（10068）、
  lag 0.2、tilt 90、landscape ×1.12/+5 FOV、shake ×0.6、加力抖动 0.22、巨型舰体推离 r520、
  FOV 死区 0.05/平滑 dt×4、up=normalize(lerp(ŷ,机体up,0.3))、lookAt=pos+f×190−90ŷ、
  three Matrix4.lookAt 移植（basis×(0,0,−1) 朝目标）。rand(−1,1) → 可播种 LCG（确定性测试）。
  FAF/吊舱/自由观察分支不在范围。
- `tests/model_test.gd` — 29 项断言全绿（exit 0）：模型树 174 节点/122 网格、变换全有限、
  三角形 3826、采样法线单位长（6117 样本）。bbox（4.8 单精度实证）：原始 (8.080, 2.859,
  12.466)；normalizeGroup s=0.9626 → 归一化 (7.778, 2.753, 12.000) ≤ (10.01, 4.41, 12.01)；
  ×P_SCALE(6) = (46.67, 16.52, 72.00) ≤ (60.5, 27, 75.5)。上游 initFxGeo2 的
  setScalar(P_SCALE) 覆盖 normalize 缩放后 z 跨度 12.466×6=74.8 > 72 的行为原样保留（注释）。
  追踪相机：cruise/bank30/pullup30 ×300 步 dt=1/60 收敛至 (0,10526,90)/(0,10481,77.942)
  （实测误差 0.00586 = float32 平衡地板，~6 ulp@10526）；FOV 钳制 [62,66]/[62,71]；
  basis 朝 look target（dot 1.0）；landscape+boost+ab+shake+huges 压力例：有限性 +
  r≥520 推离成立。

平价测试命令（exit 0 当且仅当全过）：
`godot_console.exe --headless --path <godot dir> -s tests/model_test.gd`

## P2b-LOGIC — weapons / ballistics / lock system standalone ports (DONE, 49/49 headless tests green)

**独立逻辑类；main.gd/场景集成属后续单元。** 行为契约测试（非 JS 平价参考——上游闭包状态
耦合过重，无既有参考数据可生成；测试头部已注明该选择）。

- `scripts/combat/weapons.gd` — 纯逻辑静态类，全部状态经注入 state Dictionary（文件头含完整
  字段契约）。移植：firePlayer（6102：双门 ±0.15、1200 m/s、r14、life 1.5、dmg 1、
  PB_MAX=48 **软上限**——每齐射 push 2、超限仅 shift 1 → 持续射击净 +1/齐射，实测 100 齐射
  =124）、fireMissiles（6113：n=min(2,msl)、侧 ±58/±200、初始 v=f×420+up60、turn 2.4、
  spd 640、boost 0.2×1.02/帧）、dropFlares（6201：池 18、齐射 2~3、错开 −i×0.05、
  flareN −1/簇、冷却 0.3、诱骗联动 3000 内 60% 丢锁）、热诱弹更新（8920：阻力
  0.94^(60dt)、下坠 −45、life 2.6、尾迹 0.1s/枚 life 1.25）、updateBullets（8425：直线
  无阻力；扫掠段命中 t<0.15 用出生点否则 prev→curr；JS `a||b` falsy 语义以 _js_or 复现；
  机炮对设施 ×12；假回波 60 击穿识破；FAF 弹 vs JAM）、updateMissiles（8583）、
  killEnemy/killFriendly/hurtPlayer、facilityHitCheck/destroyFacility、terrainLOS/mask、
  updateFakeEchoes 逻辑核、弹药回充（5932：flare 3.5s+1、msl 7s+1 cap 12）。
- **制导律（updateMissiles 实证）：不是比例导航**（无视线角速度项），是**速度矢量一阶滞后
  追踪**：want=unit(tgt−m)×spd；turn=m.turn×(dist<300?2.2:1)×(1−0.55×effMask)；
  k2=min(1,turn×dt)；v+=(want−v)×k2。无目标 vy−=60dt；boost>0 v×=1.02/帧（上游帧率依赖，
  原样保留）。**m.life 上游从未递减**（8637 的检查是死代码；78.0/4.5 字段仅作存档）。
  地形 LOS 0.25s 节流/弹，SAM 助推段（t<4）免检，设施目标（kind+faction）数据链免检；
  诱弹吸引 700 内 steer 520/gain 3.5，80 内诱爆；命中 rr=30+hitR。
- `scripts/combat/lock_system.gd` — lockCandidates（5956：1800 内敌导弹 + 锁定点屏
  jamming 20km/ew 邻近 35km/常规 50km 内敌机/假回波/JAM 设施；吊舱锥内 dot≥0.985，
  special 敌机豁免）、cycleLock（6082：空候选优雅清零；(indexOf+1)%len，null→首个；
  lockT=1 即时锁定）、updateLock（6093：死亡/超距丢锁——hostile 2200/其余 50000；
  lockT += dt×(1−0.55×envI)×(jamInterf>0?0.5:1)，上游无钳制）。
- `tests/weapons_test.gd` — 49/49 绿（exit 0）：(a) 100 齐射有限性/软上限 124 精确/寿命过期
  无泄漏/直线 600m@0.5s；(a2) 扫掠命中+killEnemy 序列（dying=0.8 alive 保持、score、
  jamAdapt+5、combat_stats）；(b) 导弹对直移目标收敛——d0=7960，期望 ≈14.4s，实测
  **12.78s  detonate**，t>2s 距离单调下降（+1m 容差），命中伤害 30（hp 1000→970）；
  (c) 热诱弹 60s 池复用（284 枚经 18 池、flareN 0 底、回充、过期清零、诱骗 60% 丢锁）；
  (c2) 诱弹吸引诱爆 <40 步 + 非 hostile 无视；(d) 锁定循环序确定性完备 [0,1,2,0,1]、
  空候选/超距/吊舱锥/special 豁免/敌导弹候选；(d2) lockT 增速 1.0/0.45/0.225 每秒、
  hostile 2200 超距丢锁、死亡丢锁；(e) terrainLOS 10 点采样/山脊遮挡、mask 曲线
  250→1/575→0.5/900→0、雷达站 ×0.65、导弹 LOS 丢锁+统计、SAM/设施免检。
  移植常量表在测试输出打印存档。

平价测试命令（exit 0 当且仅当全过）：
`godot_console.exe --headless --path <godot dir> -s tests/weapons_test.gd`

## P2a-3 — flight control port + scene integration (DONE, 5/5 headless tests green, flyable)

`scripts/flight/flight_control.gd` — RECON 飞行控制律 1:1 移植（updatePlayer recon 分支 +
updateTerrainGuard + assistLevel）。纯逻辑 `tick(dt, st, held, assist)` 变更注入的状态字典
（pos/quat/speed/ab/brake/vel/ra/alt_warn/low_t）。移植常数：FL 块（pitchRate 1.25 /
rollRate 2.6 / yawRate 0.8 / speedMin 180 / speedBase 300 / speedAB 470 / speedBrake 220 /
ceil 14000，经 flight_model.gd FL 快照）+ MAX_PITCH_RATE 1.15 / MAX_ROLL_RATE 2.9（FAF 满杆
常数，记录用；RECON 实际用 FL 速率）。姿态律顺序 pitch(QX)→roll(QZ)→yaw(QY)→assist；
四元数守卫 |q|∉[0.9,1.1]→identity；速度积分 dts2=min(dt,0.05)、smKey='rec'、
extraDrag=3·|pit|、gravAccel=-f.y·9.8；位置沿体轴推进 + FL.ceil 软夹 + 地形 guard
（clearY<0→ground+60+抬 0.55 rad；<45 持续 3s→ground+55+抬 0.5；altWarn<80）。
偏差记录：brake 阻力项 +6（上游 RECON 缺失、FAF 分支才有）；joy 模拟摇杆项省略；
pod/yuki/autorun 分支不在范围；real_t 单精度容差 ~1e-6。

`tests/flight_control_test.gd` — 5 个确定性复放：中立 300 步直平飞（quat 旋转 0°、Δy 0、
速度带内）；拉杆 60 步爬升 174.8 m、俯仰速率 71.6°/s = FL.pitchRate 上限；滚转 0.2s→29.8°
+ 拉杆转向 49.1°；地形 guard（min AGL 0.1 不下地、拉起跳变检测、alt_warn）；AB 363 /
brake 289（衰减带内）。全部有限性断言；exit 0 iff pass。

`scripts/main.gd` 集成：$Player 摘除 player_stub → PlayerModel.build() 模型子节点；
InputBus.set_mode(RECON)；_process：InputBus held 态（+N 辅助开关 just()）或
YUKIKAZE_DEMO=1 脚本驱动（2s 拉杆后改平）→ FlightControl.tick → 模型 global_position/
basis + chase_camera.update → Camera3D position/basis/fov。headless --quit exit 0；
窗口演示截图（Vulkan）：喷气机模型可见、演示姿态与中立对照（地平线倾角/机体剪影姿态差）。

## P3-AI-1 — enemy AI state machine standalone port (DONE, 77/77 headless tests green)

**独立逻辑类；main.gd/场景集成属后续单元。** 行为契约测试（rng 注入确定化概率分支）。

- `scripts/ai/enemy_ai.gd` — aiUpdate（index.html 7522-7960）完整状态机 + 助手
  （turnToward 7070、aiPickFoe 7085、aiPatrolPoint 7093、aiAim 7116、aiSetState 7160、
  MNV_INFO 7166、aiStartManeuver 7183、aiChooseManeuver 7210、aiDropFlares 7499）1:1 移植。
  纯逻辑静态类；state/敌机实体 Dictionary 注入契约见文件头。**开火决策发射 fire_intents**
  （[{kind:"gun"|"msl"|"flare_ai", spawn:Dictionary}]——spawn 为上游 eBullets/missiles/热诱弹
  载荷形状；集成方推入 weapons state；weapons.gd 未动）。
- **状态转移图**（当前树常数实证）：
  ```
  PATROL ──aiPickFoe d<3200──────────────→ INTERCEPT
  INTERCEPT ──d<720∧d>200∧dotF>0.55──────→ HEAD_ON
  INTERCEPT ──d<700──────────────────────→ DOGFIGHT
  INTERCEPT ──stateT>10──────────────────→ RE_ENGAGE
  HEAD_ON ──stateT>rand(2,4)（每帧重掷）──→ DOGFIGHT
  MANEUVER ──prg≥1（有敌）───────────────→ RE_ENGAGE；（无敌）→ PATROL
  DOGFIGHT ──d>900───────────────────────→ INTERCEPT
  DOGFIGHT ──stateT>9────────────────────→ EGRESS
  导弹威胁（target===e ∧ d<1500 ∧ stateT>0.5 ∧ 非 manv/evade/ingress/egress）
    → 35% MANEUVER（防御桶）/ 65% EVADE（内联 break，mnvDur 1.2~2.0）
  EVADE ──mnvT>mnvDur（有敌）────────────→ RE_ENGAGE；（无敌）→ PATROL
  RE_ENGAGE ──d<2600∧dotF<−0.2───────────→ HEAD_ON
  RE_ENGAGE ──d<800──────────────────────→ DOGFIGHT
  RE_ENGAGE ──stateT>6───────────────────→ INTERCEPT
  EGRESS ──stateT>1.8∧hr≤4200（有敌）────→ RE_ENGAGE；（无敌）→ PATROL
  EGRESS ──stateT>1.8∧hr>4200────────────→ 回收（alive=false）
  任意态（非 ingress/manv/evade）──水平距玩家>4200──→ INGRESS（玩家前方 900~1600 重入）
  INGRESS ──near<2000²∨stateT>20─────────→ PATROL
  目标死亡/dying ──→ PATROL（非 ingress/manv 态）
  PEACEFUL 分支：只飞航线（ingress 点 lerp→玩家；near 后 2.2s 脱离加速 ≤430）
  ```
- **开火门**：机炮 state∈{head_on,dogfight,intercept} ∧ td<rangeMax（head_on 520/其余 460）
  ∧ fireT≤0 ∧ aimDot>aimMin（0.55/0.68）；fireT 重置 rand(0.45,1.1)×(1+0.8×effMask)。
  导弹 mslT≤0 ∧ td∈(250,600) ∧ aimDot>0.5 → mslT=rand(9,15)。散布 雷达站存活 0.014/0.02。
- **怪癖保留**：① 四元数 NaN 净化（任何非有限分量 → identity + ai_debug.nan）；
  ② **Godot 4.8 Quaternion xform 对非单位四元数打 ERROR 并返回有限回退（mask NaN）——
  three 传播 NaN**；移植在机头向量乘法前显式检查 q 有限性以恢复上游 fw-NaN 守卫行为
  （ai_debug.fw_bad）；③ head_on 驻留 rand(2,4) 每帧重掷；④ 水平回中 `if(false&&...)`
  停用（排查 NaN）1:1 保留；⑤ 撞地判坠毁 dying=0.8/alive 保持 true/提前 return；
  ⑥ 最小间距 <120 分离限速 45u/s 只横向/向上；⑦ 速度率限 升≤19.2dt/降≤10dt +
  clamp(240, fast?460:340)||300；⑧ JS `a||b` falsy 语义（_js_or_f）；⑨ aiAim 的 dy
  边界/地形修正顺序与 bank-to-turn 用修正后 dx/dz；⑩ 机动高度门槛互换规则逐字。
- **死代码标注**（当前树实证）：turnToward/AI_TURN=1.5 零调用（按规格移植并标注）；
  e.high 从未赋值（仅读，缺省 false=低空分支）；AI 导弹 life=4.5 从未递减（死字段）；
  反向飞行检测在本树实际不可触发（heading 每帧由 q 重算 → dotNV≡1；1:1 保留）。
- `tests/enemy_ai_test.gd` — 77/77 绿（exit 0）：(a) 巡逻 600 步稳定/零开火/位移/高度带 +
  探测门 3500 不触发/2000 触发；(b) intercept→head_on（d500 dotF1.0）/→dogfight（d400
  dotF0.484）/→re_engage（stateT>10）/死目标清零；(c) 机动高度门槛 5 例 + 选择桶
  （threat 0.1→barrel_roll/0.4→scissors；closing→high_yoyo；近距 0.1→low_yoyo/0.3→
  hook_turn/0.5→lag_roll；一般→snake）+ 三门（cd/state/无敌）+ head_on 流内机动触发 +
  head_on→dogfight 时序 3.98s（rand(2,4) 重掷怪癖实证）；(d) dogfight 出/入（d>900/
  stateT>9）+ egress→re_engage/远距回收 + re_engage 门；(e) 导弹威胁→evade（threatT 2.5
  + 热诱弹 intent）+ evade→re_engage（mnvDur）+ 咬尾标记 1.2 + 上游无低血触发（构造实证）；
  (f) NaN 注入→containment（nan/fw_bad 计数、速度有限、无死循环）；(g) 开火门全例
  （射程/射界/冷却/遮蔽减速 fireT∈[0.63,1.54]、rng0.5 确定性弹速 760、msl 形状/目标引用/
  冷却 12、shots 统计）。状态转移时序在输出打印存档。

平价测试命令（exit 0 当且仅当全过）：
`godot_console.exe --headless --path <godot dir> -s tests/enemy_ai_test.gd`

## P3-AI-2 — spawn systems / friendlies / DK / director / recon events standalone ports (DONE, 70/70 headless tests green)

**独立逻辑类；main.gd/场景集成属后续单元。** 单文件决定：五系统共享同一 state 注入契约
且互相调用（director→spawnIngress/spawnJAM/spawnAnomaly；updateFriendlies→enemy_ai.ai_update
+ updateDancingKnight；wingCmd 共享），拆分徒增契约重复。

- `scripts/ai/spawn_system.gd` — 上游锚点（当前树实证）：setWingCmd 6056（幂等；focus 选
  mslTarget、special/mimic 回退最近普通 JAM）、spawnFriendly 8015、updateFriendlies 8034
  （dying 倒数/DK 分派/僚机指令/evade fireT≥1.2 压制）、spawnDancingKnight 8092（dkCount≥2
  →null）、dkSummon 8119（二次按→leave）、updateDancingKnight 8144（3500² 目标选择 ew×0.35、
  follow 1500 丢目标、leave 5km/40s 消失、速度带 280~460、机头转向 min(1.8dt,0.06)、
  激光锥 cos4°=0.9976∧<1500、锁定 0.3s→脉冲 0.25s/冷却 2.5s、dps 24、Unit B5 beam+obj 清除）、
  spawnJAM 8309（**Unit-C y 契约**：尊重调用方 y、地形下限 +320、缺省 3000±150；机场净空
  <10km→10.5km 径向推；特殊 JAM 10km 净空→null；mimic rand<0.4）、spawnIngress 8349
  （±63° 扇形 1000~2200、编队 ±190、ey=max(terrain+150, 3000±150)、上限 MAX+8）、
  updateJAM 8390（foes=friendlies+player scratch 复用 B15-1、tutorial t>25 离场、dying 倒数、
  对玩家长锁导弹 lockT rand(30,60)/rand(50,90)、hostile<1∧p0.15→导弹 turn1.2/spd500/life26/
  boost0.3）、spawnAnomaly 9651、recon 事件 9692-9790（cd rand(18,30)/rand(25,45)/fail 8；
  门 MODE≠faf∧y>5000∧!banshee；highCount>4→null；A faf_flyby 3 机 peaceful/hp1e9
  fy clamp(6000,10600)；B unknown_mimic 1~2 架 my clamp(8000,10600)；C jam_probe 1~2 架
  y clamp(7000,10600) evHigh/probe/hp1e9；**dd>5200∨stateT>34 删除——Unit C 事件带保证
  10.5km 巡航存活**）、updateDirector 9964（jam cd rand(24,38)×0.8 雷达；类型 r>0.78∧t>90
  crystal/r>0.52 diamond/elite r<0.14@t>150；变体 ew r<0.16@t>60 唯一/swarm r<0.18@t>100
  3~4 架；超编 +4 退场；FAF cd rand(22,34)×(1+0.65 链路)；事件 cd rand(40,60) pick=eventN%3
  →anomaly/crystal 集群/女妖播报）。
- **fire_intents 接线**：update_jam/update_friendlies 分派 enemy_ai.ai_update 后把返回的
  gun/msl intents 推入 st.e_bullets/st.missiles（上游 aiUpdate 直推的等价接线）；
  flare_ai 池机制归集成方。DK 激光伤害走 weapons.gd kill_enemy/facility_hit_check（120dt
  光束可波及低空设施）。
- **死代码标注**：e.high 上游从未赋值（仅读，director 超编退场 !e.high 恒真）。
- `tests/spawn_test.gd` — 70/70 绿（exit 0）：(a) Unit-C y 契约全例（尊重 8000/缺省带
  2850-3150/下限抬升 320/高地形的 5320/友好机同契约/机场净空 10500/特殊 JAM 净空/软上限 14）；
  (b) 侦察事件 120 tick 巡航存活（dd>5200 不误触发）+ 远距删除判别 + endReconEvent cd≥25 +
  A 类 peaceful/ingress + high>4 门 + fail cd 8 + faf 模式门；(c) follow 编队带 600 步/
  focus 标记+dogfight 持久+幂等+free 清零+重选+special 回退最近普通 JAM/evade 分散/
  dying 清除 obj+beam；(d) DK 召唤字段/上限 2/二次按 leave/激光时序（lock 0.3s→fire→
  killEnemy 路径 combat_stats.kills=1）/beam 复用 newObjs=1/leave 清除/编队收敛；
  (e) 导演 600s 种子模拟（首刷 t≈0.017/faf t≈4.017/间隔 ≥23.9s/anomaly ≥1/全有限）+
  ew/swarm/默认 ingress 变体门直测 + ew 唯一性 + 高空分支隔离 + JAM 长锁导弹
  （形状/冷却/hostile 上限）；(f) 全生成态有限 + 300 步更新有限 + 弹体有限 +
  tutorial 离场/dying 倒数/非 jam 跳过。导演 600s 实测：jam 事件 2（cap 6 达顶后阻塞——
  无 enemy 更新时敌机不死亡，符合上游行为）、enemies 6/friendlies 6/anomalies 4。

平价测试命令（exit 0 当且仅当全过）：
`godot_console.exe --headless --path <godot dir> -s tests/spawn_test.gd`

## P3-integration — enemy/friendly manager + low-poly enemy models (DONE, 22/22 headless tests green)

**main.gd 接线属后续单元**（yuki-unity-probe mid-P2d 持有 main.gd——本 Node 独立可用，
集成时由 main.gd 实例化并驱动 tick）。

- `scripts/model/enemy_model.gd` — 低多边形敌机模型构建（index.html 4027-4230 移植）：
  tri/quad/loftSolid（六边形截面放样+noseTip/tailCap 封盖）/warpedBox（变形盒 6 quad）
  → buildDeltaGeo/buildDiamondGeo/buildCrystalGeo/buildFafGeo/buildAnomalyGeo 逐字 →
  枢轴居中 → normalizeModel(5,2.2,6)（逐轴 NaN 归零+跨度→s=min；bad→重建=computeVertexNormals
  等价）→ 阵营材质（MATS：jam 0x2a1a2e/jam2 0xa83232/jam3 0xd93870/faf 0x7f95a6/
  ew 0x3a2050+emissive——StandardMaterial3D，块面感由逐面法线几何，无 flatShading——r128 教训）
  → 描边线（EdgesGeometry(geo,30) 等价：焊接边+二面角>30°/边界边 → PRIMITIVE_LINES；
  上游不随 normalizeModel 缩放——原样）→ ew 干扰云（Sphere 9/12/8 α0.16）+故障环
  （参数化环面 7/0.35/6/20 α0.45 rotX90°——4.8 无 TorusMesh 依赖）。
  低多边形改配（documented）：faf/dk/mimic 上游用高多边形（createNormalSylph/Yukikaze clone）
  ——本移植统一低多边形 geo（dk=faf geo×0.32 暗色 0x1b1f27；mimic=delta geo 紫调 0x6e4a7e）。
- `scripts/game/enemy_manager.gd` — Node（combat_manager 模式沿用：_vid 池同步+回收）：
  持有 spawn_system 契约状态（attach_state() 可与 CombatManager 共享字典）；每帧
  update_jam（敌机 AI + fire_intents→st.e_bullets/missiles 接线）→ update_friendlies
  （僚机编队+DK 激光）→ update_director（生成节奏）→ 视觉同步（池化 Node3D，回收=
  visible false+回池；Unit B5：实体死亡→beam+obj 清除）。DK 激光束节点每架复用
  （可见性镜像上游 `laserT>0∧tgt∧tgt.alive` 块内规则——目标死亡即隐藏，laserT 停减
  为上游怪癖保留）。异常体动画（updateAnomalies 9667：旋转+浮动）。**惰性状态初始化**：
  -s headless 脚本 _init 期间 root 未入树 → add_child 的 _ready 不触发 → 每个公共入口
  _ensure_state()（否则 st.get("enemies",[]) 的 append 落在临时数组上——实体丢失，实证）。
  **世界回绕：跳过**（shiftWorld 需要 main.gd 的 player/camera/wrapState——纠缠；集成时
  由 main.gd 统一平移）。headless 安全：树外节点用 local position（global_position
  getter/setter 树外触发 "!is_inside_tree()" ERROR——_set_node_pos 分支处理）。
- `tests/enemy_manager_test.gd` — 22/22 绿（exit 0）：(a) 600s 种子模拟节点数跟踪状态数
  （100s/300s/600s 检查点 11/11、9/9、14/14——池回收守恒）；(b) 300 tick 有限性+
  AI 进展（patrol→intercept→head_on→maneuver→dogfight 观测）+fire_intents 入武器字典
  （形状 r10/life1.6/dmg2/faf false）+射程门隔离（d700 无弹/d350 有弹）；(c) 僚机节点
  跟踪+编队带 2500+DK 召唤→节点→激光束出现→击落→束隐藏（Unit B5 obj/beam 清除）；
  (d) dying 保节点/死亡回收/池复用。
- **模型清点**（nodes/meshes/tris/lines，测试输出存档）：delta 3/2/108/76、diamond 3/2/84/62、
  crystal 3/2/24/28、elite 3/2/108/76、faf 3/2/96/68、anomaly 3/2/36/54、
  ew 5/4/432/28（+云+环）、swarm 3/2/108/76、dk 3/2/96/68、mimic 3/2/108/76。

平价测试命令（exit 0 当且仅当全过）：
`godot_console.exe --headless --path <godot dir> -s tests/enemy_manager_test.gd`

## Layout

- `scripts/` — GDScript sources：input/（P1a：input_bus/mouse_look/touch_stick）、flight/
  （P1b：terrain/flight_model/flight_control/player_stub）、visual/（P2a-1 terrain_visual/sky_dome/
  sea_clouds + jet_flame 6becc23）、model/（player/enemy/awacs/b4/banshee/airfield_model +
  geometry_helpers）、camera/（chase_camera/photo_obs）、combat/（weapons/lock_system）、
  radio/（radio_bus/radio_audio）、hud/（hud_data/hud_panel/tactical_overlay）、audio/
  （sfx_synth/audio_bus）、ai/（enemy_ai/spawn_system）、world/（facilities/world_wrap）、
  recon/（pod_scan）、game/（combat_manager/enemy_manager/mission_flow/title_ui/integration_glue/
  faf_mode/banshee/env_events/world_texts/mouse_aim_law/anomaly_tutorial/low_spec）；main.gd 场景根
- `scenes/` — main.tscn（run/main_scene）+ 预览场景（hud/tactical/title）
- `tests/` — 47 个 `*_test.gd` + parity/（gen_ref2/3/4 + radio/hud/weapons/enemy_ref json）+ refs/
  （gen_ref.js + terrain/flight/meta json）
- `tools/` — perf_harness.gd/.tscn（W16a 测量仪器）
- `shaders/` — bloody_road.gdshader
- `.godot/` — engine cache, git-ignored；`build/` — APK 导出产物, git-ignored（3062120）
## P2b-U1 — RadioBus port (DONE, 6/6 headless tests green)

`scripts/radio/` — `radio_bus.gd`（index.html 内联脚本 #1 `createRadio` ~136-395 的 1:1 逻辑移植：
rows/queue/history/cooldown/pendingWarn 五态 + 内部 clock；`push` 冷却去重（同 `CALLSIGN|kind`
3.0s 内非 warn 丢弃、warn 延后且每 key 仅留最新）、`tick(dt)` 顺序 = 冷却到期 warn 补播 →
行老化（age≥life 起 fade 累加，fade≥FADE_OUT 移除）→ 队列晋升（rows<3 时 queue.shift）、
`enqueueNow` warn 打断末行非 warn（life=age）+ 超 MAX_ROWS 挤旧、MAX_ROWS=3 / MAX_QUEUE=8 /
MAX_HISTORY=5 / LIFE 3.5~5.0 / FADE_IN 0.18 / FADE_OUT 0.6 / ROW_ALPHA_STEP 0.28 常数全量保留。
纯逻辑：clock 由 `tick(dt)` 推进（dt 每调用钳制 0..0.25，与上游同），不接引擎时间；
beep 只发信号 `beep_requested(kind)`（dim 静默、muted 门控在发射点，等价上游 beep() 首行检查）；
`set_muted` 只暴露总线 mute——全局静音同步（上游 radio.muted 与主引擎联动）属调用方职责。
行 alpha 公式以 `row_alpha(m, slot)` 暴露供 UI 层复用（UI Control 不在本单元）。

`scripts/radio/radio_audio.gd` — 提示音**运行时 CPU 合成 PCM → AudioStreamWAV**（FORMAT_16_BITS、
44100Hz、mono、按 kind 缓存 + 4 路 AudioStreamPlayer 轮转）。选 WAV 烘焙而非 AudioStreamGenerator
回调：上游 WebAudio 参数可逐样本 1:1 还原——warn = 880Hz square ×2（t0 / t0+0.10，dur 0.06），
chat/info = 1320Hz sine（dur 0.05）；增益包络 setValueAtTime(0.0001) → linearRamp(0.05, +0.008s) →
exponentialRamp(0.0001, +dur)（指数段 v(t)=0.05·(0.0001/0.05)^((t−0.008)/(dur−0.008)) 与 WebAudio
同式），幅度 0.05 烘进样本、player volume_db=0 对应上游 gain 0.05 接主总线。Generator 路线在
headless/无声卡下依赖设备缓冲且 underrun 破坏确定性；烘焙为一次性纯函数，回放完全确定。

`tests/radio_test.gd` — 合成时钟测试（SceneTree `_init`+`quit` 形态，无渲染依赖）：
(a) 冷却去重（同 key spam → null 不入 history；同 callsign 异 kind 不受冷却）
(b) warn 优先/打断（末行非 warn → life=age；超 3 行挤最旧）
(c) 淡出 tick 边界 ±1 格（observed: life=4.995 → fade_start=5.000 → removed=5.550，tick=0.05）
(d) 延后 warn 补播（每 key 仅留最新；clock 3.1 补播入 history）
(e) 静音总线 0 beep；解除后 warn 发 beep、dim 静默
(f) 队列上限 8（12 连推后 shift 最旧）+ 行淡出后晋升
运行：`C:/pinoeer/tools/godot/godot_console.exe --headless --path <repo>/godot -s tests/radio_test.gd`
退出码全过 0。**测试注意**：tick 的 0.25 钳制是每调用语义——合成推进大时段须用 ≤0.25 步长序列
（首版测试用大 tick 全部停在冷却期内而误报）。

已知偏差（记录在案）：消息 `time` 字段上游为 `Date.now()`（仅记录、逻辑不消费），本移植用内部
clock 秒；`life` 随机源上游为无种子 `Math.random()`，本移植 `RandomNumberGenerator`（默认 randomize，
测试 `seed_rng` 固定）——逻辑语义不变，仅确定性可测。`--headless --import` 零告警；
input/terrain/flight/model/scene 既有测试全绿。

## P2b-U2 — HudData snapshot port (DONE, 10/10 headless assertions green)

`scripts/hud/hud_data.gd` — index.html `buildHUDData()`（5a6a60e-era ~11155-11310）的纯快照移植：
`HudData.build_hud_data(state: Dictionary) -> Dictionary`，无引擎/全局依赖，状态全注入（输入契约
见文件头）。镜像保留：warn 优先级（missile > lock > alt > none）+ 来袭导弹最近目标 brg/dist；
lock 块（dist/type 的 kind→FAC_KIND_NAME 派生、hpFrac、leadT=dist/900 前置点 lx/ly/lz）；
pod 块（fov/pitchDeg/scanFrac/scanning/tgtDist/tgtAltDiff/tgtType=scanLabel/mimic）；tgtCam 块
（**tgtCamTypeLabel 与 scanLabel 分别镜像**——前者作用于目标对象：special/mimic/kind/ai/type 分支序）；
radar 接触 rel() 旋转（o.dx=dz·fs−dx·fc, o.dz=dx·fs+dz·fc）、jamN 只计 ai='jam' 而 special 敌机
**双推**入 jam 接触（上游平价，测试 e7/e8 锁定）、glitch 假目标闪烁、interf 噪点抖动、facs/fakes
过滤、banZone 9000m、heading=fposmod(360−deg(yaw),360)、mslReady/flares 默认形态、engOff、
yuki/autorun/relay/link/wing/aiDbg/mimic 透传、**B2 契约**：`D.uplink` 字符串（'uploading'/'slow'/
'hold'/'done'/'idle'）与 `D.link` 对象（state/sig/node/dB4/dAwacs/lostT/jammed/b4Active）永不合并。

**池化决策（单一一致方案）**：逐族镜像上游池集合——rel() 接触池（static 按需增长、每调用重置游标、
原地 mutate）+ log 条目池 + 五单例（_msl_warn_s/_lock_ds/_pod_ds/_tgt_cam_s）；其余字典/数组每调用
新建。理由：Godot Dictionary 引用语义、Array 值语义（CoW），新建成本低于 JS 但主循环每帧一次仍持续
分配；plan §6 要求 mutate reused objects 而非 allocate；消费契约同上游=快照仅帧内消费（跨帧持有引用
会看到下一帧 mutate，与上游同险）。

记录在案的偏差：接触对象附加 range/bearing（船首相对）供 Godot UI 单位使用（dx/dz 平价不变）；
空状态 hpMax/shieldMax=0 守卫为 0（上游 NaN 直传）；`js_round=floor(v+0.5)` 平价 Math.round
（GDScript round 为 half-away）；log 过期条目（life≤0）快照层丢弃（上游保留隐形行由 draw 跳过）；
抖动 RNG 隔离为每调用新建（state.rng_seed 可种子化；无 jitter 状态天然确定）——上游共享 gameplay
rand 流（plan §6 RNG 耦合风险），追踪平价测试需据此调整。

`tests/hud_data_test.gd` — (a) 空状态零值形态 16 断言；(b) 5 合成敌机→5 接触，rel/range/bearing
手算核对 worst_delta=0.0 + dying/非活排除；(c) uplink 字符串 vs link 对象（B2）；(d) log 过滤
（world 跳过/过期丢弃/cap 3 新优先/life 钳制 1.7→1.0）；(e) 同输入两次 JSON 相同 + warn/lock/
pod/faf 形态。**GDScript 4.8 教训**：`String(float)` 构造不存在（用 str()）；`%` 格式化不支持
`%.3e`（"unsupported format character"）；`var x := <Variant 表达式>` 在 warning-as-error 下需显式类型。
运行：`godot_console.exe --headless --path <repo>/godot -s tests/hud_data_test.gd`。
既有套件全绿（input 6/6、terrain、flight、model、scene 3/3、radio、weapons 49/49、flight_control 5/5）；
`--headless --import` 零告警。

## P2c — combat integration into the flyable scene (DONE, scene_test 4/4, demo shot verified)

`scripts/game/combat_manager.gd`（Node）— 武器/锁定/无线电接入层：持有 weapons.gd 状态字典
（player 镜像自飞行状态 + enemies/facilities/弹体数组 + flare 池）；每帧读 InputBus
held/just（gun=Space 物理键、missile、flares/flares_alt、lock_cycle）驱动
Weapons.tick_gun/fire_missile/drop_flare/update_bullets/update_missiles/update_flares/
tick_ammo + LockSys.cycle_lock/update_lock；LockSys 锁定价门（lock_t≥0.5 且有目标→制导）。
表现层：池化 MeshInstance3D（tracer=拉伸盒+青自发光、missile=CylinderMesh 锥+橙自发光、
flare=小球+亮黄白自发光；预热线程 32/8/12，发射点生成、逐帧同步逻辑状态、过期回收）；
DUMMY 靶 = 静态敌人字典 + 紫自发光盒（默认玩家起点前方 3.5 km，YUKIKAZE_DUMMY_DIST 覆盖）；
RadioBus 实例（锁定/导弹/热诱弹播报，radio.tick 每帧）。

`scripts/main.gd`：实例化 CombatManager（_setup_combat）；YUKIKAZE_DEMO=2 脚本战斗序列
（平飞 → 枪爆 1.5-2.0s → Tab 锁定 2.8s → 导弹 3.0s → 热诱弹 3.15s → 保持待截图）；
DEMO=1 飞行演示保持。`tests/scene_test.gd` T4：combat manager 节点 + dummy + 池初始化 +
合成 fire→update 循环断言（gun=2 双门、missile=2 齐射、flare=2..3 簇、锁定命中 dummy、
池节点数=弹体数）。

**4.8 实证（8 组对照）**：3800 m 天空穹顶遮挡其外一切物体（5 km dummy 不可见、2 km 可见；
no_depth_test/transparency/sorting_offset 变体均无效；放大穹顶半径的 SphereMesh 替换块
则整块不渲染）。最终配置：穹顶保持 3800（天空外观不变）、dummy 默认 3.5 km（穹顶内）、
战斗材质保持普通不透明自发光。tracer 寿命 1.5 s × 1200 m/s = 1800 m < 3800 → 全程可见。

## P2b-U5 — HUD static panels + radio rows (DONE, 24/24 headless assertions green + windowed shot verified)

`scripts/hud/hud_panel.gd` — `HudPanel`（CanvasLayer+Control 根，逻辑/绘制分层）：
`transform(snapshot, bus)` 纯函数 = HudData 快照 → 显示结构（km/h=round(spd×3.6)、ALT 串、
HP/SHD 条比例钳 0..1、武器计数串、warn 优先级横幅（missile/lock/alt/none→红/红/琥珀/空）、
recon/faf 两套任务横幅文案（DATA/T-mm:ss/SCAN x/12 vs SCORE/KILLS/FAF·JAM）、航向 3 位补零、
通信日志 alpha=clamp(life,0,1)、无线电行 = bus.rows + `row_alpha`（slot=rows-1-i，0=最新在底））。
`_draw_content` 复刻 index.html drawTacticalHUD §1（TL 状态：segBar 12 段 HP/SHD+数值+AB/MIL+
MILITARY POWER/AFTERBURNER+G）、§2（km/h 与 ALT 垂直刻度带 6 格+指针三角+当前值）、§3（TR 武器：
GUN 热条 10 段+OVERHEAT 闪、MSL n/12+装填环、FLR n/128+连射冷却条、FREE FIRE）、§4（任务面板+
航向带 15° 格+90° 主格 N/E/S/W+警告闪）、§4b/4b2（YUKIKAZE 接管/全权面板）、§4c 右缘 RELAY/UPLINK/
B4、§4b3 tgtCam 遥测条、§6 通信日志 3 行、radio draw()（底板+1px 边框+角括号+逐行 alpha 梯度+
呼号 kind 色+正文 BODY_COLOR+fitText 截断）、§7a 准星（r14 圆+四刻线+r30 提前量圈）。
**Canvas2D→Godot 映射记录**：measureText→`Font.get_string_size`；segBar 上游即离散 n 段→步进 band
（逐段 draw_rect，无像素渐变）；radio"渐变"=上游逐行 alpha 堆叠（ROW_ALPHA_STEP×slot+淡入淡出乘子）；
arc→32 点 draw_polyline 近似；textBaseline=middle→y−size/2 近似；draw_string 实参序
`(font, pos, text, alignment, width, font_size, modulate)`（4.8 实证，ClassDB 核对）。
**活值记录**：_display 在 feed 时冻结，绘制层持有 bus 时按 bus.rows 实时重算 radio_rows +
`_process` 每帧 queue_redraw——上游 draw() 每帧重算 alpha 的等价物（首版截图因画布陈旧只显 1 行，
已修）。**bold 记录**：Godot 4 draw_string 无 bold 变体 → 呼号标签同尺寸常规字重近似。
**main.gd 集成延后**（yuki-unity-probe mid-P2c）：本单元独立场景 `scenes/hud_preview.tscn` +
`hud_preview.gd`（合成快照每 ~2s 循环 4 变体：巡航/导弹警告+上传/FAF+全权/高度警告+雪风规避；
YUKIKAZE_SHOT / YUKIKAZE_SHOT_FRAMES 钩子复刻 main.gd 模式，读而未改）。

**CJK 回退判定**：Windows 窗口模式截图验证——Godot 4 系统字体回退生效，全部中文文案
（侦察观测/自卫/自由开火/上传中/导弹接近/数据链上传确认/雷达出现不明回波/指挥中心/预警机/
来袭导弹两枚转向规避）渲染无豆腐块；headless Linux 无中文字体环境未验证（CI 截图不在本单元门禁）。
备用英文标签路径：环境变量 `YUKIKAZE_HUD_ASCII=1`（_ascii 标志保留，文案切换待后续单元）。

`tests/hud_panel_test.gd` — 变换层 24 断言：(a) 格式化（1152/10500/042 补零/7/12/128/128）
(b) 条比例钳制（1.4→1.0、−0.2→0.0、flareCd 0.6/0.3→0、装填环条件）(c) warn 优先级四态+
recon/faf 横幅文案 (d) 日志顺序+alpha 钳制+warn 透传 (e) 无线电行 alpha 数学 vs radio_bus 常数
（slot 梯度 0.72/1.0、淡入、淡出<1）(f) 节点构建+feed 无崩溃（_ready 首帧触发→首帧后断言）。
运行：`godot_console.exe --headless --path <repo>/godot -s tests/hud_panel_test.gd`。
窗口验证：`godot.exe --path godot res://scenes/hud_preview.tscn -- "YUKIKAZE_SHOT=<png>" "YUKIKAZE_SHOT_FRAMES=140"`
→ 面板齐全、CJK 无豆腐、无线电双行淡出梯度可见。既有套件全绿；`--headless --import` 零告警。

## P4-AUDIO — WebAudio synth port (DONE, audio_test 4/4 green)

`scripts/audio/sfx_synth.gd` — 纯逻辑合成参数表：`SFX_TABLE` 18 例（上游 sfx switch 13 例
shoot/shootE/hit/boom/bigboom/hurt/shield/pickup/warn/msl/scan/data/lock + 附属函数 5 例
msl_pulse/radio_beep/laser_hum/banshee_rumble/muffled_boom），toneAt 指数包络逐样本公式
（vol→0.0001 over dur，频率 f0→max(1,f1) over dur，TAIL 0.03 尾窗），noise 0.7s 缓冲
（播种 LCG，偏差记录：上游 Math.random），setMasterVol 语义 max(0,v)+ramp，
gain_to_db（0→-80dB），updateEngineSound 调制律纯函数（target 46+speed·0.05+ab·26；
平滑 min(1,dt·2)/min(1,dt·3)；gain 0.045+ab·0.03 门控 alive&&playing&&!photo&&!muted）。

`scripts/audio/audio_bus.gd` — Node：AudioStreamPlayer 轮转池 8 + 按案例缓存的
AudioStreamWAV 烘焙（FORMAT_16_BITS 44100 mono，radio_audio 同方案）；主增益链 = 每播放器
volume_db = gain_to_db(master_cur)（上游 masterGain 语义，ramp 0.4s 线性）；mute→-80dB；
引擎声 = 1s 循环锯齿波烘焙（含一阶低通 240Hz 近似）+ pitch_scale=freq/46 频率调制 +
volume_db 增益调制（偏差记录：上游实时振荡器 → 调制循环回放，调制律 1:1）。
本单元不接 main.gd（无所有权）——游戏循环调用 play/set_master_vol/set_muted/
update_engine/start_engine。

`tests/audio_test.gd` — (a) 18 例烘焙：有限 + 时长 ±10% + 峰值 ≤ Σ组件增益；
(b) 噪声同种子逐样本一致/异种子不同；(c) dB 映射 + ramp 收敛 + mute→-80dB + 恢复；
(d) 引擎律采样点 46/76/102 + 0.045/0.075/0 + 平滑收敛 + bus 状态收敛。
headless 帧率 >60fps：ramp 等待用 150 帧而非 40。

## P2b-U6 — Tactical HUD overlay: radar + world-anchored markers (DONE, 31/31 headless assertions green + windowed shot verified)

`scripts/hud/tactical_overlay.gd` — `TacticalOverlay`（CanvasLayer+Control 根，逻辑/绘制分层）。
纯变换静态函数（测试对象）：
- `to_screen(world, cam{pos,forward,right,up,fov}, vp_w, vp_h)`：d=world−pos；depth=dot(d,forward)；
  depth<1.0 → behind（上游 `_pv.z>−1` 同义）；ndc_x=dot(d,right)/depth/(tan(fov/2)·aspect)；
  ndc_y=dot(d,up)/depth/tan(fov/2)；screen=((ndc_x+1)/2·W,(1−ndc_y)/2·H)（上游 offX/offY=0）。
- `radar_xy(rel, yaw, rcx, rcy, rr=78, range=50000)`：上游 radarXY 原样（rel 坐标二次 yaw 旋转
  fx=dx·cos−dz·sin / fz=dx·sin+dz·cos；sc=rr/range；±(rr−4) 钳制；y 轴翻转）。
- `contact_style(kind)`：faF 青方块/jam 红方块/boss 琥珀菱形/fac 按 faction 红或青菱形/fake 空心三角/
  tgt 圆环；`jam_gate(D)`：门控 interf>0.25||glitch||emp>0||ewNear(0.45)，strength=max 公式同上游 §8；
  `vignette_alpha(hp,hurt)`：低 HP 稳态 (0.35−hp)/0.35×0.55 + hurt×0.55 钳 0..0.55（上游红晕外缘
  alpha 的纯函数化）；`kill_marks_active(t≤2)`；`scan_box_r(d)=clamp(3200/d×22,14,46)`。
绘制层复刻 §5/§5b/§8/§9 + drawHUD 世界锚定段：雷达方框/内半框/十字、双轴扫描线渐隐拖尾（8 段步进
band）、blip/设施菱形/假目标三角/锁定圆环、本机箭头、旁读数（FAF/JAM/SCAN/ALTΔ）、JAMMING/电子战/
BANSHEE 区标签、TERRAIN MASKING 条、僚机指令、SHOTS/HITS/KILLS、jam 雪花 26 条 + SIGNAL DEGRADED
乱码 + BLOOD ROAD、EMP 白闪、HIGH G、扫描框+标签、锁定菱形+LOCK 文本（干扰抖动）、击杀标记菱形+
KILL/HIT 淡出、浮动世界文字、红晕（径向渐变→10 级同心矩形 band）。
**记录**：`draw_string` 实参序同 U5；渐变→步进 band；arc→polyline；红晕 band 用 draw_rect 描边
（首版同心细圆观感错误已修）；TERRAIN MASKING segBar 首版漏画已补。

`scenes/tactical_preview.tscn` + `scripts/hud/tactical_preview.gd` — 独立预览：合成 HudData
（5 接触公转运动、1 锁定+1 扫描同目标、2 击杀标记、jam 0.6、ewNear、g=7.5、低 HP 红晕、mask 70%/AGL800）
+ 固定合成相机基（fov 67）；YUKIKAZE_SHOT/FRAMES 钩子复刻 main.gd（读而未改）。
**截图判定**：雷达+blip+扫描线+读数齐全；扫描框+LOCK 菱形+双标签同显；KILL/HIT 菱形+浮动文字；
红晕边缘 band；HIGH G//过载 7.5G；BLOOD ROAD+jam 雪花；CJK 全渲染无豆腐。已知几何平价瑕疵：
僚机指令行在 H=648 视口被裁（上游同坐标 rcy+rr+36 在更高视口才完整）。

`tests/tactical_overlay_test.gd` — (a) to_screen 手算（中心/上/右/背后/depth==1 边界/aspect）
(b) 7 种 contact_style (c) radar_xy 范围缩放+钳制+yaw (d) jam 门控六态 (e) 击杀过期过滤
(f) vignette 五态 (g) 节点构建+feed 无崩溃。运行同前套件形态。
既有套件全绿（含 scene_test 5/5）；`--headless --import` 零告警。

## P2d — HUD/audio integration + fog verdict (DONE, scene_test 5/5, shot verified)

`scripts/main.gd`：HudPanel（class_name，自身即 CanvasLayer，命名 HudLayer）每帧
`feed(HudData.build_hud_data(活值快照), combat.radio)`——spd/alt 取自飞行状态、HP/SHD 取自
combat st.player（主场景初始化 hp100/shield50 + 上游护盾缓回 2.2/s 与 hurtPlayer 同律
（dmg12 盾先 inv0.6，地形 guard 拉起跳变触发））、MSL/FLR 取自 combat st（tick_ammo 回充活值）、
comm 日志 = radio_bus 活行；_gLoad 按上游公式（1+|pit|·pitchRate·speed/55）。
audio_bus：主音量 0.8、start_engine + 每帧 update_engine（速度/AB 调制律 1:1）；
SFX 轮询触发：shoot（弹体增边沿，0.05s 节流）、msl（导弹增）、lock（锁定获取边沿）、
hurt（guard 拉起）、bigboom（敌 dying 边沿）、boom（hp 归零边沿）、M 键静音（InputBus mute）。
未能接线（记录）：msl_pulse（需敌方导弹 <2500——移植仅友弹）、banshee_rumble / laser_hum
（需 AI/生成单元敌机与友机激光——P3 接入后轮询补线）、flare 无上游 sfx 案例。
[整合修正：msl_pulse/banshee_rumble/laser_hum 已于 W8 4685285 接线（main.gd:106-120，
冷却 0.55/2.5/0.2）。]

**雾核对（verdict）**：上游 RECON 线性雾 `THREE.Fog(0x103f34, 12000, 65000)`
（index.html 11765 + 11864 setMode 赋值；FAF 6000/48000；初始 6000/30000）。
巡航 10.5 km 处上游 factor = max(0,(10500−12000)/53000) = **0.0**——上游地面无雾。
移植旧参数（指数 density 1e-4）在 10 km 给 ~65-100% → 均匀墨青即"全雾"假象 → **修正**：
density 1.2e-5（巡航 ~0.10）+ fog_height 20000 / height_density 1e-6（高度近平，上游线性雾
与高度无关）；指数律无法精确复现线性律（远端 65 km 处 ~0.54 vs 上游 1.0，记录偏差）。
NOSKY 对照截图证实修正后巡航地面可见（山脊起伏+顶点色）；SKY-on 截图 3.8 km 以外的均匀墨青
为**穹顶球遮罩**（P2c 八组对照实证，与雾参数无关——上游穹顶 depthWrite/depthTest false 纯背景，
移植穹顶遮其外物体；dummy 因此置于 3.5 km）。前后截图：shot_p2c_probe_final.png（旧雾全墨青）
vs shot_p2d.png / shot_p2d_nosky.png（HUD 活值 + 修正雾 + 地面可见）。

`tests/scene_test.gd` T5：HudLayer 存在 + 快照活值（spd>0）+ AudioBus 存在 + 引擎状态收敛
（102 Hz / 0.075）。窗口 DEMO=2 截图：HUD 全面板活值（HP100/SHD50/SPD1141km/h/ALT10500/
MSL4/12/FLR127/128/通讯日志三行 WSO 播报）叠加 3D 场景。

## P4-FACILITIES — ground facilities / SAM / airport CIWS port (DONE, 33/33 headless assertions green)

`scripts/world/facilities.gd` — `Facilities` 纯逻辑移植（index.html 现锚点：facHash ~941 /
FAC 常数 ~953-975 / userData 半径 ~1490-1505 / initFacilities ~1506 / afWrapD+afDistRect ~711-724 /
SAM ~1769-1816 / facilityHitCheck+destroyFacility+updateFacilities+updateFacBullets ~1817-1990 /
CIWS ~9327-9640）。纯逻辑 over 注入状态字典；视觉请求以数据发出（spin 角/muzzle fx/boom 参数/
flash/heat/radio 文本在事件字段；节点生成延后集成）。
- **设施注册**：FAC_PALETTE/FAC_BASIC/FAC_HP/FAC_KIND_NAME/FAC_SCALE 4.5/FAC_H 全量数据；
  `make_facility` 半径契约（scanRadius 3200/2400/1800/2000/1500、jamRadius 3500、threatRadius 2600、
  dataLinkRadius 4500）；`init_facilities` 9 座 hash 设施（facHash uint32 语义逐位复刻：
  (i×2654435761)&2³² → ^>>13 → ×1597334677&2³² → /100000）+ 机场足迹回避（afDistRect ≥300，
  矩形 [-350,850]×[-1850,1350]）+ 最小间距 500 + 机场 FAF 节点（comm@(300,780)/bunker@(-320,420)，
  confirmed=true）；y = terrain_height_at(x,z)。
- **SAM**：FAF 阵地 ×3（AF_SITE_OFFS，cd 1.0/1.7/2.4 错峰；10km；仅普通 JAM（排除 special/tutorial）；
  4 发 salvo（管位 (±17.33/27.68, ∓36/27) 形态、vy=504 垂直爬升、turn 2.2、life 16、sam 标记）；
  节奏 SAM_CD=4、空目标 cd=0.5。JAM 设施 facFireSam：2 发/次、fireCd rand(9,16)、玩家散布
  ±350/±(100..350)/±350、弹速 380、池上限 FAC_BULLET_MAX=80；update_fac_bullets：玩家溅射 130m
  （hurt 事件）、对普通 JAM 110m hp−12、≤0 非 special kill 事件。
- **CIWS**：`solve_lead_intercept` 逐行移植——二次方程 a=vt²−vb²、b=2·dp·tv、c=|dp|²；|a|<1e-6
  线性解 −c/b；判别式根取最小正根（>1e-4）；t≤0/>maxTOF/非有限 → null；4 次迭代重力补偿
  （pred=tp+tv·t+½g t²（仅 y）；nt=|pred−p0|/vb；|nt−t|<1e-4 break，否则 t 半阻尼平均）。
  `ciws_muzzle_world` 手动炮口（y+1.42s、z−1.28s、len 1.875s 沿 yaw/pitch）；
  `ciws_pick_target` 优先级：来袭导弹（hostile ≤4.5km，威胁=d/接近率）> banTargets 白名单
  （JAM 阵营、排除 banshee/mimic 未确认、10km 粗筛）最近 ≤5km；`update_ciws`：0.3s 节流选目标、
  实时位置/速度同步（ref 引用语义）、射程门 180..5000、炮塔限速率 2.6/1.6 rad/s（approach_angle
  最短角差）、实际炮管方向误差 <0.021 rad 才开火、点射 0.45s 连射/0.7s 停顿（fireCd 0.025 步进）、
  heat +0.012/发 钳 1.2、spinVel 平滑、状态机 SEARCH/TRACK/TRACK_NOSOLUTION/ENGAGE、
  radioCd 25s 首战通报。
- **伤害/摧毁**：facilityHitCheck（FAF 免误伤；中心 y+FAC_H×4.5×0.27、半径 32×4.5；hp−dmg、
  flash=0.1）；flash 线性衰减（Unit B 契约：flash−=dt）；hp≤0 → destroyFacility 事件
  （bunker 殉爆 320m 范围 hp−80+flash 0.15+kill 判定、JAM score+500、消息文本、shake 12）。
- **干扰塔 EW**：updateFacilities 末行 `player.jamming = anyJam`（JAM jammer 水平 4000m 内）——
  lock/上传降级系统消费的字段契约（测试 d 断言字段本身）。

`tests/facilities_test.gd` — (a) SAM 错峰 salvo 计数（4/8/4 窗口）、节奏静默、special/12km 静默、
salvo 弹道形态、facFireSam 走廊 130m 命中、2600m 外静默 (b) solveLeadIntercept 与手算二次根
**打印一致到 1e-9**（t=2.579447819 两态同值）、重力态 aim.y=½gt² + 迭代收敛 1e-4、背向 null、
点射 318 发 + 弹道走廊最小距离 0.09m (c) hp/flash 衰减/摧毁事件/殉爆范围/FAF 免误伤
(d) jamming 字段契约三态 (e) 布置 11 座 y==terrain、间距、足迹、机场节点、SAM 阵地。
运行同前套件形态。既有套件全绿（scene_test 6/6 为 P2d 现态）；`--headless --import` 零告警。
记录在案：上游 Math.random 共享流 → 本移植注入 RandomNumberGenerator（测试 seed 固定）；
CIWS 曳光弹池与 banshee 共享 banPool（上游同）→ 本单元 ciws_bullets 数组上限 1600 同语义。

## RECON-POD（侦察吊舱/扫描系统移植）

`scripts/recon/pod_scan.gd`（class_name PodScan，纯逻辑 RefCounted）+ `tests/pod_scan_test.gd`（13 组断言全绿）。
上游锚点（index.html）：pod 状态 5629、togglePod 5688-5698、FOV 键 5766-5770（±2 钳 24..45）/滚轮 11683-11685（±3）、
每帧 pan/tilt 5883-5884（yaw ±0.85 @0.6 rad/s；pitch -1.5..-0.55 @0.7 rad/s）、podRay/scanValue/scanLabel/updateScan
6260-6360、假回波 updateFakeEchoes ~6013-6075、yuki 解耦指向 6646-6672。

### 扫描规则（1:1 移植）
- 吊舱开：锥 = podRay（机体航向 + pod.yaw，俯仰 pod.pitch），细锥 **±10°**（dot ≥ 0.985）、距离 **≤12000 m**；
  候选 = 敌机（alive 且 dying≤0）/友军/异常/女妖/背景女妖/天象锚点，评分 `s = d/(0.5+dot)` 取最小。
- 吊舱关：机体前向锥 dot ≥ 0.90、距离 ≤ 2800 m（SCAN_RANGE/SCAN_DOT）。
- 确认：同目标连续覆盖累积 `scan_t`，**≥2.0 s** 出 intel 事件：score += scanValue(type)
  （faf 150 / JAM 机体 300 / elite 700 / anomaly 800 / special 1200 / banshee 2000 / road 600 / 其余 100）；
  数据缓存 dataBuf += value/12（上限 100，溢出计入 dataLost）；非 faf 目标 jamAdapt += 3；scanDone++。
- 中断：换目标/出锥/死亡 → scan_t 归零（事件 target_switch / scan_clear 作数据发出）。
- 拟态：mimic 目标 1.2 s 内 mimicState=unknown，≥1.2 s 确认 jam/faf（jamAdapt +6/+2，radio 事件）。
- 控制逻辑：toggle_pod（on/cam 同步、重置 yaw0/pitch-1.25/fov28）、pan_tilt、zoom_key(±2)、
  zoom_wheel(±3)、auto_aim（yuki 解耦指向钳制）——INPUT action 已移植，本模块只消费其数值。
- 假回波（扫描相关，随吊舱移植）：jamAdapt>25 时按 28-55 s 冷却生成 1-2 个假回波（3-6.5 km）；
  吊舱锥内 1.2 s 确认（+80 分）；<900 m 自消散；8-15 s 寿命。seed_rng() 注入确定性。

### 事件形状（数据接口）
update_scan/update_fake_echoes 返回事件数组：`intel{type,value,label,buf_add,overflow,jam_adapt_add,
score_add,target_id,world_text,radio{callsign,text,kind},text3d_pos}`、`mimic_confirm`、`target_switch`、
`scan_clear`、`fake_echo_spawn/revealed/dissipated`——字段名对齐上游副作用（score/dataBuf/radio/addText）。

### 运行
`C:\pinoeer\tools\godot\godot_console.exe --headless --path <godot dir> -s tests/pod_scan_test.gd`（exit 0 iff 全过）。
新增 class_name 后需先 `--headless --path . --import` 刷新全局类缓存，否则测试脚本报 Identifier 未声明。

## P2e — dome depth fix + U6 tactical overlay (DONE, scene_test 6/6, shots verified)

**穹顶深度修正**：上游 skyDome = 纯背景（BackSide + depthWrite/depthTest false + renderOrder -10）。
4.8 实证两要点：① ShaderMaterial 继承 Material 而非 BaseMaterial3D——无 no_depth_test/
depth_draw_mode 属性（深度写关只能走 shader render_mode depth_draw_never，bloody_road.gdshader 内）；
② 3800 m 穹顶面落在巡航可见地面带（13-22 km）之前 → 参与深度交互即全遮（sorting_offset ±2000
对照均无效——遮挡是几何半径问题而非排序/深度标志）。**修正**：DOME_RADIUS 3800→45000
（> 可见几何带；fog 远端前地形已重雾），半径对照实验 3800 遮 / 30000 显 / 45000 显（截图实证）；
sorting_offset -2000 先绘 + depth_draw_never 保留。YUKIKAZE_DOME_R 调试参数保留。

**U6 战术覆盖层**：TacticalOverlay（class_name，自身即 CanvasLayer，命名 TacticalOverlayLayer）
每帧 feed(HudData 活值快照, extras)，extras = {vp_w, vp_h, cam:{pos/forward/right/up/fov 取自
Camera3D global_basis}, player, lock_target=msl_target, scan_target=enemies[0], kill_marks, world_texts}。
截图实证：雷达方框+扫描线+blip+侧读数（FAF/JAM/SCAN/ALTΔ）、TERRAIN MASKING/AGL 条、
世界锚定扫描框+「目标 DIST/ΔH」标签、锁定后 LOCK 菱形+「LOCK FAF x.x km」。

**enemy_manager.gd 未落地**（scripts/ai/ 现有 enemy_ai.gd + spawn_system.gd，P3-AI-2 @6f40f36；
git log -4 无 enemy_manager 提交）→ DEMO=3 与敌机接线 **deferred**，待 yuki-audit P3-integration。
[整合修正：已落地 ada5483 并于 P5 接线（main.gd:189-196）；DEMO=3 活。]

`tests/scene_test.gd` T6：穹顶 sorting_offset<0（先绘）+ shader 源含 depth_draw_never（深度写关）
+ 半径 ≥30000（遮挡修正）+ TacticalOverlayLayer 存在且收到相机基（cam.forward/fov）。

## FAF 模式移植（scripts/game/faf_mode.gd，P5-FAF）

纯逻辑移植 index.html 现锚点（@1ded2c9）：常数 11755-11776 / fafEnter 11790 / fafRestore 11860 /
updateFafFlight 11915-12040 / fafAutoLock 12042-12070 / fafRespawn 12075 / updateFafWorld 12111-12160。

- **faf_enter/faf_restore**：进模式＝跑道滑跑态（AF_X/AF_Z+650、grounded、eng_on=false、inv 2.0、
  msl 12/flare 128、cam near0.8/far100000、雾 6000/48000、spawnGrace 3.0、2 JAM+2 友军+ingress 3/2）；
  退模式＝幂等恢复（cam far=60000 平价 Unit E、雾 12000/65000、y 10500/speed 320、锁/杆/键清空）。
- **apply_mouse_look**：消费 mouse_look.gd 的 apply_look（sens 钳制 0.5..2.5 + invert Y），再乘
  MOUSE_SENS_X/Y × clamp(cam_fov/67,0.5,1) 累加 mstick 冲量（上游 mousemove 同构：rx+=mx·MX·g、
  ry−=my·MY·g，invert 由 apply_look 的 y_dir 承担，不二次翻转）。
- **update_faf_flight**：虚拟杆停杆保持 STICK_HOLD_T 后 exp(−dt/0.11) 回零 + k=min(1,dt·22) 平滑；
  键盘/摇杆语义键（held 字典：pitch/roll/yaw/ab/brake/fire/flare）→ _mPitch/_mRoll 一阶滞后
  （k=9/13）钳 MAX_PITCH_RATE 1.15 / MAX_ROLL_RATE 2.9；localRot QX/QZ + QY 偏航（FL.yawRate）；
  Bank-to-Turn 世界 up 轴协调偏航 right.y·0.7·(1−0.4|pit|) 左乘；无输入 0.8s 缓回平；
  _gLoad=1+|mPitch|·speed/55；quat 守 0.9..1.1；停机+Shift 发动机启动；_thr 杆 dt/0.3 平滑；
  integrate_flight_speed(smKey faf, floor V_MIN/V_MIN_GROUND, extraDrag 3|mP|/1.15+brake6, grav −f.y·9.8)；
  抬轮 f.y>0.12&&speed>170；撞地 y<gh+4 → hp0+respawnT 2.2；spawnGrace 后 altWarn y<gh+420 &&
  vy<−10 紧急拉起 QX 0.65·urg·dt；机炮 cd0.05、热诱 3.5s/发、导弹 7s/发。
- **faf_auto_lock**：手动锁保活（msl_target===manual_lock 仅活检）；候选＝alive∧dying≤0∧ai==="jam"∧
  d≤3500∧dot(f,d̂)≥0.86 取最近；best===msl_target → lockT=min(2,lockT+dt)；否则换锁 lockT=0；
  死/超 4200 释放。
- **update_faf_world**：faf.t 累加 + 机场雷达自转请求（af_radar_spin += dt·1.15）；sam_sites/ciws 走
  world/facilities 已提交契约；坠毁→respawnT 递减→faf_respawn（@af_y+150、180、inv2.5、弹药重置、
  spawnGrace 3.0）；dbg 0.5s 节流；自动锁定 + spawn_system faf 分支（update_friendlies/update_jam/
  update_director）；fac_bullets 走 facilities.update_fac_bullets。视觉/音频以事件数据发出（text/radio/
  sfx/visibility/spawned），节点生成延后集成层。
- **tests/faf_mode_test.gd**（headless，退出码 0/1）：(a) enter/restore 往返（cam.far 100000→60000、
  雾、出生点、幂等）；(b) 鼠标手算冲量（sens1.5+invert → drx 0.315/ry +0.63；sens 9 钳 2.5；fov 比率 0.5）；
  (c) 巡航收敛 ≈sqrt(THRUST_MIL/DRAG_K)≈300 + 满杆角速度 ≤1.15/≤2.9；(d) 锁定爬坡/背向/超距/手动锁保活/死亡释放；
  (e) 撞地→2.2s 重生循环 + 宽限/弹药重置；(f) 种子确定性（同种子快照一致、异种子不同）。
  隔离注意：FlightModel 静态油门平滑态需 reset_statics()（c/f 测试内调用）。

## TITLE / MISSION-FLOW port (DONE, mission_flow_test 5/5, title shot verified)

`scripts/game/mission_flow.gd` — 纯逻辑状态机（menu/playing/paused/over）+ Unit F 清理集
reset_game（dataBuf/dataLost/upState/jamAdapt/jamLvl/jamInterf/jamGlitch/wingCmd/
manualLockTgt/pod/FL.assist/yuki 全字段/autorun 全字段/fakeEchoes/link 全字段+lastLinkState/
relay(siegeCd 55)/envI(roadDist 99999/empCd 50)/player.ab/brake/rescueT/photoCam/obsCam/
hudVisible=gameOpts.hud + 实体数组清空 + bgBanshee/bansheeRef/bossRef/mslTarget/lockT/
player.scan*/director/jamSpawnCd；保留项 jamInterfCd/fakeEchoCd/upGain/flareN 按上游注释）。
start_game(state, mode, banshee)：recon/banshee → startGame 路径（spawns/banner/text/tutorial
事件 + player 初值 (0,10500,0)/speed 320/hp 100/shield 50/msl 12/inv 1.0/v(0,0,-120)/
missionT 480|360）；faf → fafRestore/fafEnter 事件路径。end_game（state 门 + 结算文案 +
best）；to_menu；toggle_pause（setMasterVol vol×0.25|vol ramp 0.3 + exit_pointer_lock 事件）。
事件以数据发出（state["events"]：spawn/banner/text/set_master_vol/exit_pointer_lock/
screen/mode/radio_reset/tutorial/restore_cam）。diffMul 0.7/1.35/1.0 + shieldRegenMul
1.7/0.5/1.0（上游消费点在战斗/飞行单元接线——记录）。

`scripts/game/title_ui.gd` — Control 标题屏：3 模式按钮（雪风侦察模式（10000m+）→
mode_start("recon",false)；FAF 空战模式（低空）→ ("faf",false)；女妖观测 BANSHEE →
("recon",true) = 上游 setMode('recon',true)）+ 选项（sens 0.5-2.5 step 0.1 / vol 0-1 step
0.05 / 难度 简单-普通-困难 / HUD / 反转Y）+ ConfigFile user://yukikaze_opts.cfg 持久化
（镜像 localStorage inkraid_opts 键；sens 载入钳制 0.5..2.5 = 上游 5605 同律）。CJK =
主题默认字体系统回退（U5 实证）。独立预览：YUKIKAZE_SHOT/FRAMES → 截图 quit(0)。
`scenes/title_preview.tscn` —  standalone 预览（main.gd 集成接线 deferred 至最终集成单元）。

`tests/mission_flow_test.gd` 5/5：(a) 全循环+每转移事件+over 门不重入；(b) 脏状态→清理集全清；
(c) ConfigFile 往返+钳制+bogus diff 回退；(d) 难度乘数；(e) recon/faf/banshee 路由+按钮等价。
窗口截图 shot_title.png 实证：3 CJK 按钮+选项滑杆/选择/开关 CJK 正常渲染，且选项值 =
测试写入的 ConfigFile 值（sens 1.3/vol 0.45/困难）——持久化活值生效。

**套件状态**：17/18 绿（含本单元 mission_flow_test）；enemy_manager_test（3 asserts）、
banshee_test（parse error）、faf_mode_test 为兄弟单元未提交 WIP（git ?? 未跟踪；yuki-audit
mid-P3 / yuki-setup mid-Banshee / yuki-input mid-FAF）——非本单元引入。
[整合修正：历史计数；当前 38/38 绿（见当前状态块）。]

## BANSHEE（巨型空中母舰 / 部位破坏 / 防御炮塔）

`scripts/game/banshee.gd`（class_name BansheeSystem，纯逻辑 RefCounted）+ `tests/banshee_test.gd`（全绿）。
上游锚点（index.html）：BAN_WING/BAN_ENGINES 4225-4231、BAN_PARTS/BAN_TURRETS 5441-5470、bansheeHit 8984-8995、
spawnBanshee 8996-9014、bansheeFlak 9015-9030、updateBanshee 9031-9078、finishBanshee 9079-9088、
spawnBg/updateBgBanshee 9089-9120、updateBansheeEnv 9139-9176、banPool/CIWS/AAM 9192-9294、updateBanBullets 9295-9320、
killEnemy banshee 分支 8546-8549、announce 横幅 11517-11518。

### 部位清单（36 部位 + 6 炮塔）
- 发动机 ×8：r250 cat2（±5400/±8300/±4950/±7650 偏移）。
- 船体球 ×3：r520/r560/r540 cat1；核心 ×1：r330 cat3；尾段 ×2：r620/r660 cat1。
- 机翼 ×22：upper 4 停 ×± r700、lower 4 停 ×± r600、mid 3 停 ×± r550（y/z 沿翼展线性插值，上游公式 1:1）。
- 炮塔 ×6（BAN_TURRETS ±400/±620/±3400/-1200）。
- 命中球 = 部位偏移 ×1.5 + 半径 ×1.5 + 12，外层 hull 球 14500（上游 bansheeHit 同门）；
  外翼梢 8 个（upper 9500/12500、lower 10200、mid 7800 各 ±）×1.5 超 hull 球 → 物理不可命中（移植事实，非缺陷）。
- 部位 hp/destroyed 为移植设计：part.hp = 60×cat；命中伤害 = base_dmg×cat（机炮 1 / 导弹 30，对齐上游倍率）。
- 结束条件：整船 hp ≤ 0 或全部"可达部位"destroyed → dying 3.2s（上游 killEnemy）→ finish（score+9000、shake18、flash0.7）。

### 行为移植
- 巡航律：55 m/s 沿 yaw=sin(t·0.045)·0.14；高度带 3800-4600（±14 m/s 回中）；地形 +320 避峰；hp<50% 冒烟 0.5s 节流。
- flak（对玩家）：射程 11000；lead = d/700·0.6；弹速 700 + 玩家速度·lead；散布 ±25；相位节奏 fireT 1.2/1.0/0.8
  （ratio >0.66/>0.33/else），ph3 每炮塔 3 弹、否则 2 弹。
- 女妖导弹：ph≥2、mslT 6.5/4.5、敌导弹 <4 时齐射 2（±900 侧挂、300 m/s、turn1.6、life7）。
- 自动防御（只打 JAM 阵营，含已确认 MIMIC 与 special，10km 粗筛；绝不打玩家/FAF）：CIWS 5km 短点射
  （0.45s 连射/0.7s 停顿、2400rpm=0.025s/发、炮口轮转 10、曳光池 banPool 上限 1600 池满 shift 复用）；
  AAM 5-10km 冷却 rand(4,7) 齐射 1-2、在飞 ≤8、转向 1.8/spd650/life15。
- 环境互动：航行灯闪（t%1.4<0.9）；ADIZ 提示 dp<9000（cd14）；JAM 距 4200 内拦截弹幕 5 发 420 m/s（cd rand18-30）；
  JAM 距 3200 内无线电（cd22）。
- 背景女妖：单次生成（0.21 缩放/关雾/自发光 0x2c414c）；42 m/s 巡航、4200m 高度、>30km 温和返航、sin 浮动；
  仅环境/防御互动，无对玩家战斗。
- announce：每次 spawn 恰一条 {kind:announce, text:"WARNING // 巨型空中航母 BANSHEE", duration:3}；update 不重发。

### 运行
`C:\pinoeer\tools\godot\godot_console.exe --headless --path <godot dir> -s tests/banshee_test.gd`（exit 0 iff 全过）。

## WORLD-WRAP（48 km 周期世界回绕）

`scripts/world/world_wrap.gd`（class_name WorldWrap，纯逻辑 RefCounted）+ `tests/world_wrap_test.gd`（全绿）。
上游锚点（index.html）：wrapState 10034、shiftWorld 10035-10066、wrapWorld 10068-10075（边界 ±T_L/2=±24000）、
T_L=48000 651、AF_X/AF_Z 711、fafRespawn 12084-12100、killMarks 寿命 8980、假回波移除 6064-6068。

### 随移类清单（shift_world 统一平移，事件 world_shifted 携带逐类计数 + 重定位机场坐标）
玩家+相机、enemies（含 type='dk' 的 Dancing Knight，光束为视觉节点随 obj 事件）、friendlies、
pBullets/eBullets、missiles（+trail 点）、flares、parts、texts（世界文本）、anomalies、
bansheeRef/bgBanshee/awacsEnt/b4Ent/roadAnchor、机场位置（重定位追踪器）、samSites、clouds/seaClouds、
banPool（x/z+扫掠 prev）、facilities/facBullets、ciwsEnts、fakeEchoes、killMarks。
**Unit-B3 审计修补注记**：texts 未定义-x 守卫（屏幕文本 addTextP 无 x，守卫防 NaN）与
"fafRespawn 使用重定位机场坐标（非裸 AF_X/AF_Z）"契约按审计图实现于本移植；
ciwsEnts/fakeEchoes/killMarks 随移亦按审计图增补——当前 index.html shiftWorld 尚未含后四者
（上游后续单位补），移植以审计图为准并在测试中锁定契约。

### 契约
- 边界：player.x/z 越 ±24000 → dx/dz = ∓48000 → 全类同帧平移（相对距离连续，HUD 距离调试 wrapState 记录）。
- 重生契约：faf_respawn 落 (airport.x, airport.z+650, max(airport.y+150, terrain+140))，airport 为随移追踪器。
- 过期清理 prune_expired：假回波 t>life/!alive 移除；killMarks t>2 移除（镜像上游移除规则）。
- 回绕后周期距离不变量：任意实体与玩家的 wrap 周期距离 ≤ 24000+margin（测试 (f) 锁定）。

### 运行
`C:\pinoeer\tools\godot\godot_console.exe --headless --path <godot dir> -s tests/world_wrap_test.gd`（exit 0 iff 全过）。

## P5 — FINAL INTEGRATION: 标题→模式选择→侦察可玩闭环 (DONE, scene_test 7/7, export proof)

**接线清单（WIRE = 本单元接入；DEFER = 记录在案）**
- WIRE：title_ui（boot 标题；mode_start → mission_flow.start_game → 建局）；mission_flow
  状态机事件消费（set_master_vol/exit_pointer_lock/screen）；flight_control + player_model +
  chase_camera（recon 相位每帧）；hud_panel + tactical_overlay（活值快照 + 相机基）；
  audio_bus（主增益/引擎调制/SFX 轮询触发）；radio_bus + radio_audio；combat_manager；
  **pod_scan（8b46f0a）**：pod_toggle/zoom just 事件 + 吊舱下 pan_tilt + update_scan 锥对
  活敌机 + intel 确认事件 → radio 播报 + demo4 截图时刻；**facilities（1ded2c9）**：
  init_facilities/init_sam_sites + update_sam_sites/update_facilities 每帧 + per-type
  primitive 视觉节点（radar/jammer/sam/comm/bunker 尺寸/阵营色）；**enemy_manager**
  （WIP 但测试绿 → 接线）：attach_state(combat.st) + set_player + tick 每帧（AI/生成/视觉）。
- WIRE（FAF）：faf_mode（c31e249 落地）：标题 FAF 按钮 → faf_enter + 每帧
  update_faf_world（glue 胶层相位开关）。
- DEFER：banshee（banshee.gd 兄弟 WIP → 标题按钮 "coming online" HUD 注记，偏差记录）；
  world-wrap（实体周期回绕——defer，记录）；spawnAwacs/spawnB4 视觉节点（defer，记录）。
  [整合修正：三项均已落地——banshee W7/W9 + 注记移除 5fe7f19（W17）；world-wrap W1 6965d9c；
  awacs/b4 视觉 W9 c9f193c。]
- 集成胶层 scripts/game/integration_glue.gd：会话子系统实例持有 + 每帧 tick 编排
  （pod/facilities/enemy_manager/faf）+ DEMO 脚本靶。

**DEMO 序列**：1=飞行、2=战斗、3=recon+敌机管理、**4=全环**：标题 1s → 脚本点 recon →
飞行 → 2.5s 吊舱开 + 地面脚本靶（吊舱俯仰钳制 -31°..-86° → 水平目标在锥外，实证）+
auto_aim 锥对准 → SCAN_TIME 2s 确认（intel 事件 → radio 播报 + 截图于确认时刻）→ quit。
DEMO=1/2/3 回归截图验证保持工作。

**4.8 实证（嵌入布局）**：Control 挂 Node3D/CanvasLayer 父级时锚点退化（size 0 →
子 PRESET_CENTER 挤左上 + 背景不覆盖）——从 main 侧（title_ui 只读）显式 TOP_LEFT 锚 +
视口尺寸 rect + size_changed 跟随修复；standalone title_preview.tscn 不受影响。

**EXPORT PROOF**：headless `--export-release "Windows Desktop"` → Temp/yukikaze.exe
**105,362,584 bytes**；导出 exe 窗口运行（360 帧 ≈ 6s）经自身 YUKIKAZE_SHOT 钩子捕获
标题屏（42,587 B PNG 与编辑器运行逐字节同尺寸）→ 导出闭环成立。

**套件**：21/21 绿（含兄弟 WIP 测试本轮转绿：banshee/faf_mode/enemy_manager）；
scene_test 7/7（T0 boot 标题 → mode_start recon → 子系统活值 + title→game 转换）；
headless --quit exit 0；--headless --import 零告警。

## W2 环境事件与救援计时（scripts/game/env_events.gd）

纯逻辑移植 index.html：updateEnv 7048-7063 / ROAD_DIR 6368-6369 / rescueT 5640,5785,5895 /
重置 5860,11493,11814 / envI 消费点 6099,6953,11181,11364 / assistLevel 5670-5681。

- **update_env(state, dt)**：roadDist = |pos.x·RD.z − pos.z·RD.x|（RD 归一仅 x/z，y 保留原值）；
  interf = 1 − smoothstep(1200, 4000, roadDist)（走廊：1200 内全干扰、4000 外无）；EMP 冷却循环
  （emp>0 递减；否则 empCd 递减，≤0 → empCd=rand(55,95)、emp=1.0、radio『AWACS 预警机』warn +
  sfx warn——以数据事件发出）。派生消费数据：link_jammed = interf>0.35 ∨ player.jamming（6953）、
  lock_rate_mul = 1−0.55·interf（6099）、hud_noise = interf·55（11181）、lock_jitter =
  interf>0.3 ? 1.2 : 0（11364）。
- **救援计时**：arm_rescue（上游 KeyR 且 playing → rescueT=1.2；非 playing 拒臂）；
  tick_rescue 每帧 rescueT−=dt 且发 assist 速率数据 4.0·dt（flight_control._assist_level 的
  rate 入参；min(1,rate) 钳制在消费侧）；跨零发 rescue_end 并置 0；disarm_rescue 无事件置 0
  （blur/换模式重置同律）。
- **tests/env_events_test.gd**（headless，退出码 0/1）：(a) 轴上 interf=1、2600m 垂距手算 0.5、
  4500m 0、派生数据手算、jamming 叠加 jammed；(b) EMP 冷却门控（emp 期间不重触发、cd 到期才
  第二波、cd 重置 [55,95]）；(c) 救援臂起/计数/跨零/解除/拒臂；(d) 种子确定性 200 tick 两遍一致。

## Ledger W1/W3/W4 — 世界回绕接线 / 击杀标记生产 / 护盾回复乘数 (DONE, scene_test 8/8)

**W1 world-wrap**：glue 持有 WorldWrap（world_wrap.gd @dbec950）实例；start_recon 补齐状态键
（kill_marks/parts/anomalies/fac_bullets/ciws_ents/clouds/sea_clouds/ban_pool/texts/camera/
airport 重定位追踪器/terrain_height_fn/sam_sites）；每帧 tick：kill mark 寿命推进 +
prune_expired（t>2，上游 8980）+ wrap_world（±T_L/2=±24000 判定 → 27 类平移：player/camera/
13 实体数组/missiles+trail/texts-with-x/单例/airport/clouds/sea_clouds/ban_pool）+
world_shifted 事件平移视觉节点（设施 mi 节点 + 云海 Sprite3D 经 register_visual 注册；
enemy_manager 池节点经 vid 同步自动跟随平移后实体）。玩家 hp≤0 边沿 → 2s 后
glue.faf_respawn() → WorldWrap.faf_respawn 契约：落于**重定位后**机场坐标 + RESPAWN_Z_OFF
650 / Y_OFF 150 / 地形下限 140（Unit-B3 审计契约）。scene_test T8：合成穿越 x=24500 →
world_shifted + player x=-23500 + faf_respawn 于机场 (x, z+650)。

**W3 kill-mark producer**：glue._produce_kill_marks——敌 dying 边沿（_pdy 内部字段，
Dictionary 键按内容哈希不可作引用键实证）→ {label KILL}；设施 alive true→false 边沿
（_palive）→ {label HIT}；main 的 tactical_overlay extras 由常量 [] 改为活数组
combat_st["kill_marks"] → overlay KILL/HIT 菱形可见（kill_marks_active t>2 过期）。

**W4 shield-regen multiplier**：main._regen_shield 裸 2.2·dt → ×MissionFlow.shield_regen_mul
（easy 1.7 / hard 0.5 / normal 1.0，上游 5869）；难度活值经 title opts_changed → _mf_state。

**验证**：scene_test 8/8（T8 新增）；23/23 套件绿；headless --quit exit 0；
--headless --import 零告警；DEMO=2 回归截图与基线一致（shot_w123_demo2.png）。

## PHOTO/OBS/TARGET-CAM（W6·G4 相机行为）

`scripts/camera/photo_obs.gd`（class_name PhotoObs，纯逻辑 RefCounted）+ `tests/photo_obs_test.gd`（全绿）。
上游锚点（index.html）：photoCam 10080/10090-10097、obsCam 10081/10099-10118、tgtCam 10121-10160、
updateTgtCam 10176-10216、updateSpecialCam 10231-10252、screenshotDownload/KeyK 10218-10230/5713、
camClearOther/restoreCam 10083-10089、updateCamera 优先级 10253-10255。接线（main.gd 拥有者）后续消费事件。

### 律法摘要
- 拍照（P）：环绕 ang += 0.22·dt；相机 = 玩家 + (sin·90, 22, cos·90)；lookAt 玩家+(0,6,0)；FOV→50 平滑 dt×4；
  进入时 ang 由当前相机方位角初始化（atan2），camClearOther 清 fafLook/fafZoom/podCam/全部 held 键；退出 restoreCam（FOV=62）。
- 观察（O）：目标优先级 锁定 msL(非 fake) > specialJam > banshee > bgBanshee（无目标则不入模式）；
  camR = 80 + min(140, d×0.08)，d=水平距离；相机 = 目标 + (sin(gtime·0.14)·camR, 34, cos(gtime·0.14)·camR)；lookAt 目标；FOV→46；目标死→退出+restore。
- 追踪（T）：目标 = 锁定(alive∧dying≤0) > 前方锥内最近（d≤45000、dot≥0.5、s=d/(0.5+dot) 最小）；
  blend += (1−blend)·min(1,dt·5)；FOV：dist>8000 时 clamp(45−(dist−8000)/27000·25, 20, 45) 否则 45，平滑 dt×3；
  zoomK = 45/max(18,fov)；锚点 = 玩家 −f·90·zoomK + r·60·zoomK、y+28·zoomK；位置 lerp k=min(1,dt·4)；
  防穿模：相对玩家 ≥40、离地 ≥15（terrain_height_fn 注入）；朝向 slerp dt×6（相机 -Z 约定四元数）；
  目标死→切下一个（blend 归零，同 tick 重新起算）或平滑退出；dist>45000→退出。
- 互斥/优先级：updateTgtCam > photo > obs > 追尾（updateCamera 首行）；任一 toggle 互斥关其他；
  进入拍照/观察清 fafLook/fafZoom/podCam/keys；退出 restoreCam。
- KeyK（拍照态、非 repeat、playing）→ screenshot_request 事件（png）+ 文本/sfx 事件（上游截图下载为数据事件，接线方消费）。

### 运行
`C:\pinoeer\tools\godot\godot_console.exe --headless --path <godot dir> -s tests/photo_obs_test.gd`（exit 0 iff 全过）。

## P5 deferred visual：AWACS / B4 模型（scripts/model/awacs_model.gd + b4_model.gd）

- **awacs_model.gd**（createSciFiAWACS index.html 4357-4676 当前锚点；PAL 4234-4243；loftZ/
  loftSections/nacelleGeo/fixWinding 4247-4356）：Node3D 块面桶构建（GeometryHelpers.build_bucket_mesh
  逐面法线；StandardMaterial3D Lambert≈roughness1/metallic0；glow 键 UNSHADED）。上游节点名逐字保留：
  机身 fuselage/belly/spine、双翼 L/R（blade+pod+light）、双尾撑 boom L/R（shell+core+glow）、
  双垂尾 L/R（fin+edge+light）、四推进舱 engine_0..3（cowl+nozzle+core+glow）、腹鳍 ×2、
  雷达组 awacs_radar_main（y=3.17,z=−4.0）内含 **radarSpin 子组**（lens 5 环×8+顶盖 + teal 环带 ×3）、
  雷达基座桅杆、腹舱吊舱、数据链刀状天线、灯点 ×4。旋转律常数 RADAR_SPIN_RATE=0.5 rad/s
  （上游 6852 rotation.y += 0.5·dt）；集成侧对 awacs_radar_main 或 radarSpin 施加等价。
  多色段每色一个合并网格（命名 <段>_<颜色>）；单色段保留上游网格名。
- **b4_model.gd**（spawnB4 6874-6894）：PlayerModel.build_player_obj()（normalize 5/2.2/6 同律）+
  白色识别面（albedo r,g,b>0.6）交替改琥珀 0xe6b830/青绿 0x58d6c2（per-mesh 克隆经 surface override，
  上游 o.material.clone() 同律）+ B4 标签。**偏差记录**：① 标签用 Label3D 替代 canvas sprite
  （billboard/字体栅格化延后集成）；② 尾焰 deferred——Godot 树无 flame 模块（attachJetFlame 等价物
  待集成单元）。[整合修正：① FIXED 3b084da（Sprite3D+ImageTexture）；② flame 模块 6becc23 +
  W9 接线——见偏差索引 D9a/D9b。]
- **tests/awacs_model_test.gd**（headless，退出码 0/1）：(a) 23 个上游节点名存在且网格三角形 >0
  （实测 48 网格/2372 三角形）；(b) radome 独立网格在脊背顶 2.23 之上（radar y=3.17）；
  (c) 全部 Node3D origin+basis 有限；(d) b4 网格 >0、变换有限、条纹改色 10 面、标签存在；
  (e) radarSpin 为 radar main 子组、rotation.y 可旋转、复位一致、速率常数 0.5。

## P3-banshee — 女妖视觉模型移植（scripts/model/banshee_model.gd）

- **banshee_model.gd**（createBansheeVisual index.html 4676-5441 当前锚点；BAN_PARTS 6313-6335；
  buildBansheeObj 5429-5439 语义）：铁灰 X 形舰体母舰 Node3D 块面桶构建。上游结构 1:1：
  材质桶 structBuckets/lightBuckets → mergeBuckets 按材质合并 + clampPositions（NaN 归零 +
  ENVELOPE {±90, −15..35, ±65} 钳制）+ 逐面法线（build_bucket_mesh，无 flatShading——r128 教训）。
  矩阵栈 withMatrix/withBend + add()（bend 先于矩阵；det<0 镜像逐三角交换 b/c）；
  loftGeometry 固定计数放样（截面面积符号修正 + 首尾封盖 + fixWinding 有符号体积<0 全翻转）；
  box/cyl/lightBox（八面体）/octPoly/rectPoly/wingPoly/rootPoly/offsetPoly/nacelle 环面
  （three TorusGeometry 约定：u 主环 XY、v 管截面、孔沿 Z）。
  8 构建段：1 中央舰体（9 站放样+侧板+甲板）、2 上层甲板/舰岛（bz=−2）/双前 boom（9 站×2 侧
  +offsetPoly+甲板缘）/过渡、3 机库壁（±1 i<6 箱+桁架+斜撑）/横梁 z[0..40]/气缸组
  （metal r0.42 长 32 ±(7.6+i·1.4)；starboard/port 侧挂 bank）、4 下甲板（midSpec 6 站）/
  龙骨（keelSpec 6 站+metal 脊）/吊舱 ×6×2 侧/侧撑+腹机械（2 大 cyl + 4 悬垂传感器/侧 +
  5 中央斜撑 + 舰尾箱）、5 引擎组（hullDark 环面舱 ±7.4 + 4 主引擎 x[−9.4,−5.4,5.4,9.4]
  y−1 z47 + 环面环 torus(2.05,0.3,6,12)@z49.1 + 2 侧引擎 ±11.2 y−5 z40.5 + torus(1.5,0.24,6,10)
  @z42.3 + 整流罩）、6 X 形臂 ×4（placeArm：上对 −35°/y8.5/xScale1.06/chord0.85/fingers1.0，
  下对 10°/y−5.5/xScale1.18/zOff36/bend−70/chord1.05/fingers0.85，镜像；臂=loft 2  rect+
  指节 claw_finger）+ 侧刃 ×2（镜像）、7 细节件（LCG 种子 1234567——JS float64 语义复现：
  s·1103515245+12345 mod 2^31 fmod 路径；18 迭代箱体+圆柱）+ 航行灯（cool/warm lightBox）、
  8 合并 + 钳制。BANSHEE_VIS_SCALE=154.39 根缩放。
- **buildBansheeObj 语义**：外层 Node3D "BansheeObj"（rotation order YXZ=4，update/sync 设
  位置/欧拉角）+ 内层 "inner"（rotation.y=π 机头 +Z 敌机 lookAt 约定 + scale 154.39——上游
  inner=visual.clone() 携带缩放）+ 共享网格资源克隆（网格/材质不重复构建）。
- **debug 标记**（with_markers=true）：BAN_PARTS 36 命中球（8 引擎 r250 + 6 要害 + 22 翼停点）
  每部位一个 SphereMesh 标记节点（UNSHADED alpha 0.12），挂外层未缩放组，位置=原始部位偏移。
  **差异记录（已修复）**：[0,−1200] 要害部位上游 index.html 6317 oy=500，banshee.gd 初版移植
  误写 oy=300（与尾部 [0,300,±5000] 混淆）——部位表对齐单元已将 banshee.gd 与本标记表同步校正
  为 500。全表逐字段核对（BAN_WING 9 字段、BAN_ENGINES 24 字段、6 船体球、核心舱、2 尾、
  WING_STOPS 3 组停点+插值公式、BAN_TURRETS 18 字段）与上游一致，无其他差异。
- **实测清点**（headless）：11 材质网格/12 节点/12388 三角形；段三角 hull 2616、deck 4608、
  nacelles 1440、wings 3096、tail 80、greebles 548；模型 bbox (168.4, 31.9, 118.4) ⊂ ENVELOPE
  (180×50×130)，世界 bbox (25997, 4917, 18284)；nan_verts=0、clamped_verts=0。
- **tests/banshee_model_test.gd**（headless，退出码 0/1）：(a) 6 段三角数>0 + 网格/节点/总三角>0 +
  材质三角和==总三角；(b) 模型 bbox ⊂ ENVELOPE（钳制契约）+ bbox_world==bbox_model×154.39 +
  世界尺寸 ≤ ENVELOPE 跨度×缩放；(c) 全变换/网格顶点有限 + 根缩放==VIS_SCALE；
  (d) build_banshee_obj(true) → 36 标记，内层基向量==Ry(π)（orthonormalized 提取，basis 含缩放），
  标记位置/半径与 banshee.gd build_parts() 贪心最近匹配 <0.05/<1e-3（本构建 real_t 单精度：
  Vector3 分量 f32 量化 ~1e-4 绝对误差，严格 1e-6 键相等不可行——4.8 工具链怪癖节已录）。

## ANOMALY/TUTORIAL（残差 G5/G7）

`scripts/game/anomaly_tutorial.gd`（class_name AnomalyTutorial，纯逻辑 RefCounted）
+ `tests/anomaly_tutorial_test.gd`（全绿）。上游锚点（index.html）：updateAnomalies 9663-9671、
updateRoadAnchor 9684-9687、扫描候选 consider 6308、tutorialShown 5601-5607、recon 教学 11525-11530、
faf 教学 11846-11852、spawnTutTarget 11561-11577、靶机 t>25 离场 8395-8397。
Godot 契约：spawn_system.TUTORIAL_EXIT_T=25（敌机 tick 已移植离场）、mission_flow 锁存位
st["tutorial_recon_shown"]（本模块 faf 侧用 st["tutorial_faf_shown"]）。接线方消费事件数组。

### 律法摘要
- 异常体 post-spawn（G5）：a.t += dt；rotation.y = t·0.5；rotation.x = sin(t·0.3)·0.3；
  position = (x, y + sin(t·0.8)·14, z)（spin/tilt/bob）；**无寿命**（持久实体；回绕随移由 WorldWrap 负责）。
  交互 = 扫描候选（updateScan consider 6308）：吊舱锥 12000/0.985、非吊舱 2800/0.90（anomaly_scan_candidate）。
  道路锚点：t += dt；rotation.y = t·0.1。
- 教程（G7 端到端）：arm(mode) 锁存（上游 localStorage 语义 → st 锁存位，单局不重发）；
  recon：2 条 addTextP（"教学 // 3 吊舱下视扫描 · 100% 后自动上传数据" 3.2 hudAmber；
  "教学 // Tab 锁定 · J 导弹 · H 隐显 HUD · O 观察目标" 3.2 hud）；
  faf：2 条 addTextP（"教学 // 机炮击落前方慢速靶机（任意开火跳过）"、"教学 // Shift 加力 · 右键开镜 · 1 导弹 · 2 干扰弹 · F 鼠标控制"，均 3.2）
  + radio（僚机 chat）+ 靶机生成事件（spawnTutTarget 规格：delta/hp4/peaceful/tutorial/玩家前 1400m、y−30、spd60）。
  靶机 tick：t>25 → 离场事件（timeout）；任意开火击落（hp4）→ 离场事件（killed，"任意开火跳过"）；
  完成条件 = 锁存位 ∧（recon 无靶机 / faf 靶机离场）。全部以事件数据返回（text/radio/tutorial_target_spawn/
  tutorial_target_exit/anomaly_visual/road_anchor_visual），表现层消费。

### 运行
`C:\pinoeer\tools\godot\godot_console.exe --headless --path <godot dir> -s tests/anomaly_tutorial_test.gd`（exit 0 iff 全过）。

## 喷焰模块（scripts/visual/jet_flame.gd）

移植 index.html 当前锚点：attachJetFlame 7339-7380 / updateJetFlame 7382-7436 / JET_NOZZLES
7438-7440 / 纹理 7257-7326 / 几何 JET_GEO2 7327-7334 / jetMat 7335-7338 / perfLevel 11688,12169。

- **attach_flame(owner, nozzles, faction, size, dir_z, phase)**：每喷口一个 grp（position=nozzle；
  dirZ<0 → rotation.y=π 焰面翻转）+ glow Sprite3D（加性混合）+ core MeshInstance3D×3（绕 Z k·60°
  交叉面片，白青/品红）+ plume×3（错开 30°，橙/红）+ mach Sprite3D×4（菱形，初透明度 0）；
  ref={parts, thr, size, root} 并尾调用 update_flame(ref,0,1)。
- **update_flame(ref, throttle, dt, perf_level, camera_pos, gtime)**：thr 平滑 min(1,dt·8)；
  **B15-5** 每帧一次实体世界矩阵链——喷口世界位置 = root 世界变换 · grp.position（ref["root_transform"]
  可注入矩阵链，headless/集成等价）；**B16-2** perfLevel≥1 跳过外羽流+马赫环整段（含世界位置链与
  马赫脉冲），可见性仅在 hideDetail 状态变化时切换（toggled 事件列表）；抖动
  fl=0.94+0.04·sin(t·47+phase)+0.03·sin(t·89+phase·1.7)；内芯 cl=(0.62+1.05·th)·s·fl、
  cw=(0.30+0.12·th)·s、opacity 0.55+0.40·th；外羽流 odim=clamp((cd−26)/46,0.62,1)（近距降透明度
  防糊屏）、ol/ow 与 opacity=(0.38+0.52·th)·odim；马赫环 mo=th²·(0.55+0.30·sin(t·31+phase))、
  位置/缩放脉冲；辉光尺寸 (0.42+0.34·th)·s、opacity 0.55+0.45·th、颜色 lerp(glowDim→glowAB, th)。
- **偏差记录**：纹理为程序化渐变 ImageTexture（canvas 丝纹/噪声省略，渐变+横向羽化保留）；phase
  默认 0（上游 Math.random()·9，确定性可测，集成可注入）；Sprite→Sprite3D、MeshBasic→
  StandardMaterial3D unshaded+BLEND_MODE_ADD（加性混合等价）。b4_model 的尾焰接线待集成单元
  （b4_model.gd 头部偏差记录 ②）。
- **tests/jet_flame_test.gd**（headless，退出码 0/1）：(a) 每喷口 core3/plume3/mach4/glow1 + 交叉角；
  (b) perf0 全可见 / perf1、2 隐 plume+mach 保 core+glow / toggled 仅状态变化一次 / 回 perf0 复现；
  (c) odim_for 地板 0.62 平台 + 60→120 严格增 + 羽流透明度随相机距离单调（近 0.2356 → 远 0.3800）；
  (d) B15-5 世界位置 = 手算母链（Y90°+平移）(14.3,19.908,29.04) ±1e-4；(e) 全部变换有限。

## Ledger W5/W7/W8 — FAF 入口 / 女妖接线 / 环境音频触发 (DONE, scene_test 11/11)

**入口路径诊断（账本 §3）**：`start_faf` 无调用者的根因是双重的——(1) main `_on_mode_start`
忽略 mode 参数，任何模式都走 recon 装配；(2) glue `start_faf` 自建的 faf_state 用 x/y/z
浮点键，而 `FafMode.faf_enter`/`update_faf_flight` 契约要求 player 为 FafFlight 形状
（pos/quat/speed/grounded/eng_on/_thr…）+ 外层 state 需携带 faf_enter 初始化的全部键
（faf 内层 dict 含 spawnGrace/respawnT、fafLook、msl_target、fireHeld/flareHeld、
mstick、terrain_h Callable）。修复：start_faf(st, mf_state) 以正确形状建 faf_state →
faf_enter → **整键迁移**到 mf_state（player/mstick 单独挂接，terrain_h 注入地形闭包）；
main `_on_mode_start` faf 分支调用 start_faf + `AirfieldModel.build_airfield()` 于机场锚
（sync_root_to_airport + register_visual 随世界回绕平移 + update_airfield 雷达旋转）。
FAF 可飞：_p2d_post_tick 每帧以 bus held 映射 faf held（move_pitch_*→pitch_* 等）调
`update_faf_world`；ev.flight text/radio→comm、crash→2s 重生、player_hits/salvos→
_damage_player（护盾先扣）、kills→score；faf player pos/quat/speed 镜像回 _fc_st（ chase
相机/模型随动），pos 同步写 x/y/z 浮点键供 HUD/kill-mark 读取。

**W7 女妖**：标题 banshee 按钮 → start_game(mode="banshee")；glue `tick_banshee` 以
`mf.banshee or mf.mode=="banshee"` 边沿 spawn_banshee（announce→comm）；部位命中：
玩家子弹 6/导弹 40 对 hull 球（HULL_SPHERE 14500）门限内 → `apply_part_damage`（部位球
= center + o·PART_SCALE(1.5)，半径 r·1.5+12）→ part_hit 事件；update_banshee 巡航/死亡/
finish（score 9000→mf score）+ update_banshee_defense（CIWS/AAM radio）。视觉：banshee_model.gd 未落地（untracked）→ main 侧占位盒（1200×260×3200 暗灰 BoxMesh）随
banshee 坐标随动；截图可见占位盒与 "[BANSHEE] WARNING // 巨型空中航母 BANSHEE" 通讯行。
[整合修正：W9 c9f193c 以 BansheeModel.build_banshee_obj 取代占位盒。]
spawn 门限修正史：首版以 current 非空为 tick 前提 → 鸡生蛋（spawn 永不可达）；改无条件
tick（内部 spawn）。

**W8 音频触发**：_audio_triggers 每帧轮询——敌导弹距玩家 <2500 → `msl_pulse`（冷却
0.55）；banshee current 非空 → `banshee_rumble`（2.5）；enemy_manager 实体 beam 哨兵 +
laserT>0（DK 激光）→ `laser_hum`（0.2）。三键均存在于 sfx_synth 合成表。

**验证**：scene_test 11/11（T9 faf 入口+update_faf_world+机场节点 / T10 spawn+部位命中 /
T11 音频边沿冷却置位）；28/28 套件绿；--headless --quit exit 0；--import 零告警；
窗口截图 shot_w5_faf.png（跑道/塔台/机库、AGL 0m 接地、HUD 活值）与
shot_w7_banshee.png（占位盒 + BANSHEE WARNING 通讯行）已读验。

## W9 视觉接线里程碑 — 女妖模型 / 尾焰 / AWACS / B4 / 导出全流程 (DONE, scene_test 14/14)

**女妖视觉**：占位盒（W7）替换为 `BansheeModel.build_banshee_obj(false)`（X 形舰体/引擎舱/
机翼；VIS_SCALE 154.39 根缩放内置；markers=false 供游戏内）。坐标随 BansheeSystem 巡航律
逐帧随动（W7 既有块），并 register_visual 纳入世界回绕平移。scene_test T12 断言 outer
子树存在 "inner" 节点且子数 ≥3（非占位盒）。

**尾焰（jet_flame @6becc23）**：玩家喷口 `JetFlame.attach_flame(_player,
NOZZLES_YUKI, "faf", 1.6, 1.0)`；B4 同表同参（size 1.6/dir 1，phase 0.7）；敌机按
enemy_manager `_active`（owner=vid ↔ 实体 `_vid`）挂尾 bbox 喷口 {0,0,4.6}、faction
"jam"、size 0.8。perfLevel 律在 main 计算：fpsAvg EMA（0.95/0.05）<34→2、<48→1、否则 0；
节流：玩家 clamp(speed/450 + ab·0.25)，B4 常数 0.8，敌机 clamp(spd/400, 0.2, 1)（spd 为
enemy_ai 字段）。每帧 `update_flame(ref, throttle, dt, perf, camera_pos, gtime)`；
_gtime 复用 W2 既有全局游戏时；敌机 vid 消失即回收 flame ref。

**AWACS/B4**：mission_flow spawn 事件（{"t":"spawn","what":"awacs"/"b4"}）→
`_spawn_support` 实例化 AwacsModel.build_awacs()（玩家左后 2600/上 900/前 2400）与
B4Model.build_b4()（随玩家 -260/-30/+320 编队跟随），均 register_visual 入回绕；
AWACS 雷达 `radarSpin`（find_child 递归取，缓存节点）rotation.y += 0.5·dt（上游 6852）。
scene_test T13/T14 断言 flame_grp_0 挂玩家、B4+flame、awacs+radarSpin+b4 节点活。

**W9 导出全流程**：`--export-release "Windows Desktop"` → w9_playtest.exe（105 MB，
pack 内嵌）。导出体命令行参数须走 `-- "K=V"`（OS.get_cmdline_user_args 只收 -- 后参数；
裸参数落 cmdline_args 导致首跑四连 0 截图——已修跑法）。四序列读验：
w9_title.png（标题界面三按钮/滑杆/难度/HUD 开关）、w9_recon.png（侦察在飞：HUD 活值、
目标框+锁定菱形、WSO 通讯行、地形）、w9_faf.png（FAF 跑道接地：跑道标线/塔台/机库、
喷焰红橙光点可见）、w9_banshee.png（女妖近距：真实舰体 X 形 hull/机翼/引擎舱充满画面、
玩家机尾焰橙点、BANSHEE WARNING 通讯行）。

**验证**：scene_test 14/14；28/28 套件绿；--headless --quit exit 0；--import 零告警。

## PARITY（严格参考回放 / strict reference replay）

生成器 `godot/tests/parity/gen_ref2.js`（零依赖 node）从 C:/pinoeer/自制游戏/index.html（Three.js 原件，只读）
提取 radio IIFE 与 buildHUDData 闭包（36 个提取条目：函数/变量行/对象），vm 沙箱（seeded LCG 的 Math.random、
虚拟 Date.now、AudioContext 振荡器记录器、THREE.Vector3 最小实现保持四元数律 live、createRadio 闭包内注入
__inspect 暴露私有 rows/queue/cooldown/pendingWarn）产出 radio_ref.json（1200 步 @0.05）、hud_ref.json
（empty/five/jam 三快照）、meta2.json（源哈希 + 闭包注记）。

### STRICT parity（回放测试，逐值断言）
- `tests/radio_parity_test.gd` × radio_ref.json：push 接受/冷却丢弃律、pendingWarn 冷却补播、beep
  频率/类型多重集（warn=880Hz square ×2、info/chat=1320Hz sine、dim 静默）、cooldown 字典键值、
  solid 行 alpha/age 律、ID 列表全同时的跨侧 alpha 精确比较。
- `tests/hud_parity_test.gd` × hud_ref.json：empty/five 逐字段（contacts rel dx/dz + range/bearing 律、
  warn 优先级、mslWarn/lock/pod/tgtCam 块、heading、caps、log 双律、uplink/link 区分、wing/relay/yuki/
  autorun/link 对象、buffer/lost/adapt/glitch/interf/emp）、双跑确定性（池化）、jam 快照 LCG 复算
  glitch+噪点律对 ref 精确。

### BEHAVIOR-CONTRACT（文档在案的偏差，非逐值 parity）
- RNG 隔离：ref=seeded LCG，移植=Godot RNG（seed_rng / rng_seed）→ life/glitch/噪点值不同；
  以分布（radio life 均值/标准差/界）、LCG 复算（jam）、计数/边界比较。
- life 驱动边界：fade 起点/队列晋升/行删除时机两侧差 ≤ 数步 → 行数容差 ≤2、队列容差 ≤2；
  age 跨侧断言移除（age 在队列中冻结，上游律）。
- log life<=0：原始保留（alpha 0 不可见行）、移植丢弃——双侧律各自断言。
- uplink/link：原始 `link` 重复键被字符串 shadow（09c14ef 前形态）；移植镜像修复后形态
  （link 对象 + uplink 字符串）。
- mask/ewNear：移植为调用方预计算透传（state.mask_agl/mask/ew_near）；ref 计算律。
- contacts range/bearing：移植附加（上游 rel() 仅 dx/dz）——law: range=hypot, bearing=atan2(dx,dz)。
- 池化分配：值一致、分配剖面可不同（双跑确定性断言）。
- 重新生成：`node godot/tests/parity/gen_ref2.js`。

## W12/W15 逻辑模块（scripts/game/world_texts.gd + mouse_aim_law.gd）

- **world_texts.gd**（addText3D 8724 / addTextP 8725 / tick 8892-8897 / alpha 11378-11388 /
  回绕平移 10028）：生产记录 {kind, x/y/z(世界), str, life, t, color} 与 tactical_overlay 消费者
  同构（to_screen 读 x/y/z；alpha=clamp(life,0,1)）；tick 老化 life−=dt、世界文字上浮 y+=40·dt、
  life≤0 逆序移除；apply_world_shift 仅平移世界文字（48km 回绕同律）。**偏差记录**：上游 texts
  无上限——本移植加 TEXT_MAX=64 上限（最旧丢弃，killMarks cap 10 / FX_MAX 300 同门惯例）。
  main 侧接通＝把 state.texts 喂 extras.world_texts（ledger G1 生产器半边，接线属集成车道）。
- **mouse_aim_law.gd**（mouseAim 11753 / F 键 5733-5736 / mousemove 5827-5843 / frozen 5824 /
  reset 5826 / pointerlock 5845-5856）：门＝faf∧playing∧指针锁定；fafLook 分支优先
  （yaw −= mx·0.0032·sens；pitch 钳 ±0.9）；冻结集＝photo∨obs∨fafLook∨pod.cam¬∨¬mouseAim∨tgtCam；
  杆量律 g=sens×clamp(fov/67,0.5,1)、rx+=mx·0.0021·g、ry−=my·0.0021·g·invY、钳 ±1、hold 0.15
  （sens/invert 经 MouseLook.apply_look，与 faf_mode.apply_mouse_look 同构不二次翻转）；
  pointerlock 律：解锁→reset 防粘杆、失败文本、点击再锁条件 5854。
- **tests**（headless，退出码 0/1）：world_texts (a) 生产→tick→过期 + alpha 淡出 (b) 默认寿命
  1.2/1.0 (c) 上浮 40·dt (d) 上限 64 最旧丢弃 (e) 回绕平移 (f) 确定性；mouse_aim (a) 手算
  drx 0.21/ry −0.42/hold 0.15 + 钳 ±1 (b) invert +0.42 (c) fov 比率 0.105 (d) 门/冻结/fafLook
  手算 (e) F 切换 (f) pointerlock 律 (g) 确定性。

## Ledger v2 主线批次 W10/W11/W13/W14/W17 (DONE, scene_test 18/18)

**W10 PhotoObs（9698ad8）**：main 持有实例（_setup_glue 实例化 + reset_for_game）。
P/O/T → toggle_photo/toggle_obs/toggle_tgt；K → key_k → screenshot_request 事件 →
`_photo_screenshot()`：viewport texture → Temp/yukikaze_photo_<ms>.png（上游
screenshotDownload 10218-10230 的 Godot 等价：save_png）。逐帧：相机律启用时以
_photo_cam()（当前相机 pos/quat/fov）喂 `update(st, cam, dt, gtime)`，输出回写相机
（环绕 R=90/H=22、观察环绕 gtime·0.14、目标相机混合），事件消费：text→world_texts
（overlay 活数组 _combat.st["texts"]，W3 起即活喂）、radio→comm、sfx→audio。

**W11 AnomalyTutorial（eee346e）**：模式启动时 tutorial_arm（锁存位单次会话；faf 追加
靶机 spawn + 僚机 radio）。事件消费：anomaly_visual→按 id 发光球节点（pos/rot 随律
spin 0.5/tilt sin·0.3/bob sin·0.8·14，register_visual 入回绕）；road_anchor_visual→
路锚节点 rot_y=t·0.1；tutorial_target_spawn→spec 入敌池（delta 型和平靶机 hp4/
peaceful/spd60/玩家前 1400m）+ WSO 通讯；tutorial_target_exit→通讯；tutorial_tick
每帧（t>25 超时离场 / 击落离场）；击落跳过：玩家子弹距靶 <60 → tutorial_kill(dmg 2)。

**W13 暂停消费**：mission_flow toggle_pause（269-276）发 set_master_vol(×0.25)/
exit_pointer_lock/screen{pause}；main _consume_mf_events 新增 screen 分支 →
PauseLayer（CanvasLayer + 全屏 Control + CenterContainer + 继续/主菜单按钮）显隐；
继续 → toggle_pause 回 playing；主菜单 → reload_current_scene。state=="paused" 时
_step_flight 早退冻结模拟（覆盖层按钮仍活）。ESC 键触发。

**W14 TouchStick**：左屏 45% 触摸按下 = 虚拟摇杆原点；ScreenDrag → stick_vector
（死区 8px 归一化）→ held 摇杆键（pitch/roll ±0.2 阈值）；右侧触摸 = 开火区，
pointer_down/up(index) 多指集合 → fire_count>0 → held["gun"]。

**W17 陈旧注释清除**：BANSHEE "coming online（banshee.gd WIP）" HUD 注记移除
（视觉已于 W9 以 BansheeModel 接线）。

**deferred（yuki-input 在途）**：scripts/game/world_texts.gd 与 mouse_aim 律模块
截至本提交未落地 → W12/W15 延后；world_texts 事件暂以 overlay 活数组
_combat.st["texts"] 呈现（契约兼容，模块落地后改接）。

**验证**：scene_test 18/18（T15 暂停显隐 / T16 触摸开火集合+死区律 / T17 拍照环绕相机
/ T18 教程靶机 hp4 peaceful + 超时离场）；31/31 套件绿；--headless --quit exit 0；
--import 零告警；DEMO=2 回归截图与基线一致（shot_w10_demo2.png）。

## G1 闭合 — world_texts 生产器接线 (DONE, scene_test 19/19)

**生产器（41ffd0b scripts/game/world_texts.gd）**：静态 API——produce_world_text
（addText3D 8724：世界锚定 {kind world, x/y/z, str, life 1.2, t, color}）/
produce_screen_text（addTextP 8725）/ tick（life−=dt；世界文字 y+=40·dt；life≤0 逆序
移除）/ fade_alpha / apply_world_shift（仅世界文本随移，防 NaN 守卫）。

**接线**：记录容器 = _combat.st["texts"]（glue start_recon 初始化；overlay 经
extras.world_texts 活喂，W3 起即活数组）。击坠边沿（glue._produce_kill_marks KILL）→
produce_world_text("+<score>") 于敌坐标；设施毁伤边沿 → "HIT"。通讯通道统一出口
main._push_comm（radio.push + produce_screen_text）替换全部直接 radio.push 站点。
逐帧 WorldTexts.tick(_combat.st, delta) 于 _p2d_post_tick（life 律/上浮/过期）。

**回绕双缺陷修复（T19 暴露）**：(1) shift_world 已平移 texts（仅世界文本）——glue 消费
环的额外 apply_world_shift 属双重平移，移除；(2) **飞行状态不在 27 类平移清单内**——
glue.tick 的 em.set_player 每帧把未平移的 flight pos 镜像回战斗玩家，回绕当帧即被抹掉
（T19 实证：wrap 后玩家 -23500、次语句回 12199）；修复：world_shifted 消费环同步平移
flight_st["pos"]，使下一帧镜像与回绕一致。

**验证**：scene_test 19/19（T19：击坠边沿产记录 → overlay world_texts 呈现 → 回绕
-48000 平移 → life 过期移除）；32/32 套件绿 + **enemy_parity_test 21 FAIL 为 HEAD
既有红**（stash 对照实证与本次改动无关，yuki-input 敌机平价在途）；--headless --quit
exit 0；--import 零告警；DEMO=2 回归截图与基线一致（shot_w12_demo2.png，400 帧无击坠
故无世界文字，符合预期）。[整合修正：parity 红已于 0b0e5f4 修复转绿。]

## PERF（W16a 性能测量 harness 与四模式基线）

`tools/perf_harness.gd` + `tools/perf_harness.tscn`（Node 场景；ledger v2 W16a）。
运行：`C:\pinoeer\tools\godot\godot.exe --path <godot dir> res://tools/perf_harness.tscn`
环境：`YUKIKAZE_PERF_MODE=title|recon|faf|banshee`（默认 title）、`YUKIKAZE_PERF_SECONDS`
（默认 10）、`YUKIKAZE_PERF_OUT=<json>`。窗口化运行（fps 需真实渲染；`-s` 脚本模式无渲染
循环，fps 恒 0）。模式启动复用 main.gd 路径：main.tscn deferred 入 root（_ready 期间 root
busy，直接 add_child 会失败），首帧后 `_on_mode_start(mode, mode=="banshee")`。

### 度量可用性发现（Godot 4.8 实测）
- 窗口化运行时 Performance monitor **停留在初始值**：TIME_FPS=0、
  RENDER_TOTAL_PRIMITIVES_IN_FRAME=12、RENDER_TOTAL_DRAW_CALLS_IN_FRAME=13、
  OBJECT_COUNT=7（box+camera 探针实证：frames_drawn 实跑 ~119/s 而 monitor 不动）。
- 4.8 不存在的 monitor：MEMORY_DYNAMIC、RENDER_TOTAL_VERTEX_COUNT、OBJECTS_IN_TREE、
  NODE_COUNT（Performance.get 返回 null）。monitor API 为 name-based：Performance.get(StringName)。
- 因此 harness 自测：fps = ΔEngine.get_frames_drawn()/Δt（每秒采样，首秒 boot 间隔不计）；
  primitives = 可见 MeshInstance3D 网格三角形和（surface_get_array_len/3，mesh 级缓存；
  树内可见上界、无视锥剔除）；draw_calls 代理 = 可见实例数；nodes = SceneTree.get_node_count()
  （live）；objects = OBJECT_COUNT monitor（标 stale）。JSON 附 monitors_stale 与 notes。
- 导出 exe 编译时无 path-override 支持（"compiled without support for path overrides"）→
  harness 场景无法从导出包运行；导出包性能待 main.gd 所有者加 YUKIKAZE_PERF=1 环境钩子
  在游戏循环内 dump 同构 JSON（后续单位）。

### 基线表 → 性能附录 T1（本机窗口化、RTX Spark N1X 真实 GPU——非 SwiftShader；低配目标为核显，
### harness 为测量仪器，缓解在后）。vsync 封顶 ~60；banshee 三角形量最大（56.3k），为低配首优化目标。

### 缓解 backlog（低配核显）
- 设施基元合并/实例化（facilities 每 faction 合并网格，先例 df2f807 CIWS 静态合并）。
- 敌机模型距离 LOD（enemy_model 低多边形已在；加 LOD 档）。
- 喷焰门控已有（perfLevel）；terrain 网格密度 YUKIKAZE_TERRAIN_GRID 默认 129 已下调。
- 视锥/遮挡剔除候选：main.gd YUKIKAZE_CULLTEST 钩子已留（W10-W17 所有者）。
- draw-call 压缩：可见实例 422-433（recon/banshee）为合并优先对象。

## G4 闭合 — faf 鼠标瞄准接线 (DONE, scene_test 20/20)

**F 键切换**：main `_mouse_aim_toggle()` → `MouseAimLaw.toggle_mouse_aim(mf_state)`
（上游 5733-5736：ON/OFF 文本 + request_pointer_lock）；文本经 _push_comm 上通讯栏；
on → MOUSE_MODE_CAPTURED，off → VISIBLE（关 = 键盘/摇杆飞）。KEY_F 挂 _unhandled_input。

**杆量律消费**：main `_mouse_aim_tick(delta)`（仅 faf_active 时）每帧先于
`update_faf_world` 执行：`MouseAimLaw.apply_mouse_aim(mf_state, _mouse_delta, locked,
mode, state)` —— 模块内部即经 `MouseLook.apply_look`（sens 钳 0.5..2.5 + invertY 翻转 y_dir）
再乘 `clamp(cam_fov/67,0.5,1)` 与 0.0021 累加 mstick（rx += / ry −=，钳 ±1，hold 0.15），
与 faf_mode.apply_mouse_look 同构且**不二次调用**（无双重翻转）。鼠标增量在
_unhandled_input 于指针锁定态累计（InputEventMouseMotion.relative）。键盘/摇杆飞行在
mouse_aim OFF 时保持不变（frozen 集 ¬mouseAim.on 门控）。

**frozen 集镜像**：law 契约键 photo_cam/obs_cam/tgt_cam/pod.cam/faf_look 由表现层状态
每帧同步（_sync_mouse_aim_state：_photo 三模式开关 + fafLook 镜像）。

**指针锁律**：每帧 `MouseAimLaw.pointerlock_law(state, locked, lock_error, click, …)`：
解锁 → reset_mouse_aim 防粘杆；锁定失败且 faf playing → "指针锁定失败 // 点击画布重试"
通讯行；点击再锁条件（faf ∧ playing ∧ ¬locked ∧ mouseAim.on）→ 重新 CAPTURED
（InputEventMouseButton 置 _mouse_click）。

**验证**：scene_test 20/20（T20：F 双向切换 + 手算杆量 rx=0.21/ry=−0.105/hold=0.15 +
photo 冻结 + unlocked 门 + 解锁重置）；34/34 套件绿 + enemy_parity 21 FAIL 为 HEAD
既有红（yuki-input 在途，无新增失败）；--headless --quit exit 0；--import 零告警；
[整合修正：parity 红已于 0b0e5f4 修复转绿。]
DEMO=5 FAF 回归截图与基线一致（跑道/塔台/机库/接地 + 喷焰 + FAF 教程通讯行）。

## PARITY-3（武器/导弹制导律严格参考回放）

生成器 `godot/tests/parity/gen_ref3.js`（零依赖 node）从 C:/pinoeer/自制游戏/index.html（Three.js 原件，只读，
与 gen_ref2 同源路径）提取 updateBullets/updateMissiles/firePlayer/fireMissiles/dropFlares/updateFx（热诱弹
逻辑核）真源文本 + 依赖链 23 函数（killEnemy/killFriendly/hurtPlayer/facilityHitCheck/destroyFacility/
facRadarAlive/diffMul/segDist2/rand/clamp/smoothstep/maskOf/effMask/aglOf/terrainLOS/playerForward/
playerRight）+ 27 变量行 + C 调色板对象，vm 沙箱产出 weapons_ref.json（3 场景 × 600 步 @1/60 逐段轨迹 +
事件序列）、meta3.json（源哈希 + 闭包/桩注记）。

### 场景（dt=1/60 × 600 步；player q=identity → f=(0,0,-1)/r=(1,0,0) f32 精确）
- **straight_shot**：静止敌机 (0,500,−1200) hp300；每 3 步 firePlayer；step 60/130 dropFlares——
  弹道积分 + 扫掠段命中 + 热诱弹阻力/下坠/寿命/尾迹律 + 击落链（jamAdapt/score/kills）。
- **lead_shot**：横移敌机 (300,500,−1200) vx=−300 穿越直线瞄准线（lead 语义）——运动目标扫掠命中律。
- **missile_maneuver**：step 函数机动敌机（±300,500,−2500）hp60；step 0/300 fireMissiles×2
  （lockT=1/mslTarget）；step 120 手工敌导弹（hostile, target=player）；step 240 dropFlares——
  速度矢量滞后制导 + 地形 LOS 节流 + 诱骗联动（3000 内 60% 丢锁）+ 诱弹吸引（700/520/3.5dt、80 内诱爆）+
  敌机死亡在飞导弹丢锁律 + 击落链。

### STRICT parity（回放测试，逐值断言）
- `tests/weapons_parity_test.gd` × weapons_ref.json：三场景逐段轨迹（弹体/导弹/热诱弹/敌机/玩家/
  10 个全局字段）按实体 id 对齐比对——连续量（位置/速度/时间/尾迹计时）≤1e-3 绝对容差，离散量
  （hp/shield/inv/msl/flareN/score/kills/jam_adapt/alive/dying/计数/own）精确相等；事件序列
  （bullet_hit/kill/player_hit/missile_detonate/missile_gone/flare_expired/flare_gone/los_block/
  terrain_crash 的 kind+step+id）全同断言。**实测最大连续偏差 4.5e-13**（f64 标量两侧同律——
  唯一 libm 差异源 pow(0.94,dt·60)；容差依据见测试头注释：real_t 单精度仅影响 Vector3 传入的
  f/r，本场景为 f32 精确值）。
- RNG parity：ref=Math.random 上游同式种子 LCG（s=(s·1103515245+12345)&0x7fffffff，seed 987654321，
  vm 内真实 JS double 语义）；测试注入 GDScript fmod 路径复现（与 banshee_model.lcg 同律）→
  热诱弹齐射数/初速/诱骗判定逐位一致。
- 全局字段跳过：msWarnCd/hurtT（移植略——仅驱动 radio/表现层，无逻辑副作用，weapons.gd 720 注释）。

### 偏差记录（与 meta3.json 同步）
1. m.life 死检查：参考源（main 检出）与移植均含（移植 1:1 保留，注释「死代码」）；loop 分支
   index.html（fdde0b3）已删——三者行为恒等（life 全树无递减，检查永不触发）。
2. updateMissiles 空 if 块（tgt 恒真 + 空体）：参考源/移植含、loop 已删——中性。
3. 移植 update_bullets 不含 updateBanBullets 调用——参考源沙箱以 no-op 桩对称化（banPool 全场景空）。
4. 移植 hurt_player 略上游死亡分支（hp≤0→alive=false+gameoverTimer）与 MODE/faf 重生分支——
   场景玩家 hp 恒>0 不触发；死亡分支由 weapons_test（49/49）覆盖。
5. f/r 经 Vector3 f32 量化（identity 场景为精确值；两侧消费同值）。
- 重新生成：`node godot/tests/parity/gen_ref3.js`。

## 敌机 AI 严格平价参考（tests/parity/gen_ref4.js + enemy_ref.json + meta4.json + tests/enemy_parity_test.gd）

- **gen_ref4.js**：从 C:/pinoeer/自制游戏/index.html 提取 aiUpdate 闭包（aiAim/aiSetState/
  aiChooseManeuver/aiStartManeuver/aiDropFlares/aiPatrolPoint/aiPickFoe/effMask/facRadarAlive/
  maskOf/aglOf/smoothstep/terrainLOS/clamp/aiRadio + AI_* 常数 + MNV_INFO/FL/C 对象）于 vm 沙箱，
  seeded LCG（0x5bf03635，rand 与 Math.random 同流）+ 常数地形 500，3 场景 × 600 步：
  converge（玩家静止→收敛）/ transit（玩家 400 m/s 过境→orbit/egress）/ masking（玩家低空→遮蔽）。
  每步每机 trace {state, x/y/z, vx/vy/vz(位置差分), qx..qw, tgt}；enemies_init 在驱动前快照。
- **enemy_parity_test.gd**：同 LCG/地形/初值经 EnemyAI.ai_update(e, dt, st, is_jam=true) 回放
  （foe_list=[player]，上游 updateJAM foes=friendlies.concat([player])）。硬门：state 序列精确相等 +
  target 标签一致；容差契约：前 60 步位置 delta ≤ 1e-2 m（律等价窗口，float32 vs float64 舍入 +
  转向动力学早期放大），累计包络 0.25 m / 1.0 m/s / 姿态 2e-3（远小于状态门间距 150/200/700/3200/
  4200 m 与机动半径 480/220 m，不掩盖真实律偏差）。观测：state_parity 三场景全真；early 0.006/
  0.0022/0.00115；max 0.070/0.062/0.133 m；vel 0.074/0.062/0.417；q 2.7e-4/2.4e-4/1.0e-3。
- **偏差记录（meta4.json）**：port ai_update 返回意图数组而非推全局 missiles（trace 仅比较
  state/pos/vel/heading/target）；loop 级 updateJAM 律（lockT 导弹事件/dying/tutorial）不在 trace
  范围（port 在 enemy_manager/spawn_system）；e.high 死标志两侧缺省 false；turnToward 死代码；
  沙箱 rotateTowards 曾误用 acos(dot)（three r128 angleTo=2·acos(|dot|)）——修正后参考与移植律
  一致（step-0 中间量 pt/w 相同、q delta 2× 定位）。

## W18 — 导出 exe 性能钩子（main.gd 内 YUKIKAZE_PERF 采样）(DONE)

**设计**：main.gd `_perf_tick(delta)`（每帧调用，与 _step_flight 并列，标题/游戏态均采样）：
YUKIKAZE_PERF=1（env 或 `-- "YUKIKAZE_PERF=1"` 参数）激活；首秒为 boot 间隔不计样本
（与 tools/perf_harness.gd 同纪律）；每秒采样一次——采样在
`await RenderingServer.frame_post_draw` 之后（ledger W18 风险注：帧绘后取值）：
fps = ΔEngine.get_frames_drawn()/Δt；primitives = 可见 MeshInstance3D 网格三角形和
（instance-id 级 mesh 缓存，树内可见上界、无视锥剔除——与 perf_harness `_mesh_tris`/
`_visible_stats` 同构，**perf_harness.gd 本体未改**，yuki-audit 所有）；
visible_instances = 可见实例数（draw-call 代理）；nodes = live get_node_count()。
YUKIKAZE_PERF_SECONDS（默认 10）秒满 → 写 perf_harness 同 schema JSON
（{mode, seconds, fps_avg, fps_min, fps_p95, primitives_avg, nodes_avg, objects_avg,
draw_calls_avg, visible_instances_avg, monitors_stale, notes}）至
YUKIKAZE_PERF_OUT（默认 %TEMP%/perf_<mode>.json），随后 quit(0)。
YUKIKAZE_PERF_MODE=recon|faf|banshee 时经 call_deferred 复用 _on_mode_start 启动对应
模式（title = 标题即基线，不触发）。

**编辑器实证**：`godot_console --path . -- "YUKIKAZE_PERF=1" "YUKIKAZE_PERF_MODE=recon"
"YUKIKAZE_PERF_SECONDS=4" "YUKIKAZE_PERF_OUT=<Temp>/perf_editor_recon.json"` →
fps_avg 59.90 / fps_min 59.67 / fps_p95 59.99 / primitives_avg 43935 / nodes_avg 697 /
visible_instances_avg 422（perf_editor_recon.json，已读验）。
[整合修正：43935/422 为 W16b 接线前值；当前 recon 基线 43971/414（见当前状态块/性能附录）。]

**导出 exe 调用（W20 用）**：
`YUKIKAZE_PERF=1 YUKIKAZE_PERF_MODE=recon YUKIKAZE_PERF_SECONDS=10 YUKIKAZE_PERF_OUT=C:\path\perf_recon.json w9_playtest.exe`
（或参数形：`w9_playtest.exe -- "YUKIKAZE_PERF=1" "YUKIKAZE_PERF_MODE=recon" …`）。
低配测量（W20）：gl_compatibility 导出 profile + 上述调用即得打包体低配基线。

**验证**：check-only 清；36/36 套件全绿（含 enemy_parity——yuki-input 0b0e5f4 /
yuki-audit 08f7a26 已落地，无新增失败）；--headless --quit exit 0；--import 零告警。

## W16b 性能缓解：设施合并 + 敌机距离剔除
- **设施合并**（scripts/world/facilities.gd）：`build_facility_visuals(facs)` 每设施一个
  合并桶网格（`GeometryHelpers.build_bucket_mesh`，df2f807 CIWS 按材质合并先例）替代逐
  primitive 节点；`set_visual_alive`/`cull_visuals` 以可见性切换隐藏死/超距设施（不 free）。
  **活接线 handoff**：main.gd 内联 per-facility BoxMesh 循环（~519-534）归 yuki-unity-probe，
  本单元未动；owner 替换为 `build_facility_visuals` + `register_visual(root)` + 每帧
  `set_visual_alive`/`cull_visuals` 即得 13→13 单 surface 合并网格（面数不变、节点/材质减半）。
- **敌机距离剔除**（scripts/game/enemy_manager.gd）：`CULL_DIST=20000`（米）。超距敌机/友机
  池化视觉节点 `visible=false` 并跳过位姿/光束同步（节点留池，回收路径不变）；阈内恢复可见。
  阈值依据：敌机轮廓默认 FOV 下 >~15km 已亚像素；20km 取任务书示例值；上游可见性切换纪律
  （index.html 1842 设施 obj.visible、1935-1962 子弹池）复用；AI/锁定（≤50km）不受影响；
  异象世界锚定、数量少，不剔除。
- **测试**（tests/facility_cull_test.gd）：(a) 一设施一合并网格（子节点数==设施数、单 surface）；
  (b) 死设施隐藏其合并网格、活设施保持可见；(c) 设施剔除远/近；(d) 敌机剔除超距 visible=false、
  阈内 visible=true。
- **前后对照**（perf_harness 10s 窗口；基线生成距离 <20km 故基线窗无剔除触发，剔除效果以
  探针验证：recon t=6s 敌机 +30km → visible 1→0，移回 → 1）：

  | 前后对照 → 性能附录 T2（faf 的 −1/−38 为生成节奏抖动；剔除收益在敌机超 20km 时生效）。

  fps 保持 ~60（vsync 上限）；faf 的 −1/−38 为生成节奏抖动。剔除的可见实例收益在敌机
  超 20km 时生效（探针 + 测试 (d) 验证）。
- 验证：--check-only 干净；35/35 套件绿（含新测试）；--headless --import 零警告。

## D9 / 上游保真 pass（差异分类与修复）

[整合注：状态权威见顶部「偏差索引」；本节为 3b084da 当时的分类记录（历史）。]

逐条复核 ledger D1-D10 + README 差异记录（863a936..当前树）：

| # | 偏差 | 分类 | 证据 |
|---|------|------|------|
| D1 | 循环引擎声 vs 实时振荡器 | DOCUMENT | audio_bus.gd:6-9 偏差记录；调制律 1:1（update_engine） |
| D2 | 指数高度雾近似线性雾 | DOCUMENT | main.gd:329-333；Godot 4 无线性雾 |
| D3 | 低多边形 faf/dk/mimic 几何代配 | DOCUMENT | enemy_model.gd:24-36；规格驱动 |
| D4 | 上游怪癖保留（每帧重掷/laserT 停减） | DOCUMENT | enemy_ai.gd:894；enemy_manager.gd:248 |
| D5 | X 键双重身份 | DOCUMENT | input_bus.gd:40-44 |
| D6 | 女妖可达集结束条件 | DOCUMENT | banshee.gd:8,182-183 |
| D7 | 世界回绕契约锁测试 | DOCUMENT | tests/world_wrap_test.gd |
| D8 | 地形边缘淡入雾色（未缩放世界单位） | DOCUMENT | terrain_visual.gd:198-200 ≡ 上游 840 |
| D9a | b4 标签 Label3D → **FIX** | Sprite3D + ImageTexture canvas 等价 | b4_model.gd:53-105：背景 rgba(8,26,30,0.72) y12-52 + #58d6c2 2px 描边 + #7ff0dd 手排 B4 字形（5×7×4）；billboard=FULL；scale 26/128（上游 spr.scale 26×13）；test d6 改判 Sprite3D+纹理+billboard |
| D9b | 喷焰相位确定性 | DOCUMENT | 上游 phase=Math.random()·9/attach；port 暴露 phase 参数；同相位视觉律相同；确定性为回放所需 |
| D9c | 程序化喷焰纹理 → **FIX** | stop 表逐字对齐上游 canvas 7257-7326 | jet_flame.gd:40-119：STOP_OUTER 6 stop + 横向羽化 mask 5 stop（destination-in 同律）+ STOP_CORE/STOP_DIAMOND/STOP_GLOW + 菱形 source-over 白 0.85；丝纹/噪声仍省略（上游非确定性装饰）；test h1-h5 像素级断言 |
| D10 | 女妖 "coming online" 残留注记 | DOCUMENT | main.gd:238-244（集成车道 W17） |

窗体实证：YUKIKAZE_DEMO=4 窗体截图（Temp/d9_shot2.png）——recon HUD/雷达/地形/玩家机体在框，
渲染管线与 W9 视觉接线无回归。

## W16b live wiring — 设施视觉合并 builder 替换内联循环 (DONE, scene_test 21/21)

**接线**（handoff 7907b4d）：main.gd 内联 per-facility BoxMesh 循环（原 ~519-534）替换为
`FacilitiesCls.build_facility_visuals(facs)`——每设施一个 bucket 合并网格（fac_&lt;i&gt; 子节点，
FAC_VIS_SIZES/FAC_VIS_COLS 同源）；root 经 `register_visual` 纳入世界回绕随移；逐帧
（_p2d_post_tick）`set_visual_alive(root, st["facilities"])` + `cull_visuals(root, facs,
player_pos)`——FAC_CULL_DIST 20000 与敌机 CULL_DIST（enemy_manager.gd:36）同阈同纪律。

**行为保持**：游戏开始设施视觉出现（合并网格）；销毁隐藏（alive/destroyed 过滤）；
world_shifted 随移（root 平移）；超距隐藏。T21 断言：child 数 == facilities 数、
mesh 为 ArrayMesh（合并 bucket，非 BoxMesh）、销毁隐藏、拉近可见/30km 剔除/恢复。

**perf 前后**（recon，windowed RTX Spark N1X，perf_harness 同仪器）：
- before（W16a 基线表）：fps_avg 59.3 / primitives_avg 43935 / nodes_avg 698 /
  visible_instances_avg 422。
- after（W16b，YUKIKAZE_PERF_MODE=recon 8s）：fps_avg 59.88 / primitives_avg 43971 /
  nodes_avg 699 / visible_instances_avg **414**（−8：超 20km 设施现按剔除纪律隐藏——
  内联时代恒可见；合并未增加实例数）。+36 三角形 = bucket 网格面数与 12 面 BoxMesh
  之差；fps 受 vsync 封顶不变。

**回归注记**：W18 性能钩子提交曾误删 _ready 的 DEMO 1/2/3 自动启动 if（本回合截图
暴露标题滞留），已恢复并重验；36/36 套件全绿、--quit exit 0、--import 零告警；
DEMO=2 回归截图与基线一致（shot_w16b_recon.png；10.5 km 高度下合并设施网格为
地平线亚像素尺度，节点级可见性由 T21 与 harness 计数佐证）。

## PERF-LOWSPEC（低配渲染验证 / low-spec rendering validation）

W16a 基线在 RTX Spark N1X 真实 GPU 上测得（vsync 封顶 ~60）——本单元回答「低配机也能跑」
的真实图景：软件渲染路径可行性 + 兼容驱动基线 + 分辨率缩放曲线。

### 软件渲染路径调查（本机 Windows ARM64 实证）
- **渲染驱动探针**（`--rendering-driver` 实测）：`opengl3` → method **gl_compatibility**
  （NVIDIA GL ICD，硬件加速）；`opengl3_angle` → gl_compatibility（ANGLE/D3D11 → NVIDIA，
  硬件）；`d3d12` → forward_plus；默认 `vulkan` → forward_plus。`--rendering-method`
  的方法名为 **gl_compatibility**（非 compatibility）。
- **真软件光栅化不可达**：无 llvmpipe（Windows 不带软件 GL ICD，NVIDIA ICD 为硬件）、
  无 lavapipe（`C:/Windows/System32/vulkan/icd.d/` 空）、Godot 4 不自带软件光栅器
  （headless dummy 为 no-op 桩，非光栅化）。ANGLE 亦回落 NVIDIA D3D11（硬件）。
  → **最软件化可达配置 = gl_compatibility（opengl3/opengl3_angle）**，本机仍为 NVIDIA 硬件加速。
- **分辨率缩放杠杆**（harness 扩展）：`YUKIKAZE_PERF_SCALE=<0.25~1.0>`——
  content_scale_mode=2（CONTENT_SCALE_MODE_VIEWPORT，4.8 枚举实证；1=CANVAS_ITEMS）
  + factor + 显式 content_scale_size=窗口×scale（factor 不自动推算 css，实测）。
  低分辨率光栅化后上采样窗口。驱动/方法/vsync/分辨率走命令行
  （`--rendering-driver opengl3`、`--disable-vsync`、`--resolution 1280x720`）。

### 低配基线 → 性能附录 T3（gl_compatibility + scale 0.5 = 640×360 光栅化，vsync off 无封顶，
### terrain 129² 默认，1280×720 窗口；两遍独立 10s 运行，机器有并发负载 → ±10-25% 波动）。

最重模式（banshee 56.4k 三角形）最差一遍 450 fps = 60 目标 **7.5×**；全模式最差 343 fps
= **5.7×**。vsync 开（W16a 同律）时封顶 ~60——本表为无封顶真实能力。

### 分辨率缩放曲线 → 性能附录 T4（banshee，gl_compatibility，vsync off）。

**曲线平坦（0.25→1.0 仅 ~±10% 且噪声主导）→ 瓶颈非填充率，为 draw-call/每帧开销**
（425 可见实例 ≈ 425 draw call @ GL）——与 W16a backlog「draw-call 压缩优先」一致。
驱动对照（scale 1.0，banshee）：vulkan forward+ ~585 vs gl_compatibility ~475-501
→ 兼容驱动开销 ~1.2×（可接受）。CPU-only 对照（dummy 驱动，banshee）：1121 fps
→ CPU 逻辑非瓶颈；光栅化 + 驱动提交为成本主体。

### README「低配机也能跑」判定
- **本机成立且余量大**：兼容驱动 + 640×360 全模式 ≥343 fps（5.7× 目标）；vsync 开 ~60。
- **真低配（核显/旧 GPU）外推**（推断，非本机实测——无软件路径可测）：游戏为 draw-call
  bound（非填充率 bound）→ 单纯降分辨率收益有限（曲线平坦实证）；弱 GPU 上 1280×720
  可能跌破 60，640×360 + 兼容驱动在 5.7× 余量下大概率维持——**主张成立，但低配优化的
  真正杠杆是 draw-call 压缩**（设施合并 df2f807 先例 / 敌机 LOD / 实例化 / YUKIKAZE_CULLTEST
  剔除钩子），其次才是分辨率缩放 + terrain 网格（YUKIKAZE_TERRAIN_GRID=65）+ 喷焰 perfLevel 门控。
- **「低配模式」开关建议**（记录，未实现）：值得做——组合 content_scale 0.5-0.75 +
  TERRAIN_GRID 65 + perfLevel 喷焰门控（已有）+ CULLTEST 剔除（钩子已留）；预期收益以
  draw-call 削减为主（合并/LOD/剔除），分辨率缩放为次（曲线平坦实证）。实现归属 main.gd
  所有者（设置面板 + 环境变量注入，与 YUKIKAZE_PERF_* 同律）。

### 工具与复现
- `tools/perf_harness.gd` 扩展（YUKIKAZE_PERF_SCALE + JSON 增 scale/content_scale_mode/
  content_scale_size/window_size/viewport_size/rendering_method/rendering_driver/video_adapter；
  默认 scale=1.0 不锁定 → W16a 行为不变，向后兼容）。配置标志方案（非新工具文件）。
- 复现：`YUKIKAZE_PERF_MODE=<mode> YUKIKAZE_PERF_SCALE=0.5 YUKIKAZE_PERF_OUT=<json>
  C:\pinoeer\tools\godot\godot.exe --path <godot dir> --rendering-driver opengl3
  --disable-vsync --resolution 1280x720 res://tools/perf_harness.tscn`。
- 度量怪癖（沿 W16a）：primitives = ArrayMesh 三角形和（PrimitiveMesh/BoxMesh 无
  surface_get_array_len → 计 0，与 W16a 同律可比）；mode 0 时 content_scale_size 字段
  报告陈旧值（1152×648），实际光栅化尺寸看 viewport_size；mode 2 时光栅化尺寸 = css。

## W23 — 触摸完整会话测试 + 真机验证规程 (DONE, touch_gameplay_test 5/5)

**tests/touch_gameplay_test.gd（新）**：headless SceneTree 全会话模拟（与 scene_test
T16 同合成 InputEventScreenTouch/ScreenDrag 注入）：
(a) 左 45% touch-down 设摇杆原点+索引；5px drag 不越 8px dead-zone（杆量保持零）；
(60,−60) drag → 归一化杆量 → held pitch/roll → flight quat 响应（dot 差 >1e-8）；
(b) 释放 → _touch_vec 归零、_touch_stick_idx 清除；
(c) 右开火区单指 fire_count 1 且 p_bullets 生成；双指 2；抬一指 1；全抬 0；
(d) 左 drag + 右 tap 同会话：杆量与开火独立响应（子弹增量 >0）；
(e) 屏心（非摇杆区）touch+drag 不动杆量（drag 仅认摇杆索引）。
exit 0 iff pass。**main.gd 触摸修复**（W23 授权范围）：新增 _touch_stick_idx——
ScreenDrag 仅摇杆索引驱动杆量；摇杆释放归零杆量（此前任意 drag 均改杆量、释放
不归零）。

**真机验证规程（Android/iOS）**：
1. **mobile export preset 现状：不存在**——export_presets.cfg 仅 preset.0 Windows
   Desktop + preset.1 Linux。补法：Project → Export → Add → Android（iOS 同）；
   [整合修正：preset.2 Android 已落地 22fb2ed；工具链 + APK 导出成功 3062120（见 MOBILE
   工具链节）。]
   设 package name / keystore debug / min SDK ≥ 24；Godot mobile 需 android SDK +
   JDK + export templates 安装（`--headless --export-release Android <apk>`）。
2. 安装后手势清单：① 左半屏按住拖动 = 虚拟摇杆（观察 HUD 姿态/roll 响应与
   地形相对运动）；② 右半屏点按 = 开火（观察 p_bullets/弹光与通讯行）；
   ③ 双指同点右半屏 = 连发保持（抬一指不停火）；④ 摇杆按住时右指开火 = 双系统
   并行；⑤ 屏心点按不应改变飞行姿态。
3. 观察点：HUD SPD/ALT 与姿态条随摇杆变化；开火时 GUN 计数下降；多指抬起后
   GUN 恢复；dead-zone 内微动不产生姿态输入。
4. 无真机时替代：emulator（Android Studio AVD）重放上述手势；或本测试的合成
   事件回放（已覆盖律层）。

**验证**：touch_gameplay_test 5/5；38/38 套件全绿；--headless --quit exit 0；
--import 零告警（.uid 随提交入库）。

## W19 敌机距离 LOD（scripts/model/enemy_model.gd + scripts/game/enemy_manager.gd）

三档保真度（tier0 全量 / tier1 中去 greebles+边线+座舱细节 / tier2 极简轮廓盒），
锚点/前向同构：同 _center_fill 枢轴（bbox 中心=原点）、同归一化标量 s（取自全量 fill，
tier1/2 不重算 → 换档无缩放 pop）。tier1 = 面积过滤（LOD_AREA_MID 0.35 m² 以下三角形丢弃，
去边线网格）；tier2 = 轮廓盒（12 三角形，bbox 跨度×s）。ew 云/环 tier1 保留（轮廓辉光），
tier2 去除；dk 0.32× 根缩放三档同施。

- **enemy_manager.gd 换档律**：<5 km tier0 / 5-12 km tier1 / 12-20 km tier2 / >20 km 剔除
  （CULL_DIST 外界不变）；迟滞 ±500 m（阈值带两侧 500 m 内不换档防边界抖动）；节流 0.5 s
  防 thrash；换档只换 model_body 的 mesh 资源与 scale（节点池化保留）；_lod=-1 标记新获节点
  首档无迟滞直派。lod_tiers() 暴露 vid→tier 供测试/集成观测。
- **实测三角形**（inventory）：delta 108/42/12、faf 96/49/12、dk 96/49/12、mimic 108/42/12
  （t0/t1/t2）。锚点中心偏移：tier1 ≤0.8 m（面积过滤去除极值 greeble 所致，容差 1.5 m 内）、
  tier2 0.0 m（盒以枢轴中心构建）。
- **性能（perf_harness recon 10s 窗体）**：before（stash 还原）primitives_avg 43971 / fps 59.6
  (min 58.4)；after primitives_avg 43971 / fps 60.0 (min 60.0)。harness recon 场景敌机均 <5 km
  → tier0 no-op（差 0，设计如此）；中距负载削减按 inventory 计：8 km 敌机 108→42（−61%）、
  16 km 敌机 108→12（−89%）/架。
- **tests/enemy_lod_test.gd**（headless，退出码 0/1）：(a) 四机型三档三角形单调递减且 >0；
  (b) 三档 bbox 中心同构 ≤1.5 m；(c) manager 3/8/16 km → tier 0/1/2、22 km 剔除（visible=false）；
  (d) 迟滞 ±300 m 振荡不换档、±700 m 穿越换档；(e) 全档变换有限。

## LOW-SPEC（低配模式配置模块 / 逻辑半）

`scripts/game/low_spec.gd`（class_name LowSpecMode，纯逻辑——无 Node/viewport 访问）+
`tests/low_spec_test.gd`（headless，退出码 0/1）。PERF-LOWSPEC（a9a593c）判定「低配模式
值得做」后的配置计算半；**应用半 = main.gd 所有者 handoff**（见下）。

### 契约
- `config(low: bool) -> Dictionary`——6 键：content_scale_mode / content_scale_factor /
  terrain_grid / perf_level_target / cull_dist_scale / lod_bias。
  - **low=true**（YUKIKAZE_LOWSPEC 激活）：mode **2**（CONTENT_SCALE_MODE_VIEWPORT——
    perf_harness a9a593c 实证枚举：0=DISABLED/1=CANVAS_ITEMS/2=VIEWPORT）、factor **0.6**、
    terrain_grid **65**、perf_level_target **1**、cull_dist_scale **0.75**、lod_bias **1**。
  - **low=false**（W16a/W16b 基线）：mode 0、factor 1.0、grid 129、perf 0、cull 1.0、lod 0。
- `cull_dist(cfg) -> float`——law：cull_dist_scale × 20000（FAC_CULL_DIST/CULL_DIST 基距；
  low → 15000，基线 → 20000）。
- `from_env() -> Dictionary`——YUKIKAZE_LOWSPEC（1/true/0/false/缺省；大小写/空白不敏感）
  + 可选 YUKIKAZE_LOWSPEC_SCALE 覆盖（生效时强制 mode=2——显式缩放即显式意图；钳制
  [0.05,1.0]；无效忽略）。纯解析核 `from_env_values(low_val, scale_val)` 可测。

### 推荐值依据（PERF-LOWSPEC 实证）
游戏为 **draw-call bound**（缩放曲线平坦：0.25→1.0 仅 ±10% 噪声；425 可见实例 ≈ 425 GL
draw call）→ 分辨率缩放（0.6）是**弱杠杆但廉价**（一行 viewport 设置）；真正的 draw-call
削减器：terrain 网格 129→65（地形三角形 ~1/4）、喷焰 perfLevel ≥1 门控（jet_flame.gd
detail_hidden——跳过外羽流+马赫环）、剔除 20km→15km（远端实例更早退出渲染）、LOD 粗一档
（W19 t0→t1）。

### HANDOFF（main.gd 所有者应用——本模块不触 Node）
1. `var cfg := LowSpecMode.from_env()`（或 config(bool)）。
2. viewport：cfg.content_scale_mode → root.content_scale_mode；factor → content_scale_factor
   + **显式 content_scale_size = 窗口 × factor**（factor 不自动推算 css——a9a593c 实证）。
3. terrain grid：YUKIKAZE_TERRAIN_GRID 同律注入 cfg.terrain_grid（main.gd 环境钩子已读）。
4. 喷焰：运行时 perf_level = max(运行时, cfg.perf_level_target) 后传 jet_flame。
5. 剔除：facilities.cull_visuals(..., cull_dist = LowSpecMode.cull_dist(cfg))；
   enemy_manager CULL_DIST 外界同步（W19 档位带随动）。
6. 敌机 LOD：W19 档位计算后 + cfg.lod_bias（t2 封顶 clamp）。

## CI godot job 套件并行化（.github/workflows/ci.yml godot job）

- **并行**：`xargs -P 4`（ubuntu-latest = 4 核）并发跑 godot/tests/*_test.gd；每套件独立
  日志 /tmp/<name>.log + 失败 tail + `SUITE <name> rc= duration=` 摘要行；失败写入
  /tmp/par_failed.txt，循环后非空 → 作业 exit 1（失败语义与串行版一致）；单套件 timeout 240 保留。
- **隔离机制（实证）**：Godot 4.8 CLI 无 --userdir 旗标（--help 实证）；Linux userdir 走
  XDG_DATA_HOME → 每实例独立 /tmp/gud-<suite>。项目 .godot 导入缓存为只读共享（--import
  步骤先行构建；-s 运行只读消费）——本地 N=4 三轮全绿无 stomp/无误判。
- **墙时**：[整合修正] 串行 34s / 并行 7-12s 为 29 套件时实测；当前 47 套件并行 ~13-31 s；
  CI godot job 全作业（含下载+sha512+导入+并行套件）实测 21 s（run 51746829423）。
- **flake**：并行 N=4 三轮 + 编码验证轮全绿——历史 scene_test 负载 flake 未在 N=4 复现，
  无需序列化或容差调整（记录为观察结论）。

## MOBILE — Android 导出预设（W23 follow-up：触摸真机验证就绪）

**预设**：export_presets.cfg `preset.2 "Android"`——package `net.sakiko.yukikaze`
（上游 Sakiko214 命名空间；app name Yukikaze；version 1.0.0/1）；min_sdk 24 /
target_sdk 34（W23 规程下限）；landscape + immersive（游戏横向）；architectures
arm64-v8a（本机 ARM64 主目标）+ armeabi-v7a + x86_64；非 gradle 默认构建
（use_gradle_build=false，android_release.apk 模板签名）；无自定义权限（默认集）；
export_path build/android/yukikaze-android.apk。
[整合修正 3062120：非 gradle 构建下 min_sdk/target_sdk 覆盖键被移除（"最小 SDK 只有在
启用使用 Gradle 构建时才能覆盖"）——min-sdk 24 由 Godot 4.8 android 模板自带，
target/compile SDK 36 由模板+build-tools 决定。]

**工具链现状（2026-12-25 实测）**：
| 项 | 状态 |
|---|---|
| Godot 4.8 Android export templates | **已装**：%APPDATA%/Godot/export_templates/4.8.stable/{android_debug.apk, android_release.apk, android_source.zip}（C:/pinoeer/tools/godot/Godot_v4.8-stable_export_templates.tpz 同源） |
| JDK（java/keytool） | **缺**：无 JAVA_HOME、PATH 无 java/keytool；winget Temurin17 与 Microsoft.OpenJDK.17 均 exit 1618（Windows Installer 忙/挂起态，msiexec 未驻留）——本机 MSI 通道暂不可用，需修复 Installer 服务或改 zip JDK |
| Android SDK（platform-tools/build-tools） | **缺**：无 ANDROID_HOME、%LOCALAPPDATA%\Android\Sdk 不存在、无 adb/sdkmanager |
| debug keystore | 未生成（Godot 首次签名导出经 keytool 自建——需 JDK 先到位；cfg keystore/* 留空即走默认） |

**导出尝试（实证错误）**：`godot_console --headless --path godot --export-debug Android <apk>` →
「Java SDK 设置无效。」「找不到 Android SDK 包 'platform-tools'。」→ 缺口即 JDK +
Android SDK（platform-tools/build-tools）两项；模板齐备。

**补齐步骤**：① JDK 17（winget EclipseAdoptium.Temurin.17.JDK，或 zip 解包设
JAVA_HOME/PATH）；② Android SDK cmdline-tools → `sdkmanager "platform-tools"
"build-tools;34.0.0" "platforms;android-34"` + `sdkmanager --licenses`；设 ANDROID_HOME。
③ 重跑导出命令即得 APK。

**导出命令**：
`C:\pinoeer\tools\godot\godot_console.exe --headless --path <godot-dir> --export-debug Android build/android/yukikaze-android.apk`
（release：`--export-release Android`）。

**真机安装/运行**：USB 调试开启后 `adb install -r yukikaze-android.apk`；或
APK 直传（文件分享/Google Play 私有测试轨）。运行后按 W23 手势规程验证：左半屏
拖=虚拟摇杆、右半屏点按=开火、双指=连发保持、摇杆+开火并行、屏心点按不动姿态。

## LOW-SPEC 接线（main.gd 应用半 / YUKIKAZE_LOWSPEC 开关生效）

LowSpecMode（d4ddd6f）配置半的 main.gd 应用半——6 步 handoff 全部落地：
1. `_ready`：`_lowspec_cfg = LowSpecCls.from_env()`（YUKIKAZE_LOWSPEC + 可选
   YUKIKAZE_LOWSPEC_SCALE）；`_lowspec_active` 由 cfg 偏离基线判定。
2. viewport：mode==2 时 content_scale_mode=2 + factor + 显式 css=窗口×factor
   （a9a593c 实证：factor 不自动推算 css）。基线不触碰 → 行为逐位同现状。
3. terrain grid：cfg.terrain_grid≠129 且无 env/命令行覆盖时喂入
   YUKIKAZE_TERRAIN_GRID 同律（优先级：命令行 > env > cfg）。
4. 喷焰：`perf_level = max(运行时, _lowspec_perf_floor)`（_p2d_post_tick）。
5. 剔除：facilities.cull_visuals 第 4 参 = `_lowspec_cull`（15km）；敌机 cull 外界
   随动 = `_lowspec_apply_em()` 后处理（enemy_manager 只读——超 15km 节点+光束隐藏，
   W16b 可见性切换纪律复用）。
6. 敌机 LOD：manager 真档位 `_lod` + `_lowspec_lod_bias` 粗化（clampi 0..2 封顶）→
   EnemyModel.lod_part 网格重应用（`_lod_applied` 跟踪防重复赋值；manager 迟滞作用于
   真档位，不互相干扰）。

**回归验证**：基线（LOWSPEC 缺省）scene_test TL-baseline 中性断言（mode 0/grid 129/
floor 0/cull 20000/bias 0）+ 全 38 套件绿。低配（=1）TL-low/TL-low-em：viewport 0.6/
grid 65/floor 1/cull 15000/bias 1 + synth 敌机 LOD 0→1 + 16km cull override。

**窗口化低配截图**（YUKIKAZE_LOWSPEC=1 + DEMO=4 + YUKIKAZE_SHOT 用户参数）：渲染正常
——HUD/雷达/目标框/地形齐全；地形 65² 网格面片明显更粗（低配网格生效）；0.6 上采样
轻微软化（预期）。

**perf 对照**（recon，vulkan，vsync off，10s，1280×720）：低配 primitives **18908 vs
基线 43971（−57%**，terrain 65² 削减主导）；visible_instances 390 vs 414（−6%，15km
cull 生效）；fps 743.8 vs 805.2（−7.6%，±10% 噪声带内——0.6 上采样合成开销；与
a9a593c「draw-call bound、缩放弱杠杆」结论一致：真实收益在 triangles/instances 削减，
非 fps）。

## MOBILE 工具链补齐 + APK 导出成功 (W24, 2026-12-25)

**JDK（zip 绕过 MSI 1618）**：Temurin 17.0.21.1+2 → `C:/pinoeer/tools/jdk17/`
（github adoptium/temurin17-binaries release zip；adoptium API 当日离线）。
java -version / keytool 验证通过。debug keystore 经 keytool 生成于
`%APPDATA%/Godot/keystores/debug.keystore`（alias androiddebugkey / pass android /
RSA SHA256withRSA）——Godot 编辑器设置默认路径即此。

**Android SDK（cmdline-tools zip）**：`C:/pinoeer/tools/android-sdk/`
（cmdline-tools/latest + platform-tools + build-tools 34.0.0/36.1.0 +
platforms android-34/36；sdkmanager --licenses 全接受）。Godot 编辑器设置的
android_sdk_path / java_sdk_path 经 junction 指向：
`%APPDATA%/Godot/android-sdk → C:/pinoeer/tools/android-sdk`、
`%APPDATA%/Godot/java-sdk-17 → C:/pinoeer/tools/jdk17`。

**导出成功**：`JAVA_HOME=C:/pinoeer/tools/jdk17 ANDROID_HOME=C:/pinoeer/tools/android-sdk
godot_console --headless --path godot --export-debug Android <apk>` →
debug APK **84 198 604 B（~80 MiB）**；aapt2 dump badging 验证：
package `net.sakiko.yukikaze`、versionCode 1、versionName 1.0.0、
compileSdk/targetSdk 36、sdkVersion（template min）24。
APK 落 `godot/build/android/yukikaze-android.apk`——**build/ 在 .gitignore（:6）**，
故 APK 不入库（80 MiB 构建产物；需要时按上述命令再生）。

**预设修正**：非 gradle 构建下 min_sdk/target_sdk 不可覆盖（"最小 SDK 只有在启用
使用 Gradle 构建时才能覆盖"）→ preset.2 移除 gradle_build/min_sdk/target_sdk 两键；
min-sdk 由 Godot 4.8 android 模板自带（24，满足 W23 规程）；target/compile SDK 36
由模板+build-tools 决定。

**真机安装**：USB 调试 + `adb install -r build/android/yukikaze-android.apk`；
或 APK 直传/Play 私有轨。运行后按 W23 手势规程验证触摸接线（左摇杆/右开火/
双指连发/并行/屏心不动姿态）。

## 性能附录（历史基线合并矩阵；当前基线见「当前状态」块）

| # | 时代/仪器 | mode | prims | vis inst | fps_avg | 注 |
|---|-----------|------|-------|----------|---------|----|
| T1 | W16a 基线（窗体 RTX，vsync） | title | 0 | 1 | 59.7 | UI-only |
| T1 | W16a | recon | 43935 | 422 | 59.3 | W16b 接线前 |
| T1 | W16a | faf | 39735 | 321 | 59.9 | |
| T1 | W16a | banshee | 56315 | 433 | 59.9 | 三角量最大 |
| T2 | W16b 后（设施合并+剔除） | recon | 43935→43935 | 422 | 59.3/60.0 | 生成距离 <20km 窗内无剔除触发 |
| T2 | W16b 后 | faf | 39735→39697 | 321→320 | 59.9/59.6 | 抖动 |
| T2 | W16b 后 | banshee | 56315 | 433 | 59.9/59.6 | |
| T3 | PERF-LOWSPEC a9a593c（gl_compat 0.5，vsync off） | title | 0 | 1 | ~1899 | 两遍均值 |
| T3 | PERF-LOWSPEC | recon | 43971 | 414 | ~592 | |
| T3 | PERF-LOWSPEC | faf | 39772 | 314 | ~384 | 最差遍 343 |
| T3 | PERF-LOWSPEC | banshee | 56351 | 425 | ~501 | 缩放曲线平坦 ±10% |
| T4 | 缩放曲线（banshee，gl_compat，vsync off） | 0.25/0.5/0.75/1.0 | — | — | 515 / 551·450 / 512 / 501·521 | 瓶颈非填充率 |
| T5 | W19（stash A/B，recon） | recon | 43971 | 414 | 59.6→60.0 | LOD 于 <5km no-op（设计） |
| T6 | 997b506 低配接线（0.6/grid65/cull15k/bias1，vsync off） | recon | 18908 | 390 | 743.8 | −57% prims vs 基线 |

调和注：T1/T5 的 recon 43935/422 与 T2/T3 的 43971/414 之差 = W16b 设施 bucket 网格 +36 三角
与 −8 超距设施实例（W16b 节注）；当前单一基线 = 当前状态块（43971/414/60.0）。


## WINDOWS — 主交付物 + Windows QoL 适配 (DONE, scene_test 24/24)

**主交付物**：Windows Desktop 导出（export_presets.cfg preset.0；embed_pck + console
wrapper；export_path build/windows/{name}.{arch}.{platform}.exe）。本轮实证：
headless re-export → `win_primary.exe`（112 347 808 B）→ 窗口化跑至标题
（win_title.png 与基线一致）；Android/iOS 为未来项（APK 已在
godot/build/android/yukikaze-android.apk，build/ gitignore，供后续真机验证）。

**调查结论（适配前状态）**：(a) 无全屏/窗口切换键（无 F11/Alt+Enter、无
window_set_mode 调用）；(b) 标题设置仅 sens/vol/diff/hud/invert——无分辨率/画质
选择器；(c) project.godot 无 [display] 节——默认窗口 1152×648、stretch 禁用；
(d) 窗口默认可 resize，HUD/overlay 经 to_screen 逐帧活视口适配 resize（安全）。

**新增 QoL（additive，main.gd）**：
- **F11 / Alt+Enter 全屏切换** `_toggle_fullscreen()`：记住窗口尺寸/位置以便还原；
  进全屏时 viewport content_scale_mode = CANVAS_ITEMS + aspect KEEP（UI 随分辨率
  缩放——实证 3840×2160 标题清晰可读 win_full.png）；退全屏回 stretch 中性
  （TL-baseline 低配基线契约 mode=0，project.godot 保持无 [display] 节以免扰动）。
- **YUKIKAZE_FULL=1**（env 或 `--` 参数）：启动即全屏（截图/演示用钩子）。
- 枚举基类实证：ContentScaleMode/ContentScaleAspect 在 **Window** 类
  （Window.CONTENT_SCALE_MODE_* / Window.CONTENT_SCALE_ASPECT_KEEP），
  CanvasItem/Viewport 基类均无——ClassDB 探针实证。

**vsync × perfLevel 交互（文档）**：Godot 桌面默认 vsync 开 → ~60 fps 封顶
≥48 → perfLevel 0（喷焰全细节）；低配关 vsync 后 fps<34 → perfLevel 2
（jet_flame B16-2 门控外羽流+马赫环）——fps EMA 律（main.gd 0.95/0.05）与
low_spec perf_level_target 取 max 叠加，交互自洽。

**分辨率处理（文档）**：窗口 resize 安全（HUD 活视口）；全屏由 stretch 缩放；
标题分辨率选择器未加（title_ui 非本轮所有权）——记录为后续候选。

**验证**：scene_test 24/24；39/39 套件全绿（无新增失败）；--headless --quit
exit 0；--import 零告警；导出 exe 窗口化标题截图 + 全屏截图读验。

## WINDOWS QoL — 标题分辨率选择器 + 持久化 (DONE, scene_test 25/25)

**选择器（title_ui.gd）**：RES_ITEMS/RES_SIZES 常量五档——窗口默认(1152×648)/
1280×720/1600×900/1920×1080/2560×1440；OptionButton 复用难度下拉控件模式，行
「分辨率」插入设置盒（难度行后、HUD 行前）。item_selected → opts["res"]=i →
_apply_opts()（既有 ConfigFile user://yukikaze_opts.cfg 持久化链 + opts_changed 信号）。

**main.gd 接线**：opts_changed → _on_title_opts → _apply_title_resolution(i)：
窗口态立即 DisplayServer.window_set_size；**全屏态挂起**——写 _win_size_saved，
退出全屏由 _toggle_fullscreen 还原（F11/Alt+Enter 状态不被破坏）。_boot_apply_resolution()
于 _ready 首帧前读存储分辨率并应用（游戏以用户选择尺寸开启）。

**交互文档**：分辨率=窗口尺寸；F11/Alt+Enter=显示模式；low-spec content_scale=
内容光栅缩放（窗口尺寸 × factor）——三层正交无冲突；全屏中改分辨率挂起至退出。

**验证**：scene_test T25——选择器存在（5 项 OptionButton 递归搜索）、1920×1080
立即应用、持久化回环（存 res=2 → _boot_apply_resolution 还原 1600×900）、全屏挂起
交互（全屏中应用 1280×720 挂起 → 退全屏还原）；25/25；40/40 套件全绿（计数调和：
sibling tip 时 39/39 + yuki-audit gap-2 presentation_interaction_test = 40/40，全绿；含
yuki-audit window_size_test/label 修复——无新增失败）；--quit exit 0；--import 零告警。
**截图**：boot 存储 1600×900 → 窗口以 1600×900 开启、标题显示「分辨率 1600×900」
（win_title_1600.png 读验）；重导出 Windows exe → 标题含选择器（win_exe_title.png，
配置回默认后显示「窗口默认」）读验。

## WINDOWS 尺寸适配（issue-1 标签裁切修复 + window_size_test 回归）

多分辨率验证（win_resolution_report，Temp artifact）发现：雷达圆下双行标签栈中
僚机指令标签绘制于 `rcy+rr+36`，而 radar_layout 底边距 8 → `rcy = vp_h-104` →
标签 y = vp_h+10 **跨底边裁切（全高度皆然，800×600 最甚）**。

**修复（tactical_overlay.gd）**：radar_layout 底边距 `-8.0 → -32.0`（双行标签底边
= vp_h-9.5 / vp_h-33.5，全高度不裁切；雷达圆整体上移 24px，内部标签布局/顺序/
行距 24 保留）。标签偏移导出为常量 `LABEL_DY_SHOTS := 12.0` / `LABEL_DY_WING := 36.0`
（:38-39，:316-317 引用）供回归测试引用。**intended position 保留**：1280×720 双行
中心 = vp_h-38 / vp_h-14（完整可见——修复前僚机指令为跨边残影）。

**issue-2（≤800 宽顶栏相邻）**：顶栏几何在 hud_panel.gd（_panel(c, M, M, 224, 104)
:217 等）——非本单元所有权 → 记录为 ≤800px 已知 cosmetic 限制（固定像素面板宽 vs
窄视口；≤900px 宽时缩/堆叠任务面板为脚本 lane 缓解项）。

**tests/window_size_test.gd（新，headless，退出码 0/1）**：(a) 800×600/1280×720/
1920×1080 三尺寸 radar_layout 静态合成视口注入——双行标签底边 < vp_h + 雷达圆/右锚
在界内；(b) 1280×720 intended position 保留（双行中心 == vp_h-38/vp_h-14，1e-6）+
行距 24 + 顺序 + 底边距常量 32 护栏；(c) 合成视口注入（与 tactical_overlay_test 同律：
feed extras vp_w/vp_h；CanvasLayer _ready 延迟首帧——add_child 后 await 一帧，
scene_test 同律）三尺寸 feed 不崩 + 根含 Control 子节点。

**验证**：window_size_test 0 failures；全 39 套件绿；--headless --quit 0；--import 0
警告；窗口化 800×600/1280×720 截图（Temp cap_fix_*.png）——双行标签完整可见不裁切。
注：窗口化内部视口尺寸受 yuki-unity-probe 在飞 main.gd/project.godot WIP 扰动
（1600×900 / 1152×648 响应 800×600 / 1280×720 请求）——vp_h=600/720 的精确验证由
静态测试承担；截图验证标签栈可见性于实际渲染视口。

## WINDOWS 整合 UX 验证与打磨 (DONE, scene_test 26/26)

**a. 焦点丢失/指针锁**：main `_notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)` →
释放指针锁（CAPTURED→VISIBLE）；杆量防粘杆由 pointerlock_law 次帧 reset（locked=false
分支）实证；重锁循上游 5854 点击条件（_mouse_aim_tick 内 request_lock → CAPTURED，
_relock_count 可测试计数）。**音频决策（文档）**：最小化/遮挡时 Godot _process 与
音频继续、渲染停——与上游窗口化游戏语义一致，不做额外暂停。

**b. 全屏 × 分辨率**：F11/Alt+Enter 与分辨率选择器共享 _win_size_saved 挂起语义
（全屏中选择→退出全屏还原新尺寸）；T25/T26 覆盖律层回环；live 路径同函数
（_toggle_fullscreen 即测试调用者）。

**c. 游戏中期 resize**：YUKIKAZE_RESIZE=<w>x<h> 钩子（_demo_t≥1 时 window_set_size
一次）；win_resize_mid.png 实证 1600×900 下 HUD 四角重锚 + 3D 视口满填。

**d. 键盘焦点边**：游戏键全部 _game_built 门控（标题无游戏态不响应 P/O/T/K/F11）；
标题控件（滑杆/下拉）持焦点时经 Control grab 消费键，_unhandled_input 不触发 →
无键泄漏双向成立（文档化）。

**图标（已加）**：godot/icon.svg 程序化生成（六出雪花+刃形核心，游戏调色板
#0d1417/#7fd4e8/#e8f6fa/#bff0ff——零外部资产原则）；project.godot [config]
icon="res://icon.svg"；--import 零告警。

**ARM64 注记**：本机 RTX Spark N1X 为 ARM64 Windows；Windows Desktop 导出默认
x86_64（Prism 模拟运行——W9/W16a 基线均此路径实证）。Godot 4.8 模板含
windows_release_arm64.exe → ARM64 原生导出可行（预设 binary_format/architecture
="arm64"）；记录为未来项（x64 默认保留以覆盖无 Prism 依赖的环境）。

**验证**：scene_test 26/26（T26：失锁杆量 reset + 点击重锁律/主场景计数 + resize
参数——headless -s 下 Input.mouse_mode 为空操作，断言改律层+计数钩子）；40/40
套件全绿；--quit exit 0；--import 零告警；重导出 exe → 标题跑通。

## WINDOWS — ARM64 原生导出（本机原生运行）(DONE)

**能力发现**：Godot 4.8 Windows Desktop 导出支持 `binary_format/architecture="arm64"`
（模板含 windows_release_arm64.exe）；新增 **preset.3 "Windows ARM64"**（与 preset.0
x86_64 同构的独立命名预设——两种交付均可复现）。

**导出实证**：`--headless --export-release "Windows ARM64" build/windows/yukikaze-win-arm64.exe`
→ **100 415 488 B**；PE machine type 实证：arm64 exe = **0xAA64（ARM64 原生）**，
x64 exe = 0x8664（Prism 模拟路径）——struct 读 PE 头 e_lfanew+4 双 exe 对照。
ARM64 进程在 ARM64 OS 上为原生加载（Prism 仅介入 x86/x64-on-ARM64）。

**原生运行验证**：窗口化跑至标题（win_arm64_title.png 读验——标题/设置/分辨率
选择器完整）。

**交付物矩阵**：
| 机器 | 交付物 | 运行方式 |
|---|---|---|
| ARM64 Windows（本机 RTX Spark N1X） | build/windows/yukikaze-win-arm64.exe（preset.3） | 原生 |
| x64 Windows / 通用 | build/windows/*.x86_64.*（preset.0） | 原生或 Prism |
| Android 真机 | build/android/yukikaze-android.apk（preset.2，gitignore） | 原生 |

**APK/exe gitignore 决策**：build/ 在 .gitignore（:6）——exe/apk 为构建产物不入库
（arm64 exe 100 MB / x64 112 MB / apk 84 MB）；按上列命令再生。

**验证**：--headless --import 零告警（preset.3 解析通过）；40/40 套件全绿。

## 卫生扫查延迟项闭合（LCG 一致性 / b4 头注 / main.gd 延后注记）

**LCG 一致性（统一为 fmod 双精度路径）**：9657688 扫查发现的 weapons int64-exact LCG 与
banshee fmod LCG 双实现 → 统一为共享 `scripts/core/lcg.gd`（class_name YukikazeLcg，
fmod 路径：prod=float(s)·1103515245+12345 → fmod(prod,2^31)）。依据：上游 index.html 律
`s=(s*1103515245+12345)&0x7fffffff` 在 JS 中为 double 取整语义（乘积 >2^53），fmod 路径逐位
复现；平价注入律（weapons_parity :67-72 / gen_ref 参考）与 banshee 细节件本即 fmod——fmod 是
「已匹配更多测试期望」的一侧；weapons int64 为离群侧。各模块缺省种子保留（weapons
0x2545F491、banshee 1234567）；weapons_test 自注入 rng（Park-Miller holder）+ 不等式断言 →
默认序列未钉死，统一不破坏测试（40/40 绿实证）。weapons._rng 注入分支不变。

**b4_model.gd 头注刷新**：旧偏差注记①「Label3D 替代 canvas sprite」②「尾焰 deferred」均陈旧
——① 3b084da 已落地 Sprite3D+ImageTexture（_tag_texture 128×64 手排字形/billboard/TAG_POS）；
② W9 jet_flame 模块集成侧挂尾焰（main.gd _flame_b4）。头注已改写为当前状态。

**main.gd 延后注记（yuki lane，未编辑）**：9657688 扫查项——未用变量 `_prev_agl`(main.gd:95)
/`_demo4_started`(:107) 与生产路径常开 print（:344,722,803,833,840,859,862 等 stage/perf/
photo/demo 日志）延后给 main.gd 所有者（yuki lane）处理；本单元所有权不含 main.gd。

## LCG 统一收尾（finding A+B 闭合，refactor 提交）
- **委托**：enemy_ai（_rng 缺省支）、sfx_synth（noise_samples）、chase_camera（_rand_unit）
  三处私有 int64-exact LCG 副本全部委托 `YukikazeLcg`（fmod 双精度语义）——全树无模块
  再持私有 LCG 副本；缺省种子保留（0x2545F491 / 噪声 seed-0→0x2545F491 / 相机 _init 种子）。
- **混合流消解（finding B）**：main.gd:774 `_em.attach_state(_combat.st)` 不变；weapons 与
  enemy_ai 现共用 st["_rng_state"] 且同走 YukikazeLcg fmod——共享计数器为单一一致 fmod 流
  （原 fmod 写 × int64 步混合消解）。spawn_system:271 经 enemy_ai 间接受益。
- **测试更新：无需**——改后 40/40 全绿零编辑：enemy_ai_test 缺省路径断言为结构型（非值钉）、
  audio_test 噪声检查为确定性/种子敏感结构、注入式测试（parity/gen_ref/enemy rng_val）不受影响。
- 验证：check-only 0 错；全 40 套件绿；--quit 0；--import 0 警告。regression_consistency.md
  finding A（私有副本）+ B（混合流）闭合。

## 边界探针套件（覆盖缺口闭合，test 提交）
- `tests/boundary_probe_test.gd`（第 41 套件）闭合变异检查（suite_effectiveness.md）三簇缺口：
  1a 制导积分探针：MSL_TURN 2.4 vs 2.3 参考积分对照（观测旋转须匹配 2.4 参考）；
  1b 命中边界探针：目标 65 m（rr=70 未变异 / 60 变异后）须命中并扣 MSL_DMG=30；
  2a 门限环探针：敌机 patrol、foe 3150 m（3200 环内 / 3100 环外）须 patrol→intercept；
  2b 尾追前置点探针：dogfight 满收敛后航向须跟踪 0.9 前置点而非 1.0 前置点；
  3 飞行响应探针：满杆俯仰速率 > 1.2（FL pitchRate 1.25）、满下拉须夹于 -1.0（非 -0.9）、
  MAX_PITCH_RATE/MAX_ROLL_RATE 按值钉扎（该二常数在 tick 路径为死常数——活速率是
  FlightModel.FL 字面量 1.25/2.6；钉扎为文档化 FAF 满杆常数的契约保护）。
- 全部探针在未变异代码上绿（0 failures）；仅在对应变异存在时失败。

## 扩展变异电池（第二轮 8 模块 + 新缺口探针闭合）
- 第二轮变异（throwaway worktree @ 2608541 + --import）：M1 mission_flow regen 1.0→1.05
  （mission_flow_test 抓）、L1 low_spec cull_dist_scale 0.75→0.7（low_spec_test 抓）、
  P1 pod_scan POD_DOT_MIN 0.985→0.97（pod_scan_test 抓）；F1 facilities CIWS_MAX_RANGE
  5000→4500、R1 radio_bus FADE_OUT 0.6→0.4、H1 hud_data SCAN_TIME 2.0→1.6、
  W1 world_wrap HALF 24000→23500、E1 enemy_manager LOD_T2_NEAR 12000→11000 五者全绿＝缺口。
- 缺口闭合（boundary_probe_test.gd 扩展五探针）：CIWS 4700 m 选靶（5000 环内/4500 环外，
  priority-2 null 契约）；row_alpha fade=0.5 > 0（FADE_OUT 0.6/0.4 判别）；pod scanFrac
  scanT=1.8 → 0.9 非钳制 1.0（SCAN_TIME 2.0/1.6 判别，pod.on=true 门）；wrap HALF 23700
  不回绕（24000/23500 判别）；_lod_tier(11500)=1（LOD_T2 12000/11000 判别）。
- 全电池复跑（原 7 + 扩展 8 = 15 变异）全抓；未变异代码 0 failures、0 泄漏警告。

## 变异类别扩展（逻辑翻转/差一/符号错误收尾，test 提交）
- 第三轮变异（throwaway @ 2ef950a + --import；12 变异 = 3 类 × 4 模块）全抓 12/12：
  逻辑翻转 I1 weapons 末段条件反演 / I2 enemy_ai peaceful 门反演 / I3 pod_scan 锥内反演 /
  I4 facilities ciws alive 反演；差一 O1 weapons 齐射 n-1 / O2 radio MAX_ROWS 3→4 /
  O3 enemy_manager LOD_T1 5000→5001 / O4 world_wrap HALF 24000→24001；
  符号 S1 enemy_ai lead 项符号 / S2 weapons 侧向符号 / S3 pod_scan dot 符号 /
  S4 facilities 炮口侧偏符号。
- 新探针（boundary_probe_test.gd）：末段增援参考积分对照（term 开关）、peaceful 驻留 ingress、
  pod 锥内/背向确认对照、齐射计数+侧向次序、rows 上限、炮口侧偏符号；并扩展 lead 符号、
  LOD_T1/HALF 精确边界断言。_ref_angle 增加 hit-stop 复现（update_missiles 命中移除语义）。
- 有效性总账：常量/比较轮 15/15 + 类别轮 12/12 = 27/27 全抓；有效性故事跨变异类型闭合。

## 玩法接线缺口修复（gameplay-progression 验证发现）(DONE, scene_test 28/28)

**GAP1 — tick_banshee 子弹键（ genuine bug）**：glue.tick_banshee 读
`st.get("bullets", [])`，而活 combat 状态（combat_manager `_init_state`）的
玩家子弹键为 **p_bullets**（main/combat 全部读 p_bullets；活路径无任何写
"bullets" 处）→ 实玩中打女妖部位不掉血。修复：tick_banshee 改读 p_bullets。
**证伪**：未修代码下 T10/T27 必 FAIL（p_bullets-only 活形状无伤害）；修后绿。

**GAP2 — FAF terrain_h（ genuine bug，半死飞行律）**：faf_mode.update_faf_flight
`var thc: Callable = state.get("terrain_h", null)` —— typed 变量不接受 null，
活 faf_state 缺 terrain_h → 每帧在 275 行中断：地面滑跑/抬轮/撞地/地形跟随
全死（飞机停在 faf_enter 位置）。W5 只把 terrain_h 迁到 mf_state，glue 的 faf
相位却把 faf_state 传给 update_faf_world → 缺键。修复：start_faf 同一 Callable
同时写 faf_state 与 mf_state。修复后活 FAF 飞行律推进（T28：ab 按住 240 帧
speed 0→71.09）。

**捕获测试**：scene_test T27（活形状 p_bullets-only 驱动 tick_banshee → 部位
伤害必须登记）、T28（glue 构建的活 faf_state 直接驱动 update_faf_flight →
speed 必须推进）；T10 同步改用活键 p_bullets。未修演示：T10/T27 FAIL +
T28 每调用运行期中断；修后 28/28 全绿。

**验证**：41/41 套件全绿（含 yuki-audit mouse_binding_test）；--quit exit 0；
--import 零告警；窗口化 DEMO=6/DEMO=5 截图读验（女妖近距 + BANSHEE WARNING；
FAF 跑道接地 + 教程通讯行——冷启动接地为正确行为）。

## 鼠标轴接线修复（W-mouse-fix；上游锚点 C:/pinoeer/自制游戏/index.html 6647-6658 / 12370-12416）
- **左键机炮**（上游 6649/12379/12384，fireHeld 6538/6759）：main.gd `_unhandled_input` 鼠标分支按
  button_index 分派；recon 左键按住 = 机炮（`_mouse_fire_held` → held["gun"]）；faf 仅指针锁定下开火，
  未锁定第一击只锁定（pointerlock_law 消费 `_mouse_click` 重锁律不变）；松开清除。
- **右键导弹(侦察)/开镜(FAF)**（上游 6654/12385 与 6650/12381）：recon 右键 → `combat.fire_missile_now()`
  （与 just("missile") 同路径，combat_manager 新增公开入口，tick 分支改调它以单源）；faf 右键 →
  `glue.faf_state["fafZoomHeld"]=true` + `combat.st["faf_zoom_held"]=true`（HUD zoom 旗镜像）+ 目标追踪
  互斥退出（`_photo.toggle_tgt` force-off，上游 tgtCamForceOff('开镜')）；松开双holder清 false。
- **吊舱滚轮 FOV**（上游 12414-12416）：main `_pod_wheel()` → `glue.pod.zoom_wheel(scroll_down)`
  （pod on ∧ playing 门控；FOV 24-45 夹持在 pod_scan）。
- **顺带闭合的两个活接线洞**（控件文档承诺但 live 路径死的）：① project.godot `[_autoload]` → `[autoload]`
  —— 下划线节被引擎忽略，InputBus 从未注册，全部 bus 动作 live 失效；② main just 转发表补
  `pod_toggle/pod_zoom_in/pod_zoom_out`（glue 仅消费这三者，此前 V/3/Z/X 吊舱键 live 无效）。
- **测试 seam**：main `_mouse_lock_test_override`（-1 跟随引擎；headless 下 mouse_mode 写不入，
  锁定态经 seam 驱动）；`_mouse_locked()` 单点读取。
- **测试**：tests/mouse_binding_test.gd 六组（live 合成 InputEventMouseButton 经 parse_input_event）：
  (a) recon 左键机炮+松键清除 (b) recon 右键导弹 (c) V 吊舱+滚轮 fov 24-45 (d) faf 右键 fafZoomHeld 设/清
  (e) faf 锁定左键开火 (f) faf 未锁定左键不开火+重锁律消费点击；修复前 7 FAIL，修复后全绿。

## 活状态形状审计（live-state-shape audit）(DONE, scene_test 30/30)

**审计范围**：integration 面六模块（integration_glue / main / faf_mode /
combat_manager / pod_scan / world_wrap）的全部共享状态读取，对照活形状：
combat st（combat_manager._init_state + glue start_recon 补键 + enemy_manager
attach_state 共享同字典）、mf_state（mission_flow.make_state + start_faf 迁移）、
faf_state（glue start_faf + faf_enter）。probe 式别名/供给曾掩盖同类 bug 两例
（3e6908f），本轮系统排查。

**发现（ genuine，已修）**：
1. **main._hud_snapshot 的 score 键**：读 `_combat.st.get("score", 0)`，但活
   score 家在 **mf_state["score"]**（main:1345/1361 写；combat st 无写者）→
   HUD 分数恒 0。修：改读 mf_state。**T29** 捕获（未修 FAIL：0.0）。
2. **glue.tick 二次驱动 update_faf_world**：glue:263 对 faf_state 与 main:1317
   对 mf_state 各驱动一次——两状态共享 player/mstick/faf 内层键（引用迁移）→
   faf 飞行/计时每帧双积分（2× 速率）。修：删 glue 侧调用（main 单驱动并消费
   事件）。**T30** 捕获（未修 FAIL：glue.tick 后 faf t +0.016）。

**排除（模式条件/防御性，非 live bug）**：
- faf_state 缺 enemies/sam_sites/ciws 键：faf_mode 的对应读全部带守卫
  （get 默认空/!=null 判定）→ faf 自有 SAM/锁敌路径在活路径休眠，但 glue.tick
  的 sam 路径用活 enemies 每帧更新 sam_sites、combat 锁敌路径活 → 行为由活路径
  覆盖，非 dead behavior（键名 ciws vs ciws_ents 亦双方皆空，潜伏不显现）。
- faf_mode state.keys / pod_scan mimic 等读为模式条件键（写者仅在特定模式/
  实体存在时写）；get 默认值防御成立。
- combat 的 held/just 动作键（missile/flares/lock_cycle/pod_*）为调用方注入
  字典，非 st 键——grep 假阳性已排除。

**验证**：check-only 三文件 0 错；未修演示 T29/T30 双 FAIL、修后 30/30；
42/42 套件全绿；--quit exit 0；--import 零告警。

## 活输入路由补全（W-input-routing；接 W-mouse-fix 106be95 与 [autoload] 修复）
- **[autoload] 修复验证**：project.godot `[_autoload]`→`[autoload]`（106be95）后 InputBus 注册为
  `/root/InputBus` 活节点；无键盘双处理——单源审计：main.gd 直连 `_unhandled_input` 键
  （P/O/T/K/Esc/F/F11/Alt+Enter）在 bus 表中无消费者（bus 侧 inert 重复定义）；bus just 动作
  （H/M/4/5/6/9/X/G/B/R/C/导弹/干扰/锁定/吊舱）无直连 handler；Space 机炮仅物理键（bus 无 space 动作）。
- **死键接线**（此前 live 路径死、文档承诺）：main `_dispatch_just()` 单一来源分派——
  H→mf hud_visible+_hud.visible；M→_muted（既有消费者，补转发表即活）；4/5/6/9→_em.set_wing_cmd；
  X→mf yuki（active/cool 镜像上游 yukiToggle 7217-7222）；G→mf autorun（authority/state 重置）；
  B→mf b4_ent（active 翻转 + 无线电，上游 b4Toggle 7774-7778）；R→env_events.arm_rescue（combat st
  rescue_t）+ 逐帧 tick_rescue + 救援归队事件 + 救援期 assist 使能；C（FAF）→mf fafLook.on（+目标追踪
  互斥退出，上游 toggleFafLook 12810-12812）。转发表补 11 个 just 动作。
- **bus 模式门修复**：main 此前只 set_mode(RECON)——FAF 下 free_look/mouse_aim（FAF-only 门）永不生效、
  RECON-only 门在 FAF 不关。_on_mode_start faf 分支补 set_mode(FAF)（上游 6568：FAF 禁用 V/G/B 同语义）。
- **project.godot 审计（[autoload] 类静默忽略）**：全节核查 [autoload]/[application]/[input]/[config]；
  `[config] icon=` 为误置（Godot 期望 `[application]` 下 `config/icon`）→ 已移动并删除空 [config] 节；
  [input] 全部 keycodes 有效（W/S/A/D/Q/E/方向/Shift/Ctrl/数字/字母/Tab/~）；[application] 键合规。
- **测试**：tests/live_input_routing_test.gd——live 合成键事件（parse_input_event）驱动，"按一次翻一次"
  判别单源（双处理净不变）：H/M/4/5/6/9/X/G/B/R/3/Space/W（recon）+ C/P/Esc（faf 新实例）。
  修复前 11 FAIL，修复后 PASS；43/43 套件绿、--headless --import 零警告、--headless --quit 0。

## 标题 UI 活路由（W-title-routing；接 W-input-routing 2a18640）
- **逐元素核查**：模式按钮（雪风侦察/FAF/女妖观测）**live 有效**（pressed → mode_start →
  _on_mode_start，banshee = mode "recon"+true 变体，上游 setMode('recon', true) 同语义）；
  **难度下拉/HUD 显隐/反转 Y 此前 live 死**：main._on_title_opts 只应用分辨率，game_opts 恒默认值
  （mission_flow 62），weapons st["diff_mul"] 无写者，_setup_audio 硬覆 0.8 主音量。
- **修复**：_on_mode_start 在 start_game 后将 TitleUICls.opts_load() 的
  sens/vol/diff/hud/invert_y 注入 game_opts + hud_visible；_setup_combat 后喂
  _combat.st["diff_mul"] = MissionFlow.diff_mul（上游 diffMul 8710 敌伤系数）；_setup_audio 改读
  game_opts.vol；_on_title_opts 标题期 live 应用音量/HUD 显隐。持久化链（title_ui opts_save →
  user://yukikaze_opts.cfg）原本即活，未动。
- **测试**：tests/title_ui_test.gd——live 信号路径（OptionButton.item_selected.emit——Godot 4.8 的
  selected setter 不发 item_selected；CheckButton.button_pressed setter 自然发 toggled；Button.pressed.emit）：
  (1) 三模式按钮启动正确模式 (2) 困难 → 持久化 + game_opts.diff + diff_mul=1.35 (3) HUD 关 →
  入游戏 _hud.visible=false (4) 反转 Y → game_opts.invert_y=true（mouse_aim_law 消费键）。
  修复前 4 FAIL，修复后 PASS；44/44 套件绿、--headless --import 零警告、--headless --quit 0。

## 长会话 soak 泄漏验证（soak_test，第 43 套件）
- `tests/soak_test.gd`：加速模拟时间（默认 20 模拟分钟 @ dt=1/30 → 36000 tick，
  wall 实测 13.6s < 60s 预算）；`YUKIKAZE_SOAK_MINUTES=<n>` 环境变量可跑更长手动 soak
  （如 120）。采样 Performance.OBJECT_COUNT / MEMORY_STATIC 每 5% 会话；断言：
  三段均值增长有界（平台而非无界增长）、静态内存有界、回收回归（mgr.free() 后
  对象数回到基线+容差且低于会话均值——池/梁节点为 manager 子节点随之释放）。
- 泄漏调查结论：12 个套件的 "ObjectDB leaked at exit" 警告 = 测试 hygiene（创建的
  实例未 free，进程退出即回收；create+free 协议探针 delta ≤ 0 → 模块释放干净，
  池/梁节点 parent 于 manager）；非会话累积泄漏。修复一处排序 bug：
  enemy_manager_test 的 queue_free 在无帧循环下不执行 → 改 free()。
- 残余慢漂移（裸 manager 接线：异常实体无任务事件解析）：~2-4 obj/min
  （20min +89.7 obj / +0.81 MiB；60min +158 / +1.09 MiB）——会话尺度有界、平台断言
  通过；完整游戏循环中任务事件解析异常实体 → 接受记录，非泄漏。
- 其余套件退出期警告：测试实例、无害、接受记录（soak 平台断言证明非累积）。

## 最终活玩法复验 + 第 5/6 例同类缺口修复 (DONE, scene_test 32/32)

**复验（无掩蔽探针 gameplay_probe2.gd，tip fc0c4b6 + 本轮修复）**：
- RECON：pod 扫描 → confirm_done True（i=489）+ **mf_score 300 + HUD score 300.0
  活更新**（修复 c 活证）+ stdout SCAN CONFIRM。
- FAF：terrain_h 活携带（mf/faf 双 Callable True，修复 b，探针不再供给）；
  faf t 推进率 0.974 ≈ 1×（修复 d 单驱动）；飞行律活：ab 240 步 speed 0→71.09；
  导弹锁定 + 击坠 combat_kills 0→1、enemies_alive 4→3。
- BANSHEE：活 p_bullets 路径（无别名）经 weapons 女妖分支（修复 a 镜像）→
  ban_hp 800→620、parts_dead 0→2（探针 driver：demo6 停船 3000 m 超出机炮
  射程 1800 m，故每样本帧传送一枚活形状子弹入部位球并跑活 weapons update——
  已文档化，非状态键掩蔽）。
- CROSS-MODE：mf_state 全程 "playing"；无新增 SCRIPT ERROR（仅退出期 ObjectDB
  泄漏告警，headless -s 常态）。

**第 5 例同类缺口（活路径死分支，已修 + T31）**：weapons.update_bullets 的女妖
分支读 st["banshee"] + st["banshee_hit"] Callable——活路径无写者 → 分支恒死。
修：glue.tick_banshee 镜像 st["banshee"]=current + st["banshee_hit"]=部位球门控
callable（内扣部位 hp，weapons 扣 current hp，单次扣血）。T31 捕获（未修 FAIL）。

**第 6 例（活路径缺加分，已修 + T32）**：_on_scan_confirm 只打印 score+ 不加
mf score → HUD score 除教程/女妖外恒 0。修：confirm 时 mf_score += score_add。
T32 捕获（未修 FAIL 0->0）。

**T20 配置无关化**：stick 律期望按活 game_opts sens/invert_y 折算（标题配置
持久化使 sens 2.2/invert 随 user:// 配置浮动——T20 原硬编码期望在配置漂移后
假失败）。

**验证**：未修演示 T31/T32 双 FAIL、修后 32/32；45/46 套件绿——唯一红为
combinatorial_probe_test（yuki-audit 在途组合有效性测试：我方改动 stash 前后
均红（9 vs 2 FAIL，非确定性在途态），非本轮回归）；--quit exit 0；--import
零告警。

## UX 流程缝 capstone（W-flow-seam；接 W-title-routing 727a12d）
- **逐缝核查**（LIVE 合成事件）：(1) TITLE→MODE 有效（按钮 → mode_start → _on_mode_start）；
  (2) GAME→PAUSE 有效（Esc → PauseLayer 显 + mf state paused + _gtime 冻结 + 模拟冻结：
  暂停中按住 Space 不出弹）；(3) PAUSE→RESUME 有效（继续 → 层隐 + playing + 时钟恢复 + 机炮响应）；
  (4) PAUSE→MAIN MENU **缝裂**：`reload_current_scene` 报 "current_scene is null"——
  current_scene 仅引擎启动 main.tscn 时设置，嵌入/测试上下文（root.add_child）为 null →
  主菜单按钮在嵌入上下文不重载（真机启动流正常但缝依赖引擎隐式状态）；
  (5) RESTART FRESHNESS **缝裂**：InputBus 为 autoload，reload 后存活——held/just 残留跨轮泄漏
  （W 按住不释放重载后新轮仍见 move_pitch_up held）；
  (6) CROSS-MODE：修复后 faf 新鲜（bus FAF 模式、时钟归零、pod off）、faf→menu→recon 亦新鲜。
- **修复**（main._ready，幂等/安全）：① `get_tree().current_scene = self`（真机启动流幂等赋值；
  嵌入上下文使 reload_current_scene 可用）；② `bus.clear_all_state()`（清上一轮 held/just；
  press_counts 为度量按 bus 契约不清）。
- **测试**：tests/game_flow_test.gd 六组缝断言（含 W-按住-不释放 缝与模式切换泄漏）；
  修复前 5 FAIL，修复后 PASS；45/45 套件绿、--headless --import 零警告、--headless --quit 0。
- **结论**：两缝修复后完整用户流程（title→mode→pause→resume→menu→restart→cross-mode）robust。

## 跨系统交互/组合探针（residual-risk gap d；yuki-input，combinatorial_probe_test）

历史 bug 反复藏于跨系统/活接线缝（tick_banshee 键、FAF terrain_h、HUD score、faf 双驱动、
9 死键、[autoload]、鼠标轴）——单模块测试漏检缝。`tests/combinatorial_probe_test.gd`
（第 47 套件）以 LIVE 形状驱动真 update 循环（main.tscn + _on_mode_start + await
process_frame + 活状态变更），六组合全绿（38 断言 0 failures）：

- **P1 战斗中进行世界回绕**：活玩家以 `_fc_st["pos"]` 驱动（combat st player 为
  flight→combat 镜像）；越 ±24000 回绕触发（ww.wrap_count/last_dx=-48000）；全部已存在类
  一致平移（容差 300 m 吸收一帧自身运动）；在飞子弹/导弹/锁定幸存（锁定目标同一对象
  标记写穿证明）；无 NaN。
- **P2 战斗中低配翻转**：cull/LOD bias 活字段翻转不腐化战斗状态——锁保持律（alive+
  距离门，OTHER_LOCK_R=50000）与 cull 正交：15 km 环外/50 km 环内敌不被误解锁；导弹
  不受影响；武器仍命中（锁定价门通过）。
- **P3 多导弹 + banshee 部位损伤同时**：部位世界坐标 = bnd.pos+(ox,oy,oz)*1.5；玩家置于
  该点正后方 60 m 使活路径子弹命中部位球（banshee_hit callable）；两系统独立推进无串扰
  （部位 hp 递减、导弹在飞无腐化、无 NaN）。
- **P4 战斗中暂停/恢复**：`_gtime` 为暂停门控时钟（paused 早退冻结）；暂停期时钟/导弹
  冻结；恢复按帧 dt 推进（无漏 dt lump）、导弹无瞬移。
- **P5 战斗中救援计时**：R 武装 mid-combat（rescue_t=1.2）→ tick_rescue 逐帧跑 → 跨零
  rescue_end 置 0；战斗不受扰（导弹在飞、无 NaN）。
- **P6 带状态模式转换**：fresh-instance 模式门保持（bus RECON/FAF，2a18640）+ faf_active
  无泄漏；活局内 `glue.start_faf` 缝：faf_state 为机场生成形状（AF_Z+650、speed 0，无
  recon pos/speed 携带）；无 NaN。

**验证**：--check-only rc=0；--import 0 告警；--quit 0；全 47 套件并行绿（wall ~31 s）。
