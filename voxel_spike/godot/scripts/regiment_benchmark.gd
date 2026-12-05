extends RefCounted

const Formation = preload("res://scripts/formation.gd")
const Unit = preload("res://scripts/unit.gd")
const Profile = preload("res://scripts/regiment_profile.gd")
const ControlBenchmark = preload("res://scripts/control_benchmark.gd")

const RING_AT := 8.0
const END_AT := 17.90

var host: Node3D
var output := ""
var last_draw := 0
var script_usec := 0
var profile := Profile.new()
var part_samples := {}
var line_requested := false
var line_brace_requested := false
var ring_brace_requested := false
var ring_requested := false
var frame_times := {"line_brace": [], "ring_brace": []}
var script_times := {"line_brace": [], "ring_brace": []}
var raw_hits := {"line_brace": 0, "ring_brace": 0}
var guarded_hits := {"line_brace": 0, "ring_brace": 0}
var finished := false


func prepare(arena: Node3D) -> Error:
	host = arena
	if not output.is_empty():
		var error := DirAccess.make_dir_recursive_absolute(output)
		if error != OK:
			return error
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for phase: String in frame_times:
		var sections := []
		for label in Profile.LABELS:
			sections.append([])
		part_samples[phase] = sections
	# Keep the full gameplay roster active across both sections, even as HP is traded.
	for unit: Unit in host.units:
		unit.regiment_profile = profile
		unit.health = 1000
		unit.max_health = unit.health
		if unit.team < 0:
			unit.ai_ready_at = minf(unit.ai_ready_at, 1.70)
	RenderingServer.frame_post_draw.connect(_after_draw)
	return OK


func input(at: float) -> Vector3:
	# Walk the opening roster into chase range before giving the first order.
	if at < 1.20:
		return Vector3.FORWARD
	if not line_requested:
		line_requested = true
		_order(KEY_F1)
	if not line_brace_requested and at >= 3.16:
		line_brace_requested = true
		host.queue_action("regiment_1")
	if not ring_requested and at >= RING_AT:
		ring_requested = true
		_order(KEY_F3)
	if ring_requested and not ring_brace_requested and at >= 11.16:
		ring_brace_requested = true
		host.queue_action("regiment_1")
	return Vector3.ZERO


func _order(key: Key) -> void:
	var key_event := InputEventKey.new()
	key_event.physical_keycode = key
	key_event.pressed = true
	host.formation.handle_key(key_event, true, host.raw_clock)


func add_script_time(started: int) -> void:
	script_usec += Time.get_ticks_usec() - started


func hit(value: int) -> void:
	var phase := _sample_phase()
	if phase.is_empty():
		return
	if value > 0:
		raw_hits[phase] += 1
	elif value < 0:
		guarded_hits[phase] += 1


func _sample_phase() -> String:
	if host.raw_clock >= 4.0 and host.raw_clock < RING_AT and host.regiment.phase == &"braced":
		return "line_brace"
	if host.raw_clock >= 12.0 and host.raw_clock < END_AT and host.regiment.phase == &"braced":
		return "ring_brace"
	return ""


func _after_draw() -> void:
	if finished:
		return
	var now := Time.get_ticks_usec()
	var phase := _sample_phase()
	if last_draw > 0 and not phase.is_empty():
		frame_times[phase].append(float(now - last_draw) / 1000.0)
		script_times[phase].append(float(script_usec) / 1000.0)
		for i in profile.elapsed.size():
			part_samples[phase][i].append(float(profile.elapsed[i]) / 1000.0)
	last_draw = now
	script_usec = 0
	profile.elapsed.fill(0)
	if host.raw_clock >= END_AT:
		finished = true
		_finish.call_deferred()


func _finish() -> void:
	RenderingServer.frame_post_draw.disconnect(_after_draw)
	var window: Vector2i = host.get_window().size
	var result := {"roster": {"hero": 1, "shield_spear": host.allies.size(), "enemies": host.enemies.size()},
		"window_px": [window.x, window.y], "gpu": RenderingServer.get_video_adapter_name(),
		"script_scope": "Arena process and physics callbacks accumulated between render frames", "modes": {}}
	var all_frames := PackedFloat64Array()
	var all_scripts := PackedFloat64Array()
	var all_parts := []
	for label in Profile.LABELS:
		all_parts.append(PackedFloat64Array())
	for phase: String in frame_times:
		if frame_times[phase].size() < 300 or raw_hits[phase] == 0:
			var sample_count: int = frame_times[phase].size()
			var hit_count: int = raw_hits[phase]
			host._fail("Benchmark insufficient frames or combat in %s: %d frames, %d hits" % [phase, sample_count, hit_count])
			return
		var summary := _stats(frame_times[phase], script_times[phase])
		summary.sections_ms = _part_stats(part_samples[phase])
		for i in all_parts.size():
			var values: PackedFloat64Array = all_parts[i]
			values.append_array(PackedFloat64Array(part_samples[phase][i]))
			all_parts[i] = values
		summary.hits = raw_hits[phase]
		summary.blocks = guarded_hits[phase]
		result.modes[phase] = summary
		all_frames.append_array(PackedFloat64Array(frame_times[phase]))
		all_scripts.append_array(PackedFloat64Array(script_times[phase]))
	result.combined = _stats(all_frames, all_scripts)
	result.combined.sections_ms = _part_stats(all_parts)
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("benchmark_regiment.json"), FileAccess.WRITE)
		if file == null:
			host._fail("Cannot write regiment benchmark JSON")
			return
		file.store_string(JSON.stringify(result, "\t", false) + "\n")
	print("BENCHMARK REGIMENT ", JSON.stringify(result))
	host.get_tree().quit.call_deferred(0)


func _part_stats(parts: Array) -> Dictionary:
	var result := {}
	for i in parts.size():
		result[Profile.LABELS[i]] = ControlBenchmark.summarize(PackedFloat64Array(parts[i]))
	return result


func _stats(frames: Variant, scripts: Variant) -> Dictionary:
	var timing := ControlBenchmark.summarize(PackedFloat64Array(frames))
	return {"sample_frames": frames.size(), "fps_average": 1000.0 / timing.average_ms,
		"frame_p95_ms": timing.p95_ms, "script_ms": ControlBenchmark.summarize(PackedFloat64Array(scripts))}
