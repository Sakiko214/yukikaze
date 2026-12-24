# audio_bus.gd — P4-AUDIO：WebAudio 合成 → Godot 播放桥（Node）。
# 方案与 radio_audio.gd 同：运行时 CPU 合成 PCM → AudioStreamWAV（FORMAT_16_BITS, 44100, mono），
# 按案例缓存 + AudioStreamPlayer 轮转池；主增益链用每播放器 volume_db 表达
# （上游 masterGain 线性增益 → gain_to_db；0 → -80dB = 静音语义）。
# 引擎声链：上游 sawtooth 46Hz → lowpass 240Hz → engGain → masterGain。本移植烘焙 1s
# 循环锯齿波（含一阶低通 240Hz 近似）为 loop 样本，频率调制用 AudioStreamPlayer.
# pitch_scale（= freq/46，播放速率即频率缩放），增益调制用 volume_db——
# 偏差记录：上游为实时振荡器逐帧改 frequency/gain value；此处为调制循环回放，
# 调制律（updateEngineSound 的 target/平滑式）1:1 移植于 update_engine()。
# 本单元不接 main.gd（无所有权）：游戏循环调用 update_engine / play / set_master_vol /
# set_muted / update_ambient_triggers（见 tests 与 README）。
extends Node

const SFX := preload("res://scripts/audio/sfx_synth.gd")

const POOL_SIZE := 8
const ENGINE_BASE_FREQ := 46.0
const ENGINE_LOOP_DUR := 1.0
const ENGINE_CUTOFF := 240.0
const SAMPLE_RATE := 44100

var _players: Array = []
var _pi := 0
var _cache: Dictionary = {}
var _engine_player: AudioStreamPlayer
# 主增益状态（上游 masterGain.gain.value 语义）
var _master_cur := 0.6                  # gameOpts.vol 默认 0.6
var _master_start := 0.6
var _master_target := 0.6
var _master_ramp := 0.0
var _master_t := 0.0
var _vol_setting := 0.6                 # 取消静音时恢复的目标（上游 gameOpts.vol 语义）
var _muted := false
# 引擎状态（上游 engOsc.frequency.value / engGain.gain.value）
var _eng_freq := ENGINE_BASE_FREQ
var _eng_gain := 0.0

func _ready() -> void:
	while _players.size() < POOL_SIZE:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_apply_master()

# ---------------- sfx ----------------
func play(k: String) -> void:
	if _muted:
		return                            # 上游 toneAt/noise 首行 muted 门
	if _players.size() == 0:
		return
	var wav := _sfx_wav(k)
	if wav == null:
		return
	var p: AudioStreamPlayer = _players[_pi]
	_pi = (_pi + 1) % _players.size()
	p.stream = wav
	p.volume_db = SFX.gain_to_db(_master_cur)
	p.play()

func _sfx_wav(k: String) -> AudioStreamWAV:
	if _cache.has(k):
		return _cache[k]
	var smp: PackedFloat32Array = SFX.mix_sfx(k)
	var wav := _bake(smp)
	_cache[k] = wav
	return wav

static func _bake(smp: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(smp.size() * 2)
	for i in smp.size():
		var v := clampi(int(round(clampf(smp[i], -1.0, 1.0) * 32767.0)), -32768, 32767)
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = bytes
	return wav

# ---------------- 主增益链 ----------------
## setMasterVol 移植：目标 = max(0,v)，ramp 秒线性（默认 0.4）。
func set_master_vol(v: float, ramp: float = 0.4) -> void:
	# 上游 cancelScheduledValues + setValueAtTime(当前) + linearRamp(max(0,v), +ramp)
	_vol_setting = SFX.target_gain(v)
	_master_start = _master_cur
	_master_target = _vol_setting
	_master_ramp = maxf(0.0001, ramp)
	_master_t = 0.0

func set_muted(m: bool) -> void:
	# 上游 muted 门控（toneAt/noise 早退 + masterGain 0）：静音 → 目标 0；恢复 → 音量设置值
	_muted = m
	_master_start = _master_cur
	_master_target = 0.0 if m else _vol_setting
	_master_ramp = 0.4
	_master_t = 0.0

func master_gain() -> float:
	return 0.0 if _muted else _master_cur

func _apply_master() -> void:
	var db := SFX.gain_to_db(master_gain())
	for p in _players:
		(p as AudioStreamPlayer).volume_db = db
	if _engine_player:
		_engine_player.volume_db = SFX.gain_to_db(_eng_gain * master_gain())

func _process(delta: float) -> void:
	if _master_ramp > 0.0:
		_master_t += delta
		var t := minf(1.0, _master_t / _master_ramp)
		_master_cur = _master_start + (_master_target - _master_start) * t
		if t >= 1.0:
			_master_cur = _master_target
			_master_ramp = 0.0
	_apply_master()

# ---------------- 引擎声链 ----------------
func start_engine() -> void:
	if _engine_player != null:
		return
	var smp := _bake_engine_loop()
	var wav := _bake(smp)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = smp.size()
	_engine_player = AudioStreamPlayer.new()
	_engine_player.stream = wav
	add_child(_engine_player)
	_engine_player.play()

static func _bake_engine_loop() -> PackedFloat32Array:
	# 1s 锯齿波 @46Hz + 一阶低通 240Hz 近似（上游 BiquadFilter lowpass 的一阶等价）
	var n := int(ENGINE_LOOP_DUR * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var a := 1.0 - exp(-TAU * ENGINE_CUTOFF / SAMPLE_RATE)
	var y := 0.0
	for i in n:
		var ph := TAU * ENGINE_BASE_FREQ * float(i) / SAMPLE_RATE
		var u := ph / TAU
		var x: float = 2.0 * (u - floor(u)) - 1.0
		y += a * (x - y)
		out[i] = y
	return out

## updateEngineSound 移植（调制律 1:1）：target 频率/增益 + min(1,dt*2)/min(1,dt*3) 平滑；
## 应用：pitch_scale = freq/46，volume_db = gain_to_db(cur_gain × master_gain)。
func update_engine(dt: float, speed: float, ab: bool, alive: bool, playing: bool, photo: bool) -> void:
	var tf := SFX.engine_target_freq(speed, ab)
	var tg := SFX.engine_target_gain(alive, playing, photo, _muted, ab)
	var r := SFX.engine_step(_eng_freq, _eng_gain, dt, tf, tg)
	_eng_freq = float(r[0])
	_eng_gain = float(r[1])
	if _engine_player:
		_engine_player.pitch_scale = _eng_freq / ENGINE_BASE_FREQ
		_engine_player.volume_db = SFX.gain_to_db(_eng_gain * master_gain())

func engine_state() -> Dictionary:
	return {"freq": _eng_freq, "gain": _eng_gain, "master": master_gain(), "muted": _muted}