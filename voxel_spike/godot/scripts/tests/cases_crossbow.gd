extends "res://scripts/tests/harness.gd"

const CombatControl = preload("res://scripts/control.gd")
const Ranged = preload("res://scripts/regiments/ranged_regiment.gd")
const UnitData = preload("res://scripts/data/units.gd")
const ZoneVolley = preload("res://scripts/skills/zone_volley.gd")
const TimedVolley = preload("res://scripts/skills/timed_volley.gd")
const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const Statuses = preload("res://scripts/systems/statuses.gd")
const Projectiles = preload("res://scripts/systems/projectiles.gd")

var regiment: Ranged
var zone_volley: ZoneVolley
var low_volley: TimedVolley
var shooter: Unit
var enemy: Unit
var shots: Array[Dictionary] = []
var lowest := INF
var body_gap := INF
var pose_samples := 0
var benchmark_shots := 0


func run(host: Node3D, output: String) -> int:
	arena = host
	regiment = host.regiment
	zone_volley = regiment.skill(&"zone_volley")
	low_volley = regiment.skill(&"low_volley")
	formation = host.formation
	shooter = host.allies[0]
	enemy = host.enemies[0]
	arena.set_physics_process(false)
	var field := await _field_ranged_output(regiment, UnitData.PROJECTILES[&"normal"], true, false, true)
	var shielded: Dictionary = field.shielded
	var unshielded: Dictionary = field.unshielded
	regiment.projectiles.launched.connect(_on_launch)
	var rocks: Array = arena.stage.obstacles.duplicate()
	arena.stage.obstacles.clear()
	_roster()
	_normal()
	_ammo()
	_projectiles()
	_shield()
	_normal_shot_guard_across_bursts()
	_rain()
	_pin()
	_formations()
	_movement()
	_poses()
	_architecture()
	_ground_shapes()
	_aim_camera()
	_projectile_arc()
	_statuses()
	var stagger := _ordinary_stagger(regiment, Vector2i(1320, 1386), 7)
	var stagger_checks: Dictionary = stagger.checks
	for label: String in stagger_checks:
		_check("ordinary fire: " + label, bool(stagger_checks[label]))
	rows.ordinary_fire_stagger = stagger.measurements
	arena.stage.obstacles.assign(rocks)
	var failed := _failures()
	if failed.is_empty():
		await _performance()
	_check("crossbow field normal effective damage", shielded.enemies == 26 and shielded.initial_hp == 1626
		and shielded.nearest_m >= 27.0 and shielded.nearest_m <= 30.0 and shielded.loss_ratio >= 0.81
		and shielded.first_break != null and shielded.first_break <= 8.0 and shielded.breaks > 0
		and shielded.t35 != null and unshielded.t35 != null and shielded.t35 >= 1.30 * unshielded.t35
		and shielded.blocked_ratio >= 0.30 and shielded.damaging_hits > 0
		and shielded.hits == shielded.blocked + shielded.damaging_hits and unshielded.hits == unshielded.damaging_hits
		and _field_feedback_matches(shielded) and _field_feedback_matches(unshielded)
		and shielded.breaks == shielded.observed_guard_breaks
		and unshielded.blocked == 0 and unshielded.breaks == 0 and unshielded.observed_guard_breaks == 0)
	field["loss_ratio_no_shield_over_shield"] = float(unshielded.loss_ratio) / maxf(float(shielded.loss_ratio), 0.000001)
	field["t35_shield_over_no_shield"] = float(shielded.t35) / float(unshielded.t35) \
		if shielded.t35 != null and unshielded.t35 != null else null
	rows.field_normal_effective_damage = field
	failed = _failures()
	if not write_json(output, {"physics_fps": 60, "checks": checks, "measurements": rows}):
		push_error("Cannot write crossbow validation JSON: " + output)
		return 1
	if not failed.is_empty():
		push_error("Crossbow validation failed: " + JSON.stringify(failed))
		for name: String in rows:
			print("MEASURED crossbow_", name, ": ", JSON.stringify(_log_row(name)))
		return 1
	for name: String in rows:
		print("VALIDATED ", name if name in ["architecture_no_unit_branches", "ground_target_shapes", "ground_target_camera", "projectile_arc", "statuses"] else "crossbow_" + name, ": ", JSON.stringify(_log_row(name)))
	return 0


func _log_row(name: String) -> Dictionary:
	var result: Dictionary = rows[name]
	if name != "field_normal_effective_damage":
		return result
	var summary := result.duplicate(true)
	for group: String in ["shielded", "unshielded", "old_guard"]:
		summary[group].erase("per_target")
	return summary


func _roster() -> void:
	var initial: bool = arena.allies.size() == 22 and arena.enemies.size() == 26
	for unit: Unit in arena.allies:
		initial = initial and unit.archetype == &"crossbow" and unit.health == 95 and unit.guard_max == 0.0 			and unit.parts.magazine.get_parent() == unit.pose_weapon
	_reset(1)
	formation.order(Formation.Shape.ECHELON, NORTH * 8.0, NORTH, arena.raw_clock)
	var from := shooter.position
	_step()
	var speed := from.distance_to(shooter.position) / DT
	_check("22 imported living crossbows, 95 HP, 0 melee guard and live movement at 3.5 m/s",
		initial and _near(speed, 3.5, 0.001))
	rows.roster = {"troops": arena.allies.size(), "hp": shooter.max_health,
		"guard": shooter.guard_max, "mps": snappedf(speed, 0.001)}


func _normal() -> void:
	var original: Dictionary = regiment.attack
	regiment.attack = original.duplicate()
	regiment.attack.first_shot_spread = 0.0
	regiment.attack.cadence_spread = 0.0
	regiment.attack.shot_jitter = 0.0
	var reloads := []
	var burst := []
	var damage := 0
	var speed := 0.0
	for shape in [Formation.Shape.ECHELON, Formation.Shape.SKIRMISH]:
		_reset(1)
		_set_slots(shape, Vector3.ZERO)
		_enemy_at(enemy, NORTH * 8.0, PI)
		_step(56)
		var hits := _event_count(&"normal", false)
		damage = 1000 - enemy.health
		_step(100)
		var good := shots.size() >= 4
		var first := _interval(0, 1)
		var second := _interval(1, 2)
		var reload := _interval(2, 3)
		reloads.append(reload)
		burst = [first, second]
		speed = shots[0].velocity.length() if good else 0.0
		_check("both 0.15 s burst spacings and formation-specific reload",
			good and _near(first, 0.15) and _near(second, 0.15) 			and _near(reload, 2.02 if shape == Formation.Shape.ECHELON else 2.20, DT + 0.00001))
		_check("normal bolts fly at 35 m/s and land 7 each with weak stagger on hit two",
			_near(speed, 35.0, 0.001) and damage == 21 and hits == 3)
	_reset(1)
	_set_slots(Formation.Shape.ECHELON, Vector3(0, 0, 16))
	_enemy_at(enemy, shooter.position + NORTH * 28.15, PI)
	_step(35)
	var outside_range := shots.size()
	enemy.position = shooter.position + NORTH.rotated(Vector3.UP, deg_to_rad(61.0)) * 9.0
	_step(35)
	var outside_arc := shots.size() - outside_range
	enemy.position = shooter.position + NORTH.rotated(Vector3.UP, deg_to_rad(59.0)) * 9.0
	_step(25)
	var inside_arc := shots.size() - outside_range - outside_arc
	_check("range and firing arc reject outside targets and accept at 59 degrees",
		outside_range == 0 and outside_arc == 0 and inside_arc == 3)
	_reset(1)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	_enemy_at(enemy, NORTH * 8.0, PI)
	var weak_hit_number := 0
	for frame in 60:
		_step()
		if enemy.control_state == CombatControl.State.STAGGER_WEAK and weak_hit_number == 0:
			weak_hit_number = (1000 - enemy.health) / 7
	_check("weak stagger begins on the second hit, first hit deals seven",
		weak_hit_number == 2 and 1000 - enemy.health == 21)
	rows.normal = {"burst_intervals_s": burst, "reload_echelon_s_at_60Hz": reloads[0],
		"reload_skirmish_s": reloads[1], "damage_each": (1000 - enemy.health) / 3,
		"weak_stagger_hit_number": weak_hit_number, "projectile_mps": snappedf(speed, 0.01),
		"shots_at_28_15_m": outside_range, "shots_at_61_deg": outside_arc, "shots_at_59_deg": inside_arc}
	regiment.attack = original
	regiment.reset_gunners()
	var production: Dictionary = UnitData.REGIMENTS["crossbow"].attack
	regiment.attack = production.duplicate()
	var tick := 1.0 / Engine.physics_ticks_per_second
	var shape_reloads: Dictionary = production.reload_by_shape
	var openings: Array[Dictionary] = []
	for shape: Formation.Shape in [Formation.Shape.SKIRMISH, Formation.Shape.ECHELON]:
		var reload: float = shape_reloads.get(Formation.Shape.keys()[shape], production.reload)
		var base := tick * ceilf((reload - 0.000001) / tick)
		var first_limit := reload * float(production.first_shot_spread) + tick
		var spread: float = production.cadence_spread
		var jitter: float = production.shot_jitter
		var shots_per_burst: int = production.shots
		var interval: float = production.interval
		var factor := Vector2((1.0 - spread) * (1.0 - jitter), (1.0 + spread) * (1.0 + jitter))
		var limits := Vector2(base * factor.x - tick, base * factor.y + tick)
		var nominal_limits := Vector2(reload * factor.x - tick, reload * factor.y + tick)
		var sample := _stagger_sample(regiment, 5, shape, false, int(production.stagger_seed), 720, false)
		var by_shooter: Dictionary = {}
		for event: Array in sample.events:
			var index: int = event[1]
			if not by_shooter.has(index):
				by_shooter[index] = []
			by_shooter[index].append(int(event[0]) * tick)
		var firsts: Array[float] = []
		var within: Array[float] = []
		var between: Array[float] = []
		var complete := by_shooter.size() == 22
		for times: Array in by_shooter.values():
			complete = complete and times.size() >= 3 * shots_per_burst
			firsts.append(times[0])
			for i in range(1, times.size()):
				var gaps := between if i % shots_per_burst == 0 else within
				gaps.append(float(times[i]) - float(times[i - 1]))
		var ok := complete and not between.is_empty() and not within.is_empty()
		if ok:
			ok = firsts.min() >= 0.0 and firsts.max() <= first_limit + 0.000001 \
				and absf(within.min() - interval) <= tick + 0.000001 and absf(within.max() - interval) <= tick + 0.000001 \
				and between.min() >= limits.x - 0.000001 and between.max() <= limits.y + 0.000001
		_check("production reload and first/burst timing in " + Formation.Shape.keys()[shape],
			ok and shots_per_burst == 3 and base >= reload and base - reload < tick)
		openings.append({"shape": Formation.Shape.keys()[shape], "roster": by_shooter.size(),
			"first_min_max": [firsts.min(), firsts.max()], "burst_min_max": [within.min(), within.max()],
			"reload_min_max": [between.min(), between.max()], "nominal_bounds": [nominal_limits.x, nominal_limits.y],
			"schedule_bounds": [limits.x, limits.y], "first_limit": first_limit, "reload": reload, "base": base})
	rows.normal.production = openings
	regiment.attack = original
	regiment.reset_gunners()


func _ammo() -> void:
	_reset(22)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	_enemy_at(enemy, NORTH * 21.0, PI)
	_step(ceili(regiment.shoot_reload() * float(regiment.attack.first_shot_spread) / DT) + 20)
	var spent := 12 - regiment.ammo
	var volley := shots.size()
	regiment.projectiles.clear()
	for i in 66:
		regiment.fire(shooter, Vector3.UP * 0.8, NORTH, &"normal", 7, 28.0)
	var simultaneous := _active_count()
	_check("22 complete bursts debit exactly one round and the pool holds all 66 simultaneous arrows",
		spent == 1 and volley == 66 and simultaneous == 66 and regiment.fired_this_round == 0)
	_reset(1)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	regiment.ammo = 0
	_enemy_at(enemy, NORTH * 8.0, PI)
	_step(18)
	var absent := shots.size()
	enemy.position = NORTH * 1.35
	var hit_times: Array[float] = []
	var hp := enemy.health
	for frame in 195:
		_step()
		if enemy.health < hp:
			hit_times.append(arena.clock)
			hp = enemy.health
	var club_interval := snappedf(hit_times[1] - hit_times[0], 0.001) if hit_times.size() >= 2 else -1.0
	var club_damage := (1000 - enemy.health) / maxi(1, hit_times.size())
	_check("empty reserve stops ranged fire and switches to a 4 HP, 1.4 s stagger-free club",
		absent == 0 and shots.is_empty() and hit_times.size() >= 2 and club_damage == 4 		and _near(club_interval, 1.4, DT) and enemy.control_state == CombatControl.State.NONE)
	rows.ammo = {"volleys": volley / 3, "simultaneous_arrows": simultaneous,
		"reserve_spent": spent, "shots_when_empty": shots.size(),
		"club_damage": club_damage, "club_interval_s": club_interval}


func _projectiles() -> void:
	_reset(2)
	var friendly: Unit = arena.allies[1]
	var far: Unit = arena.enemies[1]
	friendly.position = NORTH * 2.0
	_enemy_at(enemy, NORTH * 4.0, PI)
	_enemy_at(far, NORTH * 7.0, PI)
	var collision_targets: Array[Unit] = [far, friendly, enemy]
	_fire_test(&"normal", NORTH, collision_targets)
	var hit_position: Vector3 = regiment.projectiles.hit_events[0].position if not regiment.projectiles.hit_events.is_empty() else Vector3.ZERO
	var remaining := _active_count()
	_check("arrow hits first enemy and returns to pool, passing through friend",
		enemy.health == 993 and far.health == 1000 and friendly.health == 95 and remaining == 0 		and _near(hit_position.length(), Vector3(0, 0.4, 3.68).length(), 0.001))
	_fire_test(&"normal", NORTH, [])
	var miss_resolved := _active_count() == 0
	var expire := regiment.projectiles.expire_events
	var range_event: bool = expire.size() == 1 and expire[0].reason == &"range" \
		and _near(Vector3(expire[0].position).z, -28.0, 0.001)
	_check("miss is returned to the same fixed-capacity pool at full range", miss_resolved
		and regiment.projectiles.arrows.size() == Projectiles.CAPACITY and range_event)
	regiment.projectiles.step(DT, arena.clock + 2.0, collision_targets)
	_check("hit and expire events expire after one second", regiment.projectiles.hit_events.is_empty() and expire.is_empty())
	rows.projectiles = {"first_enemy_damage": 1000 - enemy.health, "second_enemy_damage": 1000 - far.health,
		"friendly_damage": 95 - friendly.health, "contact_m": snappedf(-hit_position.z, 0.001),
		"arrows_after_hit": remaining, "arrows_after_miss": _active_count(), "pool_capacity": regiment.projectiles.arrows.size(), "range_expire_event": range_event}


func _shield() -> void:
	_reset(1)
	_enemy_at(enemy, NORTH * 4.0, deg_to_rad(70.0))
	var targets: Array[Unit] = [enemy]
	_fire_test(&"normal", NORTH, targets)
	var block_damage := 1000 - enemy.health
	var pool_cost := enemy.shot_guard_max - enemy.shot_guard
	enemy.rotation.y = deg_to_rad(71.0)
	_fire_test(&"normal", NORTH, targets)
	var side_damage := 1000 - enemy.health
	enemy.rotation.y = PI
	_fire_test(&"normal", NORTH, targets)
	var rear_damage := 1000 - enemy.health - side_damage
	enemy.rotation.y = 0
	var blocked_count := 1
	while enemy.shot_guard > 0.0 and blocked_count < 20:
		_fire_test(&"normal", NORTH, targets)
		blocked_count += 1
	_fire_test(&"normal", NORTH, targets)
	var depleted_damage := 1000 - enemy.health - side_damage - rear_damage
	var depletion := enemy.shot_guard
	var recovery: float = UnitData.PROJECTILES[&"normal"].on_block.shot_guard_break_recovery_delay
	enemy.advance_control(recovery - 0.01)
	var before_regen := enemy.shot_guard
	enemy.advance_control(0.11)
	var restored := enemy.shot_guard
	_check("70-degree front blocks and spends 8, 71-degree and rear take 7, four blocks break the shield",
		block_damage == 0 and pool_cost == 8.0 and side_damage == 7 and rear_damage == 7 and blocked_count == 4
		and depleted_damage == 7 and depletion == 0.0 and before_regen == 0.0 and _near(restored, 2.5, 0.05))
	var attacking := enemy.health
	enemy.action = Unit.Action.ATTACK
	_fire_test(&"normal", NORTH, targets)
	_check("shield cannot block while attacking", attacking - enemy.health == 7)
	enemy.action = Unit.Action.IDLE
	enemy._receive_control(CombatControl.State.STAGGER_WEAK, NORTH, 0.0, 1.5, false)
	var controlled := enemy.health
	_fire_test(&"normal", NORTH, targets)
	_check("shield cannot block while controlled", controlled - enemy.health == 7)
	_check("unit pools use the shield bearer values", enemy.shot_guard_max == 30.0 		and arena.boss.shot_guard_max == 60.0 and arena.hero.shot_guard_max == 60.0)
	rows.shield = {"front_deg": 70, "front_damage": block_damage, "guard_spent": pool_cost, "side_deg": 71,
		"side_damage": side_damage, "rear_damage": rear_damage, "blocks_before_depletion": blocked_count,
		"depleted_front_damage": depleted_damage, "before_recovery_s": recovery - 0.01,
		"guard_before_recovery": before_regen, "after_recovery_s": recovery + 0.10,
		"guard_after_recovery": snappedf(restored, 0.001)}


func _normal_shot_guard_across_bursts() -> void:
	_reset(1)
	var wall := _scheduled_normal_bursts(enemy, 6)
	var leader := _scheduled_normal_bursts(arena.boss, 8)
	_enemy_at(enemy, NORTH * 4.0)
	_scheduled_normal_bursts(enemy, 3)
	enemy.advance_control(2.60)
	var still_low := enemy.shot_guard
	enemy.advance_control(0.15)
	var restored := enemy.shot_guard
	_enemy_at(enemy, NORTH * 4.0)
	enemy.passive_guard = true
	enemy.spear_braced = true
	_fire_test(&"normal", NORTH, [enemy])
	var brace: Dictionary = regiment.projectiles.hit_events.back()
	var brace_free: bool = brace.block_reaction == &"brace_block" and enemy.shot_guard == 30.0
	enemy.passive_guard = false
	_enemy_at(enemy, NORTH * 4.0)
	_fire_test(&"rain", NORTH, [enemy], 7, NORTH * 4.0)
	var rain_unchanged := enemy.shot_guard == 27.0
	_check("normal_shot_guard_across_bursts", wall.map(func(hit: Dictionary) -> float: return hit.shield)
		== [22.0, 14.0, 6.0, 0.0, 0.0, 0.0]
		and wall[3].blocked and wall[3].damage == 0 and wall[3].breaks == 1
		and wall[4].damage == 7 and wall[5].damage == 7 and wall[5].burst_hits == 2
		and wall[5].control == CombatControl.State.STAGGER_WEAK and wall[5].control_age == 0.0
		and leader.map(func(hit: Dictionary) -> float: return hit.shield) == [52.0, 44.0, 36.0, 28.0, 20.0, 12.0, 4.0, 0.0]
		and still_low == 6.0 and _near(restored, 8.5, 0.05) and brace_free and rain_unchanged)
	rows.normal_shot_guard_across_bursts = {"wall": wall, "leader": leader, "guard_at_2_60": still_low,
		"guard_at_2_75": restored, "brace_free": brace_free, "rain_unchanged": rain_unchanged}


func _scheduled_normal_bursts(target: Unit, count: int) -> Array[Dictionary]:
	_enemy_at(target, NORTH * 4.0)
	regiment.projectiles.clear()
	var hits: Array[Dictionary] = []
	var burst: Projectiles.Burst
	var first_break := target.shot_break_reaction_total
	var clock := target.clock
	var fire_ticks: Array[int] = [0, 9, 18, 150, 159, 168, 300, 309]
	var next := 0
	for tick in fire_ticks[count - 1] + 30:
		if next < count and tick == fire_ticks[next]:
			if next % 3 == 0:
				burst = Projectiles.Burst.new()
			regiment.projectiles.fire(Vector3(0.0, 0.7, 0.0), NORTH, &"normal", 1, 7, 12.0, burst)
			next += 1
		target.advance_control(DT)
		var before := regiment.projectiles.hit_total
		regiment.projectiles.step(DT, clock + tick * DT, [target])
		if regiment.projectiles.hit_total > before:
			var hit: Dictionary = regiment.projectiles.hit_events.back()
			hits.append({"tick": tick, "shield": hit.guard_after, "blocked": hit.blocked,
				"damage": hit.direct_hp_loss, "breaks": target.shot_break_reaction_total - first_break,
				"burst_hits": burst.hits.get(target, 0), "control": target.control_state,
				"control_age": target.control_elapsed})
			if hits.size() == count:
				break
	return hits


func _rain() -> void:
	_rain_targeting()
	_rain_distribution()
	var stationary := _rain_dummies(&"stationary")
	var moving := _rain_dummies(&"moving")
	var intervening := _rain_dummies(&"intervening")
	_check("stationary: 13 unshielded dummies, at least 30% hits and at least 11 dummies hit",
		stationary.hit_fraction >= 0.30 and stationary.dummies_hit >= 11)
	_check("moving: all 13 dummies are in the rectangle at release and travel at 2 m/s with at least 20% hits",
		moving.hit_fraction >= 0.20 and moving.inside_at_every_release and moving.max_speed_error < 0.01)
	_check("intervening: five targets 3–10 m away receive no more than 2% of all arrows",
		intervening.hit_fraction <= 0.02 and intervening.nearest_gunner_m.min() >= 3.0
		and intervening.nearest_gunner_m.max() <= 10.0)
	_check("four alternate waves of 22 rotate over all 13 targets and land within the predicted jitter bounds",
		stationary.aimed_shots == 88 and moving.aimed_shots == 88 and intervening.aimed_shots == 0
		and stationary.max_aim_error_m < 0.001 and moving.max_aim_error_m < 0.001)
	rows.rain_dummy_hits = {"stationary": stationary, "moving": moving, "intervening": intervening}
	_rain_collision()
	rows.rain_threshold = _rain_threshold()


func _rain_targeting() -> void:
	var cancellation := {}
	var timeout_s := 0.0
	for method in ["RMB", "Esc", "1", "timeout"]:
		_reset(1)
		_key(KEY_1)
		_step()
		var started: bool = arena.ground_target.active and regiment.ammo == 12 and zone_volley.cooldown_left() == 0.0
		var aimed_at := float(arena.raw_clock)
		match method:
			"RMB":
				_mouse(MOUSE_BUTTON_RIGHT)
			"Esc":
				_key(KEY_ESCAPE)
			"1":
				_key(KEY_1)
			"timeout":
				_step(479)
				started = started and arena.ground_target.active
		_step()
		if method == "timeout":
			timeout_s = arena.raw_clock - aimed_at
		cancellation[method] = started and not arena.ground_target.active and regiment.ammo == 12 \
			and zone_volley.cooldown_left() == 0.0 and regiment.skill_id == &""
	_reset(1)
	_enemy_at(enemy, Vector3.RIGHT * 19.0)
	regiment.ammo = 1
	_key(KEY_1)
	_step()
	var no_ammo: bool = not arena.ground_target.active and arena.hud.feedback.text == "备弹不足"
	regiment.ammo = 12
	zone_volley.ready_at = arena.clock + 5.0
	_key(KEY_1)
	_step()
	var cooling: bool = not arena.ground_target.active and "5.0s" in arena.hud.feedback.text
	_reset(1)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	_enemy_at(enemy, NORTH * 8.0, PI)
	_key(KEY_1)
	_step(ceili(regiment.shoot_reload() * float(regiment.attack.first_shot_spread) / DT) + 20)
	var aimed_basic: bool = arena.ground_target.active and shots.size() == 3 and regiment.ammo == 12
	var routed := {}
	for key in [KEY_2, KEY_X, KEY_C, KEY_V, KEY_F1, KEY_F2, KEY_F3]:
		_reset(1)
		_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
		_key(KEY_1)
		_step()
		var orders := formation.order_number
		_key(key)
		if key == KEY_X:
			_key(key, false)
		_step()
		var action: bool
		match key:
			KEY_2: action = regiment.skill_id == &"low_volley" and regiment.ammo == 11
			KEY_C: action = formation.state == Formation.State.FOLLOW
			KEY_V: action = formation.state == Formation.State.FREE
			KEY_F3: action = formation.order_number == orders
			_: action = formation.order_number == orders + 1
		routed[OS.get_keycode_string(key)] = action and not arena.ground_target.active and zone_volley.cooldown_left() == 0.0
	_check("aiming enters free and RMB, Escape, 1 and 8 s timeout cancel it without spending",
		not cancellation.values().has(false) and _near(timeout_s, 8.0))
	_check("cooldown and insufficient ammo prevent aiming and have HUD reasons", no_ammo and cooling)
	_check("normal fire continues while aiming and other regiment commands act after cancellation",
		aimed_basic and not routed.values().has(false))
	rows.rain_targeting = {"cancel_no_cost": cancellation, "timeout_s": snappedf(timeout_s, 0.001),
		"insufficient_ammo_rejected": no_ammo, "cooldown_rejected": cooling,
		"normal_shots_while_aiming": 3 if aimed_basic else 0, "cancel_then_command": routed}


func _rain_distribution() -> void:
	_reset(22)
	regiment.random.seed = 104
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	for unit: Unit in arena.allies:
		unit.rotation.y = 0.0
	var prior_pitch: float = arena.pitch_offset
	arena.pitch_offset = -40.0
	arena.camera_target = arena.hero.position
	arena._update_camera(0.0)
	_key(KEY_1)
	_step()
	var center := regiment.free_center()
	var target: GroundTarget = arena.ground_target
	var hud_aiming: bool = "左键确认落点" in arena.hud.regiment_label.text
	target.aim_from_ray(center + NORTH + Vector3.UP * 3.0, Vector3.DOWN, center)
	var near_range := center.distance_to(target.point)
	var near_clamped := target.clamped
	target.aim_from_ray(center + NORTH * 35.0 + Vector3.UP * 3.0, Vector3.DOWN, center)
	var far_range := center.distance_to(target.point)
	var far_clamped := target.clamped
	for i in 54:
		_step()
		arena._update_camera(DT)
		arena._update_ground_target()
	var aim_view: float = arena.aim_view
	var selected := target.selection()
	var slots := formation.assigned.duplicate()
	var reserve := regiment.ammo
	_mouse(MOUSE_BUTTON_LEFT)
	var hero_attacks := int(arena.requests.has("attack") or arena.hero.action == Unit.Action.ATTACK)
	var cast_at := float(arena.clock)
	var spent := reserve - regiment.ammo
	arena.pitch_offset = prior_pitch
	var zone_held := _rain_zone_matches(selected)
	var hud_windup := zone_volley.status_text() == "拔栓"
	var gunner_counts := {}
	var shot_times: Array[float] = []
	var heading_error := 0.0
	var weapon_error := 0.0
	var hud_rain := false
	var expiries: Array[Dictionary] = []
	var last_expire := regiment.projectiles.expire_total
	while regiment.phase != &"reloading" and arena.clock < cast_at + 3.0:
		_step()
		zone_held = zone_held and _rain_zone_matches(selected)
		hero_attacks += int(arena.hero.action == Unit.Action.ATTACK)
		last_expire = _rain_expiries(expiries, last_expire)
		if regiment.phase == &"raining":
			hud_rain = hud_rain or zone_volley.status_text() == "箭雨"
		if shots.is_empty() or not _near(shots.back().time, arena.clock):
			continue
		if shot_times.is_empty():
			for unit: Unit in arena.allies:
				var forward := (Vector3(selected.center) - unit.position).slide(Vector3.UP)
				heading_error = maxf(heading_error, rad_to_deg(unit.basis.z.angle_to(forward)))
		shot_times.append(arena.clock)
		var shot_index := shots.size() - 22
		for unit: Unit in regiment.gunners:
			if shot_index >= 0 and _near(unit.last_shot_at, arena.clock):
				gunner_counts[unit] = int(gunner_counts.get(unit, 0)) + 1
				weapon_error = maxf(weapon_error, rad_to_deg(unit.pose_weapon.global_basis.z.angle_to(shots[shot_index].velocity)))
				shot_index += 1
	var reload_at := float(zone_volley.phase_started_at)
	var hud_reload := zone_volley.status_text().begins_with("换匣")
	var edge := shooter
	for unit: Unit in arena.allies:
		if unit.position.x > edge.position.x:
			edge = unit
	edge.position += Vector3.RIGHT * 3.5
	var before := edge.position
	_step()
	var reload_speed := before.distance_to(edge.position) / DT
	var lift := 0.0
	var magazine_m := 0.0
	while regiment.phase == &"reloading" and arena.clock < reload_at + 3.0:
		zone_held = zone_held and _rain_zone_matches(selected)
		lift = maxf(lift, shooter.magazine_out)
		magazine_m = maxf(magazine_m, shooter.parts.magazine.position.y - shooter.pose_driver.magazine_home.y)
		last_expire = _rain_expiries(expiries, last_expire)
		_step()
	var reload_time := float(arena.clock) - reload_at
	var reload_shots := shots.filter(func(shot: Dictionary) -> bool: return shot.time >= reload_at - 0.000001).size()
	var last_shot := float(shot_times.back()) if not shot_times.is_empty() else -INF
	var cooldown := zone_volley.ready_at - last_shot
	var cadence: Array[float] = []
	for wave in range(1, shot_times.size()):
		cadence.append(snappedf(shot_times[wave] - shot_times[wave - 1], 0.001))
	var counts := PackedInt32Array(gunner_counts.values())
	counts.sort()
	_check("aim range clamps to 4 and 22 m, aim camera passes 0.9 and confirmation never attacks",
		near_clamped and far_clamped and _near(near_range, 4.0, 0.001) and _near(far_range, 22.0, 0.001)
		and aim_view > 0.9 and hero_attacks == 0 and not arena.ground_target.active and hud_aiming)
	_check("windup turns every gunner within 10 degrees without moving formation slots",
		heading_error <= 10.0 and slots == formation.assigned)
	_check("casts cost two rounds and launch eight waves of 22 after 0.4 s at 0.25 s intervals",
		spent == 2 and shots.size() == 176 and counts.size() == 22 and counts[0] == 8 and counts[21] == 8
		and shot_times.size() == 8 and _near(shot_times[0] - cast_at, 0.4) and cadence.count(0.25) == 7)
	_check("weapon aligns with the real launch angle", shots.size() == 176 and weapon_error <= 1.0)
	_check("rectangle is available from windup through reload, clears after it, and all phase labels display",
		zone_held and regiment.zone.is_empty() and regiment.phase == &"" and hud_windup and hud_rain and hud_reload)
	_check("reload begins after 0.25 s, takes 2.5 s without firing and moves at 1.75 m/s, with 0.112 m lift",
		_near(reload_at - last_shot, 0.25) and _near(reload_time, 2.5) and _near(reload_speed, 1.75, 0.003)
		and reload_shots == 0 and _near(lift, 1.0) and _near(magazine_m, 0.112))
	_check("cooldown starts at the last shot and lasts 14 s", _near(cooldown, 14.0))
	rows.rain_cast = {"aim_view": aim_view, "near_m": near_range, "far_m": far_range, "confirm_attacks": hero_attacks,
		"windup_s": shot_times[0] - cast_at if not shot_times.is_empty() else -1.0,
		"max_facing_error_deg": heading_error, "max_weapon_error_deg": weapon_error,
		"reserve_spent": spent, "arrows": shots.size(), "arrows_per_gunner": counts, "wave_intervals_s": cadence,
		"zone_lifecycle": zone_held and regiment.zone.is_empty(), "rain_s": reload_at - cast_at - 0.4,
		"reload_delay_s": reload_at - last_shot, "reload_s": reload_time, "reload_mps": reload_speed,
		"reload_shots": reload_shots, "magazine_lift_m": magazine_m, "cooldown_s": cooldown}
	_rain_ballistics(selected, expiries)


func _rain_zone_matches(selected: Dictionary) -> bool:
	var zone: Dictionary = regiment.zone
	return zone.get("shape") == &"rect" and zone.get("size") == Vector2(10, 6) \
		and zone.get("center") == selected.center and zone.get("heading") == selected.heading \
		and zone.get("half_width") == 5.0 and zone.get("half_depth") == 3.0


func _rain_expiries(events: Array[Dictionary], previous: int) -> int:
	var current := regiment.projectiles.expire_total
	var recent := regiment.projectiles.expire_events
	for i in range(maxi(0, recent.size() - (current - previous)), recent.size()):
		var event: Dictionary = recent[i]
		if event.kind == &"rain":
			events.append(event)
	return current


func _rain_ballistics(zone: Dictionary, expiries: Array) -> void:
	var cells: Array[int] = []
	cells.resize(15)
	cells.fill(0)
	var inside := 0
	var flight_error := 0.0
	var impact_error := 0.0
	var apex_error := 0.0
	var min_apex := INF
	var range_count := 0
	var forward: Vector3 = zone.heading
	var across := Vector3.UP.cross(forward)
	var center: Vector3 = zone.center
	var remaining := expiries.duplicate()
	for shot in shots:
		var origin: Vector3 = shot.position
		var landing: Vector3 = shot.landing
		var velocity: Vector3 = shot.velocity
		var gravity: float = shot.gravity
		var distance := (landing - origin).slide(Vector3.UP).length()
		var expected_time := 0.9 + 0.025 * distance
		var apex := velocity.y ** 2 / (2.0 * gravity)
		apex_error = maxf(apex_error, absf(apex - clampf(5.0 + 0.15 * distance, 6.0, 8.5)))
		if distance >= 8.0:
			range_count += 1
			min_apex = minf(min_apex, apex)
		var index := -1
		var closest := INF
		for i in remaining.size():
			var distance_to := landing.distance_to(remaining[i].position)
			if distance_to < closest:
				closest = distance_to
				index = i
		if index < 0:
			continue
		var impact: Dictionary = remaining.pop_at(index)
		var point: Vector3 = impact.position
		impact_error = maxf(impact_error, closest)
		# Launch occurs before the projectile step on its first physics tick.
		var observed := float(impact.time) - float(shot.time) + DT
		flight_error = maxf(flight_error, maxf(absf(observed - expected_time), absf(float(shot.flight) - expected_time)))
		if impact.reason == &"ground" and GroundTarget.contains(zone, point, 0.3):
			inside += 1
		var local := point - center
		var column := floori((local.dot(across) + 5.0) / 2.0)
		var row := floori((local.dot(forward) + 3.0) / 2.0)
		if column >= 0 and column < 5 and row >= 0 and row < 3:
			cells[row * 5 + column] += 1
	var fraction := float(inside) / maxi(1, shots.size())
	_check("all 176 rain arrows land at their solved targets within 0.05 m and expected flight time within 0.02 s",
		expiries.size() == 176 and impact_error < 0.05 and flight_error < 0.02)
	_check("rain apex meets the formula and is at least 6 m above launch beyond 8 m",
		range_count > 0 and min_apex >= 6.0 - 0.00001 and apex_error < 0.001)
	_check("97% or more land inside the expanded rectangle and the 15 cells each have at least 6, max/min at most 2.5",
		fraction >= 0.97 and cells.min() >= 6 and float(cells.max()) / maxi(1, cells.min()) <= 2.5)
	rows.rain_ballistics = {"ground_impacts": expiries.size(), "max_flight_error_s": flight_error,
		"max_landing_error_m": impact_error, "min_apex_at_8m_or_more_m": min_apex, "max_apex_error_m": apex_error,
		"arrows_at_8m_or_more": range_count, "expanded_zone_fraction": fraction, "grid_counts": cells,
		"grid_min": cells.min(), "grid_max": cells.max()}


func _rain_dummies(scenario: StringName) -> Dictionary:
	const SEED := 3104
	const SPEED := 2.0
	_reset(22)
	regiment.random.seed = 104
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var center := regiment.free_center() + NORTH * 14.0
	var zone := {"shape": &"rect", "center": center, "heading": NORTH, "size": Vector2(10, 6)}
	var random := RandomNumberGenerator.new()
	random.seed = SEED
	var moving := scenario == &"moving"
	var intervening := scenario == &"intervening"
	var dummies: Array[Unit] = []
	var positions: Array[Vector3] = []
	var layout := []
	var nearest_ranges: Array[float] = []
	var profiles: Array[Dictionary] = []
	var spacing := INF
	for i in (5 if intervening else 13):
		var dummy: Unit = arena.enemies[i]
		var at := center + Vector3((i % 5 - 2) * 1.30 + random.randf_range(-0.04, 0.04), 0.0,
			(floori(i / 5.0) - 1) * 1.35 + random.randf_range(-0.04, 0.04))
		if intervening:
			at = Vector3((i - 2) * 1.45, 0.0, -4.3 - i * 1.25)
			var nearest := INF
			for gunner: Unit in arena.allies:
				nearest = minf(nearest, at.distance_to(gunner.position))
			nearest_ranges.append(nearest)
		elif moving:
			at.x -= 2.1
		_enemy_at(dummy, at, PI)
		profiles.append(dummy.profile)
		dummy.profile = dummy.profile.duplicate()
		dummy.profile.shield = false
		for other in positions:
			spacing = minf(spacing, at.distance_to(other))
		positions.append(at)
		layout.append([at.x, at.z])
		dummies.append(dummy)
	if not intervening:
		_check("seeded dummy layout has 13 targets spaced at least 1.2 m", spacing >= 1.2 and dummies.size() == 13)
	regiment.issue(1, zone)
	var largest_speed_error := 0.0
	var all_inside := true
	var count := 0
	var aimed_shots := 0
	var max_aim_error := 0.0
	var speed := SPEED if moving else 0.0
	for frame in 241:
		for dummy in dummies:
			# The test subjects keep their prescribed motion even when hit.
			dummy.control_push = Vector3.ZERO
			dummy.recoil = Vector3.RIGHT * SPEED if moving else Vector3.ZERO
		_step()
		if moving:
			for i in dummies.size():
				var measured := (dummies[i].position.x - positions[i].x) / DT
				largest_speed_error = maxf(largest_speed_error, absf(measured - SPEED))
				positions[i] = dummies[i].position
		if shots.size() > count:
			if not intervening:
				for dummy in dummies:
					all_inside = all_inside and GroundTarget.contains(zone, dummy.position)
				if (shots.size() / 22) % 2 == 0:
					for index in range(count, shots.size()):
						var shot: Dictionary = shots[index]
						var landing: Vector3 = shot.landing
						var expected := dummies[aimed_shots % dummies.size()].position + Vector3.RIGHT * speed * float(shot.flight)
						max_aim_error = maxf(max_aim_error, _outside_aim_jitter(landing, expected, center))
						aimed_shots += 1
			count = shots.size()
	var hits := []
	var total := 0
	var hit_dummies := 0
	var damage_multiple := true
	for i in dummies.size():
		var dummy := dummies[i]
		dummy.profile = profiles[i]
		var damage := 1000 - dummy.health
		var arrows := floori(damage / 5.0)
		damage_multiple = damage_multiple and damage % 5 == 0
		hits.append(arrows)
		total += arrows
		hit_dummies += int(arrows > 0)
	_check("dummy scene resolves a full 176-arrow cast with 5 damage per hit and all shots grounded or consumed",
		count == 176 and damage_multiple and not regiment.projectiles.has_flying())
	return {"seed": SEED, "targets_xz_m": layout, "minimum_spacing_m": spacing, "hits_per_dummy": hits,
		"arrows": count, "hits": total, "dummies_hit": hit_dummies, "hit_fraction": float(total) / maxi(1, count),
		"inside_at_every_release": all_inside, "max_speed_error": largest_speed_error, "nearest_gunner_m": nearest_ranges,
		"aimed_shots": aimed_shots, "max_aim_error_m": max_aim_error}


func _outside_aim_jitter(landing: Vector3, expected: Vector3, center: Vector3) -> float:
	var limit := Vector3(5.5, 0.0, 3.5)
	var jitter := Vector3(0.25, 0.0, 0.25)
	var low := (expected - center - jitter).clamp(-limit, limit)
	var high := (expected - center + jitter).clamp(-limit, limit)
	var local := landing - center
	return local.distance_to(local.clamp(low, high))


func _rain_collision() -> void:
	_reset(1)
	var targets: Array[Unit] = [enemy]
	var landing := NORTH * 8.0
	_enemy_at(enemy, NORTH * 0.1, PI)
	_fire_test(&"rain", NORTH, targets, 5, landing)
	var rising_hits := _event_count(&"rain", false)
	_enemy_at(enemy, landing + Vector3.RIGHT * 0.35, PI)
	_fire_test(&"rain", NORTH, targets, 5, landing)
	var inner_damage := 1000 - enemy.health
	_enemy_at(enemy, landing + Vector3.RIGHT * 0.45, PI)
	_fire_test(&"rain", NORTH, targets, 5, landing)
	var outer_damage := 1000 - enemy.health
	_check("rain passes through an enemy at launch, hits 0.35 m from its descending path, and misses at 0.45 m",
		rising_hits == 0 and inner_damage == 5 and outer_damage == 0)
	rows.rain_collision = {"ascending_hits": rising_hits, "damage_at_0_35m": inner_damage, "damage_at_0_45m": outer_damage}


func _rain_threshold() -> Dictionary:
	_reset(1)
	_enemy_at(enemy, NORTH * 8.0, PI)
	var targets: Array[Unit] = [enemy]
	var lockout: StringName = UnitData.PROJECTILES[&"rain"].on_hit[0].lockout
	enemy.rotation.y = 0.0
	_fire_test(&"rain", NORTH, targets, 5, enemy.position)
	var shield_spent := enemy.shot_guard_max - enemy.shot_guard
	var shield_held := enemy.health == 1000 and _near(shield_spent, 3.0)
	enemy.rotation.y = PI
	_fire_test(&"rain", NORTH, targets, 5, enemy.position)
	enemy.advance_control(0.35)
	_fire_test(&"rain", NORTH, targets, 5, enemy.position)
	enemy.advance_control(0.35)
	var previous := enemy.statuses.until(lockout)
	_fire_test(&"rain", NORTH, targets, 5, enemy.position)
	var trigger_at := enemy.statuses.until(lockout)
	var lockout_duration := trigger_at - enemy.clock
	var triggered := enemy.control_state == CombatControl.State.STAGGER and trigger_at > previous
	var slow_duration := enemy.statuses.until(&"slowed") - enemy.clock
	var percent := (1.0 - enemy.status_velocity(Vector3.RIGHT * 3.0).length() / 3.0) * 100.0
	enemy.advance_control(0.2)
	for i in 3:
		_fire_test(&"rain", NORTH, targets, 5, enemy.position)
	var repeats := int(enemy.statuses.until(lockout) != trigger_at)
	enemy.advance_control(1.81)
	for i in 3:
		_fire_test(&"rain", NORTH, targets, 5, enemy.position)
	var retrigger := enemy.statuses.until(lockout) > trigger_at
	_check("a front shield stops rain damage, spends 3 shot guard and does not count toward the threshold",
		shield_held and previous == -INF)
	_check("three hits within 1 s give normal stagger and 35% slow for 1.5 s, can retrigger only after 2 s",
		triggered and _near(percent, 35.0, 0.01) and repeats == 0 and retrigger and _near(slow_duration, 1.5)
		and _near(lockout_duration, 2.0))
	return {"stagger_hits": 3 if triggered else 0, "slow_percent": snappedf(percent, 0.01), "shield_spent": shield_spent,
		"slow_s": snappedf(slow_duration, 0.001), "lockout_s": snappedf(lockout_duration, 0.001),
		"repeats_within_2_s": repeats, "retriggered": retrigger}


func _pin() -> void:
	_reset(1)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	_enemy_at(enemy, NORTH * 5.0)
	_key(KEY_2)
	_step()
	var issued := arena.clock as float
	var cooldown := low_volley.cooldown_left()
	var initial := shooter.position
	_step(46)
	var pin_damage := 1000 - enemy.health
	var standing_guard := enemy.shot_guard
	var shot_time := snappedf(shots[0].time - issued, 0.001) if not shots.is_empty() else -1.0
	var height := snappedf(shots[0].position.y, 0.001) if not shots.is_empty() else -1.0
	var still := shooter.position.distance_to(initial)
	_check("1 reserve buys a 0.45 s low volley that bypasses a standing shield",
		regiment.ammo == 11 and shots.size() == 1 and _near(shot_time, 0.45) and _near(height, 0.4) 		and pin_damage == 10 and standing_guard == 30 and _near(cooldown, 13.0) and still <= 0.001)
	var braced: Unit = arena.spawn("shield_spear", NORTH * 4.0, 135, 0.0)
	braced.team = -1
	braced.spear_braced = true
	var brace_targets: Array[Unit] = [braced]
	_fire_test(&"pin", NORTH, brace_targets, 10)
	var braced_damage := 135 - braced.health
	var braced_guard := braced.shot_guard
	_check("ground arrow is fully stopped by a front braced shield without touching either guard pool",
		braced_damage == 0 and braced_guard == 40 and braced.guard_value == 40 and not braced.is_pinned())
	regiment.projectiles.clear()
	arena.units.erase(braced)
	braced.free()
	enemy.move_speed = 5.2
	enemy.action = Unit.Action.RUN
	var targets: Array[Unit] = [enemy]
	_fire_test(&"pin", NORTH, targets, 10)
	var sprint_control := enemy.control_state
	var duration := enemy.statuses.until(&"pinned") - enemy.clock
	var capped := enemy.status_velocity(NORTH * 5.2).length()
	var stopped := enemy.move_speed
	enemy.advance_control(3.49)
	var still_pinned := enemy.is_pinned()
	enemy.advance_control(0.02)
	var unpinned := not enemy.is_pinned()
	_check("sprint is interrupted with weak stagger and movement stays capped through 3.49 s",
		sprint_control == CombatControl.State.STAGGER_WEAK and _near(duration, 3.5) and _near(capped, Unit.WALK_SPEED)
		and stopped <= Unit.WALK_SPEED and still_pinned and unpinned)
	rows.pin = {"windup_s": shot_time, "arrow_height_m": height, "standing_shield_damage": pin_damage,
		"braced_damage": braced_damage, "braced_arrow_guard": braced_guard, "pin_s": snappedf(duration, 0.001),
		"run_attempt_mps": 5.2, "capped_mps": snappedf(capped, 0.001),
		"sprint_interrupted": int(sprint_control == CombatControl.State.STAGGER_WEAK),
		"drift_while_kneeling_m": still, "cooldown_s": snappedf(cooldown, 0.001)}


func _formations() -> void:
	_reset(22)
	_key(KEY_F1)
	_step()
	var flank := formation.heading.cross(Vector3.UP)
	var ranks := _ranks(flank)
	var widths := ranks.map(func(rank: Array) -> int: return rank.size())
	var column := _difference(ranks[0], 0, 1)
	var depth := _rank_depth()
	var stagger := absf(float(ranks[1][0]) - float(ranks[0][0]))
	_key(KEY_F2)
	_step()
	var aside := _ranks(flank)
	var checker := _difference(aside[0], 0, 1)
	var min_spacing := INF
	for a: Vector3 in formation.slots:
		for b: Vector3 in formation.slots:
			if a != b:
				min_spacing = minf(min_spacing, a.distance_to(b))
	var splash := formation.area_damage_multiplier
	var before := formation.order_number
	_key(KEY_F3)
	_step()
	var f3_orders := formation.order_number - before
	_key(KEY_X)
	_key(KEY_X, false)
	_step()
	_key(KEY_X)
	_step()
	_key(KEY_X, false)
	_step()
	var cycle = formation.shape
	var choices := 0
	for choice: Control in formation._hud._choices:
		choices += int(choice.visible)
	_check("echelon has 8/7/7 with 1.05 m columns, 1 m ranks and half-cell shift",
		widths == [8, 7, 7] and _near(column, 1.05) and _near(depth, 1.0) and _near(stagger, 0.525))
	_check("skirmish is staggered at 1.6 m with splash 0.6; F3 ignored and X cycles back to F1 with two choices",
		_near(checker, 1.60) and _near(min_spacing, 1.60) and _near(splash, 0.60)
		and f3_orders == 0 and cycle == Formation.Shape.ECHELON and choices == 2)
	rows.formations = {"echelon_ranks": widths, "column_m": column, "rank_m": depth, "offset_m": snappedf(stagger, 0.001),
		"skirmish_spacing_m": checker, "minimum_skirmish_m": snappedf(min_spacing, 0.001),
		"area_damage_factor": splash, "F3_orders": f3_orders, "double_X_shape": cycle, "visible_choices": choices}


func _movement() -> void:
	_reset(1)
	shooter.position = Vector3(0.0, 0.0, 15.0)
	_enemy_at(enemy, Vector3(0.0, 0.0, -16.0), PI)
	_key(KEY_V)
	var start := shooter.position.distance_to(enemy.position)
	_step(135)
	var stop := shooter.position.distance_to(enemy.position)
	var after := shooter.position
	_step(ceili(regiment.shoot_reload() * float(regiment.attack.first_shot_spread) / DT) + 1)
	var held := shooter.position.distance_to(after)
	_check("free attack approaches from outside 28 m, then shoots and holds at 24 m",
		_near(start, 31.0) and _near(stop, 24.0, 0.02) and held < 0.01 and not shots.is_empty())
	_reset(1)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	_enemy_at(enemy, NORTH * 1.3)
	_step(52)
	var distance := shooter.position.length()
	var slot: Vector3 = formation.assigned[shooter]
	var error := slot.distance_to(shooter.position)
	enemy.position = shooter.position + NORTH * 1.3
	_step(30)
	_check("crowded bounder moves the assigned slot by 1.5 m and cannot retreat again within 4 s",
		_near(slot.length(), 1.5, 0.001) and error <= Formation.SLOT_EPSILON and slot == formation.assigned[shooter])
	rows.movement = {"free_start_m": start, "free_stop_m": snappedf(stop, 0.001),
		"free_hold_drift_m": snappedf(held, 0.001), "retreat_m": snappedf(distance, 0.001), "retreat_slot_m": snappedf(slot.length(), 0.001)}


func _poses() -> void:
	_reset(2)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	for control in [CombatControl.State.STAGGER_WEAK, CombatControl.State.STAGGER, CombatControl.State.STUN,
			CombatControl.State.KNOCKBACK, CombatControl.State.KNOCKDOWN, CombatControl.State.LAUNCH]:
		shooter.clear_control(false)
		shooter.arrow_damage(2, NORTH, control)
		_step(ceili(CombatControl.TIMES[control] / DT) + 10)
	shooter.arrow_damage(shooter.health, NORTH, CombatControl.State.NONE)
	_step(155)
	_check("crossbow and magazine stay above the floor and outside the torso through normal, skill, control and death frames",
		pose_samples > 2000 and lowest >= 0.017 and body_gap >= 0.0)
	rows.poses = {"samples": pose_samples, "min_ground_m": snappedf(lowest, 0.0001),
		"min_body_clearance_m": snappedf(body_gap, 0.0001)}


func _performance() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var regular := await _benchmark_pair(false)
	var shielded := await _benchmark_pair(true)
	_check("rendered benchmark sampled both rosters with 22 allies and 26 enemies and continuous three-round shooting",
		regular.sampled and shielded.sampled)
	_check("crossbow mean frame time is at most shield spear × 1.15 + 0.2 ms",
		regular.within_limit and shielded.within_limit)
	rows.performance = regular
	rows.performance.live_shield = shielded
	rows.performance.merge({"allies_each": 22, "enemies_each": 26, "gpu": RenderingServer.get_video_adapter_name(),
		"viewport_px": [arena.get_window().size.x, arena.get_window().size.y]})


func _benchmark_pair(live_shield: bool) -> Dictionary:
	var ranged_runs: Array[Dictionary] = []
	var baseline_runs: Array[Dictionary] = []
	# Sample both orders to reduce the effect of renderer warm-up and GPU clock drift.
	for use_ranged in [true, false, false, true]:
		var sample := await _benchmark_run(use_ranged, live_shield)
		print("MEASURED crossbow_sample: ", JSON.stringify(sample))
		if use_ranged:
			ranged_runs.append(sample)
		else:
			baseline_runs.append(sample)
	var ranged_stats := _benchmark_average(ranged_runs)
	var baseline_stats := _benchmark_average(baseline_runs)
	var limit := float(baseline_stats.frame_ms) * 1.15 + 0.2
	var sampled := true
	for sample in ranged_runs:
		sampled = sampled and sample.arrows >= 132 and sample.frames > 60
		if live_shield:
			sampled = sampled and sample.blocked > 0 and sample.breaks > 0 and sample.live_targets == 26
	for sample in baseline_runs:
		sampled = sampled and sample.frames > 60
	return {"crossbow": ranged_stats, "shield_spear": baseline_stats, "limit_ms": limit,
		"crossbow_runs": ranged_runs, "shield_spear_runs": baseline_runs, "sampled": sampled,
		"within_limit": float(ranged_stats.frame_ms) <= limit}


func _benchmark_run(use_ranged: bool, live_shield: bool) -> Dictionary:
	if arena.regiment is Ranged:
		arena.regiment.projectiles.queue_free()
	arena.regiment_fx.queue_free()
	arena.combat_fx.queue_free()
	formation.set_unformed(Formation.State.FOLLOW)
	for unit: Unit in arena.allies:
		arena.units.erase(unit)
		unit.queue_free()
	arena.allies.clear()
	# Drain the validation scene before starting a clean instance of each workload.
	await arena.get_tree().process_frame
	var benchmark_key := "crossbow" if use_ranged else UnitData.DEFAULT_REGIMENT
	arena.regiment_definition = UnitData.REGIMENTS[benchmark_key]
	var random := RandomNumberGenerator.new()
	random.seed = 104
	arena._spawn_allies(random)
	while arena.allies.size() > 22:
		var extra: Unit = arena.allies.pop_back()
		arena.units.erase(extra)
		extra.queue_free()
	arena._setup_regiment()
	formation.set_playable_shapes(Formation.resolve_shapes(arena.regiment_definition.shapes))
	_benchmark_layout()
	if live_shield:
		for unit: Unit in arena.enemies:
			unit.ai_ready_at = INF
	var ranged := arena.regiment as Ranged
	if ranged:
		ranged.projectiles.launched.connect(_on_launch)
	arena.set_physics_process(true)
	var reactions := [Vector2i.ZERO]
	var sample := await _measure(func() -> int: return benchmark_shots,
		func() -> void:
			reactions[0] = _shot_reaction_counters()
			if ranged:
				ranged.measure_projectiles = true)
	arena.set_physics_process(false)
	var delta: Vector2i = _shot_reaction_counters() - reactions[0]
	sample.blocked = delta.x
	sample.breaks = delta.y
	sample.live_targets = arena.enemies.filter(func(unit: Unit) -> bool: return unit.health > 0).size()
	sample.live_shield = live_shield
	sample.ranged = use_ranged
	if ranged:
		ranged.measure_projectiles = false
		sample.projectile_usecs = ranged.projectile_usecs
		sample.projectile_physics_frames = ranged.projectile_steps
	return sample


func _benchmark_average(samples: Array[Dictionary]) -> Dictionary:
	var frames := 0
	var arrows := 0
	var elapsed_ms := 0.0
	var projectile_usecs := 0
	var projectile_steps := 0
	for sample in samples:
		frames += int(sample.frames)
		arrows += int(sample.arrows)
		elapsed_ms += float(sample.frame_ms) * int(sample.frames)
		projectile_usecs += int(sample.get("projectile_usecs", 0))
		projectile_steps += int(sample.get("projectile_physics_frames", 0))
	var result := {"frames": frames, "arrows": arrows, "frame_ms": elapsed_ms / frames,
		"fps": snappedf(frames * 1000.0 / elapsed_ms, 0.01), "wall_s": snappedf(elapsed_ms / 1000.0, 0.001)}
	if projectile_steps > 0:
		result.projectile_us_per_physics_frame = float(projectile_usecs) / projectile_steps
		result.projectile_us_per_render_frame = float(projectile_usecs) / frames
		result.projectile_physics_frames = projectile_steps
	return result


func _benchmark_layout() -> void:
	arena.hero.position = Vector3(0.0, 0.0, 7.0)
	arena.prior_position = arena.hero.position
	arena.hero.rotation.y = PI
	arena.yaw = 0.0
	arena.zoom_offset = 8.0
	arena.pitch_offset = 13.0
	arena.camera_target = arena.hero.position
	for i in arena.enemies.size():
		var unit: Unit = arena.enemies[i]
		var col: int = i % 7
		var row := floori(i / 7.0)
		_clean(unit, 4000)
		unit.position = Vector3((col - 3.0) * 1.6, 0.0, -8.8 - row * 1.45)
		unit.rotation.y = 0.0
		unit.ai_ready_at = 0.0
	for unit: Unit in arena.allies:
		_clean(unit, 4000)
		unit.ai_ready_at = 0.0
	formation.update_roster()
	_set_slots(Formation.Shape.ECHELON, Vector3(0, 0, 0.0))
	arena._set_capture(false)


func _reset(count: int) -> void:
	shots.clear()
	regiment.projectiles.clear()
	if regiment.active_skill:
		regiment.active_skill.finish()
	arena.ground_target.cancel()
	arena.input_capture.right_held = false
	regiment.zone.clear()
	_clean(arena.hero, arena.hero.max_health)
	regiment.ammo = regiment.ammo_max
	regiment.fired_this_round = 0
	zone_volley.ready_at = 0.0
	low_volley.ready_at = 0.0
	regiment.retreat_ready_at = 0.0
	regiment.next_retreat_scan_at = 0.0
	formation.cancel_input()
	regiment.set_unformed(Formation.State.FOLLOW)
	formation.x_shape = Formation.Shape.ECHELON
	arena.hero.position = Vector3(0.0, 0.0, 8.0)
	arena.prior_position = arena.hero.position
	arena.hero.rotation.y = PI
	arena.yaw = 0.0
	arena.requests.clear()
	arena.hitstop = 0.0
	regiment.reset_gunners()
	for i in arena.allies.size():
		var unit: Unit = arena.allies[i]
		_clean(unit, 95 if i < count else 0)
		unit.rotation.y = PI
		unit.ai_ready_at = 0.0
		unit.last_shot_at = -INF
		unit.shot_recoil_age = INF
		Ranged.clear_pose(unit)
	for unit: Unit in arena.enemies:
		_clean(unit, 0)
		unit.position = Vector3(0.0, 0.0, -15.0)
		unit.ai_ready_at = INF
	formation.update_roster()
	for unit: Unit in arena.allies:
		unit.position = arena.hero.position + arena.hero.basis * unit.formation
		if unit.health > 0:
			unit.pose(0.0, 0.0)


func _step(frames := 1) -> void:
	for frame in frames:
		arena._physics_process(DT)
		for unit: Unit in arena.allies:
			if unit.visible:
				_sample_pose(unit)


func _sample_pose(unit: Unit) -> void:
	var weapon: MeshInstance3D = unit.parts.weapon
	var magazine: MeshInstance3D = unit.parts.magazine
	var body: MeshInstance3D = unit.parts.body
	var weapon_box := weapon.get_aabb()
	var magazine_box := magazine.get_aabb()
	var torso_front := body.get_aabb().end.z
	var body_inverse := body.global_transform.affine_inverse()
	lowest = minf(lowest, (weapon.global_transform * weapon_box).position.y)
	lowest = minf(lowest, (magazine.global_transform * magazine_box).position.y)
	body_gap = minf(body_gap, ((body_inverse * weapon.global_transform) * weapon_box).position.z - torso_front)
	body_gap = minf(body_gap, ((body_inverse * magazine.global_transform) * magazine_box).position.z - torso_front)
	pose_samples += 1


func _fire_test(kind: StringName, direction: Vector3, targets: Array[Unit], damage := 7, landing := Vector3.INF) -> void:
	regiment.projectiles.fire(Vector3(0.0, 0.4, 0.0), direction, kind, 1, damage, 28.0, null, landing)
	for i in 120:
		regiment.projectiles.step(DT, arena.clock + i * DT, targets)
		if _active_count() == 0:
			break


func _on_launch(arrow: Projectiles.Arrow) -> void:
	benchmark_shots += 1
	shots.append({"time": arena.clock, "position": arrow.position, "velocity": arrow.velocity, "kind": arrow.kind,
		"gravity": arrow.gravity, "landing": arrow.landing, "flight": arrow.flight_left})


func _active_count() -> int:
	return regiment.projectiles.arrows.filter(func(arrow: Projectiles.Arrow) -> bool: return arrow.alive).size()


func _event_count(kind: StringName, blocked: bool) -> int:
	return regiment.projectiles.hit_events.filter(func(event: Dictionary) -> bool: return event.kind == kind and event.blocked == blocked).size()


func _interval(a: int, b: int) -> float:
	return snappedf(shots[b].time - shots[a].time, 0.001) if shots.size() > b else -1.0


func _interval_in(times: Array[float], a: int, b: int, expected: float) -> bool:
	return times.size() > b and _near(times[b] - times[a], expected)


func _ranks(flank: Vector3) -> Array:
	var by_depth := {}
	for slot: Vector3 in formation.slots:
		var depth := snappedf(slot.dot(formation.heading), 0.001)
		if not by_depth.has(depth):
			by_depth[depth] = []
		by_depth[depth].append(slot.dot(flank))
	var depths := by_depth.keys()
	depths.sort()
	depths.reverse()
	var result := []
	for depth in depths:
		var values: Array = by_depth[depth]
		values.sort()
		result.append(values)
	return result


func _rank_depth() -> float:
	var depths := []
	for slot: Vector3 in formation.slots:
		var depth := snappedf(slot.dot(formation.heading), 0.001)
		if depth not in depths:
			depths.append(depth)
	depths.sort()
	return _difference(depths, 0, 1)


func _difference(values: Array, a: int, b: int) -> float:
	return snappedf(float(values[b]) - float(values[a]), 0.001) if values.size() > b else -1.0


func _near(value: float, expected: float, tolerance := 0.0001) -> bool:
	return absf(value - expected) <= tolerance


func _architecture() -> void:
	var files := ["unit.gd", "arena.gd", "hud.gd", "formation.gd", "riding.gd", "horse.gd", "regiments/mounted_regiment.gd", "systems/ground_target.gd", "systems/projectiles.gd",
		"fx/regiment_fx.gd", "fx/combat_fx.gd", "fx/ink_canvas.gd", "systems/statuses.gd", "systems/ground_hazards.gd",
		"regiments/ranged_regiment.gd", "skills/zone_volley.gd", "skills/timed_volley.gd",
		"regiment_behavior.gd", "regiments/melee_regiment.gd", "skills/regiment_skill.gd",
		"skills/brace.gd", "skills/shield_advance.gd", "skills/roll_assault.gd", "skills/parry_stance.gd",
		"poses/blade_shield_pose.gd", "tests/showcase.gd", "regiment_replay.gd", "regiment_validate.gd"]
	var allowed := {
		'&"crossbow": "res://scripts/poses/crossbow_pose.gd",': "pose archetype table",
		"var commander: bool:": "data-derived flag read by protected overhead bars",
	}
	var fixture_lines := [
		'roster_ready = roster_ready and ally.kind == "shield_spear" and ally.team == 1 and ally.health == 135',
		'probe.setup("shield_spear", 135, 0.0)',
	]
	var regex := RegEx.create_from_string("\\b(shield_spear|crossbow|wall_guard|commander|light_cav|steppe_pony|fire_archer|rattan_infantry)\\b")
	var results := {}
	var missing := 0
	var unexpected := 0
	for file in files:
		var path := "res://scripts/" + String(file)
		if not FileAccess.file_exists(path):
			missing += 1
		var count := int(regex.search(String(file)) != null)
		var exceptions := []
		for line in FileAccess.get_file_as_string(path).split("\n"):
			if regex.search(line) == null:
				continue
			if file == "unit.gd" and allowed.has(line.strip_edges()):
				exceptions.append(allowed[line.strip_edges()])
			elif file == "regiment_validate.gd" and line.strip_edges().trim_suffix(String.chr(92)).strip_edges() in fixture_lines:
				exceptions.append("既有盾矛卫夹具")
			else:
				count += 1
		unexpected += count
		results[file] = {"unexpected_matches": count, "allowed_matches": exceptions}
	_check("generic files contain zero unit key branches", missing == 0 and unexpected == 0)
	rows.architecture_no_unit_branches = {"files": results, "branch_count": unexpected, "missing_files": missing}


## 通用落点瞄准的镜头：进入瞄准后抬高、拉远；取消后回到原视角（不依赖任何兵种技能）。
func _aim_camera() -> void:
	var step := 1.0 / 60.0
	for i in 90:
		arena._update_camera(step)
	var base_distance: float = arena.camera_distance
	var base_pitch: float = arena._camera_pitch()
	arena.begin_ground_target(9, {"shape": &"circle", "size": Vector2(3, 0), "min_range": 4.0,
		"max_range": 20.0, "timeout": 8.0})
	var half_s_distance := 0.0
	for i in 60:
		arena._update_camera(step)
		if i == 29:
			half_s_distance = arena.camera_distance
	var aim_distance: float = arena.camera_distance
	var aim_pitch: float = arena._camera_pitch()
	arena.ground_target.cancel()
	for i in 60:
		arena._update_camera(step)
	var back_distance: float = arena.camera_distance
	var back_pitch: float = arena._camera_pitch()
	for i in 60:
		arena._update_camera(step)
	_check("ground aiming raises the camera by the configured pitch and pulls it back, then restores the view after cancel",
		aim_pitch - base_pitch > arena.AIM_VIEW_PITCH * 0.9 and aim_distance - base_distance > arena.AIM_VIEW_DISTANCE * 0.85
		and half_s_distance - base_distance > arena.AIM_VIEW_DISTANCE * 0.5
		and absf(back_pitch - base_pitch) < 0.5 and absf(back_distance - base_distance) < 0.15
		and arena.aim_view == 0.0 and absf(arena._camera_pitch() - base_pitch) < 0.01)
	rows.ground_target_camera = {"base_pitch_deg": base_pitch, "aim_pitch_deg": aim_pitch,
		"base_distance_m": base_distance, "aim_distance_m": aim_distance, "distance_after_0_5s_m": half_s_distance,
		"pitch_1s_after_cancel_deg": back_pitch, "distance_1s_after_cancel_m": back_distance}


func _ground_shapes() -> void:
	var target := GroundTarget.new()
	var accepted := {}
	for shape in [&"circle", &"rect", &"cone"]:
		var dimensions: Vector2 = {&"circle": Vector2(3, 0), &"rect": Vector2(8, 3),
			&"cone": Vector2(5, PI / 4.0)}[shape]
		target.begin(1, {"shape": shape, "size": dimensions, "min_range": 4.0, "max_range": 20.0, "timeout": 8.0})
		target.aim_from_ray(Vector3(0, 3, -30), Vector3.DOWN, Vector3.ZERO)
		var far := target.clamped and target.point.is_equal_approx(NORTH * 20.0)
		target.aim_from_ray(Vector3(0, 3, -1), Vector3.DOWN, Vector3.ZERO)
		var near_range := target.clamped and target.point.is_equal_approx(NORTH * 4.0)
		target.aim_from_ray(Vector3(-8, 4, 0), Vector3.DOWN, Vector3.ZERO)
		var raw := not target.clamped and target.point.is_equal_approx(Vector3.LEFT * 8.0)
		var zone := target.selection()
		var ahead := target.heading
		var side := Vector3.UP.cross(ahead)
		var inside: bool
		var outside: bool
		match shape:
			&"circle":
				inside = GroundTarget.contains(zone, target.point + side * 3.0)
				outside = not GroundTarget.contains(zone, target.point + ahead * 3.01)
			&"rect":
				inside = GroundTarget.contains(zone, target.point + side * 4.0 + ahead * 1.5)
				outside = not GroundTarget.contains(zone, target.point + side * 4.01) \
					and not GroundTarget.contains(zone, target.point + ahead * 1.51)
			&"cone":
				inside = GroundTarget.contains(zone, target.point + (ahead + side).normalized() * 5.0)
				outside = not GroundTarget.contains(zone, target.point + side) \
					and not GroundTarget.contains(zone, target.point + ahead * 5.01) \
					and not GroundTarget.contains(zone, target.point - ahead)
		accepted[shape] = far and near_range and raw and inside and outside
		target.cancel()
	_check("circle, oriented rectangle and cone accept their boundaries and clamp reticle range to 4–20 m",
		not accepted.values().has(false))
	rows.ground_target_shapes = {"shapes": accepted, "min_m": 4, "max_m": 20, "unclamped_m": 8}


func _projectile_arc() -> void:
	var spec := {"speed": 26.0, "gravity": 60.0,
		"apex": {"base": 1.8, "per_m": 0.12, "min": 2.5, "max": 4.5}}
	var origin := Vector3.UP * 1.14
	var passed := true
	var values := []
	for distance: float in [8.0, 20.0]:
		var landing := origin.slide(Vector3.UP) + NORTH * distance
		var velocity := Projectiles.launch_velocity(origin, landing, spec)
		var gravity := Projectiles.arc_gravity(origin, landing, spec)
		var ground_time := (velocity.y + sqrt(velocity.y ** 2 + 2.0 * gravity * origin.y)) / gravity
		var ground := origin + velocity * ground_time - Vector3.UP * (0.5 * gravity * ground_time ** 2)
		var error := ground.distance_to(landing)
		var rise := velocity.y ** 2 / (2.0 * gravity)
		var expected := clampf(1.8 + 0.12 * distance, 2.5, 4.5)
		passed = passed and error < 0.05 and _near(rise, expected, 0.001)
		values.append({"range_m": distance, "landing_error_m": snappedf(error, 0.00001),
			"apex_above_launch_m": snappedf(rise, 0.001), "expected_apex_m": expected})
	_check("generic projectile arc reaches 8 m and 20 m within 0.05 m and matches its configured apex", passed)
	rows.projectile_arc = {"samples": values}


func _statuses() -> void:
	var status := Statuses.new()
	status.clock = 10.0
	status.apply(&"sample", 1.5, {&"factor": 0.65})
	var applied := status.has(&"sample") and _near(status.until(&"sample"), 11.5) \
		and _near(status.param(&"sample", &"factor"), 0.65)
	var first := status.count_in_window(&"hits", 1.0)
	status.clock = 10.4
	var second := status.count_in_window(&"hits", 1.0)
	status.clock = 11.0
	var inclusive := status.count_in_window(&"hits", 1.0)
	status.clock = 11.5
	var pruned := status.count_in_window(&"hits", 1.0)
	var expired := not status.has(&"sample") and status.param(&"sample", &"factor") == null
	status.clear()
	var cleared := status.until(&"sample") == -INF and status.count_in_window(&"hits", 1.0) == 1
	_check("timed status applies, exposes parameters and expiry, prunes a moving window and clears",
		applied and expired and cleared and [first, second, inclusive, pruned] == [1, 2, 3, 2])
	rows.statuses = {"applied": applied, "until_s": 11.5, "expired": expired, "cleared": cleared,
		"window_counts": [first, second, inclusive, pruned]}
