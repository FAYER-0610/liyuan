extends RefCounted

const Rules = preload("res://scripts/control.gd")
const Unit = preload("res://scripts/unit.gd")
const S = Rules.State
const DT := 1.0 / 60.0
const FRAMES := 3600
const WARMUP := 600
const UNITS := 36
const MIX := [
	S.STAGGER_WEAK, S.STAGGER, S.STAGGER_HEAVY, S.STUN, S.KNOCKBACK,
	S.KNOCKDOWN, S.LAUNCH, S.RISE_FROM_KNOCKDOWN, S.RISE_FROM_LAUNCH,
	S.GUARD_BREAK, S.UNHORSED, S.NONE,
]

var units: Array[Unit] = []
var states: Array[Rules.State] = []
var hit_results := 0
var settled_push := Vector3.ZERO


func run(host: Node3D, output: String) -> String:
	var fixture := Node3D.new()
	host.add_child(fixture)
	for index in UNITS:
		var state: Rules.State = MIX[index % MIX.size()]
		var kind := "commander" if state == S.GUARD_BREAK else ("hero" if state == S.NONE else "wall_guard")
		var unit := Unit.new()
		unit.setup(kind, 2000, 0.0)
		fixture.add_child(unit)
		units.append(unit)
		states.append(state)
		_reset_state(unit, state)
		var phase := float(index / 12.0) / 3.0
		unit.control_elapsed = unit.control_duration * phase
		unit.pose_blend_remaining = 0.0
		if state != S.NONE:
			unit.pose_control(0.0)
	var times := PackedFloat64Array()
	times.resize(FRAMES)
	for frame in WARMUP + FRAMES:
		var start := Time.get_ticks_usec()
		_step(frame)
		var elapsed := (Time.get_ticks_usec() - start) * 0.001
		if frame >= WARMUP:
			times[frame - WARMUP] = elapsed
	fixture.queue_free()
	var statistics := summarize(times)
	var workloads := {}
	for state in MIX:
		workloads[S.keys()[state] if state != S.NONE else "GUARD_REGEN"] = 3
	var result := {
		"average_ms": statistics.average_ms, "p95_ms": statistics.p95_ms,
		"frames": FRAMES, "warmup_frames": WARMUP, "units": UNITS,
		"simulation_hz": 60.0, "unit_mix": workloads, "godot": Engine.get_version_info().string,
		"os": OS.get_name(), "workload": "One coverage decision per frame, active control timers, push, guard recovery, control pose and joint transforms. State renewals and transitions are timed. No scene rendering, AI or locomotion.",
		"coverage_checksum": hit_results, "push_checksum_m": settled_push.z,
		"average_limit_ms": 0.10, "passed": statistics.average_ms <= 0.10,
	}
	var file := FileAccess.open(output.path_join("control_microbenchmark.json"), FileAccess.WRITE)
	if file == null:
		return "Cannot save control microbenchmark JSON"
	file.store_string(JSON.stringify(result, "\t", false) + "\n")
	print("CONTROL MICROBENCHMARK ", JSON.stringify(result))
	return "" if result.passed else "Control microbenchmark average %.4f ms exceeds 0.10 ms" % statistics.average_ms


func _step(frame: int) -> void:
	hit_results += int(Rules.incoming(units[frame % UNITS].control_state, S.STUN))
	var pushed := Vector3.ZERO
	for index in UNITS:
		var unit := units[index]
		var state := states[index]
		if state == S.NONE:
			if unit.guard_value >= unit.guard_max:
				_reset_state(unit, state)
			unit.advance_control(DT)
			continue
		if unit.control_state != state:
			_reset_state(unit, state)
		pushed += unit.take_control_step(DT)
		unit.advance_control(DT)
		if unit.control_state == S.NONE:
			unit.pose(0.0, DT)
		else:
			unit.pose_control(DT)
	settled_push += pushed


func _reset_state(unit: Unit, state: Rules.State) -> void:
	if state == S.NONE:
		unit.guard_pressed = true
		unit.damage(1, Vector3.FORWARD, S.STAGGER)
		unit.guard_pressed = false
		return
	if state == S.GUARD_BREAK:
		unit.guard_value = 0.0
		unit._equip_commander_shield()
	unit._begin_control(state, Vector3.FORWARD, 2.0, Rules.STUN_DEFAULT)


static func summarize(samples: PackedFloat64Array) -> Dictionary:
	var total := 0.0
	for value in samples:
		total += value
	var sorted := samples.duplicate()
	sorted.sort()
	return {"average_ms": total / samples.size(), "p95_ms": sorted[ceili(samples.size() * 0.95) - 1]}
