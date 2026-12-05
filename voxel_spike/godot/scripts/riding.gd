extends Node3D

const MountJump = preload("res://scripts/mount_jump.gd")
const Horse = preload("res://scripts/horse.gd")
const Burst = preload("res://scripts/voxel_burst.gd")
const HoofDust = preload("res://scripts/hoof_dust.gd")
const CombatControl = preload("res://scripts/control.gd")
const Unit = preload("res://scripts/unit.gd")

enum State { FOOT, SUMMON, RIDING, DISMOUNT, WINDUP, AIR, RECOVERY, FALL }

const RUN_SPEED := Unit.RUN_SPEED * 1.70
const WALK_SPEED := 1.67
const SPRINT_SPEED := RUN_SPEED * 1.45
const SPRINT_ACCEL := (SPRINT_SPEED - RUN_SPEED) / 0.40
const SPRINT_RELEASE := (SPRINT_SPEED - RUN_SPEED) / 0.60
const SPRINT_REVERSE_SPEED := RUN_SPEED * 0.43
const SPRINT_REVERSE_BRAKE := 20.0
const SPRINT_LEAN := 0.10471976
const STAMINA_MAX := 100.0
const STAMINA_DRAIN := 10.0
const STAMINA_REGEN := 15.0
const STAMINA_DELAY := 1.5
const ACCELERATION := RUN_SPEED / 0.80
const BRAKE := 7.4
const CONTROL_BRAKE_TIME := 0.25
const TURN_FAST := deg_to_rad(215.0)
const TURN_SLOW := deg_to_rad(280.0)
const SPRINT_TURN_SPEED := deg_to_rad(225.0)
const TURN_RAMP := 0.06
const REVERSE_ANGLE := 2.09439510
const REVERSE_RELEASE := 0.96
const REVERSE_SPEED := 0.56
const REVERSE_BRAKE := 9.0
const REVERSE_LEAD := 0.0
const RIDER_BOB_SHARE := 0.60
const RIDER_BOB_FILTER := 66.0
const DISMOUNT_TIME := 0.44
const SUMMON_COOLDOWN := 3.0
const SLASH_DURATION := [0.53, 0.50]
const SLASH_RANGE := 2.20
const SLASH_ANGLE := 30.0
const AIM_DEAD_ZONE := 25.0
const CHARGE_SPEED := 4.30
const CHARGE_HURT := 9
const CHARGE_REHIT := 1.10
const CHARGE_BRAKE := 0.96
const Q_COOLDOWN := 8.0
const Q_WINDUP := 5.0 / 60.0
const Q_AIR := 0.45
const Q_APEX_START := 0.40
const Q_APEX_END := 0.57
const Q_RECOVERY := 0.35
const Q_HEIGHT := 1.80
const Q_DISTANCE := 2.80
const Q_AIM_LIMIT := 45.0
const Q_AIR_TURN_SPEED := 3.0 * PI
const Q_RADIUS := 2.20
const Q_HURT := 47
const Q_HITSTOP := 0.08
const FALL_LANDING := 0.27
const SEAT_DROP := Vector3.DOWN * 0.094

var host: Node3D
var hero: Unit
var horse: Horse
var dust: HoofDust
var assembly: Burst
var ground: Burst
var shock: MeshInstance3D
var shock_material: StandardMaterial3D
var shock_age := 1.0
var state := State.FOOT
var age := 0.0
var speed := 0.0
var stamina := STAMINA_MAX
var stamina_delay := 0.0
var sprinting := false
var exhausted := false
var sprint_lean := 0.0
var turn_limit := TURN_SLOW
var coast := Vector3.ZERO
var actual := Vector3.ZERO
var turn := 0.0
var reversing := false
var reverse_age := 0.0
var damped_seat_y := 0.0
var b_cooldown := 0.0
var q_cooldown := 0.0
var slash_age := 0.0
var slash_index := -1
var slash_side := -1.0
var last_side := -1.0
var slash_queued := false
var charge_lock := 0.0
var control_brake_left := 0.0
var control_brake_rate := 0.0
var control_brake_on_landing := false
var departed := Vector3.ZERO
var dismount_start := Vector3.ZERO
var dismount_horse_yaw := 0.0
var last_seat := Vector3.ZERO
var leap_direction := Vector3.FORWARD
var leap_height := 0.0
var rider_height := 0.0
var leap_drive := 0.0
var collision_from := Vector3.ZERO
var last_q_travel := 0.0
var q_takeoff_at := INF
var q_landed_at := INF
var accepted_input := false
var jump := MountJump.new()
var jump_dismount_queued := false
var jump_start_speed := 0.0
var jump_landing_speed := 0.0
var fall_start_height := 0.0
var q_peak_height := Q_HEIGHT
var last_q_landing := Vector3.ZERO
var last_q_forward := Vector3.ZERO
var last_q_hits := 0
var last_q_peak := 0.0
var q_apex_frames := 0
var charge_count := 0
var dissolve_count := 0


func build(arena: Node3D, rider: Unit) -> bool:
	host = arena
	hero = rider
	hero.control_applied.connect(_on_control)
	horse = Horse.new()
	add_child(horse)
	if not horse.build():
		return false
	horse.hide()
	dust = HoofDust.new()
	add_child(dust)
	assembly = Burst.new()
	add_child(assembly)
	ground = Burst.new()
	add_child(ground)
	shock = MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.91
	mesh.outer_radius = 1.02
	mesh.rings = 32
	mesh.ring_segments = 6
	shock.mesh = mesh
	shock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shock_material = StandardMaterial3D.new()
	shock_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shock_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shock.material_override = shock_material
	add_child(shock)
	shock.hide()
	return true


func has_capsule() -> bool:
	return state in [State.SUMMON, State.RIDING, State.WINDUP]


func airborne() -> bool:
	return state == State.AIR


func clears_units() -> bool:
	return airborne() or (state == State.RIDING and jump.clears_infantry())


func jump_camera_height() -> float:
	return jump.height() if state == State.RIDING else 0.0


func can_jump() -> bool:
	return state == State.RIDING and hero.can_move() and not _control_stops_horse() and stamina >= MountJump.COST \
		and (jump.phase == MountJump.Phase.GROUND or (jump.phase == MountJump.Phase.LAND and jump.age + 0.000001 >= MountJump.REJUMP_DELAY))


func buffer_dismount() -> void:
	if state == State.RIDING and jump.phase in [MountJump.Phase.CROUCH, MountJump.Phase.AIR]:
		jump_dismount_queued = true


func _begin_jump() -> void:
	jump.begin(hero.rotation.y, speed, ground_turn_limit(speed, sprinting or speed > RUN_SPEED))
	jump_start_speed = speed
	stamina -= MountJump.COST
	stamina_delay = STAMINA_DELAY
	sprinting = false
	horse.remember_jump_pose()
	host.mount_event("horse_jump_windup")


func camera_weight() -> float:
	return 1.0 if state in [State.SUMMON, State.RIDING, State.WINDUP] else 0.0


func can_be_unhorsed() -> bool:
	return state in [State.SUMMON, State.RIDING, State.DISMOUNT, State.WINDUP]


func can_leap() -> bool:
	return state == State.RIDING and q_cooldown <= 0.000001 \
		and (hero.can_move() or CombatControl.is_stagger(hero.control_state))


func can_slash() -> bool:
	return state == State.RIDING and hero.can_move() \
		and (slash_index < 0 or (slash_index == 0 and slash_age > 0.11))


func try_mounted_input(q_pressed: bool, attack: bool, aim: Vector3, jump_pressed: bool = false) -> bool:
	if jump_pressed and can_jump():
		_begin_jump()
		return true
	if q_pressed and can_leap():
		if jump.phase == MountJump.Phase.AIR:
			_leap_from_air(aim)
		else:
			_end_attached_jump()
			_windup(aim)
		return true
	if attack and can_slash():
		_queue_slash(aim)
		return true
	return false


func can_cancel_leap(at: float, delay: float) -> bool:
	return state == State.RECOVERY and at + 0.000001 >= q_landed_at + delay


func finish_leap_recovery() -> void:
	hero.start_action_blend()
	_return_to_foot()


func advance_hitstop(delta: float) -> void:
	if state == State.RECOVERY:
		age += delta


func advance(delta: float, movement: Vector3, velocity: Vector3, aim: Vector3, walk: bool,
		b_pressed: bool, q_pressed: bool, attack: bool, sprint_pressed: bool = false,
		jump_pressed: bool = false) -> Vector3:
	accepted_input = false
	b_cooldown = maxf(b_cooldown - delta, 0.0)
	q_cooldown = maxf(q_cooldown - delta, 0.0)
	charge_lock = maxf(charge_lock - delta, 0.0)
	if b_pressed and state == State.FOOT and not jump.detached and b_cooldown == 0.0 and hero.can_act() and hero.can_move():
		_summon(velocity, movement)
	elif state == State.RIDING:
		if b_pressed:
			buffer_dismount()
		if (b_pressed or jump_dismount_queued) and jump.phase not in [MountJump.Phase.CROUCH, MountJump.Phase.AIR] \
			and (hero.can_move() or CombatControl.is_stagger(hero.control_state)):
			_end_attached_jump()
			_dismount()
		else:
			accepted_input = try_mounted_input(q_pressed, attack, aim, jump_pressed)
	collision_from = hero.global_position
	if jump.detached:
		_step_detached_jump(delta)
		if state == State.AIR and q_takeoff_at == host.raw_clock:
			return Vector3.ZERO
	elif state == State.RIDING and jump.phase != MountJump.Phase.GROUND:
		if jump.phase == MountJump.Phase.LAND and _control_stops_horse():
			_step_control_brake(delta)
			jump.speed = speed
		var velocity_in_jump := jump.advance(delta, aim if movement.is_zero_approx() else movement)
		hero.rotation.y = jump.heading
		turn = jump.turn
		speed = jump.speed
		if jump.took_off:
			host.mount_event("horse_jump_air")
		if jump.landed:
			jump_landing_speed = speed
			if control_brake_on_landing:
				control_brake_on_landing = false
				_begin_control_brake()
			host.mount_event("horse_jump_land")
		return velocity_in_jump
	var stopped_by_control := _control_stops_horse()
	_update_stamina(delta, sprint_pressed and (state == State.RIDING or hero.can_move()),
		not movement.is_zero_approx() and not stopped_by_control)
	age += delta
	match state:
		State.SUMMON, State.RIDING, State.WINDUP:
			if stopped_by_control:
				_step_control_brake(delta)
				return hero.global_basis.z * speed
			var steer := movement
			var top_speed := SPRINT_SPEED if sprinting else (WALK_SPEED if walk else RUN_SPEED)
			if state == State.WINDUP:
				steer = leap_direction
				top_speed = minf(speed, 3.2)
			if state == State.SUMMON:
				return coast
			if hero.is_pinned():
				speed = minf(speed, WALK_SPEED)
				top_speed = minf(top_speed, WALK_SPEED)
			_steer(delta, steer, top_speed)
			return hero.global_basis.z * speed
		State.DISMOUNT:
			var u := clampf(age / DISMOUNT_TIME, 0.0, 1.0)
			var left := Vector3.RIGHT.rotated(Vector3.UP, dismount_horse_yaw)
			var wanted := dismount_start + left * (smoothstep(0.0, 1.0, u) * 1.22) + departed
			return (wanted - hero.global_position).limit_length(delta * 4.9) / maxf(delta, 0.001)
		State.AIR:
			var before := clampf((age - delta) / Q_AIR, 0.0, 1.0)
			var after := clampf(age / Q_AIR, 0.0, 1.0)
			var heading := atan2(leap_direction.x, leap_direction.z)
			var desired := atan2(aim.x, aim.z)
			var turn_step := Q_AIR_TURN_SPEED * minf(delta, Q_AIR * (1.0 - before))
			heading += clampf(angle_difference(heading, desired), -turn_step, turn_step)
			leap_direction = Vector3(sin(heading), 0.0, cos(heading))
			hero.rotation.y = heading
			var travel := Q_DISTANCE * (after - before + leap_drive * (sin(PI * after) - sin(PI * before)))
			return leap_direction * travel / maxf(delta, 0.000001)
		State.RECOVERY:
			return Vector3.ZERO
		State.FALL:
			return coast * (1.0 - smoothstep(0.0, FALL_LANDING, age))
	return velocity


func _step_detached_jump(delta: float) -> void:
	var motion := jump.advance(delta, Vector3.ZERO)
	var at := horse.global_position + motion * delta
	at.y = 0.0
	if jump.landed or not jump.clears_infantry():
		at = host.mount_horse_coast(at, horse.global_basis.z)
	horse.global_position = at + Vector3.UP * jump.height()
	horse.pose_jump(delta, jump)
	if jump.landed:
		jump_landing_speed = jump.speed
		host.mount_event("horse_jump_land")
		_dissolve(motion * MountJump.LAND_SPEED)
		horse.resume_gait()
		jump.detached = false
		jump.phase = MountJump.Phase.GROUND


func _end_attached_jump() -> void:
	jump_dismount_queued = false
	control_brake_on_landing = false
	if jump.phase == MountJump.Phase.GROUND:
		return
	jump.phase = MountJump.Phase.GROUND
	jump.age = 0.0
	horse.resume_gait()


func _control_stops_horse() -> bool:
	return control_brake_left > 0.000001 or CombatControl.stops_mount(hero.control_source)


func _begin_control_brake() -> void:
	control_brake_left = CONTROL_BRAKE_TIME if speed > 0.000001 else 0.0
	control_brake_rate = speed / CONTROL_BRAKE_TIME
	turn = 0.0
	reversing = false
	sprinting = false


func _step_control_brake(delta: float) -> void:
	control_brake_left = maxf(0.0, control_brake_left - delta)
	speed = move_toward(speed, 0.0, control_brake_rate * delta) if control_brake_left > 0.000001 else 0.0


func _update_stamina(delta: float, pressed: bool, moving: bool) -> void:
	if not pressed:
		exhausted = false
	var wants_sprint := pressed and moving and state == State.RIDING and not exhausted and stamina > 0.0
	if wants_sprint:
		if not sprinting:
			host.mount_event("sprint_start" if stamina >= STAMINA_MAX else "sprint_restart")
		stamina = maxf(0.0, stamina - delta * STAMINA_DRAIN)
		stamina_delay = STAMINA_DELAY
		if stamina <= 0.0001:
			stamina = 0.0
			exhausted = true
			host.mount_event("stamina_empty")
		sprinting = not exhausted
		return
	sprinting = false
	var previous_delay := stamina_delay
	stamina_delay = maxf(0.0, stamina_delay - delta)
	if stamina < STAMINA_MAX and delta > previous_delay:
		if stamina == 0.0:
			host.mount_event("stamina_recovering")
		stamina = minf(STAMINA_MAX, stamina + (delta - previous_delay) * STAMINA_REGEN)


static func ground_turn_limit(at_speed: float, sprint: bool) -> float:
	var blend := clampf(inverse_lerp(WALK_SPEED, RUN_SPEED, at_speed), 0.0, 1.0)
	var base := lerpf(TURN_SLOW, TURN_FAST, blend)
	return maxf(SPRINT_TURN_SPEED, base) if sprint else base


func _steer(delta: float, direction: Vector3, top_speed: float) -> void:
	var moving := not direction.is_zero_approx()
	var error := angle_difference(hero.rotation.y, atan2(direction.x, direction.z)) if moving else 0.0
	if absf(absf(error) - PI) < 0.0001 and not is_zero_approx(turn):
		error = absf(error) * signf(turn)
	if moving and absf(error) >= REVERSE_ANGLE and speed > WALK_SPEED and not reversing:
		reversing = true
		reverse_age = 0.0
		if sprinting:
			host.mount_event("sprint_reverse")
	elif not moving or absf(error) < REVERSE_RELEASE:
		reversing = false
	var goal := top_speed if moving else 0.0
	if reversing:
		reverse_age += delta
		goal = minf(goal, SPRINT_REVERSE_SPEED if sprinting else RUN_SPEED * REVERSE_SPEED)
	turn_limit = ground_turn_limit(speed, sprinting)
	var angular_acceleration := turn_limit / TURN_RAMP
	var requested := 0.0
	if moving and (not reversing or reverse_age >= REVERSE_LEAD):
		requested = signf(error) * minf(turn_limit, sqrt(2.0 * angular_acceleration * absf(error)))
	turn = move_toward(turn, requested, angular_acceleration * delta)
	var step := turn * delta
	var settled := not sprinting and absf(error) <= 0.000001
	if moving and (settled or (signf(step) == signf(error) and absf(step) >= absf(error))):
		step = error
		turn = step / maxf(delta, 0.001)
	hero.rotation.y = wrapf(hero.rotation.y + step, -PI, PI)
	var brake_rate := SPRINT_RELEASE if moving and speed > RUN_SPEED else BRAKE
	if reversing:
		brake_rate = SPRINT_REVERSE_BRAKE if sprinting else REVERSE_BRAKE
	var accelerate_rate := SPRINT_ACCEL if sprinting and speed >= RUN_SPEED - 0.001 else ACCELERATION
	speed = move_toward(speed, goal, (accelerate_rate if goal > speed else brake_rate) * delta)


func finish_step(delta: float) -> void:
	actual = ((hero.global_position - collision_from) / maxf(delta, 0.001)).limit_length(SPRINT_SPEED * 1.15)
	hero.trail_window = false
	hero.jump_trail = false
	sprint_lean = lerpf(sprint_lean, SPRINT_LEAN if sprinting else 0.0, 1.0 - exp(-delta * 13.0))
	if has_capsule():
		var jumping := state == State.RIDING and jump.phase != MountJump.Phase.GROUND
		horse.global_position = hero.global_position + Vector3.UP * jump_camera_height()
		horse.rotation.y = hero.rotation.y
		var crouch := smoothstep(0.0, Q_WINDUP, age) if state == State.WINDUP else 0.0
		if jumping:
			horse.pose_jump(delta, jump)
		else:
			if state == State.RIDING and jump.age >= MountJump.RECOVERY:
				horse.resume_gait()
				jump.age = 0.0
			horse.step(delta, actual, turn, crouch)
		var seated := horse.seat_world() + SEAT_DROP
		var neutral_y := horse.global_position.y + horse.neutral_seat_height + SEAT_DROP.y
		damped_seat_y = lerpf(damped_seat_y, (seated.y - neutral_y) * RIDER_BOB_SHARE, 1.0 - exp(-delta * RIDER_BOB_FILTER))
		seated.y = neutral_y + damped_seat_y
		last_seat = seated
		if state == State.SUMMON:
			var u := clampf(age / Burst.SUMMON_TIME, 0.0, 1.0)
			var rise := smoothstep(0.0, 0.73, u)
			var at := hero.global_position.lerp(seated, rise) + Vector3.UP * (sin(u * PI) * 0.32)
			hero.ride_pose(at, horse.rein_world(), horse.bank * rise, rise, 0.0, 0.0, 0.0, 0.0, 0.0, sin(u * PI) * 0.55, delta)
			if u >= 1.0:
				state = State.RIDING
				age = 0.0
				horse.show()
				horse.landing()
				assembly.stop()
				host.mount_event("mounted")
		elif state == State.WINDUP and age + 0.000001 >= Q_WINDUP:
			_take_off(seated)
		else:
			_advance_slash(delta)
			var phase: float = slash_age / SLASH_DURATION[slash_index] if slash_index >= 0 else 0.0
			var tuck := 0.0
			if jumping:
				var jump_pose := jump.pose
				crouch = clampf(-jump_pose[0] / 0.19, 0.0, 1.0)
				tuck = maxf(jump_pose[5], jump_pose[6]) * 1.65
				seated.y += 0.085 * (tuck / 0.42)
				if jump.phase == MountJump.Phase.LAND:
					tuck = maxf(tuck, crouch * 0.40)
			hero.ride_pose(seated, horse.rein_world(), horse.bank, 1.0, slash_side, phase, crouch, 0.0, 0.0, tuck, delta, horse.body.rotation.x, sprint_lean)
			hero.trail_window = phase >= 0.24 and phase <= 0.60
	elif state == State.DISMOUNT:
		var u := clampf(age / DISMOUNT_TIME, 0.0, 1.0)
		coast = coast.move_toward(Vector3.ZERO, BRAKE * 1.65 * delta)
		var prior := horse.global_position
		horse.global_position = host.mount_horse_coast(prior + coast * delta, horse.global_basis.z)
		var worked := horse.global_position - prior
		departed += worked
		horse.step(delta, worked / maxf(delta, 0.001), 0.0, 0.0)
		var at := hero.global_position + Vector3.UP * (maxf(0.0, last_seat.y - hero.global_position.y) * (1.0 - smoothstep(0.17, 1.0, u)) + sin(u * PI) * 0.26)
		hero.ride_pose(at, Vector3.ZERO, sin(u * PI) * -0.32, 1.0 - smoothstep(0.0, 0.66, u), 0.0, 0.0, 0.0, 0.0, 0.0, sin(u * PI) * 0.32, delta)
		if u >= 1.0:
			_dissolve(coast)
			_return_to_foot()
			host.mount_event("dismounted")
	elif state == State.AIR:
		var traveled := hero.global_position - collision_from
		last_q_travel += Vector2(traveled.x, traveled.z).length()
		var u := clampf(age / Q_AIR, 0.0, 1.0)
		var height := q_peak_height
		if u < Q_APEX_START:
			height = lerpf(leap_height, q_peak_height, sin(u / Q_APEX_START * PI * 0.5))
		elif u > Q_APEX_END:
			height *= 1.0 - pow((u - Q_APEX_END) / (1.0 - Q_APEX_END), 1.9)
		else:
			q_apex_frames += 1
		rider_height = height
		last_q_peak = maxf(last_q_peak, height)
		var flip := TAU * smoothstep(0.02, 0.89, u)
		var descent := smoothstep(0.64, 0.97, u)
		hero.ride_pose(hero.global_position + Vector3.UP * height, Vector3.ZERO, 0.0, 0.0, 0.0, 0.0, 0.0, flip, descent, sin(u * PI) * 0.91, delta)
		hero.leap_blade(flip)
		hero.trail_window = u <= 0.95
		hero.jump_trail = true
		if age + 0.000001 >= Q_AIR:
			_land_q()
	elif state == State.RECOVERY:
		var follow := 1.0 - smoothstep(0.06, Q_RECOVERY, age)
		hero.ride_pose(hero.global_position, Vector3.ZERO, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, follow, follow * 0.28, delta)
		if age + 0.000001 >= Q_RECOVERY:
			finish_leap_recovery()
	elif state == State.FALL:
		var u := clampf(age / FALL_LANDING, 0.0, 1.0)
		var y := maxf(0.0, leap_height * (1.0 - u * u) + sin(u * PI) * 0.1)
		var down := smoothstep(0.0, 1.0, u) * (1.0 - smoothstep(0.56, 0.99, age))
		hero.ride_pose(hero.global_position + Vector3.UP * y, Vector3.ZERO, down * 0.34, 0.0, 0.0, 0.0, 0.0, -down * 1.43, 0.0, down * 0.40, delta)
		if age + 0.000001 >= CombatControl.TIMES[CombatControl.State.UNHORSED]:
			_return_to_foot()
	dust.step(delta, horse.hoof_contacts, horse.basis.z,
		jump.landed or (state == State.RIDING and jump.phase == MountJump.Phase.GROUND), sprinting)
	if jump.landed:
		jump.landed = false
		if state == State.RIDING and jump_dismount_queued and (hero.can_move() or CombatControl.is_stagger(hero.control_state)):
			_end_attached_jump()
			_dismount()
	assembly.step(delta)
	ground.step(delta)
	_step_shock(delta)


func _summon(velocity: Vector3, movement: Vector3) -> void:
	state = State.SUMMON
	age = 0.0
	slash_index = -1
	slash_queued = false
	hero.guard_pressed = false
	hero.mounted_pose = true
	hero.mounted_control = true
	coast = velocity
	if not coast.is_zero_approx():
		hero.rotation.y = atan2(coast.x, coast.z)
	elif not movement.is_zero_approx():
		hero.rotation.y = atan2(movement.x, movement.z)
	speed = coast.length()
	turn = 0.0
	reversing = false
	damped_seat_y = 0.0
	horse.global_position = hero.global_position
	horse.rotation.y = hero.rotation.y
	horse.initialized = false
	horse.step(0.0, velocity, 0.0, 0.0)
	assembly.begin(horse, true, velocity)
	host.mount_event("summon")


func _dismount() -> void:
	state = State.DISMOUNT
	age = 0.0
	slash_index = -1
	coast = actual.limit_length(speed)
	departed = Vector3.ZERO
	dismount_start = hero.global_position
	dismount_horse_yaw = horse.rotation.y
	last_seat = horse.seat_world() + SEAT_DROP
	host.mount_event("dismount")


func _leap_from_air(aim: Vector3) -> void:
	var seated := horse.seat_world() + SEAT_DROP
	_windup(aim)
	jump.detached = true
	jump_dismount_queued = false
	_take_off(seated)


func _windup(aim: Vector3) -> void:
	if CombatControl.is_stagger(hero.control_state):
		hero.clear_control()
		hero.control_push = Vector3.ZERO
	slash_index = -1
	slash_queued = false
	sprinting = false
	state = State.WINDUP
	age = 0.0
	q_cooldown = Q_COOLDOWN
	var limit := deg_to_rad(Q_AIM_LIMIT)
	var heading := hero.rotation.y + clampf(angle_difference(hero.rotation.y, atan2(aim.x, aim.z)), -limit, limit)
	leap_direction = Vector3.BACK.rotated(Vector3.UP, heading)
	host.mount_event("q_windup")


func _take_off(seated: Vector3) -> void:
	state = State.AIR
	age = 0.0
	q_takeoff_at = host.raw_clock
	hero.mounted_control = false
	hero.mounted_skill_armor = CombatControl.Armor.STAGGER
	last_q_travel = 0.0
	leap_height = maxf(0.0, seated.y - hero.global_position.y)
	rider_height = leap_height
	q_peak_height = maxf(Q_HEIGHT, leap_height + 0.45) if jump.detached else Q_HEIGHT
	leap_drive = lerpf(0.064, 0.14, clampf(actual.length() / RUN_SPEED, 0.0, 1.0))
	hero.rotation.y = atan2(leap_direction.x, leap_direction.z)
	hero.clear_hit_flash()
	last_q_peak = 0.0
	q_apex_frames = 0
	if not jump.detached:
		_dissolve(actual + leap_direction * 1.55)
	host.mount_event("q_air")


func _land_q() -> void:
	state = State.RECOVERY
	age = 0.0
	q_landed_at = host.raw_clock
	last_q_landing = hero.global_position
	last_q_forward = leap_direction
	last_q_hits = host.mount_impact(last_q_landing, last_q_forward, Q_RADIUS, Q_HURT)
	if last_q_hits > 0:
		host.start_hitstop(Q_HITSTOP)
	ground.ground(last_q_landing, last_q_forward)
	shock_age = 0.0
	shock.position = last_q_landing + Vector3.UP * 0.034
	shock.rotation.y = hero.rotation.y
	shock.show()
	_step_shock(0.0)
	host.mount_event("q_landed")


func _step_shock(delta: float) -> void:
	if not shock.visible:
		return
	shock_age += delta
	var t := clampf(shock_age / 0.46, 0.0, 1.0)
	var expand := lerpf(0.24, Q_RADIUS * 1.23, 1.0 - pow(1.0 - t, 2.8))
	shock.scale = Vector3(expand, 0.032 * (1.0 - t) + 0.024, expand)
	shock_material.albedo_color = Color(1.0, 0.83, 0.48, 0.88 * (1.0 - t))
	if t >= 1.0:
		shock.hide()


func _on_control(hit: CombatControl.State) -> void:
	if hit == CombatControl.State.UNHORSED:
		unhorse(hero.control_direction)
		return
	if not hero.mounted_pose or state == State.FALL:
		return
	slash_index = -1
	slash_queued = false
	if has_capsule():
		hero.control_push = Vector3.ZERO
		hero.recoil = Vector3.ZERO
		if CombatControl.stops_mount(hero.control_source):
			if jump.phase == MountJump.Phase.AIR:
				control_brake_on_landing = true
			else:
				if jump.phase == MountJump.Phase.CROUCH:
					_end_attached_jump()
				_begin_control_brake()
	if state == State.WINDUP:
		state = State.RIDING
		age = 0.0
		hero.mounted_skill_armor = CombatControl.Armor.NONE
	elif state == State.AIR or state == State.RECOVERY:
		_return_to_foot()


func unhorse(direction: Vector3) -> void:
	if not can_be_unhorsed():
		return
	var in_jump := state == State.RIDING and jump.phase == MountJump.Phase.AIR
	if in_jump:
		# A strike can land after the capsule moves but before the saddle pose is updated.
		horse.global_position = hero.global_position + Vector3.UP * jump.height()
		horse.rotation.y = jump.heading
	leap_height = maxf(0.0, horse.seat_world().y + SEAT_DROP.y - hero.global_position.y)
	fall_start_height = leap_height
	if in_jump:
		jump.detached = true
		jump_dismount_queued = false
	else:
		_end_attached_jump()
		_dissolve(actual)
	state = State.FALL
	age = 0.0
	slash_index = -1
	coast = -direction * 2.8
	hero.rotation.y = atan2(direction.x, direction.z)
	hero.mounted_skill_armor = CombatControl.Armor.NONE
	hero.mounted_pose = true
	hero.mounted_control = false
	hero.recoil = Vector3.ZERO
	host.mount_event("unhorsed")


func _dissolve(momentum: Vector3) -> void:
	sprinting = false
	assembly.begin(horse, false, momentum)
	horse.hide()
	b_cooldown = SUMMON_COOLDOWN
	dissolve_count += 1
	host.mount_event("dissolve")


func _return_to_foot() -> void:
	state = State.FOOT
	age = 0.0
	speed = 0.0
	control_brake_left = 0.0
	control_brake_on_landing = false
	hero.mounted_pose = false
	hero.mounted_control = false
	hero.mounted_skill_armor = CombatControl.Armor.NONE
	rider_height = 0.0
	hero.pose(0.0, 0.0)


func _queue_slash(aim: Vector3) -> void:
	if slash_index == 0 and slash_age > 0.11:
		slash_queued = true
	elif slash_index < 0:
		var lateral := hero.global_basis.x.dot(aim)
		var side := signf(lateral) if absf(lateral) > sin(deg_to_rad(AIM_DEAD_ZONE)) else -last_side
		_begin_slash(0, side)


func _begin_slash(index: int, side: float) -> void:
	slash_index = index
	slash_age = 0.0
	slash_side = side
	last_side = side
	slash_queued = false
	host.mount_event("slash_left" if side > 0.0 else "slash_right")
	if index == 1:
		host.mount_event("mounted_combo")


func _advance_slash(delta: float) -> void:
	if slash_index < 0:
		return
	var release: float = SLASH_DURATION[slash_index] * 0.43
	slash_age += delta
	if slash_age >= release and slash_age - delta < release:
		host.mount_slash(slash_side, SLASH_RANGE, SLASH_ANGLE, 23 + slash_index * 7)
	if slash_age >= SLASH_DURATION[slash_index]:
		if slash_queued:
			_begin_slash(1, -slash_side)
		else:
			slash_index = -1


func charging() -> bool:
	return state == State.RIDING and jump.phase == MountJump.Phase.GROUND and speed >= CHARGE_SPEED and not hero.is_pinned() and not _control_stops_horse()


func ram(target: Unit, side: float) -> void:
	if not charging() or target.health <= 0 or target.clock < target.ram_rehit_at:
		return
	var lateral := hero.basis.x * side
	var forward := hero.basis.z
	if target.damage(CHARGE_HURT, (lateral + forward * 0.3).normalized(), CombatControl.State.STAGGER) <= 0:
		return
	target.ram_rehit_at = target.clock + CHARGE_REHIT
	if charge_lock == 0.0:
		speed *= CHARGE_BRAKE
		charge_lock = 0.16
	horse.settle = 0.38
	charge_count += 1
	host.mount_event("charge")
