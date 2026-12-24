# radio_audio.gd — P2b-U1 伴生节点：消费 RadioBus.beep_requested，运行时合成提示音。
#
# 合成方案选择：运行时 CPU 合成 PCM → AudioStreamWAV（FORMAT_16_BITS, 44100Hz, mono），
# 按 kind 缓存复用 + AudioStreamPlayer 轮转池播放。理由：
#   - 上游 WebAudio 参数可逐样本 1:1 还原：osc 波形（square/sine）+ 增益包络
#     setValueAtTime(0.0001) → linearRamp(0.05, +0.008s) → exponentialRamp(0.0001, +dur)，
#     以及 warn=880Hz square ×2（t0 / t0+0.10，dur 0.06）、chat/info=1320Hz sine（dur 0.05）；
#     指数段 v(t)=0.05*(0.0001/0.05)^((t-0.008)/(dur-0.008)) 与 WebAudio 同式。
#   - AudioStreamGenerator 回调路线在 headless/无声卡下行为依赖设备缓冲，且混音 underrun
#     会破坏确定性；WAV 烘焙是一次性纯函数，测试与回放完全确定。
#   - 幅度 0.05 直接烘进样本（player volume_db=0），对应上游 gain 0.05 接主增益总线——
#     全局音量/静音仍由主总线控制（与上游 shared.master 同语义）。
class_name RadioAudio
extends Node

const SAMPLE_RATE := 44100
const PEAK := 0.05                      # 上游线性 ramp 峰值
const ATTACK := 0.008                   # 上游线性 ramp 时长
const TAIL := 0.03                      # 上游 osc.stop(at+dur+0.03) 的尾窗
const POOL_SIZE := 4

# warn：两声急促 880Hz 方波；其余：一声 1320Hz 正弦。[freq, at, dur, type]
const TONES_WARN := [[880.0, 0.0, 0.06, "square"], [880.0, 0.10, 0.06, "square"]]
const TONES_PLAIN := [[1320.0, 0.0, 0.05, "sine"]]

var _bus: RadioBus = null
var _players: Array = []
var _pi := 0
var _cache: Dictionary = {}

func _init(bus: RadioBus = null) -> void:
	if bus != null:
		attach(bus)

func attach(bus: RadioBus) -> void:
	if _bus != null and _bus.beep_requested.is_connected(_on_beep):
		return
	_bus = bus
	_bus.beep_requested.connect(_on_beep)
	while _players.size() < POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.volume_db = 0.0                # 样本已含 0.05 峰值
		add_child(p)
		_players.append(p)

func _on_beep(kind: String) -> void:
	play_beep(kind)

func play_beep(kind: String) -> void:
	if _players.size() == 0:
		return
	var wav := _beep_wav(kind)
	var p: AudioStreamPlayer = _players[_pi]
	_pi = (_pi + 1) % _players.size()
	p.stream = wav
	p.play()

# 合成并缓存（同参数 beep 上游每次新建 osc，但波形/包络参数确定 → 缓存等价）
func _beep_wav(kind: String) -> AudioStreamWAV:
	if _cache.has(kind):
		return _cache[kind]
	var tones: Array = TONES_WARN if kind == "warn" else TONES_PLAIN
	var total := 0.0
	for t in tones:
		total = max(total, float(t[1]) + float(t[2]) + TAIL)
	var n := int(ceil(total * SAMPLE_RATE))
	var data := PackedFloat32Array()
	data.resize(n)
	for t in tones:
		var freq := float(t[0])
		var at := float(t[1])
		var dur := float(t[2])
		var square: bool = t[3] == "square"
		var ph_inc := TAU * freq / SAMPLE_RATE
		var ph := 0.0
		var i0 := int(floor(at * SAMPLE_RATE))
		var i1 := int(ceil((at + dur + TAIL) * SAMPLE_RATE))
		for i in range(i0, min(i1, n)):
			var ts := float(i) / SAMPLE_RATE - at
			if ts < 0.0:
				continue
			var g: float
			if ts <= ATTACK:
				g = lerpf(0.0001, PEAK, ts / ATTACK)          # 线性上升
			elif ts <= dur:
				g = PEAK * pow(0.0001 / PEAK, (ts - ATTACK) / (dur - ATTACK))   # 指数衰减
			else:
				g = 0.0                                        # osc 停振
			var s: float
			if square:
				s = 1.0 if sin(ph) >= 0.0 else -1.0
			else:
				s = sin(ph)
			data[i] += s * g
			ph += ph_inc
			if ph > TAU:
				ph -= TAU
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var v := int(clamp(data[i] * 32767.0, -32768.0, 32767.0))
		if v < 0:
			v += 65536
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	wav.data = bytes
	_cache[kind] = wav
	return wav