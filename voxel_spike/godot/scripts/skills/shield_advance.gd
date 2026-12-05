extends "res://scripts/skills/regiment_skill.gd"

const Melee = preload("res://scripts/regiments/melee_regiment.gd")
const CombatControl = preload("res://scripts/control.gd")

var heading := Vector3.FORWARD
var center_velocity := Vector3.ZERO
var distance := 0.0
var moving := false
var processed := false
var front_depth := 0.0
var hits := 0
var end_gaps: Array[float] = []
var contacts := {}
var hit_at := {}


func melee_hooks() -> Array[MeleeHook]:
	return [MeleeHook.RESET, MeleeHook.CLEARANCE]


func melee_defer_order(_action: Callable) -> bool:
	stop()
	return false


func melee_on_unformed(_command: Formation.State) -> void:
	reset()


func melee_locks_slots() -> bool:
	return true


func melee_orders_slot(_unit: Unit) -> bool:
	return phase == &"advancing"


func melee_pose(unit: Unit, _delta: float) -> bool:
	if phase != &"advancing":
		return false
	unit.pose_phase = &"ADVANCE"
	return true


func melee_movement(unit: Unit, delta: float) -> Vector3:
	if phase == &"reforming":
		return formation.slot_velocity(unit, owner().definition.speed, delta)
	return velocity_for(unit, delta) if formation.assigned.has(unit) else Vector3.INF


func melee_after_move(soldier: Unit, from: Vector3, to: Vector3, _delta: float) -> void:
	if phase == &"advancing" and formation.assigned.has(soldier):
		sweep(soldier, from, to)


func can_start() -> String:
	return "Advance %.1fs" % remaining if phase == &"" and remaining > 0.000001 else ""


func start(_target := {}) -> void:
	var regiment := owner() as Melee
	if phase != &"":
		stop()
	else:
		regiment.after_standing(_begin.bind(regiment._hero_heading()))


func status_text() -> String:
	match phase:
		&"advancing":
			return "Advancing"
		&"reforming":
			return "Forming"
	return "%.1fs" % remaining if remaining > 0.0 else "Ready"


func reset() -> void:
	finish()
	moving = false
	center_velocity = Vector3.ZERO
	contacts.clear()
	hit_at.clear()


func step(delta: float) -> void:
	center_velocity = Vector3.ZERO
	moving = false
	processed = false
	match phase:
		&"reforming":
			if formation.state == Formation.State.HOLD:
				enter(&"advancing")
		&"advancing":
			processed = true
			if formation.assigned.is_empty():
				stop()
				return
			var step := formation.translate_slots(heading * minf(params.speed * delta, params.distance - distance))
			center_velocity = step / delta
			distance += step.dot(heading)
			moving = not step.is_zero_approx()
			front_depth = -INF
			for point: Vector3 in formation.assigned.values():
				front_depth = maxf(front_depth, point.dot(heading))


func _begin(body_heading: Vector3) -> void:
	var reform := formation.state == Formation.State.FREE
	if reform:
		var facing := Vector3.ZERO
		for soldier: Unit in host.allies:
			if soldier.health > 0:
				facing += soldier.basis.z
		facing = facing.slide(Vector3.UP)
		var forward := body_heading if facing.is_zero_approx() else facing.normalized()
		formation.order(formation.x_shape, (owner() as Melee).free_center(), forward, host.raw_clock)
	else:
		formation.adopt_follow(host.hero.position, host.hero.basis, body_heading, host.raw_clock)
	(owner() as Melee).cancel_attacks()
	heading = formation.heading
	enter(&"reforming" if reform else &"advancing")
	remaining = params.cooldown
	distance = 0.0
	hits = 0
	end_gaps.clear()
	hit_at.clear()
	contacts.clear()


func complete_step() -> void:
	if phase == &"advancing" and processed:
		var leading := _resolve_advance_contacts()
		if not moving or distance + 0.00001 >= float(params.distance):
			stop(leading)


func stop(front: float = -INF) -> void:
	if front == -INF and not contacts.is_empty():
		front = _resolve_advance_contacts()
	if front != -INF:
		for enemy: Unit in contacts:
			end_gaps.append(enemy.position.dot(heading) - front)
	finish()
	moving = false
	center_velocity = Vector3.ZERO
	contacts.clear()


func velocity_for(unit: Unit, delta: float) -> Vector3:
	if phase != &"advancing" or not unit.can_move():
		return Vector3.ZERO
	if unit.basis.z.dot(heading) < 0.999999:
		unit.face_direction(heading, delta, params.turn_rate)
	var error: Vector3 = formation.assigned[unit] - center_velocity * delta - unit.position
	return center_velocity + error.limit_length(unit.run_speed * delta) / delta


func sweep(soldier: Unit, from: Vector3, to: Vector3) -> void:
	if not moving or not soldier.can_move():
		return
	var slot: Vector3 = formation.assigned[soldier]
	if slot.dot(heading) < front_depth - float(params.front_rank_depth):
		return
	for enemy: Unit in host.enemies:
		if enemy.health <= 0 or host.clock + 0.000001 < float(hit_at.get(enemy, -INF)) + float(params.rehit):
			continue
		if Melee.enter_radius(from + heading * float(params.contact_forward), to - from, enemy.position, params.sweep_radius, true) == INF:
			continue
		hit_at[enemy] = host.clock
		var already_pushed := enemy.control_state == CombatControl.State.KNOCKBACK
		if enemy.damage(params.damage, heading, CombatControl.State.KNOCKBACK, 0.0,
				CombatControl.STUN_DEFAULT, false, params.knockback) > 0:
			if already_pushed and enemy.control_state == CombatControl.State.KNOCKBACK:
				enemy._set_push(heading, params.knockback, params.push_time)
			contacts[enemy] = soldier
			enemy.regiment_clear_until = enemy.clock + float(params.clear_time)
			hits += 1


func _resolve_advance_contacts() -> float:
	if contacts.is_empty():
		return -INF
	var across := Vector3.UP.cross(heading)
	var front := -INF
	var left := INF
	var right := -INF
	for soldier: Unit in formation.assigned:
		if soldier.health <= 0:
			continue
		front = maxf(front, soldier.position.dot(heading))
		var lateral := soldier.position.dot(across)
		left = minf(left, lateral)
		right = maxf(right, lateral)
	for enemy: Unit in contacts:
		var pusher: Unit = contacts[enemy]
		var lateral := enemy.position.dot(across)
		if lateral < left - float(params.contact_gap) or lateral > right + float(params.contact_gap):
			continue
		var overlap := pusher.position.dot(heading) + float(params.contact_gap) - enemy.position.dot(heading)
		if overlap > 0.0:
			enemy.position += heading * overlap
			host._contain(enemy)
	return front


func melee_pair_clearance(a: Unit, b: Unit) -> bool:
	if a.tight_formation and b.team < 0:
		return b.clock < b.regiment_clear_until or (moving and contacts.has(b))
	if b.tight_formation and a.team < 0:
		return a.clock < a.regiment_clear_until or (moving and contacts.has(a))
	return false
