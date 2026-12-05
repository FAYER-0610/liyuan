extends "res://scripts/tests/harness.gd"

const UnitData = preload("res://scripts/data/units.gd")
const Mounted = preload("res://scripts/regiments/mounted_regiment.gd")
const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const Projectiles = preload("res://scripts/systems/projectiles.gd")
const CombatControl = preload("res://scripts/control.gd")
const SaddleHide = preload("res://scripts/skills/saddle_hide.gd")
const CurvedSweep = preload("res://scripts/skills/curved_sweep.gd")

const START := Vector3(0.0, 0.0, 9.0)

var regiment: Mounted
var saddle: SaddleHide
var sweep: CurvedSweep
var rider: Unit
var wing: Unit
var soft: Unit
var spear: Unit
var state: Dictionary
var pose_min := INF
var pose_body_gap := INF
var pose_samples := {}
var pose_stage_gap := {}
var _roster_count := 0


func run(host: Node3D, output: String) -> int:
	arena = host
	formation = host.formation
	regiment = host.regiment
	saddle = regiment.skill(&"saddle_hide")
	sweep = regiment.skill(&"curved_sweep")
	rider = host.allies[0]
	wing = host.allies[1]
	state = regiment.rider_states[rider]
	_roster_count = host.enemies.size()
	soft = host.spawn("crossbow", Vector3.ZERO, 1000, 0.0)
	spear = host.spawn("shield_spear", Vector3.ZERO, 1000, 0.0)
	for enemy in [soft, spear]:
		enemy.team = -1
		arena.enemies.append(enemy)
	arena.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var rocks: Array[Vector3] = host.stage.obstacles.duplicate()
	host.stage.obstacles.clear()
	_roster()
	_formations()
	_normal_and_ram()
	_saddle_hide()
	_sweep_target()
	_sweep_hold()
	_sweep_exec()
	_free_ai()
	_poses()
	_architecture()
	host.stage.obstacles.assign(rocks)
	if _failures().is_empty() and DisplayServer.get_name() != "headless":
		await _performance()
	else:
		_check("rendered performance benchmark ran", false)
	var failed := _failures()
	if not write_json(output, {"physics_fps": 60, "checks": checks, "measurements": rows}):
		push_error("Cannot write mounted validation JSON: " + output)
		return 1
	if not failed.is_empty():
		push_error("Mounted validation failed: " + JSON.stringify(failed))
		for name: String in rows:
			print("MEASURED light_cav_", name, ": ", JSON.stringify(rows[name]))
		return 1
	for name: String in rows:
		print("VALIDATED light_cav_", name, ": ", JSON.stringify(rows[name]))
	return 0


func _reset(count := 1) -> void:
	for skill in [saddle, sweep]:
		for unit: Unit in arena.allies:
			skill.mounted_interrupt(unit, regiment.rider_states[unit])
		skill.finish()
		skill.remaining = 0.0
	regiment.zone.clear()
	regiment.projectiles.clear()
	regiment.slash_events.clear()
	regiment.impact_events.clear()
	arena.requests.clear()
	arena.ground_target.cancel()
	arena.hitstop = 0.0
	arena.buffered_action = ""
	arena.yaw = 0.0
	arena.zoom_offset = 0.0
	arena.pitch_offset = 0.0
	arena.aim_view = 0.0
	_clean(arena.hero, 1000)
	arena.hero.position = Vector3(0, 0, -14)
	arena.hero.rotation.y = PI
	arena.prior_position = arena.hero.position
	arena.ground_velocity = Vector3.ZERO
	arena.follow_speed = 0.0
	for enemy: Unit in arena.enemies:
		_clean(enemy, 0)
		enemy.elapsed = Unit.DEATH_DURATION
		enemy.ai_ready_at = INF
	for i in arena.allies.size():
		var unit: Unit = arena.allies[i]
		_clean(unit, unit.max_health if i < count else 0)
		unit.position = START + Vector3((i % 4) * 1.8, 0.0, floorf(i / 4.0) * 2.6)
		unit.rotation.y = PI
		unit.ai_target = null
		unit.strike = false
		var data: Dictionary = regiment.rider_states[unit]
		_speed(unit, 0.0)
		data.skill_phase = &""
		data.slash_age = -1.0
		data.mounted_slash_age = -1.0
		data.hide_weight = 0.0
		data.sweeping = false
		data.attack_at = -INF
		data.ram_targets.clear()
		data.coast_until = -INF
		data.turn_rate = 0.0
		data.defend_at = -INF
		data.ai_phase = &"APPROACH"
		data.scan_at = -INF
		data.stuck_age = 0.0
		data.escaping = false
		regiment.mounts[unit].visible = unit.health > 0
		if unit.health == 0:
			unit.elapsed = Unit.DEATH_DURATION
	formation.set_unformed(Formation.State.FOLLOW)
	formation.cancel_input()
	formation.update_roster()
	formation.follow_at = arena.hero.position
	formation.follow_basis = arena.hero.basis


func _clean(unit: Unit, hp: int) -> void:
	super._clean(unit, hp)
	unit.control_push = Vector3.ZERO
	unit.push_duration = 0.0
	unit.push_elapsed = 0.0


func _speed(unit: Unit, value: float) -> void:
	var data: Dictionary = regiment.rider_states[unit]
	data.speed = value
	data.drive_speed = value
	data.actual_speed = value
	unit.move_speed = value


func _step(frames := 1) -> void:
	for i in frames:
		arena._physics_process(DT)
		regiment.present()
		_observe_poses()


func _moving(shape := Formation.Shape.SKIRMISH) -> void:
	formation.order(shape, Vector3(0, 0, -16), NORTH, arena.raw_clock)


func _roster() -> void:
	var mounts_ready: bool = regiment.mounts.size() == 16 and arena.allies.size() == 16
	for unit: Unit in arena.allies:
		var horse = regiment.mounts[unit]
		mounts_ready = mounts_ready and unit.kind == "light_cav" and unit.health == 130 and unit.guard_max == 0.0 \
			and unit.shot_guard == 0.0 and unit.mount == horse and horse.visible and horse.knees.size() == 4 \
			and is_equal_approx(horse.capsule_radius, 0.40) and is_equal_approx(horse.capsule_front, 0.66) \
			and is_equal_approx(horse.capsule_back, 0.42) and horse.get_child(0).scene_file_path == "res://assets/steppe_pony.glb"
	_check("16 live imported riders and mounts, 130 HP, zero guards, configured capsules and 64 IK legs", mounts_ready)
	_reset()
	var top := 0.0
	for i in 70:
		_step()
		top = maxf(top, state.actual_speed)
	_reset()
	_moving()
	var charge := 0.0
	for i in 85:
		_step()
		charge = maxf(charge, state.actual_speed)
	var turn := [rad_to_deg(regiment.max_turn_rate(2.5)), rad_to_deg(regiment.max_turn_rate(6.6)), rad_to_deg(regiment.max_turn_rate(8.4))]
	_check("follow and march reach 6.6 and 8.4 m/s, with 180/120/95°/s turn limits",
		_near(top, 6.6, 0.02) and _near(charge, 8.4, 0.02) and _near(turn[0], 180.0) and _near(turn[1], 120.0) and _near(turn[2], 95.0))
	_reset()
	_speed(rider, 8.4)
	formation.order(Formation.Shape.SKIRMISH, START - NORTH * 7.0, NORTH, arena.raw_clock)
	var reverse_min := INF
	var reverse_turn := 0.0
	for i in 45:
		_step()
		reverse_min = minf(reverse_min, state.speed)
		reverse_turn += absf(state.turn_rate) * DT
	_check("a 180° order brakes smoothly and turns through an arc", reverse_min <= 3.0 and reverse_min > 0.1 and reverse_turn > 1.0)
	rows.roster = {"troops": regiment.mounts.size(), "ik_legs": regiment.mounts.size() * 4, "hp": rider.max_health,
		"guard": rider.guard_max, "run_mps": top, "charge_mps": charge, "turn_deg_s": turn,
		"reverse_min_mps": reverse_min, "reverse_turn_deg": rad_to_deg(reverse_turn)}


func _formations() -> void:
	_reset(16)
	_key(KEY_F1)
	_step()
	var wedge := _grid()
	_key(KEY_F2)
	_step()
	var skirmish := _grid()
	var area := formation.area_damage_multiplier
	var order := formation.order_number
	_key(KEY_F3)
	_step()
	var f3_ignored := formation.order_number == order
	_key(KEY_X)
	_key(KEY_X, false)
	_step()
	_key(KEY_X)
	_key(KEY_X, false)
	_step()
	var x_cycle := formation.shape == Formation.Shape.CHARGE_WEDGE
	var choices := 0
	for item: PanelContainer in formation._hud._choices:
		choices += int(item.visible)
	var short := _acceleration_time(Formation.Shape.CHARGE_WEDGE)
	var normal := _acceleration_time(Formation.Shape.SKIRMISH)
	var reduction := 1.0 - short / normal
	var preview_sync := _check_preview_no_stale_flash()
	_check("formation geometry, scatter multiplier, F3, double X, two HUD choices, wedge acceleration and synced X preview",
		wedge.widths == [1, 3, 5, 7] and _near(wedge.spacing, 1.5) and _near(wedge.depth, 2.6)
		and skirmish.widths == [4, 4, 4, 4] and _near(skirmish.spacing, 2.8) and _near(skirmish.depth, 2.8)
		and _near(skirmish.shift, 1.4) and _near(area, 0.60) and f3_ignored and x_cycle and choices == 2
		and _near(reduction, 0.15, 0.025) and preview_sync)
	rows.formations = {"wedge": wedge, "skirmish": skirmish, "area_damage_multiplier": area,
		"f3_ignored": f3_ignored, "double_x_wedge": x_cycle, "hud_choices": choices,
		"wedge_accel_s": short, "skirmish_accel_s": normal, "accel_reduction": reduction,
		"preview_no_stale_flash": preview_sync}


func _check_preview_no_stale_flash() -> bool:
	_reset(16)
	arena.regiment_fx.markers.clear()
	arena.regiment_fx.arcs.clear()
	arena.regiment_fx.stars.clear()
	arena.regiment_fx.slashes.clear()
	arena.regiment_fx.stamp.clear()
	arena.regiment_fx.present()
	var ok := true
	for sample in [[Vector3(8.0, 0.0, 4.0), -0.6, Vector3(-12.0, 0.0, 2.0), 1.0],
			[Vector3(-8.0, 0.0, 4.0), 0.6, Vector3(12.0, 0.0, 2.0), -1.0]]:
		arena.hero.position = sample[0]
		arena.prior_position = sample[0]
		arena.camera_target = sample[0]
		arena.yaw = sample[1]
		arena._update_camera(1.0)
		formation.cancel_placement()
		formation.preview_center = sample[2]
		arena._process(DT)
		_key(KEY_X)
		_step(21)
		var geom: ImmediateMesh = arena.regiment_fx.canvas.geometry
		ok = ok and geom.get_surface_count() == 0
		arena._process(DT)
		var aabb := geom.get_aabb()
		var sign_x: float = sample[3]
		var stale_hit: bool = aabb.position.x < -1.0 if sign_x > 0.0 else aabb.end.x > 1.0
		var aimed_side: bool = formation.preview_center.x * sign_x > 8.0 \
			and (aabb.end.x > 8.0 if sign_x > 0.0 else aabb.position.x < -8.0)
		ok = ok and formation.is_advanced(arena.raw_clock) and geom.get_surface_count() > 0 \
			and aimed_side and not stale_hit
		_key(KEY_X, false)
		formation.cancel_placement()
		arena._process(DT)
		ok = ok and geom.get_surface_count() == 0
	return ok


func _grid() -> Dictionary:
	var rows_by_z := {}
	for slot: Vector3 in formation.slots:
		var z := snappedf(slot.z, 0.001)
		if not rows_by_z.has(z):
			rows_by_z[z] = []
		rows_by_z[z].append(slot.x)
	var keys := rows_by_z.keys()
	keys.sort()
	var widths := []
	for z: float in keys:
		rows_by_z[z].sort()
		widths.append(rows_by_z[z].size())
	var widest: Array = rows_by_z[keys[-1]]
	var front: Array = rows_by_z[keys[0]]
	var second: Array = rows_by_z[keys[1]]
	return {"widths": widths, "spacing": widest[1] - widest[0], "depth": keys[1] - keys[0],
		"shift": absf(front[0] - second[0])}


func _acceleration_time(shape: Formation.Shape) -> float:
	_reset()
	_moving(shape)
	var elapsed := 0.0
	while float(state.speed) < 6.6 - 0.000001 and elapsed < 2.0:
		_step()
		elapsed += DT
	return elapsed


func _normal_and_ram() -> void:
	_reset()
	_moving()
	_speed(rider, 6.6)
	_enemy_at(soft, START + Vector3(1.48, 0.0, -1.40))
	var from := rider.position
	var slash := regiment.slash_total
	_step(12)
	var slash_loss := 1000 - soft.health
	var slash_state := soft.control_state
	var motion_mps := from.distance_to(rider.position) / (DT * 12.0)
	_check("normal release deals 12 with weak stagger while the horse is moving",
		slash_loss == 12 and slash_state == CombatControl.State.STAGGER_WEAK and motion_mps > 5.5 and regiment.slash_total == slash + 1)

	var results := {}
	for shape in [Formation.Shape.SKIRMISH, Formation.Shape.CHARGE_WEDGE]:
		_reset()
		_moving(shape)
		_speed(rider, 5.50)
		state.attack_at = INF
		_enemy_at(soft, START + NORTH * 1.40)
		_step()
		var dealt := 1000 - soft.health
		var pushed := soft.control_push.length()
		_enemy_at(soft, rider.position + NORTH * 1.40)
		_step()
		var rehit := 1000 - soft.health
		results[Formation.Shape.keys()[shape]] = {"damage": dealt, "push_m": pushed, "rehit_damage": rehit}
		_check("ram damage, push and single-rider rehit window for " + Formation.Shape.keys()[shape],
			dealt == (12 if shape == Formation.Shape.CHARGE_WEDGE else 10) and _near(pushed, 0.8) and rehit == 0)
	_reset()
	_moving()
	_speed(rider, 5.31)
	state.attack_at = INF
	_enemy_at(soft, START + NORTH * 1.40)
	_step()
	var low_damage := 1000 - soft.health
	_reset()
	_moving()
	_speed(rider, 6.6)
	_enemy_at(spear, START + NORTH * 1.60)
	_step()
	var guard_spent := spear.guard_max - spear.guard_value
	var guarded_speed: float = state.speed
	var guard_push := spear.control_push.length()
	_reset()
	_moving()
	_speed(rider, 6.6)
	_enemy_at(spear, START + NORTH * 1.60)
	spear.spear_braced = true
	_step()
	var brace_damage := rider.max_health - rider.health
	var stop: float = state.speed
	_check("low speed causes no impact, shield spends guard and brace stops for 20 damage",
		low_damage == 0 and _near(guard_spent, 10.0) and guard_push < 0.001 and _near(guarded_speed, 6.6 * 0.88, 0.1)
		and brace_damage == 20 and stop == 0.0 and rider.control_state == CombatControl.State.STAGGER)
	var impact: Dictionary = regiment.impact_events[-1] if not regiment.impact_events.is_empty() else {}
	var fields: bool = impact.has_all(["position", "direction", "target", "kind", "time"]) and impact.kind == &"brace_repel"
	var impact_total := regiment.impact_total
	_clean(spear, 0)
	_step(61)
	var expired := regiment.impact_events.is_empty() and regiment.impact_total == impact_total
	_check("impact events contain the published fields, expire after one second and preserve the counter", fields and expired)
	rows.normal_and_ram = {"slash_damage": slash_loss, "slash_control": CombatControl.State.keys()[slash_state],
		"slash_motion_mps": motion_mps, "ram": results, "low_speed_damage": low_damage, "guard_spent": guard_spent,
		"guarded_speed_mps": guarded_speed, "guard_push_m": guard_push, "brace_damage": brace_damage, "brace_stop_mps": stop, "impact_events_expire": expired}


func _saddle_hide() -> void:
	_reset(2)
	_speed(rider, 6.6)
	wing.position = START - NORTH * 5.5
	_key(KEY_1)
	_step(17)
	var windup := regiment.phase == &"windup" and _near(regiment.phase_age, 17.0 / 60.0)
	_step()
	var hide_at := float(arena.clock)
	_step(20)
	var hide_speed: float = state.speed
	var hiding: bool = regiment.phase == &"hiding" and rider.statuses.has(&"saddle_hide") and state.hide_weight == 1.0
	var burst := Projectiles.Burst.new()
	var hp := rider.health
	var events := regiment.slash_total
	_projectile(&"normal", rider.basis.z, 2, burst)
	var normal_damage := hp - rider.health
	var weak_ignored := rider.control_state == CombatControl.State.NONE
	var normal_deflected := _deflections(&"normal")
	hp = rider.health
	_projectile(&"normal", rider.basis.x * float(state.hide_side))
	var exposed_damage := hp - rider.health
	hp = rider.health
	_projectile(&"rain", rider.basis.x * float(state.hide_side))
	var rain_damage := hp - rider.health
	var rain_deflected := _deflections(&"rain")
	hp = rider.health
	_projectile(&"pin", rider.basis.z)
	var low_damage := hp - rider.health
	var pin_speed: float = state.speed
	var pinned: bool = rider.is_pinned() and not rider.statuses.has(&"saddle_hide") and state.skill_phase == &"" \
		and regiment.rider_states[wing].skill_phase == &"hiding"
	_check("windup and individual arrow reduction, exposure, weak immunity, low arrow bypass, immediate pin",
		windup and hiding and _near(hide_speed, 7.5) and normal_damage == 6 and normal_deflected == 2 and weak_ignored
		and exposed_damage == 10 and rain_damage == 3 and rain_deflected == 1 and low_damage == 10 and pinned
		and _near(pin_speed, 2.4) and events == regiment.slash_total)

	_reset(2)
	wing.position = START - NORTH * 5.5
	_speed(rider, 7.2)
	_key(KEY_1)
	_step(35)
	var front := rider.basis.z
	var lateral := rider.basis.x
	_enemy_at(soft, rider.position + front * 2.45 + lateral * 1.2)
	var distance := soft.position.distance_to(rider.position)
	_step()
	var individually: bool = state.skill_phase == &"dismount_slash" \
		and regiment.rider_states[wing].skill_phase == &"hiding"
	var auto_begin := float(arena.clock) - DT
	_step(10)
	var auto_damage := 1000 - soft.health
	var auto_control := soft.control_state
	_step(4)
	var reseat: bool = state.skill_phase == &""
	var auto_time := float(arena.clock) - auto_begin
	_key(KEY_1)
	_step()
	var manual: bool = regiment.rider_states[wing].skill_phase == &"dismount_slash"
	var wait := 1
	while regiment.active_skill != null and wait < 50:
		_step()
		wait += 1
	var cooldown := saddle.remaining
	_check("at 3 m only the lead rider slashes, next press flips the rest, cooldown starts at completion",
		individually and manual and reseat and _near(auto_time, 0.25) and auto_damage == 16
		and auto_control == CombatControl.State.STAGGER and _near(cooldown, 14.0) and wait == 15)
	_reset(4)
	_speed(rider, 6.6)
	_moving()
	_enemy_at(spear, rider.position + NORTH * 1.60)
	spear.spear_braced = true
	_key(KEY_1)
	_step()
	var brace_damage := rider.max_health - rider.health
	var brace_stopped: bool = state.skill_phase == &"" and state.speed == 0.0
	_check("brace interrupts a committed saddle rider for 24 piercing damage", brace_damage == 24 and brace_stopped)
	_reset()
	_key(KEY_1)
	_step(18)
	var hiding_started := float(arena.clock)
	var total := regiment.slash_total
	var timed_out := 0.0
	while regiment.phase == &"hiding" and arena.clock - hiding_started < 5.0:
		_step()
		timed_out = float(arena.clock) - hiding_started
	_step(15)
	var timeout_free := formation.state == Formation.State.FREE
	var timeout_cooldown := saddle.remaining
	_check("saddle timeout gives a 0.25 s no-damage reseat, starts cooldown and enters V",
		_near(timed_out, 4.5) and regiment.slash_total == total and regiment.active_skill == null
		and _near(timeout_cooldown, 14.0, DT) and timeout_free)

	_reset(2)
	rider.rotation.y = 0.0
	wing.rotation.y = PI * 0.5
	wing.position = START + Vector3(2.2, 0.0, 0.0)
	_enemy_at(soft, START + Vector3(-9.0, 0.0, -4.0))
	_key(KEY_1)
	var seek_slashed := false
	for i in 180:
		_step()
		if soft.health < 1000:
			seek_slashed = true
		if seek_slashed and regiment.active_skill == null:
			break
	var direct_seek_free := formation.state == Formation.State.FREE
	var direct_seek_damage := 1000 - soft.health
	_check("direct saddle_hide acquires off-axis enemies in stage 1, slashes and enters V",
		seek_slashed and direct_seek_damage >= 16 and regiment.active_skill == null and direct_seek_free)

	_reset(4)
	formation.order(Formation.Shape.CHARGE_WEDGE, START + NORTH * 4.0, NORTH, arena.raw_clock)
	_enemy_at(soft, START + NORTH * 9.5)
	_enemy_at(spear, START + Vector3(2.2, 0.0, -9.5))
	_key(KEY_1)
	_step()
	var x_skill_frames := 1
	while regiment.active_skill != null and x_skill_frames < 220:
		_step()
		x_skill_frames += 1
	var hp_after_skill := soft.health + spear.health
	var x_entered_free := regiment.active_skill == null and formation.state == Formation.State.FREE
	var post_skill_speed := 0.0
	for i in 120:
		_step()
		post_skill_speed = maxf(post_skill_speed, regiment.mean_speed())
	var post_skill_damage := hp_after_skill - (soft.health + spear.health)
	_check("X then saddle_hide presses past X into enemies, finishes without waiting for timeout, enters V and keeps attacking",
		x_entered_free and x_skill_frames < 200 and hp_after_skill < 2000 and post_skill_speed > 3.0 and post_skill_damage > 0)

	rows.saddle_hide = {"windup_s": 18.0 * DT if windup else 0.0, "hide_mps": hide_speed, "front_arrow_hp": normal_damage,
		"exposed_arrow_hp": exposed_damage, "rain_hp": rain_damage, "deflected": normal_deflected + rain_deflected,
		"pin_hp": low_damage, "pinned_mps": pin_speed, "auto_range_m": distance, "auto_slash_s": auto_time,
		"auto_slash_hp": auto_damage, "auto_control": CombatControl.State.keys()[auto_control],
		"manual_s": wait * DT, "brace_hp": brace_damage, "timeout_s": timed_out, "timeout_cooldown_s": timeout_cooldown, "cooldown_s": cooldown,
		"began_at_s": hide_at, "direct_seek_damage": direct_seek_damage, "direct_seek_free": direct_seek_free,
		"x_then_skill_s": x_skill_frames * DT, "x_then_skill_free": x_entered_free, "post_skill_damage": post_skill_damage}


func _projectile(kind: StringName, source_direction: Vector3, count := 1, burst: Projectiles.Burst = null) -> void:
	var engine := regiment.projectiles
	var targets: Array[Unit] = [rider]
	var ranged_arc := kind == &"rain"
	var source := rider.position + source_direction * (4.0 if ranged_arc else 2.0) + Vector3.UP * 1.4
	for i in count:
		engine.fire(source, -source_direction, kind, -1, 10, 15.0, burst, rider.position if ranged_arc else Vector3.INF)
	for i in 100:
		engine.step(DT, arena.clock, targets)
		if not engine.has_flying():
			break


func _deflections(kind: StringName) -> int:
	return regiment.projectiles.hit_events.filter(func(hit: Dictionary) -> bool: return hit.kind == kind and hit.deflected).size()


func _aim(point: Vector3) -> Dictionary:
	arena.begin_ground_target(2, sweep.target_params())
	regiment.configure_ground_target(arena.ground_target)
	arena.ground_target.aim_at(point, regiment.free_center())
	return arena.ground_target.selection()


func _sweep_target() -> void:
	_reset()
	var target: GroundTarget = arena.ground_target
	var planned := _aim(Vector3(0, 0, -12.0))
	_hold_aim_key(KEY_A, 24, DT)
	var tight_left := target.curvature
	var signs: Array[float] = [signf(tight_left)]
	_hold_aim_key(KEY_D, 36, DT, func() -> void: signs.append(signf(target.curvature)))
	var gentle_right := target.curvature
	_hold_aim_key(KEY_D, 60, DT)
	var tight_right := target.curvature
	var flips := 0
	for i in range(1, signs.size()):
		flips += int(signs[i] != signs[i - 1])
	target.aim_at(Vector3(0, 0, -12.0), regiment.free_center())
	var right_plan := target.selection()
	_release_aim_keys()
	_enemy_at(spear, Vector3(right_plan.curve_points[8]))
	spear.spear_braced = true
	var facing := Vector3(right_plan.curve_points[6]) - spear.position
	spear.rotation.y = atan2(facing.x, facing.z)
	target.aim_at(right_plan.point, regiment.free_center())
	var found := target.blocked
	var at := target.block_at
	var index := target.block_index
	var segment := (Vector3(target.curve_points[index]) - Vector3(target.curve_points[index - 1])).normalized() if found else Vector3.ZERO
	var distance := (at + segment * 0.66).distance_to(spear.position)
	var blocked_plan := target.selection()
	arena.stage.obstacles.append(Vector3(right_plan.curve_points[5]))
	var rock: Vector3 = arena.stage.obstacles[-1]
	regiment.configure_ground_target(target)
	target.aim_at(right_plan.point, regiment.free_center())
	var rock_blocked := target.blocked and target.block_index < index
	var clear_samples := true
	for point: Vector3 in target.curve_points:
		clear_samples = clear_samples and point.distance_to(rock) >= 0.909
	arena.stage.obstacles.pop_back()
	var cancellations := 0
	_mouse(MOUSE_BUTTON_RIGHT)
	cancellations += int(not target.active and sweep.remaining == 0.0)
	_aim(Vector3(0, 0, -12.0))
	_key(KEY_ESCAPE)
	cancellations += int(not target.active and sweep.remaining == 0.0)
	_aim(Vector3(0, 0, -12.0))
	_key(KEY_2)
	cancellations += int(not target.active and sweep.remaining == 0.0)
	_aim(Vector3(0, 0, -12.0))
	for i in 480:
		target.step(DT)
	cancellations += int(not target.active and sweep.remaining == 0.0)
	_aim(Vector3(0, 0, -12.0))
	_key(KEY_F2)
	_step()
	var new_order := not target.active and formation.shape == Formation.Shape.SKIRMISH
	regiment.issue(2, blocked_plan)
	var forced: bool = regiment.active_skill == sweep and regiment.zone.blocked
	_check("curve aim has 16 segments, continuous curvature, exact brace intersection and four free cancel paths",
		planned.curve_points.size() == 17 and planned.runup_needed and _near(planned.curvature, -0.32)
		and _near(tight_left, -0.55) and _near(gentle_right, 0.254) and flips == 1 and _near(tight_right, 0.55)
		and found and _near(distance, 1.0, 0.025) and index > 0 and cancellations == 4 and new_order
		and forced and rock_blocked and clear_samples)
	rows.curved_sweep_target = {"segments": planned.curve_points.size() - 1, "curvatures": [tight_left, planned.curvature, gentle_right, tight_right],
		"blocked": found, "block_at": _xyz(at), "block_index": index, "brace_contact_m": distance,
		"free_cancel_paths": cancellations, "new_formation_order": new_order, "timeout_s": 480 * DT,
		"blocked_confirmed": forced, "rock_blocked": rock_blocked, "rock_sample_clearance": clear_samples}


func _sweep_hold() -> void:
	_reset()
	var target: GroundTarget = arena.ground_target
	var values: Array[float] = []
	var valid := true
	var frequency_checks: Array[Dictionary] = []
	for frequency: int in [30, 60, 120]:
		_aim(NORTH * 12.0)
		var samples: Array[float] = [target.curvature]
		_hold_aim_key(KEY_D, roundi(frequency * 0.30), 1.0 / frequency, func() -> void: samples.append(target.curvature))
		values.append(target.curvature)
		var flips := 0
		var minimum := INF
		for i in samples.size():
			var value := samples[i]
			valid = valid and is_finite(value) and absf(value) >= 0.18 and value != 0.0
			minimum = minf(minimum, absf(value))
			if i > 0 and signf(value) != signf(samples[i - 1]):
				flips += 1
				valid = valid and absf(samples[i] - samples[i - 1]) <= 0.36 + 0.74 / frequency + 0.00001
		_check("curvature flips exactly once at %d Hz" % frequency, flips == 1)
		frequency_checks.append({"hz": frequency, "min_abs_curvature": minimum, "flips": flips})
		valid = valid and _near(target.curvature, 0.262, 0.0001)
		var released := target.curvature
		for i in 12:
			arena._process(1.0 / frequency)
		valid = valid and _near(target.curvature, released, 0.00001)
	_aim(NORTH * 12.0)
	var before := target.curvature
	_aim_key_event(KEY_D, true)
	_aim_key_event(KEY_D, false)
	arena._process(DT)
	var tap := target.curvature - before
	arena._regiment_status()
	var copy := target.selection()
	valid = valid and _near(tap, 0.01233, 0.0001) and float(copy.curvature) == target.curvature 		and target.curvature != 0.0 and "按住 A / D 调弯度" in arena.hud.regiment_label.text
	rows.curved_sweep_hold_input = {"frequency_samples": values, "frequencies": frequency_checks, "tap_delta": tap, "snapshot": copy.curvature,
		"physical_key_fallback": aim_input_fallback}
	_check("continuous curvature holds, releases, crosses the deadband once and freezes the preview", valid)
	_release_aim_keys()
	target.cancel()


func _sweep_exec() -> void:
	var cases := []
	for fast in [true, false]:
		_reset()
		state.attack_at = INF
		_speed(rider, 6.6 if fast else 0.0)
		var planned := _aim(Vector3(0, 0, -12.0))
		var hit_point: Vector3 = planned.curve_points[6]
		var track_heading := Vector3(planned.curve_points[7]) - Vector3(planned.curve_points[5])
		var outside := Vector3.UP.cross(track_heading).normalized() * signf(planned.curvature)
		_enemy_at(soft, hit_point + outside * 1.0)
		arena.ground_target.cancel()
		regiment.issue(2, planned)
		var runup_frames := 0
		var windup_frames := 0
		while regiment.phase == &"runup" and runup_frames < 50:
			_step()
			runup_frames += 1
		var entry_speed: float = state.speed
		while regiment.phase == &"windup" and windup_frames < 30:
			_step()
			windup_frames += 1
		var motion := 0.0
		var push := 0.0
		var dot := 0.0
		var clearance := 0.0
		var control := CombatControl.State.NONE
		var ignores_collision := false
		var sweeping_frames := 0
		var before := rider.position
		var low_speed := INF
		while regiment.phase == &"sweeping" and sweeping_frames < 200:
			_step()
			sweeping_frames += 1
			motion += before.distance_to(rider.position)
			before = rider.position
			if soft.health < 1000 and push == 0.0:
				push = soft.control_push.length()
				dot = soft.control_direction.dot(Vector3.UP.cross(rider.basis.z) * float(state.slash_side))
				clearance = rider.statuses.until(&"charge_clearance") - rider.clock
				control = soft.control_state
				ignores_collision = regiment.advance_clearance(rider, soft) and regiment.advance_clearance(soft, rider)
			if clearance > 0.0:
				low_speed = minf(low_speed, state.actual_speed)
		var damage := 1000 - soft.health
		var one_hit := sweep.hit_enemies.size()
		var coast_kept: bool = float(state.coast_until) > float(arena.clock)
		_check("sweep timing and 14 damage once, outward push, 2.5 s clearance and exit into V",
			abs(runup_frames - (0 if fast else 36)) <= 1 and abs(windup_frames - 12) <= 1
			and entry_speed >= (5.5 if fast else 6.59) and abs(sweeping_frames - 180) <= 1 and motion >= 18.0
			and damage == 14 and one_hit == 1 and _near(push, 1.2) and dot > 0.98 and _near(clearance, 2.5)
			and control == CombatControl.State.STAGGER and ignores_collision and low_speed >= 5.5 and regiment.zone.is_empty()
			and formation.state == Formation.State.FREE and coast_kept and _near(sweep.remaining, 14.0))
		cases.append({"fast": fast, "runup_s": runup_frames * DT, "windup_s": windup_frames * DT,
			"entry_mps": entry_speed, "sweeping_s": sweeping_frames * DT, "path_m": motion, "damage": damage,
			"unique_hits": one_hit, "push_m": push, "outward_dot": dot, "clearance_s": clearance,
			"post_hit_min_mps": low_speed, "cooldown_s": sweep.remaining, "exit_free": formation.state == Formation.State.FREE,
			"coast_kept": coast_kept})

	_reset(2)
	_speed(rider, 6.6)
	_speed(wing, 6.6)
	var plan := _aim(Vector3(0, 0, -12.0))
	arena.ground_target.cancel()
	regiment.issue(2, plan)
	_step(14)
	_projectile(&"pin", rider.basis.z)
	var interrupt: bool = not state.sweeping and rider.is_pinned() and regiment.rider_states[wing].sweeping
	_check("sweep pin cancels only the struck rider", interrupt)
	_reset()
	_speed(rider, 6.6)
	var brace_plan := _aim(Vector3(0, 0, -12.0))
	arena.ground_target.cancel()
	regiment.issue(2, brace_plan)
	_step(13)
	var forward := rider.basis.z
	_enemy_at(spear, rider.position + forward * 1.60, atan2(-forward.x, -forward.z))
	spear.spear_braced = true
	_step()
	var blocked_damage := rider.max_health - rider.health
	_check("a confirmed sweep obeys the route into frontal brace and breaks for 20 damage",
		blocked_damage == 20 and not state.sweeping and state.speed == 0.0 and regiment.zone.is_empty())
	_reset()
	_key(KEY_1)
	_step(20)
	var hiding_before: bool = regiment.active_skill == saddle and rider.statuses.has(&"saddle_hide")
	var orders_before := formation.order_number
	arena.hero.position = rider.position + Vector3.RIGHT * 10.0
	_key(KEY_X)
	_key(KEY_X, false)
	_step(18)
	var saddle_kept_x: bool = hiding_before and regiment.active_skill == saddle and state.hide_weight == 1.0 \
		and rider.statuses.has(&"saddle_hide") and formation.state == Formation.State.MARCH \
		and formation.order_number == orders_before + 1 and rider.basis.z.x > 0.35
	_enemy_at(soft, rider.position + Vector3(-10.0, 0.0, -4.0))
	_key(KEY_V)
	_step(24)
	var saddle_kept_v: bool = saddle_kept_x and regiment.active_skill == saddle and state.hide_weight == 1.0 \
		and rider.statuses.has(&"saddle_hide") and formation.state == Formation.State.FREE \
		and rider.basis.z.x < 0.0
	_key(KEY_C)
	_step()
	var c_interrupted: bool = saddle_kept_v and regiment.active_skill == null and state.hide_weight == 0.0 \
		and not rider.statuses.has(&"saddle_hide") and _near(saddle.remaining, 14.0 - DT) \
		and formation.state == Formation.State.FOLLOW
	_reset()
	_speed(rider, 6.6)
	var cancel_x_plan := _aim(Vector3(0, 0, -12.0))
	arena.ground_target.cancel()
	regiment.issue(2, cancel_x_plan)
	_step(15)
	var sweeping_before_x: bool = regiment.active_skill == sweep and state.sweeping and not regiment.zone.is_empty()
	var sweep_orders := formation.order_number
	_key(KEY_X)
	_key(KEY_X, false)
	_step()
	var x_interrupted: bool = sweeping_before_x and regiment.active_skill == null and not state.sweeping \
		and regiment.zone.is_empty() and _near(sweep.remaining, 14.0 - DT) \
		and formation.order_number == sweep_orders + 1
	_reset()
	_speed(rider, 6.6)
	var cancel_plan := _aim(Vector3(0, 0, -12.0))
	arena.ground_target.cancel()
	regiment.issue(2, cancel_plan)
	_step(15)
	var sweeping_before: bool = regiment.active_skill == sweep and state.sweeping and not regiment.zone.is_empty()
	_key(KEY_V)
	_step()
	var v_interrupted: bool = sweeping_before and regiment.active_skill == null and not state.sweeping \
		and regiment.zone.is_empty() and _near(sweep.remaining, 14.0 - DT) and formation.state == Formation.State.FREE
	_check("saddle_hide keeps active through X/V repositioning and cancels on C; curved_sweep interrupts cleanly on X and V",
		saddle_kept_x and saddle_kept_v and c_interrupted and x_interrupted and v_interrupted)
	rows.curved_sweep_exec = {"runs": cases, "pin_interrupt": interrupt, "band_width_m": plan.size.x,
		"brace_interrupt_damage": blocked_damage, "saddle_kept_x": saddle_kept_x, "saddle_kept_v": saddle_kept_v,
		"c_interrupt": c_interrupted, "x_interrupt": x_interrupted, "v_interrupt": v_interrupted}


func _free_ai() -> void:
	_reset()
	_enemy_at(soft, START + Vector3(-0.8, 0.0, -6.0))
	_enemy_at(spear, START + NORTH * 4.8)
	spear.spear_braced = true
	_key(KEY_V)
	_step()
	var chose_soft := rider.ai_target == soft
	var transitions: Array[StringName] = [state.ai_phase]
	var final_passes := 0
	var movement := 0.0
	var previous := rider.position
	var hit_before := 1000 - soft.health
	for i in 1250:
		_step()
		var active: StringName = state.ai_phase
		if transitions[-1] != active:
			if active == &"REFORM_TURN" and transitions[-1] == &"DISENGAGE":
				final_passes += 1
			transitions.append(active)
		movement += previous.distance_to(rider.position)
		previous = rider.position
		if final_passes >= 2 and state.ai_phase == &"APPROACH":
			break
	var lost := rider.max_health - rider.health
	var wounds := 1000 - soft.health - hit_before
	var expected := [&"APPROACH", &"PASS_SLASH", &"DISENGAGE", &"REFORM_TURN",
		&"APPROACH", &"PASS_SLASH", &"DISENGAGE", &"REFORM_TURN", &"APPROACH"]
	_check("V picks a ranged target over a closer brace and completes two moving attack cycles",
		chose_soft and final_passes >= 2 and transitions.slice(0, 9) == expected and movement > 16.0 and wounds > 0 and lost == 0)
	_reset()
	_enemy_at(soft, START + Vector3(1.0, 0.0, -4.0))
	_key(KEY_V)
	_step()
	var escapes := false
	var resumed := false
	var escape_speed := 0.0
	for i in 40:
		_speed(rider, 0.0)
		_step()
		escapes = escapes or state.escaping
	for i in 120:
		_step()
		escape_speed = maxf(escape_speed, state.actual_speed)
		if escapes and not state.escaping:
			resumed = true
			break
	_check("sustained low speed triggers escape and 4 m/s resumes raid", escapes and resumed and escape_speed > 4.0)
	_reset(16)
	for i in arena.allies.size():
		var ally: Unit = arena.allies[i]
		ally.position = Vector3((i % 4 - 1.5) * 0.45, 0.0, (floorf(i / 4.0) - 1.5) * 0.45)
		ally.rotation.y = TAU * float(i) / 16.0
	_key(KEY_V)
	var idle_escaped := false
	for i in 240:
		_step()
		for ally: Unit in arena.allies:
			idle_escaped = idle_escaped or bool(regiment.rider_states[ally].escaping)
	var idle_min_pair := INF
	var idle_max_speed := 0.0
	for i in arena.allies.size():
		var a: Unit = arena.allies[i]
		idle_max_speed = maxf(idle_max_speed, float(regiment.rider_states[a].actual_speed))
		for j in range(i + 1, arena.allies.size()):
			idle_min_pair = minf(idle_min_pair, a.position.distance_to(arena.allies[j].position))
	_check("V with no enemies spreads crowded riders without clumping or false escape and settles calmly",
		not idle_escaped and idle_min_pair >= 1.75 and idle_max_speed < 0.25)
	rows.free_ai_hit_and_run = {"selected_ranged": chose_soft, "completed_cycles": final_passes, "transitions": transitions,
		"travel_m": movement, "dealt_hp": wounds, "brace_damage": lost, "escape_triggered": escapes,
		"escape_resumed": resumed, "escape_mps": escape_speed,
		"idle_min_pair_m": idle_min_pair, "idle_max_end_mps": idle_max_speed, "idle_false_escape": idle_escaped}


func _observe_poses() -> void:
	for unit: Unit in arena.allies:
		if not unit.visible:
			continue
		var data: Dictionary = regiment.rider_states[unit]
		var stage_name: StringName = data.skill_phase
		if unit.health <= 0:
			stage_name = &"death"
		elif unit.control_state != CombatControl.State.NONE:
			stage_name = &"control"
		elif data.sweeping:
			stage_name = &"sweeping"
		elif stage_name == &"":
			stage_name = &"slash" if unit.action == Unit.Action.ATTACK else &"ride"
		pose_samples[stage_name] = int(pose_samples.get(stage_name, 0)) + 1
		var weapon: MeshInstance3D = unit.pose_weapon
		var bounds := weapon.get_aabb()
		for i in 8:
			pose_min = minf(pose_min, weapon.to_global(bounds.get_endpoint(i)).y)
		var mount_body: MeshInstance3D = regiment.mounts[unit].body
		var barrel := mount_body.get_aabb()
		var head: MeshInstance3D = unit.pose_head
		var body: MeshInstance3D = unit.parts.body
		var chest_box := body.get_aabb()
		var chest := chest_box.get_center() + Vector3.UP * chest_box.size.y * 0.3
		for point in [head.to_global(head.get_aabb().get_center()), body.to_global(chest)]:
			var relative := mount_body.to_local(point)
			var gap := relative - relative.clamp(barrel.position, barrel.end)
			var distance := gap.length() * mount_body.global_basis.y.length()
			pose_body_gap = minf(pose_body_gap, distance)
			pose_stage_gap[stage_name] = minf(pose_stage_gap.get(stage_name, INF), distance)


func _poses() -> void:
	_reset()
	rider.damage(3, NORTH, CombatControl.State.STAGGER)
	_step(10)
	rider.damage(1000, NORTH, CombatControl.State.NONE)
	_step(50)
	var hidden: bool = not rider.visible and not regiment.mounts[rider].visible
	if pose_min < 0.02 or pose_body_gap <= 0.0:
		print("Mounted pose clearance failed: weapon ", pose_min, ", torso/head ", pose_body_gap)
	_check("seven mounted pose stages sampled, weapon clears ground and head/chest clear mount body",
		pose_min >= 0.02 and pose_body_gap > 0.0 and hidden and pose_samples.has_all([
			&"ride", &"slash", &"windup", &"hiding", &"dismount_slash", &"sweeping", &"control", &"death"]))
	rows.poses = {"weapon_min_m": pose_min, "torso_head_min_gap_m": pose_body_gap, "samples": pose_samples, "stage_clearance_m": pose_stage_gap, "death_hidden": hidden}


func _architecture() -> void:
	var fixture := load(UnitData.REGIMENTS["crossbow"].validation) as Script
	var scan: RefCounted = fixture.new()
	scan._architecture()
	var result: Dictionary = scan.rows.architecture_no_unit_branches
	_check("generic scripts contain zero unit-key branches", result.branch_count == 0 and result.missing_files == 0)
	rows.architecture_no_unit_branches = result


func _performance() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for enemy in [soft, spear]:
		arena.enemies.erase(enemy)
		arena.units.erase(enemy)
		enemy.queue_free()
	var mounted_runs := []
	var spear_runs := []
	var mounted_definition: Dictionary = arena.regiment_definition
	for use_mounts in [true, false, false, true]:
		var sample := await _benchmark_run(mounted_definition if use_mounts else UnitData.REGIMENTS[UnitData.DEFAULT_REGIMENT])
		if use_mounts:
			mounted_runs.append(sample)
		else:
			spear_runs.append(sample)
	var mounted_ms := _mean_frame_time(mounted_runs)
	var spear_ms := _mean_frame_time(spear_runs)
	var limit := spear_ms * 1.25 + 0.3
	var sampled := true
	for sample: Dictionary in mounted_runs + spear_runs:
		sampled = sampled and sample.frames > 60 and sample.kinematic_samples > 60 and sample.combat
	for sample: Dictionary in mounted_runs:
		sampled = sampled and sample.ik_legs == 64 and sample.slashes > 0 and sample.impacts > 0
	_check("16 riders with IK and 26 enemies sampled in rendered melee below baseline × 1.25 + 0.3 ms",
		sampled and mounted_ms <= limit)
	rows.performance = {"mounted_ms": mounted_ms, "shield_spear_ms": spear_ms, "limit_ms": limit,
		"ratio": mounted_ms / spear_ms, "allies_each": 16, "enemies_each": _roster_count,
		"physics_ticks_per_render_frame": 1, "vsync": false,
		"mounted_runs": mounted_runs, "shield_spear_runs": spear_runs,
		"gpu": RenderingServer.get_video_adapter_name(), "viewport_px": [arena.get_window().size.x, arena.get_window().size.y]}


func _benchmark_run(definition: Dictionary) -> Dictionary:
	var existing := arena.regiment as Mounted
	if existing:
		existing.projectiles.queue_free()
		for horse in existing.mounts.values():
			horse.queue_free()
	arena.regiment_fx.queue_free()
	arena.combat_fx.queue_free()
	arena.trails.clear_trails()
	formation.set_unformed(Formation.State.FOLLOW)
	for unit: Unit in arena.allies:
		arena.units.erase(unit)
		unit.queue_free()
	arena.allies.clear()
	await arena.get_tree().process_frame
	arena.regiment_definition = definition
	formation.configure(definition.get("formation_params", {}), definition.get("mount", {}))
	var random := RandomNumberGenerator.new()
	random.seed = 104
	arena._spawn_allies(random)
	while arena.allies.size() > 16:
		var extra: Unit = arena.allies.pop_back()
		arena.units.erase(extra)
		extra.queue_free()
	arena._setup_regiment()
	formation.set_playable_shapes(Formation.resolve_shapes(definition.shapes))
	_clean(arena.hero, 4000)
	arena.hero.position = Vector3(0, 0, 5.5)
	arena.prior_position = arena.hero.position
	arena.hero.rotation.y = PI
	arena.camera_target = Vector3(0, 0, 1.5)
	arena.zoom_offset = 7.5
	arena.pitch_offset = 13.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for i in arena.allies.size():
		var unit: Unit = arena.allies[i]
		_clean(unit, 4000)
		unit.position = Vector3((i % 4 - 1.5) * 1.6, 0, 4.0 + floorf(i / 4.0) * 2.0)
		unit.rotation.y = PI
	for i in arena.enemies.size():
		var enemy: Unit = arena.enemies[i]
		_enemy_at(enemy, Vector3((i % 7 - 3.0) * 1.5, 0, -2.0 - floorf(i / 7.0) * 1.5))
		enemy.ai_ready_at = arena.clock
		enemy.ai_delay = 0.5
	formation.update_roster()
	arena.regiment.set_unformed(Formation.State.FREE)
	# Compare the same simulation cadence and number of updates per rendered
	# frame, independent of the engine's variable physics catch-up count.
	for i in roundi(BENCH_WARMUP / DT):
		arena._physics_process(DT)
		await RenderingServer.frame_post_draw
	var frames := roundi(BENCH_DURATION / DT)
	var started := Time.get_ticks_usec()
	var physics_usecs := 0
	for i in frames:
		var tick := Time.get_ticks_usec()
		arena._physics_process(DT)
		physics_usecs += Time.get_ticks_usec() - tick
		await RenderingServer.frame_post_draw
	var elapsed := (Time.get_ticks_usec() - started) / 1000.0
	var sample := {"frames": frames, "frame_ms": elapsed / frames, "fps": frames * 1000.0 / elapsed,
		"wall_s": elapsed / 1000.0, "kinematic_samples": frames, "physics_ms": physics_usecs / (frames * 1000.0)}
	sample.combat = arena.enemies.any(func(enemy: Unit) -> bool: return enemy.health < 1000)
	var mounted := arena.regiment as Mounted
	if mounted:
		sample.slashes = mounted.slash_total
		sample.impacts = mounted.impact_total
		sample.ik_legs = 0
		for horse in mounted.mounts.values():
			sample.ik_legs += horse.knees.size()
	return sample


func _mean_frame_time(samples: Array) -> float:
	var frames := 0
	var milliseconds := 0.0
	for sample: Dictionary in samples:
		frames += int(sample.frames)
		milliseconds += float(sample.frame_ms) * int(sample.frames)
	return milliseconds / maxi(frames, 1)


static func _near(actual: float, expected: float, epsilon := 0.003) -> bool:
	return absf(actual - expected) <= epsilon


static func _xyz(point: Vector3) -> Array[float]:
	return [point.x, point.y, point.z]
