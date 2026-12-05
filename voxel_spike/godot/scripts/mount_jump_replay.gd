extends RefCounted

const Jump = preload("res://scripts/mount_jump.gd")
const Riding = preload("res://scripts/riding.gd")
const Unit = preload("res://scripts/unit.gd")
const CombatControl = preload("res://scripts/control.gd")

const FIRST_JUMP := 2.20
const SECOND_JUMP := 4.63
const AIR_SLASH := 2.49
const AIR_Q := 4.98
const SIDE_JUMP := 1.20
const RESPONSE_STRIKE := 2.20
const RESPONSE_JUMP := 2.90
const SIDE_SAMPLES := {
	"01_windup": [Jump.Phase.CROUCH, 4],
	"02_takeoff": [Jump.Phase.AIR, 0],
	"03_rise": [Jump.Phase.AIR, 10],
	"04_apex": [Jump.Phase.AIR, 21],
	"05_descent": [Jump.Phase.AIR, 34],
	"06_landing": [Jump.Phase.LAND, 4],
}

var output := ""
var side := false
var response := false
var move := Vector3.ZERO
var sprint := false
var previous := 0.0
var phase := Jump.Phase.GROUND
var phase_frames := {}
var transitions: Array[Dictionary] = []
var complete := false
var failure := ""
var row: Array[Unit] = []
var slash_target: Unit
var q_target: Unit
var q_saddle_height := 0.0
var closest_row_pass := INF
var response_guard: Unit
var response_damage := 0
var response_hit_at := -1.0
var response_air_at := -1.0
var response_peak_speed_error := 0.0
var response_landing_yaw := 0.0
var response_landing_error := INF
var response_takeoff_yaw := 0.0
var response_expected_yaw := 0.0


func prepare(host: Node3D) -> Error:
	host.hero.position = Vector3(0, 0, 18 if response else 13)
	host.prior_position = host.hero.position
	host.camera_target = host.hero.position
	for unit: Unit in host.units:
		if unit != host.hero:
			unit.ai_ready_at = INF
			unit.health = 0
			unit.hide()
	if response:
		response_guard = host.enemies[0]
	elif side:
		host.yaw = PI / 2.0
		host.pitch_offset = -8.0
	else:
		for x in [-1.72, 0.0, 1.72]:
			row.append(_place_guard(host.enemies[row.size()], Vector3(x, 0, 3.27)))
		slash_target = row[0]
		q_target = _place_guard(host.enemies[3], Vector3(2.42, 0, -6.08))
	return DirAccess.make_dir_recursive_absolute(output) if not output.is_empty() else OK


func input(host: Node3D, at: float) -> void:
	if _crossed(at, 0.25):
		host.queue_action("b")
	if response:
		_response_input(host, at)
		previous = at
		return
	if side:
		if _crossed(at, SIDE_JUMP):
			host.queue_action("jump")
		previous = at
		return
	move = Vector3.FORWARD.rotated(Vector3.UP, -host.yaw) if at >= 1.0 and at < 2.85 else Vector3.ZERO
	sprint = at >= 1.0 and at < 2.85
	if _crossed(at, FIRST_JUMP):
		host.queue_action("jump")
		host.hud.announce("SPRINT + SPACE  /  CLEAR THE LINE", host.clock, 0.42)
	if _crossed(at, AIR_SLASH):
		host.queue_action("attack")
		host.hud.announce("AIRBORNE  /  MOUNTED SLASH", host.clock, 0.95)
	if _crossed(at, SECOND_JUMP):
		host.queue_action("jump")
		host.hud.announce("SPACE  /  SECOND JUMP", host.clock, 0.32)
	if _crossed(at, AIR_Q):
		host.queue_action("q")
		host.hud.announce("AIRBORNE  /  Q + TURN CAMERA", host.clock, 0.65)
	var yaw := -PI * 0.5 * smoothstep(AIR_Q, AIR_Q + 0.21, at)
	host._look(Vector2(yaw - host.yaw, 0.0))
	previous = at


func observe(host: Node3D, at: float) -> void:
	var riding: Riding = host.riding
	var frame := roundi(at * 60.0)
	phase = riding.jump.phase
	if response:
		_response_observe(host, at, frame)
		return
	if side:
		for name: String in SIDE_SAMPLES:
			var sample: Array = SIDE_SAMPLES[name]
			if phase == sample[0] and roundi(riding.jump.age * 60.0) == sample[1] and not phase_frames.has(name):
				phase_frames[name] = {"frame": frame, "time_s": at, "height_m": riding.horse.position.y}
	else:
		if riding.jump.phase == Jump.Phase.AIR and not riding.jump.detached and at < SECOND_JUMP:
			closest_row_pass = minf(closest_row_pass, host.hero.position.distance_to(row[1].position))
		if riding.q_takeoff_at == at and riding.jump.detached:
			q_saddle_height = riding.leap_height
	if at < (2.45 if side else 6.35):
		return
	complete = true
	var report := {"fps": 60, "side_view": side, "transitions": transitions, "pose_frames": phase_frames}
	if side:
		if phase_frames.size() != SIDE_SAMPLES.size():
			failure = "Mount jump side replay missed a pose"
		print("MOUNT JUMP SIDE REPLAY ", JSON.stringify(phase_frames))
	else:
		report.merge({"ram_count": riding.charge_count, "closest_center_guard_m": closest_row_pass,
			"center_guard_health": row[1].health, "air_slash_damage": 120 - slash_target.health,
			"air_q_damage": 120 - q_target.health, "q_saddle_height_m": q_saddle_height,
			"q_air_s": riding.q_landed_at - riding.q_takeoff_at,
			"q_heading_error_deg": rad_to_deg(riding.last_q_forward.angle_to(Vector3.RIGHT))})
		if (transitions.size() != 6 or closest_row_pass > 0.17 or riding.charge_count != 0 or row[1].health != 120
			or report.air_slash_damage != 23 or report.air_q_damage != 47 or q_saddle_height <= 1.50
			or report.q_heading_error_deg > 5.0):
			failure = "Mount jump replay missed required action or hit"
		print("MOUNT JUMP REPLAY ", JSON.stringify(report))
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("side_replay.json" if side else "jump_replay.json"), FileAccess.WRITE)
		if file == null:
			failure = "Cannot save mounted jump replay evidence"
		else:
			file.store_string(JSON.stringify(report, "\t", false) + "\n")


func _response_input(host: Node3D, at: float) -> void:
	var rider: Unit = host.hero
	var riding: Riding = host.riding
	move = Vector3.ZERO
	if at >= 1.0 and response_air_at < 0.0:
		move = Vector3.FORWARD
	elif phase in [Jump.Phase.LAND, Jump.Phase.GROUND] and response_air_at >= 0.0:
		move = Vector3.BACK.rotated(Vector3.UP, response_landing_yaw - host.yaw)
	if _crossed(at, RESPONSE_STRIKE - 0.05):
		_place_guard(response_guard, rider.position + rider.basis.x * 1.22 + riding.actual * 0.05)
	if _crossed(at, RESPONSE_STRIKE):
		var toward := rider.position - response_guard.position
		response_guard.rotation.y = atan2(toward.x, toward.z)
		response_guard.request_attack()
		response_guard.elapsed = response_guard.attack_release() - 0.5 / 60.0
		response_guard.ai_target = rider
		host.hud.announce("GUARD STRIKE   /   KEEP RUNNING", host.clock, 0.60)
	if _crossed(at, RESPONSE_JUMP):
		host.queue_action("jump")
	if response_air_at >= 0.0:
		var yaw := PI / 2.0 * smoothstep(response_air_at + 0.04, response_air_at + 0.24, at)
		host._look(Vector2(yaw - host.yaw, 0.0))


func _response_observe(host: Node3D, at: float, frame: int) -> void:
	var riding: Riding = host.riding
	var rider: Unit = host.hero
	if response_hit_at < 0.0 and rider.control_source == CombatControl.State.STAGGER_WEAK:
		response_damage = rider.max_health - rider.health
		response_hit_at = at
	if frame in [131, 136]:
		var key := "before_hit" if frame == 131 else "after_hit"
		phase_frames[key] = {"frame": frame, "time_s": at, "speed_mps": Vector2(riding.actual.x, riding.actual.z).length(),
			"control": CombatControl.State.keys()[rider.control_state]}
		if not output.is_empty():
			_save_response_frame.call_deferred(host, key)
	if phase == Jump.Phase.AIR:
		if response_air_at < 0.0:
			response_air_at = at
			response_takeoff_yaw = rider.rotation.y
			response_expected_yaw = rider.rotation.y
			host.hud.announce("AIRBORNE   /   CAMERA ONLY", host.clock, 0.70)
		else:
			_response_expected_heading(host, riding.jump.turn_limit)
		var speed := Vector2(riding.actual.x, riding.actual.z).length()
		response_peak_speed_error = maxf(response_peak_speed_error, absf(speed / riding.jump_start_speed - 1.0))
	elif phase == Jump.Phase.LAND and roundi(riding.jump.age * 60.0) == 0:
		_response_expected_heading(host, riding.jump.turn_limit)
		response_landing_yaw = rider.rotation.y
		response_landing_error = rad_to_deg(absf(angle_difference(response_landing_yaw, response_expected_yaw)))
	if at < 4.45:
		return
	complete = true
	var held_error := rad_to_deg(absf(angle_difference(response_landing_yaw, rider.rotation.y)))
	var turn_deg := rad_to_deg(absf(angle_difference(response_takeoff_yaw, response_landing_yaw)))
	var report := {"fps": 60, "guard_damage": response_damage, "guard_hit_s": response_hit_at, "frames": phase_frames,
		"takeoff_s": response_air_at, "jump_speed_mps": riding.jump_start_speed, "air_speed_max_error_ratio": response_peak_speed_error,
		"camera_turn_deg": rad_to_deg(host.yaw), "landing_turn_deg": turn_deg, "landing_error_deg": response_landing_error,
		"heading_hold_error_deg": held_error, "transitions": transitions}
	if response_damage != 5 or phase_frames.size() != 2 or phase_frames.before_hit.control != "NONE" \
			or phase_frames.after_hit.control != "STAGGER_WEAK" or phase_frames.after_hit.speed_mps < phase_frames.before_hit.speed_mps * 0.95 \
			or response_air_at < 0.0 or response_landing_error > 5.0 or turn_deg > 90.0 or held_error > 5.0 or response_peak_speed_error > 0.02:
		failure = "Mount response replay missed the guard hit or camera turn"
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("response_replay.json"), FileAccess.WRITE)
		if file == null:
			failure = "Cannot save mounted response evidence"
		else:
			file.store_string(JSON.stringify(report, "\t", false) + "\n")
	print("MOUNT RESPONSE REPLAY ", JSON.stringify(report))


func _response_expected_heading(host: Node3D, rate: float) -> void:
	var aim: Vector3 = host.stage.reticle_heading(host.yaw, host._camera_pitch())
	var difference := angle_difference(response_expected_yaw, atan2(aim.x, aim.z))
	response_expected_yaw += clampf(difference, -rate / 60.0, rate / 60.0)


func _save_response_frame(host: Node3D, key: String) -> void:
	await RenderingServer.frame_post_draw
	var frame := host.get_viewport().get_texture().get_image()
	if frame.save_png(output.path_join(key + ".png")) != OK:
		host._fail("Cannot save mounted response frame " + key)


func event(key: String, at: float, riding: Riding) -> void:
	if key in ["horse_jump_windup", "horse_jump_air", "horse_jump_land"]:
		transitions.append({"phase": Jump.Phase.keys()[riding.jump.phase], "frame": roundi(at * 60.0),
			"time_s": at, "height_m": riding.jump.height(), "speed_mps": riding.jump.speed,
			"detached": riding.jump.detached})


func _crossed(at: float, target: float) -> bool:
	return previous < target and at >= target


func _place_guard(unit: Unit, point: Vector3) -> Unit:
	unit.position = point
	unit.rotation.y = 0.0
	unit.health = 120
	unit.max_health = 120
	unit.show()
	return unit
