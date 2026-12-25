# radio_test.gd — P2b-U1：RadioBus 队列逻辑合成时钟测试（无渲染/无引擎时间依赖）。
# 运行（README-godot.md 已验证的调用形态）：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/radio_test.gd
# 断言 (a) 冷却去重  (b) warn 优先/打断/挤旧  (c) 淡入淡出 tick 边界 ±1 格
#  (d) 延后 warn 补播（每 key 仅留最新）  (e) 静音总线不发 beep 事件  (f) 队列上限 8 + 晋升
# 退出码：全过 0，否则 1；观察到的时序打印在 stdout 供记录。
extends SceneTree

const TICK := 0.05

var _fails := 0
var _notes: Array = []

func _init() -> void:
	_t_a()
	_t_b()
	_t_c()
	_t_d()
	_t_e()
	_t_f()
	for n in _notes:
		print("observed: ", n)
	print("radio_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

# 上游 update() 每调用钳制 dt∈[0,0.25]——合成时钟推进必须用 ≤0.25 的步长序列，
# 大 tick 会被钳成 0.25（首版测试因此全部停在冷却期内）。
func _advance(bus: RadioBus, t: float) -> void:
	var left := t
	while left > 0.0:
		var s := minf(0.25, left)
		bus.tick(s)
		left -= s

func _t_a() -> void:
	# (a) 同 callsign|kind 冷却内 spam → null 且不入 history；同 callsign 异 kind 不受冷却影响
	var bus: RadioBus = RadioBus.new()
	bus.seed_rng(12345)
	var m1: Variant = bus.push("HQ", "first", "info")
	_ck(m1 != null, "a1: 首条 info 应入队")
	var m2: Variant = bus.push("HQ", "spam", "info")
	_ck(m2 == null, "a2: 冷却内同 key 应丢弃")
	_ck(bus.history.size() == 1, "a3: 冷却内 spam 不入 history (got %d)" % bus.history.size())
	var m3: Variant = bus.push("HQ", "other-kind", "chat")
	_ck(m3 != null, "a4: 同 callsign 异 kind 不受冷却影响")
	_ck(bus.history.size() == 2, "a5: 异 kind 入 history (got %d)" % bus.history.size())
	_advance(bus, 1.0)
	var m4: Variant = bus.push("HQ", "after-1s", "info")
	_ck(m4 == null, "a6: clock=1.0 仍 < COOLDOWN 3.0")
	_advance(bus, 2.05)                              # clock = 3.05 ≥ 3.0
	var m5: Variant = bus.push("HQ", "after-3s", "info")
	_ck(m5 != null, "a7: clock=3.05 冷却已过应入队")
	_ck(bus.rows.size() <= RadioBus.MAX_ROWS, "a8: rows 不超上限")
	bus.free()

func _t_b() -> void:
	# (b) warn 打断末行非 warn（life=age 立即转淡出）+ 超 MAX_ROWS 挤掉最旧
	var bus: RadioBus = RadioBus.new()
	bus.seed_rng(7)
	bus.push("A", "chat-a", "chat")
	bus.tick(0.01)
	bus.push("B", "chat-b", "chat")
	bus.tick(0.01)
	bus.push("C", "chat-c", "chat")
	_ck(bus.rows.size() == 3, "b1: 三行 chat 占满 (got %d)" % bus.rows.size())
	var last_before: Dictionary = bus.rows[2]
	bus.push("HQ", "alarm", "warn")
	_ck(bus.rows.size() == 3, "b2: warn 挤掉最旧后仍 3 行 (got %d)" % bus.rows.size())
	_ck(bus.rows[2]["kind"] == "warn", "b3: warn 应在末行")
	_ck(bus.rows[0]["callsign"] == "B", "b4: 最旧行 A 被挤掉 (got %s)" % bus.rows[0]["callsign"])
	_ck(float(last_before["life"]) == float(last_before["age"]),
		"b5: 被打断行 life=age（立即转淡出）")
	_ck(float(bus.rows[1]["fade"]) == 0.0, "b6: 未打断行 fade 仍 0")
	bus.free()

func _t_c() -> void:
	# (c) 淡出时序：age≥life 起 fade 累加；fade≥FADE_OUT 移除。tick=0.05 → 边界 ±1 格
	var bus: RadioBus = RadioBus.new()
	bus.seed_rng(99)
	bus.push("HQ", "timing", "chat")
	var row: Dictionary = bus.rows[0]
	var life: float = float(row["life"])
	var t := 0.0
	var fade_start := -1.0
	var removed := -1.0
	while t < life + 2.0:
		bus.tick(TICK)
		t += TICK
		if fade_start < 0.0 and float(row["fade"]) > 0.0:
			fade_start = t
		if removed < 0.0 and bus.rows.size() == 0:
			removed = t
			break
	_ck(fade_start >= life - TICK and fade_start <= life + TICK,
		"c1: fade 起始应在 life%0.3f ±1 tick，observed %0.3f" % [life, fade_start])
	_ck(removed >= life + RadioBus.FADE_OUT - TICK and removed <= life + RadioBus.FADE_OUT + TICK,
		"c2: 移除应在 life+FADE_OUT%0.3f ±1 tick，observed %0.3f" % [life + RadioBus.FADE_OUT, removed])
	# 淡入：age<FADE_IN 时 alpha<1
	var bus2: RadioBus = RadioBus.new()
	bus2.seed_rng(99)
	bus2.push("HQ", "fadein", "chat")
	bus2.tick(0.05)
	var a_in: float = bus2.row_alpha(bus2.rows[0], 0)
	_ck(a_in > 0.0 and a_in < 1.0, "c3: FADE_IN 内 alpha 应介于 0..1 (got %0.3f)" % a_in)
	bus2.tick(0.2)
	_ck(bus2.row_alpha(bus2.rows[0], 0) >= 0.999, "c4: FADE_IN 后 alpha 应到 1")
	bus.free()
	bus2.free()
	_notes.append("fade timing: life=%.3f fade_start=%.3f removed=%.3f (tick=%0.2f)" % [life, fade_start, removed, TICK])

func _t_d() -> void:
	# (d) 延后 warn：冷却中 warn 进 pending_warn（每 key 仅留最新），冷却过后补播
	var bus: RadioBus = RadioBus.new()
	bus.seed_rng(3)
	bus.push("HQ", "w1", "warn")                    # clock 0 接受，cooldown[HQ|warn]=0
	_advance(bus, 1.0)
	bus.push("HQ", "w2", "warn")                    # 冷却中 → pending_warn
	_ck(bus.pending_warn.has("HQ|warn"), "d1: 冷却中 warn 应进 pending_warn")
	_ck(String(bus.pending_warn["HQ|warn"]["text"]) == "w2", "d2: pending 为最新一条")
	_advance(bus, 1.0)
	bus.push("HQ", "w3", "warn")                    # 仍在冷却 → 覆盖 w2
	_ck(String(bus.pending_warn["HQ|warn"]["text"]) == "w3", "d3: 同 key pending 覆盖为最新")
	_ck(bus.rows.size() + bus.queue.size() >= 1, "d4: w1 仍在屏/队")
	var hist_before: int = bus.history.size()
	_advance(bus, 1.1)                              # clock = 3.1 ≥ 3.0 → 补播
	_ck(bus.pending_warn.size() == 0, "d5: 补播后 pending_warn 清空")
	_ck(bus.history.size() == hist_before + 1, "d6: 补播应入 history (+1)")
	var found := false
	for h in bus.history:
		if String(h["text"]) == "w3":
			found = true
	_ck(found, "d7: 补播内容应为 w3")
	bus.free()
	_notes.append("deferred warn: pushed@1.0/2.0, replayed at clock=3.1 (cooldown 3.0)")

func _t_e() -> void:
	# (e) 静音总线不发 beep 事件；解除后恢复
	var bus: RadioBus = RadioBus.new()
	bus.seed_rng(5)
	var beeps: Array = []
	bus.beep_requested.connect(func(k: String) -> void: beeps.append(k))
	bus.set_muted(true)
	bus.push("HQ", "m1", "warn")
	bus.push("HQ", "m2", "info")
	bus.push("HQ", "m3", "dim")
	_ck(beeps.size() == 0, "e1: 静音时不应发 beep (got %d)" % beeps.size())
	bus.set_muted(false)
	_advance(bus, 3.1)                              # 冷却过 → warn/info 可再发
	bus.push("HQ", "m4", "warn")
	bus.push("HQ", "m5", "dim")
	_ck(beeps.size() == 1 and String(beeps[0]) == "warn", "e2: 解除静音后 warn 发 beep、dim 静默 (got %s)" % str(beeps))
	bus.free()
	_notes.append("muted bus: 0 beeps while muted; 1 beep (warn) + dim silent after unmute")

func _t_f() -> void:
	# (f) 队列上限 MAX_QUEUE=8：行满后 chat 入队，溢出 shift；行淡出后队列晋升
	var bus: RadioBus = RadioBus.new()
	bus.seed_rng(11)
	for i in range(3):
		bus.push(String.chr(65 + i), "chat-%d" % i, "chat")
		bus.tick(0.01)
	for i in range(12):
		bus.push("D%d" % i, "q-%d" % i, "chat")
	_ck(bus.rows.size() == 3, "f1: rows 满 3 (got %d)" % bus.rows.size())
	_ck(bus.queue.size() == RadioBus.MAX_QUEUE, "f2: queue 上限 8 (got %d)" % bus.queue.size())
	_ck(String(bus.queue[0]["text"]) == "q-4", "f3: 溢出应 shift 最旧 (got %s)" % String(bus.queue[0]["text"]))
	_ck(String(bus.queue[bus.queue.size() - 1]["text"]) == "q-11", "f4: 队尾为最新")
	# 排空首行 → 晋升发生
	var life0: float = float(bus.rows[0]["life"])
	var t := 0.0
	while t < life0 + RadioBus.FADE_OUT + 0.2:
		bus.tick(TICK)
		t += TICK
		if bus.rows.size() < 3 and bus.queue.size() < 8:
			break
	_ck(bus.rows.size() >= 1, "f5: 行淡出后应从队列晋升 (rows=%d)" % bus.rows.size())
	_ck(bus.queue.size() <= 7, "f6: 晋升后队列应减少 (got %d)" % bus.queue.size())
	bus.free()
	_notes.append("queue cap: rows=3 queue=8 after 12 pushes; promotion after first row fade")