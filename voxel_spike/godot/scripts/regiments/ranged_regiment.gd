extends "res://scripts/regiment_behavior.gd"

const CombatControl = preload("res://scripts/control.gd")
const Projectiles = preload("res://scripts/systems/projectiles.gd")
const UnitData = preload("res://scripts/data/units.gd")
const SHOT_RECOIL_TIME := 0.06
const STAGGER_MASK := 0xffffffff
const STAGGER_STRIDE := 2654435761
const STAGGER_DIVISOR := 4294967296.0
const SHOT_EPSILON := 0.000001

signal normal_fired(shooter: Unit, target: Unit, at: float, kind: StringName)

signal normal_schedule_sampled(gunner_index: int, at: float, due: float, nominal: float,
		scheduled: float, skipped: int, burst_end: bool)

class Gunner:
	var index: int
	var blocked_target := false
	var target: Unit
	var aim := Vector3.BACK
	var burst: Projectiles.Burst
	var shots_left := 0
	var next_shot_at := 0.0
	var club_at := 0.0
	var free_approaching := false
	var cadence_factor := 1.0
	var stagger_state := 0
	var first_phase := 0.0
	var phase_ready_at := 0.0
	var engagement_epoch := -1
	var target_retry_at := -INF

var cancelled_bursts: Dictionary = {}
var fired_this_round := 0
var projectiles: Projectiles
var gunners := {}
var retreat_ready_at := 0.0
var next_retreat_scan_at := 0.0
var retreat_goals := {}
var follow_offset := Vector3.ZERO
var random := RandomNumberGenerator.new()
var reload_by_shape := {}
var measure_projectiles := false
var projectile_usecs := 0
var projectile_steps := 0
var track_partial_round := false
var ammo_arrows := 0
var _arc_attack := false
var _arc_spec: Dictionary
var _previous_targets: Dictionary = {}
var target_claims: Dictionary = {}
var engagement_epoch := -1
var target_usecs := 0
var target_steps := 0
var auto_fire_not_before := -INF:
	set(value):
		if value > auto_fire_not_before:
			_phase_pending = true
		auto_fire_not_before = value
var _phase_pending := true
var _last_order := -1
var _stagger_seed := 0
var _phase_spread := 0.0
var _cadence_spread := 0.0
var _shot_jitter := 0.0
var _spread_cost := 0.0


func setup(arena: Node3D, unit_definition: Dictionary) -> void:
	super.setup(arena, unit_definition)
	ammo_max = attack.ammo
	ammo = ammo_max
	track_partial_round = bool(attack.get("track_partial_round", false))
	ammo_arrows = ammo_max * int(definition.count)
	_arc_attack = attack.get("aim_mode", &"direct") == &"arc"
	if _arc_attack:
		_arc_spec = UnitData.PROJECTILES[attack.projectile]
	for shape_name in attack.reload_by_shape:
		reload_by_shape[Formation.Shape[shape_name]] = attack.reload_by_shape[shape_name]
	random.seed = 104
	projectiles = Projectiles.new()
	projectiles.name = "Projectiles"
	projectiles.area_factor = host.area_damage_factor
	host.add_child(projectiles)
	projectiles.sprint_interrupted.connect(host._interrupt_pinned_sprint)
	reset_gunners()


func reset_gunners() -> void:
	_stagger_seed = int(attack.get("stagger_seed", 0))
	_phase_spread = float(attack.get("first_shot_spread", 0.0))
	_cadence_spread = float(attack.get("cadence_spread", 0.0))
	_shot_jitter = float(attack.get("shot_jitter", 0.0))
	_spread_cost = float(attack.get("target_spread_cost", 0.0))
	engagement_epoch = -1
	_phase_pending = true
	_last_order = formation.order_number
	target_claims.clear()
	_previous_targets.clear()
	gunners.clear()
	cancelled_bursts.clear()
	var order := _stagger_order(host.allies.size(), 0)
	for i in host.allies.size():
		var unit: Unit = host.allies[i]
		var gunner := Gunner.new()
		gunner.index = i
		gunner.stagger_state = _next_stagger((_stagger_seed + STAGGER_STRIDE * (i + 1)) & STAGGER_MASK)
		gunner.cadence_factor = lerpf(1.0 - _cadence_spread, 1.0 + _cadence_spread,
			(order[i] + 0.5) / order.size())
		gunners[unit] = gunner


static func _next_stagger(state: int) -> int:
	return (1664525 * state + 1013904223) & STAGGER_MASK


func _begin_engagement() -> void:
	_phase_pending = false
	engagement_epoch += 1
	var living: Array[Gunner] = []
	for unit: Unit in gunners:
		var gunner: Gunner = gunners[unit]
		if unit.health > 0:
			living.append(gunner)
		gunner.engagement_epoch = -1
		gunner.target_retry_at = -INF
		if gunner.shots_left == 0:
			_claim(gunner, null)
	var order := _stagger_order(living.size(), engagement_epoch)
	var state := _stagger_epoch_seed(engagement_epoch)
	for i in range(living.size() - 1):
		state = _next_stagger(state)
	var window := shoot_reload() * _phase_spread
	for i in living.size():
		state = _next_stagger(state)
		living[i].first_phase = window * (order[i] + 0.25 + 0.5 * float(state) / STAGGER_DIVISOR) / living.size()


func _stagger_epoch_seed(epoch: int) -> int:
	return (_stagger_seed + 1013904223 + STAGGER_STRIDE * epoch) & STAGGER_MASK


func _stagger_order(count: int, epoch: int) -> Array[int]:
	var order: Array[int] = []
	for i in count:
		order.append(i)
	var state := _stagger_epoch_seed(epoch)
	for i in range(count - 1, 0, -1):
		state = _next_stagger(state)
		var other := floori(float(state) / STAGGER_DIVISOR * (i + 1))
		var saved := order[i]
		order[i] = order[other]
		order[other] = saved
	return order


func _claim(gunner: Gunner, target: Unit) -> void:
	if gunner.target == target:
		return
	if is_instance_valid(gunner.target):
		var remaining := int(target_claims.get(gunner.target, 0)) - 1
		if remaining > 0:
			target_claims[gunner.target] = remaining
		else:
			target_claims.erase(gunner.target)
	gunner.target = target
	if target != null:
		target_claims[target] = int(target_claims.get(target, 0)) + 1


func _valid_target(unit: Unit, target: Unit, forward: Vector3) -> bool:
	if not is_instance_valid(target) or target.health <= 0 or target.team == 0 or target.team == unit.team:
		return false
	var offset := _horizontal(target.position - unit.position)
	var distance := offset.length_squared()
	return distance <= float(attack.reach) ** 2 + SHOT_EPSILON and _in_sector(offset, distance, forward, float(attack.angle_cos))


func _select_target(unit: Unit, gunner: Gunner, forward: Vector3) -> Unit:
	var started := Time.get_ticks_usec() if measure_projectiles else 0
	var reach_squared := float(attack.reach) ** 2 + SHOT_EPSILON
	var cosine := float(attack.angle_cos)
	var origin := unit.position
	var best := INF
	var selected: Unit
	for enemy: Unit in host.ready_enemy_list:
		if enemy.health <= 0 or enemy.team == 0 or enemy.team == unit.team:
			continue
		var offset := _horizontal(enemy.position - origin)
		var distance := offset.length_squared()
		if distance > reach_squared or not _in_sector(offset, distance, forward, cosine):
			continue
		var other := int(target_claims.get(enemy, 0)) - int(gunner.target == enemy)
		var score := sqrt(distance) + _spread_cost * other
		if score < best:
			best = score
			selected = enemy
	if measure_projectiles:
		target_usecs += Time.get_ticks_usec() - started
	return selected


func prepare_units() -> void:
	if _last_order != formation.order_number:
		_last_order = formation.order_number
		_phase_pending = true
		for gunner: Gunner in gunners.values():
			_cancel_burst(gunner, &"formation_order")
			gunner.target_retry_at = -INF
	if active_skill:
		return
	if measure_projectiles:
		target_steps += 1
	var forward := current_heading()
	for unit: Unit in gunners:
		var gunner: Gunner = gunners[unit]
		var target := gunner.target
		if unit.health <= 0:
			_cancel_burst(gunner, &"shooter_dead")
			_claim(gunner, null)
		elif is_instance_valid(target) and target.health > 0 and not _valid_target(unit, target, forward):
			if gunner.blocked_target:
				_cancel_burst(gunner, &"outside_sector")
				_claim(gunner, null)
			gunner.blocked_target = true
		else:
			gunner.blocked_target = false
			if gunner.shots_left == 0 and (not is_instance_valid(target) or target.health <= 0):
				_claim(gunner, null)


func _reload_base(reload: float) -> float:
	var tick := 1.0 / Engine.physics_ticks_per_second
	return tick * ceilf((reload - SHOT_EPSILON) / tick)


func _next_reload_factor(gunner: Gunner) -> float:
	gunner.stagger_state = _next_stagger(gunner.stagger_state)
	var jitter := lerpf(1.0 - _shot_jitter, 1.0 + _shot_jitter, float(gunner.stagger_state) / STAGGER_DIVISOR)
	return gunner.cadence_factor * jitter


func _cancel_burst(gunner: Gunner, reason: StringName) -> void:
	if gunner.shots_left == 0:
		return
	cancelled_bursts[reason] = int(cancelled_bursts.get(reason, 0)) + 1
	gunner.shots_left = 0
	gunner.burst = null
	gunner.next_shot_at = host.clock + _reload_base(shoot_reload()) * _next_reload_factor(gunner)


func _shot_deadline(gunner: Gunner) -> float:
	return maxf(gunner.next_shot_at, gunner.phase_ready_at) if gunner.shots_left == 0 else gunner.next_shot_at


func _commit_shot(unit: Unit, gunner: Gunner, target: Unit, kind: StringName, due: float) -> void:
	var burst_end := gunner.shots_left == 0
	var nominal := float(attack.interval)
	var scheduled := nominal
	if burst_end:
		var reload := shoot_reload()
		var factor := _next_reload_factor(gunner)
		nominal = reload * factor
		scheduled = _reload_base(reload) * factor
	var skipped := 0
	var next := due + scheduled
	if scheduled > 0.0 and next <= host.clock:
		skipped = floori((host.clock - next) / scheduled) + 1
		next += skipped * scheduled
	gunner.next_shot_at = next
	if normal_schedule_sampled.has_connections():
		normal_schedule_sampled.emit(gunner.index, host.clock, due, nominal, scheduled, skipped, burst_end)
	normal_fired.emit(unit, target, host.clock, kind)


func _spend_normal_round() -> void:
	fired_this_round += 1
	if fired_this_round == int(definition.count):
		fired_this_round = 0
		ammo -= 1


func can_spend_volley(cost: int) -> bool:
	return ammo_arrows >= cost * int(definition.count) if track_partial_round else ammo >= cost


func spend_arrows(count: int) -> void:
	ammo_arrows -= count
	ammo = ceili(float(ammo_arrows) / int(definition.count))


func begin_volley(cost: int) -> void:
	_phase_pending = true
	if track_partial_round:
		spend_arrows(cost * int(definition.count))
	else:
		ammo -= cost
	for unit: Unit in gunners:
		var gunner: Gunner = gunners[unit]
		_cancel_burst(gunner, &"skill")
		gunner.target_retry_at = -INF
		_claim(gunner, null)
		if unit.action == Unit.Action.ATTACK:
			unit.action = Unit.Action.IDLE


func advance(delta: float) -> void:
	super.advance(delta)
	if active_skill == null or active_skill.movement_factor() > 0.0:
		_update_movement()


func step_projectiles(delta: float, at: float, targets: Array[Unit]) -> void:
	if measure_projectiles:
		var started := Time.get_ticks_usec()
		projectiles.step(delta, at, targets)
		projectile_usecs += Time.get_ticks_usec() - started
		projectile_steps += 1
	else:
		projectiles.step(delta, at, targets)
	if not projectiles.hazards.active_zones.is_empty():
		projectiles.hazards.step(at, targets, host.motion_positions, projectiles.area_factor)
	if _arc_attack:
		_previous_targets.clear()
		for enemy: Unit in host.ready_enemy_list:
			if host.motion_indices.has(enemy):
				_previous_targets[enemy] = host.motion_positions[host.motion_indices[enemy]]


func shoot_reload() -> float:
	if formation.state in [Formation.State.HOLD, Formation.State.MARCH]:
		return reload_by_shape.get(formation.shape, attack.reload)
	return attack.reload


func movement_speed() -> float:
	return float(definition.speed) * (active_skill.movement_factor() if active_skill else 1.0)


func muzzle(unit: Unit) -> Vector3:
	return unit.pose_weapon.to_global(unit.profile.get("muzzle", Vector3.ZERO))


func fire(unit: Unit, origin: Vector3, direction: Vector3, kind: StringName, damage: int, reach: float,
		burst: Projectiles.Burst = null, landing := Vector3.INF,
		cast: Projectiles.Cast = null, max_pitch: float = PI * 0.5) -> bool:
	var fired := projectiles.fire(origin, direction, kind, unit.team, damage, reach, burst, landing, cast, max_pitch)
	if fired:
		unit.fired_projectile(host.clock)
	return fired


func step_unit(unit: Unit, delta: float) -> void:
	if unit.health <= 0:
		retreat_goals.erase(unit)
		unit.advance(delta, 0.0)
		return
	var velocity := Vector3.ZERO
	var forward := current_heading()
	var gunner: Gunner = gunners[unit]
	if active_skill:
		active_skill.pose_unit(unit, delta)
	elif unit.pose_phase != &"" and (not _arc_attack or unit.shot_recoil_age + 0.000001 >= SHOT_RECOIL_TIME):
		clear_pose(unit)
	if unit.can_move() and unit.action != Unit.Action.ATTACK:
		if active_skill == null or active_skill.movement_factor() > 0.0:
			velocity = _movement_for(unit, delta)
			if gunner.shots_left > 0:
				velocity = velocity.limit_length(attack.move_limit)
		if active_skill:
			if active_skill.movement_factor() > 0.0:
				unit.face_direction(forward, delta, 18.0)
		elif unit.can_act():
			_try_basic(unit, gunner, forward, velocity.length(), delta)
	host._move_unit(unit, velocity, delta)
	unit.advance(delta, unit.move_speed)


static func clear_pose(unit: Unit) -> void:
	unit.pose_phase = &""
	unit.pose_phase_age = 0.0
	unit.aim_yaw = 0.0
	unit.aim_pitch = 0.0
	unit.windup_weight = 0.0
	unit.magazine_out = 0.0
	unit.reload_side = 0.0
	unit.reload_reach = 0.0
	unit.kneel_weight = 0.0


func set_unformed(command: Formation.State) -> void:
	_phase_pending = true
	if command == Formation.State.FOLLOW and active_skill:
		var explicit: Array = active_skill.params.get("interrupt_by", [])
		if &"c" in explicit:
			interrupt_skill(&"c")
	heading = current_heading()
	super.set_unformed(command)
	retreat_goals.clear()
	follow_offset = Vector3.ZERO
	for gunner: Gunner in gunners.values():
		_cancel_burst(gunner, &"unformed_order")
		gunner.free_approaching = false
		gunner.target_retry_at = -INF


func current_heading() -> Vector3:
	match formation.state:
		Formation.State.FOLLOW:
			return _hero_heading()
		Formation.State.FREE:
			return heading
		_:
			return formation.heading


func _update_movement() -> void:
	if formation.living_count == 0:
		return
	if ammo > 0 and host.clock + 0.000001 >= maxf(retreat_ready_at, next_retreat_scan_at):
		next_retreat_scan_at = host.clock + 0.10
		var away := _retreat_direction()
		if not away.is_zero_approx():
			_retreat(away * float(attack.retreat_distance))
	if formation.state == Formation.State.FREE and ammo > 0 and retreat_goals.is_empty():
		var center := free_center()
		var nearest := nearest(center, host.enemies)
		if nearest:
			var offset := _horizontal(nearest.position - center)
			if offset.length_squared() > 0.000001:
				heading = offset.normalized()


func _retreat_direction() -> Vector3:
	var low := Vector3.INF
	var high := -Vector3.INF
	for soldier: Unit in host.allies:
		if soldier.health > 0:
			low = low.min(soldier.position)
			high = high.max(soldier.position)
	var edge := Vector3(float(attack.melee_reach), 1.0, float(attack.melee_reach))
	var bounds := AABB(low - edge, high - low + edge * 2.0)
	var best := float(attack.melee_reach) ** 2
	var away := Vector3.ZERO
	for enemy: Unit in host.enemies:
		if enemy.health <= 0 or not bounds.has_point(enemy.position):
			continue
		for soldier: Unit in host.allies:
			if not soldier.can_move():
				continue
			var offset := _horizontal(soldier.position - enemy.position)
			var distance := offset.length_squared()
			if distance < best:
				best = distance
				away = offset.normalized() if distance > 0.000001 else -current_heading()
	return away


func _retreat(offset: Vector3) -> void:
	retreat_ready_at = host.clock + float(attack.retreat_cooldown)
	if formation.state == Formation.State.FOLLOW:
		var leader: Unit = host.hero
		follow_offset += leader.basis.inverse() * offset
	elif formation.state == Formation.State.FREE:
		for soldier: Unit in host.allies:
			if soldier.health > 0:
				retreat_goals[soldier] = soldier.position + offset
	else:
		formation.translate_slots(offset)
		formation.state = Formation.State.MARCH


func _movement_for(unit: Unit, delta: float) -> Vector3:
	var speed := movement_speed()
	if formation.assigned.has(unit):
		var slot: Vector3 = formation.assigned[unit]
		if slot.distance_squared_to(unit.position) <= Formation.SLOT_EPSILON * Formation.SLOT_EPSILON:
			return Vector3.ZERO
		return formation.slot_velocity(unit, speed, delta)
	if formation.state == Formation.State.FREE:
		if retreat_goals.has(unit):
			var goal: Vector3 = retreat_goals[unit]
			var offset := _horizontal(goal - unit.position)
			if offset.length_squared() <= Formation.SLOT_EPSILON * Formation.SLOT_EPSILON:
				retreat_goals.erase(unit)
			return offset.limit_length(minf(speed, float(attack.move_limit)) * delta) / delta
		if ammo <= 0:
			return Vector3.ZERO
		var gunner: Gunner = gunners[unit]
		var foe := nearest(unit.position, host.ready_enemy_list)
		if foe == null:
			gunner.free_approaching = false
			return Vector3.ZERO
		var toward := _horizontal(foe.position - unit.position)
		var distance := toward.length()
		gunner.free_approaching = distance > float(attack.reach) or (gunner.free_approaching and distance > float(attack.free_stop) + 0.001)
		if gunner.free_approaching:
			return toward.normalized() * minf(speed, (distance - float(attack.free_stop)) / delta)
		return Vector3.ZERO
	var leader: Unit = host.hero
	var home := leader.position + leader.basis * (unit.formation + follow_offset)
	var offset := _horizontal(home - unit.position)
	if offset.length_squared() <= Formation.SLOT_EPSILON * Formation.SLOT_EPSILON:
		return Vector3.ZERO
	var limit := speed
	if host.follow_speed > 0.01 and host.follow_speed <= float(attack.move_limit):
		limit = minf(limit, float(attack.move_limit))
	return offset.limit_length(limit * delta) / delta


func _try_basic(unit: Unit, gunner: Gunner, forward: Vector3, speed: float, delta: float) -> void:
	if speed > float(attack.move_limit) + SHOT_EPSILON:
		if gunner.shots_left == 0:
			_claim(gunner, null)

		if formation.state == Formation.State.FOLLOW:
			var leader: Unit = host.hero
			unit.face_direction(leader.position + leader.basis * (unit.formation + follow_offset) - unit.position, delta, 15.0)
		elif formation.state == Formation.State.FREE:
			unit.face_direction(forward, delta)
		return
	if ammo <= 0 and gunner.shots_left == 0:
		var close := nearest(unit.position, host.ready_enemy_list, float(attack.melee_reach))
		if close != null:
			var direction := _horizontal(close.position - unit.position).normalized()
			unit.face_direction(direction, delta, 32.0)
			if host.clock + 0.000001 >= gunner.club_at:
				unit.ai_target = close
				unit.request_attack()
				gunner.club_at = host.clock + float(attack.melee_interval)
		else:
			unit.face_direction(forward, delta, 13.0)
		return
	if gunner.blocked_target or unit.last_shot_at == host.clock:
		return
	if gunner.shots_left == 0 and not _prepare_shot(unit, gunner, forward, delta):
		return
	var due := _shot_deadline(gunner)
	if host.clock + SHOT_EPSILON < due:
		return
	if _arc_attack:
		_try_arc(unit, gunner, delta, due)
		return
	var target := gunner.target
	if target != null and target.health > 0:
		var aim := _horizontal(target.position - unit.position)
		if aim.length_squared() > SHOT_EPSILON and _in_sector(aim, aim.length_squared(), forward, float(attack.angle_cos)):
			gunner.aim = aim.normalized()
	if gunner.aim.dot(forward) + SHOT_EPSILON < float(attack.angle_cos):
		return
	unit.face_direction(gunner.aim, delta, 34.0)
	var origin := muzzle(unit)
	var aim := gunner.aim
	if target != null and target.health > 0:
		var offset := _horizontal(target.position - origin)
		if offset.dot(gunner.aim) > 0.0 and _in_sector(offset, offset.length_squared(), forward, float(attack.angle_cos)):
			aim = offset.normalized()
	var across := Vector3.UP.cross(aim)
	var scatter_state := random.state
	var scattered := (aim + across * random.randf_range(-float(attack.spread), float(attack.spread))).normalized()
	var kind: StringName = attack.projectile
	var first := gunner.shots_left == 0
	var burst := Projectiles.Burst.new() if first else gunner.burst
	if not fire(unit, origin, scattered, kind, attack.damage, attack.reach, burst):
		random.state = scatter_state
		return
	if first:
		gunner.burst = burst
		gunner.shots_left = int(attack.shots)
		_spend_normal_round()
	gunner.shots_left -= 1
	_commit_shot(unit, gunner, target, kind, due)


func _prepare_shot(unit: Unit, gunner: Gunner, forward: Vector3, delta: float) -> bool:
	if host.clock + SHOT_EPSILON < auto_fire_not_before:
		return false
	var fresh := _phase_pending or gunner.engagement_epoch != engagement_epoch
	var selected := false
	if gunner.target == null or fresh:
		if host.clock + SHOT_EPSILON < gunner.target_retry_at:
			return false
		var target := _select_target(unit, gunner, forward)
		if target == null:
			_claim(gunner, null)
			gunner.target_retry_at = host.clock + 0.10
			unit.face_direction(forward, delta, 13.0)
			return false
		if _phase_pending:
			_begin_engagement()
		_claim(gunner, target)
		gunner.engagement_epoch = engagement_epoch
		if fresh:
			gunner.phase_ready_at = host.clock + gunner.first_phase
		selected = true
	if host.clock + SHOT_EPSILON < maxf(gunner.next_shot_at, gunner.phase_ready_at):
		var toward := _horizontal(gunner.target.position - unit.position)
		unit.face_direction(toward, delta, 18.0)
		return false
	if not selected:
		_claim(gunner, _select_target(unit, gunner, forward))
		if gunner.target == null:
			gunner.target_retry_at = host.clock + 0.10
	return gunner.target != null


func _try_arc(unit: Unit, gunner: Gunner, delta: float, due: float) -> void:
	var reach := float(attack.reach)
	var target := gunner.target
	var offset := _horizontal(target.position - unit.position)
	if offset.length_squared() <= 0.000001:
		return
	unit.face_direction(offset, delta, 34.0)
	var center := unit.position.slide(Vector3.UP)
	var across := Vector3.UP.cross(offset.normalized())
	var scatter_state := random.state
	var aim := target.position.slide(Vector3.UP) + across * random.randf_range(-1.0, 1.0) * float(attack.spread) * offset.length()
	var previous: Vector3 = _previous_targets.get(target, target.position)
	var velocity := _horizontal(target.position - previous).limit_length(float(attack.get("lead_max_speed", INF)) * delta) / delta
	var limit := float(attack.get("max_pitch", PI * 0.5))
	var origin := muzzle(unit)
	var landing := aim
	unit.pose_phase = &"aimed_release"
	unit.windup_weight = 0.0
	for sample in 4:
		var flight := Projectiles.arc_flight_time(_horizontal(landing - origin).length(), _arc_spec)
		landing = center + (aim + velocity * flight - center).limit_length(reach)
		origin = _aim_arc_sample(unit, origin, landing, _arc_spec, limit)
	var travel := _horizontal(landing - origin)
	if fire(unit, origin, travel.normalized(), attack.projectile, attack.damage, travel.length(), null, landing, null, limit):
		if track_partial_round:
			spend_arrows(1)
		else:
			_spend_normal_round()
		var kind: StringName = attack.projectile
		_commit_shot(unit, gunner, target, kind, due)
	else:
		random.state = scatter_state
		clear_pose(unit)


func aim_arc(unit: Unit, landing: Vector3, spec: Dictionary, max_pitch: float = PI * 0.5) -> Vector3:
	unit.pose_phase = &"aimed_release"
	unit.windup_weight = 0.0
	var origin := muzzle(unit)
	for sample in 4:
		origin = _aim_arc_sample(unit, origin, landing, spec, max_pitch)
	return origin


func _aim_arc_sample(unit: Unit, origin: Vector3, landing: Vector3, spec: Dictionary, max_pitch: float) -> Vector3:
	var launch := Projectiles.launch_velocity(origin, landing, spec, max_pitch)
	var flat := _horizontal(launch)
	unit.aim_yaw = angle_difference(unit.rotation.y, atan2(flat.x, flat.z))
	unit.aim_pitch = clampf(atan2(launch.y, flat.length()), -max_pitch, max_pitch)
	unit.pose(0.0, 0.0)
	return muzzle(unit)


func strike(unit: Unit) -> void:
	var target := unit.ai_target as Unit
	if target == null or target.health <= 0:
		return
	var offset := _horizontal(target.position - unit.position)
	if offset.length_squared() <= float(attack.melee_reach) ** 2:
		target.damage(attack.melee_damage, offset, CombatControl.State.NONE)


func nearest(origin: Vector3, candidates: Array[Unit], reach := INF, forward := Vector3.ZERO, cosine := 0.0) -> Unit:
	var best := reach * reach + 0.000001
	var nearest: Unit
	for enemy in candidates:
		if enemy.health <= 0:
			continue
		var offset := _horizontal(enemy.position - origin)
		var square := offset.length_squared()
		if square < best and (forward == Vector3.ZERO or _in_sector(offset, square, forward, cosine)):
			best = square
			nearest = enemy
	return nearest
