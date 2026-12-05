extends RefCounted

const Rules = preload("res://scripts/control.gd")
const Riding = preload("res://scripts/riding.gd")
const Stage = preload("res://scripts/stage.gd")
const Unit = preload("res://scripts/unit.gd")
const S = Rules.State
const CENTER := Vector3(0.0, 0.0, 4.7)
const SEGMENTS := [0.0, 2.5, 5.5, 9.0, 15.35, 21.55, 24.9]
const END_AT := 28.55
const CAPTURES := {
	"01_staggers_impact": 0.483, "01_staggers_recovery": 1.133,
	"02_knockback_slide": 3.46, "02_knockback_ready": 4.26,
	"03_knockdown_getup": 7.93, "03_getup_interrupted": 8.38,
	"04_t_launch_apex": 12.72, "04_t_launch_down": 13.35,
	"05_commander_guard": 15.85, "05_commander_guard_break": 16.47,
	"06_hero_stagger": 22.34, "06_hero_roll": 23.01,
	"07_mounted_q_turn": 26.48, "07_mounted_q_landing": 26.88,
}

var output := ""
var host: Node3D
var hero: Unit
var boss: Unit
var guards: Array[Unit] = []
var segment := -1
var previous := 0.0
var local_time := 0.0
var capturing := false
var complete := false
var captures := {}
var cues := {}
var air_peak := 0.0
var mounted_q := {}
var leap_origin := Vector3.ZERO
var sprinting := false
var knockback := {}
var knockback_origin := Vector3.ZERO
var guard_break := {}
var guard_break_origin := Vector3.ZERO
var field_clear_frames := 0
var stagger_time := -1.0
var stagger_frames: Array[Dictionary] = []
const STAGGER_TIMES := [0.15, 0.40, 0.80]


func prepare(arena: Node3D) -> Error:
	host = arena
	hero = host.hero
	boss = host.boss
	for enemy: Unit in host.enemies:
		if not enemy.commander and guards.size() < 3:
			guards.append(enemy)
	host._set_capture(false)
	host.hud.prompt.hide()
	host.hud.panel.hide()
	host.player_ring.hide()
	host.boss_ring.hide()
	if output.is_empty():
		return ERR_INVALID_PARAMETER
	return DirAccess.make_dir_recursive_absolute(output)


func input(at: float) -> Vector3:
	var next := segment
	for i in SEGMENTS.size():
		if at >= SEGMENTS[i]:
			next = i
	if next != segment:
		segment = next
		_stage_segment()
	local_time = at - float(SEGMENTS[segment])
	var move := Vector3.ZERO
	sprinting = false
	match segment:
		0:
			if _crossed(0.35):
				stagger_time = at
				for i in guards.size():
					guards[i].damage(1, -guards[i].basis.z, S.STAGGER_WEAK + i)
			if _crossed(0.53):
				cues.staggers = guards[0].control_state == S.STAGGER_WEAK and guards[1].control_state == S.STAGGER and guards[2].control_state == S.STAGGER_HEAVY
		1:
			sprinting = local_time >= 0.12 and local_time < 0.39
			if sprinting:
				move = Vector3.FORWARD
			if _crossed(0.36):
				host.requests.attack = true
			_knockback_cues()
		2:
			if _crossed(0.25):
				guards[0].damage(1, Vector3.FORWARD, S.KNOCKDOWN, 0.8)
			if _crossed(2.37):
				_title("KNOCKDOWN  /  GETTING UP", 1.0)
			if _crossed(2.69):
				var rising := guards[0].control_state == S.RISE_FROM_KNOCKDOWN
				guards[0].damage(1, Vector3.FORWARD, S.NONE)
				cues.getup_interrupted = rising and guards[0].can_act()
				_title("DAMAGE ENDS THE GET-UP", 0.73)
		3:
			if _crossed(0.24):
				host.requests.t = true
			if _crossed(3.06):
				for i in guards.size():
					var at_position := hero.position + Vector3((i - 1) * 1.32, 0, -1.32)
					_place(guards[i], at_position, 0.0)
			for target in guards:
				air_peak = maxf(air_peak, target.launch_height())
			if _crossed(3.86):
				cues.t_launch = air_peak >= 0.8
		4:
			if _crossed(0.28):
				boss.clock = 0.0
				boss.ai_ready_at = -INF
				host.requests.attack = true
			if _crossed(0.31):
				boss.ai_ready_at = INF
				cues.commander_guard = boss.guard_pressed
				hero.combo = 2
			if boss.control_state == S.GUARD_BREAK:
				if not guard_break.has("hit_s"):
					guard_break.hit_s = at
					guard_break.guard_value = boss.guard_value
					_title("GUARD BREAK  /  5.0 S", 5.0)
				if boss.control_push.is_zero_approx() and not guard_break.has("push_m"):
					var offset := boss.position - guard_break_origin
					guard_break.raw_push_m = Vector2(offset.x, offset.z).length()
					guard_break.push_m = snappedf(guard_break.raw_push_m, 0.00001)
					guard_break.torso_pitch_deg = rad_to_deg(boss.rig.rotation.x)
					cues.commander_break = boss.guard_value == 0.0 and absf(guard_break.push_m - 1.5) < 0.015 \
						and absf(guard_break.torso_pitch_deg) < 42.0
		5:
			if _crossed(0.24):
				boss.ai_target = hero
				boss.request_attack()
			if _crossed(0.80):
				cues.hero_stagger = hero.control_state == S.STAGGER_HEAVY
			if _crossed(1.20):
				host.requests.roll = true
				_title("ALT ROLL  /  STAGGER CLEARED", 1.40)
			if _crossed(1.37):
				cues.roll_exit = hero.action == Unit.Action.ROLL and hero.control_state == S.NONE
		6:
			_mounted_q_cues()
	previous = local_time
	return move


func _stage_segment() -> void:
	previous = -1.0
	for unit: Unit in host.units:
		unit.ai_ready_at = INF
		unit.health = 0
		unit.hide()
	_place(hero, CENTER + Vector3.LEFT * 2.6, PI)
	host.hero_move.slash_cooldown = 0.0
	host.hero_move.slash_age = -1.0
	host.hitstop = 0.0
	host.shake = 0.0
	match segment:
		0:
			var columns := [-1.80, 0.27, 2.54]
			for i in guards.size():
				_place(guards[i], CENTER + Vector3.RIGHT * columns[i], 1.35)
			_title("WEAK  /  ORDINARY  /  HEAVY STAGGER")
		1:
			host.yaw = 0.0
			_place(hero, CENTER + Vector3.BACK * 2.60, PI)
			_place(guards[0], CENTER + Vector3.FORWARD * 0.91, 0.0)
			knockback_origin = guards[0].position
			_title("SPRINT SLASH  /  HERO VS GUARD")
		2:
			_place(guards[0], CENTER, 0.0)
			_title("KNOCKDOWN  /  2.1 S ON THE GROUND")
		3:
			_place(hero, CENTER + Vector3.BACK * 1.10, PI)
			for i in guards.size():
				_place(guards[i], CENTER + Vector3((i - 1) * 1.30, 0.0, -2.0), 0.0)
			_title("T  /  FINAL STRIKE LAUNCHES")
		4:
			_place(hero, CENTER + Vector3.BACK * 1.08, PI)
			_place(boss, CENTER, 0.0)
			boss.ai_delay = INF
			boss.guard_value = 35.0
			boss.clock = 0.0
			boss.guard_hit_at = 0.0
			guard_break_origin = boss.position
			guard_break.guard_at_start = boss.guard_value
			guard_break.expected_push_m = 1.5
			host.hud.panel.show()
			_title("COMMANDER GUARD  /  35 / 120")
		5:
			_place(hero, CENTER + Vector3.BACK * 0.65, PI)
			_place(boss, CENTER - Vector3.BACK * 0.82, 0.0)
			boss.commander_attack_count = 0
			host.hud.panel.show()
			_title("COMMANDER STRIKE  /  HEAVY STAGGER")
		6:
			_place(hero, CENTER + Vector3.BACK * 0.70, PI)
			_place(boss, CENTER + Vector3(-0.60, 0.0, -0.80), 0.38)
			_place(guards[0], CENTER + Vector3(2.9, 0.0, 1.46), -PI / 2.0)
			host.yaw = 0.0
			host.riding.b_cooldown = 0.0
			host.riding.q_cooldown = 0.0
			host.hud.panel.show()
			_title("MOUNTED Q  /  LEAP SLASH WITH AIRBORNE STEERING")
	if segment < 4:
		host.hud.panel.hide()
	if segment == 0 or segment == 2:
		hero.hide()
	host.prior_position = hero.position


func _knockback_cues() -> void:
	var guard := guards[0]
	if guard.control_state != S.KNOCKBACK:
		return
	var age := guard.control_elapsed
	if not knockback.has("hit_s"):
		knockback.hit_s = host.raw_clock
		knockback.damage = guard.max_health - guard.health
		_title("KNOCKBACK  /  0-1 S: MOVEMENT AND ATTACK LOCKED")
	if age >= 0.48 and not cues.has("knockback_locked"):
		guard.request_attack()
		cues.knockback_locked = guard.action != Unit.Action.ATTACK and not guard.can_move()
	if age + 0.000001 >= 1.0 and not knockback.has("push_m"):
		var offset := guard.position - knockback_origin
		knockback.push_m = Vector2(offset.x, offset.z).length()
		knockback.ready_position = guard.position
		_title("KNOCKBACK  /  ATTACK READY, FEET PLANTED")
	if age + 0.000001 >= 1.30 and not cues.has("knockback_attack"):
		var stationary: bool = guard.position.is_equal_approx(knockback.ready_position)
		cues.knockback_ready = guard.can_act() and not guard.can_move() and stationary and knockback.push_m >= 1.8
		knockback.erase("ready_position")
		knockback.counter_at_s = age
		guard.ai_target = hero
		guard.request_attack()
		cues.knockback_attack = guard.action == Unit.Action.ATTACK and guard.control_state == S.NONE
		_title("GUARD COUNTERS AT 1.30 S  /  KNOCKBACK ENDS", 1.0)


func _mounted_q_cues() -> void:
	var riding: Riding = host.riding
	if _crossed(0.18):
		host.requests.b = true
	if _crossed(0.62):
		boss.request_attack()
	if boss.strike and not cues.has("mounted_stagger"):
		# Stage the stagger component of the commander's blow. Live heavy
		# contacts additionally unhorse and are covered by the mount replay.
		hero.damage(14, (hero.position - boss.position).normalized(), S.STAGGER_HEAVY)
		cues.mounted_stagger = riding.state == Riding.State.RIDING and hero.control_duration == 1.66
		_title("HEAVY STAGGER  /  Q CLEARS IT", 1.5)
	if hero.control_state == S.STAGGER_HEAVY and hero.control_elapsed + 0.000001 >= 0.20 and not mounted_q.has("input_s"):
		mounted_q.input_s = hero.control_elapsed
		host.requests.q = true
	if riding.state == Riding.State.AIR:
		if not cues.has("mounted_q_takeoff"):
			leap_origin = hero.position
			cues.mounted_q_takeoff = hero.control_state == S.NONE and mounted_q.has("input_s")
			_title("MOUNTED Q  /  TURN 90 DEGREES IN AIR", 1.3)
		host.yaw = -PI / 2.0 * smoothstep(0.0, 0.055, riding.age + 1.0 / 60.0)
	if riding.state == Riding.State.RECOVERY and not cues.has("mounted_q_landing"):
		var landing := riding.last_q_landing
		var horizontal := landing - leap_origin
		var hit := guards[0].control_state == S.KNOCKDOWN
		cues.mounted_q_landing = hit and riding.last_q_hits > 0 and horizontal.x >= 1.8 \
			and absf(riding.last_q_travel - Riding.Q_DISTANCE) <= 0.15
		mounted_q.landing_xz = [landing.x, landing.z]
		mounted_q.takeoff_xz = [leap_origin.x, leap_origin.z]
		mounted_q.path_m = riding.last_q_travel
		mounted_q.airtime_s = riding.q_landed_at - riding.q_takeoff_at
		mounted_q.peak_height_m = riding.last_q_peak
		mounted_q.landing_aim_error_deg = rad_to_deg(Vector3.RIGHT.angle_to(riding.last_q_forward))
		mounted_q.side_target_hit = hit


func _place(unit: Unit, point: Vector3, heading: float) -> void:
	unit.clear_control(false)
	unit.action = Unit.Action.IDLE
	unit.ai_target = null
	unit.strike = false
	unit.guard_value = unit.guard_max
	unit.guard_pressed = false
	unit.guard_weight = 0.0
	unit.guard_ai_until = -INF
	unit.control_push = Vector3.ZERO
	unit.recoil = Vector3.ZERO
	unit.health = 2000
	unit.max_health = unit.health
	unit.pose_blend_remaining = 0.0
	unit.position = point
	unit.rotation.y = heading
	unit.show()
	unit.pose(0.0, 0.0)


func _crossed(at: float) -> bool:
	return previous < at and local_time >= at


func _title(message: String, duration: float = 5.0) -> void:
	host.hud.announce(message, host.clock, duration)


func present() -> void:
	if host.hud.feedback.text.begins_with("FIELD CLEAR"):
		field_clear_frames += 1
	host.player_ring.hide()
	host.boss_ring.hide()
	var subject := CENTER + Vector3.UP * 0.62
	var distance := 5.0
	var azimuth := 0.28
	match segment:
		0:
			host.stage.follow(CENTER + Vector3.DOWN * 0.26, host.CAMERA_DISTANCE, 0.0, Stage.PITCH, Stage.FEET_SCREEN_Y)
			if not capturing:
				_capture_due()
			return
		1:
			subject = hero.position.lerp(guards[0].position, 0.53) + Vector3.UP * 0.65
			distance = 5.0
			azimuth = 1.27
		2:
			distance = 4.4
			azimuth = 0.60
		3:
			subject = hero.position + Vector3(0, 0.69, -0.98)
			distance = 6.0
			azimuth = 0.33
		4:
			subject = boss.position.lerp(hero.position, 0.32) + Vector3.UP * 0.67
			distance = 5.2
			azimuth = 0.90
		5:
			subject += Vector3.BACK * 0.42
			distance = 5.5
			azimuth = 0.90
		6:
			subject = hero.position.lerp(guards[0].position, 0.30) + Vector3.UP * (0.82 + host.riding.rider_height * 0.35)
			distance = 5.8
			azimuth = host.yaw
	host.stage.frame(subject, distance, azimuth, 20.0)
	if not capturing:
		_capture_due()


func _capture_due() -> void:
	if segment == 0 and stagger_time >= 0.0 and stagger_frames.size() < STAGGER_TIMES.size():
		var wanted: float = STAGGER_TIMES[stagger_frames.size()]
		var age: float = host.raw_clock - stagger_time + 1.0 / 60.0
		if age + 0.000001 >= wanted:
			capturing = true
			var name := "stagger_%02d" % roundi(wanted * 100.0)
			var centers: Array = []
			var pitch: Array[float] = []
			for guard in guards:
				var center: Vector2 = host.stage.camera.unproject_position(guard.position + Vector3.UP * 0.60)
				centers.append([center.x, center.y])
				pitch.append(rad_to_deg(guard.rig.rotation.x))
			await RenderingServer.frame_post_draw
			var image := host.get_viewport().get_texture().get_image()
			if image.save_png(output.path_join(name + ".png")) != OK:
				host._fail("Cannot save stagger comparison row " + name)
				return
			stagger_frames.append({"file": name + ".png", "age_s": age, "centers_px": centers, "body_pitch_deg": pitch})
			if wanted == 0.15 or wanted == 0.80:
				var key := "01_staggers_impact" if wanted == 0.15 else "01_staggers_recovery"
				if image.save_png(output.path_join(key + ".png")) != OK:
					host._fail("Cannot save control replay frame " + key)
					return
				captures[key] = host.raw_clock
			capturing = false
			return
	for key in CAPTURES:
		if key.begins_with("01_"):
			continue
		if host.raw_clock >= CAPTURES[key] and not captures.has(key):
			capturing = true
			await RenderingServer.frame_post_draw
			var image := host.get_viewport().get_texture().get_image()
			if image.save_png(output.path_join(key + ".png")) != OK:
				host._fail("Cannot save control replay frame " + key)
			captures[key] = host.raw_clock
			capturing = false
			return
	if host.raw_clock < END_AT or complete:
		return
	complete = true
	var file := FileAccess.open(output.path_join("showcase.json"), FileAccess.WRITE)
	if file == null:
		host._fail("Cannot write control replay evidence")
		return
	file.store_string(JSON.stringify({"cues": cues, "launch_peak_m": air_peak, "mounted_q": mounted_q,
		"knockback": knockback, "guard_break": guard_break, "captures_s": captures,
		"stagger_comparison_frames": stagger_frames, "field_clear_frames": field_clear_frames}, "\t", false) + "\n")
	if cues.size() != 13 or false in cues.values() or captures.size() != CAPTURES.size() or stagger_frames.size() != 3 or field_clear_frames > 0:
		host._fail("Control replay missed a cue: " + JSON.stringify(cues))
		return
	print("VALIDATED control showcase: 7 scenes, %d PNGs, 3 stagger comparison rows, knockback %.2f m, guard break push %.2f m" %
		[captures.size(), knockback.push_m, guard_break.push_m])
	host.get_tree().quit.call_deferred(0)
