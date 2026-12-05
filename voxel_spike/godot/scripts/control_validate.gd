extends RefCounted

const Rules = preload("res://scripts/control.gd")
const Unit = preload("res://scripts/unit.gd")
const Riding = preload("res://scripts/riding.gd")
const Skills = preload("res://scripts/skills.gd")
const S = Rules.State
const DT := 1.0 / 60.0
const ROWS := [
	S.NONE, S.STAGGER, S.GUARD_BREAK, S.STUN, S.KNOCKBACK, S.KNOCKDOWN,
	S.LAUNCH, S.RISE_FROM_KNOCKDOWN, S.RISE_FROM_LAUNCH, S.UNHORSED,
]
const HITS := [S.STAGGER, S.STUN, S.KNOCKBACK, S.KNOCKDOWN, S.LAUNCH]
const EXPECTED := [
	[S.STAGGER, S.STUN, S.KNOCKBACK, S.KNOCKDOWN, S.LAUNCH],
	[S.STAGGER, S.STUN, S.KNOCKBACK, S.KNOCKDOWN, S.LAUNCH],
	[S.NONE, S.STUN, S.KNOCKBACK, S.KNOCKDOWN, S.LAUNCH],
	[S.NONE, S.STUN, S.KNOCKBACK, S.KNOCKDOWN, S.LAUNCH],
	[S.NONE, S.NONE, S.NONE, S.KNOCKDOWN, S.LAUNCH],
	[S.NONE, S.NONE, S.NONE, S.NONE, S.LAUNCH],
	[S.NONE, S.NONE, S.NONE, S.NONE, S.NONE],
	[S.STAGGER, S.STAGGER, S.KNOCKBACK, S.KNOCKDOWN, S.LAUNCH],
	[S.STAGGER, S.STAGGER, S.KNOCKBACK, S.KNOCKDOWN, S.LAUNCH],
	[S.NONE, S.NONE, S.NONE, S.NONE, S.NONE],
]
const MEASUREMENTS := [
	[S.STAGGER_WEAK, 0.67, 0.0], [S.STAGGER, 1.0, 0.8], [S.STAGGER_HEAVY, 1.33, 1.5],
	[S.STUN, 1.5, 0.0], [S.KNOCKBACK, 2.2, 2.0], [S.KNOCKDOWN, 2.1, 0.8],
	[S.RISE_FROM_KNOCKDOWN, 0.85, 0.0], [S.LAUNCH, 1.3, 1.28], [S.RISE_FROM_LAUNCH, 1.65, 0.0],
	[S.GUARD_BREAK, 5.0, 0.0], [S.STAGGER_HEAVY, 1.66, 1.5, true],
]

var checks: Array[Dictionary] = []
var leap_measurements := {}
var fall_measurement := {}
var host: Node3D
var fixture: Node3D


func run(arena: Node3D, output: String) -> String:
	host = arena
	fixture = Node3D.new()
	host.add_child(fixture)
	var previous_active: Array[Unit] = host.active.duplicate()
	host.active.clear()
	var grid := _coverage()
	var timing := _timings()
	_roll_and_skills()
	_guard()
	_mounted()
	timing.append(fall_measurement)
	host.active.assign(previous_active)
	fixture.queue_free()
	var grid_passes := grid.filter(func(row: Dictionary) -> bool: return row.passed).size()
	var timing_passes := timing.filter(func(row: Dictionary) -> bool: return row.get("passed", false)).size()
	var failed := checks.filter(func(row: Dictionary) -> bool: return not row.passed)
	if DirAccess.make_dir_recursive_absolute(output) != OK 		or not _write(output.path_join("coverage.json"), {"passed": grid_passes, "total": grid.size(), "cells": grid}) 		or not _write(output.path_join("control_measurements.json"), {"fps": 60, "states": timing, "checks": checks, "mounted_q": leap_measurements}):
		return "Cannot write control validation evidence"
	if grid_passes != 50 or timing_passes != timing.size() or not failed.is_empty():
		return "Control validation failed: %d/50 coverage, %d/%d measurements, failed checks %s" % [
			grid_passes, timing_passes, timing.size(), JSON.stringify(failed)]
	print("VALIDATED control coverage: %d/50 cells, including both get-up phases" % grid_passes)
	print("VALIDATED control timing and displacement: %d/%d measurements at 60 FPS" % [timing_passes, timing.size()])
	print("VALIDATED mounted Q: released after %.2f s of heavy stagger, steering offset %.2f m, heading error %.2f°, horizontal path %.2f m, peak turn %.2f°/s" % [
		leap_measurements.stagger_input_s, leap_measurements.lateral_offset_m,
		leap_measurements.landing_aim_error_deg, leap_measurements.turned.path_m, leap_measurements.turned.max_turn_deg_s])
	print("VALIDATED control integration: %d/%d checks (roll, armor, guard break and recovery, commander guard, mounted and unhorsed)" % [checks.size(), checks.size()])
	return ""


func _sample(kind: String = "hero") -> Unit:
	var unit := Unit.new()
	unit.setup(kind, 1000, 0.0)
	fixture.add_child(unit)
	unit.position = Vector3(-7.0, 0.0, 9.0)
	return unit


func _seed(unit: Unit, state: Rules.State, distance: float = 2.0) -> void:
	match state:
		S.NONE:
			pass
		S.GUARD_BREAK:
			unit.guard_pressed = true
			unit.guard_value = 10.0
			unit.damage(1, Vector3.FORWARD, S.STAGGER_WEAK)
		S.RISE_FROM_KNOCKDOWN:
			unit.damage(1, Vector3.FORWARD, S.KNOCKDOWN)
			unit.advance(2.1, 0.0)
		S.RISE_FROM_LAUNCH:
			unit.damage(1, Vector3.FORWARD, S.LAUNCH)
			unit.advance(1.3, 0.0)
		S.UNHORSED:
			unit.damage(1, Vector3.FORWARD, S.STAGGER_HEAVY, 0.0, 1.5, true)
		_:
			unit.damage(1, Vector3.FORWARD, state, distance)


func _coverage() -> Array[Dictionary]:
	var grid: Array[Dictionary] = []
	for row in ROWS.size():
		for column in HITS.size():
			var unit := _sample()
			var prior: Rules.State = ROWS[row]
			var hit: Rules.State = HITS[column]
			_seed(unit, prior)
			unit.advance(0.2, 0.0)
			var seeded := unit.control_state == prior
			var hp := unit.health
			unit.damage(1, Vector3.FORWARD, hit, 2.0, 1.7)
			var actual := unit.control_state if unit.control_elapsed == 0.0 and seeded else S.NONE
			var expected: Rules.State = EXPECTED[row][column]
			var sustained := expected != S.NONE or unit.control_state == prior
			var duration_ok := (prior != S.RISE_FROM_KNOCKDOWN and prior != S.RISE_FROM_LAUNCH) 				or hit != S.STUN or is_equal_approx(unit.control_duration, 1.0)
			grid.append({"current": S.keys()[prior], "incoming": S.keys()[hit],
				"expected": "DAMAGE" if expected == S.NONE else S.keys()[expected],
				"actual": "DAMAGE" if actual == S.NONE else S.keys()[actual],
				"passed": seeded and sustained and duration_ok and unit.health == hp - 1 and actual == expected})
			unit.free()
	# Cover weak and heavy while rising independently of the five-category matrix.
	for state in [S.RISE_FROM_KNOCKDOWN, S.RISE_FROM_LAUNCH]:
		for hit in [S.STAGGER_WEAK, S.STAGGER_HEAVY]:
			var unit := _sample()
			_seed(unit, state)
			unit.damage(1, Vector3.FORWARD, hit)
			_check("%s retains %s" % [S.keys()[state], S.keys()[hit]],
				unit.control_state == hit and is_equal_approx(unit.control_duration, Rules.TIMES[hit]))
			unit.free()
	return grid


func _timings() -> Array[Dictionary]:
	var report: Array[Dictionary] = []
	for sample in MEASUREMENTS:
		var unit := _sample()
		var state: Rules.State = sample[0]
		var distance: float = sample[2]
		unit.mounted_control = sample.size() > 3
		_seed(unit, state, distance)
		var start := unit.position
		var frames := 0
		var launch_peak := 0.0
		var pose_peak := 0.0
		while unit.control_state == state and frames < 360:
			host._move_unit(unit, Vector3.ZERO, DT)
			unit.advance(DT, 0.0)
			var height := unit.launch_height()
			if height > 0.0:
				launch_peak = maxf(launch_peak, height)
				pose_peak = maxf(pose_peak, unit.rig.global_position.y - unit.global_position.y)
			frames += 1
		var seconds := float(frames) * DT
		var moved := unit.position.distance_to(start)
		var passed: bool = absf(seconds - float(sample[1])) <= DT + 0.000001 and absf(moved - distance) <= 0.15
		passed = passed and (state != S.LAUNCH or (launch_peak >= 0.8 and pose_peak >= 0.8))
		if not Rules.is_rising(unit.control_state):
			passed = passed and unit.can_act()
		report.append({"state": S.keys()[state], "mounted": unit.mounted_control, "expected_s": sample[1],
			"actual_s": seconds, "frames": frames, "expected_m": distance, "actual_m": moved,
			"launch_peak_m": launch_peak, "airborne_pose_peak_m": pose_peak, "passed": passed})
		unit.free()
	return report


func _roll_and_skills() -> void:
	var unit := _sample()
	for state in [S.STAGGER_WEAK, S.STAGGER, S.STAGGER_HEAVY, S.KNOCKBACK, S.GUARD_BREAK]:
		_seed(unit, state)
		unit.begin_roll(Vector3.FORWARD)
		_check("Roll clears " + S.keys()[state], unit.control_state == S.NONE and unit.action == Unit.Action.ROLL)
		unit.advance(Unit.ROLL_DURATION, 0.0)
	for state in [S.STUN, S.KNOCKDOWN, S.LAUNCH, S.RISE_FROM_KNOCKDOWN, S.RISE_FROM_LAUNCH]:
		_seed(unit, state)
		unit.begin_roll(Vector3.FORWARD)
		_check("Roll refused in " + S.keys()[state], unit.control_state == state and unit.action != Unit.Action.ROLL)
		if Rules.is_rising(state):
			unit.damage(1, Vector3.FORWARD, S.NONE)
			_check("Control-free damage ends " + S.keys()[state], unit.control_state == S.NONE and unit.can_act())
		unit.clear_control()
	_seed(unit, S.KNOCKBACK)
	unit.advance(0.999, 0.0)
	unit.request_attack()
	_check("Initial knockback locks attacks and movement", unit.action != Unit.Action.ATTACK and not unit.can_move())
	unit.guard_pressed = true
	unit.advance(0.001, 0.0)
	_check("Late knockback allows guard while locked in place",
		unit.action == Unit.Action.GUARD and unit.can_act() and not unit.can_move())
	unit.begin_roll(Vector3.FORWARD)
	_check("Roll clears late knockback", unit.action == Unit.Action.ROLL and unit.control_state == S.NONE)
	var hp := unit.health
	for hit in [S.STAGGER_WEAK, S.STAGGER, S.STAGGER_HEAVY]:
		unit.damage(2, Vector3.FORWARD, hit)
	_check("Roll takes damage and resists all staggers", unit.action == Unit.Action.ROLL
		and unit.control_state == S.NONE and unit.health == hp - 6 and unit.armor_level == Rules.Armor.STAGGER
		and unit.last_armor_resisted_at == unit.clock)
	unit.damage(2, Vector3.FORWARD, S.KNOCKDOWN)
	_check("Knockdown interrupts roll", unit.control_state == S.KNOCKDOWN and unit.action != Unit.Action.ROLL)
	unit.clear_control()
	unit.begin_roll(Vector3.FORWARD)
	unit.advance(Unit.ROLL_DURATION, 0.0)
	hp = unit.health
	unit.damage(2, Vector3.FORWARD, S.STAGGER)
	_check("Roll recovery has no damage immunity", unit.health == hp - 2 and unit.control_state == S.STAGGER)
	unit.clear_control()

	var skills := Skills.new(host, unit)
	_seed(unit, S.KNOCKBACK)
	unit.advance(1.0, 0.0)
	unit.request_attack()
	_check("Basic attack exits late knockback immediately", unit.control_state == S.NONE and unit.action == Unit.Action.ATTACK)
	unit.action = Unit.Action.IDLE
	_seed(unit, S.KNOCKBACK)
	unit.advance(1.0, 0.0)
	skills.request("q")
	_check("Skill exits late knockback immediately", unit.control_state == S.NONE and skills.locked())
	hp = unit.health
	unit.damage(2, Vector3.FORWARD, S.STAGGER_HEAVY)
	_check("Skill armor absorbs stagger", skills.locked() and unit.control_state == S.NONE and unit.health == hp - 2)
	unit.damage(2, Vector3.FORWARD, S.KNOCKBACK)
	_check("Knockback interrupts skill", not skills.locked() and unit.control_state == S.KNOCKBACK)
	skills.advance(DT, Vector3.BACK)
	unit.clear_control()
	skills.request("t")
	hp = unit.health
	unit.damage(2, Vector3.FORWARD, S.KNOCKDOWN)
	_check("T takes knockdown damage without control", skills.locked() and unit.armor_level == Rules.Armor.ALL
		and unit.control_state == S.NONE and unit.health == hp - 2 and unit.last_armor_resisted_at == unit.clock)
	skills.advance(Skills.CAST_LENGTH.t, Vector3.BACK)
	_check("T armor expires with cast", unit.armor_level == Rules.Armor.NONE)
	skills.fx.queue_free()


func _guard() -> void:
	var unit := _sample()
	unit.rotation.y = 0.0
	var hp := unit.health
	for i in 5:
		unit.guard_pressed = true
		unit.damage(4, Vector3.FORWARD, S.STAGGER)
		_check("Guard pool after ordinary hit %d" % (i + 1), unit.guard_value == 80.0 - 20.0 * i and unit.health == hp)
	_check("Depleted guard breaks with timestamp", unit.control_state == S.GUARD_BREAK and unit.last_guard_break_at == unit.clock)
	unit.advance(4.99, 0.0)
	_check("Guard stays at zero during break", unit.guard_value == 0.0 and not unit.can_act())
	unit.advance(0.01, 0.0)
	_check("Guard break expires at half with immediate control", unit.guard_value == 50.0 and unit.can_act())
	unit.guard_pressed = true
	unit.damage(4, Vector3.FORWARD, S.STAGGER)
	unit.advance(1.49, 0.0)
	_check("Guard waits 1.5 s after last block", unit.guard_value == 30.0)
	unit.advance(0.51, 0.0)
	_check("Guard regenerates 25 points/s", is_equal_approx(unit.guard_value, 42.5))
	unit.guard_value = 10.0
	unit.guard_pressed = true
	unit.damage(4, Vector3.FORWARD, S.KNOCKBACK, 2.0)
	var push := Vector3.ZERO
	for i in 25:
		push += unit.take_control_step(DT)
	_check("Guard-breaking knockback overrides break with block push and no HP damage",
		unit.control_state == S.KNOCKBACK and unit.health == hp and unit.guard_value == 0.0 and is_equal_approx(push.length(), 1.5))
	var commander := _sample("commander")
	for i in 120:
		commander.clock = i * DT
		commander.try_commander_guard(commander.position - Vector3.BACK * 2.0)
		if i == 0:
			_check("Commander ignores rear attack", not commander.guard_pressed)
		commander.try_commander_guard(commander.position + Vector3.BACK * 2.0)
		if commander.guard_pressed:
			break
	var duration := commander.guard_ai_until - commander.clock
	_check("Commander AI raises guard for 1.2–2.0 s",
		commander.guard_max == 120.0 and commander.action == Unit.Action.GUARD and duration >= 1.2 and duration <= 2.0)
	var adversaries: Array[Unit] = []
	host._ai_step(commander, adversaries, DT)
	_check("Commander does not attack while guarding", commander.action == Unit.Action.GUARD)


func _mounted() -> void:
	var unit := _sample()
	var riding := Riding.new()
	fixture.add_child(riding)
	if not riding.build(host, unit):
		_check("Build mounted control fixture", false)
		return
	_remount(riding)
	_check("Mounted fixture reaches riding state", riding.state == Riding.State.RIDING)
	unit.damage(1, Vector3.FORWARD, S.KNOCKBACK, 2.0)
	_check("Mounted knockback reduces to 0.67 s stagger",
		unit.control_state == S.STAGGER_WEAK and is_equal_approx(unit.control_duration, 0.67))
	_ride_input(riding, true)
	_check("Stagger allows B dismount", riding.state == Riding.State.DISMOUNT)

	_remount(riding)
	unit.damage(1, Vector3.FORWARD, S.STAGGER_HEAVY)
	for i in 12:
		_ride_input(riding)
	var stagger_input := unit.control_elapsed
	riding.q_cooldown = 1.0
	_ride_input(riding, false, true, true)
	_check("Q cooldown prevents stagger cleanse and LMB remains blocked", riding.state == Riding.State.RIDING
		and unit.control_state == S.STAGGER_HEAVY and riding.slash_index == -1)
	_remount(riding)
	unit.damage(1, Vector3.FORWARD, S.STAGGER_HEAVY)
	for i in 12:
		_ride_input(riding)
	_ride_input(riding, false, false, true)
	_check("LMB refused at 0.20 s of mounted heavy stagger", riding.state == Riding.State.RIDING
		and riding.slash_index == -1 and unit.control_state == S.STAGGER_HEAVY)
	_remount(riding)
	unit.damage(1, Vector3.FORWARD, S.STAGGER_HEAVY)
	for i in 12:
		_ride_input(riding)
	_ride_input(riding, false, true)
	_check("Q clears mounted heavy stagger at 0.20 s", riding.state == Riding.State.WINDUP
		and unit.control_state == S.NONE and is_equal_approx(stagger_input, 0.2))
	var straight := _flight(riding, Vector3.BACK, true)
	_remount(riding)
	riding.sprinting = true
	riding.speed = Riding.SPRINT_SPEED
	_ride_input(riding, false, true)
	_check("Q cancels mounted sprint", riding.state == Riding.State.WINDUP and not riding.sprinting)
	_remount(riding)
	_ride_input(riding, false, false, true)
	_check("Mounted LMB fixture starts slash", riding.slash_index >= 0)
	_ride_input(riding, false, true)
	_check("Q cancels mounted LMB", riding.state == Riding.State.WINDUP and riding.slash_index == -1)
	var turned := _flight(riding, Vector3.RIGHT)
	var side_offset := absf((turned.offset - straight.offset).dot(Vector3.RIGHT))
	var error := rad_to_deg(Vector3.RIGHT.angle_to(turned.forward))
	_check("Mounted Q steers at up to 540 degrees/s", turned.max_turn_deg_s <= 540.01 and turned.max_turn_deg_s >= 539.0)
	_check("Mounted Q turns 90 degrees and lands at least 1.8 m off the straight route",
		side_offset >= 1.8 and error <= 5.0)
	_check("Mounted Q path remains 2.80 m with or without steering",
		absf(turned.path_m - Riding.Q_DISTANCE) <= 0.15 and absf(straight.path_m - Riding.Q_DISTANCE) <= 0.15)
	leap_measurements = {"straight": _flight_report(straight), "turned": _flight_report(turned),
		"lateral_offset_m": side_offset, "landing_aim_error_deg": error, "stagger_input_s": stagger_input}

	_remount(riding)
	riding.sprinting = true
	riding.speed = Riding.SPRINT_SPEED
	unit.damage(1, Vector3.FORWARD, S.STUN, 0.0, 1.72)
	var stunned := unit.control_state == S.STUN and unit.control_duration == 1.72
	stunned = stunned and not riding.sprinting and is_equal_approx(riding.speed, Riding.SPRINT_SPEED)
	_ride_input(riding, false, true)
	_check("Mounted Q is refused during stun", riding.state == Riding.State.RIDING and unit.control_state == S.STUN)
	stunned = stunned and riding.speed > 0.0 and riding.speed < Riding.SPRINT_SPEED
	for i in 14:
		_ride_input(riding)
	_check("Mounted stun keeps cast duration, cancels sprint and brakes by 0.25 s", stunned
		and unit.control_state == S.STUN and riding.speed <= 0.05)
	unit.damage(1, Vector3.FORWARD, S.STAGGER_HEAVY, 0.0, 1.5, true)
	var start := unit.position
	var hp := unit.health
	var frames := 0
	for i in 60:
		if i % 10 == 0:
			unit.damage(1, Vector3.FORWARD, HITS[int(i / 10.0) % HITS.size()])
		_ride_input(riding, false, true)
		frames += 1
		if i < 59 and (unit.control_state != S.UNHORSED or riding.state != Riding.State.FALL):
			_check("Unhorsed and Q lock persist until frame 60", false)
			break
	var ended := frames == 60 and riding.state == Riding.State.FOOT and unit.control_state == S.NONE and unit.can_act()
	var movement := unit.position - start
	var reversed := movement.dot(Vector3.FORWARD) < 0.0
	_check("Unmount animation, Q lock and all control immunity last 60 frames", ended and unit.health == hp - 6)
	_check("Unmount displacement reverses hit direction", reversed)
	fall_measurement = {"state": S.keys()[S.UNHORSED], "mounted": true, "expected_s": 1.0, "actual_s": frames * DT,
		"frames": frames, "expected_m": null, "actual_m": movement.length(),
		"along_hit_heading_m": movement.dot(Vector3.FORWARD), "passed": ended and reversed}


func _remount(riding: Riding) -> void:
	riding._return_to_foot()
	riding.b_cooldown = 0.0
	riding.q_cooldown = 0.0
	riding.hero.clear_control()
	riding.hero.control_push = Vector3.ZERO
	riding.hero.position = Vector3(-7, 0, 9)
	riding.hero.rotation.y = 0.0
	_ride_input(riding, true)
	for i in 23:
		_ride_input(riding)


func _flight(riding: Riding, aim: Vector3, probe_stagger: bool = false) -> Dictionary:
	for i in 12:
		if riding.state == Riding.State.AIR:
			break
		_ride_input(riding)
	_check("Mounted Q successfully takes off", riding.state == Riding.State.AIR)
	var start := riding.hero.position
	if probe_stagger:
		var hp := riding.hero.health
		riding.hero.damage(2, Vector3.FORWARD, S.STAGGER_HEAVY)
		_check("During flight mounted Q resists stagger and takes damage", riding.state == Riding.State.AIR
			and riding.hero.health == hp - 2 and riding.hero.armor_level == Rules.Armor.STAGGER
			and riding.hero.control_state == S.NONE)
	var max_turn := 0.0
	for i in 36:
		if riding.state != Riding.State.AIR:
			break
		var previous := riding.leap_direction
		_ride_input(riding, false, false, false, aim)
		max_turn = maxf(max_turn, rad_to_deg(absf(previous.signed_angle_to(riding.leap_direction, Vector3.UP))) / DT)
	_check("Mounted Q lands facing the integrated heading", riding.state == Riding.State.RECOVERY
		and riding.hero.basis.z.is_equal_approx(riding.last_q_forward))
	return {"offset": riding.last_q_landing - start, "forward": riding.last_q_forward,
		"path_m": riding.last_q_travel, "max_turn_deg_s": max_turn}


func _flight_report(flight: Dictionary) -> Dictionary:
	var offset: Vector3 = flight.offset
	var heading: Vector3 = flight.forward
	return {"landing_offset_xz_m": [offset.x, offset.z], "landing_direction_xz": [heading.x, heading.z],
		"path_m": flight.path_m, "max_turn_deg_s": flight.max_turn_deg_s}


func _ride_input(riding: Riding, b: bool = false, q: bool = false, attack: bool = false, aim: Vector3 = Vector3.BACK) -> void:
	var velocity := riding.advance(DT, Vector3.ZERO, Vector3.ZERO, aim, false, b, q, attack)
	riding.hero.position += velocity * DT + riding.hero.take_control_step(DT)
	riding.hero.advance(DT, 0.0)
	riding.finish_step(DT)

func _check(name: String, passed: bool) -> void:
	checks.append({"check": name, "passed": passed})


func _write(path: String, data: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data, "\t", false) + "\n")
	return true
