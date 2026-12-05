extends "res://scripts/tests/harness.gd"

const Data = preload("res://scripts/data/units.gd")
const CombatControl = preload("res://scripts/control.gd")
const Projectiles = preload("res://scripts/systems/projectiles.gd")
const Melee = preload("res://scripts/regiments/melee_regiment.gd")
const CrossbowCases = preload("res://scripts/tests/cases_crossbow.gd")
const Stage = preload("res://scripts/stage.gd")
const OFF_BALANCE := &"off_balance"
const EPS := 0.00001

var regiment: Melee
var roll: RefCounted
var parry: RefCounted
var spawn_state: Dictionary = {}
var swing_ticks: Array[int] = []
var swings: Array[Dictionary] = []


func run(host: Node3D, output: String) -> int:
	arena = host
	formation = arena.formation
	regiment = arena.regiment
	roll = regiment.skills[0]
	parry = regiment.skills[1]
	arena.set_physics_process(false)
	for unit: Unit in arena.units:
		spawn_state[unit] = {"point": unit.position, "yaw": unit.rotation.y, "clock": unit.clock,
			"delay": unit.ai_delay, "ready": unit.ai_ready_at, "hp": unit.max_health, "guard": unit.guard_max,
			"shot_guard": unit.shot_guard_max}
	_architecture()
	_model_and_fx()
	_formation_aim()
	_aim_paths()
	_slotted_roll()
	_skill_contacts()
	_parry()
	_parry_default_field()
	_combo()
	_combo_default_field()
	_passives()
	_commands()
	_idle()
	_stagger()
	_live_damage()
	_clearance()
	await _performance()
	var saved := write_json(output, {"physics_fps": 60, "checks": checks, "measurements": rows})
	if not saved or not _failures().is_empty():
		push_error("藤甲兵校验失败 " + JSON.stringify(_failures()))
		return 1
	return 0


func _case(name: String, assertions: Dictionary, measurements: Dictionary = {}) -> void:
	var passed := true
	for label: String in assertions:
		if not bool(assertions[label]):
			passed = false
			print("FAILED ", name, " / ", label)
	_check(name, passed)
	rows[name] = measurements
	print("VALIDATED " if passed else "MEASURED ", name, ": ", JSON.stringify(measurements))


func _reset() -> void:
	if roll.phase != &"":
		roll.interrupt()
	if parry.phase != &"":
		parry._release()
	roll.remaining = 0.0
	parry.remaining = 0.0
	regiment.reset_swing_timeline(int(regiment.stagger.seed))
	arena.raw_clock = 0.0
	arena.clock = 0.0
	arena.physics_tick = 0
	arena.hitstop = 0.0
	arena.yaw = 0.0
	arena.pitch_offset = 0.0
	arena.zoom_offset = 0.0
	arena.aim_view = 0.0
	arena.requests.clear()
	arena.melee_events.clear()
	arena.melee_event_seq = 0
	arena.melee_event_counts.clear()
	arena.fire_interrupt_notice_at = -INF
	arena._cancel_targeting()
	for unit: Unit in spawn_state:
		var initial: Dictionary = spawn_state[unit]
		unit.max_health = int(initial.hp)
		unit.control_push = Vector3.ZERO
		unit.push_duration = 0.0
		unit.guard_max = float(initial.guard)
		unit.shot_guard_max = float(initial.shot_guard)
		_clean(unit, int(initial.hp))
		unit.position = initial.point
		unit.rotation.y = float(initial.yaw)
		unit.clock = float(initial.clock)
		unit.statuses.clock = unit.clock
		unit.ai_ready_at = float(initial.ready)
		unit.ai_delay = float(initial.delay)
		unit.ai_target = null
		unit.spear_scan_at = -INF
		unit.spear_return_at = -INF
		unit.melee_guard_regen_at = -INF
		unit.pressure_guard_frame = -1
		unit.pressure_guard_source = null
		unit.melee_contact_time = -INF
		unit.melee_contact_reactions = 0
		unit.melee_skill = null
		unit.dodge_arrow_total = -1.0
		unit.pose_phase = &"FOLLOW"
		unit.commander_attack_count = 0
		unit.pose(0.0, 0.0)
	arena.prior_position = arena.hero.position
	arena.camera_target = arena.hero.position
	formation.set_unformed(Formation.State.FOLLOW)
	formation.update_roster()


func _step(ticks: int) -> void:
	for i in ticks:
		arena._physics_process(DT)


func _clear_enemies() -> void:
	for enemy: Unit in arena.enemies:
		_clean(enemy, 0)


func _sparse_field(count: int) -> void:
	_reset()
	_clear_enemies()
	for i in range(count, arena.allies.size()):
		_clean(arena.allies[i], 0)
	arena.hero.position = Vector3(16, 0, 16)
	arena.prior_position = arena.hero.position
	formation.update_roster()


func _zone(center: Vector3, heading := Vector3.FORWARD) -> Dictionary:
	return {"shape": &"rect", "center": center, "heading": heading,
		"size": roll.params.target.size, "preview_style": roll.params.target.preview_style}


func _architecture() -> void:
	var shared := CrossbowCases.new()
	shared._architecture()
	var result: Dictionary = shared.rows.architecture_no_unit_branches
	_case("architecture_no_unit_branches", {"通用文件检索": result.branch_count == 0 and result.missing_files == 0}, result)


func _model_and_fx() -> void:
	var unit: Unit = arena.allies[0]
	var blade: MeshInstance3D = unit.parts.weapon
	var shield: MeshInstance3D = unit.parts.shield
	var blade_dimensions := blade.get_aabb().size
	var shield_bounds := shield.get_aabb()
	var blade_vertices: PackedVector3Array = blade.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var tip_error := INF
	for vertex: Vector3 in blade_vertices:
		tip_error = minf(tip_error, vertex.distance_to(unit.weapon_tip_local))
	var joints := unit.parts.has_all(["footA", "footB", "body", "head", "armA", "armB", "shield",
		"weapon", "tassel", "plume", "face_open", "face_tight", "face_happy"])
	var parents: bool = blade.get_parent() == unit.parts.armB and shield.get_parent() == unit.parts.armA \
		and unit.parts.armA.get_parent() == unit.parts.body and unit.parts.armB.get_parent() == unit.parts.body \
		and unit.parts.head.get_parent() == unit.parts.body and unit.parts.plume.get_parent() == unit.parts.head \
		and unit.parts.tassel.get_parent() == blade
	for face_name: String in Unit.FACES:
		parents = parents and unit.parts[face_name].get_parent() == unit.parts.head
	_case("blade_shield_model_contract", {"部件父子": joints and parents, "圆盾径厚":
		absf(shield_bounds.size.x - 0.58) <= 0.02 and absf(shield_bounds.size.y - 0.58) <= 0.02
		and absf(shield_bounds.size.z - 0.07) <= 0.02, "刀长和尖端": absf(blade_dimensions.z - 1.05) <= 0.02 and tip_error <= 0.01},
		{"刀长_m": blade_dimensions.z, "刀尖误差_m": tip_error, "盾宽_m": shield_bounds.size.x,
		"盾高_m": shield_bounds.size.y, "盾厚_m": shield_bounds.size.z, "口径": "静止导入模型的局部网格"})
	var first: Dictionary = roll.params
	var second: Dictionary = parry.params
	var first_color: Color = first.fx_color
	var second_color: Color = second.fx_color
	var hue := absf(angle_difference(first_color.h * TAU, second_color.h * TAU))
	_case("skill_fx_contrast", {"形、色、动态": first.fx_shape != second.fx_shape and hue >= PI * 0.5
		and first.fx_motion != second.fx_motion, "交互、收尾、打断": first.target.shape == &"rect"
		and first.target.rotatable and not second.has("target") and first.finish_to_free and not second.finish_to_free
		and first.interrupt_by == [&"c"]}, {"色相差_deg": rad_to_deg(hue), "技能1": first.fx_shape, "技能2": second.fx_shape})


func _formation_aim() -> void:
	_reset()
	_clear_enemies()
	var counts: Array[int] = []
	for key: Key in [KEY_F1, KEY_F2, KEY_F3]:
		_key(key)
		_step(1)
		counts.append(formation.assigned.size())
	var order_number := formation.order_number
	var old := formation.preview_center
	_key(KEY_X)
	_step(21)
	arena._process(DT)
	var expected := formation._aim_ground(arena.hero.position, formation.preview_heading, arena.yaw, arena._camera_pitch())
	var offset := formation.preview_center.distance_to(expected)
	var distance := old.distance_to(formation.preview_center)
	var angle := absf(formation.preview_heading.signed_angle_to(arena.stage.reticle_heading(arena.yaw, arena._camera_pitch()), Vector3.UP))
	_case("formation_26_and_x_first_frame", {"槽数": counts == [26, 26, 26], "确认前首帧":
		offset <= 0.05 and distance >= 2.8 and order_number == formation.order_number and angle <= 0.01},
		{"F1_F2_F3": counts, "准星误差_m": offset, "离旧点_m": distance, "方向误差_rad": angle,
		"口径": "26 人、无敌、长按 X 0.35 s，预览第一次绘制"})


func _aim_paths() -> void:
	var cancel_ok := true
	for method: String in ["右键", "Esc", "再按1", "超时"]:
		_reset()
		_clear_enemies()
		_key(KEY_1)
		_step(1)
		var stage_ok: bool = arena.ground_target.active
		var before: int = roll.cast_id
		match method:
			"右键":
				_mouse(MOUSE_BUTTON_RIGHT)
				_mouse(MOUSE_BUTTON_RIGHT, false)
			"Esc": _key(KEY_ESCAPE)
			"再按1": _key(KEY_1)
			"超时":
				_step(479)
				stage_ok = stage_ok and arena.ground_target.active
				_step(1)
		cancel_ok = cancel_ok and stage_ok and not arena.ground_target.active and before == roll.cast_id and roll.remaining == 0.0
	_reset()
	_clear_enemies()
	_key(KEY_2)
	_step(17)
	var before_guard: float = parry.phase_age
	_key(KEY_1)
	_step(1)
	_key(KEY_ESCAPE)
	var kept: bool = parry.phase == &"guarding" and absf(float(parry.phase_age) - before_guard - DT) < EPS
	_reset()
	_clear_enemies()
	_key(KEY_1)
	_step(1)
	var entered: bool = arena.ground_target.active
	var before: int = roll.cast_id
	for i in 24:
		arena._process(DT)
	var raised: float = arena.aim_view
	var enemy: Unit = arena.enemies[0]
	_enemy_at(enemy, arena.ground_target.point, 0.0)
	enemy.statuses.apply(OFF_BALANCE, 4.50)
	arena._process(DT)
	var highlighted: int = arena.ground_target.highlighted.size()
	_mouse(MOUSE_BUTTON_LEFT)
	_mouse(MOUSE_BUTTON_LEFT, false)
	var intercepted: bool = not arena.requests.has("attack") and arena.hero.action != Unit.Action.ATTACK
	var once: bool = roll.cast_id == before + 1 and roll.remaining == 14.0 and not arena.ground_target.active
	_case("roll_aim_enter_confirm_cancel", {"首刻抬镜和唯一高亮": entered and raised > 0.90 and highlighted == 1,
		"确认截获": intercepted and once, "四种取消": cancel_ok, "架势保持": kept},
		{"抬镜_0.4s": raised, "框内失势": highlighted, "取消路径": cancel_ok, "保持架势": kept,
		"口径": "原始团心选区，1 名无近盾失势战士，超时 8 s"})
	_steering()


func _steering() -> void:
	var measurements: Array[Dictionary] = []
	var all_ok := true
	for rate: int in [60, 30]:
		for key: Key in [KEY_A, KEY_D]:
			_reset()
			_key(KEY_1)
			_step(1)
			var axis := -1.0 if key == KEY_A else 1.0
			var dt := 1.0 / rate
			var angles: Array[float] = [float(arena.ground_target._rotation)]
			_hold_aim_key(key, roundi(rate * 0.50), dt, func() -> void: angles.append(float(arena.ground_target._rotation)))
			var error := 0.0
			for i in range(1, angles.size()):
				error = maxf(error, absf(angle_difference(angles[i - 1], angles[i]) - axis * deg_to_rad(120.0) * dt))
			var angle := angle_difference(angles[0], angles[-1])
			for i in roundi(rate * 0.20):
				arena._process(dt)
			var drift := absf(angle_difference(angles[-1], float(arena.ground_target._rotation)))
			_key(key)
			arena._process(dt)
			var tap := absf(angle_difference(angles[-1], float(arena.ground_target._rotation)))
			_release_aim_keys()
			all_ok = all_ok and error <= 0.002 and absf(absf(angle) - 1.0472) <= 0.01 and drift <= 0.001 and tap >= 0.02
			measurements.append({"fps": rate, "axis": axis, "held_s": 0.50, "released_s": 0.20,
				"angle_rad": angle, "error_rad": error, "drift_rad": drift, "tap_rad": tap})
	var matched := absf(float(measurements[0].angle_rad) - float(measurements[2].angle_rad)) <= 0.01 \
		and absf(float(measurements[1].angle_rad) - float(measurements[3].angle_rad)) <= 0.01
	_case("rect_hold_steer_continuous", {"按帧角增量、释放及轻点": all_ok, "帧率无关": matched},
		{"测量": measurements, "口径": "默认战场的瞄准输入，不推进敌我时间"})


func _slotted_roll() -> void:
	_reset()
	_clear_enemies()
	var center := regiment.free_center() + Vector3.FORWARD * 5.0
	roll.start(_zone(center, Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(30.0))))
	var reservations: Array[Vector3] = []
	for entry: Dictionary in roll.members.values():
		reservations.append(entry.slot)
	_step(132)
	var landing := _landing_stats()
	var actual := _min_pair(_feet(arena.allies))
	var empty := {"预约": reservations.size(), "间距预约_m": _min_pair(reservations),
		"结束脚点最小间距_m": actual, "到位": landing.arrived, "框距_m": 5.0, "旋转_deg": 30}
	_reset()
	_key(KEY_F1)
	_step(1)
	var furthest: float = arena.enemies[0].position.z
	for i in 7:
		furthest = maxf(furthest, arena.enemies[i].position.z)
	var row := Vector3(0.0, 0.0, furthest)
	# Keep the field's real AI active. The order positions the troop 3 m from the initial front.
	formation.order(Formation.Shape.SKIRMISH, row + Vector3.BACK * 3.0, Vector3.FORWARD, arena.raw_clock)
	for unit: Unit in arena.allies:
		unit.position = formation.assigned[unit]
		unit.rotation.y = PI
	var initial := regiment.free_center().distance_to(row)
	roll.start(_zone(row + Vector3.FORWARD * 1.10))
	var illegal := 0
	var window_errors := 0
	for tick in 132:
		_step(1)
		for unit: Unit in arena.allies:
			if absf(unit.position.x) > Stage.FIELD_LIMIT or absf(unit.position.z) > Stage.FIELD_LIMIT:
				illegal += 1
			for rock: Vector3 in arena.stage.obstacles:
				if unit.position.distance_to(rock) < Stage.ROCK_RADIUS + arena.UNIT_RADIUS - 0.001:
					illegal += 1
			var state: Dictionary = roll.members.get(unit, {})
			if unit.dodge_arrow_total >= 0.0 and (state.is_empty() or not roll._window_open(state)):
				window_errors += 1
	landing = _landing_stats()
	var across := 0
	for entry: Dictionary in roll.landings.values():
		var point: Vector3 = entry.at
		across += int(point.z <= furthest - 0.35)
	_case("roll_slots_and_front_penetration", {"空场唯一槽和净距": reservations.size() == 26
		and float(empty.间距预约_m) >= 0.80 - EPS and actual >= 0.60 - EPS and int(empty.到位) >= 24,
		"默认前排": absf(initial - 3.0) <= 0.25 and int(landing.arrived) >= 20 and across >= 13,
		"障碍及穿行窗口": illegal == 0 and window_errors == 0}, {"空场": empty,
		"默认场": {"团心至前排_m": initial, "框中心深入_m": 1.10, "到位": landing.arrived,
			"穿前排_0.35m": across, "越界或碰岩": illegal, "窗口错误": window_errors,
			"敌方": "25 名近盾 0 的战士与 1 名近盾 120 的守将，2.20 s"}})


func _landing_stats() -> Dictionary:
	var arrived := 0
	var earliest := 2147483647
	var latest := 0
	for entry: Dictionary in roll.landings.values():
		arrived += int(Vector3(entry.at).distance_to(entry.slot) <= 0.18 + EPS)
		earliest = mini(earliest, int(entry.frame))
		latest = maxi(latest, int(entry.frame))
	return {"arrived": arrived, "span_ticks": maxi(0, latest - earliest)}


func _feet(roster: Array[Unit]) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for unit: Unit in roster:
		if unit.health > 0:
			points.append(unit.position)
	return points


func _min_pair(points: Array[Vector3]) -> float:
	var best := INF
	for i in points.size():
		for j in range(i + 1, points.size()):
			best = minf(best, points[i].distance_to(points[j]))
	return best


func _skill_contacts() -> void:
	_reset()
	_clear_enemies()
	var center := regiment.free_center() + Vector3.FORWARD * 4.5
	var target := _zone(center)
	for i in 10:
		var column := float(i % 4) - 1.5
		var offset := Vector3(column * 1.5, 0.0, -0.48 - 0.70 * floorf(i / 4.0))
		if i >= 8:
			offset.x = 4.20 + float(i - 8)
		_enemy_at(arena.enemies[i], center + offset)
		arena.enemies[i].health = 60
	var marked: Unit = arena.enemies[1]
	marked.statuses.apply(OFF_BALANCE, 4.50)
	roll.start(target)
	_step(132)
	var inside := 0
	var outside := 0
	var at_most_one := true
	var contacts := {}
	var ordinary_damage := true
	var chase_damage := true
	for event: Dictionary in arena.melee_events:
		if event.origin not in [&"slash", &"chase"]:
			continue
		var index: int = arena.enemies.find(event.defender)
		inside += int(index < 8)
		outside += int(index >= 8)
		at_most_one = at_most_one and not contacts.has(index)
		contacts[index] = event.origin
		if event.origin == &"slash":
			ordinary_damage = ordinary_damage and int(event.hp_loss) == 10
		else:
			chase_damage = chase_damage and int(event.hp_loss) == 15 and event.defender == marked
	var boss: Unit = arena.boss
	var source: Unit = arena.allies[0]
	var costs: Array[float] = []
	for chase: bool in [false, true]:
		_clean(boss, 126)
		boss.position = Vector3(0, 0, -1.1)
		boss.rotation.y = 0.0
		source.position = Vector3.ZERO
		boss.try_melee_pressure_guard(source, 2.35, 200 + int(chase))
		if chase:
			boss.statuses.apply(OFF_BALANCE, 4.50)
		roll._slash(source, boss)
		costs.append(120.0 - boss.guard_value)
	_case("roll_slash_contact_distribution", {"野战式扇面分布": inside >= 6 and outside == 0 and at_most_one,
		"普通和追斩伤害": ordinary_damage and chase_damage and contacts.get(1) == &"chase",
		"技能削盾": costs == [14.0, 28.0]},
		{"框内不同敌": inside, "框外": outside, "接触": contacts, "守将扣盾": costs,
		"口径": "框距 4.50 m，8 名无近盾 60 HP 战士在框中、2 名在框外，单次施放 2.20 s；守将夹具有近盾 120、距 1.10 m"})


func _parry_contact(attacker: Unit, defender: Unit, amount := 4, heavy := false) -> int:
	var direction := (defender.position - attacker.position).normalized()
	return arena.melee_contact(attacker, defender, amount, direction,
		CombatControl.State.KNOCKBACK if heavy else CombatControl.State.STAGGER_WEAK,
		{"origin": &"basic", "damage_tag": &"blunt" if heavy else &"slash"}, -1.0, 2.0)


func _surround_case(stanced: bool) -> Dictionary:
	_sparse_field(1)
	var defender: Unit = arena.allies[0]
	formation.order(Formation.Shape.SQUARE, Vector3.ZERO, Vector3.BACK, arena.raw_clock)
	formation.assigned[defender] = Vector3.ZERO
	formation.assigned_directions[defender] = Vector3.BACK
	defender.position = Vector3.ZERO
	defender.rotation.y = 0.0
	defender.ai_ready_at = INF if not stanced else 0.0
	if stanced:
		parry.start()
	_step(14)
	for i in 3:
		var enemy: Unit = arena.enemies[i]
		var angle := (i - 1.0) * 0.64
		_enemy_at(enemy, Vector3.BACK.rotated(Vector3.UP, angle) * (0.95 + 0.10 * i), PI + angle)
		enemy.ai_ready_at = arena.clock
		enemy.ai_delay = 0.05 + 0.08 * i
	var admitted := 0
	var chip := true
	var times := {}
	var interval := INF
	var last_seen := int(arena.melee_event_seq)
	var receipts: Array[Dictionary] = []
	for tick in 210:
		var guard_before := defender.guard_value
		_step(1)
		for event: Dictionary in arena.melee_events:
			if int(event.seq) <= last_seen or event.defender != defender:
				continue
			if event.kind == &"parry":
				var attacker: Unit = event.attacker
				interval = minf(interval, float(event.time) - float(times.get(attacker, -INF)))
				times[attacker] = float(event.time)
				admitted += 1
			elif event.origin == &"basic":
				var direction: Vector3 = event.direction
				receipts.append({"刻": tick, "伤": event.hp_loss, "盾": event.guard_after,
					"正向": defender.basis.z.dot(-direction), "控制": defender.control_state})
				if stanced:
					chip = chip and int(event.hp_loss) == 1 and defender.guard_value == guard_before
		last_seen = int(arena.melee_event_seq)
	return {"loss": defender.max_health - defender.health, "admitted": int(parry.admitted) if stanced else 0,
		"reflected": int(parry.reflected) if stanced else 0, "events": admitted, "interval_s": interval,
		"chip": chip, "接触": receipts}


func _parry() -> void:
	var guarded := _surround_case(true)
	var open := _surround_case(false)
	var rear := true
	var push := 0.0
	var heavy_condition := false
	for angle: float in [100.0, 150.0, 0.0]:
		_sparse_field(1)
		var defender: Unit = arena.allies[0]
		defender.position = Vector3.ZERO
		defender.rotation.y = 0.0
		parry.start()
		_step(16)
		var attacker: Unit = arena.boss if angle == 0.0 else arena.enemies[0]
		_enemy_at(attacker, Vector3.BACK.rotated(Vector3.UP, deg_to_rad(angle)) * 1.20,
			atan2(-sin(deg_to_rad(angle)), -cos(deg_to_rad(angle))))
		if angle == 0.0:
			attacker.commander_attack_count = 2
			arena._strike(attacker, [defender])
		else:
			_parry_contact(attacker, defender)
		parry.melee_flush_reactions()
		if angle == 0.0:
			push = defender.control_push.length()
			heavy_condition = defender.max_health - defender.health == 10 and defender.control_state == CombatControl.State.KNOCKBACK \
				and absf(push - 2.0) <= 0.04 and parry.reflected == 1
		else:
			rear = rear and parry.reflected == 0 and not attacker.statuses.has(OFF_BALANCE)
	_case("parry_frontal_chip_and_heavy", {"准入=反震=事件": int(guarded.events) >= 2 and int(guarded.events) <= 9
		and guarded.events == guarded.admitted and guarded.events == guarded.reflected,
		"同敌门控": float(guarded.interval_s) >= 1.50 - DT - EPS, "前方减伤": guarded.chip and int(guarded.loss) <= int(open.loss) * 0.55,
		"侧背不反": rear, "守将真实重击": heavy_condition}, {"架势": guarded, "对照": open, "重击位移_m": push,
		"口径": "同一场地三名近盾 0 战士轮流围砍，正面 0.95～1.15 m，架势段 3.50 s；守将 1.20 m 第三刀"})


func _approach_default_front() -> void:
	_reset()
	_step(6)
	_key(KEY_V)
	_step(174)


func _default_field_parry(stanced: bool) -> Dictionary:
	_reset()
	# 方阵顶到默认敌方前排前方，保留两队的出生位置、盾值和 AI。
	arena._commit_formation(Formation.Shape.SQUARE, Vector3(0, 0, -2.0), Vector3.FORWARD, true, false)
	_step(150)
	if stanced:
		_key(KEY_2)
	_step(14)
	var participants: int = parry.participants.size() if stanced else 0
	var start := _allied_health()
	var first_seq: int = arena.melee_event_seq
	var rebounds := 0
	var attackers := {}
	var wall_contacts := 0
	var wall_loss := 0
	var minimum := INF
	var maximum := 0.0
	var interval := INF
	var chip := true
	var guarding_ticks := 0
	for tick in 210:
		_step(1)
		if parry.phase == &"guarding":
			guarding_ticks += 1
		for event: Dictionary in arena.melee_events:
			if int(event.seq) <= first_seq or event.defender not in arena.allies:
				continue
			var attacker: Unit = event.attacker
			var wall_guard: bool = attacker.kind == Data.FIELD_INFANTRY
			if wall_guard and event.origin == &"basic":
				wall_contacts += 1
				wall_loss += int(event.hp_loss)
			if event.kind != &"parry":
				continue
			rebounds += 1
			if not wall_guard:
				continue
			var defender: Unit = event.defender
			var distance := attacker.position.slide(Vector3.UP).distance_to(defender.position.slide(Vector3.UP))
			minimum = minf(minimum, distance)
			maximum = maxf(maximum, distance)
			var at: float = event.time
			interval = minf(interval, at - float(attackers.get(attacker, -INF)))
			attackers[attacker] = at
			chip = chip and int(event.hp_loss) == 1 and event.guard_before == event.guard_after
		first_seq = int(arena.melee_event_seq)
	return {"全团承伤": start - _allied_health(), "战士人数": attackers.size(), "反震事件": rebounds,
		"准入": int(parry.admitted) if stanced else 0, "反震": int(parry.reflected) if stanced else 0,
		"架势参战人数": participants, "架势采样刻": guarding_ticks,
		"战士来刀事件": wall_contacts, "战士造成伤害": wall_loss, "减伤未扣盾": chip,
		"最短同敌间隔_s": interval if is_finite(interval) else null,
		"最近卸力_m": minimum if not attackers.is_empty() else null,
		"最远卸力_m": maximum if not attackers.is_empty() else null}


func _allied_health() -> int:
	var total := 0
	for unit: Unit in arena.allies:
		total += unit.health
	return total


func _parry_default_field() -> void:
	var guarded := _default_field_parry(true)
	var open := _default_field_parry(false)
	var reduction := float(guarded.全团承伤) / maxf(1.0, float(open.全团承伤))
	_case("parry_default_field", {
		"全团覆盖完整守势段": int(guarded.架势参战人数) == 26 and int(guarded.架势采样刻) == 210
			and int(open.架势采样刻) == 0,
		"多名正面战士自然来刀": int(guarded.战士人数) >= 3 and guarded.减伤未扣盾,
		"准入、反震与事件一一对应": guarded.准入 == guarded.反震 and guarded.反震 == guarded.反震事件
			and int(guarded.反震事件) <= 78 and int(open.反震事件) == 0,
		"同敌门控": guarded.最短同敌间隔_s != null and float(guarded.最短同敌间隔_s) >= 1.50 - DT - EPS,
		"全团承伤不超过对照的55%": int(open.全团承伤) > 0 and reduction <= 0.55,
	}, {"开2": guarded, "对照": open, "承伤比": reduction,
		"口径": "默认出生位置，26 人对 25 名近盾 0 的战士和 1 名近盾 120 的守将。两组同时向 (0, 0, −2) m 下正向方阵 X 指令，开场 2.50 s 一组按 2。从守势生效首刻起测 3.50 s 全团掉血。距离为反震结算时来袭战士至卸力者的水平距离。"})


func _combo_run(combined: bool) -> Dictionary:
	_reset()
	_clear_enemies()
	var center := regiment.free_center() + Vector3.FORWARD * 3.6
	var enemies: Array[Unit] = []
	for i in 6:
		var enemy: Unit = arena.enemies[i]
		_enemy_at(enemy, center + Vector3((i - 2.5) * 0.96, 0.0, -0.55))
		enemy.health = 60
		enemies.append(enemy)
	var status_time := 0.0
	var slow := 0.0
	var sources := {}
	if combined:
		# Six enemies strike within reach of the front rank, then hold the same
		# target positions used by the single-skill control group.
		parry.start()
		_step(16)
		for i in enemies.size():
			var enemy := enemies[i]
			var defender: Unit = arena.allies[i]
			var home := defender.position
			var yaw_before := defender.rotation.y
			defender.position = enemy.position + Vector3.BACK * 1.10
			defender.rotation.y = PI
			_parry_contact(enemy, defender)
			defender.position = home
			defender.rotation.y = yaw_before
		parry.melee_flush_reactions()
		for enemy: Unit in enemies:
			sources[enemy] = int(enemy.statuses.param(OFF_BALANCE, &"seq", 0))
		status_time = enemies[0].statuses.until(OFF_BALANCE) - enemies[0].clock
		slow = enemies[0].statuses.param(&"slowed", &"speed_factor", 1.0)
		enemies[0].statuses.apply_min_speed_factor(&"fixture_independent", 5.0, 0.70)
	roll.start(_zone(center))
	_step(132)
	var hp_loss := 0
	var chase_count := 0
	var continuity := true
	for event: Dictionary in arena.melee_events:
		if event.defender in enemies and event.origin in [&"reflect", &"slash", &"chase"] and event.kind == &"hit":
			hp_loss += int(event.hp_loss)
		if event.origin != &"chase":
			continue
		chase_count += 1
		var enemy: Unit = event.defender
		continuity = continuity and int(event.status_seq) > 0 and int(event.status_seq) == int(sources.get(enemy, 0)) \
			and not enemy.statuses.has(OFF_BALANCE)
	var other_slow: float = enemies[0].statuses.param(&"slowed", &"speed_factor", 1.0)
	return {"loss": hp_loss, "chase": chase_count, "seq_match": continuity, "status_s": status_time,
		"slow": slow, "independent_slow": other_slow}


func _combo() -> void:
	var single := _combo_run(false)
	var combined := _combo_run(true)
	var extra := int(combined.loss) - int(single.loss)
	_reset()
	_key(KEY_V)
	_step(600)
	var no_status: bool = arena.enemies.all(func(enemy: Unit) -> bool: return not enemy.statuses.has(OFF_BALANCE))
	var counts: Dictionary = arena.melee_event_counts
	var no_events := int(counts.get(&"parry", 0)) == 0 and int(counts.get(&"hit", 0)) > 0
	var valid: bool = int(single.chase) == 0 and int(combined.chase) >= 4 and extra >= 48 and combined.seq_match
	_case("off_balance_source_and_combo", {"只有防反授予、普攻不动状态": no_status and no_events,
		"时长和限速": absf(float(combined.status_s) - 4.50) <= DT + EPS and absf(float(combined.slow) - 0.85) < EPS
			and absf(float(combined.independent_slow) - 0.70) < EPS, "追斩消耗及伤害差": valid},
		{"只放1": single, "先2后1": combined, "额外伤害": extra, "口径": "6 名近盾 0 的 60 HP 战士，反震距 1.10 m，落点框距 3.60 m，2.20 s；另原场 V 10 s"})
	_case("combo_parry_roll_kill", {"同敌授予序号匹配和伤害差": valid}, {"追斩人数": combined.chase,
		"额外伤害": extra, "序号对应": combined.seq_match, "口径": "与 off_balance_source_and_combo 同组靶"})


func _combo_default_field() -> void:
	_approach_default_front()
	_key(KEY_2)
	while parry.reflected < 8 and float(arena.raw_clock) < 5.40:
		_step(1)
	var during_guard: bool = parry.phase == &"guarding"
	var before: int = roll.cast_id
	_key(KEY_1)
	arena._look(Vector2(0.0, deg_to_rad(24.0)))
	for tick in 24:
		_step(1)
		arena._process(DT)
	var rotated_from: float = arena.ground_target._rotation
	var before_highlights: int = arena.ground_target.highlighted.size()
	_hold_aim_key(KEY_D, 12, DT)
	var turned := angle_difference(rotated_from, float(arena.ground_target._rotation))
	_release_aim_keys()
	var selected: Array[Unit] = arena.ground_target.highlighted.duplicate()
	var point: Vector3 = arena.ground_target.point
	var distance := regiment.free_center().distance_to(point)
	var sources := {}
	for event: Dictionary in arena.melee_events:
		if event.kind == &"parry" and int(event.cast_id) == parry.cast_id:
			sources[int(event.seq)] = event.attacker
	var confirm_seq: int = arena.melee_event_seq
	var confirm_s: float = arena.clock
	var held: bool = parry.phase == &"guarding"
	_mouse(MOUSE_BUTTON_LEFT)
	_mouse(MOUSE_BUTTON_LEFT, false)
	var committed: bool = roll.cast_id == before + 1 and not arena.ground_target.active and parry.phase == &""
	_step(132)
	var chased := {}
	var all_match := true
	for event: Dictionary in arena.melee_events:
		if int(event.seq) <= confirm_seq or event.origin != &"chase" or int(event.cast_id) != roll.cast_id:
			continue
		var target: Unit = event.defender
		var matching: bool = selected.has(target) and sources.get(int(event.status_seq)) == target and not chased.has(target)
		all_match = all_match and matching
		if matching:
			chased[target] = {"敌位": arena.enemies.find(target), "授予序号": int(event.status_seq),
				"追斩序号": int(event.seq), "实际伤害": int(event.hp_loss)}
	_case("combo_default_field", {
		"在架势中瞄准并按住D旋框，确认交接": during_guard and held and committed
			and absf(turned - deg_to_rad(24.0)) <= 0.002,
		"至少四名实战失势敌人各被追斩一次且序号对应": all_match and chased.size() >= 4,
	}, {"自然反震": sources.size(), "旋前框内人数": before_highlights, "旋后框内人数": selected.size(),
		"旋转_deg": rad_to_deg(turned), "框距_m": distance, "框位置": str(point), "确认_s": confirm_s,
		"追斩人数": chased.size(), "追斩": chased.values(), "序号全部匹配": all_match,
		"口径": "默认出生位置，26 人对 25 名近盾 0 的战士和 1 名近盾 120 的守将。按 V 接敌、按 2 卸力，自然反震后架势中按 1，按住 D 0.20 s，左键确认后跟踪 2.20 s。"})


func _shot(target: Unit, key: StringName, amount: int, system: Projectiles, source_team := -1) -> Dictionary:
	var origin := target.position + Vector3.BACK * 0.5 + Vector3.UP * 0.64
	var projectile: Dictionary = Data.PROJECTILES[key]
	var landing := target.position if not projectile.has("speed") else Vector3.INF
	if not system.fire(origin, Vector3.FORWARD, key, source_team, amount, 12.0, null, landing):
		return {}
	var arrow: Projectiles.Arrow
	for candidate: Projectiles.Arrow in system.arrows:
		if candidate.alive:
			arrow = candidate
	if arrow == null:
		return {}
	arrow.velocity = Vector3.FORWARD * arrow.speed
	system._resolve(arrow, target, arena.clock, arrow.velocity)
	var result: Dictionary = system.hit_events.back()
	system.clear()
	return result


func _passives() -> void:
	_sparse_field(1)
	var target: Unit = arena.allies[0]
	var attacker: Unit = arena.enemies[0]
	_enemy_at(attacker, target.position + Vector3.BACK)
	target.rotation.y = PI
	var system := Projectiles.new()
	arena.add_child(system)
	target.shot_guard = 0.0
	var arrow := int(_shot(target, &"normal", 20, system).get("direct_hp_loss", -1))
	var slash: int = arena.melee_contact(attacker, target, 20, Vector3.FORWARD,
		CombatControl.State.NONE, {"origin": &"basic", "damage_tag": &"slash"})
	var fire := target.apply_tagged_damage({&"fire": 20.0}, -1, Vector3.FORWARD, CombatControl.State.NONE)
	_clean(target, 105)
	target.shot_guard = 0.0
	var mixed := int(_shot(target, &"incendiary_arc", 9, system).get("direct_hp_loss", -1))
	_clean(target, 105)
	target.shot_guard = 0.0
	target.dodge_arrow_total = 0.25
	var roll_arrow := int(_shot(target, &"normal", 20, system).get("direct_hp_loss", -1))
	var roll_mixed := int(_shot(target, &"incendiary_arc", 9, system).get("direct_hp_loss", -1))
	target.dodge_arrow_total = -1.0
	_clean(target, 105)
	roll.start(_zone(target.position + Vector3.FORWARD * 4.0))
	_step(24)
	var fired: int = target.apply_tagged_damage({&"fire": 1.0}, -1, Vector3.FORWARD, CombatControl.State.NONE)
	var stopped: bool = fired > 0 and target.melee_skill == null and target.dodge_arrow_total < 0.0

	_sparse_field(1)
	target = arena.allies[0]
	roll.start(_zone(target.position + Vector3.FORWARD * 4.0))
	_step(24)
	var fire_area := {"shape": &"rect", "center": target.position, "heading": Vector3.FORWARD, "size": Vector2(1.0, 1.0)}
	var ground := {"duration": 2.0, "rehit": 1.0, "damage": {&"fire": 10.0},
		"dot": {"status": &"burning", "duration": 2.0, "tick_interval": 1.0, "damage": {&"fire": 3.0}}}
	system.hazards.spawn_zone(fire_area, 1, 1, arena.clock, ground)
	_step(1)
	var ignored_friendly: bool = target.melee_skill == roll
	system.hazards.spawn_zone(fire_area, -1, 2, arena.clock, ground)
	var health := target.health
	_step(1)
	var hazard_loss := health - target.health
	var single_hazard: bool = system.hazards.hit_total == 1 and target.statuses.periodic_damage.size() == 1
	var ground_stop := target.melee_skill == null and target.dodge_arrow_total < 0.0
	system.clear()

	_sparse_field(1)
	target = arena.allies[0]
	target.rotation.y = 0.0
	parry.start()
	_step(17)
	var blocked_fire: Dictionary = _shot(target, &"incendiary_arc", 9, system)
	var kept: bool = bool(blocked_fire.get("blocked", false)) and target.melee_skill == parry
	target.apply_tagged_damage({&"fire": 1.0}, -1, Vector3.FORWARD, CombatControl.State.NONE)
	var parry_failed: bool = target.melee_skill == null
	system.queue_free()
	_case("passives_split_fire_cancel", {"标签倍率与混合弹": [arrow, slash, fire, roll_arrow, mixed, roll_mixed] == [11, 17, 32, 5, 9, 8],
		"火单帧打断": stopped and ground_stop and parry_failed, "友火和被格挡的火绕过": ignored_friendly and kept,
		"危险区单份直伤、单份灼烧": hazard_loss == 16 and single_hazard}, {"弩_斩_火_翻滚弩_混合_翻滚混合":
		[arrow, slash, fire, roll_arrow, mixed, roll_mixed], "火带直伤": hazard_loss, "口径":
		"单兵无箭盾抗性夹具，弹与目标距离 0.50 m、20 分量或 9 混合；真实敌区和友区各推进一物理刻"})


func _commands() -> void:
	_reset()
	_clear_enemies()
	var center := regiment.free_center() + Vector3.FORWARD * 5.0
	roll.start(_zone(center))
	_step(27)
	var cast: int = roll.cast_id
	var before_order: int = formation.order_number
	var first: Unit = arena.allies[0]
	var first_state: Dictionary = roll.members[first]
	var spent: float = first_state.spent
	var facing := first.rotation.y
	arena.yaw = deg_to_rad(24.0)
	_key(KEY_X)
	_key(KEY_X, false)
	_step(1)
	var retarget: bool = roll.cast_id == cast and roll.last_order > before_order and roll.last_order == formation.order_number \
		and float(first_state.spent) + EPS >= spent and absf(angle_difference(facing, first.rotation.y)) > EPS
	_key(KEY_V)
	_step(1)
	var v: bool = roll.cast_id == cast and roll.free_intent and formation.state == Formation.State.FREE and not roll.members.is_empty()
	_key(KEY_C)
	_step(1)
	var c: bool = roll.members.is_empty() and roll.phase == &"" and formation.state == Formation.State.FOLLOW
	var delayed: Dictionary = {}
	for key: Key in [KEY_X, KEY_V, KEY_C, KEY_F1, KEY_F2, KEY_F3, KEY_2]:
		_reset()
		_clear_enemies()
		_key(KEY_2)
		_step(17)
		var before: float = parry.remaining
		_key(key)
		if key == KEY_X:
			_key(key, false)
		_step(1)
		var began: bool = parry.phase == &"recover"
		var alive := 0
		while parry.phase != &"" and alive < 20:
			_step(1)
			alive += 1
		delayed[str(key)] = began and absi(alive + 1 - 12) <= 1 \
			and absf(before - float(parry.remaining) - float(alive + 1) * DT) < EPS
	_reset()
	_clear_enemies()
	_key(KEY_2)
	_step(16)
	_key(KEY_F1)
	_step(3)
	_key(KEY_F3)
	_step(12)
	var last_wins: bool = formation.shape == Formation.Shape.SQUARE and parry.phase == &""
	_reset()
	_clear_enemies()
	_key(KEY_2)
	_step(17)
	roll.start(_zone(regiment.free_center() + Vector3.FORWARD * 4.5))
	var handoff: bool = parry.phase == &"" and parry.participants.is_empty() and roll.phase == &"rolling_assault"
	_reset()
	_clear_enemies()
	_key(KEY_F1)
	_step(1)
	formation.order(Formation.Shape.SKIRMISH, regiment.free_center() + Vector3.FORWARD * 4.0, Vector3.FORWARD, arena.raw_clock)
	_step(12)
	center = regiment.free_center() + Vector3.FORWARD * 5.0
	roll.start(_zone(center))
	var stopped := 0
	for i in 18:
		_step(1)
		stopped += int(first.move_speed <= EPS)
	_reset()
	_clear_enemies()
	_key(KEY_F3)
	_step(1)
	_key(KEY_2)
	_step(240)
	var natural: bool = parry.phase == &"" and formation.shape == Formation.Shape.SQUARE and formation.state != Formation.State.FREE
	_case("roll_parry_command_matrix", {"滚动改位、V、C": retarget and v and c,
		"收盾八键与最后命令": delayed.values().all(func(ok: bool) -> bool: return ok) and last_wins,
		"交接与自然结束": handoff and natural, "先 X 后滚不停车": stopped <= 1},
		{"改位": retarget, "自由意图": v, "C": c, "收盾": delayed, "最后一条": last_wins,
		"交接": handoff, "自然结束": natural, "停步_ticks": stopped, "口径": "26 人无敌夹具，X 后 12 刻接 1；收盾 12 刻"})
	

func _idle() -> void:
	_reset()
	_clear_enemies()
	var center := regiment.free_center() + Vector3.FORWARD * 5.0
	roll.start(_zone(center))
	var transitions := 0
	for i in 132:
		_step(1)
		for unit: Unit in roll.landings:
			if int(roll.landings[unit].frame) != int(arena.physics_tick):
				continue
			var entry: Dictionary = roll.members.get(unit, {})
			if entry.get("state") == &"free" or (entry.is_empty() and formation.state == Formation.State.FREE):
				transitions += 1
	var stats := _landing_stats()
	var free := formation.state == Formation.State.FREE
	for i in 3:
		var soldier: Unit = arena.allies[i]
		_enemy_at(arena.enemies[i], soldier.position + Vector3.FORWARD * 1.22)
	_step(300)
	var continued: bool = arena.melee_events.any(func(event: Dictionary) -> bool: return event.origin == &"basic" and int(event.hp_loss) > 0)
	var min_spacing := INF
	var max_drift := 0.0
	for command: int in [Formation.State.MARCH, Formation.State.FREE]:
		_reset()
		_clear_enemies()
		if command == Formation.State.MARCH:
			_key(KEY_F1)
			_step(1)
		_key(KEY_V)
		_step(60)
		var settled := _feet(arena.allies)
		_step(240)
		var final := _feet(arena.allies)
		for i in settled.size():
			max_drift = maxf(max_drift, settled[i].distance_to(final[i]))
		min_spacing = minf(min_spacing, _min_pair(final))
	var denied := _residual_positions()
	_case("roll_finish_free_and_idle_spacing", {"单兵当刻转自由，末人团转自由": transitions == 26
		and roll.params.finish_to_free and int(stats.span_ticks) >= 3 and free, "衔接普攻": continued,
		"清场最小间距和漂移": min_spacing >= 0.59 and max_drift <= 0.08,
		"三名残敌时远端候补停住": int(denied.候补) > 0 and float(denied.最大内收_m) <= 0.08}, {"落地时间跨度_ticks": stats.span_ticks,
		"完成同刻转V": transitions, "继续普攻": continued, "间距_m": min_spacing,
		"4s 漂移_m": max_drift, "残敌": denied, "口径": "26 人无敌滚进 5 m；3 名近盾 0 残敌距头排 1.22 m；MARCH/FREE 各 5 s"})


func _residual_positions() -> Dictionary:
	_reset()
	_clear_enemies()
	var center := Vector3(0.0, 0.0, 4.0)
	for i in 26:
		var unit: Unit = arena.allies[i]
		var direction := Vector3.BACK.rotated(Vector3.UP, i * TAU / 26.0)
		unit.position = center + direction * (2.0 + float(i % 5) * 0.55)
		unit.rotation.y = atan2(-direction.x, -direction.z)
	for i in 3:
		_enemy_at(arena.enemies[i], center + Vector3.RIGHT * (i - 1.0) * 1.35)
	_key(KEY_V)
	_step(60)
	var before := {}
	for unit: Unit in arena.allies:
		var target := unit.ai_target as Unit
		if target and not regiment._can_close_on(unit, target) and unit.can_act():
			before[unit] = unit.position.distance_to(center)
	var inward := 0.0
	_step(120)
	for unit: Unit in before:
		var target := unit.ai_target as Unit
		if target and not regiment._can_close_on(unit, target) and unit.can_act():
			inward = maxf(inward, float(before[unit]) - unit.position.distance_to(center))
	return {"候补": before.size(), "最大内收_m": inward,
		"口径": "三名近盾 0 残敌围绕固定质心，26 人初距质心 2.0～4.2 m，V 1 s 后测持续候补的 2 s 内收"}


func _stagger() -> void:
	var samples: Array[Dictionary] = []
	var passed := true
	if not regiment.melee_swing.is_connected(_record_swing):
		regiment.melee_swing.connect(_record_swing)
	for seed_value: int in [402, 719]:
		_reset()
		regiment.reset_swing_timeline(seed_value)
		swing_ticks.clear()
		swings.clear()
		var rocks: Array = arena.stage.obstacles.duplicate()
		arena.stage.obstacles.clear()
		for i in 26:
			var unit: Unit = arena.allies[i]
			var enemy: Unit = arena.enemies[i]
			var point := Vector3((i % 7 - 3.0) * 3.20, 0, floorf(i / 7.0) * 4.40)
			unit.position = point
			unit.rotation.y = PI
			_enemy_at(enemy, point + Vector3.FORWARD * (1.10 + 0.05 * (i % 6)))
			enemy.health = 4000
			enemy.max_health = 4000
			enemy.guard_max = 0.0
			enemy.guard_value = 0.0
		_key(KEY_V)
		_step(600)
		arena.stage.obstacles.assign(rocks)
		var same := {}
		var first := {}
		var last := {}
		var interval := {}
		var per_target := {}
		var peak_frame := 0
		var peak_100 := 0
		var peak_target := 0
		var earliest := 600
		var latest := 0
		var begin := 0
		for i in swings.size():
			var swing: Dictionary = swings[i]
			var tick: int = swing.frame
			var unit: Unit = swing.unit
			var target: Unit = swing.target
			same[tick] = int(same.get(tick, 0)) + 1
			peak_frame = maxi(peak_frame, int(same[tick]))
			while tick - swing_ticks[begin] >= 6:
				begin += 1
			peak_100 = maxi(peak_100, i + 1 - begin)
			if not first.has(unit):
				first[unit] = tick
				earliest = mini(earliest, tick)
				latest = maxi(latest, tick)
			if last.has(unit):
				interval[tick - int(last[unit])] = true
			last[unit] = tick
			var key := Vector2i(tick, target.get_instance_id() % 2147483647)
			per_target[key] = int(per_target.get(key, 0)) + 1
			peak_target = maxi(peak_target, int(per_target[key]))
		var pace := swings.size() / 10.0
		var error := absf(pace / (26.0 / 0.90) - 1.0)
		passed = passed and first.size() == 26 and peak_frame <= 5 and peak_100 <= 9 \
			and latest - earliest >= 27 and interval.size() >= 3 and error <= 0.08 and peak_target <= 3
		samples.append({"seed": seed_value, "同帧峰值": peak_frame, "同帧占比": peak_frame / 26.0,
			"0.10s 峰值": peak_100, "0.10s 比例": peak_100 / 26.0, "首刀跨度_s": (latest - earliest) * DT,
			"间隔种数": interval.size(), "挥刀每秒": pace, "速率相对误差": error, "同靶同刻": peak_target,
			"挥刀人数": first.size()})
	regiment.melee_swing.disconnect(_record_swing)
	_case("melee_stagger_and_target_spread", {"两种子错峰和目标上限": passed}, {"样本": samples,
		"口径": "26v26，1.10～1.35 m 配对，敌 HP 4000 分别近盾 0、暂停反击，V 10 s"})


func _record_swing(unit: Unit, target: Unit, tick: int, _time: float) -> void:
	swing_ticks.append(tick)
	swings.append({"unit": unit, "target": target, "frame": tick})


func _field_damage(shielded: bool) -> Dictionary:
	_reset()
	var boss: Unit = arena.boss
	if not shielded:
		boss.guard_value = 0.0
		boss.guard_max = 0.0
	_key(KEY_V)
	var first := INF
	var first_block := INF
	var first_break := INF
	var boss_t35 := INF
	var field_t35 := INF
	var blocked := 0
	var damaged := 0
	var impossible := 0
	var cursor_seq := 0
	for tick in 1800:
		_step(1)
		while cursor_seq < int(arena.melee_event_seq):
			var events: Array[Dictionary] = arena.melee_events
			var index := cursor_seq - int(events[0].seq) + 1
			var event := events[index]
			cursor_seq += 1
			var attacker: Unit = event.attacker
			var defender: Unit = event.defender
			if attacker.team <= 0 or defender.team >= 0:
				continue
			if defender == boss:
				first = minf(first, float(event.time))
				if bool(event.blocked):
					first_block = minf(first_block, float(event.time))
				if event.kind == &"break":
					first_break = minf(first_break, float(event.time))
			blocked += int(bool(event.blocked))
			damaged += int(int(event.hp_loss) > 0)
			impossible += int(bool(event.blocked) and int(event.hp_loss) > 0)
		if boss.health <= 81 and not is_finite(boss_t35):
			boss_t35 = arena.clock
		var total := 0
		for enemy: Unit in arena.enemies:
			total += enemy.health
		if total <= 1056 and not is_finite(field_t35):
			field_t35 = arena.clock
	var feedback := 0
	var ending_health := 0
	for enemy: Unit in arena.enemies:
		feedback += enemy.melee_contact_reactions
		ending_health += enemy.health
	return {"全场掉血": 1626 - ending_health, "守将掉血": 126 - boss.health, "blocked": blocked, "damaged": damaged,
		"guard_feedback": feedback, "blocked_hp_loss": impossible, "守将首次接触_s": first, "守将首挡_s": first_block,
		"守将首破_s": first_break, "从V起守将T35_s": boss_t35, "接敌起守将T35_s": boss_t35 - first, "全场T35_s": field_t35}


func _guard_packet() -> Dictionary:
	_sparse_field(3)
	var boss: Unit = arena.boss
	var source: Unit = arena.allies[0]
	source.position = Vector3.ZERO
	_enemy_at(boss, Vector3.FORWARD * 1.10)
	boss.health = 126
	var sequence: Array[float] = []
	var taken: Array[int] = []
	var late := 0.0
	var before := 0.0
	for strike in 9:
		source = arena.allies[strike % 3]
		source.position = Vector3((strike % 3 - 1.0) * 0.12, 0, 0)
		boss.position = Vector3.FORWARD * 1.10
		boss.rotation.y = 0.0
		if strike == 0:
			boss.try_melee_pressure_guard(source, 2.35, 1)
		var hit: int = arena.melee_contact(source, boss, 7, Vector3.FORWARD, CombatControl.State.STAGGER_WEAK,
			{"origin": &"basic", "damage_tag": &"slash", "melee_guard_cost": 15.0, "melee_guard_recovery_delay": 2.10})
		sequence.append(boss.guard_value)
		taken.append(hit)
		if strike == 0:
			var guard_before := boss.guard_value
			boss.advance_control(2.10)
			before = boss.guard_value - guard_before
			boss.advance_control(0.10)
			late = (boss.guard_value - guard_before) / 0.10
			boss.guard_value = guard_before
	var wall: Unit = arena.enemies[0]
	_clean(wall, 60)
	var wall_cut := -1
	for i in 9:
		arena.melee_contact(source, wall, 7, Vector3.FORWARD, CombatControl.State.STAGGER_WEAK,
			{"origin": &"basic", "damage_tag": &"slash", "melee_guard_cost": 15.0})
		if wall.health == 0 and wall_cut < 0:
			wall_cut = i + 1
	return {"盾值": sequence, "每刀处理": taken, "2.10s 内回盾": before, "后续回盾每秒": late, "击杀战士刀数": wall_cut}


func _live_damage() -> void:
	var shield := _field_damage(true)
	var open := _field_damage(false)
	var ratio := float(shield["接敌起守将T35_s"]) / float(open["接敌起守将T35_s"])
	var fixture := _guard_packet()
	_case("melee_live_guard_t35_feedback", {"真实战场掉血和破盾": int(shield.全场掉血) >= 570 and int(shield.守将掉血) > 0
		and is_finite(float(shield.守将首破_s)) and float(shield.守将首破_s) - float(shield.守将首挡_s) <= 8.0,
		"有盾耗时比": is_finite(ratio) and ratio >= 1.30,
		"挡击与反馈一一对应": shield.blocked > 0 and shield.blocked == shield.guard_feedback and shield.blocked_hp_loss == 0,
		"三人固定破盾与回盾": fixture.盾值.slice(0, 8) == [105.0, 90.0, 75.0, 60.0, 45.0, 30.0, 15.0, 0.0]
			and int(fixture.每刀处理[7]) == -1 and int(fixture.每刀处理[8]) == 7
			and absf(float(fixture["2.10s 内回盾"])) <= EPS and absf(float(fixture.后续回盾每秒) - 25.0) <= 0.1
			and int(fixture.击杀战士刀数) == 9},
		{"有盾": shield, "守将无近盾": open, "接敌起T35比": ratio, "固定三人": fixture,
		"口径": "默认出生位置按 V 30 s，主角零攻击，25 名战士与 1 名守将共 1626 HP；对照只去守将近盾。固定夹具 1.10 m"})


func _clearance() -> void:
	_reset()
	_clear_enemies()
	var previous := {}
	var minimum := {"ground": INF, "body": INF, "ground_phase": "", "body_phase": "", "samples": 0, "illegal": 0}
	_sample_poses(arena.allies, previous, minimum)
	_key(KEY_F1)
	for i in 16:
		_step(1)
		_sample_poses(arena.allies, previous, minimum)
	roll.start(_zone(regiment.free_center() + Vector3.FORWARD * 5.0))
	for i in 132:
		_step(1)
		_sample_poses(arena.allies, previous, minimum)
	parry.start()
	for i in 241:
		_step(1)
		if i == 25:
			arena.allies[0].apply_tagged_damage({&"fire": 1.0}, -1, Vector3.BACK, CombatControl.State.NONE)
		_sample_poses(arena.allies, previous, minimum)
	var target: Unit = arena.allies[0]
	var one: Array[Unit] = [target]
	for index in range(1, CombatControl.State.size()):
		var state := index as CombatControl.State
		target._begin_control(state, Vector3.BACK, 0.80, 1.50)
		for i in ceili(target.control_duration / DT) + 2:
			target.advance(DT, 0.0)
			_sample_poses(one, previous, minimum)
	target.clear_control(false)
	target.request_attack()
	for i in 24:
		target.advance(DT, 0.0)
		_sample_poses(one, previous, minimum)
	target.apply_tagged_damage({&"fire": 1000.0}, -1, Vector3.BACK, CombatControl.State.NONE)
	for i in 90:
		target.advance(DT, 0.0)
		_sample_poses(one, previous, minimum)
	minimum["口径"] = "26 人从列阵、行军、翻滚四批、落刀、卸力到火断势，另单兵逐档受控和死亡；每相邻物理刻追加两次插值"
	_case("blade_and_shield_pose_clearance", {"离地和胸腹": float(minimum.ground) >= 0.02 - EPS
		and float(minimum.body) >= 0.015 - EPS and int(minimum.illegal) == 0}, minimum)


func _sample_poses(units: Array[Unit], previous: Dictionary, minimum: Dictionary) -> void:
	for unit in units:
		var body: MeshInstance3D = unit.parts.body
		var blade: MeshInstance3D = unit.pose_weapon
		var shield: MeshInstance3D = unit.shield
		var body_bounds := body.get_aabb()
		var body_local := unit._shot_local_transform(body)
		var inverse := body_local.affine_inverse()
		var sword := unit._shot_local_transform(blade)
		var board := unit._shot_local_transform(shield)
		var now := {"blade": sword, "shield": board, "body": body_local}
		var before: Dictionary = previous.get(unit, now)
		for stage: float in [1.0 / 3.0, 2.0 / 3.0, 1.0]:
			var old_blade: Transform3D = before.blade
			var old_shield: Transform3D = before.shield
			var old_body: Transform3D = before.body
			var sampled_body := inverse if stage == 1.0 else old_body.interpolate_with(body_local, stage).affine_inverse()
			_sample_equipment(blade.get_aabb(), old_blade.interpolate_with(sword, stage), sampled_body, body_bounds, unit, minimum)
			_sample_equipment(shield.get_aabb(), old_shield.interpolate_with(board, stage), sampled_body, body_bounds, unit, minimum)
		previous[unit] = now


func _sample_equipment(bounds: AABB, transform: Transform3D, body_inverse: Transform3D, chest: AABB,
		unit: Unit, minimum: Dictionary) -> void:
	var ground := INF
	var body := INF
	for i in 20:
		var point := bounds.get_endpoint(i % 8)
		if i >= 8:
			var corner := floori((i - 8) / 3.0)
			var axis := (i - 8) % 3
			point = bounds.get_endpoint(corner)
			point[axis] = bounds.get_center()[axis]
		var world := transform * point
		ground = minf(ground, world.y)
		var local := body_inverse * world
		var closest := local.clamp(chest.position, chest.end)
		body = minf(body, local.distance_to(closest))
	if ground < float(minimum.ground):
		minimum.ground = ground
		minimum.ground_phase = "%s/%s/%s" % [unit.pose_phase, unit.action, unit.control_state]
	if body < float(minimum.body):
		minimum.body = body
		minimum.body_phase = "%s/%s/%s" % [unit.pose_phase, unit.action, unit.control_state]
	minimum.samples += 1
	if ground < 0.02 - EPS or body < 0.015 - EPS:
		minimum.illegal += 1


func _performance() -> void:
	var cumulative: Dictionary = {}
	var all_ok := true
	for peak: bool in [false, true]:
		var mine: Array[Dictionary] = []
		var baseline: Array[Dictionary] = []
		for use_new: bool in [true, false, false, true]:
			var metric := await _benchmark_sample(use_new, peak)
			print("MEASURED performance_sample ", JSON.stringify(metric))
			if use_new:
				mine.append(metric)
			else:
				baseline.append(metric)
		var new_ms := (float(mine[0].frame_ms) + float(mine[1].frame_ms)) * 0.5
		var baseline_ms := (float(baseline[0].frame_ms) + float(baseline[1].frame_ms)) * 0.5
		var passed := new_ms <= baseline_ms * 1.20 + 0.25
		for metric: Dictionary in mine + baseline:
			passed = passed and int(metric.focused_frames) > 0 and int(metric.visible_frames) == int(metric.frames)
			if metric.新兵团:
				passed = passed and int(metric.overflow) == 0 and int(metric.peak_marks) <= 26
				if peak:
					passed = passed and int(metric.翻滚) > 0 and int(metric.反震) > 0 and int(metric.盾接触) > 0
		all_ok = all_ok and passed
		cumulative["卸反穿杀" if peak else "V"] = {"藤甲兵_ms": new_ms, "盾矛卫_ms": baseline_ms,
			"上限_ms": baseline_ms * 1.20 + 0.25, "藤甲兵": mine, "盾矛卫": baseline}
	cumulative["口径"] = "同 26 敌、各 4000 HP，藤甲 26 人对照盾矛 24 人；各段预热 180 物理刻、420 帧，每渲染帧推进 1 物理刻"
	_case("performance_full_roster", {"两组独立满足预算、窗口可见、峰值与容量": all_ok}, cumulative)


func _benchmark_sample(use_new: bool, peak: bool) -> Dictionary:
	arena.regiment_fx.queue_free()
	arena.combat_fx.queue_free()
	arena.trails.clear_trails()
	formation.set_unformed(Formation.State.FOLLOW)
	for unit: Unit in arena.allies:
		arena.units.erase(unit)
		unit.queue_free()
	arena.allies.clear()
	await arena.get_tree().process_frame
	var definition: Dictionary = Data.REGIMENTS["rattan_infantry" if use_new else Data.DEFAULT_REGIMENT]
	arena.regiment_definition = definition
	formation.configure(definition.get("formation_params", {}))
	formation.set_playable_shapes(Formation.resolve_shapes(definition.shapes))
	var random := RandomNumberGenerator.new()
	random.seed = 104
	arena._spawn_allies(random)
	arena._setup_regiment()
	_clean(arena.hero, 4000)
	arena.hero.position = Vector3(0, 0, 6.0)
	arena.prior_position = arena.hero.position
	arena.hero.rotation.y = PI
	arena.clock = 0.0
	arena.raw_clock = 0.0
	arena.hitstop = 0.0
	arena.melee_events.clear()
	arena.melee_event_seq = 0
	arena.melee_event_counts.clear()
	arena.yaw = 0.0
	arena.pitch_offset = 0.0
	arena.zoom_offset = 0.0
	arena.aim_view = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for i in arena.allies.size():
		var unit: Unit = arena.allies[i]
		_clean(unit, 4000)
		unit.position = Vector3((i % 7 - 3.0) * 1.25, 0, 1.4 + floorf(i / 7.0) * 1.23)
		unit.rotation.y = PI
	for i in arena.enemies.size():
		var enemy: Unit = arena.enemies[i]
		_enemy_at(enemy, Vector3((i % 7 - 3.0) * 1.25, 0, -2.6 - floorf(i / 7.0) * 1.30))
		enemy.health = 4000
		enemy.ai_ready_at = float(arena.clock)
		enemy.ai_delay = 0.3 + 0.04 * (i % 3)
		enemy.guard_value = enemy.guard_max
		enemy.control_push = Vector3.ZERO
	formation.update_roster()
	_key(KEY_V)
	for warm in 180:
		_step(1)
		await RenderingServer.frame_post_draw
	var focused := 0
	var visible := 0
	var waves := 0
	var rounds := 0
	var guards := 0
	var start := Time.get_ticks_usec()
	for i in 420:
		if peak and i == 4:
			_key(KEY_2 if use_new else KEY_1)
		if peak and i == 90:
			if use_new:
				var active_roll: RefCounted = arena.regiment.skills[0]
				var center: Vector3 = arena.regiment.free_center()
				active_roll.start({"shape": &"rect", "center": center + Vector3.FORWARD * 3.0,
					"size": active_roll.params.target.size, "heading": Vector3.FORWARD})
			else:
				_key(KEY_2)
		_step(1)
		await RenderingServer.frame_post_draw
		focused += int(DisplayServer.window_is_focused())
		var window := arena.get_window()
		visible += int(window.visible and window.mode != Window.MODE_MINIMIZED)
		if use_new:
			var counts: Dictionary = arena.melee_event_counts
			waves = int(counts.get(&"roll_commit", 0))
			rounds = int(counts.get(&"parry", 0))
			guards = int(counts.get(&"block", 0)) + int(counts.get(&"break", 0))
	var elapsed := (Time.get_ticks_usec() - start) / 1000.0
	return {"新兵团": use_new, "frames": 420, "frame_ms": elapsed / 420.0, "focused_frames": focused,
		"visible_frames": visible, "overflow": arena.combat_fx.melee_event_overflow,
		"peak_marks": arena.combat_fx.melee_active_peak, "翻滚": waves, "反震": rounds, "盾接触": guards}
