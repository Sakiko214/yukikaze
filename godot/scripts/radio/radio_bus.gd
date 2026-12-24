# radio_bus.gd — P2b-U1：index.html 内联脚本 #1 `createRadio`（~136-395 区）的 1:1 逻辑移植。
# 纯逻辑 + 合成时钟：内部 clock 由 tick(dt) 推进（dt 钳制 0..0.25，与上游 update() 同），
# 不依赖引擎时间（plan §6：radio 内部时钟按原样移植，不接 process time）。
# 提示音：本类只发信号 beep_requested(kind)；合成与播放在 radio_audio.gd（伴生节点）。
# 全局静音同步（上游 radio.muted 与主引擎 muted 联动）属调用方职责——本总线只暴露 mute。
class_name RadioBus
extends Node

# ---- 上游常数（index.html 139-165）----
const MAX_ROWS := 3
const MAX_QUEUE := 8
const MAX_HISTORY := 5
const LIFE_MIN := 3.5
const LIFE_MAX := 5.0
const FADE_IN := 0.18
const FADE_OUT := 0.6
const COOLDOWN := 3.0
const ROW_ALPHA_STEP := 0.28
const LINE_H := 18
const PAD_X := 12
const PAD_Y := 9
const FONT_PX := 12
const KIND_COLOR := {
	"warn": "#ff5a5a",
	"info": "#ffb347",
	"chat": "#58d6c2",
	"dim": "#6f9aa8",
}
const BODY_COLOR := "#a8f0ff"
const PLATE_COLOR := Color(4.0 / 255.0, 14.0 / 255.0, 20.0 / 255.0, 0.5)

signal beep_requested(kind: String)

var muted := false                      # 上游 radio.muted：仅门控 beep 发射（beep() 首行检查）
var clock := 0.0                        # 内部时钟（tick 推进；上游同名字段）
var rows: Array = []                    # 在屏行（含淡出中），新消息在末尾
var queue: Array = []                   # 待播报 FIFO
var history: Array = []                 # 最近 MAX_HISTORY 条
var cooldown: Dictionary = {}           # 'CALLSIGN|kind' -> 上次入队的内部时钟
var pending_warn: Dictionary = {}       # 冷却中延后的 warn，每 key 仅留最新

var _seq := 0
var _rng := RandomNumberGenerator.new()

func _init() -> void:
	_rng.randomize()                     # 上游 Math.random() 无种子；测试用 seed_rng 固定

func seed_rng(s: int) -> void:
	_rng.seed = s

func is_kind(k: String) -> bool:
	return k == "warn" or k == "info" or k == "chat" or k == "dim"

func set_muted(m: bool) -> void:
	muted = m

# ---- 入队：冷却中的非 warn 丢弃；warn 延后补播（同 key 仅留最新）。成功返回消息，否则 null。----
func push(callsign: Variant, text: Variant, kind_v: String) -> Variant:
	var kind := kind_v
	if not is_kind(kind):
		kind = "chat"
	var msg := _make_msg(callsign, text, kind)
	var key: String = msg["callsign"] + "|" + kind
	var last: float = -1e9
	if cooldown.has(key):
		last = float(cooldown[key])
	if clock - last < COOLDOWN:
		if kind == "warn":
			pending_warn[key] = msg
		return null
	return _accept(msg)

# ---- 每帧推进：冷却到期 warn 补播 → 行老化（age/life/fade）→ 队列晋升。顺序与上游 update() 一致。----
func tick(dt: float) -> void:
	if dt != dt:                         # NaN → 0（上游 Number(dt) || 0 同义）
		dt = 0.0
	dt = clampf(dt, 0.0, 0.25)
	clock += dt
	# 1) 冷却结束的 warn 补播（Object.keys 快照 = 插入序，与上游一致）
	for key_v in pending_warn.keys():
		var key: String = key_v
		if clock - float(cooldown[key]) >= COOLDOWN:
			var m: Dictionary = pending_warn[key]
			pending_warn.erase(key)
			_accept(m)
	# 2) 行老化（倒序 splice，同上游）
	for i in range(rows.size() - 1, -1, -1):
		var r: Dictionary = rows[i]
		r["age"] = float(r["age"]) + dt
		if float(r["age"]) >= float(r["life"]):
			r["fade"] = float(r["fade"]) + dt
		if float(r["fade"]) >= FADE_OUT:
			rows.remove_at(i)
	# 3) 队列晋升
	while rows.size() < MAX_ROWS and queue.size() > 0:
		rows.append(queue.pop_front())

func reset() -> void:
	rows.clear()
	queue.clear()
	history.clear()
	cooldown.clear()
	pending_warn.clear()
	# 保留 muted 与 rng（上游 reset 保留 muted 与音频上下文）

# ================= 内部逻辑（与上游 makeMsg/record/enqueueNow/accept 一一对应）=================

func _make_msg(callsign: Variant, text: Variant, kind: String) -> Dictionary:
	_seq += 1
	var cs: String = "???" if callsign == null else str(callsign).to_upper()
	var tx: String = "" if text == null else str(text)
	return {
		"id": _seq,
		"callsign": cs,
		"text": tx,
		"kind": kind,
		"time": clock,                    # 上游 Date.now() 仅记录用；此处用内部时钟（逻辑不消费）
		"life": LIFE_MIN + _rng.randf() * (LIFE_MAX - LIFE_MIN),
		"age": 0.0,
		"fade": 0.0,
	}

func _record(msg: Dictionary) -> void:
	history.append(msg)
	while history.size() > MAX_HISTORY:
		history.pop_front()

func _enqueue_now(msg: Dictionary) -> void:
	if msg["kind"] == "warn":
		# 打断：末行非 warn → 立即转淡出（life = age）
		if rows.size() > 0:
			var cur: Dictionary = rows[rows.size() - 1]
			if cur["kind"] != "warn":
				cur["life"] = cur["age"]
		rows.append(msg)
		if rows.size() > MAX_ROWS:
			rows.pop_front()              # 挤掉最旧一行
	elif rows.size() < MAX_ROWS:
		rows.append(msg)
	else:
		queue.append(msg)
		if queue.size() > MAX_QUEUE:
			queue.pop_front()

func _accept(msg: Dictionary) -> Dictionary:
	cooldown[msg["callsign"] + "|" + msg["kind"]] = clock
	_record(msg)
	_enqueue_now(msg)
	# 上游：kind !== 'dim' 调 beep()，beep() 首行 if (radio.muted) return —— 等价于此处门控发射
	if msg["kind"] != "dim" and not muted:
		beep_requested.emit(msg["kind"])
	return msg

# ---- 行 alpha（上游 draw() 的行透明度公式；UI 层将来复用）----
func row_alpha(m: Dictionary, slot: int) -> float:
	var a: float = float(m["age"]) / FADE_IN if float(m["age"]) < FADE_IN else 1.0
	a *= 1.0 - slot * ROW_ALPHA_STEP
	if float(m["fade"]) > 0.0:
		a *= maxf(0.0, 1.0 - float(m["fade"]) / FADE_OUT)
	return clampf(a, 0.0, 1.0)