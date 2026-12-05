extends Node3D
## 砾垣 · 兵团特效（Claude 设计）
## 深色硬边描边，钴蓝和象牙为主色，配体素尘块与火星。
## 只观察阵型、兵团、单位的状态变化来触发，不改任何战斗逻辑、不影响验证结果。
##   · 落位箭头（所有兵种）：下达阵型后在每个槽位写出蓝色像素箭头，士兵到位时亮一下收束；按住 X 时画虚影预览
##   · 拒马 / 推进只在对应兵团技能存在时观察
##   · 拒马：盾尖落地时每面盾前荡出方块震纹和泥土块；起身时扬尘
##   · 拒马挡人：枪尖处火星 + 地面碎星
##   · 推进：前排脚下卷起向前滚的尘浪；撞到敌人时盾击火星 + 震纹
##   · 格挡火星 / 破防碎盾：任何有格挡值的单位（盾矛卫、武将、守将）
##   · 落点瞄准圈（所有用 ground_target 的技能，按形状 rect / circle / cone / curved_sweep 画）：
##     rect / circle / cone 画折角虚线；curved_sweep 画左右 2 m 深蓝半月扫掠走廊、流动切入箭头、终点脱出双箭标、
##     低速助跑暖金段与反骑/障碍红光截断预警；确认时盖印，执行中亮起推进扫波
##   · 骑兵群体表现（观察 Mounted 行为的 mounts / rider_states / slash_events / impact_events）：
##     挂鞍潜驰马侧贴地疾风带、弯月马刀立体青蓝刀光、高速冲撞/掠马掀飞碎星沙尘与大漠马蹄沙尘浪

const Unit = preload("res://scripts/unit.gd")
const InkCanvas = preload("res://scripts/fx/ink_canvas.gd")
const Formation = preload("res://scripts/formation.gd")
const Brace = preload("res://scripts/skills/brace.gd")
const ShieldAdvance = preload("res://scripts/skills/shield_advance.gd")
const Mounted = preload("res://scripts/regiments/mounted_regiment.gd")

const INK := Color("#1b120e")
const BLUE := Color("#3f78d6")
const BLUE_DEEP := Color("#24467f")
const BLUE_HI := Color("#a9c8ff")
const IVORY := Color("#f4ecd6")
const STEEL := Color("#c3cad4")
const SPARK_HOT := Color("#fff1c2")
const SPARK_WARM := Color("#ffae42")
const SPARK_COOL := Color("#b8471a")
const WARN := Color("#df4434")
const WARN_HI := Color("#ffc2a8")
const DUST := [Color("#b49a70"), Color("#a08660"), Color("#c6ae86"), Color("#8f7856")]
const SAND := [Color("#d4b47e"), Color("#bfa068"), Color("#e2c794"), Color("#a0804d")]
const MARK_Y := 0.032
const ARC_Y := 0.028
const CUBES := 640
const WRITE_TIME := 0.16
const SEAL_TIME := 0.34
const MARK_MAX_LIFE := 9.0
const STAMP_TIME := 0.42
const WARM := Color("#e0a35a")
const Projectiles = preload("res://scripts/systems/projectiles.gd")
const BAND_ORANGE := Color("#EB5E1B")
const BAND_YELLOW := Color("#FFBE2E")
const BAND_WHITE := Color("#FFF3B8")
const BAND_DARK := Color("#1F1815")
var hazard_events_seen := 0
var hazard_scars: Array[Dictionary] = []
var hazard_dust_at: Dictionary = {}

var host: Node3D
var canvas := InkCanvas.new()
var now := 0.0
var markers: Array[Dictionary] = []
var arcs: Array[Dictionary] = []
var stars: Array[Dictionary] = []
var slashes: Array[Dictionary] = []

var seen_order := 0
var seen_phase: StringName
var planted := false
var seen_repel := 0
var seen_hits := {}
var seen_slashes := 0
var seen_impacts := 0
var hoof_clock := 0.0
var _last_ram_arc := -INF
var guard_seen := {}
var wave_clock := 0.0
var aim_was_active := false
var stamp := {}
var _dirty := false
var _was_interactive := false

# 评审模式（--fx-review=1）：镜头自动跟到最近一次特效发生处，并补放几次格挡/破防，方便录屏检查。
var review := false
var focus := Vector3.ZERO
var focus_goal := Vector3.ZERO
var review_done := {}


func _ready() -> void:
	canvas.setup(CUBES, 240611)
	add_child(canvas)
	if host:
		seen_order = host.formation.order_number
		focus = host.hero.position
		focus_goal = focus
	review = "--fx-review=1" in OS.get_cmdline_user_args()


func step(delta: float) -> void:
	if host == null:
		return
	now += delta
	_watch_orders()
	var brace: Brace = host.regiment.skill(&"brace")
	if brace:
		_watch_brace(brace)
	var advance: ShieldAdvance = host.regiment.skill(&"shield_advance")
	if advance:
		_watch_advance(advance, delta)
	var mounted := host.regiment as Mounted
	if mounted:
		_watch_mounted(mounted, delta)
	_watch_guards()
	_watch_aim()
	_watch_hazards()
	if host.melee_feedback_enabled:
		_watch_melee_pieces()
	if review:
		_review_extras()
	canvas.advance(delta)
	_dirty = true


func present() -> void:
	if host == null:
		return
	var interactive: bool = host.formation.is_advanced(host.raw_clock) or host.ground_target.active
	if not _dirty and not interactive and not _was_interactive:
		return
	_dirty = false
	_was_interactive = interactive
	_draw_ground()


# ---------------------------------------------------------------- 触发

func _watch_orders() -> void:
	var formation: Formation = host.formation
	if formation.order_number != seen_order:
		seen_order = formation.order_number
		_focus(formation.center)
		for m in markers:
			if m.sealed == INF:
				m.sealed = now
				m.cancel = true
		var reach := 0.01
		for soldier: Unit in formation.assigned:
			reach = maxf(reach, (formation.assigned[soldier] as Vector3).distance_to(formation.center))
		for soldier: Unit in formation.assigned:
			var at: Vector3 = formation.assigned[soldier]
			# 从阵心向外依次显现，像一圈涟漪。
			var delay := 0.20 * at.distance_to(formation.center) / reach
			markers.append({"unit": soldier, "at": at, "dir": formation.assigned_directions[soldier],
				"born": now + delay, "sealed": INF, "cancel": false})
	for m in markers:
		if m.sealed != INF or now < float(m.born) + WRITE_TIME:
			continue
		var data: Dictionary = formation.slot_data(m.unit)
		if data.is_empty() or (data.position as Vector3).distance_squared_to(m.at) > 0.09 \
				or now - float(m.born) > MARK_MAX_LIFE:
			m.sealed = now
			m.cancel = true
		elif data.arrived:
			m.sealed = now
	markers = markers.filter(func(m: Dictionary) -> bool: return now - float(m.sealed) < SEAL_TIME)


func _watch_brace(regiment: Brace) -> void:
	var phase := regiment.phase
	if phase == &"lowering" or phase == &"braced":
		if not planted and (regiment.weight >= 0.9 or phase == &"braced"):
			planted = true
			_brace_plant()
	else:
		planted = false
	if phase == &"rising" and seen_phase != &"rising":
		_brace_rise()
	seen_phase = phase
	if regiment.repel_hits < seen_repel:
		seen_repel = regiment.repel_hits
	if regiment.repel_hits > seen_repel:
		seen_repel = regiment.repel_hits
		var at: Vector3 = regiment.last_repel_at
		var outward: Vector3 = at - host.formation.center
		outward.y = 0.0
		outward = outward.normalized() if outward.length_squared() > 0.0001 else Vector3.FORWARD
		_spear_check(at, outward)


func _watch_advance(regiment: ShieldAdvance, delta: float) -> void:
	if regiment.moving:
		wave_clock += delta
		_focus(host.formation.center + regiment.heading * 1.5)
		if wave_clock >= 0.07:
			wave_clock -= 0.07
			_dust_wave(regiment)
	else:
		wave_clock = 0.0
	for enemy: Unit in regiment.hit_at:
		var at_time: float = regiment.hit_at[enemy]
		if seen_hits.get(enemy, -INF) != at_time:
			seen_hits[enemy] = at_time
			var pusher: Unit = regiment.contacts.get(enemy)
			var from: Vector3 = pusher.position if pusher else enemy.position - regiment.heading * 0.8
			_shield_bash(from.lerp(enemy.position, 0.55), regiment.heading)
	if regiment.hit_at.is_empty() and not seen_hits.is_empty():
		seen_hits.clear()


func _watch_guards() -> void:
	_watch_guard(host.hero)
	for unit: Unit in host.allies:
		_watch_guard(unit)
	for unit: Unit in host.enemies:
		if unit.guard_max > 0.0:
			_watch_guard(unit)


func _watch_guard(unit: Unit) -> void:
	if host.melee_feedback_enabled and unit.melee_contact_time >= unit.guard_hit_at:
		return
	var last: Array = guard_seen.get(unit, [unit.guard_hit_at, unit.last_guard_break_at])
	if unit.last_guard_break_at > float(last[1]):
		_guard_break(unit)
	elif unit.guard_hit_at > float(last[0]) and unit.health > 0:
		_guard_spark(unit)
	guard_seen[unit] = [unit.guard_hit_at, unit.last_guard_break_at]


## 落点瞄准结束：如果紧接着兵团带着落点区出手了，就盖一下印。
func _watch_aim() -> void:
	if host.ground_target.active:
		aim_was_active = true
		return
	if not aim_was_active:
		return
	aim_was_active = false
	var zone: Dictionary = host.regiment.zone
	if zone.is_empty() or zone.get("preview_style", &"") in [&"hazard_band", &"chain_disk", &"unit_lock"]:
		return
	stamp = {"zone": zone.duplicate(), "born": now}
	_focus(zone.center)
	for corner in _zone_corners(zone, 1.0):
		for i in 3:
			canvas.cube(corner + Vector3.UP * 0.05, Vector3(canvas.random.randf_range(-0.8, 0.8), canvas.random.randf_range(1.2, 2.2),
				canvas.random.randf_range(-0.8, 0.8)), canvas.random.randf_range(0.06, 0.1), 0.45, canvas.dirt(), DUST[0], 9.0, 1.6)


func _watch_mounted(regiment: Mounted, delta: float) -> void:
	var fresh_slashes := mini(regiment.slash_total - seen_slashes, regiment.slash_events.size())
	seen_slashes = regiment.slash_total
	for i in range(regiment.slash_events.size() - fresh_slashes, regiment.slash_events.size()):
		_mounted_slash(regiment.slash_events[i])
	var fresh_impacts := mini(regiment.impact_total - seen_impacts, regiment.impact_events.size())
	seen_impacts = regiment.impact_total
	for i in range(regiment.impact_events.size() - fresh_impacts, regiment.impact_events.size()):
		_mounted_impact(regiment.impact_events[i])
	hoof_clock += delta
	if hoof_clock < 0.09:
		return
	hoof_clock = 0.0
	var moving: Array[Unit] = []
	for unit: Unit in regiment.mounts:
		if unit.health > 0 and float(regiment.rider_states[unit].speed) >= 3.6:
			moving.append(unit)
	if moving.is_empty():
		return
	var puffs := mini(3, moving.size())
	var stride := maxi(1, moving.size() / puffs)
	var offset := int(now * 20.0) % moving.size()
	for k in puffs:
		var unit: Unit = moving[(offset + k * stride) % moving.size()]
		var rider: Dictionary = regiment.rider_states[unit]
		var speed: float = rider.speed
		var horse: Node3D = regiment.mounts[unit]
		var forward := _flat(unit.basis.z)
		var fast: bool = speed >= 6.4 or bool(rider.sweeping) or float(rider.hide_weight) > 0.35
		var contacts: Array = horse.hoof_contacts
		var at: Vector3
		if not contacts.is_empty():
			at = contacts[canvas.random.randi() % contacts.size()]
		else:
			var side := Vector3.UP.cross(forward)
			at = unit.position - forward * canvas.random.randf_range(0.35, 0.72) + side * canvas.random.randf_range(-0.30, 0.30)
		_sand_puff(at, -forward, fast)
		if fast and k == 0:
			canvas.cube(Vector3(at.x, 0.06, at.z), -forward * canvas.random.randf_range(1.0, 2.2)
				+ Vector3.UP.cross(forward) * canvas.random.randf_range(-0.6, 0.6) + Vector3.UP * canvas.random.randf_range(0.9, 1.8),
				canvas.random.randf_range(0.05, 0.08), canvas.random.randf_range(0.32, 0.46),
				canvas.dirt(), canvas.dirt().darkened(0.22), 7.5, 1.5)


func _mounted_slash(event: Dictionary) -> void:
	var kind: StringName = event.get("kind", &"normal")
	if kind == &"normal" and slashes.size() >= 4:
		return
	var at: Vector3 = event.position
	var dir := _flat(event.direction)
	var side: float = float(event.get("side", -1.0))
	var radius := 1.75
	var width := 0.64
	var life := 0.28
	var spread := deg_to_rad(124.0)
	var tilt := 0.14
	var height := 1.08
	var glow := 0.85
	var tint := BLUE_HI
	var segs := 7
	if kind == &"saddle_slash":
		radius = 2.35
		width = 0.88
		life = 0.34
		spread = deg_to_rad(154.0)
		tilt = 0.38
		height = 1.15
		glow = 1.35
		tint = BLUE_HI
		segs = 10
		_focus(at)
		var across := Vector3.UP.cross(dir) * side
		for i in 5:
			canvas.cube(at + Vector3.UP * 1.0 + across * 0.75,
				(dir * 1.8 + across * canvas.random.randf_range(1.2, 2.8) + Vector3.UP * canvas.random.randf_range(0.9, 2.2)),
				canvas.random.randf_range(0.036, 0.06), canvas.random.randf_range(0.24, 0.38),
				IVORY, BLUE_HI, 5.5, 2.0, 1.7, 3.0)
		_sand_puff(at + across * 0.35, -dir, true)
	elif kind == &"sweep_slash":
		radius = 2.45
		width = 0.94
		life = 0.36
		spread = deg_to_rad(162.0)
		tilt = 0.10
		height = 1.08
		glow = 1.45
		tint = BLUE_HI
		segs = 10
		_focus(at)
		var across := Vector3.UP.cross(dir) * side
		for i in 6:
			canvas.cube(at + Vector3.UP * 0.95 + across * 0.85,
				(dir * 2.2 + across * canvas.random.randf_range(1.4, 3.0) + Vector3.UP * canvas.random.randf_range(0.7, 2.0)),
				canvas.random.randf_range(0.04, 0.068), canvas.random.randf_range(0.26, 0.42),
				IVORY, BLUE, 6.0, 1.8, 1.6, 2.8)
	slashes.append({"at": at, "dir": dir, "side": side, "born": now, "life": life,
		"radius": radius, "width": width, "spread": spread, "tilt": tilt, "height": height,
		"glow": glow, "tint": tint, "segs": segs, "unit": event.get("unit")})


func _mounted_impact(event: Dictionary) -> void:
	var kind: StringName = event.get("kind", &"ram")
	var at: Vector3 = event.position
	var dir := _flat(event.direction)
	if kind == &"brace_repel":
		_spear_check(at, -dir)
		return
	var ground := Vector3(at.x, 0.0, at.z)
	if kind == &"sweep_knock":
		_focus(at)
		_sparks(at + Vector3.UP * 0.85, dir, 12, 4.4, 1.25)
		stars.append({"at": ground, "born": now, "life": 0.62, "size": 1.35, "dir": dir, "spikes": _spikes(8)})
		arcs.append({"at": ground - dir * 0.25, "dir": dir, "born": now, "life": 0.48,
			"radius": 1.50, "width": 0.24, "spread": 1.95, "glow": 0.75})
		for i in 4:
			_sand_puff(ground + Vector3.UP.cross(dir) * canvas.random.randf_range(-0.45, 0.45), dir, true)
	else:
		if arcs.size() < 2 and now - _last_ram_arc >= 0.14:
			_last_ram_arc = now
			arcs.append({"at": ground - dir * 0.2, "dir": dir, "born": now, "life": 0.34,
				"radius": 1.15, "width": 0.18, "spread": 1.60, "glow": 0.55})
		var side := Vector3.UP.cross(dir)
		_sand_puff(ground + side * canvas.random.randf_range(-0.30, 0.30), dir, false)


func _sand_puff(at: Vector3, dir: Vector3, heavy: bool) -> void:
	var palette := DUST if canvas.random.randf() < 0.45 else SAND
	var tone: Color = palette[canvas.random.randi() % palette.size()]
	var side := Vector3.UP.cross(dir)
	var velocity := dir * canvas.random.randf_range(1.1, 2.4 if heavy else 1.6) \
		+ side * canvas.random.randf_range(-0.65, 0.65) + Vector3.UP * canvas.random.randf_range(0.65, 1.55 if heavy else 1.1)
	var size := canvas.random.randf_range(0.22, 0.34) if heavy else canvas.random.randf_range(0.15, 0.24)
	canvas.cube(Vector3(at.x, 0.11, at.z), velocity, size, canvas.random.randf_range(0.52, 0.78),
		tone, tone.darkened(0.18), 1.2, 2.2, 0.0, 1.0, true)


# ---------------------------------------------------------------- 效果

func _brace_plant() -> void:
	_focus(host.formation.center)
	for soldier: Unit in host.formation.assigned:
		if soldier.health <= 0:
			continue
		var forward := _flat(soldier.global_basis.z)
		var tip := soldier.global_transform * Vector3(0.0, 0.0, 0.40)
		tip.y = 0.0
		var jitter := canvas.random.randf_range(0.0, 0.035)
		arcs.append({"at": tip - forward * 0.05, "dir": forward, "born": now + jitter, "life": 0.46,
			"radius": canvas.random.randf_range(0.50, 0.62), "width": 0.16, "spread": 2.1, "glow": 0.35})
		var side := Vector3.UP.cross(forward)
		for i in 5:
			var velocity := forward * canvas.random.randf_range(0.5, 1.6) + side * canvas.random.randf_range(-1.0, 1.0) \
				+ Vector3.UP * canvas.random.randf_range(1.1, 2.3)
			canvas.cube(tip + side * canvas.random.randf_range(-0.15, 0.15) + Vector3.UP * 0.03, velocity,
				canvas.random.randf_range(0.035, 0.065), canvas.random.randf_range(0.38, 0.58), canvas.dirt(), canvas.dirt().darkened(0.25))
		# 盾尖磕地的一点钢屑
		canvas.cube(tip + Vector3.UP * 0.05, forward * 1.6 + side * canvas.random.randf_range(-1.2, 1.2) + Vector3.UP * 1.8,
			0.022, 0.22, SPARK_HOT, SPARK_WARM, 9.0, 1.0, 1.4)


func _brace_rise() -> void:
	for soldier: Unit in host.formation.assigned:
		if soldier.health <= 0:
			continue
		var forward := _flat(soldier.global_basis.z)
		var tip := soldier.global_transform * Vector3(0.0, 0.0, 0.40)
		tip.y = 0.03
		for i in 2:
			canvas.cube(tip, forward * canvas.random.randf_range(0.2, 0.7) + Vector3.UP * canvas.random.randf_range(0.6, 1.2)
				+ Vector3.UP.cross(forward) * canvas.random.randf_range(-0.6, 0.6),
				canvas.random.randf_range(0.028, 0.045), canvas.random.randf_range(0.30, 0.42), canvas.dirt(), canvas.dirt())


func _spear_check(at: Vector3, outward: Vector3) -> void:
	_focus(at)
	var hit := at + Vector3.UP * 0.85 - outward * 0.30
	_sparks(hit, outward, 26, 5.2, 1.5)
	var ground := at - outward * 0.45
	ground.y = 0.0
	stars.append({"at": ground, "born": now, "life": 0.80, "size": 1.25, "dir": outward, "spikes": _spikes(9)})
	arcs.append({"at": ground - outward * 0.2, "dir": outward, "born": now, "life": 0.45,
		"radius": 1.25, "width": 0.18, "spread": 1.6, "glow": 0.4})
	for i in 6:
		var tone: Color = DUST[canvas.random.randi() % DUST.size()]
		canvas.cube(at + Vector3.UP * 0.08, outward * canvas.random.randf_range(0.6, 1.6) + Vector3.UP * canvas.random.randf_range(0.8, 1.6)
			+ Vector3.UP.cross(outward) * canvas.random.randf_range(-1.0, 1.0),
			canvas.random.randf_range(0.15, 0.24), canvas.random.randf_range(0.5, 0.75), tone, tone.darkened(0.12), 2.0, 2.4, 0.0, 1.0, true)


func _dust_wave(regiment: ShieldAdvance) -> void:
	var heading := regiment.heading
	var side := Vector3.UP.cross(heading)
	var front: Array[Unit] = []
	for soldier: Unit in host.formation.assigned:
		var slot: Vector3 = host.formation.assigned[soldier]
		if soldier.health > 0 and slot.dot(heading) >= regiment.front_depth - 0.85:
			front.append(soldier)
	if front.is_empty():
		return
	# 每拍总量固定，不随前排人数膨胀：盾前一排翻滚的沙尘团 + 脚下往后踢的土块。
	for i in 5:
		var soldier := front[canvas.random.randi() % front.size()]
		var at := soldier.position + heading * canvas.random.randf_range(0.55, 0.85) + side * canvas.random.randf_range(-0.40, 0.40)
		at.y = canvas.random.randf_range(0.10, 0.22)
		var velocity := heading * canvas.random.randf_range(2.6, 3.4) + side * canvas.random.randf_range(-0.6, 0.6) \
			+ Vector3.UP * canvas.random.randf_range(1.1, 2.0)
		var tone: Color = DUST[canvas.random.randi() % DUST.size()]
		canvas.cube(at, velocity, canvas.random.randf_range(0.20, 0.32), canvas.random.randf_range(0.65, 0.95), tone, tone.darkened(0.15), 1.4, 2.2, 0.0, 1.0, true)
	for i in 3:
		var soldier := front[canvas.random.randi() % front.size()]
		var at := soldier.position + side * canvas.random.randf_range(-0.25, 0.25)
		at.y = 0.05
		canvas.cube(at, -heading * canvas.random.randf_range(0.5, 1.2) + Vector3.UP * canvas.random.randf_range(0.8, 1.5),
			canvas.random.randf_range(0.045, 0.07), canvas.random.randf_range(0.30, 0.42), canvas.dirt(), canvas.dirt(), 7.0, 1.6)


func _shield_bash(at: Vector3, heading: Vector3) -> void:
	_focus(at)
	var hit := at
	hit.y = 0.8
	_sparks(hit, heading, 18, 4.2, 1.35)
	var ground := at
	ground.y = 0.0
	arcs.append({"at": ground - heading * 0.25, "dir": heading, "born": now, "life": 0.45,
		"radius": 1.0, "width": 0.14, "spread": 1.6, "glow": 0.45})
	var side := Vector3.UP.cross(heading)
	for i in 8:
		canvas.cube(ground + side * canvas.random.randf_range(-0.4, 0.4) + Vector3.UP * 0.05,
			heading * canvas.random.randf_range(1.5, 3.0) + side * canvas.random.randf_range(-1.2, 1.2) + Vector3.UP * canvas.random.randf_range(1.0, 2.4),
			canvas.random.randf_range(0.04, 0.07), canvas.random.randf_range(0.4, 0.6), canvas.dirt(), canvas.dirt().darkened(0.2))
	for i in 5:
		var tone: Color = DUST[canvas.random.randi() % DUST.size()]
		canvas.cube(ground + side * canvas.random.randf_range(-0.5, 0.5) + Vector3.UP * 0.1,
			heading * canvas.random.randf_range(0.8, 1.8) + side * canvas.random.randf_range(-0.8, 0.8) + Vector3.UP * canvas.random.randf_range(0.8, 1.6),
			canvas.random.randf_range(0.16, 0.26), canvas.random.randf_range(0.55, 0.8), tone, tone.darkened(0.12), 2.0, 2.4, 0.0, 1.0, true)


func _guard_spark(unit: Unit) -> void:
	_focus(unit.global_position)
	var forward := _flat(unit.global_basis.z)
	var at: Vector3
	if unit.passive_guard and unit.shield:
		var mesh := unit.shield as MeshInstance3D
		at = mesh.to_global(mesh.get_aabb().get_center()) + forward * 0.12
	else:
		at = unit.global_position + forward * 0.42 + Vector3.UP * 1.0
	_sparks(at, forward, 11, 3.4, 1.25)


func _guard_break(unit: Unit) -> void:
	_focus(unit.global_position)
	var forward := _flat(unit.global_basis.z)
	var side := Vector3.UP.cross(forward)
	var at: Vector3
	var shards: Array = [STEEL, INK]
	if unit.passive_guard and unit.shield:
		var mesh := unit.shield as MeshInstance3D
		at = mesh.to_global(mesh.get_aabb().get_center()) + forward * 0.1
		shards = [BLUE_DEEP, IVORY, STEEL, BLUE_DEEP]
	else:
		at = unit.global_position + forward * 0.40 + Vector3.UP * 1.0
	_sparks(at, forward, 26, 5.4, 1.6)
	for i in 14:
		var color: Color = shards[i % shards.size()]
		canvas.cube(at + side * canvas.random.randf_range(-0.2, 0.2) + Vector3.UP * canvas.random.randf_range(-0.2, 0.2),
			forward * canvas.random.randf_range(1.0, 2.6) + side * canvas.random.randf_range(-2.0, 2.0) + Vector3.UP * canvas.random.randf_range(1.2, 3.0),
			canvas.random.randf_range(0.07, 0.12), canvas.random.randf_range(0.6, 0.9), color, color.darkened(0.3), 9.0, 0.8)
	var ground := unit.global_position
	ground.y = 0.0
	stars.append({"at": ground + forward * 0.25, "born": now, "life": 0.95, "size": 1.45, "dir": forward, "spikes": _spikes(11)})
	arcs.append({"at": ground - forward * 0.1, "dir": forward, "born": now, "life": 0.5,
		"radius": 1.3, "width": 0.2, "spread": 2.6, "glow": 0.5})


func _sparks(at: Vector3, forward: Vector3, count: int, speed: float, scale: float = 1.0) -> void:
	var side := Vector3.UP.cross(forward)
	for i in count:
		var spray := forward * canvas.random.randf_range(0.4, 1.0) + side * canvas.random.randf_range(-1.0, 1.0) \
			+ Vector3.UP * canvas.random.randf_range(-0.1, 0.9)
		canvas.cube(at, spray.normalized() * speed * canvas.random.randf_range(0.6, 1.25),
			canvas.random.randf_range(0.024, 0.042) * scale, canvas.random.randf_range(0.18, 0.34) * sqrt(scale), SPARK_HOT, SPARK_COOL, 7.0, 2.4, 1.6, 2.6)


# ---------------------------------------------------------------- 评审模式

func _focus(at: Vector3) -> void:
	focus_goal = Vector3(at.x, 0.0, at.z)


func _process(delta: float) -> void:
	if not review or host == null:
		return
	focus = focus.lerp(focus_goal, 1.0 - exp(-5.0 * delta))
	var pitch := deg_to_rad(46.0)
	var back := Vector3(0.0, sin(pitch), cos(pitch)).rotated(Vector3.UP, host.yaw)
	var look := focus + Vector3.UP * 0.5
	(host.stage.camera as Camera3D).look_at_from_position(look + back * 7.0, look)


func _review_extras() -> void:
	var at: float = host.raw_clock
	var soldiers: Array = host.formation.assigned.keys()
	if soldiers.is_empty():
		return
	for moment: float in [20.0, 20.35]:
		if at >= moment and not review_done.has(moment):
			review_done[moment] = true
			_guard_spark(soldiers[0])
	if at >= 20.8 and not review_done.has(20.8):
		review_done[20.8] = true
		_guard_break(soldiers[0])


# ---------------------------------------------------------------- 体素块


# ---------------------------------------------------------------- 地面线条

func _prune_timed(items: Array[Dictionary]) -> void:
	var write := 0
	for i in items.size():
		var item := items[i]
		if now - float(item.born) < float(item.life):
			items[write] = item
			write += 1
	items.resize(write)


func _draw_ground() -> void:
	if not arcs.is_empty():
		_prune_timed(arcs)
	if not stars.is_empty():
		_prune_timed(stars)
	if not slashes.is_empty():
		_prune_timed(slashes)
	var formation: Formation = host.formation
	var previewing := formation.is_advanced(host.raw_clock)
	var aiming: bool = host.ground_target.active
	var zone: Dictionary = host.regiment.zone
	var skill: RefCounted = host.regiment.active_skill
	if skill and skill.melee_fx_style() == &"rolling_pieces" and skill.phase_age <= 0.30:
		zone = skill.zone
	var hiding := _has_hiding_riders()
	var sweeping := _has_sweeping_riders()
	var flying_system := _projectile_system()
	var walls := flying_system != null and not flying_system.hazards.active_zones.is_empty()
	if not stamp.is_empty() and now - float(stamp.born) > STAMP_TIME:
		stamp.clear()
	if not canvas.begin(not (markers.is_empty() and arcs.is_empty() and stars.is_empty() and slashes.is_empty())
			or (host.melee_feedback_enabled and _has_off_balance()) or previewing or aiming or not zone.is_empty() or not stamp.is_empty() or hiding or sweeping or walls or not hazard_scars.is_empty()):
		return
	if not zone.is_empty():
		_draw_committed_zone(zone)
	if host.melee_feedback_enabled and int(host.melee_event_counts.get(&"parry", 0)) > 0:
		_draw_off_balance_feet()
	for scar in hazard_scars:
		_band_fill(scar, Color("#1E1917", 0.48 * (1.0 - floorf((float(host.clock) - float(scar.time)) * 2.0) / 6.0)))
	if walls:
		for wall: Dictionary in flying_system.hazards.active_zones:
			if wall.style == &"burning_band":
				_draw_burning_band(wall)
	if not stamp.is_empty():
		_draw_stamp()
	if aiming:
		_draw_aim()
	if previewing:
		_draw_preview(formation)
	for m in markers:
		_draw_marker(m)
	for a in arcs:
		_draw_arc(a)
	for s in stars:
		_draw_star(s)
	if hiding:
		_draw_saddle_wind()
	if sweeping:
		_draw_sweep_blades()
	for sl in slashes:
		_draw_slash(sl)
	canvas.finish()


func _has_hiding_riders() -> bool:
	var mounted := host.regiment as Mounted
	return mounted != null and mounted.skill_id == &"saddle_hide"


func _has_sweeping_riders() -> bool:
	var mounted := host.regiment as Mounted
	return mounted != null and mounted.skill_id == &"curved_sweep" and mounted.phase == &"sweeping"


## 挂鞍潜驰：马身迎箭侧流线风带 + 顺马肩折向后方的柔顺空气流丝，50° 俯视下“挂鞍避矢”态一目了然。
func _draw_saddle_wind() -> void:
	var mounted := host.regiment as Mounted
	if mounted == null:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	for unit: Unit in mounted.rider_states:
		if unit.health <= 0:
			continue
		var rider: Dictionary = mounted.rider_states[unit]
		var weight: float = rider.hide_weight
		if weight < 0.25:
			continue
		var forward := _flat(unit.basis.z)
		var right := Vector3.UP.cross(forward)
		var side: float = float(rider.hide_side)
		var speed_factor := clampf(float(rider.speed) / 7.2, 0.45, 1.2)
		var alpha := weight * 0.84
		var stream := 2.05 * speed_factor
		var pulse := sin(now * 16.0 + unit.position.x * 1.7) * 0.05
		# 两段折弯柔顺风带：前胸迎风微收 → 马腹外扩 → 尾端渐隐收细
		var p_front := unit.position + right * (-side * 0.34) + forward * 0.56 + Vector3.UP * (0.76 + pulse)
		var p_mid := unit.position + right * (-side * 0.62) - forward * (stream * 0.22) + Vector3.UP * (0.64 + pulse)
		var p_tail := p_mid - forward * (stream * 0.78) + right * (side * 0.14) + Vector3.UP * 0.06
		canvas.ribbon(p_front, p_mid, 0.04, 0.17, Color(BLUE_HI, 0.25 * alpha), Color(BLUE_HI, alpha), 0.85, eye)
		canvas.ribbon(p_tail, p_mid, 0.0, 0.17, Color(BLUE, 0.0), Color(BLUE_HI, alpha), 0.85, eye)
		canvas.ribbon(p_tail, p_mid, 0.0, 0.07, Color(IVORY, 0.0), Color(IVORY, alpha), 1.15, eye)
		# 马肩迎箭侧第二道短流线
		var s_front := unit.position + right * (side * 0.28) + forward * 0.54 + Vector3.UP * (0.98 - pulse)
		var s_mid := unit.position + right * (side * 0.52) - forward * (stream * 0.18) + Vector3.UP * (0.90 - pulse)
		var s_tail := s_mid - forward * (stream * 0.68) - right * (side * 0.10)
		canvas.ribbon(s_front, s_mid, 0.03, 0.12, Color(BLUE_HI, 0.2 * alpha), Color(BLUE_HI, alpha * 0.8), 0.75, eye)
		canvas.ribbon(s_tail, s_mid, 0.0, 0.12, Color(BLUE_DEEP, 0.0), Color(BLUE_HI, alpha * 0.8), 0.75, eye)


## 掠马夺缰执行中：每名掠切骑手马刀外侧拉出一道贴身弯曲的深蓝+象牙白弯刃流风。
func _draw_sweep_blades() -> void:
	var mounted := host.regiment as Mounted
	if mounted == null:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	for unit: Unit in mounted.rider_states:
		if unit.health <= 0:
			continue
		var rider: Dictionary = mounted.rider_states[unit]
		if not bool(rider.sweeping):
			continue
		var forward := _flat(unit.basis.z)
		var right := Vector3.UP.cross(forward)
		var side: float = float(rider.slash_side)
		var lead := unit.position + right * (side * 0.78) + forward * 0.78 + Vector3.UP * 1.02
		var crest := unit.position + right * (side * 1.24) + forward * 0.05 + Vector3.UP * 0.96
		var tail := unit.position + right * (side * 0.62) - forward * 1.75 + Vector3.UP * 0.84
		canvas.ribbon(lead, crest, 0.05, 0.24, Color(IVORY, 0.45), Color(BLUE_HI, 0.86), 0.95, eye)
		canvas.ribbon(tail, crest, 0.0, 0.28, Color(INK, 0.0), Color(INK, 0.52), 0.0, eye)
		canvas.ribbon(tail, crest, 0.0, 0.20, Color(BLUE, 0.0), Color(BLUE_HI, 0.86), 1.0, eye)
		canvas.ribbon(tail, crest, 0.0, 0.085, Color(IVORY, 0.0), Color(IVORY, 0.95), 1.3, eye)


## 弯月马刀立体青蓝新月刀光：径向从外刃象牙白 → 苍蓝 → 内侧深色渐隐（注意 quad 沿径向传边！）。
func _draw_slash(s: Dictionary) -> void:
	var age := now - float(s.born)
	if age < 0.0:
		return
	var u := clampf(age / float(s.life), 0.0, 1.0)
	var sweep := 1.0 - pow(1.0 - clampf(u / 0.48, 0.0, 1.0), 2.8)
	var fade := 1.0 - smoothstep(0.36, 1.0, u)
	if fade <= 0.01:
		return
	var anchor: Vector3 = s.at
	var unit_ref = s.get("unit")
	if is_instance_valid(unit_ref) and unit_ref is Node3D:
		anchor = (unit_ref as Node3D).position
	var dir: Vector3 = s.dir
	var side: float = float(s.side)
	var forward := _flat(dir)
	var right := Vector3.UP.cross(forward)
	var center := Vector3(anchor.x, float(s.height), anchor.z) + right * (side * 0.16)
	var radius := float(s.radius) * lerpf(0.88, 1.10, sweep)
	var width := float(s.width) * lerpf(1.0, 0.46, u)
	var spread := float(s.spread)
	var tilt_y := float(s.tilt) * radius * 0.35
	var tint: Color = s.tint
	var glow := float(s.glow) * (1.0 - 0.45 * u)
	var start_angle := -spread * 0.44
	var end_angle := start_angle + spread * sweep
	var segs: int = int(s.get("segs", 7))
	var inner_r := maxf(radius - width, 0.18)
	var mid_r := radius - width * 0.34
	var l_out := Color(IVORY, 0.98 * fade).srgb_to_linear()
	var l_mid := Color(tint, 0.84 * fade).srgb_to_linear()
	var l_in := Color(BLUE_DEEP, 0.0).srgb_to_linear()
	var l_rim := Color(INK, 0.86 * fade).srgb_to_linear()
	var uv_0 := Vector2.ZERO
	var uv_out := Vector2(maxf(glow, 0.0), 0.0)
	var uv_mid := Vector2(maxf(glow * 0.55, 0.0), 0.0)
	var uv_mid2 := Vector2(maxf(glow * 0.35, 0.0), 0.0)
	var inv_segs := 1.0 / float(segs)
	var a0 := start_angle * side
	var d0 := forward * cos(a0) + right * sin(a0)
	var y0 := Vector3(0.0, sin(a0 * side) * tilt_y, 0.0)
	var p0_rim := center + d0 * radius + y0 - Vector3(0.0, 0.01, 0.0)
	var p0_out := center + d0 * radius + y0
	var p0_mid := p0_out
	var p0_in := p0_out
	for i in range(1, segs + 1):
		var f1 := float(i) * inv_segs
		var a1 := lerpf(start_angle, end_angle, f1) * side
		var w1 := sin(PI * f1)
		var d1 := forward * cos(a1) + right * sin(a1)
		var y1 := Vector3(0.0, sin(a1 * side) * tilt_y, 0.0)
		var p1_rim := center + d1 * (radius + 0.11 * w1) + y1 - Vector3(0.0, 0.01, 0.0)
		var p1_out := center + d1 * radius + y1
		var p1_mid := center + d1 * lerpf(radius, mid_r, w1) + y1
		var p1_in := center + d1 * lerpf(radius, inner_r, w1) + y1
		canvas.quad_lin(p0_rim, p1_rim, l_rim, uv_0, p0_out, p1_out, l_out, uv_out)
		canvas.quad_lin(p0_out, p1_out, l_out, uv_out, p0_mid, p1_mid, l_mid, uv_mid)
		canvas.quad_lin(p0_mid, p1_mid, l_mid, uv_mid2, p0_in, p1_in, l_in, uv_0)
		p0_rim = p1_rim
		p0_out = p1_out
		p0_mid = p1_mid
		p0_in = p1_in


func _draw_preview(formation: Formation) -> void:
	var points: Array[Vector3] = formation._positions(formation.preview_center, formation.preview_heading, formation.selection)
	var pulse := 0.5 + 0.5 * sin(now * 6.0)
	for at in points:
		var direction := formation.preview_heading
		if formation.selection == Formation.Shape.RING:
			direction = _flat(at - formation.preview_center)
		# 长按 X 预览：和下令后的箭头同样是深色描边深蓝，只是轻轻呼吸，表示还没确认。
		_arrow(at, direction, 1.0, 0.72 + 0.2 * pulse, BLUE, 0.12 + 0.1 * pulse, 0.95, true)


func _draw_marker(m: Dictionary) -> void:
	var age := now - float(m.born)
	if age < 0.0:
		return
	var reveal := 1.0 - pow(1.0 - clampf(age / WRITE_TIME, 0.0, 1.0), 2.0)
	var alpha := 1.0
	var tint := BLUE
	var glow := 0.18 + 0.08 * sin(now * 4.0 + float(m.born) * 9.0)
	var scale := 1.0
	if m.sealed != INF:
		var t := (now - float(m.sealed)) / SEAL_TIME
		if m.cancel:
			alpha = 1.0 - t
		else:
			# 到位：先闪象牙白，再放大淡出，像印章落定
			var flash := 1.0 - smoothstep(0.0, 0.35, t)
			tint = BLUE.lerp(IVORY, flash)
			glow = 0.2 + 0.9 * flash
			alpha = 1.0 - smoothstep(0.3, 1.0, t)
			scale = 1.0 + 0.22 * smoothstep(0.0, 1.0, t)
	_arrow(m.at, m.dir, reveal, alpha, tint, glow, scale, true)


## 槽位箭头：箭头 + 短尾，线段从箭尖往两翼、再往尾部写出。
func _arrow(center: Vector3, forward: Vector3, reveal: float, alpha: float, tint: Color, glow: float, scale: float, ink: bool) -> void:
	var f := _flat(forward)
	var r := Vector3.UP.cross(f)
	var c := Vector3(center.x, MARK_Y, center.z)
	var tip := c + f * 0.26 * scale
	var left := c + (f * 0.0 + r * 0.22) * scale
	var right := c + (f * 0.0 - r * 0.22) * scale
	var tail_from := c + f * 0.10 * scale
	var tail_to := c - f * 0.24 * scale
	var head := clampf(reveal * 1.6, 0.0, 1.0)
	var tail := clampf(reveal * 2.4 - 1.4, 0.0, 1.0)
	var w := 0.10 * scale
	if ink:
		var line := Color(INK, 0.78 * alpha)
		canvas.brush(tip, tip.lerp(left, head), w + 0.055, w * 0.55 + 0.045, line, 0.0)
		canvas.brush(tip, tip.lerp(right, head), w + 0.055, w * 0.55 + 0.045, line, 0.0)
		if tail > 0.0:
			canvas.brush(tail_from, tail_from.lerp(tail_to, tail), w * 0.8 + 0.05, w * 0.4 + 0.04, line, 0.0)
	var body := Color(tint, alpha)
	var lift := Vector3.UP * 0.001
	canvas.brush(tip + lift, tip.lerp(left, head) + lift, w, w * 0.55, body, glow)
	canvas.brush(tip + lift, tip.lerp(right, head) + lift, w, w * 0.55, body, glow)
	if tail > 0.0:
		canvas.brush(tail_from + lift, tail_from.lerp(tail_to, tail) + lift, w * 0.8, w * 0.4, body, glow)


## 拒马/盾击震纹：前方一道新月形暗弧向外荡开，两头收尖。
func _draw_arc(a: Dictionary) -> void:
	var age := now - float(a.born)
	if age < 0.0:
		return
	var u := clampf(age / float(a.life), 0.0, 1.0)
	var radius := 0.10 + (float(a.radius) - 0.10) * (1.0 - pow(1.0 - u, 2.6))
	var width := float(a.width) * lerpf(1.0, 0.35, u)
	var alpha := 1.0 - smoothstep(0.25, 1.0, u)
	var dir: Vector3 = a.dir
	var base := atan2(dir.z, dir.x)
	var spread := float(a.spread)
	var center: Vector3 = a.at
	center.y = ARC_Y
	var l0 := Color(BLUE, 0.0).srgb_to_linear()
	var l1 := Color(BLUE, 0.95 * alpha).srgb_to_linear()
	var l2 := Color(INK, 0.92 * alpha).srgb_to_linear()
	var l3 := Color(INK, 0.0).srgb_to_linear()
	var uv0 := Vector2.ZERO
	var uv1 := Vector2(maxf(float(a.glow), 0.0), 0.0)
	var n := 6
	var inv_n := 1.0 / float(n)
	var a0 := base - 0.5 * spread
	var d0 := Vector3(cos(a0), 0.0, sin(a0))
	var k0 := 0.0
	for i in range(1, n + 1):
		var t1 := float(i) * inv_n
		var a1 := base + (t1 - 0.5) * spread
		var k1 := sin(PI * t1)
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var w0 := width * k0
		var w1 := width * k1
		var p0_0 := center + d0 * maxf(radius - w0, 0.0)
		var p1_0 := center + d1 * maxf(radius - w1, 0.0)
		var p0_1 := center + d0 * maxf(radius - 0.25 * w0, 0.0)
		var p1_1 := center + d1 * maxf(radius - 0.25 * w1, 0.0)
		var p0_2 := center + d0 * maxf(radius + 0.50 * w0, 0.0)
		var p1_2 := center + d1 * maxf(radius + 0.50 * w1, 0.0)
		var p0_3 := center + d0 * maxf(radius + w0, 0.0)
		var p1_3 := center + d1 * maxf(radius + w1, 0.0)
		canvas.quad_lin(p0_0, p1_0, l0, uv0, p0_1, p1_1, l1, uv1)
		canvas.quad_lin(p0_1, p1_1, l1, uv1, p0_2, p1_2, l2, uv0)
		canvas.quad_lin(p0_2, p1_2, l2, uv0, p0_3, p1_3, l3, uv0)
		d0 = d1
		k0 = k1


## 破防/拒马挡人的地面碎星：几道长短不一的碎片向外炸开，芯里带一点蓝。
func _draw_star(s: Dictionary) -> void:
	var age := now - float(s.born)
	var u := clampf(age / float(s.life), 0.0, 1.0)
	var grow := 1.0 - pow(1.0 - clampf(age / 0.10, 0.0, 1.0), 3.0)
	var alpha := 1.0 - smoothstep(0.35, 1.0, u)
	var center: Vector3 = s.at
	center.y = ARC_Y + 0.002
	var size := float(s.size) * grow
	var dir: Vector3 = s.dir
	var base := atan2(dir.z, dir.x)
	for spike: Vector3 in s.spikes:
		var angle := base + spike.x
		var d := Vector3(cos(angle), 0, sin(angle))
		var length := size * spike.y
		var half := size * spike.z
		var side := Vector3.UP.cross(d)
		var tip := center + d * length
		canvas.tri(center + side * half, Color(INK, 0.9 * alpha), 0.0, center - side * half, Color(INK, 0.9 * alpha), 0.0, tip, Color(INK, 0.0), 0.0)
		var core_tip := center + d * length * 0.55 + Vector3.UP * 0.001
		canvas.tri(center + side * half * 0.45 + Vector3.UP * 0.001, Color(BLUE_HI, 0.8 * alpha), 0.5,
			center - side * half * 0.45 + Vector3.UP * 0.001, Color(BLUE_HI, 0.8 * alpha), 0.5, core_tip, Color(BLUE, 0.0), 0.0)


func _spikes(count: int) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for i in count:
		var angle := TAU * (float(i) + canvas.random.randf_range(-0.3, 0.3)) / count
		result.append(Vector3(angle, canvas.random.randf_range(0.45, 1.0), canvas.random.randf_range(0.06, 0.11)))
	return result


# ---------------------------------------------------------------- 落点区

func _draw_aim() -> void:
	var target = host.ground_target
	var zone: Dictionary = target.selection()
	var style: StringName = zone.get("preview_style", &"")
	if style == &"roll_landing":
		var steer := float(target.steer_axis) if float(target.age) - float(target.rotation_changed_at) <= 0.08 else 0.0
		_draw_roll_landing(zone, target.clamped, steer)
		return
	if style == &"hazard_band":
		_draw_band_preview(zone, target.clamped, float(target.steer_axis) if float(target.age) - float(target.rotation_changed_at) <= 0.08 else 0.0)
		return
	if style == &"unit_lock":
		var origin: Vector3 = host.regiment.free_center()
		var point: Vector3 = target.point
		var reach := (point - origin).slide(Vector3.UP)
		if reach.length() > 1.2:
			var heading := reach.normalized()
			_dashes(origin + heading, point - heading * 0.4, 0.045, Color("#E6DCC4", 0.50), 0.0, 0.32, 0.20, now * 1.8)
		return
	if style == &"chain_disk":
		_draw_disk_preview(zone, target.highlighted)
		return
	var pulse := 0.5 + 0.5 * sin(now * 5.0)
	var appear := smoothstep(0.0, 0.18, float(target.age))
	var tint := WARM if target.clamped else BLUE_HI
	if target.shape == &"curved_sweep":
		zone.curve_flip = float(target.age) - float(target.curve_flipped_at) <= 0.10
		_draw_curved_sweep(zone, tint, appear * (0.82 + 0.16 * pulse), 0.30 + 0.35 * pulse, true, -1.0)
		return
	# 兵团 → 落点的引导虚线：只画到落点区近边，低亮度短线
	var origin: Vector3 = host.regiment.free_center()
	var reach := (Vector3(target.point) - origin).slide(Vector3.UP)
	var near := reach.length() - _zone_depth(zone) * 0.5
	if near > 1.2:
		_dashes(origin + reach.normalized() * 1.0, origin + reach.normalized() * near, 0.06,
			Color(BLUE, 0.32 * appear), 0.05, 0.42, 0.34, now * 1.2)
	_draw_zone(zone, tint, appear * (0.78 + 0.18 * pulse), 0.25 + 0.35 * pulse, 1.0 + 0.05 * (1.0 - appear), true)


func _draw_committed_zone(zone: Dictionary) -> void:
	if zone.get("preview_style") == &"roll_landing":
		_draw_roll_landing(zone, false, 0.0)
		return
	if zone.get("preview_style", &"") in [&"hazard_band", &"chain_disk", &"unit_lock"]:
		return
	var regiment = host.regiment
	var phase: StringName = regiment.phase
	var alpha := 1.0
	if phase == &"reloading":
		alpha = 1.0 - smoothstep(0.0, 0.45, float(regiment.phase_age))
	elif phase == &"windup" or phase == &"runup":
		alpha = 0.72 + 0.28 * (0.5 + 0.5 * sin(now * 16.0))
	if alpha <= 0.01:
		return
	if zone.get("shape") == &"curved_sweep":
		var progress := float(zone.get("progress", 0.0)) if phase == &"sweeping" else -1.0
		if phase == &"sweeping":
			alpha *= 1.0 - smoothstep(0.84, 1.0, progress)
		_draw_curved_sweep(zone, BLUE, alpha, 0.35, false, progress)
		return
	if zone.get("shape") == &"cone":
		_draw_fan_sweep(zone, phase, alpha)
		return
	_draw_zone(zone, BLUE, alpha, 0.2, 1.0, false)
	if phase != &"sweeping" or zone.get("shape") != &"rect":
		return
	# 扫线：按出手顺序从一侧扫到另一侧（与落点区技能的 lerp(-半宽, +半宽) 同向），扫过的部分半透明底色
	var skill = regiment.active_skill
	var span := float(skill.params.interval) * (int(skill.params.shots) - 1) if skill else 2.0
	var t := clampf(float(regiment.phase_age) / maxf(span, 0.001), 0.0, 1.0)
	var forward: Vector3 = zone.heading
	var across := Vector3.UP.cross(forward)
	var half_w := float(zone.half_width)
	var half_d := float(zone.half_depth)
	var c := Vector3(Vector3(zone.center).x, MARK_Y, Vector3(zone.center).z)
	var line := lerpf(-half_w, half_w, t)
	var a0 := c + across * -half_w
	var a1 := c + across * line
	canvas.quad(a0 + forward * half_d, a0 - forward * half_d, Color(INK, 0.16), 0.0,
		a1 + forward * half_d, a1 - forward * half_d, Color(INK, 0.16), 0.0)
	var lift := Vector3.UP * 0.002
	canvas.brush(a1 - forward * half_d + lift, a1 + forward * half_d + lift, 0.2, 0.2, Color(INK, 0.7), 0.0)
	canvas.brush(a1 - forward * half_d + lift * 2.0, a1 + forward * half_d + lift * 2.0, 0.1, 0.1, Color(IVORY, 0.95), 0.9)


## 扇面扫射：淡淡的扇形范围 + 一道从左转到右的扫线（绕 Vector3.DOWN 转 lerp(−半角, +半角)，从左到右），扫过的扇面铺一层半透明色块。
func _draw_fan_sweep(zone: Dictionary, phase: StringName, alpha: float) -> void:
	var regiment = host.regiment
	var size: Vector2 = zone.size
	var reach := size.x
	var half := size.y
	var forward: Vector3 = _flat(zone.heading)
	var c := Vector3(Vector3(zone.center).x, MARK_Y, Vector3(zone.center).z)
	var yaw := atan2(forward.x, forward.z)
	var inner := 2.2
	var outline := alpha * (0.45 if phase == &"reloading" else 0.6)
	for side: float in [-1.0, 1.0]:
		var edge := forward.rotated(Vector3.UP, half * side)
		_dashes(c + edge * inner, c + edge * reach, 0.12, Color(BLUE, outline), 0.15, 0.7, 0.4, 0.0)
	canvas.ring(c, reach, 0.22, Color(INK, 0.5 * outline), 0.0, 28, yaw - half, yaw + half)
	canvas.ring(c + Vector3.UP * 0.001, reach, 0.11, Color(BLUE, outline), 0.2, 28, yaw - half, yaw + half)
	var t := 0.0
	if phase == &"sweeping":
		var skill = regiment.active_skill
		var span := float(skill.params.interval) * (int(skill.params.shots) - 1) if skill else 1.75
		t = clampf(float(regiment.phase_age) / maxf(span, 0.001), 0.0, 1.0)
	elif phase == &"reloading":
		t = 1.0
	elif phase == &"windup":
		return
	# 已扫过的扇面：一层半透明色块（三角扇）
	var from := -half
	var to := lerpf(-half, half, t)
	var steps := maxi(1, ceili((to - from) / deg_to_rad(4.0)))
	var wash := Color(INK, 0.13 * alpha)
	for k in steps:
		var a0 := forward.rotated(Vector3.DOWN, lerpf(from, to, float(k) / steps))
		var a1 := forward.rotated(Vector3.DOWN, lerpf(from, to, float(k + 1) / steps))
		canvas.quad(c + a0 * inner, c + a0 * reach, wash, 0.0, c + a1 * inner, c + a1 * reach, wash, 0.0)
	if phase != &"sweeping":
		return
	# 扫线：深色底边 + 象牙白亮芯，越往外越细
	var ray := forward.rotated(Vector3.DOWN, to)
	var lift := Vector3.UP * 0.002
	canvas.brush(c + ray * inner + lift, c + ray * reach + lift, 0.34, 0.12, Color(INK, 0.7 * alpha), 0.0)
	canvas.brush(c + ray * inner + lift * 2.0, c + ray * reach + lift * 2.0, 0.16, 0.05, Color(IVORY, 0.95 * alpha), 0.9)


func _draw_stamp() -> void:
	var t := (now - float(stamp.born)) / STAMP_TIME
	var flash := 1.0 - smoothstep(0.0, 1.0, t)
	_draw_zone(stamp.zone, BLUE.lerp(IVORY, flash), flash, 0.4 + 1.2 * flash, 1.0 + 0.14 * (1.0 - flash), false)


## 通用落点区：rect 画四角折角 + 虚线边 + 斜纹 + 中心 X；circle 画轮廓环 + 四个刻度；cone 画两条边 + 弧。
func _draw_zone(zone: Dictionary, tint: Color, alpha: float, glow: float, scale: float, hatch: bool) -> void:
	var c := Vector3(Vector3(zone.center).x, MARK_Y, Vector3(zone.center).z)
	var forward: Vector3 = _flat(zone.heading)
	var across := Vector3.UP.cross(forward)
	var size: Vector2 = zone.size
	var ink := Color(INK, 0.8 * alpha)
	var body := Color(tint, alpha)
	var lift := Vector3.UP * 0.001
	match zone.shape:
		&"rect":
			var hw := size.x * 0.5 * scale
			var hd := size.y * 0.5 * scale
			var corners := _zone_corners(zone, scale)
			# 整块区域一层淡蓝底色，远处也看得出范围
			var wash := Color(BLUE, (0.16 if hatch else 0.1) * alpha)
			canvas.quad(Vector3(corners[0].x, MARK_Y - 0.002, corners[0].z), Vector3(corners[1].x, MARK_Y - 0.002, corners[1].z), wash, 0.0,
				Vector3(corners[3].x, MARK_Y - 0.002, corners[3].z), Vector3(corners[2].x, MARK_Y - 0.002, corners[2].z), wash, 0.0)
			var arm := minf(1.0, minf(hw, hd) * 0.8)
			for i in 4:
				var p: Vector3 = corners[i]
				p.y = MARK_Y
				var to_x := -signf((p - c).dot(across)) * across
				var to_z := -signf((p - c).dot(forward)) * forward
				for leg: Vector3 in [to_x, to_z]:
					canvas.brush(p, p + leg * arm, 0.34, 0.2, ink, 0.0)
					canvas.brush(p + lift, p + leg * arm + lift, 0.2, 0.09, body, glow)
			# 角钩之间的虚线边
			for i in 4:
				var p0: Vector3 = corners[i]
				var p1: Vector3 = corners[(i + 1) % 4]
				p0.y = MARK_Y
				p1.y = MARK_Y
				var edge := (p1 - p0).normalized()
				_dashes(p0 + edge * (arm + 0.25), p1 - edge * (arm + 0.25), 0.09, Color(tint, 0.7 * alpha), glow * 0.5,
					0.42, 0.3, 0.0)
			if hatch:
				# 斜纹缓缓朝扫射方向流动，提示“从一侧扫到另一侧”
				var gap := 0.85
				var drift := fposmod(now * 0.9, gap)
				var x := -hw - hd + drift
				while x < hw + hd:
					# 45° 斜线：横向 = x + 纵深，裁进矩形
					var lo := maxf(-hd, -hw - x)
					var hi := minf(hd, hw - x)
					if hi - lo > 0.2:
						var from := c + across * (x + lo) + forward * lo
						var to := c + across * (x + hi) + forward * hi
						canvas.brush(from + lift * 0.5, to + lift * 0.5, 0.07, 0.07, Color(tint, 0.26 * alpha), 0.0)
					x += gap
				_center_x(c, forward, across, 0.6, ink, body, glow)
		&"circle":
			var r := size.x * scale
			canvas.ring(c, r, 0.2, ink, 0.0, 40)
			canvas.ring(c + lift, r, 0.1, body, glow, 40)
			for k in 4:
				var dir := forward.rotated(Vector3.UP, k * PI * 0.5)
				canvas.brush(c + dir * (r - 0.45), c + dir * (r + 0.05), 0.16, 0.06, body, glow)
			if hatch:
				_center_x(c, forward, across, 0.42, ink, body, glow)
		&"cone":
			var r := size.x * scale
			var half := size.y
			for side in [-1.0, 1.0]:
				var edge := forward.rotated(Vector3.UP, half * side)
				canvas.brush(c, c + edge * r, 0.18, 0.12, ink, 0.0)
				canvas.brush(c + lift, c + edge * r + lift, 0.1, 0.05, body, glow)
			var yaw := atan2(forward.x, forward.z)
			canvas.ring(c, r, 0.2, ink, 0.0, 20, yaw - half, yaw + half)
			canvas.ring(c + lift, r, 0.1, body, glow, 20, yaw - half, yaw + half)
		&"curved_sweep":
			_draw_curved_sweep(zone, tint, alpha, glow, hatch, -1.0)


## 可弯曲弧形掠切路径：左右扫掠深蓝走廊 + 外弧刀锋主线 + 流动切入箭头 + 终点脱出双箭标 + 助跑暖金段 + 反骑红光预警。
func _draw_curved_sweep(zone: Dictionary, tint: Color, alpha: float, glow: float, preview: bool, progress: float) -> void:
	var points: PackedVector3Array = zone.get("curve_points", PackedVector3Array())
	var count := points.size()
	if count < 2:
		return
	var half_w := Vector2(zone.size).x * 0.5
	var flip := bool(zone.get("curve_flip", false))
	var out_sign := signf(float(zone.get("curvature", 0.32)))
	if is_zero_approx(out_sign):
		out_sign = 1.0
	var blocked := bool(zone.get("blocked", false))
	var block_index := int(zone.get("block_index", -1))
	var runup := bool(zone.get("runup_needed", false))
	var lift := Vector3.UP * 0.0015
	var y_wash := MARK_Y - 0.003

	# 预计算每点水平坐标、切线与外凸侧法向
	var pts: Array[Vector3] = []
	var tangents: Array[Vector3] = []
	var normals: Array[Vector3] = []
	var cum_len: Array[float] = [0.0]
	for i in count:
		pts.append(Vector3(points[i].x, MARK_Y, points[i].z))
		if i > 0:
			cum_len.append(cum_len[i - 1] + pts[i - 1].distance_to(pts[i]))
	var total_len := maxf(cum_len[count - 1], 0.001)
	for i in count:
		var t_vec := _flat(pts[mini(i + 1, count - 1)] - pts[maxi(i - 1, 0)])
		tangents.append(t_vec)
		# 与 ground_target.gd 一致：t_vec.cross(UP) 指向右侧，乘 out_sign 正好指向外凸扫掠侧
		normals.append(t_vec.cross(Vector3.UP))

	# 1. 走廊底晕（横向平滑渐隐，无锯齿！外凸掀飞侧深蓝刃光更凝实）与双侧线条边
	for i in count - 1:
		var seg_t := float(i) / float(count - 1)
		var is_blocked_seg := blocked and block_index > 0 and i >= block_index - 1
		var is_runup_seg := preview and runup and i < 3
		var is_swept := progress >= 0.0 and seg_t <= progress
		var seg_tint := WARN if is_blocked_seg else (WARM if is_runup_seg else tint)
		var p0 := pts[i]
		var p1 := pts[i + 1]
		var n0 := normals[i] * out_sign
		var n1 := normals[i + 1] * out_sign

		# 底晕：按横向边传给 quad（内缘 alpha=0 → 中线深青蓝 → 外凸刃翼亮青 → 外缘淡出）
		var w_center := Color(INK if is_swept else BLUE, (0.28 if preview else 0.22) * alpha)
		if is_blocked_seg:
			w_center = Color(WARN, 0.28 * alpha)
		elif is_runup_seg:
			w_center = Color(WARM, 0.24 * alpha)
		var w_out := Color(seg_tint, (0.22 if preview else 0.16) * alpha)
		var w_zero := Color(seg_tint, 0.0)
		var c0 := Vector3(p0.x, y_wash, p0.z)
		var c1 := Vector3(p1.x, y_wash, p1.z)
		canvas.quad(c0 - n0 * half_w, c1 - n1 * half_w, w_zero, 0.0, c0, c1, w_center, 0.0)
		canvas.quad(c0, c1, w_center, 0.0, c0 + n0 * (half_w * 0.72), c1 + n1 * (half_w * 0.72), w_out, glow * 0.2)
		canvas.quad(c0 + n0 * (half_w * 0.72), c1 + n1 * (half_w * 0.72), w_out, glow * 0.2,
			c0 + n0 * half_w, c1 + n1 * half_w, w_zero, 0.0)

		# 外凸侧主弧刃边（宽厚深色底边 + 亮苍蓝/象牙主锋）
		var o0 := p0 + n0 * half_w
		var o1 := p1 + n1 * half_w
		var edge_ink := Color(INK, (0.86 if not is_blocked_seg else 0.90) * alpha)
		var edge_col := Color(WARN_HI if is_blocked_seg else (Color("#F4ECD6") if flip else seg_tint), alpha * 0.96)
		if is_blocked_seg and i % 2 == 1:
			pass
		else:
			canvas.brush(o0, o1, 0.36, 0.36, edge_ink, 0.0)
			canvas.brush(o0 + lift, o1 + lift, 0.19, 0.19, edge_col, glow * 0.95)

		# 内侧节奏虚线边
		if i % 2 == 0:
			var in0 := p0 - n0 * half_w
			var in1 := p1 - n1 * half_w
			canvas.brush(in0, in1, 0.20, 0.20, Color(INK, 0.65 * alpha), 0.0)
			canvas.brush(in0 + lift, in1 + lift, 0.11, 0.11, Color(seg_tint, 0.80 * alpha), glow * 0.45)

		# 中心脊线（低速助跑前段呈暖金虚线提示）
		if not is_runup_seg or i % 2 == 0:
			var spine_col := Color(WARN if is_blocked_seg else (WARM if is_runup_seg else IVORY),
				(0.84 if preview else 0.58) * alpha)
			canvas.brush(p0 + lift * 1.4, p1 + lift * 1.4, 0.11, 0.11, spine_col, glow * 0.8)

	# 2. 预览流动方向箭头（4 枚沿弧游动）或执行中推进月牙扫波
	if preview:
		for k in 4:
			var u := fposmod(now * 0.40 + float(k) * 0.25, 0.90) + 0.05
			var sample := _curve_at(pts, tangents, cum_len, total_len * u)
			var sample_idx: int = sample.idx
			var blocked_here := blocked and block_index > 0 and sample_idx >= block_index - 1
			var runup_here := runup and sample_idx < 3
			var chev_col := WARN_HI if blocked_here else (WARM if runup_here else IVORY)
			_sweep_chevron(sample.pos, sample.tan, half_w * 0.46, alpha * 0.92, chev_col, glow + 0.35)
	elif progress >= 0.0:
		var wave := _curve_at(pts, tangents, cum_len, total_len * clampf(progress, 0.0, 1.0))
		var wave_pos: Vector3 = wave.pos
		var wave_tan: Vector3 = wave.tan
		var wn := Vector3.UP.cross(wave_tan)
		var wl := wave_pos - wn * half_w + lift * 2.0
		var wr := wave_pos + wn * half_w + lift * 2.0
		canvas.brush(wl, wr, 0.32, 0.32, Color(INK, 0.75 * alpha), 0.0)
		canvas.brush(wl + lift, wr + lift, 0.16, 0.16, Color(IVORY, 0.96 * alpha), 1.15)
		_sweep_chevron(wave_pos + wave_tan * 0.35, wave_tan, half_w * 0.65, alpha, BLUE_HI, 1.0)

	# 3. 起点锚环 + 终点脱出双箭标大箭头
	var start_col := WARM if (preview and runup) else tint
	canvas.ring(pts[0], 0.55, 0.12, Color(INK, 0.65 * alpha), 0.0, 18)
	canvas.ring(pts[0] + lift, 0.55, 0.06, Color(start_col, 0.85 * alpha), glow * 0.5, 18)
	var exit_dir := _flat(zone.get("exit_heading", tangents[count - 1]))
	var end_col := WARN if blocked else IVORY
	_sweep_chevron(pts[count - 1] + exit_dir * 0.55, exit_dir, half_w * 0.72, alpha, end_col, glow + 0.55)
	_sweep_chevron(pts[count - 1] - exit_dir * 0.35, exit_dir, half_w * 0.52, alpha * 0.85, BLUE_HI if not blocked else WARN_HI, glow + 0.3)

	# 4. 反骑/障碍阻挡红光预警标志
	if blocked:
		var at: Vector3 = zone.get("block_at", pts[clampi(block_index, 0, count - 1)])
		var bc := Vector3(at.x, MARK_Y + 0.004, at.z)
		var pulse := 0.5 + 0.5 * sin(now * 11.0)
		var rad := 0.92 + 0.14 * pulse
		canvas.ring(bc, rad, 0.22, Color(INK, 0.85 * alpha), 0.0, 24)
		canvas.ring(bc + lift, rad, 0.12, Color(WARN, 0.96 * alpha), 0.9 + 0.5 * pulse, 24)
		for diag: Vector3 in [Vector3(1, 0, 1).normalized(), Vector3(1, 0, -1).normalized()]:
			canvas.brush(bc - diag * 0.65, bc + diag * 0.65, 0.24, 0.24, Color(INK, 0.85 * alpha), 0.0)
			canvas.brush(bc - diag * 0.62 + lift, bc + diag * 0.62 + lift, 0.12, 0.12, Color(WARN_HI, alpha), 1.1 + 0.4 * pulse)


func _curve_at(pts: Array[Vector3], tangents: Array[Vector3], cum_len: Array[float], dist: float) -> Dictionary:
	for i in range(1, pts.size()):
		if dist <= cum_len[i] or i == pts.size() - 1:
			var span := maxf(cum_len[i] - cum_len[i - 1], 0.0001)
			var f := clampf((dist - cum_len[i - 1]) / span, 0.0, 1.0)
			return {"pos": pts[i - 1].lerp(pts[i], f), "tan": tangents[i - 1].lerp(tangents[i], f).normalized(), "idx": i - 1}
	return {"pos": pts[0], "tan": tangents[0], "idx": 0}


func _sweep_chevron(at: Vector3, forward: Vector3, wing: float, alpha: float, tint: Color, glow: float) -> void:
	var f := _flat(forward)
	var r := Vector3.UP.cross(f)
	var c := Vector3(at.x, MARK_Y + 0.002, at.z)
	var tip := c + f * (wing * 0.72)
	var left := c - f * (wing * 0.38) + r * wing
	var right := c - f * (wing * 0.38) - r * wing
	var lift := Vector3.UP * 0.0015
	canvas.brush(tip, left, 0.34, 0.14, Color(INK, 0.86 * alpha), 0.0)
	canvas.brush(tip, right, 0.34, 0.14, Color(INK, 0.86 * alpha), 0.0)
	canvas.brush(tip + lift, left + lift, 0.19, 0.07, Color(tint, alpha), glow)
	canvas.brush(tip + lift, right + lift, 0.19, 0.07, Color(tint, alpha), glow)


func _center_x(c: Vector3, forward: Vector3, across: Vector3, arm: float, ink: Color, body: Color, glow: float) -> void:
	var lift := Vector3.UP * 0.001
	for d: Vector3 in [(forward + across).normalized(), (forward - across).normalized()]:
		canvas.brush(c - d * arm, c + d * arm, 0.28, 0.18, ink, 0.0)
		canvas.brush(c - d * arm + lift, c + d * arm + lift, 0.13, 0.07, Color(IVORY, body.a), glow + 0.3)


func _zone_corners(zone: Dictionary, scale: float) -> Array[Vector3]:
	if zone.shape == &"curved_sweep":
		var pts: PackedVector3Array = zone.get("curve_points", PackedVector3Array())
		if pts.size() >= 3:
			return [pts[0], pts[pts.size() / 2], pts[pts.size() - 1]]
		return [zone.center]
	var c: Vector3 = zone.center
	var forward: Vector3 = _flat(zone.heading)
	var across := Vector3.UP.cross(forward)
	var size: Vector2 = zone.size
	var hw := size.x * 0.5 * scale
	var hd := size.y * 0.5 * scale
	if zone.shape != &"rect":
		var r := size.x * scale
		return [c + forward * r, c + across * r, c - forward * r, c - across * r]
	return [c - across * hw - forward * hd, c + across * hw - forward * hd,
		c + across * hw + forward * hd, c - across * hw + forward * hd]


func _zone_depth(zone: Dictionary) -> float:
	var size: Vector2 = zone.size
	if zone.shape == &"curved_sweep":
		return size.y
	return size.y if zone.shape == &"rect" else size.x * 2.0


func _dashes(a: Vector3, b: Vector3, width: float, color: Color, glow: float, dash: float, gap: float, phase: float) -> void:
	var along := b - a
	var length := along.length()
	if length < 0.01:
		return
	var dir := along / length
	var t := -fposmod(phase, dash + gap)
	while t < length:
		var t0 := maxf(t, 0.0)
		var t1 := minf(t + dash, length)
		if t1 > t0 + 0.02:
			canvas.brush(Vector3(a.x, MARK_Y, a.z) + dir * t0, Vector3(a.x, MARK_Y, a.z) + dir * t1, width, width, color, glow)
		t += dash + gap


# ---------------------------------------------------------------- 几何工具




static func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length_squared() > 0.000001 else Vector3.FORWARD


func _projectile_system() -> Projectiles:
	# Array 的首个节点在当前场景是兵团弹池。
	return get_tree().get_first_node_in_group(&"projectiles") as Projectiles


func _watch_hazards() -> void:
	var system := _projectile_system()
	if system == null:
		return
	var events := system.hazards.events
	var fresh := mini(system.hazards.event_total - hazard_events_seen, events.size())
	hazard_events_seen = system.hazards.event_total
	for i in range(events.size() - fresh, events.size()):
		var event: Dictionary = events[i]
		if event.style == &"burning_band" and event.effect == &"zone_expired":
			hazard_scars.append(event)
			hazard_dust_at.erase(event.id)
	for i in range(hazard_scars.size() - 1, -1, -1):
		if float(host.clock) - float(hazard_scars[i].time) >= 3.0:
			hazard_scars.remove_at(i)
	for wall: Dictionary in system.hazards.active_zones:
		if wall.style != &"burning_band":
			continue
		var age := float(host.clock) - float(wall.born)
		var tick := floori(age * 4.0)
		var seen := int(hazard_dust_at.get(wall.id, -1))
		if age >= 6.6 and seen != -2:
			_wall_particles(wall, 18, 16, 0.30, tick)
			hazard_dust_at[wall.id] = -2
		elif age >= 0.30 and age < 6.6 and tick != seen:
			_wall_particles(wall, 0, 2, 0.65, tick)
			hazard_dust_at[wall.id] = tick


func _wall_particles(wall: Dictionary, sparks: int, smoke: int, life: float, pulse: int) -> void:
	for i in sparks + smoke:
		var offset := fposmod((i + pulse) * 0.61803399, 1.0) - 0.5
		var at := _band_local(wall, offset * float(wall.size.x), sin(i * 6.1) * 0.65, 0.32)
		if i < sparks:
			canvas.cube(at, Vector3.UP * 0.85, 0.065, life, BAND_YELLOW, BAND_ORANGE, 0.0, 0.6, 0.48)
		else:
			canvas.cube(at, Vector3.UP * 0.30, 0.10, life, Color("#5E5A57"), Color("#8F8B85"), 0.0, 0.3)


func _draw_band_preview(zone: Dictionary, clipped: bool, steer: float) -> void:
	var half: Vector2 = Vector2(zone.size) * 0.5
	var pulse := 0.62 + 0.38 * sin(now * 12.0)
	var color := Color(WARM, pulse) if clipped else BAND_YELLOW
	var marker := color
	_band_fill(zone, Color(BAND_ORANGE, 0.14))
	for i in 15:
		var offset := -half.x - half.y + i * 0.68 + fposmod(now * 0.8, 0.68)
		var a := maxf(-half.x, offset - half.y)
		var b := minf(half.x, offset + half.y)
		if a < b:
			_pixel_strip(_band_local(zone, a, a - offset, 0.035),
				_band_local(zone, b, b - offset, 0.035), 0.14, Color(BAND_ORANGE, 0.22))
	_band_frame(zone, color, color, true)
	var corners := half
	_band_corners(zone, corners, 0.75, 0.38, 0.042, BAND_DARK)
	_band_corners(zone, corners, 0.75, 0.18, 0.045, marker, steer)
	_band_corners(zone, half + Vector2.ONE * 0.75, 0.32, 0.07, 0.037, Color("#D89A3C", 0.28))
	const MARK_WIDTH := 0.40
	for sign: float in [-1.0, 1.0]:
		var highlight := BAND_WHITE if sign == steer else marker
		for i in 2:
			var x := sign * (corners.x + 0.57 + i * 0.62)
			var tip := _band_local(zone, x + 0.24 * sign, 0.0, 0.046)
			_pixel_chevron(_band_local(zone, x - 0.16 * sign, -0.38, 0.046), tip,
				_band_local(zone, x - 0.16 * sign, 0.38, 0.046), MARK_WIDTH, highlight)
	var center := _band_local(zone, 0.0, 0.0, 0.047)
	var across := _band_axis(zone)
	var forward: Vector3 = zone.heading
	var tip := center + forward * 0.65
	if steer != 0.0:
		var turn := center + across * 0.72 * steer + forward * 0.20
		_pixel_chevron(turn - forward * 0.28, turn, turn - across * 0.28 * steer, 0.15, BAND_WHITE)
	for extra: float in [0.20, 0.0]:
		var tint := BAND_DARK if extra > 0.0 else marker
		_pixel_strip(center - across * 0.55, center + across * 0.55, 0.24 + extra, tint)
		_pixel_strip(center - forward * 0.45, tip, MARK_WIDTH + extra, tint)
		_pixel_strip(center + forward * 0.34 - across * 0.34, tip, MARK_WIDTH + extra, tint)
		_pixel_strip(center + forward * 0.34 + across * 0.34, tip, MARK_WIDTH + extra, tint)


func _draw_disk_preview(zone: Dictionary, targets: Array[Unit]) -> void:
	var center: Vector3 = Vector3(zone.center).slide(Vector3.UP) + Vector3.UP * 0.043
	var radius := float(zone.size.x)
	var tint := Color("#E6DCC4", 0.75) if targets.is_empty() else Color("#FF9B26", 0.82 + 0.18 * sin(now * 7.0))
	_pixel_ring(center, radius, 24, 0.14, tint, false)
	_pixel_plus(center, 0.25, tint)
	for i in 4:
		var toward := Vector3.RIGHT.rotated(Vector3.UP, PI * 0.5 * i)
		_pixel_strip(center + toward * (radius - 0.24), center + toward * (radius + 0.24), 0.10, tint)
	for i in targets.size():
		var marker := {"center": targets[i].position, "heading": zone.heading}
		_band_corners(marker, Vector2.ONE * 0.29, 0.18, 0.11, 0.055, Color("#E8451E"))
		_band_corners(marker, Vector2.ONE * 0.29, 0.15, 0.055, 0.058, BAND_WHITE)
		if i < 8:
			_pixel_ring(Vector3(marker.center).slide(Vector3.UP) + Vector3.UP * 0.038,
				2.5, 16, 0.08, Color(BAND_YELLOW, 0.36), true)


func _draw_burning_band(zone: Dictionary) -> void:
	var age := float(host.clock) - float(zone.born)
	var half: Vector2 = Vector2(zone.size) * 0.5
	var level := 1.0 if age < 6.6 else (3.0 - floorf((age - 6.6) * 7.5)) / 3.0
	_band_fill(zone, Color("#2A1E18", 0.68))
	_band_frame(zone, Color(BAND_ORANGE, level), Color(BAND_YELLOW, level))
	var extent := half + Vector2.ONE * 0.75
	for x: float in [-1.0, 0.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var a := _band_local(zone, x * extent.x - 0.25, z * extent.y, 0.053)
			var b := _band_local(zone, x * extent.x, z * (extent.y + 0.22), 0.053)
			var c := _band_local(zone, x * extent.x + 0.25, z * extent.y, 0.053)
			_pixel_chevron(a, b, c, 0.12, Color("#F5C842", 0.45 * level))
	var ignition: Vector3 = zone.get("first_contact", zone.center)
	var start := (ignition - Vector3(zone.center)).dot(_band_axis(zone))
	var sweep := minf(age / 0.30, 1.0)
	if age < 0.30:
		for x: float in [lerpf(start, -half.x, sweep), lerpf(start, half.x, sweep)]:
			_pixel_strip(_band_local(zone, x, -half.y, 0.047), _band_local(zone, x, half.y, 0.047),
				0.55, Color(BAND_WHITE, 1.0 - sweep * 0.65))
	for i in 12:
		var x := -half.x + (i + 0.5) * half.x / 6.0
		if x < lerpf(start, -half.x, sweep) or x > lerpf(start, half.x, sweep):
			continue
		for side: float in [-0.5, 0.5]:
			var low := _band_local(zone, x - 0.34, side * half.y, 0.038)
			var high := _band_local(zone, x + 0.34, side * half.y, 0.038)
			_pixel_strip(low, high, half.y * 0.92, Color(Color("#5C1810") if (i % 2 == 0) == (side > 0.0)
				else Color("#4A3122"), 0.55))
		var z := (fposmod(i * 0.69, 1.0) - 0.5) * half.y * 1.4
		var flicker := 0.13 * (floorf(fposmod(age * 11.0 + i * 3.17, 4.0)) / 3.0)
		var at := _band_local(zone, x, z, 0.04)
		_flame_panel(at, _band_axis(zone), (0.40 + flicker) * level)
		_flame_panel(at, Vector3(zone.heading), (0.40 + flicker) * level)


func _flame_panel(at: Vector3, side: Vector3, height: float) -> void:
	for i in 3:
		var width := (0.31 - i * 0.085) * 0.5
		var lo := at + Vector3.UP * height * (i / 3.0)
		var hi := lo + Vector3.UP * height / 3.0
		var tint: Color = [Color("#A62216"), BAND_ORANGE, BAND_YELLOW][i]
		canvas.quad(lo - side * width, lo + side * width, tint, 0.0, hi - side * width, hi + side * width, tint, 0.0)


func _band_frame(zone: Dictionary, tint: Color, accent: Color, outline: bool = false) -> void:
	var half: Vector2 = Vector2(zone.size) * 0.5
	for sign: float in [-1.0, 1.0]:
		_pixel_dashes(_band_local(zone, -half.x, sign * half.y, 0.04),
			_band_local(zone, half.x, sign * half.y, 0.04), tint, accent, outline)
		_pixel_dashes(_band_local(zone, sign * half.x, -half.y, 0.04),
			_band_local(zone, sign * half.x, half.y, 0.04), tint, accent, outline)


func _band_corners(zone: Dictionary, half: Vector2, arm: float, width: float, y: float, tint: Color, steer := 0.0) -> void:
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var point := _band_local(zone, x * half.x, z * half.y, y)
			var color := BAND_WHITE if x == steer else tint
			_pixel_strip(point, point - _band_axis(zone) * x * arm, width, color)
			_pixel_strip(point, point - Vector3(zone.heading) * z * arm, width, color)


func _band_fill(zone: Dictionary, color: Color) -> void:
	var half: Vector2 = Vector2(zone.size) * 0.5
	_pixel_strip(_band_local(zone, -half.x, 0.0, 0.029), _band_local(zone, half.x, 0.0, 0.029), half.y * 2.0, color)


func _band_local(zone: Dictionary, x: float, z: float, y: float) -> Vector3:
	return Vector3(zone.center).slide(Vector3.UP) + _band_axis(zone) * x + Vector3(zone.heading) * z + Vector3.UP * y


static func _band_axis(zone: Dictionary) -> Vector3:
	return Vector3.UP.cross(Vector3(zone.heading))


func _pixel_plus(at: Vector3, extent: float, tint: Color) -> void:
	_pixel_strip(at - Vector3.RIGHT * extent, at + Vector3.RIGHT * extent, 0.09, tint)
	_pixel_strip(at - Vector3.BACK * extent, at + Vector3.BACK * extent, 0.09, tint)


func _pixel_ring(at: Vector3, radius: float, segments: int, width: float, tint: Color, broken: bool) -> void:
	for i in segments:
		var a := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / segments) * radius
		var b := Vector3.RIGHT.rotated(Vector3.UP, TAU * (i + (0.66 if broken else 1.0)) / segments) * radius
		if broken:
			_pixel_strip(at + a, at + b, width, tint)
		else:
			var corner := Vector3(a.x, 0, b.z) if absf(b.x - a.x) < absf(b.z - a.z) else Vector3(b.x, 0, a.z)
			_pixel_strip(at + a, at + corner, width, tint)
			_pixel_strip(at + corner, at + b, width, tint)


func _pixel_chevron(a: Vector3, tip: Vector3, b: Vector3, width: float, tint: Color) -> void:
	_pixel_strip(a, tip, width + 0.20, BAND_DARK)
	_pixel_strip(b, tip, width + 0.20, BAND_DARK)
	_pixel_strip(a, tip, width, tint)
	_pixel_strip(b, tip, width, tint)


func _pixel_dashes(a: Vector3, b: Vector3, tint: Color, accent: Color, outline: bool) -> void:
	var travel := b - a
	var length := travel.length()
	var dir := travel / length
	for i in ceili(length / 0.73):
		var offset := i * 0.73
		var start := a + dir * offset
		var end := a + dir * minf(offset + 0.45, length)
		if outline:
			_pixel_strip(start, end, 0.30, BAND_DARK)
		_pixel_strip(start, end, 0.10, tint if i % 2 == 0 else accent)


func _has_off_balance() -> bool:
	return int(host.melee_event_counts.get(&"parry", 0)) > 0 \
		and host.enemies.any(func(enemy: Unit) -> bool: return enemy.health > 0 and enemy.statuses.has(&"off_balance"))


func _draw_off_balance_feet() -> void:
	for target: Unit in host.enemies:
		if target.health <= 0 or not target.statuses.has(&"off_balance"):
			continue
		var center := target.position + Vector3.UP * 0.049
		var angle := sin(now * 2.8) * 0.22
		for side: float in [-1.0, 1.0]:
			var left := center + Vector3(-0.38, 0.0, side * 0.34).rotated(Vector3.UP, angle)
			var right := center + Vector3(0.38, 0.0, side * 0.34).rotated(Vector3.UP, angle)
			_pixel_strip(left, right, 0.14, Color("#230A1F"))
			_pixel_strip(left + Vector3.UP * 0.002, right + Vector3.UP * 0.002, 0.064, Color("#E048A8"))


func _draw_roll_landing(zone: Dictionary, clipped: bool, steer: float) -> void:
	var half: Vector2 = Vector2(zone.size) * 0.5
	var color := Color("#F2B632") if clipped else Color("#7ED957")
	_band_fill(zone, Color("#2E5E2A", 0.25))
	for i in 14:
		var offset := -half.x - half.y + i * 0.75
		var a := maxf(-half.x, offset - half.y)
		var b := minf(half.x, offset + half.y)
		if a < b:
			_pixel_strip(_band_local(zone, a, a - offset, 0.034),
				_band_local(zone, b, b - offset, 0.034), 0.085, Color("#2E5E2A", 0.83))
	_band_frame(zone, color, color, true)
	_band_corners(zone, half, 0.70, 0.32, 0.043, Color("#1B120E"))
	_band_corners(zone, half, 0.70, 0.16, 0.048, Color("#D4FF9E") if steer != 0.0 else color)
	var center: Vector3 = host.regiment.free_center()
	var point: Vector3 = zone.center
	var reach := (point - center).slide(Vector3.UP)
	if reach.length() > 2.1:
		_dashes(center + reach.normalized() * 0.3, point - reach.normalized() * 1.65,
			0.075, color, 0.0, 0.33, 0.18, now * 1.6)


func _watch_melee_pieces() -> void:
	var skill: RefCounted = host.regiment.active_skill
	if skill == null or skill.melee_fx_style() != &"rolling_pieces":
		return
	var pulse := int(host.physics_tick) % 7
	var i := 0
	for unit: Unit in host.allies:
		i += 1
		if unit.pose_phase != &"ROLL_ROLL" or i % 7 != pulse:
			continue
		var at := unit.position - unit.basis.z * 0.26 + Vector3.UP * 0.12
		for j in 3:
			var side := float(j - 1)
			var color := Color("#6FD452") if j == 1 else Color("#B49A70")
			canvas.cube(at + unit.basis.x * side * 0.12,
				-unit.basis.z * (0.9 + 0.35 * j) + Vector3.UP * (0.68 + 0.28 * j),
				0.10 + 0.02 * j, 0.36 + 0.04 * j, color, Color(color, 0.0), 4.0)


func _pixel_strip(a: Vector3, b: Vector3, width: float, tint: Color) -> void:
	var side := (b - a).cross(Vector3.UP).normalized() * width * 0.5
	canvas.quad(a + side, a - side, tint, 0.0, b + side, b - side, tint, 0.0)
