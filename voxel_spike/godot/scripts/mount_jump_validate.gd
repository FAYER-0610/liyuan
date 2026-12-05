extends RefCounted

const CombatControl = preload("res://scripts/control.gd")
const Horse = preload("res://scripts/horse.gd")
const Riding = preload("res://scripts/riding.gd")
const Jump = preload("res://scripts/mount_jump.gd")
const SkillReplay = preload("res://scripts/skill_replay.gd")
const Unit = preload("res://scripts/unit.gd")
const STEP := 1.0 / 60.0
const START := Vector3(0, 0, 12)

class Fixture extends SkillReplay:
	func prepare(_arena: Node3D) -> Error:
		return OK

	func input(_arena: Node3D, _at: float) -> void:
		pass

	func finish_if_due(_arena: Node3D) -> void:
		pass

var arena: Node3D
var input := Fixture.new()
var hero: Unit
var riding: Riding
var guard: Unit
var boss: Unit
var checks: Array[Dictionary] = []
var evidence := {}


func run(host: Node3D, output: String) -> String:
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(1280, 800)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	host.add_child(view)
	var scene := load("res://arena.tscn") as PackedScene
	arena = scene.instantiate()
	arena.set("skill_replay", input)
	view.add_child(arena)
	arena.set_process(false)
	arena.set_physics_process(false)
	hero = arena.hero
	riding = arena.riding
	guard = arena.enemies[0]
	boss = arena.boss
	for unit: Unit in arena.units:
		unit.ai_ready_at = INF
		if unit != hero:
			unit.health = 0
			unit.hide()
	_motion("idle", 0.0)
	_motion("walk", Riding.WALK_SPEED)
	_motion("run", Riding.RUN_SPEED)
	_motion("sprint", Riding.SPRINT_SPEED)
	_stamina_and_buffer()
	_ground_control()
	_ground_turning()
	_air_steering()
	_cross_infantry()
	_air_slash()
	_air_q()
	_air_dismount()
	_air_control()
	_camera_and_landing_dust()
	view.queue_free()
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		return "Cannot create mounted jump evidence directory"
	var file := FileAccess.open(output.path_join("jump_validation.json"), FileAccess.WRITE)
	if file == null:
		return "Cannot save mounted jump validation"
	evidence.fps = 60
	evidence.checks = checks
	file.store_string(JSON.stringify(evidence, "\t", false) + "\n")
	var failures := checks.filter(func(row: Dictionary) -> bool: return not row.passed)
	if not failures.is_empty():
		return "Mounted jump validation failed: " + JSON.stringify(failures) + " " + JSON.stringify(evidence)
	for row: Dictionary in evidence.motion:
		print("VALIDATED horse jump %s: windup %d frames, air %d frames, peak %.3f m, path %.3f m, speed %.3f -> %.3f m/s" %
			[row.mode, row.windup_frames, row.air_frames, row.peak_m, row.path_m, row.takeoff_mps, row.landing_mps])
	print("VALIDATED horse jump steering %.2f/%.2f deg/s; stamina %.2f -> %.2f; infantry passage %.3f m deviation and %d ram damage" %
		[evidence.steering.max_deg_s, evidence.steering.limit_deg_s, evidence.stamina.before, evidence.stamina.after,
			evidence.passage.deviation_m, evidence.passage.damage])
	print("VALIDATED mounted control motion: ", JSON.stringify(evidence.control_motion))
	var steering: Dictionary = evidence.camera_steering.duplicate(true)
	for sample: Dictionary in steering.values():
		sample.erase("path_xz_m")
	print("VALIDATED jump camera steering: ", JSON.stringify(steering))
	print("VALIDATED ground turning: ", JSON.stringify(evidence.ground_turning))
	print("VALIDATED jump landing control: ", JSON.stringify(evidence.landing_control))
	print("VALIDATED horse jump combat: slash %d damage; Q %d damage, %d flight frames, %.2f deg heading error; B waited %.3f s; stagger %.3f s; unhorsed from %.3f m" %
		[evidence.slash_damage, evidence.air_q.damage, evidence.air_q.air_frames, evidence.air_q.aim_error_deg,
			evidence.b_delay_s, evidence.stagger_s, evidence.fall_start_m])
	print("VALIDATED mounted jump: %d/%d checks" % [checks.size(), checks.size()])
	return ""


func _reset() -> void:
	arena.hitstop = 0.0
	arena.requests.clear()
	arena.buffered_action = ""
	arena.yaw = 0.0
	arena.ground_velocity = Vector3.ZERO
	input.move = Vector3.ZERO
	input.sprint = false
	hero.position = START
	hero.rotation.y = PI
	hero.health = 2000
	hero.clear_control(false)
	hero.control_push = Vector3.ZERO
	hero.recoil = Vector3.ZERO
	hero.action = Unit.Action.IDLE
	arena.prior_position = hero.position
	for unit: Unit in [guard, boss]:
		unit.health = 0
		unit.clear_control(false)
		unit.action = Unit.Action.IDLE
		unit.ai_target = null
		unit.recoil = Vector3.ZERO
		unit.control_push = Vector3.ZERO
		unit.ram_rehit_at = -INF
	riding.jump.detached = false
	riding.jump.landed = false
	riding._end_attached_jump()
	riding._return_to_foot()
	riding.horse.hide()
	riding.b_cooldown = 0.0
	riding.q_cooldown = 0.0
	riding.stamina = Riding.STAMINA_MAX
	riding.stamina_delay = 0.0
	riding.exhausted = false
	arena.queue_action("b")
	for frame in 26:
		_step()


func _step() -> void:
	arena._physics_process(STEP)


func _request(button: String) -> void:
	arena.queue_action(button)
	_step()


func _prepare_speed(speed: float) -> void:
	# These tests drive the real jump input and physics, with a known incoming gait.
	riding.speed = speed
	riding.sprinting = speed > Riding.RUN_SPEED


func _start_air() -> void:
	_request("jump")
	for frame in 8:
		if riding.jump.phase == Jump.Phase.AIR:
			break
		_step()


func _motion(mode: String, speed: float) -> void:
	_reset()
	_prepare_speed(speed)
	var windup_at: float = arena.raw_clock
	_start_air()
	var takeoff_at: float = arena.raw_clock
	var start := hero.position
	var peak := 0.0
	var path := 0.0
	var recovery_frames := 0
	while riding.jump.phase == Jump.Phase.AIR and path <= 20.0 and arena.raw_clock - takeoff_at < 1.0:
		var prior := hero.position
		_step()
		path += prior.distance_to(hero.position)
		peak = maxf(peak, riding.horse.position.y - hero.position.y)
	var windup_frames := roundi((takeoff_at - windup_at) / STEP)
	var air_frames := roundi((arena.raw_clock - takeoff_at) / STEP)
	var landing := riding.jump_landing_speed
	var touchdown := hero.position
	_step()
	var recovered_speed := touchdown.distance_to(hero.position) / STEP
	recovery_frames += 1
	_check(mode + " phase timing, peak, horizontal path and landing velocity",
		windup_frames == 6 and absf(air_frames * STEP - 0.70) <= STEP + 0.000001 and absf(peak - 0.90) <= 0.01
		and absf(path - 0.70 * speed) <= 0.15 and absf(landing - speed * 0.85) <= 0.001
		and absf(recovered_speed - landing) <= 0.001 and absf(touchdown.distance_to(start) - path) <= 0.005)
	while riding.jump.phase == Jump.Phase.LAND and recovery_frames < 20:
		_step()
		recovery_frames += 1
	_check(mode + " landing recovery", absf(recovery_frames * STEP - 0.22) <= STEP)
	if not evidence.has("motion"):
		evidence.motion = []
	evidence.motion.append({"mode": mode, "windup_frames": windup_frames, "air_frames": air_frames,
		"peak_m": peak, "path_m": path, "takeoff_mps": riding.jump_start_speed, "landing_mps": recovered_speed,
		"landing_speed_ratio": landing / speed if speed > 0.0 else null, "recovery_frames": recovery_frames})


func _stamina_and_buffer() -> void:
	_reset()
	riding.stamina = 11.5
	riding.stamina_delay = 0.35
	_request("jump")
	_check("Insufficient stamina neither starts, spends nor buffers a jump",
		riding.jump.phase == Jump.Phase.GROUND and riding.stamina == 11.5 and arena.buffered_action.is_empty())
	riding.stamina = 12.0
	_request("jump")
	_check("Exact jump cost is 12 stamina", riding.jump.phase == Jump.Phase.CROUCH and riding.stamina == 0.0)
	evidence.stamina = {"before": 12.0, "after": riding.stamina, "insufficient_stamina": 11.5}
	for frame in 55:
		if riding.jump.phase == Jump.Phase.LAND:
			break
		_step()
	riding.stamina = 50.0
	var landed_at: float = arena.raw_clock
	_request("jump")
	_check("Cannot repeat jump immediately after landing", riding.jump.phase == Jump.Phase.LAND and riding.stamina == 50.0)
	for frame in 10:
		_step()
	_check("Cannot repeat jump before 0.20 seconds", riding.jump.phase == Jump.Phase.LAND and riding.stamina == 50.0)
	for frame in 3:
		if riding.jump.phase == Jump.Phase.CROUCH:
			break
		_step()
	var repeat_after := roundi((arena.raw_clock - landed_at) / STEP)
	_check("Buffered repeat fires at the reopening frame", repeat_after == 12
		and riding.jump.phase == Jump.Phase.CROUCH and riding.stamina == 38.0)
	evidence.rejump_frames = repeat_after
	for type in [CombatControl.State.STAGGER_WEAK, CombatControl.State.STUN]:
		_reset()
		hero.damage(1, Vector3.BACK, type, 0.0, 0.25)
		_request("jump")
		_check("Mounted control rejects Space: " + str(type), riding.jump.phase == Jump.Phase.GROUND)
		for frame in 41:
			_step()
		_check("Space buffer expires during mounted control: " + str(type), arena.buffered_action.is_empty()
			and riding.jump.phase == Jump.Phase.GROUND and riding.stamina == Riding.STAMINA_MAX)
	_reset()
	hero.damage(1, Vector3.BACK, CombatControl.State.STUN, 0.0, 0.15)
	_request("jump")
	for frame in 8:
		_step()
	_check("Space pressed during a brief stun fires on the control exit frame",
		hero.control_state == CombatControl.State.NONE and riding.jump.phase == Jump.Phase.CROUCH and riding.jump.age == 0.0)


func _ground_turning() -> void:
	evidence.ground_turning = {}
	for gait: String in ["walk", "run", "sprint"]:
		_reset()
		var speed := Riding.WALK_SPEED if gait == "walk" else (Riding.RUN_SPEED if gait == "run" else Riding.SPRINT_SPEED)
		var old_deg := 200.0 if gait == "walk" else (137.5 if gait == "run" else 143.0)
		var expected := Riding.ground_turn_limit(speed, gait == "sprint")
		_prepare_speed(speed)
		var peak := 0.0
		for frame in 30:
			riding._steer(STEP, hero.basis.x, speed)
			peak = maxf(peak, absf(riding.turn))
		var radius := riding.speed / peak
		var old_radius := speed / deg_to_rad(old_deg)
		var expected_radius := speed / expected
		_check("Measured ground turn rate and radius match " + gait, absf(rad_to_deg(peak) - rad_to_deg(expected)) < 0.01
			and absf(radius - expected_radius) < 0.001 and radius < old_radius * 0.75)
		evidence.ground_turning[gait] = {"speed_mps": speed, "old_deg_s": old_deg, "new_deg_s": rad_to_deg(peak),
			"old_radius_m": old_radius, "new_radius_m": radius}
	_reset()
	_prepare_speed(Riding.RUN_SPEED)
	hero.rotation.y = 0.0
	var total := 0.0
	var backtrack := 0.0
	var initial_sign := 0.0
	var settled_at := INF
	for frame in 120:
		var prior := hero.rotation.y
		riding._steer(STEP, Vector3.FORWARD, Riding.RUN_SPEED)
		var step := angle_difference(prior, hero.rotation.y)
		if initial_sign == 0.0 and absf(step) > 0.000001:
			initial_sign = signf(step)
		if step * initial_sign < 0.0:
			backtrack += absf(step)
		total += absf(step)
		if hero.basis.z.dot(Vector3.FORWARD) >= 0.999999 and absf(riding.turn) < 0.0001:
			settled_at = minf(settled_at, (frame + 1) * STEP)
	_check("Normal run U-turn settles without overshoot or backtracking", absf(rad_to_deg(total) - 180.0) < 0.01
		and rad_to_deg(backtrack) < 0.01 and settled_at < 2.0 and not riding.reversing)
	evidence.ground_turning.run_reverse = {"path_deg": rad_to_deg(total), "backtrack_deg": rad_to_deg(backtrack), "settled_s": settled_at}


func _air_steering() -> void:
	_reset()
	_prepare_speed(Riding.RUN_SPEED)
	_start_air()
	var before := riding.stamina
	input.move = Vector3.RIGHT
	input.sprint = true
	var max_turn := 0.0
	var max_speed_error := 0.0
	for frame in 30:
		var from := hero.rotation.y
		var start := hero.position
		_step()
		max_turn = maxf(max_turn, absf(angle_difference(from, hero.rotation.y)) / STEP)
		max_speed_error = maxf(max_speed_error, absf(start.distance_to(hero.position) / STEP - Riding.RUN_SPEED))
	var limit := minf(Riding.ground_turn_limit(Riding.RUN_SPEED, false) * Jump.TURN_SHARE, Jump.MAX_AIR_TURN / Jump.AIR_TIME)
	_check("Run jump reaches its air turn cap", absf(max_turn - limit) <= 0.0001)
	_check("Shift in the air never adds speed or drains stamina", max_speed_error < 0.001 and riding.stamina == before and not riding.sprinting)
	evidence.steering = {"max_deg_s": rad_to_deg(max_turn), "limit_deg_s": rad_to_deg(limit),
		"max_speed_error_mps": max_speed_error, "stamina_start": before, "stamina_end": riding.stamina}
	evidence.camera_steering = {
		"no_direction_key": _camera_turn(90.0, Vector3.ZERO, Riding.RUN_SPEED),
		"left_key": _camera_turn(90.0, Vector3.LEFT, Riding.RUN_SPEED),
		"reverse_camera": _camera_turn(180.0, Vector3.ZERO, Riding.RUN_SPEED),
		"walk_reverse": _camera_turn(180.0, Vector3.ZERO, Riding.WALK_SPEED),
		"sprint_reverse": _camera_turn(180.0, Vector3.ZERO, Riding.SPRINT_SPEED),
	}
	for key: String in evidence.camera_steering:
		var sample: Dictionary = evidence.camera_steering[key]
		_check("Camera-relative jump heading tracks within its turn cap: " + key, sample.air_heading_error_deg <= 5.0
			and sample.air_velocity_error_deg <= 5.0 and sample.max_speed_error_ratio <= 0.02
			and sample.landing_heading_error_deg <= 5.0 and sample.landing_hold_error_deg <= 0.01
			and sample.total_turn_deg <= 90.0001 and sample.wrong_way_frames == 0
			and absf(sample.landing_turn_deg - sample.expected_turn_deg) <= 0.01
			and sample.peak_turn_deg_s <= sample.limit_deg_s + 0.001)


func _camera_turn(camera_deg: float, local_move: Vector3, speed: float) -> Dictionary:
	_reset()
	_prepare_speed(speed)
	_start_air()
	var origin := hero.position
	var takeoff_yaw := hero.rotation.y
	arena._look(Vector2(deg_to_rad(camera_deg), 0.0))
	input.move = local_move
	var target := local_move.rotated(Vector3.UP, arena.yaw)
	if local_move.is_zero_approx():
		target = arena.stage.reticle_heading(arena.yaw, arena._camera_pitch())
	var target_yaw := atan2(target.x, target.z)
	var remaining := angle_difference(takeoff_yaw, target_yaw)
	var limit := minf(Riding.ground_turn_limit(speed, speed > Riding.RUN_SPEED) * Jump.TURN_SHARE, Jump.MAX_AIR_TURN / Jump.AIR_TIME)
	var expected := minf(absf(remaining), limit * Jump.AIR_TIME)
	var speed_error := 0.0
	var air_heading_error := INF
	var air_velocity_error := INF
	var turn_peak := 0.0
	var total_turn := 0.0
	var wrong_way := 0
	var frames := 0
	var path := [[0.0, 0.0]]
	while riding.jump.phase == Jump.Phase.AIR:
		var old_heading := hero.rotation.y
		_step()
		frames += 1
		var step := angle_difference(old_heading, hero.rotation.y)
		wrong_way += int(step * angle_difference(old_heading, target_yaw) < -0.000001)
		total_turn += absf(step)
		turn_peak = maxf(turn_peak, rad_to_deg(absf(step)) / STEP)
		speed_error = maxf(speed_error, absf(_horse_speed() / speed - 1.0))
		var offset := hero.position - origin
		path.append([offset.x, offset.z])
		if riding.jump.phase == Jump.Phase.AIR:
			var expected_forward := Vector3.BACK.rotated(Vector3.UP, takeoff_yaw + signf(remaining) * minf(expected, limit * frames * STEP))
			air_heading_error = rad_to_deg(hero.basis.z.angle_to(expected_forward))
			air_velocity_error = rad_to_deg(riding.actual.angle_to(expected_forward))
	var landing_forward := hero.basis.z
	var landing_turn := rad_to_deg(absf(angle_difference(takeoff_yaw, hero.rotation.y)))
	var expected_forward := Vector3.BACK.rotated(Vector3.UP, takeoff_yaw + signf(remaining) * expected)
	input.move = Vector3.ZERO
	for frame in 15:
		_step()
	return {"camera_turn_deg": camera_deg, "speed_mps": speed, "air_heading_error_deg": air_heading_error, "air_velocity_error_deg": air_velocity_error,
		"max_speed_error_ratio": speed_error, "peak_turn_deg_s": turn_peak,
		"landing_heading_error_deg": rad_to_deg(landing_forward.angle_to(expected_forward)),
		"landing_hold_error_deg": rad_to_deg(hero.basis.z.angle_to(landing_forward)),
		"landing_turn_deg": landing_turn, "expected_turn_deg": rad_to_deg(expected), "limit_deg_s": rad_to_deg(limit),
		"total_turn_deg": rad_to_deg(total_turn), "wrong_way_frames": wrong_way,
		"takeoff_yaw_deg": rad_to_deg(takeoff_yaw), "target_delta_deg": rad_to_deg(remaining), "path_xz_m": path}


func _ground_control() -> void:
	var light: Array[Dictionary] = []
	for sprinting: bool in [false, true]:
		for hit: CombatControl.State in [CombatControl.State.STAGGER_WEAK, CombatControl.State.STAGGER,
				CombatControl.State.STAGGER_HEAVY, CombatControl.State.KNOCKBACK]:
			_reset()
			_prepare_speed(Riding.SPRINT_SPEED if sprinting else Riding.RUN_SPEED)
			input.move = Vector3.FORWARD
			input.sprint = sprinting
			_step()
			var speed_before := _horse_speed()
			var stamina_before := riding.stamina
			var before_yaw := hero.rotation.y
			var min_speed := INF
			var attacks := 0
			hero.damage(1, Vector3.RIGHT, hit, 2.0)
			arena._look(Vector2(PI / 4.0, 0.0))
			for frame in 30:
				_request("attack")
				min_speed = minf(min_speed, _horse_speed())
				attacks += int(riding.slash_index >= 0 or riding.accepted_input)
			var turn_angle := rad_to_deg(absf(angle_difference(before_yaw, hero.rotation.y)))
			var stamina_used := stamina_before - riding.stamina
			var mode := "sprint" if sprinting else "run"
			var name: String = CombatControl.State.keys()[hit]
			_check(mode + " maintains speed and can turn during " + name + " with slash locked",
				min_speed >= speed_before * 0.95 and turn_angle >= 30.0 and attacks == 0 and riding.state == Riding.State.RIDING
				and absf(stamina_used - (Riding.STAMINA_DRAIN * 0.5 if sprinting else 0.0)) <= 0.001)
			light.append({"gait": mode, "hit": name, "before_mps": speed_before, "min_mps": min_speed,
				"min_ratio": min_speed / speed_before, "turn_deg": turn_angle, "accepted_attacks": attacks, "stamina_used": stamina_used})
	var heavy := {}
	for hit: CombatControl.State in [CombatControl.State.STUN, CombatControl.State.KNOCKDOWN, CombatControl.State.LAUNCH]:
		_reset()
		_prepare_speed(Riding.RUN_SPEED)
		input.move = Vector3.FORWARD
		_step()
		var before := _horse_speed()
		hero.damage(1, Vector3.RIGHT, hit, 2.0)
		var duration := hero.control_duration
		var first_stop := -1.0
		var max_held := 0.0
		var unlock := -1.0
		var resume := -1.0
		var run_90 := -1.0
		for frame in 180:
			_step()
			var at := (frame + 1) * STEP
			var speed_now := _horse_speed()
			if first_stop < 0.0 and speed_now <= 0.05:
				first_stop = at
			if not hero.can_move() and at >= Riding.CONTROL_BRAKE_TIME:
				max_held = maxf(max_held, speed_now)
			if hero.can_move():
				if unlock < 0.0:
					unlock = at
				if resume < 0.0 and speed_now > 0.05:
					resume = at
				if speed_now >= Riding.RUN_SPEED * 0.90:
					run_90 = at - unlock
					break
		var expected_duration := CombatControl.STUN_DEFAULT if hit == CombatControl.State.STUN else 0.67
		var name: String = CombatControl.State.keys()[hit]
		_check(name + " brakes in 0.25 s, holds until the rider unlocks and accepts W again",
			first_stop >= 0.0 and first_stop <= 0.25 + 0.000001 and max_held <= 0.05
			and absf(duration - expected_duration) <= 0.000001 and absf(unlock - expected_duration) <= STEP
			and resume > unlock and resume - unlock <= STEP + 0.000001 and run_90 >= 0.0 and run_90 <= 1.0)
		heavy[name] = {"before_mps": before, "stop_s": first_stop, "max_held_mps": max_held, "control_s": duration,
			"unlock_s": unlock, "resumed_s": resume, "run_90_after_unlock_s": run_90}
	evidence.control_motion = {"light": light, "heavy": heavy}


func _horse_speed() -> float:
	return Vector2(riding.actual.x, riding.actual.z).length()


func _cross_infantry() -> void:
	_reset()
	_prepare_speed(Riding.SPRINT_SPEED)
	_start_air()
	var start := hero.position
	var distance := Riding.SPRINT_SPEED * 0.70
	var midpoint := start + Vector3.FORWARD * distance * 0.5
	guard.health = 100
	guard.position = midpoint
	var charge_before := riding.charge_count
	var deviation := 0.0
	var actual_clearance := true
	for frame in 42:
		_step()
		var min_hoof := INF
		for index in Horse.LEG_NAMES.size():
			min_hoof = minf(min_hoof, riding.horse.hoof_world(index).y)
		actual_clearance = actual_clearance and (riding.clears_units() == (min_hoof > 0.45))
		deviation = maxf(deviation, hero.position.distance_to(start + Vector3.FORWARD * Riding.SPRINT_SPEED * (frame + 1) * STEP))
	_check("Jump clearance agrees with lowest visible hoof", actual_clearance)
	_check("Sprinting horse passes the guard with no positional interference, ram or damage",
		deviation < 0.01 and guard.position.distance_to(midpoint) < 0.001 and riding.charge_count == charge_before and guard.health == 100)
	evidence.passage = {"deviation_m": deviation, "infantry_displacement_m": guard.position.distance_to(midpoint),
		"damage": 100 - guard.health, "ram_count": riding.charge_count - charge_before}
	_reset()
	_start_air()
	for frame in 41:
		_step()
	guard.health = 100
	guard.position = hero.position
	_step()
	var clearance: float = guard.position.distance_to(arena._capsule_point(guard.position))
	_check("Landing overlap uses capsule separation without damage", clearance >= arena.MOUNT_GUARD_STANDOFF - 0.04
		and guard.health == 100 and riding.jump.phase == Jump.Phase.LAND and not riding.charging())
	evidence.landing_clearance_m = clearance


func _air_slash() -> void:
	_reset()
	_start_air()
	for frame in 9:
		_step()
	guard.health = 100
	guard.position = hero.position + hero.basis.x * -riding.last_side * 1.48
	_request("attack")
	for frame in 17:
		_step()
	evidence.slash_damage = 100 - guard.health
	_check("Mounted left-click hits during the Space jump", riding.jump.phase == Jump.Phase.AIR and evidence.slash_damage == 23)


func _air_q() -> void:
	_reset()
	_prepare_speed(Riding.RUN_SPEED)
	_start_air()
	for frame in 10:
		_step()
	var seat: float = riding.horse.seat_world().y + Riding.SEAT_DROP.y
	var horse_z := riding.horse.position.z
	var expected_horse_end_time: float = arena.raw_clock + (42 - 10) * STEP
	var dissolve_before := riding.dissolve_count
	_request("q")
	var q_at := riding.q_takeoff_at
	var height := riding.leap_height
	var starts_immediately := (riding.state == Riding.State.AIR and riding.jump.detached and riding.horse.visible
		and absf(arena.raw_clock - q_at) < 0.000001 and absf(height - seat) < 0.001)
	var start := hero.position
	arena.yaw = -PI / 2.0
	guard.health = 100
	guard.position = start + Vector3.RIGHT * 2.48 + Vector3.FORWARD * 0.64
	var detached_through_flight := true
	for frame in 27:
		_step()
		detached_through_flight = detached_through_flight and riding.horse.visible and riding.jump.detached
	var error := rad_to_deg(riding.last_q_forward.angle_to(Vector3.RIGHT))
	var q_air_frames := roundi((riding.q_landed_at - q_at) / STEP) if riding.q_landed_at != INF else -1
	_check("Air Q takes off immediately from the saddle and keeps the horse in flight", starts_immediately and detached_through_flight)
	_check("Air Q turns and deals unchanged damage on the landing frame",
		q_air_frames == 27 and error <= 5.0 and 100 - guard.health == 47 and riding.last_q_hits == 1
		and absf(riding.last_q_travel - 2.8) <= 0.15)
	while riding.jump.detached and arena.raw_clock <= expected_horse_end_time + 0.15:
		_step()
	var horse_path := horse_z - riding.horse.position.z
	_check("Detached horse continues to ground before dissolving", not riding.horse.visible and not riding.jump.detached
		and riding.dissolve_count == dissolve_before + 1 and is_zero_approx(riding.horse.position.y)
		and absf(horse_path - 32 * STEP * Riding.RUN_SPEED) < 0.01)
	evidence.air_q = {"damage": 100 - guard.health, "air_frames": q_air_frames, "saddle_m": height,
		"aim_error_deg": error, "steer_offset_m": hero.position.x - start.x, "path_m": riding.last_q_travel,
		"detached_horse_path_m": horse_path}


func _air_dismount() -> void:
	_reset()
	_start_air()
	var pressed_at: float = arena.raw_clock
	_request("b")
	var stayed := riding.state == Riding.State.RIDING and riding.jump_dismount_queued
	for frame in 41:
		_step()
		if riding.state != Riding.State.RIDING:
			break
	evidence.b_delay_s = arena.raw_clock - pressed_at
	_check("B survives the 0.20 second input window and executes on horse touchdown", stayed and riding.state == Riding.State.DISMOUNT
		and absf(evidence.b_delay_s - 0.70) <= STEP and not riding.jump_dismount_queued)


func _air_control() -> void:
	_reset()
	_prepare_speed(Riding.RUN_SPEED)
	_start_air()
	for frame in 10:
		_step()
	var prior := hero.position
	hero.damage(1, Vector3.RIGHT, CombatControl.State.KNOCKBACK, 2.0)
	_request("attack")
	var deviation := hero.position.distance_to(prior + Vector3.FORWARD * Riding.RUN_SPEED * STEP)
	evidence.stagger_s = hero.control_duration
	_check("Airborne rider takes the mounted stagger conversion, input lock and no trajectory change",
		hero.control_state == CombatControl.State.STAGGER_WEAK and absf(hero.control_duration - 0.67) <= 0.01
		and riding.state == Riding.State.RIDING and riding.slash_index < 0 and deviation < 0.001)
	_reset()
	_prepare_speed(Riding.RUN_SPEED)
	_start_air()
	for frame in 14:
		_step()
	boss.health = 100
	boss.position = hero.position + Vector3.FORWARD * 2.45
	boss.rotation.y = 0.0
	boss.action = Unit.Action.ATTACK
	boss.elapsed = boss.attack_duration() * Unit.STRIKE_AT - STEP * 0.5
	boss.ai_target = hero
	var prior_seat: float = riding.horse.seat_world().y + Riding.SEAT_DROP.y
	var prior_health := hero.health
	var horse_at := riding.horse.position
	_step()
	var unhorsed := riding.state == Riding.State.FALL and hero.control_state == CombatControl.State.UNHORSED and prior_health - hero.health == 14
	evidence.fall_start_m = riding.fall_start_height
	var fall_at := hero.position
	var expected_seat := prior_seat + riding.horse.position.y - horse_at.y
	_step()
	_check("Commander strike unhorses from current saddle height, falling opposite the hit",
		unhorsed and absf(evidence.fall_start_m - expected_seat) < 0.001 and hero.position.z < fall_at.z)
	_check("Unhorsed horse stays on its flight trajectory",
		riding.jump.detached and riding.horse.visible and absf(horse_at.z - riding.horse.position.z - Riding.RUN_SPEED * STEP * 2.0) < 0.001)
	evidence.landing_control = {}
	for hit: CombatControl.State in [CombatControl.State.STUN, CombatControl.State.KNOCKDOWN, CombatControl.State.LAUNCH]:
		_reset()
		_prepare_speed(Riding.RUN_SPEED)
		_start_air()
		_step()
		hero.damage(1, Vector3.RIGHT, hit, 2.0)
		var speed_error := 0.0
		var air_ticks := 1
		while riding.jump.phase == Jump.Phase.AIR:
			_step()
			air_ticks += 1
			speed_error = maxf(speed_error, absf(_horse_speed() / Riding.RUN_SPEED - 1.0))
		var landed_speed := riding.jump_landing_speed
		var control_at_touchdown := hero.control_state
		input.move = Vector3.FORWARD
		var stop := -1.0
		var first_landing_speed := -1.0
		for frame in 15:
			_step()
			if frame == 0:
				first_landing_speed = _horse_speed()
			if stop < 0.0 and _horse_speed() <= 0.05:
				stop = (frame + 1) * STEP
		var name: String = CombatControl.State.keys()[hit]
		_check(name + " in the air preserves the full jump and starts braking on touchdown",
			air_ticks == 42 and speed_error <= 0.02 and first_landing_speed < landed_speed
			and stop > 0.0 and stop <= 0.25 + 0.000001)
		evidence.landing_control[name] = {"air_frames": air_ticks, "max_air_speed_error_ratio": speed_error,
			"control_at_touchdown": CombatControl.State.keys()[control_at_touchdown], "touchdown_mps": landed_speed,
			"first_landing_frame_mps": first_landing_speed, "brake_s_after_touchdown": stop}


func _camera_and_landing_dust() -> void:
	_reset()
	arena.camera_target = hero.position
	arena.camera_riding = 1.0
	arena.camera_distance = arena.CAM_HORSE_DISTANCE
	arena.shake = 0.0
	arena._update_camera(STEP)
	var camera: Camera3D = arena.stage.camera
	var start := camera.position
	var camera_basis := camera.basis
	var rise := 0.0
	var largest_step := 0.0
	var camera_stable := true
	var puffs_at_touchdown := -1
	var dust_active_frames := 0
	_request("jump")
	for frame in 66:
		var before := camera.position
		_step()
		arena._update_camera(STEP)
		rise = maxf(rise, camera.position.y - start.y)
		largest_step = maxf(largest_step, camera.position.distance_to(before))
		camera_stable = camera_stable and camera.basis.is_equal_approx(camera_basis) \
			and is_equal_approx(arena.camera_distance, arena.CAM_HORSE_DISTANCE) and camera.position.y > 0.0
		if riding.dust.puffs.any(func(puff: Array) -> bool: return is_equal_approx(puff[2], STEP)):
			dust_active_frames += 1
			puffs_at_touchdown = riding.dust.puffs.size() if riding.jump.phase == Jump.Phase.LAND else -1
	_check("Default camera follows the jump smoothly at its existing angle and distance",
		camera_stable and rise > 0.75 and largest_step < 0.09)
	_check("Only the touchdown frame emits the existing two front-hoof dust contacts", dust_active_frames == 1 and puffs_at_touchdown == 4)
	evidence.camera = {"rise_m": rise, "largest_frame_step_m": largest_step, "angle_distance_stable": camera_stable}
	evidence.landing_dust = {"emit_frames": dust_active_frames, "puffs_at_touchdown": puffs_at_touchdown}


func _check(name: String, passed: bool) -> void:
	checks.append({"check": name, "passed": passed})
