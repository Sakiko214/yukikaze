# world_texts.gd — W12 世界锚定浮动文字生产器（index.html 当前锚点：
# addText3D 8724 / addTextP 8725 / tick 8892-8897（life−=dt；世界文字 y+=40·dt；life≤0 移除）/
# 渲染 alpha=clamp(life,0,1) 11378-11388 / 回绕平移 10028 / killMarks 上限 10 同门 8733-8736）。
# 纯逻辑：记录 schema 与 tactical_overlay 消费者同构（x/y/z/str/life/color；to_screen 读
# world.get("x"/"y"/"z")，tactical_overlay.gd:64-76, 174-178）——main 侧只需把 state.texts 喂给
# extras.world_texts 即可接通（ledger G1 的生产器半边）。
# 偏差记录：上游 texts 无上限（killMarks 有 cap 10、fxSprites FX_MAX 300 同门惯例）——本移植
# 加 TEXT_MAX=64 上限（最旧丢弃），防事件洪水；记录于 README。
class_name WorldTexts
extends RefCounted

const TEXT_MAX := 64
const WORLD_DRIFT_Y := 40.0
const LIFE_DEFAULT_WORLD := 1.2
const LIFE_DEFAULT_SCREEN := 1.0
const COL_HUD := "hud"

static func _push(state: Dictionary, rec: Dictionary) -> void:
	if not state.has("texts"):
		state.texts = []
	(state.texts as Array).append(rec)
	var ts: Array = state.texts
	while ts.size() > TEXT_MAX:
		ts.pop_front()

# 上游 addText3D（8724）：世界锚定浮动文字
static func produce_world_text(state: Dictionary, x: float, y: float, z: float,
		str: String, life: float = -1.0, color: String = COL_HUD) -> Dictionary:
	var rec := {
		"kind": "world", "x": x, "y": y, "z": z, "str": str,
		"life": life if life > 0.0 else LIFE_DEFAULT_WORLD, "t": 0.0,
		"color": color if color != "" else COL_HUD,
	}
	_push(state, rec)
	return rec

# 上游 addTextP（8725）：屏幕空间文字（无坐标）
static func produce_screen_text(state: Dictionary, str: String,
		life: float = -1.0, color: String = COL_HUD) -> Dictionary:
	var rec := {
		"kind": "screen", "str": str,
		"life": life if life > 0.0 else LIFE_DEFAULT_SCREEN, "t": 0.0,
		"color": color if color != "" else COL_HUD,
	}
	_push(state, rec)
	return rec

# 上游 tick（8892-8897）：life−=dt；世界文字上浮 y+=40·dt；life≤0 逆序移除
static func tick(state: Dictionary, dt: float) -> Dictionary:
	var ev := {"expired": 0, "alive": 0, "drifted": 0}
	if not state.has("texts"):
		return ev
	var ts: Array = state.texts
	for t_v in ts:
		var t: Dictionary = t_v
		t.life = float(t.life) - dt
		t.t = float(t.t) + dt
		if t.has("x"):
			t.y = float(t.y) + WORLD_DRIFT_Y * dt
			ev.drifted += 1
	for i in range(ts.size() - 1, -1, -1):
		if float((ts[i] as Dictionary).life) <= 0.0:
			ts.remove_at(i)
			ev.expired += 1
	ev.alive = ts.size()
	return ev

# 渲染淡出律（11378-11388：alpha = clamp(life,0,1)）
static func fade_alpha(rec: Dictionary) -> float:
	return clampf(float(rec.get("life", 0.0)), 0.0, 1.0)

# 回绕平移（10028：texts[i].x += dx; z += dz——仅世界文字）
static func apply_world_shift(state: Dictionary, dx: float, dz: float) -> void:
	if not state.has("texts"):
		return
	for t_v in state.texts:
		var t: Dictionary = t_v
		if t.has("x"):
			t.x = float(t.x) + dx
			t.z = float(t.z) + dz