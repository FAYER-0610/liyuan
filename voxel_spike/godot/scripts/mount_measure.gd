extends Node

const Riding = preload("res://scripts/riding.gd")
const Unit = preload("res://scripts/unit.gd")
const Stage = preload("res://scripts/stage.gd")

const HZ := 60
const DT := 1.0 / HZ
const STABILITY_SECONDS := 5
const BASELINE_HZ := 1.2

var arena: Node3D
var hero: Unit
var riding: Riding
var stage: Stage
var output: String


func run(host: Node3D, destination: String) -> void:
	arena = host
	stage = arena.stage
	output = destination
	hero = arena.spawn("hero", Vector3.ZERO, 160, 0.0)
	arena.hero = hero
	riding = Riding.new()
	add_child(riding)
	if not riding.build(arena, hero):
		_fail("Failed to create the measurement rider")
		return
	arena.riding = riding
	arena.hud.set_capture(true)
	for i in 5:
		var point := Vector3((i - 2) * 1.18, 0.0, -7.8 - (i % 2) * 0.87)
		var guard: Unit = arena.spawn("wall_guard", point, 60, 0.0)
		guard.pose(0.0, 0.0)
	var framing := await _framing()
	var turning := {"sample_hz": HZ, "criterion": "heading within 0.5 degrees and yaw rate at most 2 degrees/s",
		"radius_method": "median speed / abs(yaw rate) across near-peak cornering samples",
		"turn_90": await _measure_turn(90.0), "turn_180": await _measure_turn(180.0),
		"sprint_turn_90": await _measure_turn(90.0, true), "sprint_turn_180": await _measure_turn(180.0, true)}
	var stability := await _stability()
	var sprint := await _measure_sprint()
	if not _write("framing_measurements.json", framing) or not _write("turn_log.json", turning) or not _write("stability_log.json", stability) or not _write("sprint_log.json", sprint):
		_fail("Failed to save mount measurements")
		return
	var ninety: Dictionary = turning.turn_90
	var reverse: Dictionary = turning.turn_180
	var mounted: Dictionary = framing.mounted
	var foot: Dictionary = framing.foot
	print("FRAMING foot %.2f%% feet / %.2f%% height; mounted %.2f%% feet / %.2f%% height; reticle %.2f%%" % [
		foot.feet_pct, foot.height_pct, mounted.feet_pct, mounted.height_pct, mounted.reticle_pct])
	print("TURN 90 %.3f s avg %.2f max %.2f deg/s radius %.2f m; 180 %.3f s avg %.2f max %.2f deg/s radius %.2f m" % [
		ninety.duration_s, ninety.average_deg_s, ninety.peak_deg_s, ninety.radius_m,
		reverse.duration_s, reverse.average_deg_s, reverse.peak_deg_s, reverse.radius_m])
	print("STABILITY %.3f deg pitch p-p, %.3f cm horse p-p, %.3f cm rider p-p, %.2f%% rider/horse, %.6f mm camera high-pass max" % [
		stability.body_pitch_peak_to_peak_deg, stability.body_y_peak_to_peak_cm,
		stability.rider_y_peak_to_peak_cm, stability.rider_to_body_ratio * 100.0, stability.camera_residual_peak_mm])
	print("CHASE 90 normal %.3f s / sprint %.3f s; 180 sprint %.3f s radius %.2f m" % [
		ninety.follow_s, turning.sprint_turn_90.follow_s, turning.sprint_turn_180.duration_s,
		turning.sprint_turn_180.radius_m])
	print("SPRINT top %.3f m/s, rise %.3f s, drain %.3f s, delay %.3f s, recovery %.3f s, release %.3f s" % [
		sprint.peak_speed_mps, sprint.acceleration_s, sprint.empty_s, sprint.regen_wait_s,
		sprint.refill_s, sprint.normal_speed_after_release_s])
	if not _passes(framing, turning, stability, sprint):
		_fail("Mount measurements outside the expected bounds")
		return
	get_tree().quit(0)


func _framing() -> Dictionary:
	hero.rotation.y = PI - 0.18
	hero.pose(0.0, 0.0)
	arena.camera_target = hero.position
	arena._update_camera(0.0)
	arena.hud.refresh(hero.health, hero.max_health, 5, 0.0)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if get_viewport().get_texture().get_image().save_png(output.path_join("framing_foot.png")) != OK:
		_fail("Failed to save the foot framing capture")
	var foot := _screen_marks()
	await _mount_at(Vector3.ZERO, PI - 0.34)
	for i in 72:
		await get_tree().physics_frame
		_step(Vector3.ZERO)
	arena.hud.refresh(hero.health, hero.max_health, 5, 0.0, true)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if get_viewport().get_texture().get_image().save_png(output.path_join("framing_mounted.png")) != OK:
		_fail("Failed to save the mounted framing capture")
	var mounted := _screen_marks()
	arena.zoom_offset = arena.CAM_HORSE_MIN - arena.CAM_HORSE_DISTANCE
	for i in 65:
		await get_tree().physics_frame
		_step(Vector3.ZERO)
	var near := _screen_marks()
	arena.zoom_offset = arena.CAM_HORSE_MAX - arena.CAM_HORSE_DISTANCE
	for i in 65:
		await get_tree().physics_frame
		_step(Vector3.ZERO)
	var far := _screen_marks()
	arena.zoom_offset = 0.0
	return {"foot": foot, "mounted": mounted, "mounted_near": near, "mounted_far": far}


func _screen_marks() -> Dictionary:
	var view := get_viewport().get_visible_rect().size
	var top := INF
	var head: MeshInstance3D = hero.parts.head
	for surface in head.mesh.get_surface_count():
		var vertices: PackedVector3Array = head.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			top = minf(top, stage.camera.unproject_position(head.to_global(vertex)).y)
	var feet := stage.camera.unproject_position(hero.global_position)
	if riding.state == Riding.State.RIDING:
		for name in riding.horse.LEG_NAMES:
			var leg: MeshInstance3D = riding.horse.parts[name]
			for surface in leg.mesh.get_surface_count():
				var vertices: PackedVector3Array = leg.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
				for vertex in vertices:
					feet.y = maxf(feet.y, stage.camera.unproject_position(leg.to_global(vertex)).y)
	return {"head_pct": 100.0 * top / view.y, "feet_pct": 100.0 * feet.y / view.y,
		"height_pct": 100.0 * (feet.y - top) / view.y, "feet_x_pct": 100.0 * feet.x / view.x,
		"horizon_pct": stage.camera.unproject_position(Vector3(0, 0, -90)).y * 100.0 / view.y,
		"reticle_pct": arena.hud.reticle.get_global_rect().position.y * 100.0 / view.y, "pitch_deg": arena._camera_pitch(),
		"distance_m": arena.camera_distance, "fov_deg": stage.camera.fov}


func _mount_at(at: Vector3, heading: float) -> void:
	hero.position = at
	hero.rotation.y = heading
	hero.action = Unit.Action.IDLE
	riding.state = Riding.State.FOOT
	riding.b_cooldown = 0.0
	riding.stamina = Riding.STAMINA_MAX
	riding.stamina_delay = 0.0
	arena.camera_target = at
	riding.advance(0.0, Vector3.ZERO, Vector3.ZERO, hero.basis.z, false, true, false, false)
	while riding.state == Riding.State.SUMMON:
		await get_tree().physics_frame
		_step(Vector3.ZERO)


func _step(direction: Vector3, sprint: bool = false, dismount: bool = false) -> void:
	var velocity := riding.advance(DT, direction, Vector3.ZERO, hero.basis.z, false, dismount, false, false, sprint)
	hero.position += velocity * DT
	hero.advance(DT, velocity.length())
	riding.finish_step(DT)
	arena._update_camera(DT)
	arena.hud.mount_status(riding.stamina, riding.sprinting, riding.b_cooldown)


func _measure_turn(degrees: float, sprint: bool = false) -> Dictionary:
	arena.yaw = PI
	await _mount_at(Vector3(0.0, 0.0, -13.0), 0.0)
	for i in (110 if sprint else 60):
		await get_tree().physics_frame
		_step(Vector3.BACK, sprint and i >= 60)
	var starting_speed := riding.actual.length()
	var start := hero.position
	arena._look(Vector2(deg_to_rad(degrees), 0.0))
	var target := Vector3.FORWARD.rotated(Vector3.UP, arena.yaw)
	var samples: Array = [[0.0, 0.0, 0.0, starting_speed, 0.0, 0.0]]
	var elapsed := 0.0
	var prior_heading := hero.rotation.y
	var heading := 0.0
	var maximum := 0.0
	var minimum_speed := starting_speed
	var bank_peak := 0.0
	var follow_at := 0.0
	for step in 240:
		await get_tree().physics_frame
		_step(target, sprint)
		elapsed = (step + 1) * DT
		heading += rad_to_deg(angle_difference(prior_heading, hero.rotation.y))
		prior_heading = hero.rotation.y
		var rate := rad_to_deg(riding.turn)
		var displacement := hero.position - start
		var speed := riding.actual.length()
		maximum = maxf(maximum, absf(rate))
		minimum_speed = minf(minimum_speed, speed)
		bank_peak = maxf(bank_peak, absf(rad_to_deg(riding.horse.bank)))
		samples.append([elapsed, heading, rate, speed, displacement.x, displacement.z])
		if follow_at == 0.0 and absf(absf(heading) - degrees) < 5.0:
			follow_at = elapsed
		if absf(absf(heading) - degrees) <= 0.5 and absf(rate) <= 2.0:
			break
	var radii: Array[float] = []
	for sample in samples:
		if absf(sample[2]) >= maximum * 0.92:
			radii.append(sample[3] / deg_to_rad(absf(sample[2])))
	radii.sort()
	return {"requested_deg": degrees, "duration_s": elapsed, "average_deg_s": absf(heading) / elapsed,
		"peak_deg_s": maximum, "radius_m": radii[radii.size() / 2], "final_heading_deg": heading,
		"follow_s": follow_at, "follow_error_deg": 5.0, "sprint": sprint,
		"initial_speed_mps": starting_speed, "min_speed_mps": minimum_speed, "peak_bank_deg": bank_peak,
		"columns": ["t_s", "heading_deg", "yaw_deg_s", "speed_mps", "x_m", "z_m"], "samples": samples}


func _stability() -> Dictionary:
	var travel := Vector3(1.0, 0.0, -1.0).normalized()
	arena.yaw = atan2(-travel.x, -travel.z)
	await _mount_at(Vector3(-14.0, 0.0, 14.0), atan2(travel.x, travel.z))
	for i in 120:
		await get_tree().physics_frame
		_step(travel)
	var baseline := stage.camera.position.y
	var rate := 1.0 - exp(-TAU * BASELINE_HZ * DT)
	var pitch: Array[float] = []
	var body: Array[float] = []
	var rider: Array[float] = []
	var residual: Array[float] = []
	var rider_pitch: Array[float] = []
	var head_pitch: Array[float] = []
	var samples: Array = []
	var dust_frames := 0
	var camera_roll_peak := 0.0
	for i in HZ * STABILITY_SECONDS:
		await get_tree().physics_frame
		_step(travel)
		var bank: float = riding.horse.bank
		var body_pitch := rad_to_deg(riding.horse.body.rotation.x)
		var body_height := riding.horse.body.global_position.y
		var rider_height := hero.rig.global_position.y
		var camera_y := stage.camera.position.y
		var camera_roll := rad_to_deg(stage.camera.rotation.z)
		camera_roll_peak = maxf(camera_roll_peak, absf(camera_roll))
		rider_pitch.append(rad_to_deg(hero.rig.rotation.x))
		var head: Node3D = hero.parts.head
		head_pitch.append(rad_to_deg(asin(-head.global_basis.z.normalized().y)))
		baseline = lerpf(baseline, camera_y, rate)
		var noise := (camera_y - baseline) * 1000.0
		pitch.append(body_pitch)
		body.append(body_height)
		rider.append(rider_height)
		residual.append(noise)
		dust_frames += int(not riding.dust.puffs.is_empty())
		samples.append([(i + 1) * DT, body_pitch, rad_to_deg(bank), body_height, rider_height,
			camera_y, baseline, noise, riding.actual.length(), rider_pitch[-1], head_pitch[-1], camera_roll])
	var body_range: float = body.max() - body.min()
	var rider_range: float = rider.max() - rider.min()
	return {"duration_s": STABILITY_SECONDS, "sample_hz": HZ, "camera_low_pass_hz": BASELINE_HZ,
		"body_pitch_peak_to_peak_deg": pitch.max() - pitch.min(),
		"body_y_peak_to_peak_cm": 100.0 * body_range, "rider_y_peak_to_peak_cm": 100.0 * rider_range,
		"rider_to_body_ratio": rider_range / body_range,
		"camera_residual_peak_mm": maxf(absf(residual.min()), absf(residual.max())),
		"camera_residual_peak_to_peak_mm": residual.max() - residual.min(), "camera_roll_peak_deg": camera_roll_peak,
		"rider_pitch_peak_to_peak_deg": rider_pitch.max() - rider_pitch.min(),
		"rider_head_pitch_peak_to_peak_deg": head_pitch.max() - head_pitch.min(), "dust_frames": dust_frames,
		"columns": ["t_s", "body_pitch_deg", "bank_deg", "body_y_m", "rider_y_m", "camera_y_m",
			"camera_low_pass_y_m", "camera_residual_mm", "speed_mps",
			"rider_pitch_deg", "rider_head_pitch_deg", "camera_roll_deg"], "samples": samples}


func _capture_gauge(name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var center: Vector2i = Vector2i(arena.hud.gauge.get_global_rect().position)
	var size := Vector2i(104, 92)
	if image.get_region(Rect2i(center - size / 2, size)).save_png(output.path_join("gauge_%s.png" % name)) != OK:
		_fail("Failed to save the gauge capture")


func _measure_sprint() -> Dictionary:
	arena.yaw = PI
	await _mount_at(Vector3(-13, 0, -9), 0.0)
	for i in 66:
		await get_tree().physics_frame
		_step(Vector3.BACK)
	await _capture_gauge("full")
	var samples: Array = [[0.0, riding.speed, riding.stamina, rad_to_deg(riding.turn_limit), false, true,
		rad_to_deg(hero.rig.rotation.x), stage.camera.position.y, 0.0]]
	var camera_baseline := stage.camera.position.y
	var camera_alpha := 1.0 - exp(-TAU * BASELINE_HZ * DT)
	var sprint_camera_peak := 0.0
	var sprint_lean_min := INF
	var sprint_lean_max := -INF
	var empty_at := 0.0
	var ramp_at := 0.0
	var regen_at := 0.0
	var full_at := 0.0
	var normal_at := 0.0
	var peak_speed := 0.0
	for i in 1260:
		await get_tree().physics_frame
		var at := (i + 1) * DT
		var held := at <= 10.25
		var direction := Vector3.BACK.rotated(Vector3.UP, at * 0.60)
		_step(direction, held)
		var rider_pitch := rad_to_deg(hero.rig.rotation.x)
		var camera_y := stage.camera.position.y
		camera_baseline = lerpf(camera_baseline, camera_y, camera_alpha)
		var camera_residual := (camera_y - camera_baseline) * 1000.0
		samples.append([at, riding.speed, riding.stamina, rad_to_deg(riding.turn_limit), riding.sprinting, held,
			rider_pitch, camera_y, camera_residual])
		if at >= 1.0 and at < 6.0:
			sprint_camera_peak = maxf(sprint_camera_peak, absf(camera_residual))
			sprint_lean_min = minf(sprint_lean_min, rider_pitch)
			sprint_lean_max = maxf(sprint_lean_max, rider_pitch)
		peak_speed = maxf(peak_speed, riding.actual.length())
		if ramp_at == 0.0 and riding.speed >= Riding.SPRINT_SPEED - 0.001:
			ramp_at = at
		if empty_at == 0.0 and riding.stamina == 0.0:
			empty_at = at
		if empty_at > 0.0 and normal_at == 0.0 and riding.speed <= Riding.RUN_SPEED + 0.001:
			normal_at = at
		if empty_at > 0.0 and regen_at == 0.0 and riding.stamina >= 0.01:
			regen_at = at
		if regen_at > 0.0 and riding.stamina >= Riding.STAMINA_MAX:
			full_at = at
			break
		if i == 299:
			await _capture_gauge("half")
		if i == 625:
			await _capture_gauge("empty")
	# A separate run releases Shift with stamina remaining, then dismounts.
	await _mount_at(Vector3(-10.0, 0.0, -9.0), 0.0)
	for i in 300:
		await get_tree().physics_frame
		_step(Vector3.BACK.rotated(Vector3.UP, (i + 1) * DT * 0.70), true)
	var release_direction := Vector3.BACK.rotated(Vector3.UP, 300 * DT * 0.70)
	var release_s := 0.0
	for i in 60:
		await get_tree().physics_frame
		_step(release_direction)
		if riding.speed <= Riding.RUN_SPEED + 0.001:
			release_s = (i + 1) * DT
			break
	var dismount_stamina := riding.stamina
	_step(Vector3.ZERO, false, true)
	for i in 38:
		await get_tree().physics_frame
		_step(Vector3.ZERO)
	await _capture_gauge("cooldown")
	var retained := is_equal_approx(dismount_stamina, riding.stamina) and riding.b_cooldown > 0.0
	for i in 96:
		await get_tree().physics_frame
		_step(Vector3.ZERO)
	var recovered_on_foot := riding.stamina
	while riding.b_cooldown > 0.0:
		await get_tree().physics_frame
		_step(Vector3.ZERO)
	var stamina_before_resummon := riding.stamina
	_step(Vector3.ZERO, false, true)
	while riding.state == Riding.State.SUMMON:
		await get_tree().physics_frame
		_step(Vector3.ZERO)
	var stamina_after_resummon := riding.stamina
	return {"sample_hz": HZ, "peak_speed_mps": peak_speed, "acceleration_s": ramp_at,
		"empty_s": empty_at, "regen_wait_s": regen_at - empty_at - DT,
		"refill_s": full_at - regen_at + DT, "normal_speed_after_release_s": release_s,
		"normal_speed_after_empty_s": normal_at - empty_at + DT,
		"stamina_at_dismount": dismount_stamina, "stamina_persisted": retained,
		"stamina_after_foot_regen": recovered_on_foot,
		"stamina_before_resummon": stamina_before_resummon, "stamina_after_resummon": stamina_after_resummon,
		"resummoned": riding.state == Riding.State.RIDING,
		"steady_camera_window_s": [1.0, 6.0], "steady_camera_low_pass_hz": BASELINE_HZ,
		"steady_camera_residual_peak_mm": sprint_camera_peak, "steady_lean_min_deg": sprint_lean_min,
		"steady_lean_max_deg": sprint_lean_max,
		"columns": ["t_s", "speed_mps", "stamina_percent", "turn_cap_deg_s", "sprinting", "shift_held",
			"rider_pitch_deg", "camera_y_m", "camera_residual_mm"], "samples": samples}


func _passes(framing: Dictionary, turning: Dictionary, stability: Dictionary, sprint: Dictionary) -> bool:
	var foot: Dictionary = framing.foot
	var mounted: Dictionary = framing.mounted
	var reverse: Dictionary = turning.turn_180
	return (absf(foot.feet_pct - 78.0) < 2.0 and absf(mounted.feet_pct - 78.0) < 2.0
		and foot.height_pct >= 20.0 and foot.height_pct <= 24.0 and mounted.height_pct >= 32.0 and mounted.height_pct <= 36.0
		and framing.mounted_near.height_pct >= 42.0 and framing.mounted_near.height_pct <= 48.0
		and framing.mounted_far.height_pct >= 13.0 and framing.mounted_far.height_pct <= 17.0
		and reverse.duration_s >= 0.65 and reverse.duration_s <= 1.15
		and turning.turn_90.follow_s >= 0.35 and turning.turn_90.follow_s <= 0.55
		and turning.sprint_turn_90.follow_s >= 0.32 and turning.sprint_turn_90.follow_s <= 0.52
		and turning.sprint_turn_180.radius_m <= reverse.radius_m * 0.85
		and stability.body_pitch_peak_to_peak_deg <= 3.0 and stability.body_y_peak_to_peak_cm <= 3.0
		and stability.rider_to_body_ratio >= 0.50 and stability.rider_to_body_ratio <= 0.60
		and stability.camera_residual_peak_mm < 1.0 and stability.dust_frames > 0
		and absf(foot.reticle_pct - 31.0) < 0.1 and absf(mounted.reticle_pct - 31.0) < 0.1
		and absf(sprint.peak_speed_mps - Riding.SPRINT_SPEED) < 0.05
		and absf(sprint.acceleration_s - 0.40) < 0.035 and absf(sprint.normal_speed_after_release_s - 0.60) < 0.035
		and absf(sprint.normal_speed_after_empty_s - 0.60) < 0.035
		and absf(sprint.empty_s - 10.0) < 0.035 and absf(sprint.regen_wait_s - 1.5) < 0.035
		and absf(sprint.refill_s - 100.0 / 15.0) < 0.035 and sprint.stamina_persisted
		and sprint.stamina_after_foot_regen > sprint.stamina_at_dismount
		and sprint.steady_camera_residual_peak_mm < 1.0 and sprint.steady_lean_min_deg >= 6.0 and sprint.steady_lean_max_deg <= 8.0
		and sprint.resummoned and sprint.stamina_after_resummon > sprint.stamina_before_resummon
		and sprint.stamina_after_resummon < Riding.STAMINA_MAX)


func _write(name: String, data: Dictionary) -> bool:
	var file := FileAccess.open(output.path_join(name), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data, "\t") + "\n")
	return true


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
