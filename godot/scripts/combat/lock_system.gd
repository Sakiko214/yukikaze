# lock_system.gd — P2b-LOGIC：导弹锁定系统独立逻辑移植（index.html 当前树实证锚点）。
#
# 纯逻辑静态类：候选选择 / Tab 循环 / 锁定建立与丢失，全部状态经注入 state Dictionary。
# 视觉副作用（addTextP/sfx/HUD）不在范围。
#
# == 上游锚点 ==
#   lockCandidates  5956  候选 = 1800 内敌导弹 + 锁定点屏内敌机/假回波/JAM 设施
#                         锁定点屏 rng：jamming 20km / 电子战邻近(3500 内 ew 敌机) 35km / 常规 50km
#                         吊舱模式（pod.on 且非 special/假回波/设施豁免规则见下）：锥内 dot/dd ≥ 0.985
#   cycleLock       6082  state!=="playing" 直接返回；空候选 → mslTarget=null, lockT=0；
#                         否则 mslTarget = cands[(indexOf(mslTarget)+1) % len]（null → 首个）；
#                         manualLockTgt = mslTarget（自动锁定不抢占）；lockT = 1（即时锁定）
#   updateLock      6093  死亡/dying>0 → 丢锁；超距（hostile 2200 / 其余 50000）→ 丢锁；
#                         否则 lockT += dt*(1−0.55*envI.interf)*(jamInterf>0 ? 0.5 : 1)
#                         （干扰区锁定变慢；上游无钳制——lockT 无上限，fireMissiles 门 lockT>=0.5）
#   ewNearPlayer    5949  3500 内存活 ew 敌机
#   podRay          6263  yaw=atan2(fw.x,fw.z)+pod.yaw；(sin(yaw)cos(pitch), sin(pitch), cos(yaw)cos(pitch))
#
# == state Dictionary 注入契约 ==
#   player: Dictionary   {x,y,z: float, jamming: bool}
#   fr: Vector3          锁定参考轴 = pod.on ? podRay() : playerForward()（调用方注入；
#                        上游在 lockCandidates 内部选取，此处作输入以解除 pod 依赖）
#   pod_on: bool :=false 吊舱模式（锥内筛选开关；special 敌机豁免锥检）
#   missiles: Array[Dictionary]  {x,y,z, hostile, alive, ...}
#   enemies: Array[Dictionary]   {x,y,z, alive, dying, special?, ew?}
#   fake_echoes: Array[Dictionary] {x,y,z, alive}
#   facilities: Array[Dictionary] {x,y,z, alive, faction, kind}
#       设施候选重心偏移 gy = fc.y + FAC_H[kind]*FAC_SCALE*0.3 − player.y（与 weapons.gd 同表）
#   msl_target: Dictionary|null   当前锁定目标（跨帧状态）
#   lock_t: float                 锁定建立进度（cycleLock 置 1；updateLock 递增）
#   manual_lock_tgt: Dictionary|null  手动锁定标记（cycleLock 写入；自动锁定不抢占——上层语义）
#   game_state: String := "playing"   cycleLock 的 state 门（"playing" 才响应）
#   env_interf: float :=0.0       环境干扰（updateLock 减速 1−0.55×）
#   jam_interf: float :=0.0       JAM 干扰（>0 时锁定速度 ×0.5）
#
# 注意：上游按引用比较（cands.indexOf(mslTarget)、m.target===...）；GDScript Dictionary
# 相等为深比较——候选实体须内容互异（坐标不同即天然互异）。
extends RefCounted

const MISSILE_CAND_R := 1800.0        # 敌导弹候选半径
const LOCK_RNG_JAMMING := 20000.0     # 干扰塔在场：锁定点屏 20km
const LOCK_RNG_EW := 35000.0          # 电子战邻近：35km
const LOCK_RNG_NORMAL := 50000.0      # 常规 50km
const POD_CONE_DOT := 0.985           # 吊舱锥内判据（cos ≈ 9.9°）
const EW_NEAR_R := 3500.0             # ewNearPlayer 半径
const HOSTILE_LOCK_R := 2200.0        # 敌导弹（hostile）锁定保持半径
const OTHER_LOCK_R := 50000.0         # 其余目标锁定保持半径
const FAC_GY_FACTOR := 0.3            # 设施候选重心偏移系数
const INTERF_TURN_SLOW := 0.55        # 环境干扰锁定减速
const JAM_LOCK_SLOW := 0.5            # JAM 干扰锁定 ×0.5
const FAC_SCALE := 4.5
const FAC_H := {"radar": 49.0, "jammer": 77.0, "sam": 10.0, "comm": 44.0, "bunker": 14.0}

# ewNearPlayer（5949）：3500 内存活 ew 敌机
static func ew_near_player(st: Dictionary) -> bool:
	var player: Dictionary = st.get("player", {})
	for e in st.get("enemies", []):
		var ed: Dictionary = e
		if not bool(ed.get("alive", false)):
			continue
		if not bool(ed.get("ew", false)):
			continue
		var dx := float(ed.get("x", 0.0)) - float(player.get("x", 0.0))
		var dy := float(ed.get("y", 0.0)) - float(player.get("y", 0.0))
		var dz := float(ed.get("z", 0.0)) - float(player.get("z", 0.0))
		if sqrt(dx * dx + dy * dy + dz * dz) < EW_NEAR_R:
			return true
	return false

# lockCandidates（5956）：候选顺序 = 敌导弹 → 敌机 → 假回波 → JAM 设施
static func lock_candidates(st: Dictionary) -> Array:
	var player: Dictionary = st.get("player", {})
	var px := float(player.get("x", 0.0))
	var py := float(player.get("y", 0.0))
	var pz := float(player.get("z", 0.0))
	var cands: Array = []
	# 敌导弹（1800 内）
	for m in st.get("missiles", []):
		var md: Dictionary = m
		if not bool(md.get("hostile", false)) or not bool(md.get("alive", false)):
			continue
		var dx := float(md.get("x", 0.0)) - px
		var dy := float(md.get("y", 0.0)) - py
		var dz := float(md.get("z", 0.0)) - pz
		if dx * dx + dy * dy + dz * dz < MISSILE_CAND_R * MISSILE_CAND_R:
			cands.append(md)
	# 锁定点屏
	var rng := LOCK_RNG_JAMMING if bool(player.get("jamming", false)) \
			else (LOCK_RNG_EW if ew_near_player(st) else LOCK_RNG_NORMAL)
	var lr2 := rng * rng
	var fr: Vector3 = st.get("fr", Vector3(0, 0, -1))
	var pod_on := bool(st.get("pod_on", false))
	# 敌机（女妖也可锁定——无 type 豁免；special 豁免吊舱锥检）
	for e in st.get("enemies", []):
		var ed: Dictionary = e
		if not bool(ed.get("alive", false)) or float(ed.get("dying", 0.0)) > 0.0:
			continue
		var dx2 := float(ed.get("x", 0.0)) - px
		var dy2 := float(ed.get("y", 0.0)) - py
		var dz2 := float(ed.get("z", 0.0)) - pz
		var dd22 := dx2 * dx2 + dy2 * dy2 + dz2 * dz2
		if dd22 >= lr2:
			continue
		if pod_on and not bool(ed.get("special", false)):
			var dd := sqrt(dd22)
			if dd == 0.0:
				dd = 1.0
			if (dx2 * fr.x + dy2 * fr.y + dz2 * fr.z) / dd < POD_CONE_DOT:
				continue
		cands.append(ed)
	# 假目标：雷达假回波可被锁定（接近/吊舱确认后消散，不能永久骗锁）
	for fk in st.get("fake_echoes", []):
		var fkd: Dictionary = fk
		if not bool(fkd.get("alive", false)):
			continue
		var fdx := float(fkd.get("x", 0.0)) - px
		var fdy := float(fkd.get("y", 0.0)) - py
		var fdz := float(fkd.get("z", 0.0)) - pz
		var fdd := fdx * fdx + fdy * fdy + fdz * fdz
		if fdd >= lr2:
			continue
		if pod_on:
			var fd := sqrt(fdd)
			if fd == 0.0:
				fd = 1.0
			if (fdx * fr.x + fdy * fr.y + fdz * fdz) / fd < POD_CONE_DOT:
				continue
		cands.append(fkd)
	# JAM 地面设施：可锁定（吊舱锥内），FAF 设施不可锁定
	for fc in st.get("facilities", []):
		var fcd: Dictionary = fc
		if not bool(fcd.get("alive", false)) or String(fcd.get("faction", "")) != "JAM":
			continue
		var fh := float(FAC_H.get(String(fcd.get("kind", "")), 0.0)) * FAC_SCALE
		var gx := float(fcd.get("x", 0.0)) - px
		var gy := float(fcd.get("y", 0.0)) + fh * FAC_GY_FACTOR - py
		var gz := float(fcd.get("z", 0.0)) - pz
		var gd := gx * gx + gy * gy + gz * gz
		if gd >= lr2:
			continue
		if pod_on:
			var gl := sqrt(gd)
			if gl == 0.0:
				gl = 1.0
			if (gx * fr.x + gy * fr.y + gz * fr.z) / gl < POD_CONE_DOT:
				continue
		cands.append(fcd)
	return cands

# podRay（6263）：吊舱参考轴（调用方持 pod.yaw/pod.pitch 时可用）
static func pod_ray(fw: Vector3, pod_yaw: float, pod_pitch: float) -> Vector3:
	var yaw := atan2(fw.x, fw.z) + pod_yaw
	var cp := cos(pod_pitch)
	var sp := sin(pod_pitch)
	return Vector3(sin(yaw) * cp, sp, cos(yaw) * cp)

# cycleLock（6082）：循环选择下一候选；空候选优雅返回
static func cycle_lock(st: Dictionary) -> void:
	if String(st.get("game_state", "playing")) != "playing":
		return
	var cands := lock_candidates(st)
	if cands.is_empty():
		st["msl_target"] = null
		st["lock_t"] = 0.0
		return
	var idx := cands.find(st.get("msl_target", null))
	st["msl_target"] = cands[(idx + 1) % cands.size()]
	st["manual_lock_tgt"] = st["msl_target"]   # 手动锁：自动锁定不抢占
	st["lock_t"] = 1.0                         # Tab 即时锁定

# updateLock（6093）：死亡/超距丢锁；否则按干扰系数递增 lock_t
static func update_lock(st: Dictionary, dt: float) -> void:
	var player: Dictionary = st.get("player", {})
	var tgt: Variant = st.get("msl_target", null)
	if tgt != null:
		var td: Dictionary = tgt
		if not bool(td.get("alive", false)) or float(td.get("dying", 0.0)) > 0.0:
			st["msl_target"] = null
			st["lock_t"] = 0.0
			tgt = null
	if tgt != null:
		var td2: Dictionary = tgt
		var dx := float(td2.get("x", 0.0)) - float(player.get("x", 0.0))
		var dy := float(td2.get("y", 0.0)) - float(player.get("y", 0.0))
		var dz := float(td2.get("z", 0.0)) - float(player.get("z", 0.0))
		var rng := HOSTILE_LOCK_R if bool(td2.get("hostile", false)) else OTHER_LOCK_R
		if dx * dx + dy * dy + dz * dz > rng * rng:
			st["msl_target"] = null
			st["lock_t"] = 0.0
		else:
			st["lock_t"] = float(st.get("lock_t", 0.0)) \
					+ dt * (1.0 - INTERF_TURN_SLOW * float(st.get("env_interf", 0.0))) \
					* (JAM_LOCK_SLOW if float(st.get("jam_interf", 0.0)) > 0.0 else 1.0)
