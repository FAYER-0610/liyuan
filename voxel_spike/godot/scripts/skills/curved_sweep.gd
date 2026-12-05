extends "res://scripts/skills/regiment_skill.gd"

const Mounted = preload("res://scripts/regiments/mounted_regiment.gd")
const CombatControl = preload("res://scripts/control.gd")

var hit_enemies := {}
var _points := PackedVector3Array()
var _distances := PackedFloat32Array()
var _length := 0.0
var _entry := Vector3.FORWARD
var _speed := 0.0


func can_start() -> String:
	if owner().active_skill:
		return "技能进行中"
	return "%.1fs" % remaining if remaining > 0.000001 else ""


func target_params() -> Dictionary:
	return params.target


func status_text() -> String:
	match phase:
		&"runup":
			return "助跑"
		&"windup":
			return "压身"
		&"sweeping":
			return "掠切"
	return "%.1fs" % remaining if remaining > 0.0 else "就绪"


func start(target := {}) -> void:
	if not target.has("curve_points") or target.curve_points.size() < 2:
		return
	var regiment := owner() as Mounted
	regiment.zone = target.duplicate()
	regiment.zone.progress = 0.0
	regiment.zone.runup_needed = regiment.mean_speed() < float(params.threshold)
	hit_enemies.clear()
	_points = target.curve_points
	_distances = PackedFloat32Array([0.0])
	_length = 0.0
	for i in range(1, _points.size()):
		_length += _points[i - 1].distance_to(_points[i])
		_distances.append(_length)
	_entry = (_points[1] - _points[0]).normalized()
	if _entry.is_zero_approx():
		_entry = target.heading
	_speed = clampf(maxf(params.speed, _length / float(params.duration)), params.entry_speed, regiment.motion.charge_speed)
	var riders: Array[Unit] = []
	for unit: Unit in regiment.rider_states:
		if unit.health > 0 and not unit.is_pinned() and unit.can_move():
			riders.append(unit)
	riders.sort_custom(func(a: Unit, b: Unit) -> bool: return a.position.dot(_entry) > b.position.dot(_entry))
	var lateral := Vector3.UP.cross(_entry)
	var ranks := ceili(sqrt(float(riders.size())))
	for i in riders.size():
		var row := floori(float(i) / ranks)
		var rank := riders.slice(row * ranks, (row + 1) * ranks)
		rank.sort_custom(func(a: Unit, b: Unit) -> bool: return a.position.dot(lateral) < b.position.dot(lateral))
		var unit := riders[i]
		var rider: Dictionary = regiment.rider_states[unit]
		rider.lateral_offset = lerpf(-params.lateral, params.lateral, float(rank.find(unit)) / (rank.size() - 1)) if rank.size() > 1 else 0.0
		rider.t_lag = float(params.lag) * row / maxi(ranks - 1, 1)
		rider.skill_phase = &"sweep"
		rider.slash_age = -1.0
		if unit.action == Unit.Action.ATTACK:
			unit.action = Unit.Action.IDLE
			unit.elapsed = 0.0
			unit.strike = false
	enter(&"runup" if regiment.zone.runup_needed else &"windup")


func step(_delta: float) -> void:
	if phase == &"sweeping":
		owner().zone.progress = clampf(phase_age / float(params.duration), 0.0, 1.0)

func mounted_order(unit: Unit, rider: Dictionary, delta: float) -> Dictionary:
	if rider.skill_phase != &"sweep":
		return {}
	if phase in [&"runup", &"windup"]:
		return {"heading": _entry, "speed": params.entry_speed,
			"acceleration": float(params.entry_speed) / float(params.runup)}
	var age := maxf(phase_age, delta)
	var distance := age * _speed - float(rider.t_lag) * _length
	var tangent := _tangent(distance)
	var lateral := Vector3.UP.cross(tangent)
	var desired := _sample(distance) + lateral * float(rider.lateral_offset)
	var start := _sample(-float(rider.t_lag) * _length) + Vector3.UP.cross(_entry) * float(rider.lateral_offset)
	var offset := Mounted._horizontal(Vector3(rider.sweep_start) - start)
	desired += offset * (1.0 - smoothstep(0.0, 1.2, age))
	var correction := (desired - unit.position) * 2.0
	var speed := _speed
	if tangent.dot(correction) < -0.5:
		speed = maxf(params.entry_speed, speed + tangent.dot(correction) * 0.45)
	var outside := signf(float(owner().zone.curvature))
	rider.slash_side = outside
	return {"heading": tangent * _speed + correction.limit_length(_speed * 0.65), "speed": speed}


func _sample(distance: float) -> Vector3:
	if distance <= 0.0:
		return _points[0] + _entry * distance
	if distance >= _length:
		return _points[-1] + Vector3(owner().zone.exit_heading) * (distance - _length)
	for i in range(1, _distances.size()):
		if distance <= _distances[i] and _distances[i] > _distances[i - 1]:
			return _points[i - 1].lerp(_points[i], inverse_lerp(_distances[i - 1], _distances[i], distance))
	return _points[-1]


func _tangent(distance: float) -> Vector3:
	return (_sample(distance + 0.6) - _sample(distance - 0.6)).normalized()


func mounted_after_move(unit: Unit, rider: Dictionary, from: Vector3, _delta: float) -> void:
	if not rider.sweeping:
		return
	var regiment := owner() as Mounted
	var width: float = Vector2(regiment.zone.size).x * 0.5
	var forward := unit.basis.z
	var outside := Vector3.UP.cross(forward) * float(rider.slash_side)
	for enemy in regiment.threats:
		if enemy.health <= 0 or hit_enemies.has(enemy):
			continue
		var point := Mounted._horizontal(enemy.position)
		var near := Geometry3D.get_closest_point_to_segment(point, Mounted._horizontal(from), Mounted._horizontal(unit.position))
		if near.distance_squared_to(point) > width * width:
			continue
		hit_enemies[enemy] = true
		var incoming := (point - near).normalized()
		if incoming.is_zero_approx():
			incoming = forward
		var guarded := enemy.presents_shot_shield(incoming) or enemy.presents_melee_shield(incoming)
		var result := enemy.damage(params.damage, incoming,
			CombatControl.State.NONE if guarded else params.control, 0.0, CombatControl.STUN_DEFAULT,
			false, 0.0 if guarded else params.knockback, outside)
		regiment.emit_slash(unit, rider.slash_side, &"sweep_slash")
		rider.slash_age = 0.0
		if result > 0:
			unit.statuses.apply(&"charge_clearance", params.clearance)
			if not guarded:
				regiment.emit_impact(enemy.position, outside, enemy, &"sweep_knock")
	if float(rider.slash_age) >= 0.0:
		rider.slash_age += _delta


func mounted_interrupt(_unit: Unit, rider: Dictionary) -> void:
	if rider.skill_phase != &"sweep":
		return
	rider.skill_phase = &""
	rider.sweeping = false
	rider.slash_age = -1.0


func interrupt() -> void:
	var regiment := owner() as Mounted
	for unit: Unit in regiment.rider_states:
		mounted_interrupt(unit, regiment.rider_states[unit])
	regiment.zone = {}
	hit_enemies.clear()
	remaining = params.cooldown
	finish()


func complete_step() -> void:
	var regiment := owner() as Mounted
	var any_active := false
	var finished_path := phase == &"sweeping" and phase_age + 0.000001 >= float(params.duration)
	var exit_heading: Vector3 = regiment.zone.get("exit_heading", Vector3.FORWARD)
	var coasted: Array[Dictionary] = []
	for unit: Unit in regiment.rider_states:
		var rider: Dictionary = regiment.rider_states[unit]
		if rider.skill_phase != &"sweep":
			continue
		if unit.health <= 0 or unit.is_pinned():
			mounted_interrupt(unit, rider)
		elif finished_path:
			coasted.append(rider)
			mounted_interrupt(unit, rider)
		else:
			any_active = true
	if not any_active:
		regiment.zone = {}
		remaining = params.cooldown
		complete()
		var coast_until: float = host.clock + float(params.coast)
		for rider in coasted:
			rider.coast_heading = exit_heading
			rider.coast_until = coast_until
	elif phase == &"runup" and phase_age + 0.000001 >= float(params.runup):
		enter(&"windup")
	elif phase == &"windup" and phase_age + 0.000001 >= float(params.windup):
		for unit: Unit in regiment.rider_states:
			var rider: Dictionary = regiment.rider_states[unit]
			if rider.skill_phase == &"sweep":
				rider.sweep_start = unit.position
				rider.sweeping = true
		enter(&"sweeping")
