# low_spec.gd — 低配模式配置模块（纯逻辑半；「低配模式」开关的逻辑侧）。
#
# 背景（PERF-LOWSPEC 验证 a9a593c 实证）：本机无软件光栅化路径，最软件化可达 =
# gl_compatibility；游戏为 **draw-call bound**（缩放曲线平坦：0.25→1.0 仅 ±10% 噪声）——
# 分辨率缩放是弱杠杆但廉价；terrain 网格 + 喷焰门控 + 收紧剔除 + 粗化 LOD 才是
# 真正的 draw-call 削减器。本模块计算推荐配置；**调用方（main.gd 所有者，handoff）
# 负责应用**（viewport content_scale_mode/factor、terrain grid、perfLevel floor、
# CULL_DIST、敌机 LOD bias）——本模块无 Node/viewport 访问。
#
# == 常数律（实证锚点）==
#   content_scale_mode 枚举（perf_harness.gd a9a593c 实证）：0=DISABLED、1=CANVAS_ITEMS、
#     2=VIEWPORT（低分辨率光栅化后上采样——分辨率缩放杠杆；factor 不自动推算 css，
#     调用方需显式 content_scale_size = 窗口 × factor）。
#   剔除基距 20000：facilities.gd FAC_CULL_DIST 638 / enemy_manager.gd CULL_DIST 36
#     （W19：<5km t0 / 5-12km t1 / 12-20km t2 / >20km 剔除；迟滞 ±500m、节流 0.5s）。
#     有效剔除距 = cull_dist_scale × 20000（low：0.75 → 15000）。
#   jet_flame perfLevel（jet_flame.gd 36-37）：detail_hidden = perf_level >= 1
#     （B16-2：≥1 跳过外羽流 + 马赫环）——perf_level_target 1 = 强制至少一级门控
#     （调用方取 max(运行时 perf_level, target)）。
#   terrain 网格：main.gd YUKIKAZE_TERRAIN_GRID 默认 129（352² 构建 9.9s > 3s 目标 → 129²）；
#     low 65（网格点 ~1/4 → 地形三角形 ~1/4）。
#   W19 LOD bias：lod_bias 1 = 强制粗一档（t0→t1、t1→t2；t2 保持 t2——调用方 clamp）。
class_name LowSpecMode
extends RefCounted

const CULL_BASE := 20000.0             # FAC_CULL_DIST / CULL_DIST（20 km）
const TERRAIN_GRID_DEFAULT := 129      # W16a/W16b 基线
const TERRAIN_GRID_LOW := 65           # 低配：网格点 ~1/4
const SCALE_MIN := 0.05                # 缩放 override 钳制域（与 perf_harness 同律）
const SCALE_MAX := 1.0

## 推荐配置。low=true：低配推荐值；low=false：W16a/W16b 基线。
## 键契约（调用方应用）：
##   content_scale_mode   0=DISABLED / 2=VIEWPORT（枚举见头注释）
##   content_scale_factor 光栅化缩放因子（0.05~1.0；mode=0 时惰性）
##   terrain_grid         地形网格单元数（YUKIKAZE_TERRAIN_GRID 同律）
##   perf_level_target    喷焰门控下限（调用方 max(运行时, target)）
##   cull_dist_scale      剔除距缩放（× CULL_BASE = 有效剔除距）
##   lod_bias             敌机 LOD 粗化档数（0/1）
static func config(low: bool) -> Dictionary:
	if low:
		return {
			"content_scale_mode": 2,             # CONTENT_SCALE_MODE_VIEWPORT
			"content_scale_factor": 0.6,
			"terrain_grid": TERRAIN_GRID_LOW,
			"perf_level_target": 1,
			"cull_dist_scale": 0.75,
			"lod_bias": 1,
		}
	return {
		"content_scale_mode": 0,                 # CONTENT_SCALE_MODE_DISABLED（W16a 基线不锁定）
		"content_scale_factor": 1.0,
		"terrain_grid": TERRAIN_GRID_DEFAULT,
		"perf_level_target": 0,
		"cull_dist_scale": 1.0,
		"lod_bias": 0,
	}

## 有效剔除距（law：cull_dist_scale × 20000；low → 15000，基线 → 20000）。
static func cull_dist(cfg: Dictionary) -> float:
	return float(cfg.get("cull_dist_scale", 1.0)) * CULL_BASE

## 纯解析核（无 env 依赖，可测）：low_val ∈ {"1","true"}（大小写/空白不敏感）→ low；
## 其余（"0"/"false"/空/任意）→ 基线。scale_val 非空且可解析 >0 → 覆盖 content_scale_factor
## 并强制 content_scale_mode=2（显式缩放即显式意图——单独设 SCALE 也生效）；
## 钳制 [SCALE_MIN, SCALE_MAX]；不可解析/≤0 → 忽略覆盖（保留 config 值）。
static func from_env_values(low_val: String, scale_val: String) -> Dictionary:
	var low := false
	match low_val.strip_edges().to_lower():
		"1", "true":
			low = true
		_:
			low = false
	var cfg := config(low)
	var sv := scale_val.strip_edges()
	if sv != "":
		var sc := sv.to_float()
		if sc > 0.0:
			cfg["content_scale_factor"] = clampf(sc, SCALE_MIN, SCALE_MAX)
			cfg["content_scale_mode"] = 2
	return cfg

## 环境变量入口：YUKIKAZE_LOWSPEC（1/true/0/false/缺省）+
## YUKIKAZE_LOWSPEC_SCALE（可选覆盖，见 from_env_values）。缺省 → 基线。
static func from_env() -> Dictionary:
	return from_env_values(
			OS.get_environment("YUKIKAZE_LOWSPEC"),
			OS.get_environment("YUKIKAZE_LOWSPEC_SCALE"))