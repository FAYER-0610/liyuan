extends "res://scripts/regiment_behavior.gd"

const RegimentProfile = preload("res://scripts/regiment_profile.gd")

var reset_hooks: Array[Skill] = []
var clearance_hooks: Array[Skill] = []
var pose_hook: Skill
var intercept_hook: Skill
var geometry_hook: Skill
var free_attack_enemies: Array[Unit] = []
var normal_reach_squared: float
var formation_reach_squared: float
var thrust_cos: float
var formation_cos: float
var formation_half_angle: float
var stagger: Dictionary
var timelines: Dictionary = {}
var reservations: Dictionary = {}
var reserved_targets: Dictionary = {}
var stagger_seed := 0
var pressures_guard := false
var recent_swings := PackedInt32Array()

signal melee_swing(unit: Unit, target: Unit, frame: int, time: float)


func setup(arena: Node3D, unit_definition: Dictionary) -> void:
	super.setup(arena, unit_definition)
	for item: Skill in skills:
		for hook: Skill.MeleeHook in item.melee_hooks():
			match hook:
				Skill.MeleeHook.RESET: reset_hooks.append(item)
				Skill.MeleeHook.POSE: pose_hook = item
				Skill.MeleeHook.INTERCEPT: intercept_hook = item
				Skill.MeleeHook.CLEARANCE: clearance_hooks.append(item)
				Skill.MeleeHook.GEOMETRY: geometry_hook = item
	normal_reach_squared = attack.normal_reach * attack.normal_reach
	formation_reach_squared = attack.formation_reach * attack.formation_reach
	thrust_cos = cos(attack.thrust_half_angle)
	formation_half_angle = attack.formation_half_angle
	formation_cos = cos(formation_half_angle)
	stagger = attack.get("melee_stagger", {})
	pressures_guard = bool(attack.get("guard_pressure", false))
	if not stagger.is_empty():
		reset_swing_timeline(int(stagger.seed))


func command_state() -> Formation.State:
	return active_skill.melee_command_state(formation.state) if active_skill else formation.state


func after_standing(action: Callable) -> void:
	if not active_skill or not active_skill.melee_defer_order(action):
		super.after_standing(action)


func set_unformed(command: Formation.State) -> void:
	super.set_unformed(command)
	for item: Skill in reset_hooks:
		item.melee_on_unformed(command)


func locks_slots() -> bool:
	return active_skill != null and active_skill.melee_locks_slots()


func intercepts_movement() -> bool:
	return intercept_hook != null and intercept_hook.melee_intercepts()


func melee_release(unit: Unit) -> void:
	if active_skill:
		active_skill.melee_release(unit)


func melee_flush_reactions() -> void:
	if active_skill:
		active_skill.melee_flush_reactions()


func intercept(unit: Unit, movement: Vector3, delta: float) -> Vector3:
	return intercept_hook.melee_intercept(unit, movement, delta) if intercept_hook else movement


func advance_clearance(a: Unit, b: Unit) -> bool:
	for item: Skill in clearance_hooks:
		if item.melee_pair_clearance(a, b):
			return true
	return false


func prepare_units() -> void:
	if not stagger.is_empty():
		reservations.clear()
		reserved_targets.clear()
		for unit: Unit in host.allies:
			var previous := unit.ai_target as Unit
			if unit.health > 0 and previous != null and previous.health > 0:
				_reserve(unit, previous)
	if formation.state == Formation.State.FREE or (active_skill and active_skill.melee_partial_free()):
		var center := free_center().slide(Vector3.UP)
		var radius: float = attack.free_radius
		free_attack_enemies.clear()
		for enemy: Unit in host.ready_enemy_list:
			if enemy.position.slide(Vector3.UP).distance_squared_to(center) <= radius * radius:
				free_attack_enemies.append(enemy)


func strike(unit: Unit) -> void:
	var target := unit.ai_target as Unit
	if is_instance_valid(target) and (not pressures_guard or _can_press_guard(unit, target)):
		host._strike(unit, [target], self)


func cancel_attacks() -> void:
	for soldier: Unit in host.allies:
		if soldier.action == Unit.Action.ATTACK:
			soldier.action = Unit.Action.IDLE
			soldier.elapsed = 0.0
		soldier.ai_target = null
		soldier.spear_brace_target = Vector3.ZERO


func ordered(soldier: Unit) -> bool:
	return active_skill != null and active_skill.melee_orders_slot(soldier) and formation.assigned.has(soldier)


func update_stance(unit: Unit, delta: float) -> void:
	if pose_hook:
		if pose_hook.melee_pose(unit, delta):
			return
	else:
		unit.spear_brace_weight = 0.0
		unit.spear_braced = false
	if active_skill and active_skill != pose_hook and active_skill.melee_pose(unit, delta):
		return
	if formation.assigned.has(unit) and formation.shape == Formation.Shape.RING:
		var slot: Vector3 = formation.assigned.get(unit, formation.center)
		unit.pose_phase = &"RING_OUTER" if slot.distance_squared_to(formation.center) > 3.6 else &"RING_INNER"
	else:
		unit.pose_phase = &"FOLLOW"


func in_thrust_range(soldier: Unit, enemy: Unit) -> bool:
	var offset := _horizontal(enemy.position - soldier.position)
	var squared := offset.length_squared()
	if soldier.spear_braced:
		var geometry := geometry_hook.melee_hit_geometry(soldier)
		var facing: Vector3 = formation.assigned_directions.get(soldier, soldier.basis.z)
		return _in_sector(offset, squared, facing, geometry[0]) and (
			squared <= geometry[1]
			or _horizontal(enemy.position - soldier.weapon_tip()).length_squared() <= geometry[2])
	return squared <= normal_reach_squared and _in_sector(offset, squared, soldier.basis.z, thrust_cos)


func target_for(soldier: Unit, enemies: Array[Unit], locations: PackedVector3Array) -> Unit:
	var nearest: Unit
	var best := INF
	var origin := soldier.position
	var forward: Vector3 = formation.assigned_directions[soldier]
	var braced := soldier.spear_braced
	var geometry := geometry_hook.melee_hit_geometry(soldier) if braced else PackedFloat64Array()
	var cosine := geometry[0] if braced else formation_cos
	var max_squared := geometry[1] if braced else formation_reach_squared
	var tip := Vector3.INF
	for i in locations.size():
		var offset := _horizontal(locations[i] - origin)
		var squared := offset.length_squared()
		var score := _target_score(soldier, enemies[i], squared) if not stagger.is_empty() else squared
		if score >= best or (not braced and squared > max_squared) or not _in_sector(offset, squared, forward, cosine):
			continue
		if braced and squared > max_squared:
			if tip == Vector3.INF:
				tip = soldier.weapon_tip()
			if _horizontal(locations[i] - tip).length_squared() > geometry[2]:
				continue
		best = score
		nearest = enemies[i]
	return nearest


func track_slot(soldier: Unit, enemies: Array[Unit], locations: PackedVector3Array, now: float, delta: float) -> Unit:
	var forward: Vector3 = formation.assigned_directions[soldier]
	var yaw := atan2(forward.x, forward.z)
	var current := angle_difference(yaw, soldier.rotation.y)
	var target := soldier.ai_target as Unit
	var tracked := target != null and target.health > 0
	var squared := INF
	if tracked:
		var offset := _horizontal(target.position - soldier.position)
		squared = offset.length_squared()
		tracked = squared <= formation_reach_squared and _in_sector(offset, squared, forward, formation_cos)
	if not tracked:
		target = null
	if soldier.can_act():
		if now >= soldier.spear_scan_at and (target == null or squared > normal_reach_squared):
			target = target_for(soldier, enemies, locations)
			soldier.spear_scan_at = now + float(attack.scan_interval)
		soldier.ai_target = target
	if absf(current) > formation_half_angle + 0.00001:
		soldier.rotation.y = rotate_toward(soldier.rotation.y, yaw, float(attack.turn_rate) * delta)
		return null
	if target != null:
		soldier.spear_return_at = now + float(attack.return_delay)
		var offset := target.position - soldier.position
		var aim := clampf(angle_difference(yaw, atan2(offset.x, offset.z)), -formation_half_angle, formation_half_angle)
		soldier.rotation.y = yaw + move_toward(current, aim, float(attack.turn_rate) * delta)
	elif now >= soldier.spear_return_at and absf(current) > 0.000001:
		soldier.rotation.y = yaw + move_toward(current, 0.0, float(attack.turn_rate) * delta)
	return target


func step_unit(unit: Unit, delta: float) -> void:
	if unit.health <= 0:
		unit.advance(delta, 0.0)
		return
	var velocity := Vector3.ZERO
	var in_regiment := ordered(unit)
	var individually_free := active_skill != null and active_skill.melee_uses_free(unit)
	var in_formation := formation.assigned.has(unit) and not individually_free
	unit.spear_at_slot = false
	update_stance(unit, delta)
	if host.clock >= unit.ai_ready_at:
		var skill_velocity := Vector3.INF
		if active_skill and (unit.can_move() or unit.melee_skill != null):
			skill_velocity = active_skill.melee_movement(unit, delta)
		if skill_velocity != Vector3.INF and (not in_formation or not unit.can_move()):
			velocity = skill_velocity
		elif not unit.can_move():
			pass
		elif in_formation:
			var slot_start := Time.get_ticks_usec() if host.regiment_benchmark else 0
			if skill_velocity != Vector3.INF:
				velocity = skill_velocity
			elif not in_regiment:
				var slot: Vector3 = formation.assigned[unit]
				unit.spear_at_slot = unit.position.distance_squared_to(slot) <= Formation.SLOT_EPSILON * Formation.SLOT_EPSILON
				if not unit.spear_at_slot:
					velocity = formation.slot_velocity(unit, definition.speed, delta)
			if slot_start:
				host.regiment_benchmark.profile.add(RegimentProfile.Part.SLOT_VELOCITY, slot_start)
			if unit.spear_at_slot:
				var target_start := Time.get_ticks_usec() if host.regiment_benchmark else 0
				var target := track_slot(unit, host.ready_enemy_list, host.enemy_locations, host.clock, delta)
				if unit.can_act():
					_attack_unit(unit, target, delta)
				if target_start:
					host.regiment_benchmark.profile.add(RegimentProfile.Part.TARGETING, target_start)
			elif unit.spear_braced and unit.can_act():
				if unit.ai_delay > delta:
					unit.ai_delay -= delta
				else:
					var target_start := Time.get_ticks_usec() if host.regiment_benchmark else 0
					var target := target_for(unit, host.ready_enemy_list, host.enemy_locations)
					unit.ai_target = target
					_attack_unit(unit, target, delta)
					if target_start:
						host.regiment_benchmark.profile.add(RegimentProfile.Part.TARGETING, target_start)
		elif unit.can_act() and (formation.state == Formation.State.FREE or individually_free):
			var candidate := _free_attack_target(unit)
			unit.ai_target = candidate
			if candidate != null:
				var direction := (candidate.position - unit.position).slide(Vector3.UP)
				unit.face_direction(direction, delta, 16.0)
				_attack_unit(unit, candidate, delta)
				if unit.action != Unit.Action.ATTACK:
					if pressures_guard and not _can_press_guard(unit, candidate):
						velocity = _approach_guard(unit, candidate)
					elif direction.length_squared() > float(attack.chase_stop) * float(attack.chase_stop) \
							and (stagger.is_empty() or _can_close_on(unit, candidate)):
						velocity = direction.normalized() * float(attack.chase)
		elif unit.can_act():
			var home: Vector3 = host.hero.position + host.hero.basis * unit.formation
			var to_slot := home - unit.position
			var candidate: Unit = host._pick_target(unit)
			if candidate != null and candidate.position.distance_squared_to(unit.position) > 2.0 * 2.0 \
					and (to_slot.length_squared() > 2.25 or candidate.position.distance_squared_to(home) > 3.0 * 3.0):
				candidate = null
			unit.ai_target = candidate
			if candidate != null:
				var direction := candidate.position - unit.position
				unit.face_direction(direction, delta, 16.0)
				_attack_unit(unit, candidate, delta)
				if unit.action != Unit.Action.ATTACK and direction.length_squared() > float(attack.chase_stop) * float(attack.chase_stop):
					velocity = direction.normalized() * float(attack.chase)
			elif to_slot.length_squared() > Formation.SLOT_EPSILON * Formation.SLOT_EPSILON:
				velocity = to_slot.limit_length(definition.speed * float(attack.follow_speed_factor) * delta) / delta
				unit.face_direction(to_slot, delta, 15.0)
			else:
				unit.face_direction(host.hero.basis.z, delta, 13.0)
	var previous := unit.position
	host._move_unit(unit, velocity, delta)
	if active_skill:
		active_skill.melee_after_move(unit, previous, unit.position, delta)
	var pose_speed := velocity.length()
	if formation.state == Formation.State.FOLLOW and unit.ai_target == null and unit.can_move():
		# Keep the marching gait between small corrections to the moving follow slot.
		pose_speed = maxf(pose_speed, host.follow_speed)
	if unit.spear_braced and unit.action == Unit.Action.ATTACK and not unit.attack_has_released():
		var target := unit.ai_target as Unit
		if target != null and target.health > 0:
			var offset := target.position - unit.position
			unit.spear_brace_target = unit.basis.transposed() * Vector3(offset.x, 0.0, offset.z)
	elif not unit.spear_braced or unit.action != Unit.Action.ATTACK:
		unit.spear_brace_target = Vector3.ZERO
	unit.advance(delta, pose_speed)


func _free_attack_target(unit: Unit) -> Unit:
	var nearest: Unit
	var distance := INF
	for enemy in free_attack_enemies:
		var candidate := (enemy.position - unit.position).slide(Vector3.UP).length_squared()
		if not stagger.is_empty():
			candidate = _target_score(unit, enemy, candidate)
		if candidate < distance:
			nearest = enemy
			distance = candidate
	if not stagger.is_empty():
		_reserve(unit, nearest)
	return nearest


func _attack_unit(unit: Unit, target: Unit, delta: float) -> void:
	if active_skill and active_skill.melee_suppresses_basic(unit):
		return
	if not stagger.is_empty():
		_staggered_attack(unit, target)
		return
	unit.ai_delay -= delta
	if target == null or unit.ai_delay > 0.0 or not in_thrust_range(unit, target):
		return
	var engaged := int(host.engaged_targets.get(target, 0))
	if engaged >= host.MAX_ATTACKERS:
		return
	unit.request_attack()
	host.engaged_targets[target] = engaged + 1
	unit.ai_delay = float(attack.attack_delay) + fposmod(unit.clock, attack.attack_variation)


func reset_swing_timeline(seed: int) -> void:
	stagger_seed = seed
	timelines.clear()
	recent_swings.clear()
	var random := RandomNumberGenerator.new()
	random.seed = seed
	var rank := PackedInt32Array()
	for i in host.allies.size():
		rank.append(i)
	for i in range(rank.size() - 1, 0, -1):
		var j := random.randi_range(0, i)
		var saved := rank[i]
		rank[i] = rank[j]
		rank[j] = saved
	var span := maxf(1.0, rank.size() - 1.0)
	for i in rank.size():
		var fraction := rank[i] / span
		var cadence := 1.0 + (2.0 * fraction - 1.0) * float(stagger.cadence_spread)
		timelines[host.allies[i]] = {"deadline": -1, "last_contact": -10000, "serial": 0,
			"phase": roundi(fraction * float(stagger.first_swing_spread) * float(stagger.cycle) * 60.0),
			"cadence": cadence, "roster": i}


func _staggered_attack(unit: Unit, target: Unit) -> void:
	if target == null or target.health <= 0:
		return
	var tick: int = host.physics_tick
	if pressures_guard:
		target.try_melee_pressure_guard(unit, float(attack.guard_pressure_range), tick)
	if not in_thrust_range(unit, target) or (pressures_guard and not _can_press_guard(unit, target)):
		return
	var schedule: Dictionary = timelines[unit]
	var max_gap := ceili(float(stagger.cycle) * 60.0 * 2.0)
	if int(schedule.deadline) < 0 or tick - int(schedule.last_contact) > max_gap:
		schedule.deadline = tick + int(schedule.phase)
	schedule.last_contact = tick
	var engaged: int = host.engaged_targets.get(target, 0)
	if tick < int(schedule.deadline):
		return
	var duration := _swing_ticks(schedule)
	if tick - int(schedule.deadline) >= duration:
		while int(schedule.deadline) <= tick:
			schedule.deadline += duration
			schedule.serial += 1
			duration = _swing_ticks(schedule)
		return
	if engaged >= host.MAX_ATTACKERS:
		return
	while not recent_swings.is_empty() and recent_swings[0] <= tick - 6:
		recent_swings.remove_at(0)
	var same_frame := recent_swings.count(tick)
	if same_frame >= 5 or recent_swings.size() >= 9:
		return
	unit.request_attack()
	recent_swings.append(tick)
	host.engaged_targets[target] = engaged + 1
	schedule.deadline += duration
	schedule.serial += 1
	melee_swing.emit(unit, target, tick, host.clock)


func _can_close_on(unit: Unit, target: Unit) -> bool:
	if int(reservations.get(target, 0)) <= host.MAX_ATTACKERS:
		return true
	var own := unit.position.distance_squared_to(target.position)
	var lanes: int = host.MAX_ATTACKERS
	for ally: Unit in host.allies:
		if ally == unit or ally.health <= 0 or reserved_targets.get(ally) != target:
			continue
		if ally.position.distance_squared_to(target.position) + 0.000001 < own:
			lanes -= 1
			if lanes <= 0:
				return false
	return true


func _can_press_guard(unit: Unit, target: Unit) -> bool:
	return not target.guard_pressed or not is_instance_valid(target.pressure_guard_source) \
		or target.basis.z.dot((unit.position - target.position).slide(Vector3.UP).normalized()) > -0.15


func _approach_guard(unit: Unit, target: Unit) -> Vector3:
	# As long as the defender is facing the pressure, make room in the shield
	# arc for the next attacker. Once it drops, the normal free attack resumes.
	var across := target.basis.x
	var offset := unit.position - target.position
	var side := -1.0 if offset.dot(across) < 0.0 else 1.0
	var lane := target.position + across * side * float(attack.chase_stop) + target.basis.z * float(attack.chase_stop) * 0.48
	return (lane - unit.position).slide(Vector3.UP).normalized() * float(attack.chase)


func _swing_ticks(schedule: Dictionary) -> int:
	var bits := posmod(hash(Vector3i(stagger_seed, int(schedule.roster), int(schedule.serial))), 65536)
	var jitter := (2.0 * bits / 65535.0 - 1.0) * float(stagger.swing_jitter)
	return maxi(1, roundi(float(stagger.cycle) * float(schedule.cadence) * (1.0 + jitter) * 60.0))


func _target_score(unit: Unit, target: Unit, squared: float) -> float:
	var total: int = reservations.get(target, 0)
	if reserved_targets.get(unit) == target:
		total -= 1
	return sqrt(squared) + maxf(0.0, total) * float(stagger.target_spread_cost)


func _reserve(unit: Unit, target: Unit) -> void:
	var previous: Unit = reserved_targets.get(unit)
	if previous == target:
		return
	if previous != null:
		reservations[previous] = int(reservations[previous]) - 1
	if target != null:
		reserved_targets[unit] = target
		reservations[target] = int(reservations.get(target, 0)) + 1
	else:
		reserved_targets.erase(unit)


static func enter_radius(start: Vector3, travel: Vector3, point: Vector3, radius: float, includes_overlap := false) -> float:
	var offset := start - point
	offset.y = 0.0
	travel.y = 0.0
	var c := offset.length_squared() - radius * radius
	if c <= 0.0:
		return 0.0 if includes_overlap else INF
	var along := offset.dot(travel)
	if along >= 0.0:
		return INF
	var size := travel.length_squared()
	var discriminant := along * along - size * c
	if discriminant < 0.0:
		return INF
	var contact := (-along - sqrt(discriminant)) / size
	return contact if contact <= 1.0 else INF


func anchors_contact(unit: Unit) -> bool:
	return active_skill != null and active_skill.melee_anchors_contact(unit)
