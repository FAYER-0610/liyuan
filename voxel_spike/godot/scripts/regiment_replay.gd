extends RefCounted

const Formation = preload("res://scripts/formation.gd")
const SpearPose = preload("res://scripts/poses/spear_shield_pose.gd")
const Regiment = preload("res://scripts/regiments/melee_regiment.gd")
const Unit = preload("res://scripts/unit.gd")

const END_AT := 37.0
const SHOTS := {
	"01_follow_march": 1.4, "02_follow_march": 2.06,
	"03_follow_idle": 2.92, "04_follow_idle": 3.50,
	"05_line_deploy": 5.36, "06_line_ready": 7.31,
	"07_square_deploy": 8.67, "08_square_ready": 10.86,
	"09_ring_deploy": 12.62, "10_ring_ready": 14.70,
	"11_ring_brace": 16.50, "12_ring_repel": 18.12,
	"13_rising": 19.41, "14_standing": 20.31,
	"15_line_brace_lower": 24.28, "16_line_brace_ready": 25.44,
	"17_advance_contact": 28.32, "18_advance_front": 29.88,
	"19_ring_brace_overhead": 16.55, "20_line_brace_overhead": 25.47,
	"21_square_advance_overhead": 35.24, "22_ring_brace_low": 16.58,
}

var host: Node3D
var output := ""
var auto_attack_only := false
var auto_soldier: Unit
var auto_foe: Unit
var previous := 0.0
var complete := false
var failure := ""
var shot_done := {}
var capturing := false
var overview: SubViewport
var overview_camera: Camera3D
var orders: Array[String] = []
var runner: Unit
var runner_moving := false
var runner_face := Vector3.FORWARD
var ahead := 0
var advance_targets := 0
var advance_hits := 0
var advance_distance := 0.0
var advance_drift := 0.0
var front_gaps: Array[float] = []
var march_carry := {}


func prepare(arena: Node3D) -> Error:
	host = arena
	if not output.is_empty():
		var result := DirAccess.make_dir_recursive_absolute(output)
		if result != OK:
			return result
		overview = SubViewport.new()
		overview.size = Vector2i(1280, 800)
		overview.world_3d = host.get_viewport().find_world_3d()
		overview.render_target_update_mode = SubViewport.UPDATE_DISABLED
		host.add_child(overview)
		overview_camera = Camera3D.new()
		overview.add_child(overview_camera)
		overview_camera.make_current()
		overview_camera.fov = 60.0
	if auto_attack_only:
		_stage(Vector3(0, 0, 14))
		_formation(KEY_F1, "LINE   /   AUTOMATIC THRUST")
		return OK
	_stage(Vector3(0, 0, 16.45))
	host.hud.announce("FOLLOW   /   6 × 4", host.clock, 3.8)
	return OK


func input(at: float) -> Vector3:
	if auto_attack_only:
		_auto_attack_input(at)
		return Vector3.ZERO
	var move := Vector3.ZERO
	if at < 3.9:
		_look(1.53)
		if at > 0.3 and at < 2.34:
			move = Vector3.FORWARD.rotated(Vector3.UP, -host.yaw) * 0.4
	if _crossed(at, 3.95):
		_look(0)
	if _crossed(at, 4.04):
		_formation(KEY_F1, "F1   /   LINE")
	if at > 4.8 and at < 7.7:
		_look(0.58 * smoothstep(4.8, 5.6, at) * (1.0 - smoothstep(7.50, 7.69, at)))
	if _crossed(at, 7.75):
		_formation(KEY_F2, "F2   /   SQUARE")
	if _crossed(at, 11.43):
		_formation(KEY_F3, "F3   /   RING")
	if _crossed(at, 15.38):
		host.queue_action("regiment_1")
		host.hud.announce("1   /   BRACE", host.clock, 3.0)
	if _crossed(at, 17.24):
		for soldier: Unit in host.formation.assigned:
			var direction: Vector3 = host.formation.assigned_directions[soldier]
			if direction.dot(Vector3.FORWARD) > 0.99:
				var tip := soldier.weapon_tip()
				tip.y = 0.0
				runner_face = direction
				runner = _enemy(0, tip + runner_face * 2.05, 130)
				runner_moving = true
				break
	if runner_moving and not runner.can_move():
		runner_moving = false
		host.hud.announce("BRACE   /   GUARD STOPPED", host.clock, 1.25)
	if _crossed(at, 19.18):
		host.queue_action("regiment_1")
		host.hud.announce("1   /   STAND", host.clock, 1.75)
	if _crossed(at, 21.1) and runner != null:
		runner.health = 0
		runner.hide()
	if _crossed(at, 21.30):
		_formation(KEY_F1, "F1   /   LINE")
	if _crossed(at, 24.13):
		host.queue_action("regiment_1")
		host.hud.announce("LINE   /   BRACE", host.clock, 2.0)
	if at >= 23.50 and at < 30.15:
		var brace_view := 2.42 * smoothstep(23.50, 24.25, at)
		_look(lerpf(brace_view, 0.57, smoothstep(25.55, 26.50, at)))
	if _crossed(at, 26.24):
		var center: Vector3 = host.formation.center
		for i in 7:
			_enemy(i, center + Vector3((i - 3) * 1.10, 0, -2.20 - 2.10 * float(i % 2)), 130)
	if _crossed(at, 26.55):
		host.queue_action("regiment_2")
		host.hud.announce("2   /   ADVANCE", host.clock, 3.9)
	if at >= 27.17 and host.regiment.phase == &"advancing" and at < 31.0:
		move = Vector3.FORWARD.rotated(Vector3.UP, -host.yaw) * 0.5
	if _crossed(at, 31.98):
		_stage(Vector3(0, 0, 14))
	if _crossed(at, 32.22):
		_formation(KEY_F2, "F2   /   SQUARE")
	if _crossed(at, 34.18):
		host.queue_action("regiment_2")
		host.hud.announce("SQUARE   /   ADVANCE", host.clock, 2.4)
	previous = at
	return move


func observe(at: float) -> void:
	if complete:
		return
	if auto_attack_only:
		_observe_auto_attack(at)
		return
	if host.formation.order_number > orders.size():
		orders.append(Formation.SHAPE_NAMES[host.formation.shape])
	if at >= 27.2 and at < 31.9 and host.regiment.phase == &"advancing":
		for soldier: Unit in host.formation.assigned:
			advance_drift = maxf(advance_drift, soldier.position.distance_to(host.formation.assigned[soldier]))
	if at >= 27.2 and at < 31.9 and not host.regiment.skill(&"shield_advance").end_gaps.is_empty():
		front_gaps = host.regiment.skill(&"shield_advance").end_gaps.duplicate()
		advance_targets = front_gaps.size()
		ahead = front_gaps.filter(func(margin: float) -> bool: return margin >= -0.50).size()
		advance_hits = host.regiment.skill(&"shield_advance").hits
		advance_distance = host.regiment.skill(&"shield_advance").distance
	if at < END_AT:
		return
	complete = true
	var report := {"fps": 60, "shots": shot_done, "shapes": orders, "march_carry": march_carry,
		"repelled": host.regiment.skill(&"brace").repel_hits, "advance_hits": advance_hits, "advance_m": advance_distance,
		"advance_slot_drift_m": advance_drift,
		"at_front_count": ahead, "target_count": advance_targets, "front_gaps_m": front_gaps,
		"default_pitch_deg": host._camera_pitch(), "default_distance_m": host.camera_distance}
	if orders != ["一字横阵", "方阵", "圆阵", "一字横阵", "方阵"] or host.regiment.skill(&"brace").repel_hits != 1 \
			or advance_targets < 5 or ahead < ceili(advance_targets * 0.80) or absf(advance_distance - 6.0) > 0.02 \
			or advance_drift > 0.40 or shot_done.size() != SHOTS.size():
		failure = "Regiment replay missed a formation, repel, advance or capture"
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("regiment_showcase.json"), FileAccess.WRITE)
		if file == null:
			failure = "Cannot save regiment showcase JSON"
		else:
			file.store_string(JSON.stringify(report, "\t", false) + "\n")
	print("REGIMENT SHOWCASE ", JSON.stringify(report))


func capture_due(at: float) -> void:
	if output.is_empty() or capturing or auto_attack_only:
		return
	for label: String in SHOTS:
		if not shot_done.has(label) and at >= SHOTS[label]:
			capturing = true
			_capture.call_deferred(label)
			return


func _auto_attack_input(at: float) -> void:
	if _crossed(at, 3.9):
		auto_soldier = host.formation.assigned.keys()[0]
		for ally: Unit in host.formation.assigned:
			if ally.position.x < auto_soldier.position.x:
				auto_soldier = ally
		_auto_attack_target(50.0, 1.8)
	if _crossed(at, 5.3):
		auto_foe.health = 0
		auto_foe.hide()
		host.queue_action("regiment_1")
	if _crossed(at, 6.2):
		_auto_attack_target(35.0, 1.9)
	previous = at


func _auto_attack_target(angle: float, distance: float) -> void:
	var forward: Vector3 = host.formation.assigned_directions[auto_soldier]
	auto_foe = _enemy(0, auto_soldier.position + forward.rotated(Vector3.UP, deg_to_rad(angle)) * distance, 100)


func _observe_auto_attack(at: float) -> void:
	if auto_foe != null and auto_foe.health > 0 and auto_foe.health < 100 and auto_soldier.strike and not capturing:
		var label := "02_braced_side_thrust" if auto_soldier.spear_braced else "01_standing_side_thrust"
		if not shot_done.has(label):
			capturing = true
			_capture_auto_attack.call_deferred(label, at)
	if at < 7.5 or capturing:
		return
	complete = true
	if shot_done.size() != 2:
		failure = "Auto attack showcase missed a standing or braced hit"
	var file := FileAccess.open(output.path_join("auto_attack_showcase.json"), FileAccess.WRITE)
	if file == null:
		failure = "Cannot save auto attack showcase report"
	else:
		file.store_string(JSON.stringify(shot_done, "\t", false) + "\n")
	print("REGIMENT AUTO ATTACK SHOWCASE ", JSON.stringify(shot_done))


func _capture_auto_attack(label: String, at: float) -> void:
	var forward: Vector3 = host.formation.assigned_directions[auto_soldier]
	var toward := auto_foe.position - auto_soldier.position
	var shaft := auto_soldier.weapon_tip() - auto_soldier.pose_weapon.to_global(SpearPose.BUTT)
	var target := auto_soldier.position.lerp(auto_foe.position, 0.48) + Vector3.UP * 0.40
	var view := (forward * 0.88 - Vector3.UP.cross(forward) * 0.58 + Vector3.UP * 0.66).normalized()
	overview_camera.look_at_from_position(target + view * 3.30, target)
	overview.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	if overview.get_texture().get_image().save_png(output.path_join(label + ".png")) != OK:
		host._fail("Cannot save " + label)
	shot_done[label] = {"time_s": at, "damage": 100 - auto_foe.health,
		"target_yaw_deg": rad_to_deg(Vector2(forward.z, forward.x).angle_to(Vector2(toward.z, toward.x))),
		"body_yaw_deg": rad_to_deg(Vector2(forward.z, forward.x).angle_to(Vector2(auto_soldier.basis.z.z, auto_soldier.basis.z.x))),
		"spear_yaw_deg": rad_to_deg(Vector2(forward.z, forward.x).angle_to(Vector2(shaft.z, shaft.x)))}
	capturing = false


func _capture(label: String) -> void:
	var pitch: float = host._camera_pitch()
	var view: Viewport = host.get_viewport()
	if label.contains("follow_march") or label.contains("follow_idle"):
		var rearward := 0
		var vertical := 0
		for soldier: Unit in host.allies:
			var shaft := (soldier.weapon_tip() - soldier.pose_weapon.to_global(SpearPose.BUTT)).normalized()
			rearward += int(shaft.dot(soldier.basis.z) < -0.60 and absf(shaft.y - 0.7071) < 0.11)
			vertical += int(shaft.y > 0.99)
		march_carry[label] = {"rearward": rearward, "vertical": vertical}
	if label.ends_with("overhead") or label.ends_with("_low"):
		var target: Vector3 = host.formation.center
		pitch = 25.0 if label.ends_with("_low") else 70.0
		var angle := deg_to_rad(pitch)
		var direction := Vector3(0.0, sin(angle), -cos(angle))
		var distance := 15.9 if label.begins_with("20") else (5.6 if pitch < 30.0 else 8.6)
		overview_camera.look_at_from_position(target + direction * distance, target)
		overview.render_target_update_mode = SubViewport.UPDATE_ONCE
		view = overview
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	if image.save_png(output.path_join(label + ".png")) != OK:
		host._fail("Cannot save " + label)
	shot_done[label] = {"time_s": host.raw_clock, "pitch_deg": pitch}
	capturing = false


func _stage(at: Vector3) -> void:
	host.regiment.follow()
	host.regiment.skill(&"brace").remaining = 0.0
	host.regiment.skill(&"shield_advance").remaining = 0.0
	host.hero.position = at
	host.hero.rotation.y = PI
	host.hero.clear_control(false)
	host.hero.control_push = Vector3.ZERO
	host.hero.action = Unit.Action.IDLE
	host.hero.health = 164
	host.yaw = 0.0
	host.ground_velocity = Vector3.ZERO
	host.camera_target = at
	host.prior_position = at
	for soldier: Unit in host.allies:
		soldier.position = at + host.hero.basis * soldier.formation
		_reset_unit(soldier, 135)
		soldier.rotation.y = PI
		soldier.ai_ready_at = 0.0
	for unit: Unit in host.enemies:
		_reset_unit(unit, 0)
		unit.hide()


func _enemy(index: int, at: Vector3, health: int) -> Unit:
	var unit: Unit = host.enemies[index]
	unit.position = at
	_reset_unit(unit, health)
	unit.show()
	unit.rotation.y = 0.0
	unit.ai_ready_at = INF
	return unit


func _reset_unit(unit: Unit, health: int) -> void:
	unit.clear_control(false)
	unit.control_push = Vector3.ZERO
	unit.recoil = Vector3.ZERO
	unit.ai_target = null
	unit.health = health
	unit.max_health = health
	unit.action = Unit.Action.IDLE
	unit.guard_value = unit.guard_max
	unit.guard_hit_at = -INF
	unit.guard_pressed = false


func _formation(key: Key, label: String) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	host.formation.handle_key(event, true, host.raw_clock)
	host.hud.announce(label, host.clock, 2.65)


func _look(yaw: float) -> void:
	host._look(Vector2(yaw - host.yaw, 0.0))


func _crossed(at: float, target: float) -> bool:
	return previous < target and at >= target
