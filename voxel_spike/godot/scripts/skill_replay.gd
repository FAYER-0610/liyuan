extends RefCounted

const Unit = preload("res://scripts/unit.gd")
const Skills = preload("res://scripts/skills.gd")
const Stage = preload("res://scripts/stage.gd")

const Q_AT := 2.50
const E_AT := 6.15
const T_AT := 10.60
const TURN_AT := 19.50
const TURN_DURATION := 3.10
const END_AT := 27.0
const BUTTONS := {Q_AT: "q", E_AT: "e", T_AT: "t", TURN_AT: "t"}
const TARGETS := [
	Vector2(0.55, 5.25), Vector2(-0.69, 3.93), Vector2(-0.20, 2.43),
	Vector2(-1.50, 5.62), Vector2(1.48, 5.75), Vector2(-2.36, 4.77), Vector2(1.87, 3.79),
	Vector2(-0.94, 2.80), Vector2(-2.63, 2.49), Vector2(0.87, 2.83), Vector2(-0.88, 0.86), Vector2(0.87, 1.50),
	Vector2(0.71, -0.28), Vector2(-3.66, 1.37), Vector2(-3.96, 2.41), Vector2(-4.26, 3.60),
	Vector2(-3.18, 5.07), Vector2(-2.32, 4.10), Vector2(-0.92, 5.44), Vector2(-1.68, 0.02),
	Vector2(1.57, 0.42), Vector2(2.84, 0.87), Vector2(-0.62, -1.23), Vector2(0.72, -1.60),
	Vector2(-2.55, 1.10), Vector2(2.83, 2.10),
]

var output := ""
var move := Vector3.ZERO
var sprint := false
var guard := false
var previous := 0.0
var view_yaw := 0.0
var hit_probe := {}
var complete := false
var failure := ""
var report := {}
var camera := {}


func prepare(host: Node3D) -> Error:
	host.skills.recording = true
	camera = {"pitch_deg": host._camera_pitch(), "distance_m": host.camera_distance,
		"reticle": [Stage.RETICLE_SCREEN.x, Stage.RETICLE_SCREEN.y]}
	for index in host.enemies.size():
		var unit: Unit = host.enemies[index]
		var target: Vector2 = TARGETS[index]
		unit.position = Vector3(target.x, 0, target.y)
		unit.rotation.y = atan2(host.hero.position.x - target.x, host.hero.position.z - target.y)
		unit.health = 140 if unit.commander else (126 if index < 7 else 115)
		unit.max_health = unit.health
		unit.ai_ready_at = INF
	for index in host.allies.size():
		var ally: Unit = host.allies[index]
		ally.position = Vector3(2.7 + float(index % 3) * 0.93, 0.0, 8.1 + floorf(float(index) / 3.0) * 1.15)
		ally.ai_ready_at = INF
	if not output.is_empty():
		return DirAccess.make_dir_recursive_absolute(output)
	return OK


func input(host: Node3D, at: float) -> void:
	# Match the mouse route. Positive camera yaw pans left for a -Z view.
	var desired := PI * clampf((at - TURN_AT) / TURN_DURATION, 0.0, 1.0)
	host._look(Vector2(desired - view_yaw, 0.0))
	view_yaw = desired
	for time: float in BUTTONS:
		if _crossed(at, time):
			if time == TURN_AT:
				host.skills.cooldowns.t = 0.0
			host.requests[BUTTONS[time]] = true
	if _crossed(at, T_AT + 0.58):
		_probe_hit(host)
		host.requests.attack = true
		host.requests.roll = true
		host.requests.q = true
		host.requests.b = true
	if _crossed(at, T_AT + 3.92):
		host.requests.attack = true
	previous = at


func _probe_hit(host: Node3D) -> void:
	var hero: Unit = host.hero
	var boss: Unit = host.boss
	var saved := boss.position
	var saved_yaw := boss.rotation.y
	var before := hero.health
	var was_casting: bool = host.skills.locked() and host.skills.skill == "t"
	boss.position = hero.position + hero.basis.z * 1.11
	boss.rotation.y = hero.rotation.y + PI
	host._strike(boss, [hero])
	boss.position = saved
	boss.rotation.y = saved_yaw
	hit_probe = {"time_s": host.raw_clock, "hp_before": before, "hp_after": hero.health,
		"cast": host.skills.cast_id, "casting_before": was_casting, "casting_after": host.skills.locked()}


func _crossed(at: float, expected: float) -> bool:
	return previous < expected and at >= expected


func finish_if_due(host: Node3D) -> void:
	if complete or host.raw_clock < END_AT:
		return
	complete = true
	var skills: Skills = host.skills
	var hits := {"q": 0, "e": 0, "t": 0}
	var cast_counts := {1: 0, 2: 0, 3: 0, 4: 0}
	var max_yaw := 0.0
	var max_reticle := 0.0
	var first_yaw := 0.0
	var last_yaw := 0.0
	var reactions_by_impact := {}
	for strike in skills.strikes:
		hits[strike.skill] += int(strike.hits)
		cast_counts[strike.cast] += 1
		if strike.cast == 4:
			max_yaw = maxf(max_yaw, strike.yaw_error_deg)
			max_reticle = maxf(max_reticle, strike.reticle_error_deg)
			if cast_counts[4] == 1:
				first_yaw = strike.attack_yaw_deg
			last_yaw = strike.attack_yaw_deg
		if strike.has("reactions"):
			var id := "%s%d" % [strike.skill.to_upper(), strike.cast]
			var count := 0
			var farthest := 0.0
			var knockdowns := 0
			var peak := 0.0
			for reaction: Dictionary in strike.reactions:
				farthest = maxf(farthest, reaction.displacement_m)
				knockdowns += int(reaction.down_pose_visible)
				peak = maxf(peak, reaction.launch_peak_m)
				match strike.skill:
					"q":
						count += int(reaction.down_pose_visible)
					"e":
						count += int(reaction.peak_displacement_m >= 1.8)
					"t":
						count += int(reaction.launch_peak_m >= 0.8)
			reactions_by_impact[id] = {"passed": count, "farthest_m": farthest, "down_poses": knockdowns, "launch_peak_m": peak}
	var spread := absf(rad_to_deg(angle_difference(deg_to_rad(first_yaw), deg_to_rad(last_yaw))))
	var took_hit := bool(hit_probe.get("casting_before", false)) and bool(hit_probe.get("casting_after", false)) \
		and int(hit_probe.get("hp_after", 0)) < int(hit_probe.get("hp_before", 0))
	report = {"duration_s": host.raw_clock, "casts": skills.casts, "strikes": skills.strikes, "burn_ticks": skills.burns,
		"hit_probe": hit_probe, "hits": hits, "segments_by_cast": cast_counts, "turn_degrees": rad_to_deg(view_yaw),
		"camera": camera, "reaction_checks": reactions_by_impact,
		"turning_attack_spread_deg": spread, "max_turning_yaw_error_deg": max_yaw, "max_turning_reticle_error_deg": max_reticle}
	if skills.casts.size() != 4 or cast_counts != {1: 2, 2: 2, 3: 8, 4: 8}:
		failure = "Skills replay did not complete Q, E and both 8-beat T casts"
	elif hits.q < 1 or hits.e < 1 or hits.t < 1:
		failure = "A skill missed every enemy: %s" % hits
	elif max_yaw >= 15.0 or max_reticle >= 15.0 or spread <= 150.0:
		failure = "Turning T lost its aim: yaw %.2f°, reticle %.2f°, steering %.2f°" % [max_yaw, max_reticle, spread]
	elif not took_hit or int(hit_probe.cast) != 3:
		failure = "T did not absorb an enemy hit and complete its cast"
	elif skills.burns.size() != Skills.BURN_TICKS:
		failure = "Q had %d burn ticks" % skills.burns.size()
	elif not is_equal_approx(float(camera.pitch_deg), Stage.PITCH) or not is_equal_approx(float(camera.distance_m), host.CAMERA_DISTANCE):
		failure = "Skills replay camera diverged from the default game camera"
	else:
		for id in ["Q1", "E2", "T3", "T4"]:
			var check: Dictionary = reactions_by_impact.get(id, {})
			if int(check.get("passed", 0)) < 1:
				failure = "Skills replay %s did not meet its control threshold: %s" % [id, check]
				break
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("skill_log.json"), FileAccess.WRITE)
		if file == null:
			failure = "Cannot write skill replay JSON"
		else:
			file.store_string(JSON.stringify(report, "\t", false) + "\n")


func validation_line() -> String:
	return "VALIDATED skills Q/E/T %d/%d/%d hits, 2/2/8/8 impacts, 3 burn ticks, turning T yaw error %.2f°, reticle error %.2f°, attack spread %.2f°, boss hit %d HP kept T casting" % [
		report.hits.q, report.hits.e, report.hits.t, report.max_turning_yaw_error_deg, report.max_turning_reticle_error_deg,
		report.turning_attack_spread_deg, int(hit_probe.hp_before) - int(hit_probe.hp_after)]


func reactions_line() -> String:
	var keys := ["Q1", "E2", "T3", "T4"]
	var values: Array[String] = []
	for key in keys:
		var check: Dictionary = report.reaction_checks[key]
		values.append("%s %.2f m displacement / %d down poses / %.2f m launch height" % [key, check.farthest_m, check.down_poses, check.launch_peak_m])
	return "VALIDATED skill reactions (Q knockdown, E >= 1.80 m, T >= 0.80 m): " + ", ".join(values)


static func validate(host: Node3D) -> String:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(1280, 800)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	host.add_child(viewport)
	var scene := load("res://arena.tscn") as PackedScene
	var test = scene.instantiate()
	var fixture = load("res://scripts/skill_replay.gd").new()
	test.skill_replay = fixture
	viewport.add_child(test)
	test.set_process(false)
	test.set_physics_process(false)
	for i in int(END_AT * 60.0) + 2:
		test._physics_process(1.0 / 60.0)
		if fixture.complete:
			break
	viewport.queue_free()
	if not fixture.complete:
		return "Skills validation replay did not finish"
	if fixture.failure.is_empty():
		print(fixture.validation_line())
		print(fixture.reactions_line())
	return fixture.failure
