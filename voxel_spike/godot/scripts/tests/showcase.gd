extends RefCounted
## 输入首列为绝对秒数，或 [抓帧名, 延迟秒数]。只在对应 PNG 成功写入后触发锚点。
## 锚点输入的 defer_auto_fire 值为执行时起算的秒数，绝对输入仍用原时钟。

const Unit = preload("res://scripts/unit.gd")
const Formation = preload("res://scripts/formation.gd")
const Ranged = preload("res://scripts/regiments/ranged_regiment.gd")
const Mounted = preload("res://scripts/regiments/mounted_regiment.gd")
const CombatControl = preload("res://scripts/control.gd")
const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const Harness = preload("res://scripts/tests/harness.gd")
const Horse = preload("res://scripts/horse.gd")
const CombatFx = preload("res://scripts/fx/combat_fx.gd")
const Projectiles = preload("res://scripts/systems/projectiles.gd")

var arena: Node3D
var ranged: Ranged
var mounted: Mounted
var formation: Formation
var plan: Dictionary
var output: String
var input_index := 0
var capture_index := 0
var capturing := false
var finished := false
var frames: Array[Dictionary] = []
var launch_totals := {}
var aim_point := Vector3.INF
var aim_keys: Dictionary = {}
var _stepping_turn_capture := false
var riders: Dictionary = {}
var normal_shots: Array[Dictionary] = []
var first_normal_at := INF
var capture_times: Dictionary = {}
var blocked_capture: Dictionary = {}
var melee_capture: Dictionary = {}
var anchor_failures: Array[String] = []
var capture_diagnostics: Dictionary = {}
var enemy_line_shifts := 0
const DISPLAY_RIDER := {"hide_weight": 0.0, "hide_side": 1.0, "slash_age": -1.0,
	"slash_side": -1.0, "sweeping": false, "speed": 0.0, "skill_phase": &""}


func prepare(host: Node3D, destination: String) -> Error:
	arena = host
	output = destination
	formation = arena.formation
	plan = arena.regiment_definition.showcase
	var error := DirAccess.make_dir_recursive_absolute(output)
	if error != OK:
		return error
	# 展示的格挡和连锁抓帧窗口按物理刻判定，每个窗口都需要一次渲染机会。
	Engine.max_physics_steps_per_frame = 1
	for i in arena.enemies.size():
		var enemy: Unit = arena.enemies[i]
		var rank := floori(i / 8.0)
		if not bool(plan.get("live_enemies", false)):
			enemy.ai_ready_at = INF
		if not bool(plan.get("preserve_enemy_health", false)):
			enemy.health = 1000
			enemy.max_health = enemy.health
		if plan.has("enemy_front"):
			enemy.position = Vector3((i % 8 - 3.5) * 1.25, 0.0, float(plan.enemy_front) - rank * 1.65)
			enemy.rotation.y = float(plan.get("enemy_yaw", PI))
	for entry: Dictionary in plan.get("enemy_mounts", []):
		var index := int(entry.enemy_index)
		var previous: Unit = arena.enemies[index]
		var position: Vector3 = entry.position
		var rider: Unit = arena.spawn(entry.unit, position, 1000, 0.0)
		rider.team = previous.team
		rider.rotation.y = float(entry.yaw)
		rider.ai_ready_at = INF
		arena.units.erase(previous)
		arena.enemies[index] = rider
		previous.queue_free()
		var pony := Horse.new()
		arena.add_child(pony)
		var mount: Dictionary = entry.mount
		if not pony.build(mount.model, mount.json, mount):
			return ERR_CANT_CREATE
		rider.mount = pony
		rider.mounted_pose = true
		riders[rider] = pony
		_present_rider(rider, pony)
	arena.aim_key_pressed = func(key: Key) -> bool:
		return (_stepping_turn_capture or not _turn_capture_pending()) and bool(aim_keys.get(key, false))
	ranged = arena.regiment as Ranged
	mounted = arena.regiment as Mounted
	if mounted:
		mounted.projectiles.launched.connect(_on_launch)
	if ranged:
		ranged.auto_fire_not_before = float(plan.first_shot)
		ranged.projectiles.launched.connect(_on_launch)
		ranged.normal_fired.connect(_normal_fired)
	arena.combat_fx.measure_marks = true
	arena.hud.overhead.measure_shot_strips = true
	arena.zoom_offset = float(plan.get("zoom", arena.zoom_offset))
	arena.pitch_offset = float(plan.get("pitch", arena.pitch_offset))
	arena._set_capture(true)
	return OK


func input(at: float) -> void:
	while input_index < plan.inputs.size():
		var instruction: Array = plan.inputs[input_index]
		var timing: Variant = instruction[0]
		var anchored := timing is Array
		var due: float = INF
		if anchored:
			var anchor: Array = timing
			due = float(capture_times.get(anchor[0], INF)) + float(anchor[1])
		else:
			due = float(timing)
		if at + 0.000001 < due:
			break
		match instruction[1]:
			&"key", &"key_down", &"key_up":
				var key := InputEventKey.new()
				key.physical_keycode = instruction[2]
				key.pressed = instruction[1] != &"key_up"
				if instruction[1] != &"key":
					aim_keys[key.physical_keycode] = key.pressed
				arena._handle_gameplay_input(key, true)
			&"confirm":
				var click := InputEventMouseButton.new()
				click.button_index = MOUSE_BUTTON_LEFT
				click.pressed = true
				arena._handle_gameplay_input(click, true)
			&"aim":
				aim_point = instruction[2]
			&"shift_enemy_line":
				enemy_line_shifts += 1
				var shift: Vector3 = instruction[2]
				for enemy: Unit in arena.enemies:
					if not enemy.mounted_pose:
						enemy.position += shift
			&"aim_status":
				var point: Vector3 = instruction[2]
				var status: StringName = instruction[3]
				var center: Vector3 = arena.regiment.free_center()
				var index := int(instruction[4]) - 1 if instruction.size() > 4 else 1
				var limits: Dictionary = arena.regiment.definition.skills[index].params.target
				var area_target: bool = limits.get("shape") == &"rect"
				var closest := INF
				aim_point = Vector3.INF
				for unit: Unit in arena.enemies:
					var position := unit.position.slide(Vector3.UP)
					var range_m := position.distance_to(center.slide(Vector3.UP))
					var distance := position.distance_squared_to(point)
					if unit.health > 0 and unit.statuses.has(status) and distance < closest \
							and range_m >= float(limits.min_range) and range_m <= float(limits.max_range):
						closest = distance
						aim_point = position
				if area_target and aim_point != Vector3.INF:
					var offset := aim_point - center
					var forward := offset.normalized() if offset.length_squared() > 0.01 else Vector3.FORWARD
					aim_point += forward * 0.10
				if not is_finite(closest):
					var failure := "Showcase could not lock status %s near %s at %.3f s" % [status, point, at]
					anchor_failures.append(failure)
					print(failure)
			&"defer_auto_fire":
				if ranged:
					var reference: float = arena.clock if anchored else 0.0
					ranged.auto_fire_not_before = maxf(ranged.auto_fire_not_before, reference + float(instruction[2]))
			&"place":
				arena._commit_formation(formation.shape, instruction[2], formation.heading, true, false)
			&"arrows":
				if mounted:
					for rider: Unit in arena.allies:
						var heading := rider.basis.z
						var source := rider.position + heading * 10.0 + Vector3.UP * 1.4
						mounted.projectiles.fire(source, -heading, &"normal", -1, 7, 13.0)

			&"runner":
				var runner: Unit = arena.enemies[instruction[2]]
				runner.position = instruction[3]
				runner.rotation.y = 0.0
				runner.ai_ready_at = arena.clock
				runner.ai_delay = 0.0
		input_index += 1
	# 抓帧遇到渲染长帧时，以物理刻接续同一个按键入口，直到记录到指定角度。
	if _turn_capture_pending() and bool(aim_keys.get(KEY_D, false)) and not _turn_capture_angle_ready():
		_stepping_turn_capture = true
		arena._update_aim_steering(Harness.DT)
		_stepping_turn_capture = false


func _turn_capture_pending() -> bool:
	if capture_index >= plan.captures.size():
		return false
	var capture: Array = plan.captures[capture_index]
	return capture.size() > 2 and capture[2] == &"aim_turning"


func _turn_capture_angle_ready() -> bool:
	var degrees := rad_to_deg(float(arena.ground_target._rotation))
	return degrees >= 40.0 and degrees <= 50.0 and absf(degrees - roundf(degrees / 15.0) * 15.0) >= 2.0


func _present_rider(rider: Unit, pony: Horse) -> void:
	pony.transform = Transform3D(Basis(Vector3.UP, rider.rotation.y), rider.position)
	rider.pose_driver.mounted(rider, pony, DISPLAY_RIDER, 0.0)


func present(at: float) -> void:
	for rider: Unit in riders:
		_present_rider(rider, riders[rider])
	if finished or capturing:
		return
	if capture_index < plan.captures.size():
		var capture: Array = plan.captures[capture_index]
		if at >= float(capture[0]) and _ready(capture):
			capturing = true
			_capture.call_deferred(capture[1])
		elif at >= float(plan.duration):
			finished = true
			_write_events()
			arena._fail("Showcase missed capture " + String(capture[1]))
	elif at >= float(plan.duration):
		finished = true
		_finish.call_deferred()


func _ready(capture: Array) -> bool:
	if capture.size() < 3:
		return true
	var condition: StringName = capture[2]
	match condition:
		&"skill_phase_recent":
			return arena.regiment.phase == capture[3] and float(arena.regiment.phase_age) <= float(capture[4])
		&"status_rect":
			return arena.ground_target.active and arena.ground_target.shape == &"rect" \
				and arena.aim_view > 0.90 and not arena.ground_target.highlighted.is_empty()
		&"roll_window":
			return arena.allies.any(func(unit: Unit) -> bool: return unit.dodge_arrow_total >= 0.0)
		&"melee_event", &"melee_origin":
			return _melee_event_ready(capture)
		&"echelon_arrived":
			return formation.shape == Formation.Shape.ECHELON and formation.state == Formation.State.HOLD
		&"skirmish_arrived":
			return formation.shape == Formation.Shape.SKIRMISH and formation.state == Formation.State.HOLD
		&"unrotated_rect":
			return arena.ground_target.active and arena.ground_target.shape == &"rect" \
				and arena.aim_view > 0.9 and is_zero_approx(float(arena.ground_target._rotation))
		&"locked_unprimed":
			var target: Unit = arena.ground_target.locked_unit
			return arena.ground_target.active and arena.aim_view > 0.9 and is_instance_valid(target) \
				and target.statuses.has(&"burning") and not _locked_primed() and arena.ground_target.chain_preview.is_empty()
		&"saddle_slash":
			return mounted != null and mounted.slash_events.any(func(event: Dictionary) -> bool: return event.kind == &"saddle_slash")
		&"free_raid":
			return mounted != null and formation.state == Formation.State.FREE and mounted.mean_speed() > 3.0

		&"aiming":
			return arena.ground_target.active and arena.aim_view > 0.9
		&"aim_rotated":
			var rotation_age := _rotation_age()
			return arena.ground_target.active and arena.aim_view > 0.9 and rotation_age >= 0.0 and rotation_age <= 0.08
		&"aim_turning":
			return arena.ground_target.active and arena.aim_view > 0.9 and bool(aim_keys.get(KEY_D, false)) \
				and _turn_capture_angle_ready()
		&"ordinary_volley":
			var stats := _normal_stats()
			return int(stats.shooters) >= 2 and float(stats.span) >= 0.10 and _flying() > 0
		&"shot_block_recent", &"shot_break_recent":
			blocked_capture = _recent_block_capture(condition == &"shot_break_recent")
			return not blocked_capture.is_empty()
		&"ordinary_stagger":
			var stats := _normal_stats()
			var age := float(arena.clock) - first_normal_at
			var kind: StringName = capture[3]
			var bands := _arc_bands(kind)
			var burning := _showcase_burn_rings()
			var readable := _readable_rings(burning)
			capture_diagnostics.ordinary_stagger = {"age": age, "bands": bands, "stats": stats,
				"burning": _status_count(&"burning"), "readable_at_20_22_m": readable, "rings": burning}
			return age >= 0.90 and age <= 12.0 and int(stats.shooters) >= 3 and float(stats.span) >= 0.10 \
				and not arena.ground_target.active and _status_count(&"fuse_primed") == 0 \
				and _status_count(&"burning") >= 3 and readable >= 3 \
				and bands.all(func(count: int) -> bool: return count > 0)
		&"hazard_fear":
			return _fear_age() >= 0.0 and _fear_age() <= 0.45 and _slow_count() > 0 \
				and arena.combat_fx.fear_overlay_draw_count > 0
		&"locked_primed":
			return arena.ground_target.active and arena.ground_target.shape == &"unit_lock" \
				and _locked_primed() and arena.ground_target.chain_preview.size() >= 2 and arena.aim_view > 0.9 \
				and _readable_lock(arena.combat_fx.mark_extents_px)
		&"detonation":
			var age := _first_burst_age()
			return age >= 0.10 and age <= 0.20 and _visible_hops() > 0
		&"detonation_combo":
			var age := _second_burst_age()
			return age >= 0.08 and age <= 0.14 and not _active_hazard().is_empty() and _stagger_count() >= 3
		&"in_flight":
			return _flying(capture[3] if capture.size() > 3 else &"") > 0
		&"rising":
			return _on_arc(capture[3], true) > 0
		&"falling":
			return _on_arc(capture[3], false) > 0
		&"aftermath":
			return _recent_ground_impacts(capture[3]) >= 12 and _staggered_hits(capture[3]) > 0 \
				and arena.enemies.any(func(enemy: Unit) -> bool: return enemy.statuses.has(&"slowed"))
		&"hazard_igniting":
			var age := _hazard_age()
			return age >= 0.10 and age < 0.22
		&"hazard_active":
			var age := _hazard_age()
			var kind: StringName = capture[3]
			var launched := int(launch_totals.get(kind, 0))
			return age >= 0.4 and age <= 1.0 and launched == int(capture[4]) \
				and _hazard_ground_points(kind).size() == launched and not arena.ground_target.active \
				and _status_count(&"fuse_primed") >= 3 and arena.combat_fx.fuse_overlay_draw_count >= 3
		&"hazard_fading":
			var age := _hazard_age()
			return age >= 6.76 and age <= 6.88
		&"hazard_expired":
			return ranged != null and ranged.projectiles.hazards.active_zones.is_empty() \
				and _status_count(&"fuse_primed") == 0 \
				and ranged.projectiles.hazards.events.any(func(event: Dictionary) -> bool: return event.effect == &"zone_expired")
		&"chain_burst_recent":
			var age := _first_burst_age()
			return age >= 0.15 and age <= 0.21 and _visible_hops() > 0
		&"grounded":
			return _grounded_in_zone() >= 4
		&"staggered_hit":
			return _staggered_hits(capture[3]) > 0
		&"magazine":
			return arena.regiment.phase == &"reloading" and _magazine() > 0.7
		&"pinned":
			return arena.enemies.any(func(enemy: Unit) -> bool: return enemy.is_pinned() \
				and CombatControl.is_stagger(enemy.control_state))
		_:
			return arena.regiment.phase == condition


func _flying(kind := &"") -> int:
	if not ranged:
		return 0
	return ranged.projectiles.arrows.filter(
		func(arrow) -> bool: return arrow.alive and (kind == &"" or arrow.kind == kind)).size()


func _rotation_age() -> float:
	return float(arena.ground_target.age) - float(arena.ground_target.rotation_changed_at)


func _active_hazard() -> Dictionary:
	if ranged and not ranged.projectiles.hazards.active_zones.is_empty():
		return ranged.projectiles.hazards.active_zones.front()
	return {}


func _hazard_age() -> float:
	var zone := _active_hazard()
	return float(arena.clock) - float(zone.born) if not zone.is_empty() else -1.0


func _hazard_ground_points(kind: StringName) -> Array:
	var points := []
	var zone := _active_hazard()
	if zone.is_empty():
		return points
	for event: Dictionary in ranged.projectiles.expire_events:
		var at: Vector3 = event.position
		if event.kind == kind and event.reason == &"ground" and float(event.time) >= float(zone.born) \
				and GroundTarget.contains(zone, at):
			points.append([snappedf(at.x, 0.001), snappedf(at.y, 0.001), snappedf(at.z, 0.001)])
	return points


func _first_burst_age() -> float:
	if ranged:
		for event: Dictionary in ranged.projectiles.impact_effect_events:
			if event.effect == &"chain_burst" and int(event.depth) == 0:
				return float(arena.clock) - float(event.time)
	return -1.0


func _visible_hops() -> int:
	var count := 0
	if ranged:
		var at := float(arena.clock)
		for i in ranged.projectiles.delayed_count:
			var hop: Dictionary = ranged.projectiles.delayed_bursts[i]
			if at - float(hop.born) >= 0.10 and at < float(hop.due):
				count += 1
	return count


func _on_arc(kind: StringName, rising: bool) -> int:
	if not ranged:
		return 0
	return ranged.projectiles.arrows.filter(func(arrow) -> bool:
		return arrow.alive and arrow.kind == kind and (arrow.velocity.y > 0.0 if rising else arrow.velocity.y < 0.0)
	).size()


func _recent_ground_impacts(kind: StringName) -> int:
	if not ranged or ranged.zone.is_empty():
		return 0
	return ranged.projectiles.expire_events.filter(func(event: Dictionary) -> bool:
		return event.kind == kind and event.reason == &"ground" and GroundTarget.contains(ranged.zone, event.position)
	).size()


func _staggered_hits(kind: StringName) -> int:
	if not ranged:
		return 0
	return ranged.projectiles.hit_events.filter(func(event: Dictionary) -> bool:
		return event.kind == kind and not event.blocked and event.target.control_state == CombatControl.State.STAGGER
	).size()


func _grounded_in_zone() -> int:
	return _ground_points().size()


func _ground_points() -> Array:
	var points := []
	if not ranged or ranged.zone.is_empty():
		return points
	for contact in ranged.projectiles.ground_contacts:
		var at := contact.origin + contact.basis.z * 0.25
		if GroundTarget.contains(ranged.zone, at):
			points.append([snappedf(at.x, 0.001), snappedf(at.y, 0.001), snappedf(at.z, 0.001)])
	return points


func _magazine() -> float:
	var lift := 0.0
	for soldier: Unit in arena.allies:
		lift = maxf(lift, soldier.magazine_out)
	return lift


func _capture(name: String) -> void:
	var capture: Array = plan.captures[capture_index]
	var tracks_hazard_impacts: bool = capture.size() > 3 and capture[2] in [&"hazard_igniting", &"hazard_active"]
	var ground_points := _hazard_ground_points(capture[3]) if tracks_hazard_impacts else _ground_points()
	var snapshot := {
		"file": name + ".png", "s": snappedf(arena.raw_clock, 0.001),
		"formation": Formation.SHAPE_LABELS[formation.shape], "formation_state": Formation.State.keys()[formation.state],
		"skill_id": arena.regiment.skill_id, "phase": arena.regiment.phase, "aiming": arena.ground_target.active,
		"aim_view": arena.aim_view, "condition": capture[2] if capture.size() > 2 else &"time",
		"arrows_in_flight": _flying(), "grounded_in_zone": ground_points.size(), "magazine_out": _magazine(),
		"ground_points": ground_points,
		"active_zones": ranged.projectiles.hazards.active_zones.size() if ranged else 0,
		"chain_hops": _visible_hops(),
		"pinned_enemies": arena.enemies.filter(func(enemy: Unit) -> bool: return enemy.is_pinned()).size(),
		"slowed_enemies": _slow_count(), "frightened_enemies": _status_count(&"frightened"),
		"burning_enemies": _status_count(&"burning"), "staggered_enemies": _stagger_count(),
		"normal_fire": _normal_stats(), "preview_recipients": arena.ground_target.chain_preview.size(),
		"rotation_deg": rad_to_deg(float(arena.ground_target._rotation)), "d_held": aim_keys.get(KEY_D, false),
		"ammo": arena.regiment.ammo, "primed_enemies": _status_count(&"fuse_primed"),
		"locked_primed": _locked_primed(),
	}
	if capture.size() > 2 and capture[2] in [&"melee_event", &"melee_origin"]:
		snapshot.melee_feedback = melee_capture.duplicate()
	if capture[2] in [&"shot_block_recent", &"shot_break_recent"]:
		snapshot.shot_feedback = blocked_capture.duplicate()
		snapshot.shot_feedback.erase("geometry")
	if not riders.is_empty():
		snapshot.enemy_mounts = riders.size()
		if _fear_age() >= 0.0:
			snapshot.fear_age_s = _fear_age()
	if _second_burst_age() >= 0.0:
		snapshot.second_burst_age_s = _second_burst_age()
	if mounted:
		snapshot.mounts = mounted.mounts.size()
		snapshot.speed_mps = mounted.mean_speed()
		snapshot.slashes = mounted.slash_total
		snapshot.impacts = mounted.impact_total
		snapshot.deflected = mounted.projectiles.hit_events.filter(func(event: Dictionary) -> bool: return event.deflected).size()

	var zone: Dictionary = arena.ground_target.selection() if arena.ground_target.active else arena.regiment.zone
	var hazard := _active_hazard()
	if not hazard.is_empty():
		snapshot.hazard_age_s = snappedf(_hazard_age(), 0.001)
		if zone.is_empty():
			zone = hazard
	if snapshot.aiming and is_finite(_rotation_age()):
		snapshot.rotation_age_s = snappedf(_rotation_age(), 0.001)
	var burst_age := _first_burst_age()
	if burst_age >= 0.0:
		snapshot.first_burst_age_s = snappedf(burst_age, 0.001)
	if capture.size() > 3 and capture[2] != &"aim_turning":
		snapshot.projectile_kind = capture[3]
		if capture[2] == &"ordinary_stagger":
			snapshot.arc_bands = _arc_bands(capture[3])
		snapshot.matching_arrows_in_flight = _flying(capture[3])
		snapshot.matching_arrows_rising = _on_arc(capture[3], true)
		snapshot.matching_arrows_falling = _on_arc(capture[3], false)
		snapshot.matching_recent_ground_impacts = ground_points.size() if tracks_hazard_impacts else _recent_ground_impacts(capture[3])
		snapshot.matching_stagger_hits = _staggered_hits(capture[3])
	if not zone.is_empty():
		var center: Vector3 = zone.center
		var heading: Vector3 = zone.heading
		snapshot.zone_shape = zone.shape
		snapshot.zone_center = [center.x, center.y, center.z]
		snapshot.zone_heading = [heading.x, heading.y, heading.z]
		snapshot.zone_size = [zone.size.x, zone.size.y]
	await RenderingServer.frame_post_draw
	snapshot.fear_overlay_draws = arena.combat_fx.fear_overlay_draw_count
	snapshot.overlay_draws = arena.combat_fx.overlay_draw_count
	snapshot.fuse_overlay_draws = arena.combat_fx.fuse_overlay_draw_count
	var viewport := arena.get_viewport() as Viewport
	var size := viewport.get_visible_rect().size
	snapshot.viewport_px = [size.x, size.y]
	snapshot.mark_extents_px = _measure_marks(capture)
	# The overlay may have advanced between the ready check and the rendered frame.
	if capture[2] == &"locked_primed" and not _readable_lock(snapshot.mark_extents_px):
		capturing = false
		return
	if capture[2] == &"ordinary_stagger" and _readable_rings(snapshot.mark_extents_px.get("burn_rings", [])) < 3:
		capturing = false
		return
	if not _readable_melee_frame(snapshot):
		capturing = false
		return
	var image := viewport.get_texture().get_image()
	if snapshot.has("shot_feedback"):
		var geometry: Dictionary = blocked_capture.geometry
		var camera: Camera3D = arena.stage.camera
		var contrast := CombatFx.shot_mark_contrast(camera, image, geometry.at, geometry.broken, geometry.age)
		snapshot.shot_feedback.contrast = contrast
		capture_diagnostics[name] = snapshot.shot_feedback
		if not bool(contrast.get("passed", false)):
			capturing = false
			return
	if image.save_png(output.path_join(name + ".png")) != OK:
		arena._fail("Cannot save screenshot " + name)
		return
	frames.append(snapshot)
	capture_times[name] = float(arena.raw_clock)
	print("CAPTURED ", JSON.stringify(snapshot))
	if capture.size() > 3 and capture[2] == &"aim_turning":
		var key := InputEventKey.new()
		key.physical_keycode = capture[3]
		key.pressed = false
		aim_keys[key.physical_keycode] = false
		arena._handle_gameplay_input(key, true)
	capture_index += 1
	capturing = false


func _locked_primed() -> bool:
	var unit: Unit = arena.ground_target.locked_unit
	return is_instance_valid(unit) and unit.statuses.has(&"fuse_primed")


func _measure_marks(capture: Array) -> Dictionary:
	var fx: CombatFx = arena.combat_fx
	var marks := fx.mark_extents_px.duplicate(true)
	if capture.size() > 2 and capture[2] == &"ordinary_stagger":
		marks["burn_rings"] = _showcase_burn_rings()
	return marks


func _recent_block_capture(broken: bool) -> Dictionary:
	if not ranged or arena.ground_target.active:
		return {}
	var camera: Camera3D = arena.stage.camera
	var fx: CombatFx = arena.combat_fx
	var events: Array[Dictionary] = ranged.projectiles.hit_events
	for i in range(events.size() - 1, -1, -1):
		var event: Dictionary = events[i]
		var ticks := roundi((float(arena.clock) - float(event.time)) / Harness.DT)
		if ticks > (8 if broken else 4):
			break
		if ticks < (4 if broken else 1) or event.block_reaction != (&"break" if broken else &"block"):
			continue
		var target: Unit = event.target
		if target.health <= 0 or not camera.is_position_in_frustum(target.position + Vector3.UP * 0.65) \
				or target.health != int(event.hp_before):
			continue
		var strip: Dictionary = arena.hud.overhead.shot_strip_draws.get(target, {})
		var geometry := fx.shot_mark_geometry(event)
		if geometry.is_empty():
			continue
		var extents := CombatFx.shot_mark_extents(camera, geometry.at, broken, geometry.age)
		var pixels: float = extents.pixels
		var depth: float = extents.depth_m
		var minimum := 26.0 if depth <= 22.0 else (20.0 if depth <= 28.25 else 18.0)
		var valid := target.shot_shield_broken() and target.control_state == CombatControl.State.STAGGER_WEAK \
			and int(strip.get("segments", 0)) == 4 if broken else \
			target.shot_guard > 0.0 and target.shot_guard < target.shot_guard_max \
			and float(strip.get("flash", 0.0)) > 0.0
		if valid and pixels >= minimum:
			return {"age_ticks": ticks, "enemy": arena.enemies.find(target), "pixels": pixels,
				"depth_m": depth, "minimum_px": minimum, "geometry": geometry,
				"kind": event.block_reaction, "guard_before": event.guard_before, "guard_after": event.guard_after,
				"hp": target.health, "direct_hp_loss": event.direct_hp_loss, "strip": strip}
	return {}


func _showcase_burn_rings() -> Array[Dictionary]:
	var camera: Camera3D = arena.stage.camera
	var fx: CombatFx = arena.combat_fx
	var rings: Array[Dictionary] = []
	for unit: Unit in arena.enemies:
		if unit.health > 0 and unit.statuses.has(&"burning") and camera.is_position_in_frustum(unit.position):
			var ring := fx.burn_mark_extents(camera, unit)
			ring.enemy = arena.enemies.find(unit)
			ring.camera_distance = camera.global_position.distance_to(unit.position)
			ring.after_guard_break = unit.shot_break_reaction_total > 0
			rings.append(ring)
	return rings


func _readable_rings(rings: Array) -> int:
	var readable := 0
	for ring: Dictionary in rings:
		if ring.after_guard_break and ring.camera_distance >= 20.0 and ring.camera_distance <= 22.0 \
				and CombatFx.readable_burn_ring(ring):
			readable += 1
	return readable


func _readable_lock(marks: Dictionary) -> bool:
	var corner: Array = marks.get("corner", [0.0, 0.0])
	var receivers: Array = marks.get("receiver_diamonds", [])
	var depths: Array = marks.get("link_depths", [])
	var strokes: Array = marks.get("link_strokes", [])
	var diameter: float = marks.get("lock_diamond", 0.0)
	if corner[0] < 44.0 or corner[1] < 32.0 or float(marks.get("corner_leg", 0.0)) < 12.0 \
			or diameter < 20.0 or receivers.size() < 2 or receivers.size() > 4 \
			or float(marks.get("corner_width_at_30m", 0.0)) < 32.0 or float(marks.get("lock_diamond_at_32m", 0.0)) < 14.0 \
			or marks.main_diamond_rgb != "ffe14d" or marks.main_core_rgb != "fff9d6" \
			or marks.duplicate_fuse_badges != 0 or marks.receiver_white_cores != 0:
		return false
	for i in receivers.size():
		var receiver: float = receivers[i]
		if receiver < 10.0 or receiver > 12.0 or pow(diameter / receiver, 2.0) < 3.0 - 0.000001 \
				or int(strokes[i]) != 3 - int(depths[i]):
			return false
	return true


func _readable_marks() -> bool:
	for frame: Dictionary in frames:
		var marks: Dictionary = frame.mark_extents_px
		if frame.condition == &"locked_primed" and not _readable_lock(marks):
			return false
		if frame.condition == &"ordinary_stagger" and _readable_rings(marks.get("burn_rings", [])) < 3:
			return false
		if frame.condition == &"ordinary_stagger" and enemy_line_shifts != 0:
			return false
		if frame.has("shot_feedback") and not bool(frame.shot_feedback.contrast.get("passed", false)):
			return false
		if not _readable_melee_frame(frame):
			return false
	return anchor_failures.is_empty()


func _readable_melee_frame(frame: Dictionary) -> bool:
	var marks: Dictionary = frame.mark_extents_px
	if frame.condition == &"status_rect":
		var arrows: Array = marks.get("roll_arrows", [])
		var highlights: Array = marks.get("roll_highlights", [])
		return arrows.size() == 3 and arrows.all(func(arrow: Dictionary) -> bool: return float(arrow.width_px) >= 28.0) \
			and highlights.any(func(highlight: Dictionary) -> bool: return float(highlight.diameter_px) >= 20.0)
	if not frame.has("melee_feedback"):
		return true
	var event: Dictionary = frame.melee_feedback
	var contacts: Dictionary = marks.get("melee_contacts", {})
	var contact: Dictionary = contacts.get(str(event.seq), {})
	match event.kind:
		&"block":
			return float(contact.get("width_px", 0.0)) >= 22.0
		&"break":
			return float(contact.get("width_px", 0.0)) >= 28.0
		&"parry":
			var heads: Dictionary = marks.get("off_balance_heads", {})
			return float(contact.get("width_px", 0.0)) >= 26.0 and bool(contact.get("white_flash", false)) \
				and heads.has(str(event.attacker))
	if event.origin == &"chase":
		return float(contact.get("width_px", 0.0)) >= 32.0 and event.has("status_source")
	return true


func _write_events() -> bool:
	var viewport := arena.get_viewport() as Viewport
	var size := viewport.get_visible_rect().size
	return Harness.write_json(output.path_join("showcase_events.json"), {
		"duration_s": arena.raw_clock, "shots": launch_totals, "captures": frames,
		"regiment": arena.regiment_definition.name, "viewport_px": [size.x, size.y],
		"anchor_failures": anchor_failures, "capture_diagnostics": capture_diagnostics,
		"enemy_line_shifts": enemy_line_shifts,
	})


func _finish() -> void:
	if not _write_events():
		arena._fail("Cannot save showcase events")
		return
	if not _readable_marks():
		arena._fail("Showcase projected marks below readability thresholds")
		return
	arena.get_tree().quit.call_deferred(0)


func _on_launch(arrow) -> void:
	launch_totals[arrow.kind] = int(launch_totals.get(arrow.kind, 0)) + 1


func _normal_fired(shooter: Unit, _target: Unit, at: float, _kind: StringName) -> void:
	first_normal_at = minf(first_normal_at, at)
	normal_shots.append({"shooter": arena.allies.find(shooter), "at": at})


func _normal_stats() -> Dictionary:
	var shooters := {}
	var first := INF
	var last := -INF
	for event: Dictionary in normal_shots:
		var at := float(event.at)
		if at >= float(arena.clock) - 1.2:
			shooters[event.shooter] = true
			first = minf(first, at)
			last = maxf(last, at)
	return {"shooters": shooters.size(), "span": last - first if not shooters.is_empty() else 0.0,
		"first_age_s": float(arena.clock) - first_normal_at if is_finite(first_normal_at) else -1.0}


func _arc_bands(kind: StringName) -> Array[int]:
	var bands: Array[int] = [0, 0, 0]
	for arrow: Projectiles.Arrow in ranged.projectiles.arrows:
		if not arrow.alive or arrow.kind != kind:
			continue
		var horizontal := arrow.velocity.slide(Vector3.UP).length()
		if arrow.velocity.y > horizontal * 0.30:
			bands[0] += 1
		elif arrow.velocity.y < -horizontal * 0.30:
			bands[2] += 1
		else:
			bands[1] += 1
	return bands


func _status_count(name: StringName) -> int:
	var count := 0
	for enemy: Unit in arena.enemies:
		count += int(enemy.health > 0 and enemy.statuses.has(name))
	return count


func _slow_count() -> int:
	var count := 0
	for enemy: Unit in arena.enemies:
		count += int(enemy.health > 0 and enemy.status_velocity(Vector3.FORWARD).length() < 0.99)
	return count


func _stagger_count() -> int:
	var count := 0
	for enemy: Unit in arena.enemies:
		count += int(CombatControl.is_stagger(enemy.control_state))
	return count


func _fear_age() -> float:
	for rider: Unit in riders:
		if rider.statuses.has(&"frightened"):
			return 2.0 - (rider.statuses.until(&"frightened") - rider.statuses.clock)
	return -1.0


func _second_burst_age() -> float:
	if ranged:
		for event: Dictionary in ranged.projectiles.impact_effect_events:
			if event.effect == &"chain_burst" and int(event.depth) == 1:
				return float(arena.clock) - float(event.time)
	return -1.0


func _melee_event_ready(capture: Array) -> bool:
	melee_capture.clear()
	var camera: Camera3D = arena.stage.camera
	var view := camera.get_viewport().get_visible_rect().grow(-30.0)
	var filter: Dictionary = capture[6] if capture.size() > 6 else {}
	for event: Dictionary in arena.melee_events:
		var age := float(arena.clock) - float(event.time)
		if age < float(capture[4]) or age > float(capture[5]):
			continue
		var field: String = "kind" if capture[2] == &"melee_event" else "origin"
		if event.get(field) != capture[3] or camera.is_position_behind(event.position) \
				or not view.has_point(camera.unproject_position(event.position)):
			continue
		var defender: Unit = event.defender
		var attacker: Unit = event.attacker
		if not _matches_melee_filter(event, attacker, defender, filter):
			continue
		if event.kind == &"parry" and int(attacker.statuses.param(&"off_balance", &"seq", 0)) != int(event.seq):
			continue
		var status_source: Dictionary = {}
		if event.origin == &"chase":
			for previous: Dictionary in arena.melee_events:
				if int(previous.seq) == int(event.status_seq) and previous.kind == &"parry" and previous.attacker == defender:
					status_source = {"seq": previous.seq, "target": arena.units.find(defender), "time_s": previous.time}
					break
			if status_source.is_empty():
				continue
		var width: float = arena.combat_fx.melee_mark_sizes.get(event.seq, 0.0)
		if event.kind in [&"block", &"break", &"parry"] and width < 20.0:
			continue
		melee_capture = {"seq": event.seq, "status_seq": event.status_seq, "age_s": age, "kind": event.kind,
			"origin": event.origin, "width_px": width, "blocked": event.blocked, "hp_loss": event.hp_loss,
			"guard_before": event.guard_before, "guard_after": event.guard_after,
			"defender": arena.units.find(defender), "attacker": arena.units.find(attacker),
			"attacker_team": attacker.team, "defender_team": defender.team,
			"attacker_profile": attacker.kind, "defender_profile": defender.kind,
			"defender_has_guard_ai": defender.guard_ai,
			"camera_to_contact_m": camera.global_position.distance_to(event.position),
			"unit_gap_m": attacker.position.slide(Vector3.UP).distance_to(defender.position.slide(Vector3.UP))}
		if not status_source.is_empty():
			melee_capture.status_source = status_source
		return true
	return false


func _matches_melee_filter(event: Dictionary, attacker: Unit, defender: Unit, filter: Dictionary) -> bool:
	return attacker.team == int(filter.get("attacker_team", attacker.team)) \
		and defender.team == int(filter.get("defender_team", defender.team)) \
		and defender.guard_ai == bool(filter.get("defender_has_guard_ai", defender.guard_ai)) \
		and event.origin == filter.get("origin", event.origin) \
		and float(event.guard_before) >= float(filter.get("min_guard_before", -INF))
