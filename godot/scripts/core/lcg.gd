# lcg.gd — 共享种子 LCG（JS 双精度语义，fmod 路径）——全部替代 RNG 的单一算法
# （weapons 缺省序列、banshee 细节件布局、平价注入律同源）。
# 上游 index.html 律：s = (s*1103515245+12345) & 0x7fffffff——s·1103515245 ≈ 2.4e18
# 超 double 精确范围（2^53）→ JS 实为 float64 乘法取整 + mod 2^31；fmod(prod, 2^31)
# 逐位复现该语义（banshee_model.lcg 旧律、weapons_parity/radio/hud 平价注入同律）。
# weapons 旧缺省为 int64 精确路径（与上游取整语义分歧）——9657688 扫查延迟项，
# 本文件统一为 fmod 路径（保留各模块各自缺省种子：weapons 0x2545F491、banshee 1234567）。
class_name YukikazeLcg
extends RefCounted

## 状态存 st[key]；seed_default 为缺省种子（各模块保留原值）。
static func next(st: Dictionary, seed_default: int, key: String = "_rng_state") -> float:
	var s: int = int(st.get(key, seed_default))
	var prod := float(s) * 1103515245.0 + 12345.0
	var r: float = fmod(prod, 2147483648.0)
	s = int(r)
	st[key] = s
	return float(s) / float(0x7FFFFFFF)
