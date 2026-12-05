extends RefCounted

const CombatControl = preload("res://scripts/control.gd")
const HeroMove = preload("res://scripts/hero_move.gd")
const Riding = preload("res://scripts/riding.gd")
const SkillReplay = preload("res://scripts/skill_replay.gd")
const Skills = preload("res://scripts/skills.gd")
const Unit = preload("res://scripts/unit.gd")
const DT := 1.0 / 60.0
const EXPECTED := {"q": [0.22, 0.42], "e": [0.36, 0.54], "t": [0.28, 0.30]}

class Fixture extends SkillReplay:
	func prepare(_arena: Node3D) -> Error:
		return OK

	func input(_arena: Node3D, _at: float) -> void:
		pass

	func finish_if_due(_arena: Node3D) -> void:
		pass

var arena: Node3D
var fixture: Fixture
var hero: Unit
var target: Unit
var skills: Skills
var riding: Riding
var locomotion: HeroMove
var checks: Array[Dictionary] = []


func run(host: Node3D, output: String) -> String:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(1280, 800)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	host.add_child(viewport)
	var scene := load("res://arena.tscn") as PackedScene
	arena = scene.instantiate()
	fixture = Fixture.new()
	arena.set("skill_replay", fixture)
	viewport.add_child(arena)
	arena.set_process(false)
	arena.set_physics_process(false)
	hero = arena.hero
	target = arena.enemies[0]
	skills = arena.skills
	riding = arena.riding
	locomotion = arena.hero_move
	for unit: Unit in arena.units:
		unit.ai_ready_at = INF
		if unit != hero and unit != target:
			unit.health = 0
	var rows: Array[Dictionary] = []
	for key: String in EXPECTED:
		var natural := _measure(key, false)
		var canceled := _measure(key, true)
		var expected: Array = EXPECTED[key]
		_check(key + " damage and natural recovery", _near(natural.get("startup_s", -1.0), expected[0])
			and _near(natural.get("recovery_s", -1.0), expected[1]) and natural.get("hit_frames", 0) == Skills.TIMELINES[key].size())
		_check(key + " rolls at 0.12 s after its final hit", _near(canceled.get("recovery_s", -1.0), 0.12)
			and canceled.get("hit_frames", 0) == Skills.TIMELINES[key].size() and hero.cast_armor == CombatControl.Armor.NONE)
		_check(key + " saber tip stays above the ground during the accelerated cast",
			_blade_above_ground(natural) and _blade_above_ground(canceled))
		rows.append({"action": key, "natural": natural, "roll_cancel": canceled})
	for key in ["sprint_slash", "mounted_q"]:
		var natural := _measure(key, false)
		var canceled := _measure(key, true)
		var expected_recovery := 0.525 if key == "sprint_slash" else 0.35
		if key == "mounted_q":
			_check("Mounted Q takes off within 0.10 s, flies for 0.45 s, and deals damage on landing",
				_valid_mounted_leap(natural) and _valid_mounted_leap(canceled))
		else:
			_check(key + " actually hits within 0.25 s", float(natural.get("startup_s", INF)) <= 0.25 + 0.000001
				and natural.get("hit_frames", 0) == 1 and canceled.get("hit_frames", 0) == 1)
		_check(key + " natural recovery and roll cancel", _near(natural.get("recovery_s", -1.0), expected_recovery)
			and _near(canceled.get("recovery_s", -1.0), 0.12))
		_check(key + " roll cancel clears attack armor", hero.armor_level == CombatControl.Armor.STAGGER
			and hero.cast_armor == CombatControl.Armor.NONE and hero.mounted_skill_armor == CombatControl.Armor.NONE
			and hero.foot_slash_age < 0.0)
		rows.append({"action": key, "natural": natural, "roll_cancel": canceled})
	var basic := _basic_to_skill()
	var buffering := _buffer_checks()
	_cancel_checks()
	viewport.queue_free()
	var failed := checks.filter(func(row: Dictionary) -> bool: return not row.passed)
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		return "Cannot create skill timing evidence directory"
	var file := FileAccess.open(output.path_join("skill_timings.json"), FileAccess.WRITE)
	if file == null:
		return "Cannot save skill timing validation"
	file.store_string(JSON.stringify({"fps": 60, "timings": rows, "basic_to_skill": basic, "buffering": buffering, "checks": checks}, "\t", false) + "\n")
	if not failed.is_empty():
		return "Skill timing validation failed: " + JSON.stringify(failed)
	for row in rows:
		if row.action == "mounted_q":
			print("VALIDATED timing mounted_q: input to takeoff %.3f s (%d frames), takeoff to landing %.3f s (%d frames), damage on landing, natural recovery %.3f s, roll cancel %.3f s" %
				[row.natural.startup_s, row.natural.startup_frames, row.natural.airtime_s, row.natural.airtime_frames,
					row.natural.recovery_s, row.roll_cancel.recovery_s])
		else:
			print("VALIDATED timing %s: first damage %.3f s, natural recovery %.3f s, roll cancel %.3f s" %
				[row.action, row.natural.startup_s, row.natural.recovery_s, row.roll_cancel.recovery_s])
	print("VALIDATED action buffering: Q after strike %d frames, Q before strike buffered %d frames, %d/%d checks" %
		[basic.after_strike_frames, basic.before_strike_frames, checks.size(), checks.size()])
	return ""


func _reset() -> void:
	arena.hitstop = 0.0
	arena.requests.clear()
	arena.buffered_action = ""
	fixture.move = Vector3.ZERO
	fixture.sprint = false
	fixture.guard = false
	skills._end_cast()
	skills.fissure.clear()
	skills.aura = 0.0
	skills.recording = true
	skills.casts.clear()
	skills.strikes.clear()
	skills.burns.clear()
	skills.reaction_samples.clear()
	for key in skills.cooldowns:
		skills.cooldowns[key] = 0.0
	locomotion._end_slash()
	locomotion.slash_cooldown = 0.0
	locomotion.slash_impact_at = INF
	locomotion.jump = HeroMove.Jump.GROUND
	riding._return_to_foot()
	riding.q_takeoff_at = INF
	riding.q_landed_at = INF
	riding.b_cooldown = 0.0
	riding.q_cooldown = 0.0
	riding.horse.hide()
	hero.action = Unit.Action.IDLE
	hero.guard_pressed = false
	hero.clear_control(false)
	hero.control_push = Vector3.ZERO
	hero.position = Vector3(0, 0, 7)
	hero.rotation.y = PI
	hero.health = 2000
	arena.prior_position = hero.position
	arena.ground_velocity = Vector3.ZERO
	target.health = 2000
	target.clear_control(false)
	target.control_push = Vector3.ZERO


func _step(track_target: bool = false) -> void:
	if track_target:
		target.position = hero.position + Vector3.FORWARD * 1.14
		target.control_push = Vector3.ZERO
	arena._physics_process(DT)


func _measure(key: String, cancel: bool) -> Dictionary:
	_reset()
	if key == "mounted_q":
		arena.queue_action("b")
		for i in 26:
			_step()
		_check("Ride reaches saddle for timing fixture", riding.state == Riding.State.RIDING)
	if key == "sprint_slash":
		fixture.sprint = true
		fixture.move = Vector3.FORWARD
	var hp := target.health
	var input_s: float = arena.raw_clock
	arena.queue_action("q" if key == "mounted_q" else ("attack" if key == "sprint_slash" else key))
	var first := INF
	var last := INF
	var hits := 0
	var sent := false
	var minimum_tip := INF
	for frame in 250:
		_step(true)
		if skills.locked():
			minimum_tip = minf(minimum_tip, hero.weapon_tip().y - hero.position.y)
		fixture.sprint = false
		fixture.move = Vector3.ZERO
		if hp != target.health:
			var impact_s: float = arena.raw_clock
			var committed := false
			if key == "sprint_slash":
				committed = locomotion.slash_impact_at == impact_s
			elif key == "mounted_q":
				committed = riding.q_landed_at == impact_s
				if not committed:
					return {"hit_frames": hits, "damage_outside_landing": true}
			elif not skills.strikes.is_empty():
				committed = skills.strikes.back().time_s == impact_s
			if committed:
				first = minf(first, impact_s)
				last = impact_s
				hits += 1
		hp = target.health
		var final_released: bool = hits == 1 if key in ["sprint_slash", "mounted_q"] else hits == Skills.TIMELINES[key].size()
		if final_released:
			if cancel and not sent and arena.raw_clock + 0.000001 >= last + 0.05:
				arena.queue_action("roll")
				sent = true
			var ended := hero.action == Unit.Action.ROLL if cancel else (
				hero.can_act() and not skills.locked() and riding.state == Riding.State.FOOT and locomotion.slash_age < 0.0)
			if ended:
				var recovery: float = arena.raw_clock - last
				var startup := (riding.q_takeoff_at if key == "mounted_q" else first) - input_s
				var result := {"startup_s": startup, "startup_frames": roundi(startup / DT),
					"recovery_s": recovery, "recovery_frames": roundi(recovery / DT), "hit_frames": hits,
					"minimum_cast_blade_tip_m": minimum_tip if minimum_tip != INF else null}
				if key == "mounted_q":
					var airtime := riding.q_landed_at - riding.q_takeoff_at
					result.merge({"airtime_s": airtime, "airtime_frames": roundi(airtime / DT),
						"input_to_damage_s": first - input_s, "damage_on_landing_frame": first == riding.q_landed_at,
						"peak_height_m": riding.last_q_peak, "horizontal_path_m": riding.last_q_travel})
				return result
	return {"hit_frames": hits}


func _valid_mounted_leap(row: Dictionary) -> bool:
	return row.get("startup_frames", 7) <= 6 and _near(row.get("airtime_s", -1.0), 0.45) \
		and row.get("hit_frames", 0) == 1 and row.get("damage_on_landing_frame", false) \
		and is_equal_approx(float(row.get("peak_height_m", 0.0)), 1.8) \
		and absf(float(row.get("horizontal_path_m", 0.0)) - 2.8) <= 0.15


func _basic_to_skill() -> Dictionary:
	_reset()
	arena.queue_action("attack")
	for i in 45:
		_step(true)
		if hero.strike:
			break
	var strike_time: float = arena.raw_clock
	arena.queue_action("q")
	var after_input: float = arena.raw_clock + DT
	_step(true)
	var after_frames := roundi((float(skills.casts.back().input_s) - after_input) / DT) if not skills.casts.is_empty() else -1
	_check("Post-release Q starts on its input frame", after_frames == 0 and skills.skill == "q")
	_reset()
	arena.queue_action("attack")
	for i in 8:
		_step(true)
	var hp := target.health
	var before_input: float = arena.raw_clock + DT
	arena.queue_action("q")
	_step(true)
	var remained_basic: bool = hero.action == Unit.Action.ATTACK and arena.buffered_action == "q"
	for i in 12:
		if skills.locked():
			break
		_step(true)
	var before_frames := roundi((float(skills.casts.back().input_s) - before_input) / DT) if not skills.casts.is_empty() else -1
	_check("Pre-release Q stays buffered until basic damage and starts on that strike frame",
		remained_basic and hero.strike and skills.locked() and before_frames > 0 and hp - target.health == 18
		and is_equal_approx(float(skills.casts.back().input_s), arena.raw_clock))
	return {"after_strike_frames": after_frames, "before_strike_frames": before_frames,
		"tested_basic_strike_s": strike_time}


func _buffer_checks() -> Dictionary:
	_reset()
	hero.damage(1, Vector3.BACK, CombatControl.State.STUN, 0.0, 0.20)
	arena.queue_action("attack")
	var at: float = arena.raw_clock
	for i in 12:
		_step()
	var within: float = arena.raw_clock - at
	_check("Buffered basic attack starts on stun exit within 0.20 s", hero.action == Unit.Action.ATTACK and _near(within, 0.20))
	_reset()
	hero.damage(1, Vector3.BACK, CombatControl.State.STUN, 0.0, 0.25)
	arena.queue_action("attack")
	for i in 16:
		_step()
	_check("Input expired by the time 0.25 s stun ends", arena.buffered_action.is_empty() and hero.action == Unit.Action.IDLE)
	_reset()
	hero.damage(1, Vector3.BACK, CombatControl.State.STUN, 0.0, 0.15)
	arena.queue_action("q")
	arena.queue_action("e")
	arena.queue_action("q")
	for i in 9:
		_step()
	var latest := skills.skill
	_check("The last of simultaneous buffered presses wins", latest == "q" and skills.cast_id > 0)
	_reset()
	arena.queue_action("b")
	for i in 26:
		_step()
	hero.damage(1, Vector3.BACK, CombatControl.State.STUN, 0.0, 0.20)
	arena.queue_action("q")
	for i in 12:
		_step()
	_check("Buffered mounted Q starts on the same frame as stun exit", riding.state == Riding.State.WINDUP
		and riding.age == 0.0 and arena.buffered_action.is_empty())
	return {"executed_after_s": within, "expired_after_s": 0.25, "latest_simultaneous_action": latest,
		"mounted_q_started_on_stun_exit": riding.state == Riding.State.WINDUP and riding.age == 0.0}


func _cancel_checks() -> void:
	for key: String in EXPECTED:
		_reset()
		arena.queue_action(key)
		var probed := 0
		var holds := true
		for i in 210:
			_step(true)
			if skills.strikes.size() == Skills.TIMELINES[key].size():
				break
			if skills.strikes.size() > probed:
				arena.queue_action("roll")
				_step(true)
				probed += 1
				holds = holds and skills.skill == key and hero.action == Unit.Action.SKILL
		_check(key + " cannot cancel between hits", probed == Skills.TIMELINES[key].size() - 1 and holds)
	_reset()
	arena.queue_action("t")
	for i in 195:
		_step(true)
		if skills.final_impact_at != INF:
			break
	var last_impact := skills.final_impact_at
	arena.queue_action("attack")
	for i in 12:
		_step()
		if hero.action == Unit.Action.ATTACK:
			break
	var removed := hero.armor_level == CombatControl.Armor.NONE and hero.cast_armor == CombatControl.Armor.NONE
	var cancel_delay: float = arena.raw_clock - last_impact
	hero.damage(1, Vector3.BACK, CombatControl.State.STAGGER)
	_check("Canceling T into LMB removes all armor before the new attack commits",
		removed and _near(cancel_delay, 0.12) and hero.control_state == CombatControl.State.STAGGER)

	for button in ["guard", "jump", "move", "skill"]:
		_reset()
		arena.queue_action("q")
		for i in 40:
			_step(true)
			if skills.final_impact_at != INF:
				break
		var opening: float = 0.22 if button == "move" else 0.12
		var final := skills.final_impact_at
		for i in 15:
			if arena.raw_clock + DT >= final + opening - 0.000001:
				break
			_step()
		var stayed := skills.locked()
		match button:
			"guard": fixture.guard = true
			"jump": arena.queue_action("jump")
			"move": fixture.move = Vector3.FORWARD
			"skill": arena.queue_action("e")
		_step()
		var executed := false
		match button:
			"guard": executed = hero.action == Unit.Action.GUARD
			"jump": executed = locomotion.jump != HeroMove.Jump.GROUND
			"move": executed = arena.ground_velocity.length() > 0.1
			"skill": executed = skills.skill == "e"
		_check("Q recovery accepts " + button + " at the opening frame", stayed and executed and _near(arena.raw_clock - final, opening))


func _blade_above_ground(row: Dictionary) -> bool:
	var clearance: Variant = row.get("minimum_cast_blade_tip_m")
	return clearance != null and float(clearance) >= -0.001


func _check(name: String, passed: bool) -> void:
	checks.append({"check": name, "passed": passed})


func _near(actual: float, expected: float) -> bool:
	return absf(actual - expected) <= DT + 0.000001
