extends "res://scripts/skills/timed_volley.gd"

const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const Projectiles = preload("res://scripts/systems/projectiles.gd")
const UnitData = preload("res://scripts/data/units.gd")

var _waves := 0
var _grid := {}
var _last_aim := {}
var _target_positions := {}
var _next_target := 0
var _step_seconds := 0.0
var _pattern: StringName
var _confirm_cooldown := false
var _cast: Projectiles.Cast
var _shooters: Array[Unit] = []


func target_params() -> Dictionary:
	return params.target


func start(target := {}) -> void:
	regiment.zone = target.duplicate()
	var dimensions: Vector2 = target.size
	regiment.zone.half_width = dimensions.x * 0.5
	regiment.zone.half_depth = dimensions.y * 0.5
	_waves = 0
	_next_target = 0
	_last_aim.clear()
	_pattern = params.get("pattern", &"legacy_grid")
	_confirm_cooldown = params.get("cooldown_start", &"release") == &"confirm"
	if _confirm_cooldown:
		ready_at = host.clock + float(params.cooldown)
	if _pattern == &"legacy_grid":
		_allocate_grid(dimensions)
	else:
		_cast = regiment.projectiles.make_cast(target)
		for unit: Unit in regiment.gunners:
			Ranged.clear_pose(unit)
	begin(&"windup")


func _allocate_grid(dimensions: Vector2) -> void:
	_grid.clear()
	var count := int(params.shots) * formation.living_count
	var rows := ceili(sqrt(count * dimensions.y / dimensions.x))
	var columns := ceili(float(count) / rows)
	var cells := Vector2(columns, rows)
	var order: Array[int] = []
	for cell in rows * columns:
		order.append(cell)
	var random := regiment.random
	for i in range(order.size() - 1, 0, -1):
		var other := random.randi_range(0, i)
		var saved := order[i]
		order[i] = order[other]
		order[other] = saved
	var next := 0
	for unit: Unit in regiment.gunners:
		if unit.health <= 0:
			continue
		Ranged.clear_pose(unit)
		var points: Array[Vector3] = []
		for shot in int(params.shots):
			var cell := order[next]
			var inside := Vector2(cell % columns + random.randf(), floori(float(cell) / columns) + random.randf())
			var offset := (inside / cells - Vector2(0.5, 0.5)) * dimensions
			points.append(Vector3(offset.x, 0.0, offset.y))
			next += 1
		_grid[unit] = points


func step(delta: float) -> void:
	const EPSILON := 0.000001
	phase_age = host.clock - phase_started_at
	match phase:
		&"windup":
			var time_left := maxf(delta, float(params.windup) - phase_age + delta)
			var ready := phase_age + EPSILON >= float(params.windup)
			var center: Vector3 = regiment.zone.center
			var turning: Dictionary = _grid if _pattern == &"legacy_grid" else regiment.gunners
			for unit: Unit in turning:
				if not unit.can_move():
					continue
				var toward := center - unit.position
				var facing := atan2(toward.x, toward.z)
				var error := absf(angle_difference(unit.rotation.y, facing))
				unit.rotation.y = rotate_toward(unit.rotation.y, facing, error * delta / time_left)
				if ready and absf(angle_difference(unit.rotation.y, facing)) > float(params.turn_tolerance):
					unit.rotation.y = facing
			if ready:
				transition(&"raining", params.windup)
		&"raining":
			var duration := _last_wave_at() + float(params.reload_delay)
			if _waves == int(params.shots) and phase_age + EPSILON >= duration:
				transition(&"reloading", duration)
		&"reloading":
			if phase_age + EPSILON >= float(params.reload):
				complete()
	# Snapshot before movement; complete_step runs after all enemy motion.
	if phase == &"raining" and _waves < int(params.shots) and phase_age + EPSILON >= _waves * float(params.interval):
		_target_positions.clear()
		_step_seconds = delta
		for enemy: Unit in host.enemies:
			if enemy.health > 0:
				_target_positions[enemy] = enemy.position


func _last_wave_at() -> float:
	return (int(params.shots) - 1) * float(params.interval)


func finish() -> void:
	regiment.zone.clear()
	_grid.clear()
	_target_positions.clear()
	_last_aim.clear()
	_shooters.clear()
	_cast = null
	super.finish()


func interrupt() -> void:
	for unit: Unit in regiment.gunners:
		Ranged.clear_pose(unit)
	if not _confirm_cooldown:
		ready_at = maxf(ready_at, host.clock + float(params.cooldown))
	finish()


func movement_factor() -> float:
	return params.reload_speed if phase == &"reloading" else 0.0


func status_text() -> String:
	var labels: Dictionary = params.get("labels", {})
	match phase:
		&"windup":
			return labels.get("windup", "拔栓")
		&"raining":
			return labels.get("raining", "箭雨")
		&"reloading":
			return "%s %.1fs / %s" % [labels.get("reloading", "换匣"), maxf(0.0, float(params.reload) - phase_age),
				super.status_text()]
	return super.status_text()


func pose_unit(unit: Unit, _delta: float) -> void:
	unit.pose_phase_age = phase_age
	match phase:
		&"windup":
			unit.pose_phase = &"release_windup"
			unit.windup_weight = sin(PI * clampf(phase_age / float(params.windup), 0.0, 1.0))
		&"raining":
			unit.pose_phase = &"aimed_release"
			unit.windup_weight = 0.0
		&"reloading":
			if unit.pose_phase != &"reload":
				Ranged.clear_pose(unit)
				unit.pose_phase = &"reload"
			var t := phase_age / float(params.reload)
			unit.reload_side = smoothstep(0.38, 0.528, t) * (1.0 - smoothstep(0.56, 0.728, t))
			unit.magazine_out = smoothstep(0.088, 0.288, t) * (1.0 - smoothstep(0.728, 0.888, t)) 				* (1.0 - 0.75 * unit.reload_side)
			unit.reload_reach = smoothstep(0.008, 0.088, t) * (1.0 - smoothstep(0.888, 1.0, t))
			unit.aim_yaw = float(_last_aim.get(unit, 0.0)) * (1.0 - smoothstep(0.0, 0.12, t))


func complete_step() -> void:
	if phase != &"raining":
		return
	while _waves < int(params.shots) and phase_age + 0.000001 >= _waves * float(params.interval):
		if _pattern == &"legacy_grid":
			_release_wave(_waves)
		else:
			_release_pattern(_waves)
		_waves += 1


func _release_wave(index: int) -> void:
	var zone: Dictionary = regiment.zone
	var center: Vector3 = zone.center
	var forward: Vector3 = zone.heading
	var across := Vector3.UP.cross(forward)
	var margin := float(params.aimed_margin)
	var candidates: Array[Unit] = []
	if (index + 1) % int(params.aimed_every) == 0:
		for enemy: Unit in host.enemies:
			if enemy.health > 0 and GroundTarget.contains(zone, enemy.position, margin):
				candidates.append(enemy)
	var limits := Vector2(float(zone.half_width) + margin, float(zone.half_depth) + margin)
	var spec: Dictionary = UnitData.PROJECTILES[params.projectile]
	var launched := false
	for unit: Unit in _grid:
		if not unit.can_act():
			continue
		var offset: Vector3 = _grid[unit][index]
		var landing := center + across * offset.x + forward * offset.z
		var origin := regiment.muzzle(unit)
		var aim_point := Vector3.INF
		var velocity := Vector3.ZERO
		if not candidates.is_empty():
			var enemy := candidates[_next_target % candidates.size()]
			_next_target += 1
			var previous: Vector3 = _target_positions.get(enemy, enemy.position)
			velocity = (enemy.position - previous).slide(Vector3.UP) / _step_seconds
			var jitter := float(params.aimed_jitter)
			aim_point = enemy.position + across * regiment.random.randf_range(-jitter, jitter) 				+ forward * regiment.random.randf_range(-jitter, jitter)
			landing = _led_landing(aim_point, velocity, origin, center, across, forward, limits, spec)
		# Muzzle and aim depend on each other because pitching the weapon shifts its muzzle.
		for sample in 4:
			var launch := Projectiles.launch_velocity(origin, landing, spec)
			var flat := launch.slide(Vector3.UP)
			unit.aim_yaw = angle_difference(unit.rotation.y, atan2(flat.x, flat.z))
			unit.aim_pitch = atan2(launch.y, flat.length())
			unit.pose(0.0, 0.0)
			origin = regiment.muzzle(unit)
			if aim_point != Vector3.INF:
				landing = _led_landing(aim_point, velocity, origin, center, across, forward, limits, spec)
		_last_aim[unit] = unit.aim_yaw
		var travel := (landing - origin).slide(Vector3.UP)
		regiment.fire(unit, origin, travel.normalized(), params.projectile, params.damage, travel.length(), null, landing)
		launched = true
	if launched and not _confirm_cooldown:
		ready_at = host.clock + float(params.cooldown)


static func _led_landing(aim: Vector3, velocity: Vector3, origin: Vector3, center: Vector3, across: Vector3,
		forward: Vector3, limits: Vector2, spec: Dictionary) -> Vector3:
	var landing := aim
	# The lead changes the travel distance and therefore the flight time.
	for iteration in 4:
		var flight := Projectiles.arc_flight_time((landing - origin).slide(Vector3.UP).length(), spec)
		var offset := aim + velocity * flight - center
		landing = center + across * clampf(offset.dot(across), -limits.x, limits.x) 			+ forward * clampf(offset.dot(forward), -limits.y, limits.y)
	return landing


func _release_pattern(wave: int) -> void:
	var zone: Dictionary = regiment.zone
	var forward: Vector3 = zone.heading
	var across := Vector3.UP.cross(forward)
	var kind: StringName = params.projectile
	var spec: Dictionary = UnitData.PROJECTILES[kind]
	if wave == 0:
		_collect_shooters(across)
	var landings: Array[Vector3] = []
	match _pattern:
		&"axis_line":
			landings = _axis_line(zone, wave, across, forward)
		&"disk_mix":
			landings = _disk_mix(zone, across, forward, spec)
	var launched := false
	for i in landings.size():
		var unit := _shooters[i]
		if not unit.can_act():
			continue
		var landing := landings[i]
		var origin := regiment.aim_arc(unit, landing, spec)
		_last_aim[unit] = unit.aim_yaw
		var travel := (landing - origin).slide(Vector3.UP)
		launched = regiment.fire(unit, origin, travel.normalized(), kind, params.damage, travel.length(), null, landing, _cast) or launched
	if launched and not _confirm_cooldown:
		ready_at = host.clock + float(params.cooldown)


func _collect_shooters(across: Vector3) -> void:
	var roster: Array[Dictionary] = []
	var order := 0
	for unit: Unit in regiment.gunners:
		if unit.can_act():
			roster.append({"unit": unit, "projection": unit.position.dot(across), "order": order})
		order += 1
	if _pattern == &"axis_line":
		roster.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(a.order) < int(b.order) if a.projection == b.projection else float(a.projection) < float(b.projection))
	var cap := int(params.get("max_projectiles", 0))
	var count := mini(roster.size(), cap) if cap > 0 else roster.size()
	for i in count:
		_shooters.append(roster[floori((i + 0.5) * roster.size() / count)].unit)


func _axis_line(zone: Dictionary, wave: int, across: Vector3, forward: Vector3) -> Array[Vector3]:
	var center: Vector3 = zone.center
	var size: Vector2 = zone.size
	var rows: Array = params.get("axis_rows", [0.0])
	var waves := int(params.shots)
	var total := _shooters.size() * waves
	var result: Array[Vector3] = []
	for i in _shooters.size():
		var x := ((i * waves + wave + 0.5) / total - 0.5) * size.x
		var z := float(rows[(i + wave) % rows.size()]) if not rows.is_empty() else 0.0
		result.append(center + across * x + forward * z)
	return result


func _disk_mix(zone: Dictionary, across: Vector3, forward: Vector3, spec: Dictionary) -> Array[Vector3]:
	const GOLDEN_ANGLE := PI * (3.0 - sqrt(5.0))
	var center: Vector3 = zone.center
	var size: Vector2 = zone.size
	var radius := size.x
	var margin := float(params.get("aimed_margin", 0.0))
	var target_data: Dictionary = params.target
	var filter: Dictionary = target_data.get("highlight_filter", {})
	var preferred: Array[Unit] = []
	var others: Array[Unit] = []
	for enemy: Unit in host.enemies:
		if enemy.health <= 0 or enemy.team == 0 or enemy.team == host.hero.team or not GroundTarget.contains(zone, enemy.position, margin):
			continue
		if enemy.matches_effect_filter(filter):
			preferred.append(enemy)
		else:
			others.append(enemy)
	preferred.append_array(others)
	var every := int(params.get("aimed_every", 0))
	var cap := int(params.get("aimed_per_target", 0))
	var targeted := 0
	var fill: Array[int] = []
	var result: Array[Vector3] = []
	result.resize(_shooters.size())
	for i in _shooters.size():
		if every <= 0 or (i + 1) % every != 0 or preferred.is_empty() or (cap > 0 and targeted >= cap * preferred.size()):
			fill.append(i)
			continue
		var enemy := preferred[targeted % preferred.size()]
		targeted += 1
		var previous: Vector3 = _target_positions.get(enemy, enemy.position)
		var velocity := (enemy.position - previous).slide(Vector3.UP) / _step_seconds
		velocity = velocity.limit_length(float(params.get("lead_max_speed", INF)))
		var jitter := float(params.get("aimed_jitter", 0.0))
		var aim := enemy.position.slide(Vector3.UP) + across * regiment.random.randf_range(-jitter, jitter) \
			+ forward * regiment.random.randf_range(-jitter, jitter)
		var origin := regiment.muzzle(_shooters[i])
		var landing := aim
		for sample in 4:
			var flight := Projectiles.arc_flight_time((landing - origin).slide(Vector3.UP).length(), spec)
			landing = center + (aim + velocity * flight - center).limit_length(radius)
		result[i] = landing
	for i in fill.size():
		var distance := radius * sqrt((i + 0.5) / fill.size())
		var angle := i * GOLDEN_ANGLE
		result[fill[i]] = center + (forward * cos(angle) + across * sin(angle)) * distance
	return result
