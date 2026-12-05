extends "res://scripts/regiment_behavior.gd"

const Horse = preload("res://scripts/horse.gd")
const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const Projectiles = preload("res://scripts/systems/projectiles.gd")
const CombatControl = preload("res://scripts/control.gd")
const Stage = preload("res://scripts/stage.gd")

const EVENT_LIFETIME := 1.0
const AIM_EPSILON := 0.001

var mounts := {}
var rider_states := {}
var slash_events: Array[Dictionary] = []
var impact_events: Array[Dictionary] = []
var slash_total := 0
var impact_total := 0
var projectiles: Projectiles
var motion: Dictionary
var free: Dictionary
var shape_profile: Dictionary
var threats: Array[Unit]
var _braced: Array[Unit] = []
var _center := Vector3.ZERO
var _assignments := {}
var _brace_cos := 0.0
var _delta := 0.0
var _pose_delta := 0.0
var _enemy_positions := PackedVector3Array()
var _ally_list: Array[Unit] = []
var _ally_positions := PackedVector3Array()
var _ally_indices := PackedInt32Array()
var _ally_slot := {}
var _shape_accel_inv := 1.0
var _shape_impact_mult := 1.0
var _cmd_heading := Vector3.FORWARD
var _cmd_speed := 0.0
var _cmd_braking := false
var _cmd_valid := false
var _slashed_in_order := false

var _run_speed := 0.0
var _charge_speed := 0.0
var _accel := 0.0
var _charge_accel := 0.0
var _decel := 0.0
var _reverse_angle := 0.0
var _reverse_speed := 0.0
var _turn_rates := Vector3.ZERO
var _turn_low_speed := 0.0
var _ally_gap := 0.0
var _ally_gap_sq := 0.0
var _yield_side := 0.0
var _yield_speed := 0.0
var _brace_speed := 0.0
var _brace_reach := 0.0
var _brace_damage := 0.0
var _ram_speed := 0.0
var _ram_radius := 0.0
var _ram_radius_sq := 0.0
var _ram_cooldown := 0.0
var _ram_damage := 0.0
var _ram_push := 0.0
var _guard_speed_factor := 1.0
var _attack_reach := 0.0
var _hold_reach := 0.0
var _attack_cooldown := 0.0
var _attack_variation := 0.0
var _free_radius := 0.0
var _free_radius_sq := 0.0
var _free_flank := 0.0
var _free_disengage := 0.0
var _free_turn_angle := 0.0
var _free_turn_finish := 0.0
var _free_lookahead := 0.0
var _free_stuck_speed := 0.0
var _free_stuck_time := 0.0
var _free_escape_speed := 0.0
var _free_scan_interval := 0.0
var _free_idle_spacing := 2.0
var _free_idle_spacing_sq := 4.0
var _free_idle_speed := 2.8
var _rock_clearance := 0.0


func setup(arena: Node3D, unit_definition: Dictionary) -> void:
	super.setup(arena, unit_definition)
	motion = definition.motion
	free = definition.free
	_run_speed = float(definition.speed)
	_charge_speed = float(motion.charge_speed)
	_accel = float(motion.acceleration)
	_charge_accel = float(motion.charge_acceleration)
	_decel = float(motion.deceleration)
	_reverse_angle = float(motion.reverse_angle)
	_reverse_speed = float(motion.reverse_speed)
	_turn_rates = motion.turn_rates
	_turn_low_speed = float(motion.turn_low_speed)
	_ally_gap = float(motion.ally_gap)
	_ally_gap_sq = _ally_gap * _ally_gap
	_yield_side = float(motion.yield_side)
	_yield_speed = float(motion.yield_speed)
	_brace_speed = float(attack.brace_speed)
	_brace_reach = float(attack.brace_reach)
	_brace_damage = float(attack.brace_damage)
	_ram_speed = float(attack.ram_speed)
	_ram_radius = float(attack.ram_radius)
	_ram_radius_sq = _ram_radius * _ram_radius
	_ram_cooldown = float(attack.ram_cooldown)
	_ram_damage = float(attack.ram_damage)
	_ram_push = float(attack.ram_push)
	_guard_speed_factor = float(attack.guard_speed_factor)
	_attack_reach = float(attack.reach)
	_hold_reach = float(attack.hold_reach)
	_attack_cooldown = float(attack.cooldown)
	_attack_variation = float(attack.variation)
	_free_radius = float(free.radius)
	_free_radius_sq = _free_radius * _free_radius
	_free_flank = float(free.flank)
	_free_disengage = float(free.disengage)
	_free_turn_angle = float(free.turn_angle)
	_free_turn_finish = float(free.turn_finish)
	_free_lookahead = float(free.lookahead)
	_free_stuck_speed = float(free.stuck_speed)
	_free_stuck_time = float(free.stuck_time)
	_free_escape_speed = float(free.escape_speed)
	_free_scan_interval = float(free.scan_interval)
	_free_idle_spacing = float(free.get("idle_spacing", maxf(_ally_gap, 2.0)))
	_free_idle_spacing_sq = _free_idle_spacing * _free_idle_spacing
	_free_idle_speed = float(free.get("idle_speed", 2.8))
	_rock_clearance = Stage.ROCK_RADIUS + float(definition.mount.capsule_radius) + 0.3
	_brace_cos = cos(attack.brace_cone)
	projectiles = Projectiles.new()
	host.add_child(projectiles)
	var mount: Dictionary = definition.mount
	for unit: Unit in host.allies:
		var pony := Horse.new()
		host.add_child(pony)
		if not pony.build(mount.model, mount.json, mount):
			host._fail("Cannot build regiment mount from " + String(mount.json))
			return
		unit.mount = pony
		unit.mounted_pose = true
		unit.mounted_control = true
		mounts[unit] = pony
		rider_states[unit] = {"speed": 0.0, "drive_speed": 0.0, "actual_speed": 0.0, "yaw": unit.rotation.y,
			"turn_rate": 0.0, "bank": 0.0, "hide_weight": 0.0, "hide_side": 1.0, "sweeping": false,
			"slash_age": -1.0, "mounted_slash_age": -1.0, "slash_side": -1.0, "ai_phase": &"APPROACH",
			"attack_at": unit.ai_delay, "ram_targets": {}, "skill_phase": &"", "skill_age": 0.0,
			"pass_heading": unit.basis.z, "exit_at": Vector3.ZERO, "scan_at": -INF, "stuck_age": 0.0,
			"escaping": false, "defend_at": -INF, "defend_heading": unit.basis.z, "coast_until": -INF}
		unit.statuses.applied.connect(_status_applied.bind(unit))
		_sync_mount(unit, rider_states[unit], Vector3.ZERO, 0.0)


func set_unformed(command: Formation.State) -> void:
	if command == Formation.State.FOLLOW and active_skill != null:
		interrupt_skill(&"c")
	var changed := command != formation.state
	super.set_unformed(command)
	if changed:
		for unit: Unit in rider_states:
			var rider: Dictionary = rider_states[unit]
			rider.ai_phase = &"APPROACH"
			rider.scan_at = -INF
			rider.stuck_age = 0.0
			rider.escaping = false
			rider.coast_until = -INF


func interrupt_skill(command: StringName = &"") -> void:
	if active_skill and (command == &"" or active_skill.interrupts_on(command)):
		super.interrupt_skill(command)
		for rider: Dictionary in rider_states.values():
			rider.coast_until = -INF


func prepare_units() -> void:
	threats = host.ready_enemy_list
	_enemy_positions = host.enemy_locations
	_braced.clear()
	for enemy in threats:
		if enemy.spear_braced:
			_braced.append(enemy)
	shape_profile = formation.shape_params()
	_shape_accel_inv = 1.0 / float(shape_profile.get("acceleration_time", 1.0))
	_shape_impact_mult = float(shape_profile.get("impact_multiplier", 1.0))
	_ally_list.clear()
	_ally_positions.resize(0)
	_ally_indices.resize(0)
	_ally_slot.clear()
	var sum_pos := Vector3.ZERO
	var mean_heading := Vector3.ZERO
	var is_free := formation.state == Formation.State.FREE
	_assignments.clear()
	for unit: Unit in host.allies:
		if unit.health <= 0:
			continue
		var p := unit.position
		_ally_slot[unit] = _ally_list.size()
		_ally_list.append(unit)
		_ally_positions.append(p)
		_ally_indices.append(unit.get_index())
		sum_pos += p
		if is_free:
			var yaw := unit.rotation.y
			mean_heading += Vector3(sin(yaw), 0.0, cos(yaw))
		if (is_free or active_skill != null) and is_instance_valid(unit.ai_target):
			_assignments[unit.ai_target] = int(_assignments.get(unit.ai_target, 0)) + 1
	_center = sum_pos / float(_ally_list.size()) if not _ally_list.is_empty() else host.hero.position
	if formation.state in [Formation.State.HOLD, Formation.State.MARCH]:
		heading = formation.heading
	elif formation.state == Formation.State.FOLLOW:
		heading = _hero_heading()
	elif is_free and mean_heading.length_squared() > AIM_EPSILON:
		heading = mean_heading.normalized()


func advance(delta: float) -> void:
	_delta = delta
	super.advance(delta)
	while not slash_events.is_empty() and host.clock - float(slash_events[0].time) > EVENT_LIFETIME:
		slash_events.pop_front()
	while not impact_events.is_empty() and host.clock - float(impact_events[0].time) > EVENT_LIFETIME:
		impact_events.pop_front()


func complete_step() -> void:
	super.complete_step()
	if _pose_delta > 0.0:
		for horse: Horse in mounts.values():
			horse.hoof_contacts.clear()
	_pose_delta += _delta


func present() -> void:
	if _pose_delta <= 0.0:
		return
	# Present once after any physics catch-up ticks, keeping leg IK and attachment
	# transforms out of the repeated simulation steps.
	for unit: Unit in rider_states:
		if unit.visible:
			var horse: Horse = mounts[unit]
			var velocity := _horizontal(unit.position - horse.position) / _pose_delta
			_sync_mount(unit, rider_states[unit], velocity.limit_length(motion.charge_speed * 1.5), _pose_delta)
	_pose_delta = 0.0

func configure_ground_target(target: RefCounted) -> void:
	if target.shape != &"curved_sweep":
		return
	var threshold := 0.0
	for cast in skills:
		if cast.slot == target.skill_slot:
			threshold = cast.params.threshold
			break
	var need_runup := mean_speed() < threshold
	var mount: Dictionary = definition.mount
	target.curve_context(heading, host.stage.obstacles, host.enemies, need_runup,
		attack.brace_reach, _brace_cos, mount.capsule_radius, mount.capsule_front)


func mean_speed() -> float:
	var total := 0.0
	var count := 0
	for unit: Unit in rider_states:
		if unit.health > 0:
			var rider: Dictionary = rider_states[unit]
			total += minf(rider.speed, rider.actual_speed)
			count += 1
	return total / maxi(count, 1)


func step_projectiles(delta: float, at: float, targets: Array[Unit]) -> void:
	projectiles.step(delta, at, targets)


func _status_applied(status: StringName, unit: Unit) -> void:
	if status == &"pinned" and rider_states.has(unit):
		var rider: Dictionary = rider_states[unit]
		rider.drive_speed = minf(rider.drive_speed, unit.walk_speed)
		rider.speed = minf(rider.speed, unit.walk_speed)
		if active_skill:
			active_skill.mounted_interrupt(unit, rider)


func locks_slots() -> bool:
	return formation.state == Formation.State.HOLD and active_skill == null


func advance_clearance(a: Unit, b: Unit) -> bool:
	if a.team == b.team:
		return a.mount != null and b.mount != null
	var rider := a if a.mount else b
	var target := b if rider == a else a
	return rider.mount != null and target.mount == null and rider.statuses.has(&"charge_clearance")


func step_unit(unit: Unit, delta: float) -> void:
	var rider: Dictionary = rider_states[unit]
	var start := unit.position
	if unit.health <= 0:
		_step_death(unit, rider, delta)
		return
	var yaw := unit.rotation.y
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	var has_statuses: bool = not unit.statuses._states.is_empty()
	var pinned := has_statuses and unit.is_pinned()
	var can_move := unit.can_move()
	var order := {}
	if pinned:
		_status_applied(&"pinned", unit)
	if active_skill and not can_move:
		active_skill.mounted_interrupt(unit, rider)
	_slashed_in_order = false
	if active_skill:
		order = active_skill.mounted_order(unit, rider, delta)
	var desired: Vector3
	var goal: float
	var braking: bool
	var order_accel: float
	if not order.is_empty():
		desired = order.get("heading", forward)
		goal = order.get("speed", 0.0)
		braking = order.get("braking", false)
		order_accel = order.get("acceleration", 0.0)
	else:
		_compute_command_order(unit, rider, delta, forward, start)
		desired = _cmd_heading
		goal = _cmd_speed
		braking = _cmd_braking
		order_accel = 0.0
	var drive: float = rider.drive_speed
	var error := wrapf(atan2(desired.x, desired.z) - yaw, -PI, PI)
	if absf(error) > _reverse_angle and not braking:
		goal = minf(goal, _reverse_speed)
	if pinned:
		goal = minf(goal, unit.walk_speed)
	if not can_move:
		goal = 0.0
	var acceleration: float = (_accel if drive < _run_speed else _charge_accel) * _shape_accel_inv
	if order_accel > acceleration:
		acceleration = order_accel
	drive = move_toward(drive, goal, delta * (acceleration if drive < goal else _decel))
	var speed_factor := (float(unit.statuses.param(&"slowed", &"speed_factor", 1.0)) if has_statuses else 1.0) if can_move else 0.0
	var effective := minf(drive, unit.walk_speed) * speed_factor if pinned else drive * speed_factor
	var arc := max_turn_rate(effective) * delta
	var turn := clampf(error, -arc, arc) if can_move else 0.0
	if turn != 0.0:
		yaw += turn
		unit.rotation.y = yaw
		forward = Vector3(sin(yaw), 0.0, cos(yaw))
	rider.yaw = yaw
	rider.turn_rate = turn / delta
	rider.drive_speed = drive
	rider.speed = effective
	var velocity := forward * drive if can_move else Vector3.ZERO
	if drive > 0.0001 and can_move:
		velocity += _yield_velocity(unit, forward, start, effective)
		velocity = _contact(unit, rider, forward, velocity, delta, start, pinned, speed_factor)
	host._move_unit(unit, velocity, delta)
	var end_pos := unit.position
	if _ally_slot.has(unit):
		_ally_positions[_ally_slot[unit]] = end_pos
	if not _slashed_in_order and not rider.sweeping and rider.skill_phase == &"":
		_request_slash(unit, rider)
	unit.advance(delta, unit.move_speed)
	if active_skill:
		active_skill.mounted_after_move(unit, rider, start, delta)
	var slash_age := unit.elapsed if unit.action == Unit.Action.ATTACK else -1.0
	rider.mounted_slash_age = slash_age
	if rider.skill_phase == &"":
		rider.slash_age = slash_age
	var dx := end_pos.x - start.x
	var dz := end_pos.z - start.z
	rider.actual_speed = sqrt(dx * dx + dz * dz) / delta


func max_turn_rate(speed: float) -> float:
	if speed <= _run_speed:
		return deg_to_rad(lerpf(_turn_rates.x, _turn_rates.y, clampf((speed - _turn_low_speed) / (_run_speed - _turn_low_speed), 0.0, 1.0)))
	return deg_to_rad(lerpf(_turn_rates.y, _turn_rates.z, clampf((speed - _run_speed) / (_charge_speed - _run_speed), 0.0, 1.0)))


func _step_death(unit: Unit, rider: Dictionary, delta: float) -> void:
	if active_skill:
		active_skill.mounted_interrupt(unit, rider)
	var horse: Horse = mounts[unit]
	if unit.elapsed >= Unit.DEATH_DURATION:
		horse.hide()
		unit.hide()
		return
	var coast: float = move_toward(float(rider.drive_speed), 0.0, delta * float(motion.deceleration))
	rider.drive_speed = coast
	rider.speed = coast
	host._move_unit(unit, horse.basis.z * coast, delta)
	unit.advance(delta, 0.0)


func _sync_mount(unit: Unit, rider: Dictionary, velocity: Vector3, delta: float) -> void:
	var horse: Horse = mounts[unit]
	horse.transform = Transform3D(Basis(Vector3.UP, unit.rotation.y), unit.position)
	horse.step(delta, velocity, rider.turn_rate, float(rider.sweeping) * 0.18)
	rider.bank = horse.bank
	unit.pose_driver.mounted(unit, horse, rider, delta)


func _command_order(unit: Unit, rider: Dictionary, delta: float) -> Dictionary:
	var yaw := unit.rotation.y
	_compute_command_order(unit, rider, delta, Vector3(sin(yaw), 0.0, cos(yaw)), unit.position)
	if not _cmd_valid:
		return {}
	return {"heading": _cmd_heading, "speed": _cmd_speed, "braking": _cmd_braking}


func free_order(unit: Unit, rider: Dictionary, delta: float) -> Dictionary:
	var yaw := unit.rotation.y
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	_cmd_heading = forward
	_cmd_speed = 0.0
	_cmd_braking = false
	_cmd_valid = true
	_compute_free_order(unit, rider, delta, forward, unit.position)
	return {"heading": _cmd_heading, "speed": _cmd_speed, "braking": _cmd_braking}


func _compute_command_order(unit: Unit, rider: Dictionary, delta: float, unit_forward: Vector3, pos: Vector3) -> void:
	_cmd_heading = unit_forward
	_cmd_speed = 0.0
	_cmd_braking = false
	_cmd_valid = true
	if float(rider.coast_until) > host.clock:
		_cmd_heading = rider.coast_heading
		_cmd_speed = minf(float(rider.drive_speed), _run_speed)
		return
	if formation.state == Formation.State.FREE:
		_compute_free_order(unit, rider, delta, unit_forward, pos)
		return
	var slot := formation.slot_data(unit)
	if slot.is_empty():
		_cmd_valid = false
		return
	var forward: Vector3 = slot.direction
	var slot_pos: Vector3 = slot.position
	var offset := Vector3(slot_pos.x - pos.x, 0.0, slot_pos.z - pos.z)
	var distance := offset.length()
	var following := formation.state == Formation.State.FOLLOW
	var march_speed := _charge_speed
	var brake_dist := float(motion.brake_distance)
	if following:
		march_speed = minf(_charge_speed, maxf(_run_speed, float(host.follow_speed) * float(motion.follow_boost)))
		if distance < brake_dist:
			march_speed = minf(march_speed, float(host.follow_speed) + distance * 2.0)
	if distance <= formation.arrival_radius:
		if formation.state == Formation.State.HOLD:
			var enemy := nearest(unit, _hold_reach)
			if enemy:
				rider.defend_at = host.clock
				rider.defend_heading = _horizontal(enemy.position - pos)
			if host.clock - float(rider.defend_at) <= float(attack.return_delay):
				forward = rider.defend_heading
		_cmd_heading = forward
		_cmd_speed = 0.0
		_cmd_braking = true
		return
	var near := distance < brake_dist
	var target_speed := march_speed * clampf(distance / brake_dist, 0.0, 1.0)
	if near:
		target_speed *= clampf(unit_forward.dot(offset / distance) + 0.1, 0.0, 1.0)
	elif formation.state == Formation.State.MARCH:
		offset = _avoid_obstacles(unit, offset / distance, false)
	_cmd_heading = offset
	_cmd_speed = target_speed
	_cmd_braking = near


func _yield_velocity(unit: Unit, forward: Vector3, pos: Vector3, effective_speed: float) -> Vector3:
	if effective_speed < 0.35:
		return Vector3.ZERO
	var lat_x := forward.z
	var lat_z := -forward.x
	var side := 0.0
	var back := 0.0
	var ux := pos.x
	var uz := pos.z
	var my_idx: int = _ally_indices[_ally_slot[unit]] if _ally_slot.has(unit) else unit.get_index()
	var count := _ally_list.size()
	for i in count:
		if _ally_list[i] == unit:
			continue
		var op := _ally_positions[i]
		var dx := op.x - ux
		var dz := op.z - uz
		var squared := dx * dx + dz * dz
		if squared >= _ally_gap_sq:
			continue
		var weight := 1.0 - smoothstep(0.0, _ally_gap, sqrt(squared))
		var along := dx * lat_x + dz * lat_z
		side -= (signf(along) if absf(along) > AIM_EPSILON else signf(float(my_idx - _ally_indices[i]))) * weight
		if dx * forward.x + dz * forward.z > 0.0:
			back += weight
	if side == 0.0 and back == 0.0:
		return Vector3.ZERO
	return Vector3(lat_x, 0.0, lat_z) * (clampf(side, -1.0, 1.0) * _yield_side) \
		- forward * minf(minf(back, 1.0) * _yield_speed, effective_speed * 0.2)


func nearest(unit: Unit, radius: float, prefer_ranged := false, candidates: Array[Unit] = []) -> Unit:
	var best: Unit
	var nearest_ranged: Unit
	var best_dist := radius * radius
	var ranged_dist := best_dist
	var pos := unit.position
	var ux := pos.x
	var uz := pos.z
	if candidates.is_empty():
		var count := threats.size()
		var use_cache := _enemy_positions.size() == count
		for i in count:
			var enemy := threats[i]
			if enemy.health <= 0:
				continue
			var ep := _enemy_positions[i] if use_cache else enemy.position
			var dx := ep.x - ux
			var dz := ep.z - uz
			var squared := dx * dx + dz * dz
			if squared <= best_dist:
				best_dist = squared
				best = enemy
			if prefer_ranged and squared <= ranged_dist and enemy.profile.get("ranged", enemy.profile.has("muzzle")):
				nearest_ranged = enemy
				ranged_dist = squared
	else:
		for enemy in candidates:
			if enemy.health <= 0:
				continue
			var ep := enemy.position
			var dx := ep.x - ux
			var dz := ep.z - uz
			var squared := dx * dx + dz * dz
			if squared <= best_dist:
				best_dist = squared
				best = enemy
			if prefer_ranged and squared <= ranged_dist and enemy.profile.get("ranged", enemy.profile.has("muzzle")):
				nearest_ranged = enemy
				ranged_dist = squared
	return nearest_ranged if nearest_ranged else best


func _request_slash(unit: Unit, rider: Dictionary) -> void:
	if host.clock < float(rider.attack_at) or not unit.can_request_attack():
		return
	var reach := _hold_reach if formation.state == Formation.State.HOLD else _attack_reach
	var target := nearest(unit, reach)
	if not target:
		return
	unit.request_attack()
	rider.slash_target = target
	rider.slash_side = side_of(unit, target.position)
	rider.attack_at = host.clock + _attack_cooldown + fposmod(unit.clock, _attack_variation)


func strike(unit: Unit) -> void:
	var rider: Dictionary = rider_states[unit]
	if unit.health <= 0 or rider.skill_phase != &"":
		return
	var reach := _hold_reach if formation.state == Formation.State.HOLD else _attack_reach
	var target := rider.get("slash_target") as Unit
	if not target or target.health <= 0 or _horizontal(target.position - unit.position).length_squared() > reach * reach:
		target = nearest(unit, reach)
	emit_slash(unit, rider.slash_side, &"normal")
	if target:
		var direction := _horizontal(target.position - unit.position).normalized()
		target.damage(attack.damage, direction, attack.control)


func _contact(unit: Unit, rider: Dictionary, forward: Vector3, velocity: Vector3, delta: float,
		pos: Vector3, pinned: bool, speed_factor: float) -> Vector3:
	if pinned or unit.control_state != CombatControl.State.NONE:
		return velocity
	var speed: float = rider.speed
	if speed < _brace_speed:
		return velocity
	var horse: Horse = mounts[unit]
	var start := pos + forward * horse.capsule_front
	var travel := Vector3(velocity.x, 0.0, velocity.z) * (speed_factor * delta)
	if not _braced.is_empty():
		var first := INF
		var braced: Unit
		var brace_range_squared := (_brace_reach + travel.length()) ** 2
		for enemy in _braced:
			var offset := start - enemy.position
			if offset.length_squared() > brace_range_squared or not enemy.brace_faces(offset, travel, _brace_cos):
				continue
			var contact := GroundTarget.enter_circle(start, travel, enemy.position, _brace_reach)
			if contact < first:
				first = contact
				braced = enemy
		if braced:
			var multiplier := active_skill.mounted_brace_multiplier(rider) if active_skill else 1.0
			unit.damage(roundi(_brace_damage * multiplier), forward, CombatControl.State.STAGGER,
				0.0, CombatControl.STUN_DEFAULT, false, 0.0)
			rider.speed = 0.0
			rider.drive_speed = 0.0
			if active_skill:
				active_skill.mounted_interrupt(unit, rider)
			emit_impact(start + travel * first, forward, unit, &"brace_repel")
			return velocity * first
	if rider.sweeping or speed < _ram_speed:
		return velocity
	var tail := pos - forward * horse.capsule_back
	var nose := start + travel
	var tail_flat := Vector3(tail.x, 0.0, tail.z)
	var nose_flat := Vector3(nose.x, 0.0, nose.z)
	var hit_radius_squared := (_ram_radius + horse.capsule_front + travel.length()) ** 2
	var ux := pos.x
	var uz := pos.z
	var ram_targets: Dictionary = rider.ram_targets
	var clock: float = host.clock
	var count := threats.size()
	var use_cache := _enemy_positions.size() == count
	for i in count:
		var ep := _enemy_positions[i] if use_cache else threats[i].position
		var dx := ep.x - ux
		var dz := ep.z - uz
		if dx * dx + dz * dz > hit_radius_squared:
			continue
		var enemy := threats[i]
		if enemy.health <= 0 or clock < float(ram_targets.get(enemy, -INF)):
			continue
		if (ep.x - tail.x) * forward.x + (ep.z - tail.z) * forward.z <= 0.0:
			continue
		var point := Vector3(ep.x, 0.0, ep.z)
		var near := Geometry3D.get_closest_point_to_segment(point, tail_flat, nose_flat)
		if near.distance_squared_to(point) > _ram_radius_sq:
			continue
		ram_targets[enemy] = clock + _ram_cooldown
		var guarded := enemy.presents_melee_shield(forward)
		var damage := roundi(_ram_damage * _shape_impact_mult)
		var outside := Vector3(forward.z, 0.0, -forward.x) * side_of(unit, ep)
		var push := (forward + outside * 0.4).normalized()
		enemy.damage(damage, forward, CombatControl.State.STAGGER_WEAK, 0.0,
			CombatControl.STUN_DEFAULT, false, 0.0 if guarded else _ram_push, push)
		if guarded:
			rider.drive_speed *= _guard_speed_factor
			rider.speed *= _guard_speed_factor
			velocity *= _guard_speed_factor
		emit_impact(point, forward, enemy, &"ram")
	return velocity


static func side_of(unit: Unit, point: Vector3) -> float:
	return 1.0 if (point - unit.position).dot(unit.basis.x) > 0.0 else -1.0


func emit_slash(unit: Unit, side: float, kind: StringName) -> void:
	slash_total += 1
	slash_events.append({"position": unit.position, "direction": unit.basis.z, "side": side, "kind": kind,
		"time": host.clock, "unit": unit})


func emit_impact(point: Vector3, direction: Vector3, target: Unit, kind: StringName) -> void:
	impact_total += 1
	impact_events.append({"position": point, "direction": direction, "target": target, "kind": kind,
		"time": host.clock})


func _compute_free_order(unit: Unit, rider: Dictionary, delta: float, forward: Vector3, pos: Vector3) -> void:
	if threats.is_empty() and rider.ai_phase != &"APPROACH":
		rider.ai_phase = &"APPROACH"
		rider.scan_at = -INF
	if rider.ai_phase == &"APPROACH":
		var current := unit.ai_target as Unit
		var current_dead := current != null and (not is_instance_valid(current) or current.health <= 0)
		if current_dead and threats.is_empty():
			unit.ai_target = null
		elif not threats.is_empty() and (current_dead or host.clock >= float(rider.scan_at)):
			_pick_raiding_target(unit, rider)
	var target := unit.ai_target as Unit
	var has_target := is_instance_valid(target) and target.health > 0
	var has_combat: bool = has_target or rider.ai_phase != &"APPROACH"
	var speed := _charge_speed
	var direction := forward
	var actual_speed := float(rider.actual_speed)
	if has_combat and unit.can_move() and not unit.is_pinned() and actual_speed < _free_stuck_speed:
		rider.stuck_age += delta
	else:
		rider.stuck_age = 0.0
		if not has_combat:
			rider.escaping = false
	if has_combat and float(rider.stuck_age) >= _free_stuck_time and not rider.escaping:
		rider.escaping = true
		rider.escape_heading = _escape_heading(unit)
		_request_slash(unit, rider)
	if rider.escaping:
		if actual_speed <= _free_escape_speed:
			_cmd_heading = _avoid_obstacles(unit, rider.escape_heading)
			_cmd_speed = speed
			return
		rider.escaping = false
		rider.ai_phase = &"APPROACH"
		rider.scan_at = -INF
	match rider.ai_phase:
		&"APPROACH":
			if has_target:
				var tpos := target.position
				var to_target := Vector3(tpos.x - pos.x, 0.0, tpos.z - pos.z)
				var dist := to_target.length()
				var flank: float = rider.flank_side
				var approach := to_target / dist if dist > 0.0001 else forward
				var goal := tpos + Vector3(approach.z, 0.0, -approach.x) * (flank * _free_flank)
				if target.spear_braced and target.brace_faces(-to_target, approach, _brace_cos):
					goal = tpos + target.basis.x * (flank * (_free_flank + _brace_reach))
				direction = _horizontal(goal - pos).normalized()
				if dist <= _attack_reach + 0.7 and forward.dot(direction) > 0.25 \
						and not (target.spear_braced and target.brace_faces(-to_target, forward, _brace_cos)):
					rider.ai_phase = &"PASS_SLASH"
					rider.pass_heading = forward.lerp(direction, 0.45).normalized()
					rider.pass_at = pos
			else:
				_compute_idle_free(unit, forward, pos)
				return
		&"PASS_SLASH":
			direction = rider.pass_heading
			_request_slash(unit, rider)
			_slashed_in_order = true
			var pass_at: Vector3 = rider.pass_at
			if (pos.x - pass_at.x) * direction.x + (pos.z - pass_at.z) * direction.z >= _free_flank:
				rider.ai_phase = &"DISENGAGE"
				rider.exit_at = pos + direction * _free_disengage
		&"DISENGAGE":
			direction = rider.pass_heading
			var exit_at: Vector3 = rider.exit_at
			if (exit_at.x - pos.x) * direction.x + (exit_at.z - pos.z) * direction.z <= formation.arrival_radius:
				rider.ai_phase = &"REFORM_TURN"
				rider.turn_heading = direction.rotated(Vector3.UP, _free_turn_angle * float(rider.flank_side))
		&"REFORM_TURN":
			direction = rider.turn_heading
			speed = _run_speed
			if forward.angle_to(direction) <= _free_turn_finish:
				rider.ai_phase = &"APPROACH"
				rider.scan_at = -INF
	var hero_pos: Vector3 = host.hero.position
	var hdx := hero_pos.x - pos.x
	var hdz := hero_pos.z - pos.z
	if hdx * hdx + hdz * hdz > _free_radius_sq and pos.distance_squared_to(_center) > _free_radius_sq:
		direction = Vector3(hdx, 0.0, hdz).normalized()
		rider.ai_phase = &"APPROACH"
	_cmd_heading = _avoid_obstacles(unit, direction)
	_cmd_speed = speed


func _compute_idle_free(unit: Unit, forward: Vector3, pos: Vector3) -> void:
	var hero_pos: Vector3 = host.hero.position
	var hdx := hero_pos.x - pos.x
	var hdz := hero_pos.z - pos.z
	if hdx * hdx + hdz * hdz > _free_radius_sq and pos.distance_squared_to(_center) > _free_radius_sq:
		_cmd_heading = _avoid_obstacles(unit, Vector3(hdx, 0.0, hdz).normalized())
		_cmd_speed = _run_speed
		_cmd_braking = false
		return
	var repel := _idle_repulsion(unit, pos)
	if repel.length_squared() > 0.0004:
		var repel_dir := repel.normalized()
		var away := _avoid_obstacles(unit, repel_dir)
		if away.dot(repel_dir) > 0.1:
			var align := forward.dot(away)
			_cmd_heading = away
			if align > 0.25:
				_cmd_speed = _free_idle_speed * clampf(repel.length(), 0.4, 1.0) * clampf((align - 0.25) / 0.75, 0.0, 1.0)
				_cmd_braking = false
			else:
				_cmd_speed = 0.0
				_cmd_braking = true
			return
	_cmd_heading = forward
	_cmd_speed = 0.0
	_cmd_braking = true


func _idle_repulsion(unit: Unit, pos: Vector3) -> Vector3:
	var ux := pos.x
	var uz := pos.z
	var my_idx: int = _ally_indices[_ally_slot[unit]] if _ally_slot.has(unit) else unit.get_index()
	var repel := Vector3.ZERO
	var count := _ally_list.size()
	for i in count:
		if _ally_list[i] == unit:
			continue
		var op := _ally_positions[i]
		var dx := ux - op.x
		var dz := uz - op.z
		var squared := dx * dx + dz * dz
		if squared >= _free_idle_spacing_sq:
			continue
		if squared < 0.0001:
			var angle := float(my_idx) * 2.3999632
			repel += Vector3(cos(angle), 0.0, sin(angle))
		else:
			var dist := sqrt(squared)
			var weight := 1.0 - dist / _free_idle_spacing
			repel += Vector3(dx / dist, 0.0, dz / dist) * weight
	return repel


func pick_charge_target(unit: Unit, radius: float, assignments: Dictionary = {}, candidates: Array[Unit] = []) -> Unit:
	var target: Unit
	var score := INF
	var radius_sq := radius * radius
	var engaged_cost := float(free.engaged_cost)
	var wounded_bias := float(free.wounded_bias)
	var ranged_bias := float(free.ranged_bias)
	var exposed_bias := float(free.exposed_bias)
	var brace_bias := float(free.brace_bias)
	var pos := unit.position
	var list := threats if candidates.is_empty() else candidates
	var use_cache := candidates.is_empty() and _enemy_positions.size() == list.size()
	for i in list.size():
		var enemy := list[i]
		if enemy.health <= 0:
			continue
		var ep := _enemy_positions[i] if use_cache else enemy.position
		var dx := ep.x - pos.x
		var dz := ep.z - pos.z
		var dist_sq := dx * dx + dz * dz
		if dist_sq > radius_sq:
			continue
		var dist := sqrt(dist_sq)
		var offset := Vector3(dx, 0.0, dz)
		var direction := offset / dist if dist > 0.0001 else Vector3.FORWARD
		var cost := dist + float(assignments.get(enemy, 0)) * engaged_cost
		cost -= wounded_bias * (1.0 - float(enemy.health) / maxf(enemy.max_health, 1.0))
		if enemy.profile.get("ranged", enemy.profile.has("muzzle")):
			cost -= ranged_bias
		if not enemy.presents_shot_shield(direction) and not enemy.presents_melee_shield(direction):
			cost -= exposed_bias
		if enemy.spear_braced and enemy.brace_faces(-offset, direction, _brace_cos):
			cost += brace_bias
		if cost < score:
			target = enemy
			score = cost
	return target


func _pick_raiding_target(unit: Unit, rider: Dictionary) -> void:
	rider.scan_at = host.clock + _free_scan_interval + fposmod(unit.clock, 0.07)
	var old := unit.ai_target
	if is_instance_valid(old):
		_assignments[old] = int(_assignments.get(old, 1)) - 1
	var target: Unit
	var score := INF
	var engaged_cost := float(free.engaged_cost)
	var wounded_bias := float(free.wounded_bias)
	var ranged_bias := float(free.ranged_bias)
	var exposed_bias := float(free.exposed_bias)
	var brace_bias := float(free.brace_bias)
	var hero_pos: Vector3 = host.hero.position
	var pos := unit.position
	var count := threats.size()
	var use_cache := _enemy_positions.size() == count
	for i in count:
		var enemy := threats[i]
		if enemy.health <= 0:
			continue
		var ep := _enemy_positions[i] if use_cache else enemy.position
		if minf(ep.distance_squared_to(_center), ep.distance_squared_to(hero_pos)) > _free_radius_sq:
			continue
		var attackers := int(_assignments.get(enemy, 0))
		if attackers >= host.MAX_ATTACKERS:
			continue
		var offset := Vector3(ep.x - pos.x, 0.0, ep.z - pos.z)
		var dist := offset.length()
		var direction := offset / dist if dist > 0.0001 else Vector3.FORWARD
		var cost := dist + attackers * engaged_cost
		cost -= wounded_bias * (1.0 - float(enemy.health) / maxf(enemy.max_health, 1.0))
		if enemy.profile.get("ranged", enemy.profile.has("muzzle")):
			cost -= ranged_bias
		if not enemy.presents_shot_shield(direction) and not enemy.presents_melee_shield(direction):
			cost -= exposed_bias
		if enemy.spear_braced and enemy.brace_faces(-offset, direction, _brace_cos):
			cost += brace_bias
		if cost < score:
			target = enemy
			score = cost
	unit.ai_target = target
	if target:
		_assignments[target] = int(_assignments.get(target, 0)) + 1
		if target != old or not rider.has("flank_side"):
			var side := (pos - target.position).dot(target.basis.x)
			rider.flank_side = signf(side) if absf(side) > 0.05 else (1.0 if unit.get_index() % 2 == 0 else -1.0)


func _escape_heading(unit: Unit) -> Vector3:
	var forward := unit.basis.z
	var pos := unit.position
	var best := forward
	var fewest := INF
	var count := threats.size()
	var use_cache := _enemy_positions.size() == count
	for i in 8:
		var direction := forward.rotated(Vector3.UP, i * TAU / 8.0)
		var point := pos + direction * _free_lookahead
		var density := forward.angle_to(direction) * 0.12
		for j in count:
			var ep := _enemy_positions[j] if use_cache else threats[j].position
			density += 1.0 / maxf(point.distance_squared_to(ep), 0.25)
		if density < fewest:
			fewest = density
			best = direction
	return best


func _avoid_obstacles(unit: Unit, direction: Vector3, avoid_edge := true) -> Vector3:
	if direction.is_zero_approx():
		direction = unit.basis.z
	var pos := unit.position
	var ux := pos.x
	var uz := pos.z
	var distance := _free_lookahead
	if avoid_edge:
		var edge := Stage.FIELD_LIMIT - distance
		var nx := ux + direction.x * distance
		var nz := uz + direction.z * distance
		if nx < -edge or nx > edge or nz < -edge or nz > edge:
			var ix := clampf(nx, -edge, edge) - ux
			var iz := clampf(nz, -edge, edge) - uz
			direction = Vector3(ix + direction.x * distance * 0.35, 0.0, iz + direction.z * distance * 0.35).normalized()
	for rock: Vector3 in host.stage.obstacles:
		var dx := rock.x - ux
		var dz := rock.z - uz
		var along := dx * direction.x + dz * direction.z
		if along < 0.0 or along > distance:
			continue
		var lat_x := direction.z
		var lat_z := -direction.x
		var side := dx * lat_x + dz * lat_z
		if absf(side) < _rock_clearance:
			var away := -signf(side) if absf(side) > 0.01 else 1.0
			var w := away * (1.0 - absf(side) / _rock_clearance)
			direction = Vector3(direction.x + lat_x * w, 0.0, direction.z + lat_z * w).normalized()
	return direction
