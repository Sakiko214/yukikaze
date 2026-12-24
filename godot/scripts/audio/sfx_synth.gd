# sfx_synth.gd — P4-AUDIO：WebAudio 合成参数表的纯逻辑移植（index.html 当前树实证锚点）。
# 源锚点（grep 实证，2026-12-25 当前树）：
#   ensureAudio        5471  noiseBuf = 0.7s uniform [-1,1]（bigboom noise(0.6) 需 ≥0.6s）；
#                          masterGain.gain.value = muted ? 0 : gameOpts.vol（Unit D 主增益修复）；
#                          引擎链 sawtooth 46Hz → lowpass 240Hz → engGain 0 → masterGain。
#   toneAt             5504  osc type；频率 exponentialRamp f0→max(1,f1) over dur；
#                          增益 exponentialRamp vol→0.0001 over dur；stop(t+dur+0.03) 尾窗。
#   noise              5520  noiseBuf 源；增益 exponentialRamp vol→0.0001 over dur。
#   sfx switch         5531  13 例：shoot/shootE/hit/boom/bigboom/hurt/shield/pickup/
#                          warn/msl/scan/data/lock（warn/scan/data 为双段 toneAt）。
#   附属 sfx 函数      5566-5570  sfxMissilePulse/sfxRadioBeep/sfxLaserHum/
#                          sfxBansheeRumble/sfxMuffledBoom。
#   setMasterVol       5548  linearRamp 至 max(0,v)，ramp||0.4s。
#   updateEngineSound  5557  target = 46 + speed*0.05 + (ab?26:0)；freq += (target-freq)*min(1,dt*2)；
#                          g = (alive&&playing&&!photo&&!muted) ? 0.045+(ab?0.03:0) : 0；
#                          gain += (g-cur)*min(1,dt*3)。
#   updateGameAudio    5574  环境音触发器（导弹逼近脉冲 cd0.55 / Banshee 轰鸣 cd2.5 / 激光 cd0.2）。
#
# 偏差记录：上游 Math.random() 噪声 → 本移植播种 LCG（与 weapons.gd 同式）保证确定性；
# WebAudio 指数包络逐样本公式 v(t)=vol*(0.0001/vol)^(t/dur) 与 radio_audio.gd 同式。
extends RefCounted

const SAMPLE_RATE := 44100
const NOISE_BUF_DUR := 0.7
const TAIL := 0.03                      # 上游 osc.stop(t+dur+0.03)
const ENV_FLOOR := 0.0001               # 上游 exponentialRamp 目标

# sfx 案例表：k → 组件列表；tone = [f0, f1, dur, type, vol, delay]；noise = [dur, vol]。
# 与上游 sfx switch / 附属函数逐参数对应。
const SFX_TABLE := {
	"shoot": [{"tone": [760.0, 300.0, 0.04, "triangle", 0.011, 0.0]}],
	"shootE": [{"tone": [190.0, 105.0, 0.11, "square", 0.014, 0.0]}],
	"hit": [{"tone": [500.0, 250.0, 0.04, "square", 0.016, 0.0]}],
	"boom": [{"noise": [0.22, 0.045]}, {"tone": [150.0, 40.0, 0.22, "sawtooth", 0.03, 0.0]}],
	"bigboom": [{"noise": [0.6, 0.10]}, {"tone": [110.0, 28.0, 0.6, "sawtooth", 0.065, 0.0]}],
	"hurt": [{"tone": [150.0, 55.0, 0.28, "square", 0.05, 0.0]}],
	"shield": [{"tone": [520.0, 700.0, 0.08, "sine", 0.028, 0.0]}],
	"pickup": [{"tone": [520.0, 780.0, 0.08, "square", 0.035, 0.0]}],
	"warn": [{"tone": [300.0, 290.0, 0.4, "square", 0.038, 0.0]},
		{"tone": [300.0, 290.0, 0.4, "square", 0.038, 0.5]}],
	"msl": [{"tone": [260.0, 80.0, 0.28, "sawtooth", 0.026, 0.0]}],
	"scan": [{"tone": [880.0, 1240.0, 0.10, "square", 0.02, 0.0]},
		{"tone": [1240.0, 1560.0, 0.12, "square", 0.02, 0.1]}],
	"data": [{"tone": [660.0, 990.0, 0.07, "square", 0.028, 0.0]},
		{"tone": [990.0, 1320.0, 0.08, "square", 0.028, 0.07]}],
	"lock": [{"tone": [880.0, 1180.0, 0.07, "square", 0.012, 0.0]}],
	"msl_pulse": [{"tone": [620.0, 600.0, 0.07, "square", 0.02, 0.0]}],
	"radio_beep": [{"tone": [1180.0, 1160.0, 0.045, "square", 0.011, 0.0]}],
	"laser_hum": [{"tone": [180.0, 150.0, 0.12, "sawtooth", 0.018, 0.0]}],
	"banshee_rumble": [{"tone": [42.0, 38.0, 0.5, "sawtooth", 0.032, 0.0]},
		{"noise": [0.4, 0.018]}],
	"muffled_boom": [{"noise": [0.35, 0.045]}, {"tone": [85.0, 30.0, 0.4, "sine", 0.045, 0.0]}],
}

# 噪声缓冲（0.7s uniform [-1,1]，播种 LCG —— 与 weapons.gd _rng 同式，确定性）
static func noise_samples(seed: int, count: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(count)
	var s: int = seed & 0x7FFFFFFF
	if s == 0:
		s = 0x2545F491
	for i in count:
		s = (s * 1103515245 + 12345) & 0x7FFFFFFF
		out[i] = float(s) / float(0x7FFFFFFF) * 2.0 - 1.0
	return out

static func _wave(type: String, ph: float) -> float:
	var u := ph / TAU
	var frac: float = u - floor(u)
	match type:
		"sine":
			return sin(ph)
		"square":
			return 1.0 if frac < 0.5 else -1.0
		"sawtooth":
			return 2.0 * frac - 1.0
		"triangle":
			return 4.0 * frac - 1.0 if frac < 0.5 else 3.0 - 4.0 * frac
	return sin(ph)

## tone 组件合成：频率指数斜坡 f0→max(1,f1) over dur，增益指数包络 vol→0.0001 over dur，
## 相位积分逐样本（与 WebAudio exponentialRamp 同式）。返回 [delay, delay+dur+TAIL) 区段。
static func tone_component(f0: float, f1: float, dur: float, type: String, vol: float, delay: float) -> Dictionary:
	var total := delay + dur + TAIL
	var n := int(ceil(total * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var i0 := int(floor(delay * SAMPLE_RATE))
	var i1 := int(ceil(total * SAMPLE_RATE))
	var ph := 0.0
	var f1c := maxf(1.0, f1)
	for i in range(i0, i1):
		var ts := float(i) / SAMPLE_RATE - delay
		if ts < 0.0:
			continue
		var tt := clampf(ts / dur, 0.0, 1.0)
		var freq := f0 * pow(f1c / f0, tt)
		ph += TAU * freq / SAMPLE_RATE
		var g := vol * pow(ENV_FLOOR / vol, tt) if vol > 0.0 else ENV_FLOOR
		out[i] = _wave(type, ph) * g
	return {"samples": out, "start": i0, "end": i1}

## 单案例混合（tone 组件 + noise 组件叠加；noise 取 noise_buf 前缀源、包络 over dur）。
static func mix_sfx(k: String, seed: int = 0x2545F491) -> PackedFloat32Array:
	var comps: Array = SFX_TABLE.get(k, [])
	var total := 0.0
	for c in comps:
		var cd: Dictionary = c
		if cd.has("tone"):
			var t: Array = cd["tone"]
			total = maxf(total, float(t[5]) + float(t[2]) + TAIL)
		else:
			var nz: Array = cd["noise"]
			total = maxf(total, float(nz[0]) + TAIL)
	var n := int(ceil(total * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var buf := noise_samples(seed, int(ceil(NOISE_BUF_DUR * SAMPLE_RATE)))
	for c in comps:
		var cd: Dictionary = c
		if cd.has("tone"):
			var t: Array = cd["tone"]
			var tc := tone_component(float(t[0]), float(t[1]), float(t[2]), String(t[3]), float(t[4]), float(t[5]))
			var smp: PackedFloat32Array = tc["samples"]
			for i in range(tc["start"], mini(tc["end"], n)):
				out[i] += smp[i]
		else:
			var nz: Array = cd["noise"]
			var ndur := float(nz[0])
			var nvol := float(nz[1])
			var i1 := int(ceil((ndur + TAIL) * SAMPLE_RATE))
			for i in range(0, mini(i1, n)):
				var ts := float(i) / SAMPLE_RATE
				var tt := clampf(ts / ndur, 0.0, 1.0)
				var g := nvol * pow(ENV_FLOOR / nvol, tt)
				out[i] += buf[i] * g
	return out

## setMasterVol 语义：linearRamp 目标 = max(0, v)（上游无上钳）。
static func target_gain(v: float) -> float:
	return maxf(0.0, v)

## masterGain 线性增益 → Godot volume_db（0 → -80dB 静音语义）。
static func gain_to_db(g: float) -> float:
	if g <= 0.0:
		return -80.0
	return 20.0 * log(g) / log(10.0)

## 引擎调制律（updateEngineSound 纯函数部分）。
static func engine_target_freq(speed: float, ab: bool) -> float:
	return 46.0 + speed * 0.05 + (26.0 if ab else 0.0)

static func engine_target_gain(alive: bool, playing: bool, photo: bool, muted: bool, ab: bool) -> float:
	if alive and playing and not photo and not muted:
		return 0.045 + (0.03 if ab else 0.0)
	return 0.0

## 平滑步进（上游 min(1, dt*2) 频率 / min(1, dt*3) 增益）。
static func engine_step(freq: float, gain: float, dt: float, tf: float, tg: float) -> Array:
	return [freq + (tf - freq) * minf(1.0, dt * 2.0), gain + (tg - gain) * minf(1.0, dt * 3.0)]