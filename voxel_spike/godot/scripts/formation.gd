extends Node3D

const Unit = preload("res://scripts/unit.gd")
const Stage = preload("res://scripts/stage.gd")
const InputCapture = preload("res://scripts/systems/input_capture.gd")
const FormationHud = preload("res://scripts/formation_hud.gd")

enum State { FOLLOW, HOLD, MARCH, FREE }
enum Shape { LINE, WEDGE, SQUARE, RING, ECHELON, SKIRMISH, CHARGE_WEDGE }

const PLAYER_SHAPES := [Shape.LINE, Shape.SQUARE, Shape.RING]
const HOLD_TIME := 0.35
const DOUBLE_TAP_TIME := 0.30
const CAPACITY := 24
const SLOT_EPSILON := 0.08
const NEAR_SLOT := 0.50
const ENGAGE_RANGE := 3.50
const LEASH_RANGE := 6.00
const UNIT_CLEARANCE := 0.42
const SPACING := 1.20
const SHAPE_NAMES := ["一字横阵", "锋矢", "方阵", "圆阵"]
const SHAPE_LABELS := ["Line", "Wedge", "Square", "Ring", "雁行射击阵", "散兵阵", "冲锋楔阵"]
const ROWS := [[24], [1, 3, 5, 7, 8], [6, 6, 6, 6]]
const LINE_SPACING := 0.75
const OUTER_RADIUS := 2.30
const INNER_RADIUS := 1.50

var formation_params: Dictionary
var _slot_capsule: Dictionary
var arrival_radius := SLOT_EPSILON
var arrival_speed := INF

var playable_shapes: Array = PLAYER_SHAPES
var state := State.FOLLOW
var shape := Shape.LINE
var x_shape := Shape.LINE
var center := Vector3.ZERO
var heading := Vector3.FORWARD
var slots: Array[Vector3] = []
var assigned := {}
var assigned_directions := {}
var follow_at := Vector3.ZERO
var follow_basis := Basis.IDENTITY
var issued_at := 0.0
var order_number := 0
var was_advanced := false

var held_since := INF
var placing := false
var selection := Shape.LINE
var pending := -1
var pending_direct := false
var pending_advanced := false
var pending_cycle := false
var unformed_request := -1
var preview_center := Vector3.ZERO
var preview_heading := Vector3.FORWARD
var confirmed_center := Vector3.ZERO
var confirmed_heading := Vector3.FORWARD
var tap_at := -INF
var x_cycled := false
var tap_point := Vector3.INF
var tap_heading := Vector3.FORWARD
var individual_slots := false

var _allies: Array[Unit]
var _stage: Stage
var _hud: FormationHud
var living_count := -1
var area_damage_multiplier: float:
	get:
		return 0.60 if state in [State.HOLD, State.MARCH] and shape == Shape.SKIRMISH else 1.0


func setup(allies: Array[Unit], stage: Stage, hud: CanvasLayer, shapes: Array) -> void:
	_allies = allies
	_stage = stage
	_hud = FormationHud.new()
	_hud.shape_names = SHAPE_NAMES + SHAPE_LABELS.slice(Shape.ECHELON)
	hud.add_child(_hud)
	set_playable_shapes(shapes)


func configure(params: Dictionary, capsule := {}) -> void:
	formation_params = params
	_slot_capsule = capsule
	arrival_radius = params.get("arrival_radius", SLOT_EPSILON)
	arrival_speed = params.get("arrival_speed", INF)


func follow_offsets(count: int) -> Array[Vector2]:
	var follow: Dictionary = formation_params.get(&"FOLLOW", {})
	var points := row_offsets(follow.get("rows", ROWS[Shape.SQUARE]), count,
		follow.get("spacing", 1.26), follow.get("depth", 1.24))
	for i in points.size():
		points[i].y -= float(follow.get("behind", 3.38))
	return points


func shape_params() -> Dictionary:
	if state in [State.HOLD, State.MARCH]:
		return formation_params.get(StringName(Shape.keys()[shape]), {})
	return {}


static func resolve_shapes(names: Array) -> Array:
	var result := []
	for name in names:
		result.append(Shape[name])
	return result


func capture_input(capture: InputCapture, event: InputEvent, hero_at: Vector3, yaw: float, pitch: float) -> bool:
	return capture.intercept(event, true, confirm_placement.bind(hero_at, yaw, pitch), cancel_placement)


func set_playable_shapes(shapes: Array) -> void:
	playable_shapes = shapes
	x_shape = shapes[0]
	shape = x_shape
	selection = x_shape
	for kind in SHAPE_LABELS.size():
		_hud._choices[kind].visible = kind in playable_shapes
	update_roster()



func handle_key(event: InputEventKey, captured: bool, at: float) -> void:
	if not captured or event.echo:
		return
	match event.physical_keycode:
		KEY_X:
			# 单击在松开时才下令，这样长按预览不会先触发一次单击列阵。
			# 双击：上一次单击松开后 DOUBLE_TAP_TIME 内再按下，立即切到下一个阵形并在原落点重新下令。
			if event.pressed and placing:
				cancel_placement()
			elif event.pressed and not is_holding():
				held_since = at
				unformed_request = -1
				x_cycled = at - tap_at <= DOUBLE_TAP_TIME + 0.00001
				tap_at = -INF
				if x_cycled:
					x_shape = _cycle_shape(x_shape, 1)
					pending = x_shape
					pending_direct = false
					pending_advanced = false
					pending_cycle = true
				selection = x_shape
			elif not event.pressed and is_holding():
				if is_advanced(at):
					placing = true
				elif not x_cycled:
					tap_point = Vector3.INF
					pending = x_shape
					pending_direct = false
					pending_advanced = false
					pending_cycle = false
					tap_at = at
				x_cycled = false
				held_since = INF
		KEY_A, KEY_D:
			if event.pressed and (is_holding() or placing):
				selection = _cycle_shape(selection, -1 if event.physical_keycode == KEY_A else 1)
		KEY_F1, KEY_F2, KEY_F3:
			var index := event.physical_keycode - KEY_F1
			if event.pressed and index < playable_shapes.size():
				cancel_input()
				pending_direct = true
				pending_advanced = false
				x_shape = playable_shapes[index]
				pending = x_shape
		KEY_C, KEY_V:
			if event.pressed:
				cancel_input()
				unformed_request = State.FOLLOW if event.physical_keycode == KEY_C else State.FREE


func _cycle_shape(kind: Shape, direction: int) -> Shape:
	return playable_shapes[posmod(playable_shapes.find(kind) + direction, playable_shapes.size())] as Shape


func follow() -> void:
	cancel_input()
	set_unformed(State.FOLLOW)


func set_unformed(command: State) -> void:
	if state != command:
		for unit in _allies:
			unit.ai_target = null
	state = command
	individual_slots = false
	assigned.clear()
	assigned_directions.clear()
	slots.clear()


func update_roster() -> void:
	var count := 0
	for unit in _allies:
		if unit.health > 0:
			count += 1
	if count == living_count:
		return
	living_count = count
	var offsets := follow_offsets(count)
	var offset_index := 0
	for unit in _allies:
		if unit.health > 0:
			var point := offsets[offset_index]
			unit.formation = Vector3(point.x, 0, point.y)
			offset_index += 1
	if individual_slots:
		for unit: Unit in assigned.keys():
			if unit.health <= 0:
				slots.erase(assigned[unit])
				assigned.erase(unit)
				assigned_directions.erase(unit)
	elif state in [State.MARCH, State.HOLD]:
		center = _fit_center(center, heading, shape)
		slots = _positions(center, heading, shape)
		_assign_slots()
		state = State.MARCH


static func row_offsets(widths: Array, count: int, spacing: float, depth: float, row_shifts: Array = []) -> Array[Vector2]:
	var points: Array[Vector2] = []
	var total := Vector2.ZERO
	for row in widths.size():
		var width: int = widths[row]
		var shift := 0.0 if row_shifts.is_empty() else float(row_shifts[row])
		for i in width:
			if points.size() == count:
				break
			@warning_ignore("integer_division")
			var col := (width - 1) / 2 + (i + 1) / 2 * (1 if i % 2 == 1 else -1)
			var point := Vector2((float(col) - (width - 1) * 0.5) * spacing + shift, -row * depth)
			points.append(point)
			total += point
	if not points.is_empty():
		var centroid := total / points.size()
		for i in points.size():
			points[i] -= centroid
	return points


func cancel_input() -> void:
	cancel_placement()
	pending = -1
	pending_cycle = false
	unformed_request = -1


func cancel_placement() -> void:
	held_since = INF
	placing = false
	tap_at = -INF
	x_cycled = false


func is_holding() -> bool:
	return held_since < INF


func is_advanced(at: float) -> bool:
	return placing or (is_holding() and at - held_since + 0.00001 >= HOLD_TIME)


func confirm_placement(hero_at: Vector3, yaw: float, pitch: float) -> void:
	_update_preview(hero_at, yaw, pitch)
	confirmed_center = preview_center
	confirmed_heading = preview_heading
	x_shape = selection
	pending = x_shape
	pending_advanced = true
	pending_direct = false
	pending_cycle = false
	cancel_placement()


func take_order(hero_at: Vector3, yaw: float, apply_order: Callable) -> Callable:
	var kind := pending as Shape
	var forward := confirmed_heading if pending_advanced else Vector3.FORWARD.rotated(Vector3.UP, yaw)
	var point := confirmed_center if pending_advanced else hero_at
	if pending_direct and kind == Shape.SQUARE:
		point += forward * 2.0
	if pending_cycle and tap_point != Vector3.INF:
		point = tap_point
		forward = tap_heading
	elif not pending_direct and not pending_advanced:
		# Leave room for every shape so a second tap can keep this anchor at the field edge.
		for next_shape: Shape in playable_shapes:
			point = _fit_center(point, forward, next_shape)
		tap_point = point
		tap_heading = forward
	var action := apply_order.bind(kind, point, forward, pending_advanced, pending_cycle)
	pending = -1
	pending_cycle = false
	return action


func order(kind: Shape, at: Vector3, forward: Vector3, time: float) -> void:
	shape = kind
	individual_slots = false
	heading = forward
	center = _fit_center(at, heading, shape)
	slots = _positions(center, heading, shape)
	_assign_slots()
	issued_at = time
	order_number += 1
	state = State.MARCH


func adopt_follow(hero_at: Vector3, hero_basis: Basis, forward: Vector3, time: float) -> void:
	if state != State.FOLLOW:
		return
	shape = Shape.SQUARE
	heading = forward
	issued_at = time
	center = Vector3.ZERO
	for soldier in _allies:
		if soldier.health <= 0:
			continue
		var point := hero_at + hero_basis * soldier.formation
		point.y = 0.0
		slots.append(point)
		assigned[soldier] = point
		assigned_directions[soldier] = forward
		center += point
	center /= maxi(slots.size(), 1)
	state = State.HOLD


func adopt_free(time: float) -> void:
	if state != State.FREE:
		return
	issued_at = time
	individual_slots = true
	center = Vector3.ZERO
	for soldier in _allies:
		if soldier.health > 0:
			var point := Vector3(soldier.position.x, 0.0, soldier.position.z)
			slots.append(point)
			assigned[soldier] = point
			assigned_directions[soldier] = soldier.basis.z.slide(Vector3.UP).normalized()
			center += point
	center /= maxi(slots.size(), 1)
	state = State.HOLD


func translate_slots(displacement: Vector3) -> Vector3:
	var wanted := center + displacement
	var limit := Stage.FIELD_LIMIT - UNIT_CLEARANCE - 0.02
	var fraction := 1.0
	for point in slots:
		if displacement.x > 0.0:
			fraction = minf(fraction, (limit - point.x) / displacement.x)
		elif displacement.x < 0.0:
			fraction = minf(fraction, (-limit - point.x) / displacement.x)
		if displacement.z > 0.0:
			fraction = minf(fraction, (limit - point.z) / displacement.z)
		elif displacement.z < 0.0:
			fraction = minf(fraction, (-limit - point.z) / displacement.z)
	var step := displacement * clampf(fraction, 0.0, 1.0)
	center = wanted if fraction >= 1.0 else center + step
	for i in slots.size():
		slots[i] += step
	for soldier in assigned:
		assigned[soldier] += step
	return step


func slot_data(soldier: Unit) -> Dictionary:
	if soldier.health <= 0 or soldier not in _allies:
		return {}
	if state == State.FOLLOW:
		var point := follow_at + follow_basis * soldier.formation
		return {"position": point, "direction": follow_basis.z,
			"arrived": _arrived(soldier, point), "issued_at": issued_at}
	if not assigned.has(soldier):
		return {}
	var location: Vector3 = assigned[soldier]
	return {"position": location, "direction": assigned_directions[soldier],
		"arrived": _arrived(soldier, location),
		"issued_at": issued_at}


func _arrived(unit: Unit, point: Vector3) -> bool:
	return unit.position.distance_squared_to(point) <= arrival_radius * arrival_radius and unit.move_speed <= arrival_speed


func update_arrival() -> void:
	if state != State.MARCH:
		return
	for unit in _allies:
		if unit.health > 0 and not _arrived(unit, assigned[unit]):
			return
	state = State.HOLD


func target_for(unit: Unit, enemies: Array[Unit]) -> Unit:
	var slot: Vector3 = assigned[unit]
	var previous := unit.ai_target as Unit
	if is_instance_valid(previous) and previous.health > 0 and slot.distance_squared_to(previous.position) <= LEASH_RANGE * LEASH_RANGE:
		return previous
	if state == State.MARCH and unit.position.distance_squared_to(slot) >= NEAR_SLOT * NEAR_SLOT:
		return null
	var best: Unit
	var distance := ENGAGE_RANGE * ENGAGE_RANGE
	for enemy in enemies:
		if enemy.health <= 0:
			continue
		var candidate := slot.distance_squared_to(enemy.position)
		if candidate <= distance:
			best = enemy
			distance = candidate
	return best


func slot_velocity(unit: Unit, speed: float, delta: float) -> Vector3:
	var offset: Vector3 = assigned[unit] - unit.position
	if offset.length_squared() <= SLOT_EPSILON * SLOT_EPSILON:
		unit.face_direction(assigned_directions[unit], delta, 13.0)
		return Vector3.ZERO
	unit.face_direction(offset, delta, 13.0)
	return offset.limit_length(speed * delta) / delta


func draw_preview(at: float, hero_at: Vector3, yaw: float, pitch: float) -> void:
	var advanced := is_advanced(at)
	_hud.update_selection(advanced, selection)
	if advanced:
		_update_preview(hero_at, yaw, pitch)


func _update_preview(hero_at: Vector3, yaw: float, pitch: float) -> void:
	preview_heading = Vector3.FORWARD.rotated(Vector3.UP, yaw)
	preview_center = _fit_center(_aim_ground(hero_at, preview_heading, yaw, pitch), preview_heading, selection)


func _aim_ground(hero_at: Vector3, forward: Vector3, yaw: float, pitch: float) -> Vector3:
	var root := Vector3(hero_at.x, 0, hero_at.z)
	var camera := _stage.camera
	var pixel := get_viewport().get_visible_rect().size * Stage.RETICLE_SCREEN
	var ray := Stage.view_basis(yaw, pitch) * camera.project_local_ray_normal(pixel)
	if ray.y < -0.0001:
		var origin := camera.global_position
		var intersection := origin - ray * (origin.y / ray.y)
		var offset := intersection - root
		offset.y = 0.0
		if offset.dot(forward) > 0.0:
			return root + offset.normalized() * clampf(offset.length(), 4.0, 14.0)
		return root + forward * 4.0
	return root + forward * 14.0


func _slot_bounds(forward: Vector3) -> Vector3:
	var extent := Vector3.ONE * (UNIT_CLEARANCE + 0.02)
	if not _slot_capsule.is_empty():
		var front: float = _slot_capsule.get("capsule_front", 0.0)
		var radius: float = _slot_capsule.get("capsule_radius", UNIT_CLEARANCE)
		extent = (forward * front).abs() + Vector3.ONE * (radius + 0.02)
	return Vector3.ONE * Stage.FIELD_LIMIT - extent


func _fit_center(at: Vector3, forward: Vector3, kind: int) -> Vector3:
	var bound := _slot_bounds(forward)
	var low := -bound
	var high := bound
	for offset in _offsets(forward, kind):
		low = low.max(-bound - offset)
		high = high.min(bound - offset)
	return Vector3(clampf(at.x, low.x, high.x), 0.0, clampf(at.z, low.z, high.z))


func _positions(at: Vector3, forward: Vector3, kind: int) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for offset in _offsets(forward, kind):
		result.append(at + offset)
	if kind in [Shape.WEDGE, Shape.SQUARE, Shape.ECHELON, Shape.SKIRMISH, Shape.CHARGE_WEDGE]:
		for i in result.size():
			if not _clear_of_rocks(result[i], forward):
				result[i] = _clear_slot(result, i, forward)
	return result


func _offsets(forward: Vector3, kind: int) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if kind == Shape.RING:
		var outer := roundi(living_count * 14.0 / CAPACITY)
		var inner := living_count - outer
		for i in outer:
			result.append(forward.rotated(Vector3.UP, TAU * i / outer) * OUTER_RADIUS)
		for i in inner:
			result.append(forward.rotated(Vector3.UP, TAU * (i + 0.5) / inner) * INNER_RADIUS)
		return result
	var right := Vector3.UP.cross(forward)
	var custom: Dictionary = formation_params.get(StringName(Shape.keys()[kind]), {})
	if custom.has("rows"):
		var shifts := []
		if custom.get("staggered", false):
			for row in custom.rows.size():
				shifts.append(float(row % 2) * float(custom.spacing) * 0.5)
		for point in row_offsets(custom.rows, living_count, custom.spacing, custom.depth, shifts):
			result.append(right * point.x + forward * point.y)
		return result
	if kind in [Shape.ECHELON, Shape.SKIRMISH]:
		var spacing := 1.05 if kind == Shape.ECHELON else 1.60
		var depth := 1.0 if kind == Shape.ECHELON else spacing * sqrt(0.75)
		var widths := [8, 7, 7] if kind == Shape.ECHELON else [6, 6, 6, 4]
		# The even-width lead rank is already half a column off the centered second rank.
		var shifts := [0.0, 0.0, spacing * 0.5] if kind == Shape.ECHELON else [0.0, spacing * 0.5, 0.0, spacing * 0.5]
		var points := row_offsets(widths, living_count, spacing, depth, shifts)
		for point in points:
			result.append(right * point.x + forward * point.y)
		return result
	var spacing := LINE_SPACING if kind == Shape.LINE else SPACING
	for point in row_offsets(ROWS[kind], living_count, spacing, SPACING):
		result.append(right * point.x + forward * point.y)
	return result


func _clear_slot(points: Array[Vector3], index: int, forward: Vector3) -> Vector3:
	var origin := points[index]
	var bound := _slot_bounds(forward)
	for ring in range(1, 10):
		for ray in 16:
			var candidate := origin + forward.rotated(Vector3.UP, ray * TAU / 16.0) * (ring * 0.20)
			if absf(candidate.x) > bound.x or absf(candidate.z) > bound.z or not _clear_of_rocks(candidate, forward):
				continue
			var clear := true
			for i in points.size():
				if i != index and candidate.distance_squared_to(points[i]) < 0.99 * 0.99:
					clear = false
					break
			if clear:
				return candidate
	return origin


func _clear_of_rocks(point: Vector3, forward := Vector3.ZERO) -> bool:
	var clearance := Stage.ROCK_RADIUS + float(_slot_capsule.get("capsule_radius", UNIT_CLEARANCE)) + 0.03
	var front: float = _slot_capsule.get("capsule_front", 0.0)
	var back: float = _slot_capsule.get("capsule_back", 0.0)
	for rock in _stage.obstacles:
		var axis := clampf((rock - point).dot(forward), -back, front)
		if (point + forward * axis).distance_squared_to(rock) < clearance * clearance:
			return false
	return true


func _assign_slots() -> void:
	var living: Array[Unit] = []
	for unit in _allies:
		unit.ai_target = null
		unit.spear_scan_at = -INF
		unit.spear_return_at = -INF
		if unit.health > 0:
			living.append(unit)
	assigned.clear()
	assigned_directions.clear()
	var indices := assign_indices(living, slots)
	for i in living.size():
		var point := slots[indices[i]]
		assigned[living[i]] = point
		assigned_directions[living[i]] = (point - center).normalized() if shape == Shape.RING else heading


static func assign_indices(living: Array[Unit], points: Array[Vector3]) -> PackedInt32Array:
	# Hungarian assignment, O(N³). Rows are soldiers, columns are slots.
	var n := living.size()
	var rows := PackedFloat64Array()
	var columns := PackedFloat64Array()
	var owner := PackedInt32Array()
	var parent := PackedInt32Array()
	rows.resize(n + 1)
	columns.resize(n + 1)
	owner.resize(n + 1)
	parent.resize(n + 1)
	for row in range(1, n + 1):
		owner[0] = row
		var current := 0
		var used := PackedByteArray()
		var reduced := PackedFloat64Array()
		used.resize(n + 1)
		reduced.resize(n + 1)
		reduced.fill(INF)
		while true:
			used[current] = 1
			var active_row := owner[current]
			var step := INF
			var next := 0
			for col in range(1, n + 1):
				if used[col]:
					continue
				var price := living[active_row - 1].position.distance_squared_to(points[col - 1]) - rows[active_row] - columns[col]
				if price < reduced[col]:
					reduced[col] = price
					parent[col] = current
				if reduced[col] < step:
					step = reduced[col]
					next = col
			for col in range(n + 1):
				if used[col]:
					rows[owner[col]] += step
					columns[col] -= step
				else:
					reduced[col] -= step
			current = next
			if owner[current] == 0:
				break
		while current != 0:
			var predecessor := parent[current]
			owner[current] = owner[predecessor]
			current = predecessor
	var result := PackedInt32Array()
	result.resize(n)
	for col in range(1, n + 1):
		result[owner[col] - 1] = col - 1
	return result

