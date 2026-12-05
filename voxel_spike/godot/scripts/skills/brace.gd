extends "res://scripts/skills/regiment_skill.gd"

const Melee = preload("res://scripts/regiments/melee_regiment.gd")
const CombatControl = preload("res://scripts/control.gd")

var weight := 0.0
var starting_weight := 0.0
var command := Formation.State.HOLD
var deferred := Callable()
var repel_hits := 0
var last_repel_speed := 0.0
var last_repel_at := Vector3.ZERO
var hit_geometry: PackedFloat64Array


func setup(regiment: RefCounted, data: Dictionary) -> void:
	super.setup(regiment, data)
	hit_geometry = PackedFloat64Array([cos(params.half_angle),
		params.reach * params.reach, params.tip_reach * params.tip_reach])


func melee_hooks() -> Array[MeleeHook]:
	return [MeleeHook.RESET, MeleeHook.POSE, MeleeHook.INTERCEPT, MeleeHook.GEOMETRY]


func melee_command_state(_state: Formation.State) -> Formation.State:
	return command


func melee_defer_order(action: Callable) -> bool:
	rise(action)
	return true


func melee_on_unformed(_command: Formation.State) -> void:
	reset()


func melee_locks_slots() -> bool:
	return true


func melee_orders_slot(_unit: Unit) -> bool:
	return true


func melee_hit_geometry(_unit: Unit) -> PackedFloat64Array:
	return hit_geometry


func melee_pose(unit: Unit, delta: float) -> bool:
	var planted := phase == &"braced" and not unit.spear_braced
	unit.spear_brace_weight = weight
	unit.spear_braced = phase == &"braced"
	if phase == &"":
		return false
	unit.pose_phase = &"BRACE"
	var direction: Vector3 = formation.assigned_directions.get(unit, formation.heading)
	if planted:
		unit.rotation.y = atan2(direction.x, direction.z)
	elif not unit.spear_braced and unit.can_move() and unit.basis.z.dot(direction) < 0.999999:
		unit.face_direction(direction, delta, params.turn_rate)
	return true


func can_start() -> String:
	return "Brace %.1fs" % remaining if phase == &"" and remaining > 0.000001 else ""


func start(_target := {}) -> void:
	var regiment := owner() as Melee
	if phase != &"":
		rise(Callable())
	else:
		regiment.after_standing(_begin.bind(regiment._hero_heading()))


func rise(action: Callable) -> void:
	if phase != &"rising":
		enter(&"rising")
		starting_weight = weight
	deferred = action


func status_text() -> String:
	var label: String = {&"lowering": "Lowering", &"braced": "Braced", &"rising": "Rising"}.get(phase, "Ready")
	return label + (" %.1fs" % remaining if remaining > 0.0 else "")


func _begin(body_heading: Vector3) -> void:
	command = formation.state
	formation.adopt_follow(host.hero.position, host.hero.basis, body_heading, host.raw_clock)
	formation.adopt_free(host.raw_clock)
	(owner() as Melee).cancel_attacks()
	_place_brace_shields()
	enter(&"lowering")
	weight = 0.0
	remaining = params.cooldown


func step(_delta: float) -> void:
	match phase:
		&"lowering":
			weight = smoothstep(0.0, params.enter, phase_age)
			if phase_age + 0.000001 >= float(params.enter):
				enter(&"braced")
				weight = 1.0
		&"rising":
			weight = starting_weight * (1.0 - smoothstep(0.0, params.exit, phase_age))
			if phase_age + 0.000001 >= float(params.exit):
				finish()
				weight = 0.0
				if command in [Formation.State.FOLLOW, Formation.State.FREE]:
					formation.set_unformed(command)
				var ready := deferred
				deferred = Callable()
				if ready.is_valid():
					ready.call()


func reset() -> void:
	finish()
	weight = 0.0
	deferred = Callable()


func _place_brace_shields() -> void:
	var is_ring := command != Formation.State.FREE and formation.shape == Formation.Shape.RING
	var outer_count := roundi(formation.assigned.size() * float(params.outer_slots) / Formation.CAPACITY)
	for soldier: Unit in formation.assigned:
		soldier.spear_brace_shield_width = params.ring_width if is_ring else 1.0
		soldier.spear_brace_inner_lane = INF
		var slot: Vector3 = formation.assigned[soldier]
		if not is_ring or slot.distance_squared_to(formation.center) > float(params.inner_slot_squared):
			continue
		# Center the shaft on a gap at the outer rank, keeping its heading radial.
		var gap_radius: float = params.gap_radius
		var forward: Vector3 = formation.assigned_directions[soldier]
		var across := Vector3.UP.cross(forward)
		var projected := soldier.position - formation.center + forward * (gap_radius - Formation.INNER_RADIUS) - across * float(params.gap_side)
		var spacing := TAU / outer_count
		var gap := (floorf(formation.heading.signed_angle_to(projected, Vector3.UP) / spacing) + 0.5) * spacing
		var gap_at := formation.center + formation.heading.rotated(Vector3.UP, gap) * gap_radius
		soldier.spear_brace_inner_lane = clampf((gap_at - soldier.position).dot(across) + float(params.lane_bias), params.lane_min, params.lane_max)


func melee_intercepts() -> bool:
	return phase == &"braced"


func melee_intercept(enemy: Unit, movement: Vector3, delta: float) -> Vector3:
	if phase != &"braced" or enemy.team >= 0 or not enemy.can_move():
		return movement
	var flat := Vector3(movement.x, 0.0, movement.z)
	var threshold := (float(params.repel_speed) - 0.000001) * delta
	if flat.length_squared() < threshold * threshold:
		return movement
	var first := INF
	for soldier: Unit in formation.assigned:
		if soldier.health <= 0 or not soldier.can_move() or soldier.position.distance_squared_to(enemy.position) > float(params.scan_squared):
			continue
		if flat.dot(soldier.basis.z) >= 0.0:
			continue
		first = minf(first, Melee.enter_radius(enemy.position, flat, soldier.weapon_tip(), params.repel_reach))
	if first == INF:
		return movement
	var stop := flat * first
	last_repel_at = enemy.position + stop
	last_repel_speed = flat.length() / delta
	if enemy.damage(params.repel_damage, flat.normalized(), CombatControl.State.STAGGER, 0.0, CombatControl.STUN_DEFAULT, false, 0.0) > 0:
		repel_hits += 1
	enemy.recoil = Vector3.ZERO
	return stop
