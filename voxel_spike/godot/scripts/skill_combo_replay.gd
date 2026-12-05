extends "res://scripts/skill_replay.gd"

const COMBO_END := 9.10
const TRANSITIONS := ["q_to_e", "e_to_basic", "t_to_roll"]

var stage_index := 0
var basic_strikes: Array[int] = []
var transitions := {}
var shots := {}
var capturing := false


func input(host: Node3D, at: float) -> void:
	var caster: Skills = host.skills
	var hero: Unit = host.hero
	if hero.strike and hero.action == Unit.Action.ATTACK and stage_index >= 3 and stage_index <= 5:
		basic_strikes.append(hero.combo + 1)
	match stage_index:
		0:
			if at >= 1.0:
				host.queue_action("q")
				host.hud.announce("Q  /  FIRST HIT", host.clock, 0.60)
				stage_index += 1
		1:
			if caster.skill == "q" and caster.can_cancel(host.ACTION_CANCEL_DELAY):
				_cancel(host, "q_to_e", "e", "Q RECOVERY CANCEL  /  E")
				stage_index += 1
		2:
			if caster.skill == "e" and caster.can_cancel(host.ACTION_CANCEL_DELAY):
				_cancel(host, "e_to_basic", "attack", "E RECOVERY CANCEL  /  BASIC COMBO")
				stage_index += 1
		3:
			if hero.action == Unit.Action.ATTACK and hero.combo == 0 and hero.elapsed >= 0.22:
				host.queue_action("attack")
				stage_index += 1
		4:
			if hero.action == Unit.Action.ATTACK and hero.combo == 1 and hero.elapsed >= 0.22:
				host.queue_action("attack")
				stage_index += 1
		5:
			if hero.combo == 2 and hero.attack_has_released():
				host.queue_action("t")
				host.hud.announce("BASIC THIRD HIT  /  T", host.clock, 0.95)
				stage_index += 1
		6:
			if caster.skill == "t" and caster.can_cancel(host.ACTION_CANCEL_DELAY):
				_cancel(host, "t_to_roll", "roll", "T FINAL RECOVERY CANCEL  /  ALT ROLL")
				stage_index += 1
		7:
			if hero.action == Unit.Action.ROLL:
				host.hud.announce("T FINAL RECOVERY CANCEL  /  ALT ROLL", host.clock, 0.85)
				stage_index += 1


func _cancel(host: Node3D, name: String, next_action: String, title: String) -> void:
	transitions[name] = {"cancel_s": host.raw_clock, "final_hit_s": host.skills.final_impact_at, "next": next_action}
	host.queue_action(next_action)
	host.hud.announce(title, host.clock, 0.85)


func capture_due(host: Node3D) -> void:
	if output.is_empty() or capturing:
		return
	for key in TRANSITIONS:
		if not transitions.has(key) or shots.has(key):
			continue
		if host.raw_clock + 0.000001 < float(transitions[key].cancel_s) + 0.05:
			continue
		capturing = true
		await RenderingServer.frame_post_draw
		var hero: Unit = host.hero
		var image := host.get_viewport().get_texture().get_image()
		var filename: String = key + "_cancel_plus_050ms.png"
		if image.save_png(output.path_join(filename)) != OK:
			host._fail("Cannot save transition frame " + filename)
			return
		shots[key] = {"file": filename, "sample_s": host.raw_clock,
			"after_cancel_s": host.raw_clock - float(transitions[key].cancel_s),
			"blend_duration_s": hero.pose_blend_duration, "blend_remaining_s": hero.pose_blend_remaining,
			"action": Unit.Action.keys()[hero.action], "skill": host.skills.skill,
			"camera_distance_m": host.camera_distance, "camera_pitch_deg": host._camera_pitch(),
			"weapon_tip_ground_clearance_m": hero.weapon_tip().y - hero.position.y}
		capturing = false
		return


func finish_if_due(host: Node3D) -> void:
	if complete or host.raw_clock < COMBO_END:
		return
	complete = true
	var caster: Skills = host.skills
	var casts := caster.casts.map(func(cast: Dictionary) -> String: return cast.skill)
	if stage_index != 8 or casts != ["q", "e", "t"] or basic_strikes != [1, 2, 3] or caster.strikes.size() != 12:
		failure = "Cancel combo did not complete: stages=%d, casts=%s, basics=%s, hits=%d" % [
			stage_index, casts, basic_strikes, caster.strikes.size()]
	elif not output.is_empty():
		var expected_actions := {"q_to_e": "SKILL", "e_to_basic": "ATTACK", "t_to_roll": "ROLL"}
		for key in TRANSITIONS:
			var sample: Dictionary = shots.get(key, {})
			if sample.get("action", "") != expected_actions[key] or (key == "q_to_e" and sample.get("skill", "") != "e") \
				or not is_equal_approx(float(sample.get("camera_pitch_deg", 0.0)), Stage.PITCH) \
				or not is_equal_approx(float(sample.get("camera_distance_m", 0.0)), host.CAMERA_DISTANCE) \
				or absf(float(sample.get("after_cancel_s", INF)) - 0.05) > 1.0 / 60.0 + 0.000001 				or float(sample.get("blend_remaining_s", 0.0)) <= 0.0 				or float(sample.get("weapon_tip_ground_clearance_m", -1.0)) < -0.001:
				failure = "Missing or invalid blending frame " + key
				break
	report = {"casts": caster.casts, "strikes": caster.strikes, "basic_strike_order": basic_strikes,
		"cancel_transitions": transitions, "screenshots": shots, "failure": failure}
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("combo_log.json"), FileAccess.WRITE)
		if file == null:
			failure = "Cannot save combo_log.json"
		else:
			file.store_string(JSON.stringify(report, "\t", false) + "\n")


func validation_line() -> String:
	return "VALIDATED recovery combo: Q -> E -> basic 1/2/3 -> T -> roll, 12 skill releases"


func reactions_line() -> String:
	return "VALIDATED transition screenshots: %d at cancel +0.05 s" % shots.size()
