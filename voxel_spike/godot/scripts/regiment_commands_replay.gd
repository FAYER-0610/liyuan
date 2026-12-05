extends "res://scripts/regiment_replay.gd"

const FINISH := 20.25
const FIRST_BRACE := 1.80
const FOLLOW_AT := 3.55
const FOLLOW_BRACE := 6.70
const DOUBLE_TAPS := [8.55, 10.65, 12.75, 14.85]
const COMMAND_SHOTS := {
	"01_free_attack": 1.76,
	"02_free_brace": 2.62,
	"03_follow_brace": 7.68,
	"04_x_square": 10.46,
	"05_x_ring": 12.56,
	"06_x_line": 14.66,
	"07_x_square_again": 16.89,
	"08_x_placed": 19.40,
}

var before_brace := {}
var cycle: Array[String] = []
var free_yaw_error := INF
var follow_yaw_error := INF
var tracked_foes := 0
var placement := {}


func prepare(arena: Node3D) -> Error:
	host = arena
	_stage(Vector3(0.0, 0.0, 12.0))
	_look(-PI * 0.5)
	host._look(Vector2(0.0, deg_to_rad(33.0)))
	host._zoom(10.0)
	host._update_camera(1.0)
	return DirAccess.make_dir_recursive_absolute(output) if not output.is_empty() else OK


func input(at: float) -> Vector3:
	var framing := 2.6 * (1.0 - smoothstep(7.95, 8.55, at))
	host.camera_target = host.hero.position + Vector3.LEFT * framing
	if _crossed(at, 0.65):
		var center := host.regiment.free_center() as Vector3
		_enemy(0, center + Vector3(-3.5, 0.0, -4.2), 100)
		_enemy(1, center + Vector3(5.0, 0.0, -1.0), 100)
		_enemy(2, center + Vector3(1.2, 0.0, 5.0), 100)
		_key(KEY_V, true)
		host.hud.announce("V  /  FREE ATTACK", host.clock, 1.1)
	if _crossed(at, FIRST_BRACE):
		for soldier: Unit in host.allies:
			before_brace[soldier] = soldier.basis.z
		host.queue_action("regiment_1")
		host.hud.announce("1  /  BRACE IN EACH SOLDIER'S DIRECTION", host.clock, 1.6)
	if _crossed(at, FOLLOW_AT):
		for i in 3:
			var foe: Unit = host.enemies[i]
			foe.health = 0
			foe.hide()
		_key(KEY_C, true)
		host.hud.announce("C  /  FOLLOW", host.clock, 2.7)
	if _crossed(at, FOLLOW_BRACE):
		host.queue_action("regiment_1")
		host.hud.announce("1  /  BRACE TOWARD HERO'S FACING", host.clock, 1.6)
	for tap: float in DOUBLE_TAPS:
		for offset: float in [0.0, 0.20]:
			if _crossed(at, tap + offset):
				_key(KEY_X, true)
			if _crossed(at, tap + offset + 0.08):
				_key(KEY_X, false)
	if _crossed(at, 17.20):
		placement.orders_at_hold = host.formation.order_number
		_key(KEY_X, true)
	if _crossed(at, 17.80):
		_key(KEY_X, false)
	if _crossed(at, 18.05):
		_key(KEY_D, true)
	if at >= 18.15:
		_look(lerpf(-PI * 0.5, -PI * 0.75, smoothstep(18.15, 18.65, at)))
	if _crossed(at, 18.85):
		placement.active_at_click = host.formation.placing and not host.formation.is_holding()
		placement.orders_at_click = host.formation.order_number
		var button := InputEventMouseButton.new()
		button.button_index = MOUSE_BUTTON_LEFT
		button.pressed = true
		host._handle_gameplay_input(button, true)
	previous = at
	return Vector3.ZERO


func observe(at: float) -> void:
	if complete:
		return
	var formation: Formation = host.formation
	var regiment: Regiment = host.regiment
	if at > 1.4 and at < FIRST_BRACE:
		var targets := {}
		for soldier: Unit in host.allies:
			if soldier.ai_target != null:
				targets[soldier.ai_target] = true
		tracked_foes = maxi(tracked_foes, targets.size())
	if regiment.phase in [&"lowering", &"braced"] and not before_brace.is_empty() and at < FOLLOW_AT:
		if is_inf(free_yaw_error):
			free_yaw_error = 0.0
		for soldier: Unit in before_brace:
			free_yaw_error = maxf(free_yaw_error, rad_to_deg(soldier.basis.z.angle_to(before_brace[soldier])))
	if regiment.phase == &"braced" and at > FOLLOW_BRACE:
		follow_yaw_error = 0.0
		for soldier: Unit in host.allies:
			follow_yaw_error = maxf(follow_yaw_error, rad_to_deg(soldier.basis.z.angle_to(host.hero.basis.z)))
	for i in DOUBLE_TAPS.size():
		if at >= DOUBLE_TAPS[i] + 0.9 and cycle.size() == i:
			cycle.append(Formation.SHAPE_LABELS[formation.shape])
	if at < FINISH:
		return
	complete = true
	if tracked_foes != 3 or free_yaw_error > 3.0 or follow_yaw_error > 3.0 or cycle != ["Square", "Ring", "Line", "Square"]:
		failure = "Command replay missed its free targets, brace headings or X cycle"
	placement.orders_after_click = formation.order_number
	placement.confirmed_shape = Formation.SHAPE_LABELS[formation.shape]
	if not placement.active_at_click or placement.orders_at_click != placement.orders_at_hold \
			or placement.orders_after_click != placement.orders_at_click + 1 or placement.confirmed_shape != "Ring":
		failure = "Command replay missed its X release and click placement"
	var report := {"fps": 60, "tracked_foes": tracked_foes, "free_brace_max_yaw_delta_deg": free_yaw_error,
		"follow_brace_max_hero_error_deg": follow_yaw_error, "camera_yaw_deg": rad_to_deg(host.yaw), "x_cycle": cycle,
		"placement": placement, "shots": shot_done}
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("commands_replay.json"), FileAccess.WRITE)
		if file == null or shot_done.size() != COMMAND_SHOTS.size():
			failure = "Cannot save all command replay evidence"
		else:
			file.store_string(JSON.stringify(report, "\t", false) + "\n")
	print("REGIMENT COMMANDS REPLAY ", JSON.stringify(report))


func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	host.formation.handle_key(event, true, host.raw_clock)


func capture_due(at: float) -> void:
	if output.is_empty() or capturing:
		return
	for label: String in COMMAND_SHOTS:
		if at >= COMMAND_SHOTS[label] and not shot_done.has(label):
			capturing = true
			_capture.call_deferred(label)
			return
