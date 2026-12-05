extends RefCounted

const Stage = preload("res://scripts/stage.gd")
const Unit = preload("res://scripts/unit.gd")
const CURVE_SEGMENTS := 16
const CURVE_LEAD := 0.45

var origin := Vector3.ZERO
var exit_heading := Vector3.FORWARD
var curvature := 0.0
var curve_points := PackedVector3Array()
var blocked := false
var block_at := Vector3.ZERO
var block_index := -1
var runup_needed := false
var _curve_input := 0.0
var _curve_sign := -1.0
var curve_flipped_at := -INF
var _steer_a := false
var _steer_d := false
var _base_heading := Vector3.FORWARD
var _rotation := 0.0
var rotation_changed_at := -INF
var highlighted: Array[Unit] = []
var rotatable: bool:
	get: return active and bool(_params.get("rotatable", false))
var rotation_speed: float:
	get: return float(_params.get("rotation_speed", 0.0))
var steer_axis := 0.0
var locked_unit: Unit
var chain_preview: Array[Unit] = []
var chain_links: Array[Dictionary] = []
var highlight_filter: Dictionary:
	get: return _params.get("highlight_filter", {})
var highlight_label: String:
	get: return _params.get("highlight_label", "") if not highlight_filter.is_empty() else ""
var _wanted := Vector3.ZERO
var _center := Vector3.ZERO
var _forward := Vector3.FORWARD
var _rocks := PackedVector3Array()
var _enemies: Array[Unit] = []
var _brace_reach := 1.0
var _brace_cos := 0.7660444
var _brace_front := 0.0
var _field_margin := 0.40

var active: bool:
	get: return _slot > 0
var skill_slot: int:
	get: return _slot
var point: Vector3:
	get: return _point
var heading: Vector3:
	get: return _heading
var shape: StringName:
	get: return _params.get("shape", &"")
var size: Vector2:
	get: return _params.get("size", Vector2.ZERO)
var clamped: bool:
	get: return _clamped
var age: float:
	get: return _age

var _slot := 0
var _point := Vector3.ZERO
var _heading := Vector3.FORWARD
var _params: Dictionary
var _clamped := false
var _age := 0.0


func begin(slot: int, params: Dictionary) -> void:
	_slot = slot
	_params = params
	_clamped = false
	_age = 0.0
	_rotation = 0.0
	rotation_changed_at = -INF
	_base_heading = Vector3.FORWARD
	steer_axis = 0.0
	curve_flipped_at = -INF
	_clear_candidates()
	_steer_a = false
	_steer_d = false
	curvature = 0.0
	if shape == &"curved_sweep":
		var limits: Vector2 = _params.curvature_range
		curvature = float(_params.curvature_default)
		_curve_sign = signf(curvature)
		_curve_input = _curve_sign * (absf(curvature) - limits.x)


func curve_context(forward: Vector3, rocks: PackedVector3Array, enemies: Array[Unit], needs_runup: bool,
		brace_reach := 1.0, brace_cos := 0.7660444, margin := 0.40, brace_front := 0.0) -> void:
	_forward = forward
	_rocks = rocks
	_enemies = enemies
	runup_needed = needs_runup
	_brace_reach = brace_reach
	_brace_cos = brace_cos
	_brace_front = brace_front
	_field_margin = margin


func note_steer_press(axis: int) -> void:
	if axis < 0:
		_steer_a = true
	elif axis > 0:
		_steer_d = true


func take_steer_axis(a_held: bool, d_held: bool) -> float:
	var axis := float(d_held or _steer_d) - float(a_held or _steer_a)
	_steer_a = false
	_steer_d = false
	return axis


func steer(axis: float, delta: float) -> bool:
	if not rotatable or axis == 0.0 or delta <= 0.0:
		return false
	match shape:
		&"rect":
			var next := wrapf(_rotation + axis * rotation_speed * delta, -PI, PI)
			if next == _rotation:
				return false
			_rotation = next
			_heading = _base_heading.rotated(Vector3.DOWN, _rotation)
		&"curved_sweep":
			var limits: Vector2 = _params.curvature_range
			var span := limits.y - limits.x
			var next := clampf(_curve_input + axis * float(_params.curvature_speed) * delta, -span, span)
			if next == _curve_input:
				return false
			_curve_input = next
			var side := signf(next)
			if side != 0.0 and side != _curve_sign:
				_curve_sign = side
				curve_flipped_at = _age
			curvature = _curve_sign * (limits.x + absf(next))
			_aim_curve(_wanted, _center)
		_:
			return false
	rotation_changed_at = _age
	steer_axis = axis
	return true


func _clear_candidates() -> void:
	highlighted.clear()
	locked_unit = null
	chain_preview.clear()
	chain_links.clear()


func refresh_candidates(candidates: Array[Unit], source_team: int) -> void:
	_clear_candidates()
	if not active or source_team == 0:
		return
	var filter := highlight_filter
	if shape == &"unit_lock":
		_refresh_lock(candidates, source_team, filter)
		return
	if filter.is_empty():
		return
	var zone := selection()
	for unit in candidates:
		if unit.team != source_team and unit.team != 0 and unit.health > 0 \
				and contains(zone, unit.position) and unit.matches_effect_filter(filter):
			highlighted.append(unit)


func _refresh_lock(candidates: Array[Unit], source_team: int, filter: Dictionary) -> void:
	var best := INF
	var radius := float(_params.snap_radius)
	var minimum := float(_params.min_range)
	var maximum := float(_params.max_range)
	for unit: Unit in candidates:
		if unit.team == 0 or unit.team == source_team or unit.health <= 0:
			continue
		var distance := (unit.position - _center).slide(Vector3.UP).length_squared()
		if distance < minimum * minimum - 0.000001 or distance > maximum * maximum + 0.000001:
			continue
		var offset := (unit.position - _wanted).slide(Vector3.UP).length_squared()
		if offset <= radius * radius + 0.000001 and offset < best:
			best = offset
			locked_unit = unit
	if locked_unit == null:
		return
	_point = locked_unit.position.slide(Vector3.UP)
	var toward := (_point - _center).normalized()
	if not toward.is_zero_approx():
		_heading = toward
	if locked_unit.matches_effect_filter(filter):
		highlighted.append(locked_unit)
		_preview_chain(candidates, source_team)


func _preview_chain(candidates: Array[Unit], source_team: int) -> void:
	var effect: Dictionary = _params.get("chain_effect", {})
	if effect.is_empty():
		return
	var sources: Array[Unit] = [locked_unit]
	var depths: Array[int] = [0]
	var used := {locked_unit: true}
	var source_index := 0
	var radius := float(effect.radius)
	while source_index < sources.size():
		var source := sources[source_index]
		var depth := depths[source_index]
		var nearby: Array[Dictionary] = []
		for i in candidates.size():
			var unit := candidates[i]
			if unit.health <= 0 or unit.team == 0 or unit.team == source_team or used.has(unit):
				continue
			var distance := (unit.position - source.position).slide(Vector3.UP).length_squared()
			if distance <= radius * radius + 0.000001:
				nearby.append({"unit": unit, "distance": distance, "order": i})
		nearby.sort_custom(near_first)
		for i in mini(nearby.size(), int(effect.max_victims_per_emission)):
			var unit: Unit = nearby[i].unit
			used[unit] = true
			chain_preview.append(unit)
			chain_links.append({"from": source, "to": unit, "depth": depth})
			if depth < int(effect.max_hops) and sources.size() < int(effect.max_emitters):
				sources.append(unit)
				depths.append(depth + 1)
		source_index += 1


static func near_first(a: Dictionary, b: Dictionary) -> bool:
	var distance_a: float = a.distance
	var distance_b: float = b.distance
	return int(a.order) < int(b.order) if distance_a == distance_b else distance_a < distance_b


func cancel() -> void:
	_slot = 0
	_steer_a = false
	_steer_d = false
	_clear_candidates()


func step(delta: float) -> void:
	if active:
		_age += delta
		if _age + 0.000001 >= float(_params.timeout):
			cancel()


func aim_from_ray(ray_origin: Vector3, ray: Vector3, center: Vector3) -> void:
	if not active:
		return
	var intersection: Variant = Plane(Vector3.UP, 0.0).intersects_ray(ray_origin, ray)
	if intersection == null:
		# A reticle above the horizon points to the far end of the allowed range.
		var forward := ray.slide(Vector3.UP).normalized()
		aim_at(center + forward * (float(_params.max_range) + 1.0), center)
	else:
		aim_at(intersection, center)


func aim_at(wanted: Vector3, center: Vector3) -> void:
	if shape == &"curved_sweep":
		_aim_curve(wanted, center)
		return
	var offset := (wanted - center).slide(Vector3.UP)
	var distance := offset.length()
	if distance > 0.000001:
		_base_heading = offset / distance
	_heading = _base_heading.rotated(Vector3.DOWN, _rotation) if rotatable else _base_heading
	if shape == &"unit_lock":
		_wanted = wanted.slide(Vector3.UP)
		_center = center.slide(Vector3.UP)
		_point = _wanted
		return
	var limited := clampf(distance, _params.min_range, _params.max_range)
	_clamped = limited != distance
	_point = center.slide(Vector3.UP) + _base_heading * limited


func _aim_curve(wanted: Vector3, center: Vector3) -> void:
	_wanted = wanted
	_center = center
	origin = _in_field(center + _forward * CURVE_LEAD)
	var offset := (wanted - origin).slide(Vector3.UP)
	var distance := offset.length()
	var direction := offset / distance if distance > 0.000001 else _forward
	var limit := clampf(distance, _params.min_range, _params.max_range)
	_point = _in_field(origin + direction * limit)
	_clamped = not is_equal_approx(limit, distance) or not _point.is_equal_approx(origin + direction * limit)
	var chord := _point - origin
	_heading = chord.normalized() if not chord.is_zero_approx() else direction
	var control := (origin + _point) * 0.5 + _heading.cross(Vector3.UP) * (chord.length() * curvature)
	exit_heading = (_point - control).normalized() if not chord.is_zero_approx() else _heading
	curve_points = PackedVector3Array([origin])
	var previous_raw := origin
	blocked = false
	block_at = Vector3.ZERO
	block_index = -1
	for i in range(1, CURVE_SEGMENTS + 1):
		var t := float(i) / CURVE_SEGMENTS
		var raw := origin.lerp(control, t).lerp(control.lerp(_point, t), t)
		if not blocked and _params.block_probe == &"anti_cav":
			_probe(previous_raw, raw, i)
		curve_points.append(_clear_sample(raw, _heading))
		previous_raw = raw
	_point = curve_points[-1]
	_clamped = _clamped or not _point.is_equal_approx(origin + chord)
	var exit := _point - curve_points[-2]
	if not exit.is_zero_approx() and not _point.is_equal_approx(origin + chord):
		exit_heading = exit.normalized()


func _in_field(sample: Vector3) -> Vector3:
	var bound := Stage.FIELD_LIMIT - _field_margin
	return Vector3(clampf(sample.x, -bound, bound), 0.0, clampf(sample.z, -bound, bound))


func _clear_sample(raw: Vector3, forward: Vector3) -> Vector3:
	var sample := _in_field(raw)
	var clearance := Stage.ROCK_RADIUS + _field_margin
	for rock in _rocks:
		var offset := (sample - rock).slide(Vector3.UP)
		if offset.length_squared() < clearance * clearance:
			var away := offset.normalized() if not offset.is_zero_approx() else Vector3.UP.cross(forward)
			var cleared := _in_field(rock + away * clearance)
			if cleared.distance_squared_to(rock) >= clearance * clearance - 0.00001:
				sample = cleared
	return sample


func _probe(from: Vector3, to: Vector3, index: int) -> void:
	var travel := to - from
	var first := INF
	if not to.is_equal_approx(_in_field(to)):
		var bound := Stage.FIELD_LIMIT - _field_margin
		for axis in [Vector3.AXIS_X, Vector3.AXIS_Z]:
			if absf(to[axis]) > bound:
				first = minf(first, (signf(to[axis]) * bound - from[axis]) / travel[axis])
	for rock in _rocks:
		first = minf(first, enter_circle(from, travel, rock, Stage.ROCK_RADIUS + _field_margin))
	var nose := from + travel.normalized() * _brace_front
	for enemy in _enemies:
		if enemy.brace_faces(nose - enemy.position, travel, _brace_cos):
			first = minf(first, enter_circle(nose, travel, enemy.position, _brace_reach))
	if first < INF:
		blocked = true
		block_at = from + travel * first
		block_index = index


static func enter_circle(start: Vector3, travel: Vector3, point: Vector3, radius: float) -> float:
	var offset := (start - point).slide(Vector3.UP)
	var c := offset.length_squared() - radius * radius
	if c <= 0.0:
		return 0.0
	var along := offset.dot(travel)
	if along >= 0.0:
		return INF
	var length := travel.length_squared()
	var discriminant := along * along - length * c
	if discriminant < 0.0:
		return INF
	var contact := (-along - sqrt(discriminant)) / length
	return contact if contact <= 1.0 else INF


func selection() -> Dictionary:
	var result := {"center": point, "heading": heading, "shape": shape, "size": size}
	var style: StringName = _params.get("preview_style", &"")
	if style != &"":
		result.preview_style = style
	if shape == &"unit_lock":
		result.locked_unit = locked_unit
	if shape == &"curved_sweep":
		result.merge({"origin": origin, "point": point, "exit_heading": exit_heading, "curvature": curvature,
			"curve_points": curve_points, "blocked": blocked, "block_at": block_at, "block_index": block_index,
			"runup_needed": runup_needed})
	return result


## Circle size.x is radius, rectangle size is width by depth, cone size is
## radius by half-angle in radians. Cone center is its origin.
static func contains(zone: Dictionary, sample: Vector3, margin := 0.0) -> bool:
	var offset := (sample - Vector3(zone.center)).slide(Vector3.UP)
	var dimensions: Vector2 = zone.size
	var forward: Vector3 = zone.heading
	match zone.shape:
		&"circle":
			return offset.length() <= dimensions.x + margin + 0.000001
		&"rect":
			var lateral := Vector3.UP.cross(forward)
			return absf(offset.dot(lateral)) <= dimensions.x * 0.5 + margin + 0.000001 \
				and absf(offset.dot(forward)) <= dimensions.y * 0.5 + margin + 0.000001
		&"curved_sweep":
			var points: PackedVector3Array = zone.curve_points
			var radius := dimensions.x * 0.5 + margin
			for i in range(1, points.size()):
				var near := Geometry3D.get_closest_point_to_segment(sample.slide(Vector3.UP), points[i - 1], points[i])
				if near.distance_squared_to(sample.slide(Vector3.UP)) <= radius * radius:
					return true
		&"cone":
			var distance := offset.length()
			return distance <= dimensions.x + margin + 0.000001 and (distance <= 0.000001 \
				or forward.angle_to(offset) <= dimensions.y + 0.000001)
	return false


## 闭区间：矩形用两个局部轴夹取线段参数，圆形用扫掠入点。
static func intersects_segment(zone: Dictionary, from: Vector3, to: Vector3, margin: float = 0.0) -> bool:
	if contains(zone, from, margin) or contains(zone, to, margin):
		return true
	var dimensions: Vector2 = zone.size
	var center: Vector3 = zone.center
	var start := (from - center).slide(Vector3.UP)
	var travel := (to - from).slide(Vector3.UP)
	if zone.shape == &"circle":
		return enter_circle(start, travel, Vector3.ZERO, dimensions.x + margin) <= 1.0
	if zone.shape != &"rect":
		return false
	var forward: Vector3 = zone.heading
	var across := Vector3.UP.cross(forward)
	var lows := Vector2(start.dot(across), start.dot(forward))
	var steps := Vector2(travel.dot(across), travel.dot(forward))
	var bounds := dimensions * 0.5 + Vector2.ONE * (margin + 0.000001)
	var enter := 0.0
	var leave := 1.0
	for axis in 2:
		if absf(steps[axis]) <= 0.000001:
			if absf(lows[axis]) > bounds[axis]:
				return false
			continue
		var first := (-bounds[axis] - lows[axis]) / steps[axis]
		var last := (bounds[axis] - lows[axis]) / steps[axis]
		enter = maxf(enter, minf(first, last))
		leave = minf(leave, maxf(first, last))
		if enter > leave:
			return false
	return true
