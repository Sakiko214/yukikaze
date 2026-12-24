# terrain.gd — P1b：index.html 地形高度场闭包的 1:1 GDScript 移植（静态类，无 Node 依赖）。
#
# 来源：gen_ref.js 提取的 34 符号闭包中的地形部分（index.html @ dcc3586，逐字提取、绝不重打）：
#   变量行：T_L / T_BASE / SAND_CELL+SAND_N / AF_X+AF_Z / AF_BLEND / AF_SITE_OFFS /
#           AF_Y+afBaseReady / afSiteY+afFlatY+afSiteTgt
#   函数：clamp / cyc / smoothstep / terrainF / sandHash / sandNoise / afWrapD /
#         afDistRect / afInitBase / airportFlatten / sitePadFlatten / terrainHeightAt
# 全部算术为 double（Godot float = IEEE 754 double），运算顺序与 JS 源一致。
#
# 有记录的非 1:1 偏差（均为测试中性，见注释处）：
#   1) terrain_height_at(x, z) 必须显式传 z——JS 的 `z === undefined -> player.z`
#      是调用方状态；参考采样器（terrain_ref.json）永远传双坐标。
#   2) af_wrap_d 用 floor(d/T_L + 0.5) 表达 JS Math.round：在本域（|d/T_L| < 1）
#      二者逐位一致（含 -0 符号差异在后续算术中等值）。
#   3) sand_hash 逐步模拟 JS 整数语义：`|0` = ToInt32（截断+mod 2^32 有符号）、
#      `* 1274126177` 在 JS 中是 float64 乘积（>2^53 时舍入）——移植用 double 乘法
#      复现同一舍入、`^`/`>>` 前再 ToInt32、`>>> 0` = ToUint32。
#
# 平价验证：godot/tests/terrain_test.gd —— 1889 参考点 |h − ref| < 1e-9。
extends RefCounted

# ---- 常量（源：var 行，逐字对应） ----
const T_L := 48000.0            # var T_L = 48000, T_SKIRT = 2800, T_SEG = 128;（后两者非本闭包所需）
const T_BASE := 700.0           # var T_BASE = 700;
const SAND_CELL := 3000         # var SAND_CELL = 3000, SAND_N = 16;
const SAND_N := 16
const AF_X := 12200.0           # var AF_X = 12200, AF_Z = -6800;
const AF_Z := -6800.0
const AF_BLEND := 2000.0        # var AF_BLEND = 2000;
const AF_SITE_OFFS: Array = [[300, 440], [727, 40], [350, -420]]   # var AF_SITE_OFFS = [...]

# ---- 可变静态状态（源：AF_Y/afBaseReady、afSiteY/afFlatY/afSiteTgt 行） ----
static var af_y := 0.0            # AF_Y
static var af_base_ready := false # afBaseReady
static var af_site_y: Array = []  # afSiteY（每项 = AF_Y）
static var af_flat_y := 0.0       # afFlatY（airportFlatten 写入）
static var af_site_tgt := 0.0     # afSiteTgt（sitePadFlatten 写入）

# 测试用：把静态状态复位到声明初值（afInitBase 幂等，复跑结果不变——测试同时验证这一点）。
static func reset_statics() -> void:
	af_y = 0.0
	af_base_ready = false
	af_site_y = []
	af_flat_y = 0.0
	af_site_tgt = 0.0

# ---- 基础数学（源：clamp / cyc / smoothstep，逐字移植） ----

# function clamp(v, a, b){ return v < a ? a : (v > b ? b : v); }
static func _clamp(v: float, a: float, b: float) -> float:
	if v < a:
		return a
	if v > b:
		return b
	return v

# function cyc(n){ return Math.PI * 2 * n / T_L; }
static func cyc(n: float) -> float:
	return PI * 2.0 * n / T_L

# function smoothstep(a, b, x){ var t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); }
static func smoothstep(a: float, b: float, x: float) -> float:
	var t := _clamp((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

# ---- 周期值噪声（源：sandHash / sandNoise） ----

# function sandHash(ix, iz){ ... }（JS int32/float64 混合语义的逐步模拟，见文件头注释 3）
static func sand_hash(ix_in: int, iz_in: int) -> float:
	var ix := ((ix_in % SAND_N) + SAND_N) % SAND_N
	var iz := ((iz_in % SAND_N) + SAND_N) % SAND_N
	# var h = (ix * 374761393 + iz * 668265263) | 0;
	var h := _to_int32(ix * 374761393 + iz * 668265263)
	# h = (h ^ (h >> 13)) * 1274126177;  —— JS：int32 异或/算术右移后做 float64 乘法（可能舍入）
	var hx := h ^ (h >> 13)
	var prod := float(hx) * 1274126177.0
	# h = (h ^ (h >> 16)) >>> 0;  —— JS：先对乘积 ToInt32，再异或/右移，再 ToUint32
	var t := _to_int32(int(prod))
	var u := t ^ (t >> 16)
	if u < 0:
		u += 0x100000000
	# return (h % 1000) / 1000;
	return float(u % 1000) / 1000.0

# JS ToInt32：截断取整后 mod 2^32 按有符号解释（入参为 int64 精确值时等价）。
static func _to_int32(x: int) -> int:
	var m := x & 0xFFFFFFFF
	if m >= 0x80000000:
		m -= 0x100000000
	return m

# function sandNoise(x, z){ ... }
static func sand_noise(x: float, z: float) -> float:
	var fx := x / float(SAND_CELL)
	var fz := z / float(SAND_CELL)
	var ixi := int(floor(fx))     # JS Math.floor 返回整数值 double；int() 截断无损
	var izi := int(floor(fz))
	var tx := fx - float(ixi)
	var tz := fz - float(izi)
	tx = tx * tx * (3.0 - 2.0 * tx)
	tz = tz * tz * (3.0 - 2.0 * tz)
	var a := sand_hash(ixi, izi)
	var b := sand_hash(ixi + 1, izi)
	var c := sand_hash(ixi, izi + 1)
	var d := sand_hash(ixi + 1, izi + 1)
	var ab := a + (b - a) * tx
	var cd := c + (d - c) * tx
	return ab + (cd - ab) * tz

# ---- 高度场主体（源：terrainF，逐式逐序） ----

# function terrainF(x, z){ ... }
static func terrain_f(x: float, z: float) -> float:
	var h := 0.0
	# 域扭曲（周期整频）
	var wx := sin(z * cyc(3.0) + 0.9) * 2800.0 + sin(x * cyc(2.0) + 0.4) * 1900.0
	var wz := cos(x * cyc(2.0) - 0.6) * 2600.0 + cos(z * cyc(4.0) + 1.7) * 1600.0
	# 1. 大尺度丘陵/高原
	h += sin((x + wx) * cyc(2.0) + 1.3) * cos((z + wz) * cyc(3.0) - 0.7) * 410.0
	h += sin((x - z + wx * 0.5) * cyc(3.0) + 0.5) * 300.0
	h += cos((x + wx * 0.7) * cyc(4.0)) * sin((z + wz * 0.7) * cyc(4.0) + 2.1) * 205.0
	h += sin((x + z) * cyc(6.0) + 0.8) * 105.0
	# 2. 中尺度宽脊/宽谷
	var r1: float = 1.0 - abs(sin((x + wz) * cyc(6.0) + z * cyc(12.0)))
	var r2: float = 1.0 - abs(sin((z - x + wz * 0.6) * cyc(9.0) + 0.8))
	var r3: float = 1.0 - abs(sin((x + z + wx * 0.4) * cyc(14.0) + 1.9))
	h += r1 * r1 * 170.0 - 55.0
	h += r2 * 100.0 - 30.0
	h += r3 * r3 * 60.0 - 20.0
	var g1: float = 1.0 - abs(sin((2.0 * x + z + wx) * cyc(11.0) + 2.2))
	h -= g1 * g1 * 55.0
	# 3. 砂糖岩台地/白垩孤峰（软台阶）
	h += smoothstep(0.55, 0.85, sand_noise(x + wx * 0.3, z + wz * 0.3)) * 200.0 - 45.0
	h += smoothstep(0.70, 0.95, sand_noise(x - 2400.0, z + 1600.0)) * 100.0 - 18.0
	# 4. 小尺度起伏
	h += sin(x * cyc(41.0)) * cos(z * cyc(43.0)) * 20.0
	h += cos((x - z) * cyc(53.0)) * 13.0
	h += sin((x + z) * cyc(67.0) + 0.6) * 9.0
	# 软限幅
	if h > 900.0:
		h = 900.0 + (h - 900.0) * 0.32
	if h < -650.0:
		h = -650.0 + (h + 650.0) * 0.32
	return h

# ---- 机场/阵地压平（源：afWrapD / afDistRect / afInitBase / airportFlatten / sitePadFlatten） ----

# function afWrapD(d){ return d - T_L * Math.round(d / T_L); }
# Math.round ≡ floor(x + 0.5)（本域内逐位一致，见文件头注释 2）。
static func af_wrap_d(d: float) -> float:
	return d - T_L * floor(d / T_L + 0.5)

# function afDistRect(x, z, x0, x1, z0, z1){ ... }
static func af_dist_rect(x: float, z: float, x0: float, x1: float, z0: float, z1: float) -> float:
	var dx: float = max(x0 - x, 0.0, x - x1)
	var dz: float = max(z0 - z, 0.0, z - z1)
	return sqrt(dx * dx + dz * dz)

# function afInitBase(){ ... }（5 采样基准 + 阵地平台目标；确定性，任何调用顺序一致）
static func af_init_base() -> void:
	var s := terrain_f(AF_X, AF_Z) + terrain_f(AF_X + 600.0, AF_Z) + terrain_f(AF_X - 600.0, AF_Z) \
			+ terrain_f(AF_X, AF_Z + 700.0) + terrain_f(AF_X, AF_Z - 700.0)
	af_y = T_BASE + s / 5.0 + 25.0
	af_site_y = []
	for i in AF_SITE_OFFS.size():
		af_site_y.push_back(af_y)     # 阵地均在机场压平区内：平台目标 = 机场基准
	af_base_ready = true

# function airportFlatten(x, z){ ... }（压平权重写入 af_flat_y）
static func airport_flatten(x: float, z: float) -> float:
	if not af_base_ready:
		af_init_base()
	var lx := af_wrap_d(x - AF_X)
	var lz := af_wrap_d(z - AF_Z)
	var d1 := af_dist_rect(lx, lz, -260.0, 700.0, -1150.0, 1150.0)   # 跑道+滑行道+停机坪+机库/塔台主矩形
	var d2 := af_dist_rect(lx, lz, -200.0, 200.0, -1700.0, -1000.0)  # 进近走廊
	var d: float = min(d1, d2)
	af_flat_y = af_y
	if d >= AF_BLEND:
		return 0.0
	return 1.0 - smoothstep(0.0, AF_BLEND, d)

# function sitePadFlatten(x, z){ ... }（压台权重写入 af_site_tgt）
static func site_pad_flatten(x: float, z: float) -> float:
	if not af_base_ready:
		af_init_base()
	var lx := af_wrap_d(x - AF_X)
	var lz := af_wrap_d(z - AF_Z)
	var w := 0.0
	af_site_tgt = af_y
	for i in AF_SITE_OFFS.size():      # 135×180 足迹 + 边距，160m 过渡
		var off: Array = AF_SITE_OFFS[i]
		var ds := af_dist_rect(lx - float(off[0]), lz - float(off[1]), -77.0, 77.0, -100.0, 100.0)
		if ds < 160.0:
			var ws := 1.0 - smoothstep(0.0, 160.0, ds)
			if ws > w:
				w = ws
				af_site_tgt = float(af_site_y[i])
	return w

# ---- 权威高度（源：terrainHeightAt；偏差 1：z 必须显式传入） ----

# function terrainHeightAt(x, z){ ... }
static func terrain_height_at(x: float, z: float) -> float:
	var nat := T_BASE + terrain_f(x, z)
	var w_a := airport_flatten(x, z)
	var h := nat * (1.0 - w_a) + af_flat_y * w_a          # 第一层：机场区压平
	var w_s := site_pad_flatten(x, z)
	if w_s > 0.0:
		h = h * (1.0 - w_s) + af_site_tgt * w_s           # 第二层：阵地平台
	return h
