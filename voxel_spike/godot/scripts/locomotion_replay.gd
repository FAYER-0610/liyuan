extends RefCounted

const Unit = preload("res://scripts/unit.gd")
const HeroMove = preload("res://scripts/hero_move.gd")

const END_AT := 23.35
const BUTTONS := {
	10.56: "jump", 10.80: "jump", 11.82: "jump", 14.65: "jump",
	16.72: "attack", 17.64: "attack", 19.73: "attack", 21.82: "roll",
}
const MOMENTS := {
	"01_walk": 2.75, "02_run": 4.77, "03_sprint": 7.12,
	"04_jump_windup": 10.629, "05_jump_air": 10.98, "06_jump_land": 11.31,
	"07_slash_windup": 19.88, "08_slash_swing": 20.01, "09_slash_recover": 20.17,
}

var output := ""
var quit_on_completion := false
var complete := false
var previous := 0.0
var previous_yaw := 0.0
var speed_samples := {"walk": [], "run": [], "sprint": []}
var slash_speed_samples: Array[float] = []
var jumps: Array[Dictionary] = []
var slashes: Array[Dictionary] = []
var knockbacks: Array[Dictionary] = []
var captures := {}
var capturing := false
var was_airborne := false
var roll_seen := false
var last_y := 0.0


func prepare(arena: Node3D) -> Error:
	if not output.is_empty():
		var result := DirAccess.make_dir_recursive_absolute(output)
		if result != OK:
			return result
	var targets: Array[Unit] = [arena.enemies[0], arena.enemies[1], arena.boss]
	for unit: Unit in arena.units.duplicate():
		if unit != arena.hero and not targets.has(unit):
			arena.units.erase(unit)
			arena.enemies.erase(unit)
			arena.allies.erase(unit)
			unit.queue_free()
	var locations := [Vector3(-12.40, 0, 8.65), Vector3(-11.97, 0, 7.43), Vector3(-11.97, 0, 9.82)]
	for i in targets.size():
		var target := targets[i]
		target.position = locations[i]
		target.rotation.y = PI * 0.50
		target.ai_ready_at = INF
	return OK


func input(at: float) -> Dictionary:
	var route := -PI * 0.5 * (smoothstep(6.95, 7.70, at) + smoothstep(8.10, 9.30, at)
		+ smoothstep(12.40, 13.40, at))
	var first_leg := at >= 0.40 and at < 14.15
	var first_slash_leg := at >= 16.25 and at < 18.00
	var second_slash_leg := at >= 18.90 and at < 21.20
	var move := Vector3.FORWARD.rotated(Vector3.UP, route) if first_leg or first_slash_leg or second_slash_leg else Vector3.ZERO
	var side_view := 0.86 * smoothstep(0.0, 0.30, at) * (1.0 - smoothstep(15.38, 16.17, at))
	var view := route + side_view
	view += 0.32 * smoothstep(17.76, 18.45, at) * (1.0 - smoothstep(19.00, 19.88, at))
	var command := {"move": move.rotated(Vector3.UP, -view), "look": Vector2(view - previous_yaw, 0),
		"walk": at < 3.40, "sprint": (first_leg and at >= 6.40) or first_slash_leg or second_slash_leg,
		"wheel": 0.0, "attack": false, "jump": false, "roll": false}
	for button_time in BUTTONS:
		if previous < button_time and at >= button_time:
			command[BUTTONS[button_time]] = true
	previous = at
	previous_yaw = view
	return command


func observe(arena: Node3D, delta: float) -> void:
	if complete:
		return
	var at: float = arena.raw_clock
	var position: Vector3 = arena.hero.position
	var speed: float = arena.ground_velocity.length()
	var movement: HeroMove = arena.hero_move
	if at >= 1.0 and at < 3.15:
		speed_samples.walk.append(speed)
	elif at >= 4.0 and at < 6.15:
		speed_samples.run.append(speed)
	elif at >= 6.59 and at < 10.39:
		speed_samples.sprint.append(speed)
	if movement.slash_age > 0.02 and at < 18.0:
		slash_speed_samples.append(speed)
	var airborne := movement.jump == HeroMove.Jump.AIR
	if airborne and not was_airborne:
		jumps.append({"takeoff_s": at, "peak_m": 0.0, "takeoff_speed_mps": speed})
	if airborne:
		jumps.back().peak_m = maxf(jumps.back().peak_m, position.y)
	elif was_airborne:
		jumps.back().landing_s = at
		jumps.back().airtime_s = at - float(jumps.back().takeoff_s)
		jumps.back().landing_height_m = position.y
	last_y = position.y
	was_airborne = airborne
	roll_seen = roll_seen or arena.hero.action == Unit.Action.ROLL
	for i in range(knockbacks.size() - 1, -1, -1):
		var sample := knockbacks[i]
		var target: Unit = sample.target
		if target.control_push.is_zero_approx() and at > float(sample.time) + delta:
			var displacement: Vector3 = target.position - sample.start
			var distance := displacement.dot(sample.heading)
			sample.slash.knockback_m.append(distance)
			knockbacks.remove_at(i)
	if at >= END_AT:
		_finish(arena)


func on_slash(arena: Node3D, hits: Array[Unit]) -> void:
	var movement: HeroMove = arena.hero_move
	var position: Vector3 = arena.hero.position
	var sample := {"time_s": arena.raw_clock, "attack_age_s": movement.slash_age,
		"aim_xz": [movement.slash_heading.x, movement.slash_heading.z], "position_xz": [position.x, position.z],
		"hits": hits.size(), "knockback_m": []}
	slashes.append(sample)
	for unit in hits:
		knockbacks.append({"target": unit, "start": unit.position, "heading": unit.control_direction,
			"time": arena.raw_clock, "slash": sample})


func capture_due(arena: Node3D) -> void:
	if output.is_empty() or capturing:
		return
	for key in MOMENTS:
		if arena.raw_clock >= MOMENTS[key] and not captures.has(key):
			capturing = true
			await RenderingServer.frame_post_draw
			var center: Vector2 = arena.stage.camera.unproject_position(arena.hero.rig.to_global(Vector3.UP * 0.87))
			var grip: Vector3 = arena.hero.parts.weapon.global_position
			var blade: Vector3 = (arena.hero.weapon_tip() - grip).normalized()
			captures[key] = {"time_s": arena.raw_clock, "center_px": [center.x, center.y],
				"lean_deg": rad_to_deg(arena.hero.rig.rotation.x), "blade_elevation_deg": rad_to_deg(asin(blade.y)),
				"blade_forward_dot": blade.dot(arena.hero.global_basis.z)}
			var image := arena.get_viewport().get_texture().get_image()
			if image.save_png(output.path_join(key + ".png")) != OK:
				arena._fail("Cannot save locomotion capture " + key)
			capturing = false
			return


func summary() -> Dictionary:
	var speeds := {"walk": _average(speed_samples.walk), "run": _average(speed_samples.run),
		"sprint": _average(speed_samples.sprint), "slash": _average(slash_speed_samples)}
	return {"speeds_mps": speeds, "sprint_to_run": speeds.sprint / maxf(0.0001, speeds.run),
		"slash_to_sprint": speeds.slash / maxf(0.0001, speeds.sprint), "jumps": jumps, "slashes": slashes,
		"roll": roll_seen, "end_height_m": last_y, "captures": captures}


func validation_line() -> String:
	var data := summary()
	var speeds: Dictionary = data.speeds_mps
	var ratio: float = data.sprint_to_run
	if not (0.0 < speeds.walk and speeds.walk < speeds.run and speeds.run < speeds.sprint and ratio >= 1.30 and ratio <= 1.40):
		return ""
	if not (jumps.size() == 3 and slashes.size() == 2 and slashes[1].hits >= 1 and roll_seen and is_zero_approx(last_y)):
		return ""
	for jump in jumps:
		if jump.peak_m < 0.85 or jump.peak_m > 1.15 or not jump.has("landing_s") or not is_zero_approx(jump.landing_height_m):
			return ""
	return "VALIDATED foot locomotion: walk %.2f m/s, run %.2f m/s, sprint %.2f m/s (%.2fx); %d landed jumps, apex %.2f m, airtime %.3f s; sprint slash %d hits; Alt roll" % [
		speeds.walk, speeds.run, speeds.sprint, ratio, jumps.size(), jumps[0].peak_m, jumps[0].airtime_s, slashes[1].hits]


func _finish(arena: Node3D) -> void:
	complete = true
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("move_log.json"), FileAccess.WRITE)
		if not file:
			arena._fail("Cannot save locomotion measurements")
			return
		file.store_string(JSON.stringify(summary(), "\t") + "\n")
		file.close()
	if quit_on_completion:
		var line := validation_line()
		if line.is_empty():
			arena._fail("Locomotion replay failed: " + JSON.stringify(summary()))
		else:
			print(line)
			arena.get_tree().quit.call_deferred(0)


static func _average(samples: Array) -> float:
	var total := 0.0
	for value: float in samples:
		total += value
	return total / maxf(1.0, samples.size())
