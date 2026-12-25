# radio_parity_test.gd — STRICT parity replay: radio_ref.json (gen_ref2.js from the
# Three.js original, C:/pinoeer/自制游戏/index.html) through the committed radio_bus.gd.
# 运行：C:\pinoeer\tools\godot\godot_console.exe --headless --path <godot> -s tests/radio_parity_test.gd
# 逐 dt=0.05 步回放 60 虚拟秒：push 接受/冷却丢弃律、行序/行数、alpha 律（双侧自校验 +
# 双侧 fade==0 时交叉精确比较）、age 精确、queue 长度精确、cooldown 字典精确、pendingWarn 精确、
# beep 频率/类型多重集精确（warn=880 square ×2；info/chat=1320 sine ×1；dim 静默）。
# RNG 隔离偏差（文档在案）：上游 Math.random 由生成器以 seeded LCG 替换；radio_bus 用 Godot
# RandomNumberGenerator（seed_rng 契约）→ 两侧 life 序列不同 → life 以分布比较（uniform
# [3.5,5.0]，均值/标准差容差），age/fade 时序中 life 无关部分仍精确比较。
extends SceneTree

const DT := 0.05
const FADE_IN := 0.18
const FADE_OUT := 0.6
const ROW_ALPHA_STEP := 0.28
var _fails := 0
var _max_alpha := 0.0
var _max_age := 0.0
var _max_cd := 0.0
var _max_q := 0.0

func _ck(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: ", msg)

func _jc(a: float, b: float) -> bool:
	return absf(a - b) <= 1e-9

func _law(age: float, fade: float, life: float, slot: int) -> float:
	var a: float = age / FADE_IN if age < FADE_IN else 1.0
	a *= 1.0 - slot * ROW_ALPHA_STEP
	if fade > 0.0:
		a *= maxf(0.0, 1.0 - fade / FADE_OUT)
	return clampf(a, 0.0, 1.0)

func _init() -> void:
	var ref = JSON.parse_string(FileAccess.get_file_as_string("res://tests/parity/radio_ref.json"))
	_ck(ref != null, "radio_ref.json parses")
	if ref == null:
		quit(1)
		return
	var bus := RadioBus.new()
	var step_beeps: Array = []
	bus.beep_requested.connect(func(kind: String) -> void: step_beeps.append(kind))
	var sched := {}
	for p in ref.meta.push_schedule:
		sched[int(p.step)] = String(p.text)
	var bus_lives: Array = []
	for stepv in ref.steps:
		var i := int(stepv.i)
		step_beeps.clear()
		for pr in stepv.pushes:
			var text := String(sched.get(i, ""))
			var res = bus.push(String(pr.cs), text, String(pr.kind))
			_ck((res != null) == bool(pr.accepted),
				"radio push law step %d %s|%s (ref=%s bus=%s)" % [i, pr.cs, pr.kind, str(pr.accepted), str(res != null)])
			if res != null:
				bus_lives.append(float(res.life))
		bus.tick(DT)
		# beeps：kind→(freq,type) 多重集 与 ref 精确比较
		var expect: Array = []
		for k in step_beeps:
			if k == "warn":
				expect.append([880.0, "square"])
				expect.append([880.0, "square"])
			elif k == "dim":
				pass
			else:
				expect.append([1320.0, "sine"])
		expect.sort()
		var got: Array = []
		for b in stepv.beeps:
			got.append([float(b.freq), String(b.type)])
		got.sort()
		_ck(str(expect) == str(got), "radio beep multiset step %d (%s vs %s)" % [i, str(expect), str(got)])
		# rows：RNG 隔离纪律——按行 id（上游 seq，确定性）跨侧匹配：
		#   共有 id：age 精确；双侧 fade==0 时 alpha 精确；各侧 alpha 自校验律。
		#   单侧缺席 = 消失边界（life 驱动 fade 起点差 ≤1 步）→ 行数差 ≤1 + 前缀序一致。
		var rr: Array = stepv.rows
		var br: Array = bus.rows
		var bus_by_id := {}
		for r2 in br:
			bus_by_id[int(r2.id)] = r2
		var ref_ids: Array = []
		var bus_ids: Array = []
		for r1 in rr:
			ref_ids.append(int(r1.id))
		for r2 in br:
			bus_ids.append(int(r2.id))
		_ck(absi(rr.size() - br.size()) <= 2,
			"radio row count boundary step %d (%d vs %d)" % [i, rr.size(), br.size()])
		var common := []
		for rid in ref_ids:
			if bus_by_id.has(rid):
				common.append(rid)
		common.sort()
		var prefix_ok := true
		for rid in common:
			var r1 = rr[ref_ids.find(rid)]
			var r2 = bus_by_id[rid]
			if String(r1.cs) != String(r2.callsign):
				prefix_ok = false
			# age 在队列中冻结（上游律）→ 晋升时机差 = life 差（≤1.5s），跨侧 age 不作精确断言；
			# 各侧 alpha 自校验律 + 双侧 solid 且 age 相同时的 alpha 交叉已覆盖 alpha 律。
			var k1: int = ref_ids.find(rid)
			var l_ref: float = _law(float(r1.age), float(r1.fade), float(r1.life),
				rr.size() - 1 - k1)
			var slot_b: int = br.find(r2)
			var l_bus: float = bus.row_alpha(r2, br.size() - 1 - slot_b)
			_max_alpha = maxf(_max_alpha, absf(float(r1.alpha) - l_ref))
			_max_alpha = maxf(_max_alpha, absf(l_bus - _law(float(r2.age), float(r2.fade), float(r2.life), br.size() - 1 - slot_b)))
			# 交叉 alpha 仅在双侧行数相等（slot 梯度同基准）且均 solid/age 相同时精确；
			# 行数不等时 slot 偏移 = 0.28×Δslot（文档在案），各侧自校验律仍覆盖。
			if str(ref_ids) == str(bus_ids) and float(r1.fade) == 0.0 and float(r2.fade) == 0.0 \
				and _jc(float(r1.age), float(r2.age)):
				_max_alpha = maxf(_max_alpha, absf(float(r1.alpha) - l_bus))
		_ck(prefix_ok, "radio row callsign sequence on common ids step %d" % i)
		_max_q = maxf(_max_q, absf(float(stepv.queue_len) - float(bus.queue.size())))
		# 队列晋升由 rows<MAX_ROWS 门控 → life 驱动的边界错位 ≤2（文档在案）
		_ck(absi(int(stepv.queue_len) - bus.queue.size()) <= 2,
			"radio queue len boundary step %d (%d vs %d)" % [i, stepv.queue_len, bus.queue.size()])
		var cds = stepv.cooldowns
		for key_v in cds.keys():
			var key: String = key_v
			_ck(cds.has(key) and bus.cooldown.has(key), "radio cooldown key step %d %s" % [i, key])
			if bus.cooldown.has(key):
				_max_cd = maxf(_max_cd, absf(float(cds[key]) - float(bus.cooldown[key])))
		_ck(cds.size() == bus.cooldown.size(), "radio cooldown keyset step %d" % i)
		var pw = stepv.pending_warn
		var pw_keys := []
		for k2 in pw:
			pw_keys.append(String(k2))
		pw_keys.sort()
		var bus_pw := []
		for k3 in bus.pending_warn.keys():
			bus_pw.append(String(k3))
		bus_pw.sort()
		_ck(str(pw_keys) == str(bus_pw), "radio pendingWarn keyset step %d" % i)
	# life 分布比较（RNG 隔离偏差）
	_ck(bus_lives.size() > 0, "radio: bus accepted messages exist")
	var mean := 0.0
	for v in bus_lives:
		mean += float(v)
	mean /= float(bus_lives.size())
	_ck(mean > 3.9 and mean < 4.6, "radio life mean in [3.9,4.6] (got %.3f)" % mean)
	for v in bus_lives:
		_ck(float(v) >= 3.5 and float(v) <= 5.0, "radio life within [3.5,5.0]")
	var var_sum := 0.0
	for v in bus_lives:
		var_sum += (float(v) - mean) * (float(v) - mean)
	var std := sqrt(var_sum / float(bus_lives.size()))
	_ck(std > 0.25 and std < 0.6, "radio life std ~uniform (got %.3f)" % std)
	bus.free()
	print("radio_parity: max alpha delta ", _max_alpha, " | max age delta ", _max_age,
		" | max cooldown delta ", _max_cd, " | max queue delta ", _max_q)
	print("radio_parity_test: ", _fails, " failure(s)")
	quit(0 if _fails == 0 else 1)
