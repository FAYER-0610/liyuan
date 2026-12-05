extends Node

const ControlBenchmark = preload("res://scripts/control_benchmark.gd")
const CombatControl = preload("res://scripts/control.gd")
const Unit = preload("res://scripts/unit.gd")
const Stage = preload("res://scripts/stage.gd")
const MountMeasure = preload("res://scripts/mount_measure.gd")
const Riding = preload("res://scripts/riding.gd")
const Burst = preload("res://scripts/voxel_burst.gd")
const LEGACY_PITCH := 46.0
const MOUNT_BASELINE_FPS := 473.516719705428
const LEGACY_BENCH_FOV := 46.0
const WARMUP_FRAMES := 120
const WARMUP_SECONDS := 3.0
const SAMPLE_FRAMES := 360
const SAMPLE_SECONDS := 6.0
const CROWD_SPACING := 1.23
const POSES := [
	["idle", Unit.Action.IDLE, 0.0, 0, 0.0, 0.0],
	["walk", Unit.Action.WALK, 0.0, 0, Unit.WALK_SPEED, -1.37],
	["run", Unit.Action.RUN, 0.0, 0, Unit.RUN_SPEED, 1.37],
	["slash1", Unit.Action.ATTACK, 0.49, 0, 0.0, 0.0],
	["slash2", Unit.Action.ATTACK, 0.51, 1, 0.0, 0.0],
	["slash3", Unit.Action.ATTACK, 0.44, 2, 0.0, 0.0],
	["guard", Unit.Action.GUARD, 0.0, 0, 0.0, 0.0],
	["hit", Unit.Action.IDLE, 0.235, 0, 0.0, 0.0],
	["death", Unit.Action.DEATH, 1.0, 0, 0.0, 0.0],
	["roll", Unit.Action.ROLL, 0.48, 0, 0.0, 0.0],
]
const DURATIONS := {
	Unit.Action.DEATH: Unit.DEATH_DURATION,
	Unit.Action.ROLL: Unit.ROLL_DURATION,
}

var arena: Node3D
var stage: Stage
var output: String
var count := 0
var placement: Array[Vector3] = []
var timestamps: Array[float] = []
var process_times := PackedFloat64Array()
var physics_times := PackedFloat64Array()
var engine_phase_times := PackedFloat64Array()
var script_times := PackedFloat64Array()
var frame_script_usec := 0
var draws: Array[int] = []
var frame := 0
var last := 0
var started := 0
var sample_started := 0
var warmed := 0
var clock := 0.0
var visible_min := 0
var roster := {"hero": 0, "infantry": 0, "wall_guard": 0, "commander": 0}
var screenshot := false
var is_running := false
var riding: Riding
var rider: Unit
var rider_tick := 0.0
var rider_clock := 0.0
var next_sweep := 0.0
var mounted_frames := 0
var effect_frames := 0
var mounted_dismounted := false
var mounted_capture: Image
var capture_pending := false


func start(host: Node3D, options: Dictionary) -> void:
	arena = host
	stage = arena.stage
	output = options.get("output", ProjectSettings.globalize_path("res://../evidence"))
	var status := DirAccess.make_dir_recursive_absolute(output)
	if status != OK:
		_fail("Cannot open output directory: %s" % output)
		return
	if options.has("mount-measure"):
		var measurement := MountMeasure.new()
		add_child(measurement)
		measurement.run.call_deferred(arena, output)
	elif options.has("control-microbenchmark"):
		_control_benchmark.call_deferred()
	elif options.has("benchmark"):
		count = int(options.benchmark)
		if count not in [36, 200, 500]:
			_fail("Expected 36, 200, or 500")
			return
		screenshot = options.has("screenshot")
		_benchmark.call_deferred()
	elif options.has("comparison"):
		if options.comparison == "r2":
			_capture_revision_comparison.call_deferred()
		else:
			_capture_comparisons.call_deferred()
	else:
		_capture_poses.call_deferred()


func _control_benchmark() -> void:
	var failure := ControlBenchmark.new().run(arena, output)
	if not failure.is_empty():
		_fail(failure)
	else:
		get_tree().quit(0)


func _benchmark() -> void:
	stage.camera.fov = LEGACY_BENCH_FOV
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var window := get_window()
	var expected := Vector2i(2560, 1600)
	window.mode = Window.MODE_MAXIMIZED
	await get_tree().create_timer(0.20).timeout
	if window.mode != Window.MODE_MAXIMIZED:
		_fail("Godot did not enter maximized mode: %s" % window.mode)
		return
	# Windows maximizes to the taskbar's work area. Extend the outer frame
	# so its client covers the monitor and the native window remains maximized.
	if window.size != expected:
		var handle := DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
		var helper := ProjectSettings.globalize_path("res://../tools/fit_benchmark_window.ps1").simplify_path()
		var process := OS.create_process("powershell.exe", [
			"-NoProfile", "-ExecutionPolicy", "Bypass", "-File", helper,
			"-WindowHandle", str(handle),
		])
		if process < 0:
			_fail("Could not start the maximized-client sizing helper")
			return
		var deadline := Time.get_ticks_msec() + 8000
		while window.size != expected and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
	if window.size != expected or window.mode != Window.MODE_MAXIMIZED:
		_fail("Expected a maximized 2560×1600 client, got %s (mode %s)" % [window.size, window.mode])
		return
	print("BENCHMARK WINDOW ", window.size, " maximized")
	visible_min = count
	var columns := ceili(sqrt(float(count) * 1.23))
	var rows := ceili(float(count) / columns)
	var left := float(columns - 1) * -0.5 * CROWD_SPACING
	var front := float(rows - 1) * 0.5 * CROWD_SPACING
	var wall_guards := roundi(float(count - 2) * 5.0 / 34.0)
	var random := RandomNumberGenerator.new()
	random.seed = 12005
	for i in count:
		var key := "infantry"
		if i == count - columns / 2 - 1:
			key = "hero"
		elif i == count / 2:
			key = "commander"
		elif wall_guards > 0 and i % 5 == 3:
			key = "wall_guard"
			wall_guards -= 1
		var position := Vector3(left + i % columns * CROWD_SPACING, 0.0, -front + (i / columns) * CROWD_SPACING)
		position.x += (0.17 if (i / columns) % 2 == 0 else -0.17) + random.randf_range(-0.12, 0.12)
		position.z += random.randf_range(-0.14, 0.14)
		var unit: Unit = arena.spawn(key, position, 99, random.randf_range(0.0, TAU))
		roster[key] += 1
		placement.append(position)
		unit.rotation.y = random.randf_range(-0.44, 0.44)
		if key == "hero":
			rider = unit
	if count == 36:
		riding = Riding.new()
		add_child(riding)
		if not riding.build(arena, rider):
			_fail("Failed to build benchmark horse")
			return
		riding.advance(0.0, Vector3.ZERO, Vector3.ZERO, rider.basis.z, false, true, false, false)
	arena.hud.crowd(count)
	var aspect := get_window().size.aspect()
	var scale := tan(deg_to_rad(stage.camera.fov * 0.5))
	var pitch := deg_to_rad(LEGACY_PITCH)
	var distance := maxf((-left + 0.95) / (aspect * scale), (front * sin(pitch) + 0.90) / scale)
	distance += front * cos(pitch) + 0.42
	# Keep the same crowd framing, with clearance for the mounted rider's head.
	stage.frame(Vector3(0, 0.37, 0.13), distance + (0.52 if riding else 0.0), 0.0, LEGACY_PITCH)
	RenderingServer.frame_post_draw.connect(_after_draw)
	is_running = true


func _process(delta: float) -> void:
	if not is_running:
		return
	var script_start := Time.get_ticks_usec()
	clock += delta
	if riding:
		rider_tick += delta
		while rider_tick >= 1.0 / 60.0:
			_benchmark_riding(1.0 / 60.0)
			rider_tick -= 1.0 / 60.0
	for i in count:
		var unit: Unit = arena.units[i]
		if riding and unit == rider:
			continue
		if i % 3 == 1 or unit.commander:
			if unit.can_act():
				unit.request_attack()
			elif i % 2 == 0:
				unit.request_attack()
			unit.rotation.y = sin(clock * 1.9 + i * 0.76) * 0.55
			unit.advance(delta, 0.0)
		else:
			var angle := clock * 4.5 + i * 1.57
			var offset := Vector3(sin(angle), 0.0, cos(angle))
			unit.position = placement[i] + offset * 0.28
			unit.face_direction(Vector3(offset.z, 0.0, -offset.x), delta, 22.0)
			unit.advance(delta, Unit.RUN_SPEED)
	arena.trails.update_trails(arena.units, clock)
	# The framing check samples each unit's center and head, every rendered frame.
	var visible_count := 0
	for unit in arena.units:
		var center: Vector3 = unit.position + Vector3.UP * 0.38
		var head: Vector3 = unit.position + Vector3.UP * 0.99
		if riding and unit == rider:
			center = unit.rig.global_position + Vector3.UP * 0.38
			head = unit.parts.head.global_position + Vector3.UP * 0.50
		if stage.camera.is_position_in_frustum(center) and stage.camera.is_position_in_frustum(head):
			visible_count += 1
	visible_min = mini(visible_min, visible_count)
	frame_script_usec = Time.get_ticks_usec() - script_start


func _benchmark_riding(delta: float) -> void:
	rider_clock += delta
	var toggle := false
	var attack := false
	if screenshot and rider_clock >= 1.1 and not capture_pending:
		capture_pending = true
		_warmup_image.call_deferred()
	if sample_started != 0 and not mounted_dismounted and rider_clock > float(sample_started - started) / 1000000.0 + 4.34:
		toggle = true
		mounted_dismounted = true
	elif riding.state == Riding.State.FOOT and riding.b_cooldown <= delta:
		toggle = true
	elif riding.state == Riding.State.RIDING and rider_clock >= next_sweep:
		attack = true
		next_sweep = rider_clock + 0.30
	var aim := rider.basis.x * (1.0 if int(rider_clock) % 2 == 0 else -1.0)
	var velocity := riding.advance(delta, Vector3.ZERO, Vector3.ZERO, aim, false, toggle, false, attack)
	rider.position += velocity * delta
	rider.advance(delta, velocity.length())
	riding.finish_step(delta)


func _warmup_image() -> void:
	await RenderingServer.frame_post_draw
	mounted_capture = get_window().get_texture().get_image()


func _after_draw() -> void:
	if not is_running:
		return
	var now := Time.get_ticks_usec()
	frame += 1
	if started == 0:
		started = now
	if sample_started == 0:
		if frame >= WARMUP_FRAMES and now - started >= WARMUP_SECONDS * 1000000:
			warmed = frame
			sample_started = now
	else:
		timestamps.append((now - last) / 1000.0)
		var process_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		var physics_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		process_times.append(process_ms)
		physics_times.append(physics_ms)
		engine_phase_times.append(process_ms + physics_ms)
		draws.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		if riding:
			mounted_frames += int(riding.state == Riding.State.RIDING)
			effect_frames += int(riding.assembly.mode == Burst.Mode.DISSOLVE)
		script_times.append((frame_script_usec + Time.get_ticks_usec() - now) * 0.001)
	last = now
	if timestamps.size() >= SAMPLE_FRAMES and now - sample_started >= SAMPLE_SECONDS * 1000000:
		is_running = false
		_finish.call_deferred()


func _finish() -> void:
	var seconds := 0.0
	var draw_sum := 0
	for value in timestamps:
		seconds += value / 1000.0
	for value in draws:
		draw_sum += value
	var sorted := timestamps.duplicate()
	sorted.sort()
	var window := get_window()
	await RenderingServer.frame_post_draw
	var captured := window.get_texture().get_image()
	var frame_size := captured.get_size()
	if frame_size != Vector2i(2560, 1600) or window.mode != Window.MODE_MAXIMIZED or window.size != Vector2i(2560, 1600):
		_fail("The final window was %s (mode %s), rendered frame %s" % [window.size, window.mode, frame_size])
		return
	var samples := timestamps.size()
	var screen_size := DisplayServer.screen_get_size(window.current_screen)
	var script_statistics := ControlBenchmark.summarize(script_times)
	var result := {
		"godot": Engine.get_version_info().string,
		"os": OS.get_name(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"benchmark_fov_deg": stage.camera.fov,
		"benchmark_pitch_deg": LEGACY_PITCH,
		"window_mode": "maximized",
		"borderless": window.borderless,
		"window_client_px": [window.size.x, window.size.y],
		"viewport_px": [frame_size.x, frame_size.y],
		"screen_px": [screen_size.x, screen_size.y],
		"vsync": DisplayServer.window_get_vsync_mode(),
		"units": count,
		"roster": roster,
		"minimum_visible_units": visible_min,
		"warmup_frames": warmed,
		"sample_frames": samples,
		"sample_seconds": seconds,
		"fps_average": float(samples) / seconds,
		"frame_time_p95_ms": sorted[ceili(float(samples) * 0.95) - 1],
		"time_process_ms": ControlBenchmark.summarize(process_times),
		"time_physics_process_ms": ControlBenchmark.summarize(physics_times),
		"engine_phase_sum_ms": ControlBenchmark.summarize(engine_phase_times),
		"script_total_ms": script_statistics,
		"script_p95_limit_ms": 1.0,
		"script_p95_passed": script_statistics.p95_ms <= 1.0,
		"timing_scope": {
			"engine_monitors": "Latest TIME_PROCESS and TIME_PHYSICS_PROCESS read at frame_post_draw, in ms. Godot publishes the peak per one-second window; TIME_PROCESS includes rendering.",
			"script_total": "Per-frame direct timing of Lab._process workload and post-draw sample bookkeeping. Includes the rider's 60 Hz updates in Lab._process. The benchmark scene has no active gameplay physics callback.",
		},
		"draw_calls_average": float(draw_sum) / samples,
		"draw_calls_min": draws.min(),
		"draw_calls_max": draws.max(),
		"frame_times_ms": timestamps,
		"draw_calls_per_frame": draws,
	}
	if riding:
		result.mounted_frames = mounted_frames
		result.dissolve_frames = effect_frames
		result.dissolves = riding.dissolve_count
		result.fps_change_percent = (result.fps_average / MOUNT_BASELINE_FPS - 1.0) * 100.0
		result.baseline_fps = MOUNT_BASELINE_FPS
		if mounted_frames == 0 or effect_frames == 0 or riding.dissolve_count != 1:
			_fail("Benchmark did not sample the mounted and dissolving horse")
			return
	var file := FileAccess.open(output.path_join("benchmark_%d.json" % count), FileAccess.WRITE)
	if not file:
		_fail("Cannot write benchmark JSON")
		return
	file.store_string(JSON.stringify(result, "\t", false) + "\n")
	file.close()
	var screenshot_image := mounted_capture if mounted_capture != null else captured
	if screenshot and screenshot_image.save_png(output.path_join("crowd_%d.png" % count)) != OK:
		_fail("Cannot save crowd screenshot")
		return
	print("BENCHMARK ", JSON.stringify({
		"units": count, "visible": visible_min, "gpu": result.gpu, "window_mode": result.window_mode,
		"client": result.window_client_px, "viewport": result.viewport_px,
		"avg_fps": result.fps_average, "p95_ms": result.frame_time_p95_ms, "draw_calls": result.draw_calls_average,
		"time_process_ms": result.time_process_ms, "time_physics_process_ms": result.time_physics_process_ms,
		"script_total_ms": result.script_total_ms,
		"engine_phase_sum_ms": result.engine_phase_sum_ms,
	}))
	get_tree().quit(0 if visible_min == count else 1)



func _capture_revision_comparison() -> void:
	arena.hud.hide()
	var models: Array[Unit] = []
	for i in 4:
		var key := "infantry" if i < 2 else "wall_guard"
		var point := Vector3((i - 1.5) * 0.98, 0, 0.0)
		var model: Unit = arena.spawn(key, point, 99, 0.0)
		model.pose(0.0, 0.0)
		models.append(model)
	stage.frame(Vector3(0, 0.56, 0), 3.7, 0.0, 32.0)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if not _save_frame("helmets.png"):
		return
	for model in models:
		model.hide()
	var hero: Unit = arena.spawn("hero", Vector3(-0.72, 0, 0), 99, 0.0)
	var boss: Unit = arena.spawn("commander", Vector3(0.68, 0, 0), 99, 0.0)
	stage.frame(Vector3(0, 0.73, 0), 3.75, 0.16, 32.0)
	for model in [hero, boss]:
		model.damage(9, Vector3.BACK, CombatControl.State.STAGGER)
		model.advance(1.0 / 60.0, 0.0)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if _save_frame("flash.png"):
		print("CAPTURED helmet colors and first hit-flash frame")
		get_tree().quit(0)


func _capture_comparisons() -> void:
	arena.hud.hide()
	var model: Unit = arena.spawn("hero", Vector3.ZERO, 99, 0.0)
	model.rotation.y = PI
	stage.frame(Vector3(-0.07, 0.50, -0.19), 2.87, 0.06, 32.0)
	for change in [false, true]:
		model.forward_sabre = not change
		model.pose(0.0, 0.0)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		if not _save_frame("sabre_%s.png" % ("after" if change else "before")):
			return
	for i in 6:
		var point := Vector3((i % 3 - 1) * 1.28, 0, -2.1 - 1.38 * floorf(float(i) / 3))
		var unit: Unit = arena.spawn("wall_guard" if i != 4 else "commander", point, 99, 0.17 * i)
		unit.rotation.y = sin(i * 1.13) * 0.43
		unit.pose(0.0, 0.0)
	for change in [false, true]:
		if change:
			stage.frame(Vector3(0, 0.86, -0.56), arena.CAMERA_DISTANCE, 0.0, Stage.PITCH)
		else:
			stage.frame(Vector3(0, 0.48, -1.10), 7.0, 0.0, LEGACY_PITCH)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		if not _save_frame("camera_%s.png" % ("after" if change else "before")):
			return
	print("CAPTURED sabre stance and default camera comparisons")
	get_tree().quit(0)


func _capture_poses() -> void:
	arena.hud.hide()
	var ordered := ["hero", "infantry", "wall_guard", "commander"]
	for key in ordered:
		var unit: Unit = arena.spawn(key, Vector3.ZERO, 99, 0.0)
		for spec in POSES:
			var selected: Array = spec.duplicate()
			if unit.commander and spec[1] == Unit.Action.ATTACK:
				selected[2] = [0.26, 0.52, 0.82][spec[3]]
				selected[3] = 0
			var azimuth := 0.44
			if spec[1] == Unit.Action.DEATH:
				azimuth = 1.21
			elif spec[1] == Unit.Action.GUARD:
				azimuth = 0.16
			var target := Vector3(0, 0.54, 0)
			var distance := 2.42
			if unit.commander:
				if spec[1] in [Unit.Action.DEATH, Unit.Action.ROLL]:
					target.y = 0.54
					distance = 3.52
				else:
					target.y = 1.03
					distance = 4.72
					if spec[1] in [Unit.Action.IDLE, Unit.Action.WALK, Unit.Action.RUN]:
						target.x = -0.27
					elif spec[1] == Unit.Action.GUARD or spec[0] == "slash2":
						target.x = 0.17
			stage.frame(target, distance, azimuth, 28.0)
			arena.trails.clear_trails()
			var show_arc: bool = spec[1] == Unit.Action.ATTACK and float(selected[2]) >= 0.31 and float(selected[2]) <= 0.56
			if show_arc:
				var trail_sample := selected.duplicate()
				for point in range(31, roundi(float(selected[2]) * 100.0), 2):
					trail_sample[2] = point / 100.0
					_sample_pose(unit, trail_sample)
					arena.trails.update_trails([unit], trail_sample[2] * unit.attack_duration())
			_sample_pose(unit, selected)
			if show_arc:
				arena.trails.update_trails([unit], float(selected[2]) * unit.attack_duration())
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			if not _save_frame("%s_%s.png" % [key, spec[0]]):
				return
		arena.trails.clear_trails()
		_sample_pose(unit, POSES[0])
		stage.frame(Vector3(0, 0.66 if not unit.commander else 0.76, 0.04), 1.43, 0.04, 8.0)
		for expression in Unit.FACES.size():
			unit.set_face(expression)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			if not _save_frame("%s_%s.png" % [key, Unit.FACES[expression]]):
				return
		unit.hide()
		unit.queue_free()
	for i in ordered.size():
		var unit: Unit = arena.spawn(ordered[i], Vector3((i - 1.5) * 1.22, 0, 0), 99, 0.0)
		unit.rotation.y = -0.14 if i < 2 else 0.22
		unit.pose(0.0, 0.0)
	stage.frame(Vector3(0, 0.55, 0), 4.78)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if _save_frame("voxel_lineup.png"):
		print("CAPTURED four rigs, their action poses, and three facial expressions each")
		get_tree().quit(0)


func _sample_pose(unit: Unit, spec: Array) -> void:
	unit.clear_control(false)
	unit.action = spec[1]
	if spec[0] == "hit":
		unit.damage(1, Vector3.BACK, CombatControl.State.STAGGER)
		unit.control_elapsed = spec[2]
		unit.pose_blend_remaining = 0.0
	unit.combo = spec[3]
	unit.elapsed = float(spec[2]) * (unit.attack_duration() if unit.action == Unit.Action.ATTACK else DURATIONS.get(unit.action, 1.0))
	unit.guard_weight = 1.0 if unit.action == Unit.Action.GUARD else 0.0
	unit.gait = spec[5]
	unit.hanging = Vector2.ZERO
	unit.pose(spec[4], 0.0)
	unit.gait = spec[5] - 0.12 * float(spec[4]) * 6.3
	unit.pose(spec[4], 0.12)


func _save_frame(name: String) -> bool:
	var image := get_window().get_texture().get_image()
	if image == null or image.save_png(output.path_join(name)) != OK:
		_fail("Cannot save screenshot: %s" % name)
		return false
	return true


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
