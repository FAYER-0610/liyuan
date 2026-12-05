extends RefCounted

const Formation = preload("res://scripts/formation.gd")
const Stage = preload("res://scripts/stage.gd")
const Unit = preload("res://scripts/unit.gd")
const DURATION := 30.0
const MIN_NEAR := ceili(Formation.CAPACITY * 0.90)
const ADVANCE_AT := 16.9
const FOLLOW_AT := 25.10
const PLACE_CLICKS := [9.72, 19.80]
const KEYS := [
	[0.85, KEY_X, true], [1.02, KEY_X, false],
	[6.63, KEY_X, true], [7.32, KEY_A, true], [7.42, KEY_A, false],
	[8.11, KEY_D, true], [8.21, KEY_D, false], [8.64, KEY_D, true], [8.74, KEY_D, false], [8.92, KEY_X, false],
	[15.35, KEY_X, true], [16.20, KEY_D, true], [16.30, KEY_D, false],
	[16.75, KEY_X, false], [FOLLOW_AT, KEY_C, true], [25.20, KEY_C, false],
]
const SHOTS := {
	"01_quick_preview": [1.08, false],
	"02_advanced_preview": [9.30, false],
	"03_line": [4.68, true],
	"04_square": [14.24, true],
	"05_ring": [23.70, true],
	"place_01_hold": [7.16, false],
	"place_02_released": [9.02, false],
	"place_03_aim": [9.32, false],
	"place_04_confirm": [9.77, false],
	"place_05_march": [10.20, false],
}

var output := ""
var quit_on_completion := false
var complete := false
var report := ""
var _previous := 0.0
var _previous_yaw := 0.0
var _orders: Array[Dictionary] = []
var _preview_press_orders: Array[Dictionary] = []
var _clicks: Array[Dictionary] = []
var _seen_order := 0
var _switches: Array[int] = []
var _following_at := -1.0
var _followers_near := 0
var _advance_start := Vector3.INF
var _advance_preview := Vector3.INF
var _advance_distance := 0.0
var _preview_distance := 0.0
var _captured := {}
var _capturing := false
var _overhead: SubViewport
var _overhead_camera: Camera3D


func prepare(arena) -> Error:
	# Keep the shared field and camera, with the red units at their starting positions.
	var shift := Vector3(3.0, 0, 2.95)
	arena.hero.position += shift
	for unit in arena.allies:
		unit.position += shift
	for unit in arena.enemies:
		unit.ai_ready_at = INF
	arena.prior_position = arena.hero.position
	arena.camera_target = arena.hero.position
	arena._look(Vector2(0.0, deg_to_rad(17.0)))
	arena._zoom(3.30)
	arena._update_camera(1.0)
	if output.is_empty():
		return OK
	var made := DirAccess.make_dir_recursive_absolute(output)
	if made != OK:
		return made
	_overhead = SubViewport.new()
	_overhead.name = "FormationOverhead"
	_overhead.size = Vector2i(arena.get_viewport().get_visible_rect().size)
	_overhead.world_3d = arena.get_viewport().find_world_3d()
	_overhead.render_target_update_mode = SubViewport.UPDATE_DISABLED
	arena.add_child(_overhead)
	_overhead_camera = Camera3D.new()
	_overhead_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_overhead_camera.size = 8.0
	_overhead.add_child(_overhead_camera)
	_overhead_camera.make_current()
	return OK


func input(arena, at: float) -> Vector3:
	var view := PI * 0.5 * smoothstep(5.00, 6.46, at)
	view += 0.22 * sin(PI * smoothstep(6.95, 9.54, at)) * sin(TAU * smoothstep(6.95, 9.54, at))
	view -= 0.36 * sin(PI * smoothstep(9.04, 9.65, at))
	arena._look(Vector2(view - _previous_yaw, 0.0))
	_previous_yaw = view
	if _previous < 4.85 and at >= 4.85:
		arena._zoom(-1.30)
	for key in KEYS:
		if _previous < float(key[0]) and at >= float(key[0]):
			var event := InputEventKey.new()
			event.physical_keycode = key[1]
			event.pressed = key[2]
			arena.formation.handle_key(event, true, at)
			if event.pressed and event.physical_keycode in [KEY_A, KEY_D]:
				_switches.append(arena.formation.selection)
	for click: float in PLACE_CLICKS:
		if _previous < click and at >= click:
			var formation: Formation = arena.formation
			_clicks.append({"time_s": _round(at), "released_preview": formation.placing and not formation.is_holding(),
				"orders_before": formation.order_number})
			var button := InputEventMouseButton.new()
			button.button_index = MOUSE_BUTTON_LEFT
			button.pressed = true
			arena._handle_gameplay_input(button, true)
	_previous = at
	if at >= 1.48 and at < 2.55:
		return Vector3(0.8, 0, 0.6)
	if at >= ADVANCE_AT and at < 19.00:
		if _advance_start == Vector3.INF:
			_advance_start = arena.hero.position
			_advance_preview = arena.formation.preview_center
		if arena.hero.position.distance_to(_advance_start) < 4.0:
			return Vector3.FORWARD
	if at >= 26.35 and at < 27.10:
		return Vector3.FORWARD
	return Vector3.ZERO


func observe(arena, at: float) -> void:
	if complete:
		return
	var formation: Formation = arena.formation
	if formation.order_number > _seen_order:
		_seen_order = formation.order_number
		var slot_locations: Array = []
		for unit in arena.allies:
			var slot: Vector3 = formation.assigned.get(unit, Vector3.INF)
			slot_locations.append(_vector(slot) if slot != Vector3.INF else null)
		var recorded := {
			"time_s": _round(at), "mode": "advanced" if formation.was_advanced else "quick", "order_number": _seen_order,
			"shape": Formation.SHAPE_NAMES[formation.shape], "center_m": _vector(formation.center),
			"heading": _vector(formation.heading), "yaw_deg": _round(rad_to_deg(arena.yaw)),
			"hero_m": _vector(arena.hero.position), "assigned_slots_m": slot_locations,
			"initial_max_slot_distance_m": _round(_slot_stats(arena).max_distance),
		}
		var before_click := (at >= 6.63 and at < PLACE_CLICKS[0]) or (at >= 15.35 and at < PLACE_CLICKS[1])
		if before_click:
			_preview_press_orders.append(recorded)
		else:
			_orders.append(recorded)
		if _orders.size() == 3:
			_advance_distance = _flat_distance(arena.hero.position, _advance_start)
			_preview_distance = _flat_distance(formation.preview_center, _advance_preview)
	if not _orders.is_empty() and formation.state != Formation.State.FOLLOW and _orders.back().order_number == _seen_order:
		var order: Dictionary = _orders.back()
		var stats := _slot_stats(arena)
		if not order.has("near_slot_time_s") and stats.near >= MIN_NEAR:
			order.near_slot_time_s = _round(at - formation.issued_at)
			order.near_slot_count = stats.near
			order.near_slot_max_distance_m = _round(stats.max_distance)
		if formation.state == Formation.State.HOLD and not order.has("settle_time_s") and stats.idle_aligned == stats.alive:
			order.settle_time_s = _round(at - formation.issued_at)
			order.settled_count = stats.alive
			order.settled_max_slot_distance_m = _round(stats.max_distance)
			order.settled_slot_distances_m = stats.distances
	elif not _orders.is_empty() and at >= FOLLOW_AT:
		if _following_at < 0.0:
			_following_at = at
		_followers_near = 0
		for unit in arena.allies:
			var point: Vector3 = arena.hero.position + arena.hero.basis * unit.formation
			if unit.health > 0 and _flat_distance(point, unit.position) < 0.50:
				_followers_near += 1
	if at < DURATION:
		return
	complete = true
	report = _check()
	if not output.is_empty():
		var log_file := FileAccess.open(output.path_join("formation_log.json"), FileAccess.WRITE)
		if log_file == null:
			report = "cannot write formation_log.json"
		else:
			log_file.store_string(JSON.stringify({
				"duration_s": _round(at), "orders": _orders, "preview_press_orders": _preview_press_orders, "placement_clicks": _clicks,
				"selection_changes": _switches.map(func(index: int) -> String: return Formation.SHAPE_NAMES[index]),
				"advance_with_x_m": _round(_advance_distance), "preview_travel_m": _round(_preview_distance),
				"follow_time_s": _round(_following_at), "followers_in_range": _followers_near,
				"result": report,
			}, "\t") + "\n")
	if quit_on_completion:
		if report.is_empty():
			print(validation_line())
			arena.get_tree().quit.call_deferred(0)
		else:
			arena._fail(report)


func capture_due(arena, at: float) -> void:
	if output.is_empty() or _capturing:
		return
	for key in SHOTS:
		var shot: Array = SHOTS[key]
		if at >= float(shot[0]) and not _captured.has(key):
			_captured[key] = true
			_capturing = true
			_capture.call_deferred(arena, key, shot[1])
			return


func _capture(arena, key: String, pair: bool) -> void:
	if pair:
		var formation: Formation = arena.formation
		_overhead_camera.look_at_from_position(formation.center + Vector3.UP * 15.0,
			formation.center, formation.heading)
		_overhead.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var game: Image = arena.get_viewport().get_texture().get_image()
	if pair:
		var overhead_image := _overhead.get_texture().get_image()
		var side_by_side := Image.create_empty(game.get_width() * 2, game.get_height(), false, game.get_format())
		side_by_side.blit_rect(game, Rect2i(Vector2i.ZERO, game.get_size()), Vector2i.ZERO)
		side_by_side.blit_rect(overhead_image, Rect2i(Vector2i.ZERO, overhead_image.get_size()), Vector2i(game.get_width(), 0))
		game = side_by_side
	if game.save_png(output.path_join(key + ".png")) != OK:
		arena._fail("Cannot save formation screenshot " + key)
	_capturing = false


func _slot_stats(arena) -> Dictionary:
	var stats := {"near": 0, "alive": 0, "idle_aligned": 0, "max_distance": 0.0, "distances": []}
	var formation: Formation = arena.formation
	for unit: Unit in arena.allies:
		if unit.health <= 0:
			stats.distances.append(null)
			continue
		var slot: Vector3 = formation.assigned[unit]
		var direction: Vector3 = formation.assigned_directions[unit]
		var distance := _flat_distance(unit.position, slot)
		stats.distances.append(_round(distance))
		stats.max_distance = maxf(stats.max_distance, distance)
		stats.alive += 1
		stats.near += int(distance < 0.50)
		stats.idle_aligned += int(unit.action == Unit.Action.IDLE and unit.basis.z.dot(direction) > cos(deg_to_rad(3.0)))
	return stats


func _check() -> String:
	if not _preview_press_orders.is_empty():
		return "long X holds issued a tap order before the preview was confirmed: " + JSON.stringify(_preview_press_orders)
	if _clicks.size() != 2 or not _clicks[0].released_preview or not _clicks[1].released_preview \
			or _clicks[0].orders_before != 1 or _clicks[1].orders_before != 2:
		return "X release did not keep an uncommitted placement: " + JSON.stringify(_clicks)
	if _orders.size() != 3 or _orders[0].mode != "quick" or _orders[1].mode != "advanced" or _orders[2].mode != "advanced":
		return "missing quick or advanced orders: " + JSON.stringify(_orders)
	var quick: Dictionary = _orders[0]
	if quick.get("near_slot_count", 0) < MIN_NEAR or quick.get("near_slot_time_s", INF) > 6.0:
		return "quick order did not place 22 living units within 0.50 m in 6 s: " + JSON.stringify(quick)
	if _switches != [Formation.Shape.RING, Formation.Shape.LINE, Formation.Shape.SQUARE, Formation.Shape.RING] \
			or _orders[0].shape != "一字横阵" or _orders[1].shape != "方阵" or _orders[2].shape != "圆阵" \
			or absf(_orders[1].yaw_deg - 90.0) > 1.0:
		return "advanced selection or heading was not committed: " + JSON.stringify(_orders)
	for order in _orders:
		if order.get("settled_count", 0) != Formation.CAPACITY:
			return "formation failed to settle: " + JSON.stringify(order)
	if absf(_advance_distance - 4.0) > 0.35 or _preview_distance < 3.0:
		return "held-X movement outside expected range: moved %.2f m, preview %.2f m" % [_advance_distance, _preview_distance]
	if _following_at < 0.0 or _followers_near < MIN_NEAR:
		return "C did not resume follow: entered at %.2f s, followers in range %d" % [_following_at, _followers_near]
	return ""


func validation_line() -> String:
	return "VALIDATED formation quick %d/24 within 0.50 m at %.3f s; X release then click placed square and ring; X+W %.3f m; C follow %d/24" % [
		_orders[0].near_slot_count, _orders[0].near_slot_time_s, _advance_distance, _followers_near]


static func validate(host: Node3D) -> String:
	# Run the same fixed input on a fresh field so the mount replay keeps its own battle state.
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(1280, 800)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	host.add_child(viewport)
	var scene := load("res://arena.tscn") as PackedScene
	var test = scene.instantiate()
	var fixture = load("res://scripts/formation_replay.gd").new()
	test.formation_replay = fixture
	viewport.add_child(test)
	test.set_process(false)
	test.set_physics_process(false)
	var delta := 1.0 / 60.0
	for i in int(DURATION * 60) + 2:
		test._physics_process(delta)
		test._update_camera(delta)
		test.formation.draw_preview(test.raw_clock, test.hero.position, test.yaw, test._camera_pitch())
		if fixture.complete:
			break
	viewport.queue_free()
	if not fixture.complete:
		return "formation validation replay did not finish"
	if fixture.report.is_empty():
		print(fixture.validation_line())
	return fixture.report


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))


static func _round(value: float) -> float:
	return snappedf(value, 0.001)


static func _vector(value: Vector3) -> Array[float]:
	return [_round(value.x), _round(value.y), _round(value.z)]
