extends RefCounted

const Unit = preload("res://scripts/unit.gd")
const Formation = preload("res://scripts/formation.gd")
const DT := 1.0 / 60.0
const NORTH := Vector3.FORWARD
const BENCH_WARMUP := 3.0
const BENCH_DURATION := 7.0

var arena: Node3D
var formation: Formation
var checks: Array[Dictionary] = []
var rows := {}


static func write_json(path: String, data: Dictionary) -> bool:
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data, "\t") + "\n")
	file.close()
	return true


func _clean(unit: Unit, hp: int) -> void:
	unit.reset_shot_block_pose()
	unit.clear_control(false)
	unit.action = Unit.Action.IDLE if hp > 0 else Unit.Action.DEATH
	unit.health = hp
	unit.set_visible(hp > 0)
	unit.elapsed = 0.0
	unit.guard_pressed = false
	unit.guard_value = unit.guard_max
	unit.guard_hit_at = -INF
	unit.shot_guard = unit.shot_guard_max
	unit.shot_guard_hit_at = -INF
	unit.statuses.clear()
	unit.spear_braced = false
	unit.move_speed = 0.0
	unit.sprinting = false
	unit.recoil = Vector3.ZERO


func _enemy_at(unit: Unit, point: Vector3, yaw := 0.0) -> void:
	_clean(unit, 1000)
	unit.position = point
	unit.rotation.y = yaw
	unit.ai_ready_at = INF


func _set_slots(shape: Formation.Shape, at: Vector3) -> void:
	formation.order(shape, at, NORTH, arena.raw_clock)
	for unit: Unit in formation.assigned:
		unit.position = formation.assigned[unit]
		unit.rotation.y = PI
		unit.pose(0.0, 0.0)
	formation.update_arrival()


func _key(key: Key, pressed := true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	arena._handle_gameplay_input(event, true)


func _mouse(button: MouseButton, pressed := true) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	arena._handle_gameplay_input(event, true)


func _measure(launches: Callable, begin_measurement: Callable = Callable()) -> Dictionary:
	var warm_until := float(arena.clock) + BENCH_WARMUP
	while arena.clock < warm_until:
		await RenderingServer.frame_post_draw
	if begin_measurement.is_valid():
		begin_measurement.call()
	var start := Time.get_ticks_usec()
	var start_arrows: int = launches.call()
	var frames := 0
	var elapsed := 0.0
	var previous := start
	var frame_times: Array[float] = []
	var focused_frames := 0
	var visible_frames := 0
	var window := arena.get_window()
	while elapsed < BENCH_DURATION:
		await RenderingServer.frame_post_draw
		var wall := Time.get_ticks_usec()
		frame_times.append((wall - previous) / 1000.0)
		previous = wall
		focused_frames += int(DisplayServer.window_is_focused())
		visible_frames += int(window.visible and window.mode != Window.MODE_MINIMIZED)
		frames += 1
		elapsed = (wall - start) / 1000000.0
	return {"fps": snappedf(frames / elapsed, 0.01), "frame_ms": elapsed * 1000.0 / frames,
		"frame_p95_ms": _field_percentile(frame_times, 0.95), "focused_frames": focused_frames,
		"visible_frames": visible_frames, "frames": frames, "wall_s": snappedf(elapsed, 0.001),
		"arrows": int(launches.call()) - start_arrows}


func _check(name: String, passed: bool) -> void:
	checks.append({"name": name, "passed": passed})


func _failures() -> Array[Dictionary]:
	return checks.filter(func(check: Dictionary) -> bool: return not check.passed)


func _shot_reaction_counters() -> Vector2i:
	var total := Vector2i.ZERO
	for unit: Unit in arena.enemies:
		total += Vector2i(unit.shot_block_reaction_total, unit.shot_break_reaction_total)
	return total


var _emulated_aim_keys: Dictionary = {}
var aim_input_fallback := false


func _aim_key_event(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	var routed := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	if not routed:
		arena._handle_gameplay_input(event, true)
	_emulated_aim_keys[key] = pressed
	if Input.is_physical_key_pressed(key) != pressed and not aim_input_fallback:
		aim_input_fallback = true
		arena.aim_key_pressed = func(physical: Key) -> bool: return bool(_emulated_aim_keys.get(physical, false))
	assert(bool(arena.aim_key_pressed.call(key)) == pressed)


func _release_aim_keys() -> void:
	_aim_key_event(KEY_A, false)
	_aim_key_event(KEY_D, false)
	arena.aim_key_pressed = Input.is_physical_key_pressed
	aim_input_fallback = false


func _hold_aim_key(key: Key, frames: int, frame_delta: float, sample := Callable()) -> void:
	_aim_key_event(key, true)
	for i in frames:
		arena._process(frame_delta)
		if sample.is_valid():
			sample.call()
	_aim_key_event(key, false)


func _stagger_scene(ranged: RefCounted, count: int, shape: Formation.Shape, free: bool, seed_value: int) -> void:
	ranged.projectiles.clear()
	ranged.attack.stagger_seed = seed_value
	ranged.ammo = 1000
	ranged.ammo_arrows = 1000 * arena.allies.size()
	ranged.fired_this_round = 0
	ranged.retreat_ready_at = 0.0
	ranged.next_retreat_scan_at = 0.0
	ranged.auto_fire_not_before = -INF
	ranged.random.seed = 104
	ranged.reset_gunners()
	arena.stage.obstacles.clear()
	_clean(arena.hero, arena.hero.max_health)
	arena.hero.position = Vector3(0, 0, 8)
	arena.prior_position = arena.hero.position
	arena.hero.rotation.y = PI
	arena.hitstop = 0.0
	arena.requests.clear()
	for unit: Unit in arena.allies:
		_clean(unit, unit.max_health)
	for i in arena.enemies.size():
		var unit: Unit = arena.enemies[i]
		_clean(unit, 100000 if i < count else 0)
		unit.ai_ready_at = INF
		unit.position = Vector3(-3.2 + i * 1.6, 0, -17.0 - i * 0.8)
	formation.update_roster()
	_set_slots(shape, Vector3.ZERO)
	if free:
		_key(KEY_V)


func _stagger_sample(ranged: RefCounted, count: int, shape: Formation.Shape, free: bool, seed_value: int,
		limit: int, check_claims: bool) -> Dictionary:
	_stagger_scene(ranged, count, shape, free, seed_value)
	var roster: Array = arena.allies
	var opponents: Array = arena.enemies
	var tick := [0]
	var events: Array[Array] = []
	var tally := func(unit: Unit, target: Unit, _at: float, kind: StringName) -> void:
		events.append([tick[0], roster.find(unit), opponents.find(target), kind])
	ranged.normal_fired.connect(tally)
	var schedule: Array[Array] = []
	var sample := func(index: int, at: float, due: float, nominal: float, scheduled: float, skipped: int, burst_end: bool) -> void:
		schedule.append([tick[0], index, at, due, nominal, scheduled, skipped, burst_end])
	ranged.normal_schedule_sampled.connect(sample)
	var targets := 999
	var claims_ok := true
	var window := float(ranged.attack.first_shot_spread) * (float(ranged.attack.reload) if free else float(ranged.shoot_reload()))
	for i in limit:
		tick[0] = i
		arena._physics_process(DT)
		if check_claims and i >= ceili(window / DT):
			var claims: Dictionary = ranged.target_claims
			targets = mini(targets, claims.size())
			var assigned := 0
			for gunner in ranged.gunners.values():
				assigned += int(gunner.target != null)
			var occupied := 0
			for value: int in claims.values():
				occupied += value
			claims_ok = claims_ok and assigned == occupied and (count != 1 or occupied == roster.size())
	ranged.normal_fired.disconnect(tally)
	ranged.normal_schedule_sampled.disconnect(sample)
	return {"events": events, "schedule": schedule, "targets": targets, "claims": claims_ok, "window": window,
		"pool_full": ranged.projectiles.overflow, "cancelled_bursts": ranged.cancelled_bursts.duplicate()}


func _stagger_residual(samples: Dictionary) -> Dictionary:
	var previous: Dictionary = {}
	var covered: Dictionary = {}
	var count := 0
	var nominal_sum := 0.0
	var nominal_abs_sum := 0.0
	var schedule_sum := 0.0
	var skipped := 0
	var reset := 0
	for shot: Array in samples.schedule:
		var index: int = shot[1]
		var at: float = shot[2]
		var in_window := int(shot[0]) >= 300
		if in_window:
			skipped += int(shot[6])
		if previous.has(index) and in_window:
			var last: Array = previous[index]
			reset += int(absf(float(shot[3]) - (float(last[3]) + float(last[5]))) > 0.00001)
			if bool(last[7]) and int(last[0]) >= 300:
				var elapsed := at - float(last[2])
				var residual := elapsed - float(last[4])
				nominal_sum += residual
				nominal_abs_sum += absf(residual)
				schedule_sum += elapsed - float(last[5])
				covered[index] = true
				count += 1
		previous[index] = shot
	return {"gunners": covered.size(), "samples": count, "reload_mean_s": nominal_sum / maxi(count, 1),
		"reload_abs_mean_s": nominal_abs_sum / maxi(count, 1), "schedule_mean_s": schedule_sum / maxi(count, 1),
		"late_reset_count": reset, "skipped_slots": skipped, "pool_full": samples.pool_full,
		"cancelled_bursts": samples.cancelled_bursts}


func _stagger_peak(events: Array) -> int:
	var peak := 0
	var recent := 0
	for i in events.size():
		var tick: int = events[i][0]
		if tick >= 600:
			break
		while int(events[recent][0]) <= tick - 6:
			recent += 1
		var shooters: Dictionary = {}
		for j in range(recent, i + 1):
			shooters[events[j][1]] = true
		peak = maxi(peak, shooters.size())
	return peak


func _stagger_blocking(ranged: RefCounted, seed_value: int) -> Dictionary:
	_stagger_scene(ranged, 1, Formation.Shape.SKIRMISH, true, seed_value)
	arena._physics_process(DT)
	var unit: Unit = arena.allies[0]
	var gunner = ranged.gunners[unit]
	var samples: Array[Array] = []
	var record := func(index: int, _at: float, due: float, _nominal: float, scheduled: float, skipped: int, _end: bool) -> void:
		if index == 0:
			samples.append([due, scheduled, skipped])
	ranged.normal_schedule_sampled.connect(record)
	var due: float = maxf(gunner.next_shot_at, gunner.phase_ready_at)
	arena.clock = due + 2.5 * DT
	var shots: int = ranged.projectiles._active.size()
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	var short_ok: bool = samples.size() == 1 and ranged.projectiles._active.size() == shots + 1 \
		and absf(float(gunner.next_shot_at) - due - float(samples[0][1])) <= 0.00001 and samples[0][2] == 0
	due = gunner.next_shot_at
	arena.clock = due + 3.0 * float(ranged.attack.reload)
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	var long_ok: bool = samples.size() == 2 and ranged.projectiles._active.size() == shots + 2 \
		and float(gunner.next_shot_at) > float(arena.clock) and int(samples[1][2]) >= 1
	due = gunner.next_shot_at
	arena.clock = due
	while not ranged.projectiles._free.is_empty():
		ranged.projectiles.fire(Vector3.UP, NORTH, &"normal", 1, 1, 1.0)
	var state: int = gunner.stagger_state
	var scatter: int = ranged.random.state
	var ammo: Vector3i = Vector3i(ranged.ammo, ranged.ammo_arrows, ranged.fired_this_round)
	var remaining: int = gunner.shots_left
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	var pool_ok: bool = samples.size() == 2 and ranged.projectiles.overflow == 1 and gunner.next_shot_at == due \
		and gunner.stagger_state == state and ranged.random.state == scatter and gunner.shots_left == remaining \
		and ammo == Vector3i(ranged.ammo, ranged.ammo_arrows, ranged.fired_this_round)
	var projectile_count: int = ranged.projectiles._active.size()
	var removed = ranged.projectiles._active.pop_back()
	removed.alive = false
	ranged.projectiles._free.append(removed)
	arena.clock += DT
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	pool_ok = pool_ok and samples.size() == 3 and absf(float(samples[2][0]) - due) <= 0.00001 \
		and ranged.projectiles._active.size() == projectile_count and gunner.next_shot_at > arena.clock
	ranged.normal_schedule_sampled.disconnect(record)
	ranged.projectiles.clear()
	return {"short_late": short_ok, "skip_backlog": long_ok, "pool_retry": pool_ok, "samples": samples}


func _ordinary_stagger(ranged: RefCounted, reference: Vector2i, peak_limit: int) -> Dictionary:
	var original: Dictionary = ranged.attack
	ranged.attack = original.duplicate()
	var seed_value := int(original.stagger_seed)
	var skirmish := _stagger_sample(ranged, 5, Formation.Shape.SKIRMISH, true, seed_value, 3300, true)
	var echelon := _stagger_sample(ranged, 5, Formation.Shape.ECHELON, false, seed_value, 3300, false)
	var roster: Array = arena.allies
	var peak := _stagger_peak(skirmish.events)
	var f1_peak := _stagger_peak(echelon.events)
	var firsts: Dictionary = {}
	var intervals: Dictionary = {}
	var times_by_shooter: Dictionary = {}
	var prior := -1
	var f2 := 0
	var f1 := 0
	for event: Array in skirmish.events:
		var tick: int = event[0]
		var shooter: int = event[1]
		if not firsts.has(shooter):
			firsts[shooter] = tick
		if not times_by_shooter.has(shooter):
			times_by_shooter[shooter] = []
		times_by_shooter[shooter].append(tick)
		if tick >= 300:
			f2 += 1
		if tick >= 600:
			continue
		if prior >= 0:
			intervals[tick - prior] = true
		prior = tick
	for event: Array in echelon.events:
		f1 += int(int(event[0]) >= 300)
	var first_ok := firsts.size() == roster.size()
	for time: int in firsts.values():
		first_ok = first_ok and time >= 0 and time * DT <= float(skirmish.window) + DT + 0.000001
	var cadence: Dictionary = {}
	var c := float(original.cadence_spread)
	var cadence_ok := true
	var cadence_sum := 0.0
	for gunner in ranged.gunners.values():
		var factor: float = gunner.cadence_factor
		cadence[factor] = true
		cadence_sum += factor
		cadence_ok = cadence_ok and factor >= 1.0 - c and factor <= 1.0 + c
	var reload_varies := true
	var burst := int(original.shots)
	for shooter: int in times_by_shooter:
		var times: Array = times_by_shooter[shooter]
		var reloads := {}
		for i in range(burst, times.size(), burst):
			reloads[int(times[i]) - int(times[i - 1])] = true
		reload_varies = reload_varies and reloads.size() >= 2
	var two := _stagger_sample(ranged, 2, Formation.Shape.SKIRMISH, true, seed_value, 600, true)
	var one := _stagger_sample(ranged, 1, Formation.Shape.SKIRMISH, true, seed_value, 600, true)
	var repeatable := true
	var sequences: Array[Array] = []
	for seed: int in [104, 502, 2204]:
		var first := _stagger_sample(ranged, 5, Formation.Shape.SKIRMISH, true, seed, 600, false)
		var second := _stagger_sample(ranged, 5, Formation.Shape.SKIRMISH, true, seed, 600, false)
		repeatable = repeatable and first.events == second.events
		sequences.append(first.events)
	repeatable = repeatable and sequences[0] != sequences[1] and sequences[1] != sequences[2]

	_stagger_scene(ranged, 5, Formation.Shape.SKIRMISH, true, seed_value)
	arena._physics_process(DT)
	var initial: int = ranged.engagement_epoch
	var rest: Dictionary = {}
	for unit: Unit in roster:
		rest[unit] = ranged.gunners[unit].next_shot_at
	_key(KEY_V)
	arena._physics_process(DT)
	var again: int = ranged.engagement_epoch
	var preserved := true
	for unit: Unit in roster:
		preserved = preserved and float(ranged.gunners[unit].next_shot_at) >= float(rest[unit])
	_key(KEY_F1)
	arena._physics_process(DT)
	var before_f2: int = ranged.engagement_epoch
	_set_slots(Formation.Shape.SKIRMISH, Vector3.ZERO)
	arena._physics_process(DT)
	var after_f2: int = ranged.engagement_epoch
	arena._physics_process(DT)
	var settled: int = ranged.engagement_epoch
	var rephase := initial == 0 and again == initial + 1 and after_f2 == before_f2 + 1 		and settled == after_f2 and preserved

	_stagger_scene(ranged, 0, Formation.Shape.ECHELON, false, seed_value)
	var marks: Array[float] = []
	var normal := [0]
	var signal_normal := func(_unit: Unit, _target: Unit, _at: float, _kind: StringName) -> void: normal[0] += 1
	var skill = ranged.skills[0]
	var kind: StringName = skill.params.projectile
	var on_launch := func(arrow: Variant) -> void:
		if arrow.kind == kind:
			marks.append(arena.clock)
	ranged.normal_fired.connect(signal_normal)
	ranged.projectiles.launched.connect(on_launch)
	var target: Dictionary = skill.target_params()
	ranged.issue(1, {"shape": target.shape, "size": target.size, "center": NORTH * 12.0, "heading": NORTH})
	for i in 240:
		arena._physics_process(DT)
		if ranged.active_skill == null:
			break
	ranged.normal_fired.disconnect(signal_normal)
	ranged.projectiles.launched.disconnect(on_launch)
	var wave_count := int(skill.params.shots)
	var skill_ok: bool = marks.size() == wave_count * roster.size() and normal[0] == 0
	if skill_ok:
		for wave in wave_count:
			for member in roster.size():
				var expected := marks[0] + wave * float(skill.params.interval)
				skill_ok = skill_ok and absf(marks[wave * roster.size() + member] - expected) <= DT + 0.000001
	var f2_change := float(f2 - reference.x) / reference.x
	var f1_change := float(f1 - reference.y) / reference.y
	var target_counts := [skirmish.targets, two.targets, one.targets]
	var cadence_mean_error := absf(cadence_sum / roster.size() - 1.0)
	var residuals := [_stagger_residual(skirmish), _stagger_residual(echelon)]
	var residual_ok := residuals.all(func(row: Dictionary) -> bool:
		return row.gunners == roster.size() and absf(row.reload_mean_s) <= DT + 0.000001 \
			and row.reload_abs_mean_s <= DT + 0.000001 and absf(row.schedule_mean_s) <= DT * 0.5 + 0.000001 \
			and row.late_reset_count == 0 and row.skipped_slots == 0 and row.pool_full == 0 and row.cancelled_bursts.is_empty())
	var blocking := _stagger_blocking(ranged, seed_value)
	var metrics := {"first_count": firsts.size(), "last_first_s": float(firsts.values().max()) * DT if not firsts.is_empty() else -1.0,
		"peak_shooters_0_1s": peak, "peak_ratio": float(peak) / roster.size(),
		"peak_shooters_0_1s_f1": f1_peak, "peak_ratio_f1": float(f1_peak) / roster.size(), "positive_interval_types": intervals.size() - int(intervals.has(0)),
		"cadence_count": cadence.size(), "shot_counts": [f2, f1], "before_counts": [reference.x, reference.y],
		"average_rate_changes": [f2_change, f1_change], "simultaneously_aimed_enemies": target_counts,
		"epochs": [initial, again, before_f2, after_f2, settled], "skill_shots": marks.size(),
		"cadence_mean_error": cadence_mean_error, "residuals_f2_f1": residuals, "blocking": blocking}
	var results := {"first": first_ok and peak < roster.size(), "peak": peak <= peak_limit and f1_peak <= peak_limit,
		"intervals": int(metrics.positive_interval_types) >= 2, "cadence": cadence_ok and cadence.size() >= 2 and reload_varies,
		"mean_rate": absf(f2_change) <= 0.02 and absf(f1_change) <= 0.02,
		"cadence_mean": cadence_mean_error <= 0.000001, "reload_residuals": residual_ok,
		"blocked_shots": blocking.short_late and blocking.skip_backlog and blocking.pool_retry,
		"targets": int(target_counts[0]) >= 3 and two.targets == 2 and one.targets == 1 and skirmish.claims and two.claims and one.claims,
		"reproducible": repeatable, "rephase": rephase, "skill_separate": skill_ok}
	ranged.attack = original
	ranged.reset_gunners()
	return {"checks": results, "measurements": metrics}

## Use the current scene's production spawn as the common start of both groups.
func _field_ranged_output(ranged, projectile: Dictionary, calibrate := false,
		profile_fx := false, track_targets := false) -> Dictionary:
	var initial: Array[Dictionary] = []
	for unit: Unit in arena.units:
		initial.append({"transform": unit.transform, "hp": unit.health, "clock": unit.clock,
			"gait": unit.gait, "ready": unit.ai_ready_at, "delay": unit.ai_delay, "shot_max": unit.shot_guard_max})
	var now: Vector2 = Vector2(arena.clock, arena.raw_clock)
	var random_state: int = ranged.random.state
	var pass_names: Array[String] = ["shielded", "unshielded"]
	if calibrate:
		pass_names.append("old_guard")
	var results: Dictionary = {}
	for group: String in pass_names:
		_restore_field_start(ranged, initial, now, random_state)
		for enemy: Unit in arena.enemies:
			enemy.position += NORTH * 20.0
			if group == "unshielded":
				enemy.shot_guard = 0.0
				enemy.shot_guard_max = 0.0
		results[group] = await _field_ranged_sample(ranged, group == "shielded" and profile_fx,
			projectile if group == "old_guard" else {}, track_targets)
		var summary: Dictionary = results[group].duplicate()
		summary.erase("per_target")
		print("FIELD_RANGED ", group, ": ", JSON.stringify(summary))
	_restore_field_start(ranged, initial, now, random_state)
	return results


func _restore_field_start(ranged, initial: Array[Dictionary], now: Vector2, random_state: int) -> void:
	arena.clock = now.x
	arena.raw_clock = now.y
	arena.hitstop = 0.0
	arena.requests.clear()
	for i in initial.size():
		var unit: Unit = arena.units[i]
		var start: Dictionary = initial[i]
		unit.shot_guard_max = start.shot_max
		_clean(unit, int(start.hp))
		unit.clear_hit_flash()
		unit.clock = start.clock
		unit.statuses.clock = unit.clock
		unit.gait = start.gait
		unit.transform = start.transform
		unit.ai_ready_at = start.ready
		unit.ai_delay = start.delay
		unit.ai_target = null
		unit.last_shot_at = -INF
		unit.shot_recoil_age = INF
		unit.pose_phase = &"FOLLOW"
		unit.pose(0.0, 0.0)
	arena.prior_position = arena.hero.position
	formation.cancel_input()
	formation.update_roster()
	ranged.set_unformed(Formation.State.FOLLOW)
	ranged.auto_fire_not_before = -INF
	ranged.retreat_ready_at = 0.0
	ranged.next_retreat_scan_at = 0.0
	ranged.reset_gunners()
	ranged.random.state = random_state
	ranged.ammo = ranged.ammo_max
	ranged.ammo_arrows = ranged.ammo_max * arena.allies.size()
	ranged.fired_this_round = 0
	ranged.projectiles.clear()


func _field_enemy_hp() -> int:
	var total := 0
	for unit: Unit in arena.enemies:
		total += unit.health
	return total


func _field_ranged_sample(ranged, profile_fx: bool, calibration: Dictionary, track_targets: bool) -> Dictionary:
	var launched := [0]
	var old_spec := calibration.duplicate(true)
	old_spec["guard_cost"] = 3.0
	old_spec.erase("on_block")
	var count_launch := func(arrow) -> void:
		launched[0] += 1
		if not calibration.is_empty():
			arrow.spec = old_spec
	ranged.projectiles.launched.connect(count_launch)
	var started_at: float = arena.clock
	var aim_history: Dictionary = {}
	var retargets: Array[float] = []
	var observe_target := func(shooter: Unit, target: Unit, at: float, _kind: StringName) -> void:
		if aim_history.has(shooter) and aim_history[shooter] != target:
			retargets.append(at - started_at)
		aim_history[shooter] = target
	if track_targets:
		ranged.normal_fired.connect(observe_target)
	var heard := [0, 0]
	var count_reaction := func(kind: StringName, _seq: int, _before: float, _after: float) -> void:
		heard[0] += 1
		heard[1] += int(kind == &"break")
	var counters := Vector2i.ZERO
	for unit: Unit in arena.enemies:
		unit.shot_block_reacted.connect(count_reaction)
		counters += Vector2i(unit.shot_block_reaction_total, unit.shot_break_reaction_total)
	var base_hp := _field_enemy_hp()
	var result := {"initial_hp": base_hp, "enemies": arena.enemies.size(), "ticks": 1800, "hits": 0,
		"blocked": 0, "breaks": 0, "damaging_hits": 0, "direct_hp": 0, "t35": null, "first_break": null}
	var hit_id: int = ranged.projectiles.hit_total
	var last_hit: Dictionary = {}
	var target_rows: Dictionary = {}
	var first_casualty: Variant = null
	var actual_breaks := 0
	var guard_before_tick: Array[float] = []
	if track_targets:
		guard_before_tick.resize(arena.enemies.size())
	var intervals: Array[float] = []
	var fx = arena.combat_fx
	var overhead = arena.hud.overhead
	var fx_us: Array[float] = []
	var shot_draw_us: Array[float] = []
	var bar_us: Array[float] = []
	var cube_max := 0
	var slot_max := 0
	var bar_max := 0
	var pool_full: int = fx.shot_fx_pool_full
	fx.shot_fx_high_water = 0
	fx.measure_shot_fx = profile_fx
	overhead.measure_shot_strips = profile_fx
	_key(KEY_V)
	for i in 1800:
		if track_targets:
			for index in arena.enemies.size():
				var enemy: Unit = arena.enemies[index]
				guard_before_tick[index] = enemy.shot_guard
		arena._physics_process(DT)
		var time := (i + 1) * DT
		if track_targets:
			for index in arena.enemies.size():
				var enemy: Unit = arena.enemies[index]
				actual_breaks += int(guard_before_tick[index] > 0.0 and enemy.shot_guard == 0.0)
				if first_casualty == null and enemy.health <= 0:
					first_casualty = time
		if i == 0:
			var nearest := INF
			var hero_distance := INF
			var muzzle_distance := INF
			for enemy: Unit in arena.enemies:
				hero_distance = minf(hero_distance, arena.hero.position.distance_to(enemy.position))
				for ally: Unit in arena.allies:
					nearest = minf(nearest, ally.position.distance_to(enemy.position))
					var muzzle: Vector3 = ranged.muzzle(ally)
					muzzle_distance = minf(muzzle_distance, muzzle.distance_to(enemy.position))
			result.nearest_m = muzzle_distance
			result.nearest_root_m = nearest
			result.hero_nearest_m = hero_distance
		if hit_id != ranged.projectiles.hit_total:
			var events: Array[Dictionary] = ranged.projectiles.hit_events
			var start := events.size() - (int(ranged.projectiles.hit_total) - hit_id)
			hit_id = ranged.projectiles.hit_total
			for j in range(start, events.size()):
				var event: Dictionary = events[j]
				var unit: Unit = event.target
				if int(event.source_team) <= 0 or unit.team >= 0:
					continue
				result.hits += 1
				result.blocked += int(event.blocked)
				result.damaging_hits += int(int(event.direct_hp_loss) > 0)
				result.direct_hp += int(event.direct_hp_loss)
				if float(event.guard_before) > 0.0 and float(event.guard_after) == 0.0:
					result.breaks += 1
					if result.first_break == null:
						result.first_break = time
				if last_hit.has(unit):
					intervals.append(time - float(last_hit[unit]))
				last_hit[unit] = time
				if track_targets:
					var index: int = arena.enemies.find(unit)
					var trace: Dictionary = target_rows.get(index, {"first_hit_s": time, "first_8s": []})
					if time <= 8.0:
						trace.first_8s.append({"s": time, "guard_before": event.guard_before,
							"guard_after": event.guard_after, "blocked": event.blocked, "damage": event.direct_hp_loss})
					target_rows[index] = trace
		if result.t35 == null and float(base_hp - _field_enemy_hp()) >= base_hp * 0.35:
			result.t35 = time
		if profile_fx:
			cube_max = maxi(cube_max, fx.shot_fx_cubes)
			slot_max = maxi(slot_max, fx.shot_fx_break_slots)
			fx_us.append(float(fx.shot_fx_usecs))
			if i % 30 == 0:
				await RenderingServer.frame_post_draw
				shot_draw_us.append(float(fx.shot_mark_draw_usecs))
				bar_us.append(float(overhead.shot_strip_usecs))
				for strip: Dictionary in overhead.shot_strip_draws.values():
					bar_max = maxi(bar_max, int(strip.count))
	var observed := -counters
	for unit: Unit in arena.enemies:
		unit.shot_block_reacted.disconnect(count_reaction)
		observed += Vector2i(unit.shot_block_reaction_total, unit.shot_break_reaction_total)
	ranged.projectiles.launched.disconnect(count_launch)
	if track_targets:
		ranged.normal_fired.disconnect(observe_target)
		result.merge({"observed_guard_breaks": actual_breaks, "per_target": target_rows,
			"distinct_live_targets_hit": target_rows.size(), "first_casualty_s": first_casualty,
			"first_retarget_s": retargets.front() if not retargets.is_empty() else null})
	fx.measure_shot_fx = false
	overhead.measure_shot_strips = false
	var lost := base_hp - _field_enemy_hp()
	result.merge({"launched": launched[0], "hp_lost": lost, "loss_ratio": float(lost) / base_hp,
		"dot_hp": lost - int(result.direct_hp), "reaction_count": observed.x, "break_reactions": observed.y,
		"reaction_signals": heard[0], "break_signals": heard[1],
		"blocked_ratio": float(result.blocked) / maxi(1, int(result.hits)),
		"intervals_s": {"samples": intervals.size(), "p10": _field_percentile(intervals, 0.10),
			"p50": _field_percentile(intervals, 0.50), "p90": _field_percentile(intervals, 0.90),
			"le_1_5": _field_interval_ratio(intervals, 1.5), "le_3_2": _field_interval_ratio(intervals, 3.2),
			"le_5_24": _field_interval_ratio(intervals, 5.24)}})
	if profile_fx:
		result.render = {"max_cubes_per_tick": cube_max, "max_break_slots": slot_max, "max_shield_strips_per_unit": bar_max,
			"high_water": fx.shot_fx_high_water, "pool_full": fx.shot_fx_pool_full - pool_full,
			"feedback_mean_us": fx_us.reduce(func(sum: float, value: float) -> float: return sum + value, 0.0) / fx_us.size(),
			"feedback_p95_us": _field_percentile(fx_us, 0.95),
			"shot_draw_mean_us": shot_draw_us.reduce(func(sum: float, value: float) -> float: return sum + value, 0.0) / shot_draw_us.size(),
			"shot_draw_p95_us": _field_percentile(shot_draw_us, 0.95),
			"bars_mean_us": bar_us.reduce(func(sum: float, value: float) -> float: return sum + value, 0.0) / bar_us.size(),
			"bars_p95_us": _field_percentile(bar_us, 0.95)}
	return result


func _field_percentile(samples: Array[float], percentile: float) -> Variant:
	if samples.is_empty():
		return null
	samples.sort()
	return samples[ceili(samples.size() * percentile) - 1]


func _field_interval_ratio(samples: Array[float], limit: float) -> Variant:
	if samples.is_empty():
		return null
	var matches := 0
	for sample: float in samples:
		matches += int(sample <= limit + 0.000001)
	return float(matches) / samples.size()


func _field_feedback_matches(result: Dictionary) -> bool:
	return result.blocked == result.reaction_count and result.blocked == result.reaction_signals \
		and result.breaks == result.break_reactions and result.breaks == result.break_signals
