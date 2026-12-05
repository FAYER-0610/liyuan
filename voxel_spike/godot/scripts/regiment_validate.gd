extends RefCounted

const CombatControl = preload("res://scripts/control.gd")
const Formation = preload("res://scripts/formation.gd")
const SpearPose = preload("res://scripts/poses/spear_shield_pose.gd")
const Regiment = preload("res://scripts/regiments/melee_regiment.gd")
const SkillReplay = preload("res://scripts/skill_replay.gd")
const Stage = preload("res://scripts/stage.gd")
const Unit = preload("res://scripts/unit.gd")
const DT := 1.0 / 60.0
const START := Vector3(0, 0, 10)

class InputFixture extends SkillReplay:
	func prepare(_arena: Node3D) -> Error:
		return OK

	func input(_arena: Node3D, _at: float) -> void:
		pass

	func finish_if_due(_arena: Node3D) -> void:
		pass

var arena: Node3D
var script_input := InputFixture.new()
var hero: Unit
var formation: Formation
var regiment: Regiment
var soldier: Unit
var enemy: Unit
var checks: Array[Dictionary] = []
var measured := {}


func run(host: Node3D, output: String) -> String:
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(1280, 800)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	host.add_child(view)
	var scene := load("res://arena.tscn") as PackedScene
	arena = scene.instantiate()
	arena.skill_replay = script_input
	view.add_child(arena)
	arena.set_process(false)
	arena.set_physics_process(false)
	hero = arena.hero
	formation = arena.formation
	regiment = arena.regiment
	soldier = arena.allies[0]
	enemy = arena.enemies[0]
	var roster_ready: bool = arena.units.size() == 51 and arena.allies.size() == 24
	for ally: Unit in arena.allies:
		var spawn_at := hero.position + hero.basis * ally.formation
		roster_ready = roster_ready and ally.kind == "shield_spear" and ally.team == 1 and ally.health == 135 \
			and ally.guard_max == 40 and ally.position.is_equal_approx(spawn_at)
	_check("24 shield spears in the default 6 × 4 roster, 135 HP and 40 guard", roster_ready)
	measured.roster = {"units": arena.units.size(), "shield_spears": arena.allies.size(), "hp_each": soldier.health, "guard_each": soldier.guard_max}
	arena.stage.obstacles.clear()
	_formations()
	_basic_combat()
	_auto_attack()
	_brace_variants()
	_brace_defence()
	_advance_order()
	_commands()
	_command_headings()
	_x_memory()
	_x_placement()
	_player_shapes_only()
	_pose_clearance()
	_march_carry()
	_hero_passes_allies()
	_body_spacing()
	view.queue_free()
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		return "Cannot create regiment validation directory"
	var file := FileAccess.open(output.path_join("regiment_validation.json"), FileAccess.WRITE)
	if file == null:
		return "Cannot save regiment validation"
	file.store_string(JSON.stringify({"fps": 60, "measurements": measured, "checks": checks}, "\t", false) + "\n")
	var failure := checks.filter(func(row: Dictionary) -> bool: return not row.passed)
	if not failure.is_empty():
		return "Regiment validation failed: " + JSON.stringify(failure) + " " + JSON.stringify(measured)
	print("VALIDATED regiment roster: 24 shield spears, 135 HP, 40 guard; three playable layouts and internal wedge geometry at 24 and 17 soldiers")
	print("VALIDATED regiment brace: %.3f s lower, %.3f s rise, %.3f s cooldown, %.3f m locked drift, %.2f m/s repel after %.3f m" %
		[measured.brace.lower_s, measured.brace.rise_s, measured.brace.cooldown_s, measured.brace.drift_m,
			measured.brace.incoming_mps, measured.brace.stop_m])
	var panel: Dictionary = measured.brace.shield
	print("VALIDATED brace shield: %.3f m forward, %.3f m max lateral, %.1f deg pitch, %.3f m tip height, %.3f m tip reach" %
		[panel.min_center_forward_m, panel.max_center_lateral_m, panel.max_plane_deg, panel.max_tip_height_m, panel.max_tip_forward_m])
	print("VALIDATED regiment advance: %.3f m, %.3f m/s, max %.3f m slot drift, %.3f m forward knockback, %d/%d at front, %.3f s cooldown" %
		[measured.advance.path_m, measured.advance.speed_mps, measured.advance.drift_m, measured.advance.knockback_m,
			measured.advance.front_count, measured.advance.target_count, measured.advance.cooldown_s])
	print("VALIDATED regiment spear carry: %.2f deg rearward march, %.2f deg idle, idle butt %.3f m above ground" %
		[measured.carry.march_elevation_deg, measured.carry.idle_elevation_deg, measured.carry.idle_butt_m])
	print("VALIDATED regiment auto attack: ", JSON.stringify(measured.auto_attack))
	print("VALIDATED hero passes allies: ", JSON.stringify(measured.hero_passes_allies))
	print("VALIDATED regiment command headings: ", JSON.stringify(measured.command_headings))
	print("VALIDATED regiment X memory: ", JSON.stringify(measured.x_memory))
	print("VALIDATED regiment X placement: ", JSON.stringify(measured.x_placement))
	print("VALIDATED regiment player shapes: %d input snapshots, %d wedge states, %d visible placement choices" %
		[measured.player_shapes.snapshots, measured.player_shapes.wedge_states, measured.player_shapes.visible_choices])
	print("VALIDATED regiment: %d/%d checks" % [checks.size(), checks.size()])
	return ""


func _reset(count: int = Formation.CAPACITY) -> void:
	regiment.follow()
	regiment.skill(&"brace").remaining = 0.0
	regiment.skill(&"shield_advance").remaining = 0.0
	regiment.skill(&"brace").repel_hits = 0
	formation.follow()
	formation.x_shape = Formation.Shape.LINE
	arena.requests.clear()
	arena.buffered_action = ""
	arena.input_capture.right_held = false
	arena.hitstop = 0.0
	arena.yaw = 0.0
	arena.camera_target = START
	arena.ground_velocity = Vector3.ZERO
	script_input.move = Vector3.ZERO
	script_input.guard = false
	hero.position = START
	hero.rotation.y = PI
	hero.health = 4000
	hero.action = Unit.Action.IDLE
	hero.guard_pressed = false
	hero.clear_control(false)
	arena.prior_position = hero.position
	for foe: Unit in arena.enemies:
		_clean(foe, 0)
		foe.ai_ready_at = INF
	for i in arena.allies.size():
		var ally: Unit = arena.allies[i]
		_clean(ally, 135 if i < count else 0)
		ally.ai_ready_at = 0.0
		ally.ai_delay = 0.0
		ally.rotation.y = PI
	formation.update_roster()
	for ally: Unit in arena.allies:
		ally.position = START + hero.basis * ally.formation
	arena.riding._return_to_foot()
	arena.riding.b_cooldown = 0.0
	arena.riding.horse.hide()


func _clean(unit: Unit, hp: int) -> void:
	unit.clear_control(false)
	unit.spear_braced = false
	unit.spear_brace_weight = 0.0
	unit.recoil = Vector3.ZERO
	unit.control_push = Vector3.ZERO
	unit.ai_target = null
	unit.spear_scan_at = -INF
	unit.spear_return_at = -INF
	unit.spear_brace_target = Vector3.ZERO
	unit.guard_value = unit.guard_max
	unit.guard_hit_at = -INF
	unit.guard_pressed = false
	unit.guard_ai_until = -INF
	unit.action = Unit.Action.IDLE
	unit.health = hp


func _step(frames: int = 1) -> void:
	for frame in frames:
		arena._physics_process(DT)


func _order(number: int) -> void:
	arena.queue_action("regiment_%d" % number)
	_step()


func _formations() -> void:
	measured.formations = []
	var keys := {Formation.Shape.LINE: KEY_F1, Formation.Shape.SQUARE: KEY_F2, Formation.Shape.RING: KEY_F3}
	for count in [24, 17]:
		for shape in Formation.SHAPE_NAMES.size():
			_reset(count)
			if shape == Formation.Shape.WEDGE:
				# Keep testing the retained geometry without routing through player input.
				formation.order(Formation.Shape.WEDGE, START + Vector3.FORWARD * 4.0, Vector3.FORWARD, arena.raw_clock)
			else:
				_key(keys[shape], true)
			_step(350)
			var near := 0
			var maximum := 0.0
			var heading_error := 0.0
			var centroid := Vector3.ZERO
			var slot_metadata := true
			var outer := 0
			for ally: Unit in formation.assigned:
				var data := formation.slot_data(ally)
				var slot: Vector3 = data.position
				var direction: Vector3 = data.direction
				var error := slot.distance_to(ally.position)
				maximum = maxf(maximum, error)
				heading_error = maxf(heading_error, rad_to_deg(ally.basis.z.angle_to(direction)))
				near += int(error < 0.50)
				centroid += slot / float(count)
				outer += int(slot.distance_squared_to(formation.center) > 3.6)
				slot_metadata = slot_metadata and data.issued_at == formation.issued_at and (data.arrived == (error <= Formation.SLOT_EPSILON))
			var detail := {"shape": Formation.SHAPE_NAMES[shape], "living": count, "near": near,
				"max_error_m": maximum, "heading_error_deg": heading_error, "slot_metadata": slot_metadata}
			_check("%s with %d living occupies at least 90 percent at the correct heading" % [Formation.SHAPE_NAMES[shape], count],
				formation.shape == shape and formation.assigned.size() == count and near >= ceili(count * 0.90)
				and heading_error < 3.0 and centroid.distance_to(formation.center) < 0.2 and slot_metadata)
			if shape == Formation.Shape.LINE:
				var coordinates: Array[float] = []
				for slot in formation.slots:
					coordinates.append(slot.x)
				coordinates.sort()
				var exact := formation.center.is_equal_approx(START)
				for i in range(1, coordinates.size()):
					exact = exact and absf(coordinates[i] - coordinates[i - 1] - 0.75) < 0.002
				_check("F1 single rank centered with 0.75 m spacing at " + str(count), exact)
			elif shape == Formation.Shape.SQUARE:
				_check("F2 center is 2 m ahead at " + str(count), formation.center.is_equal_approx(START + Vector3.FORWARD * 2.0))
			elif shape == Formation.Shape.RING:
				var radial := true
				for slot in formation.slots:
					var radius := slot.distance_to(formation.center)
					radial = radial and (absf(radius - 2.3) < 0.001 or absf(radius - 1.5) < 0.001)
				_check("F3 radial rings have proportional counts and fixed radii at " + str(count), radial and outer == roundi(count * 14.0 / 24))
				detail["outer"] = outer
				detail["inner"] = count - outer
			measured.formations.append(detail)
	_reset()
	_key(KEY_F1)
	_step()
	_key(KEY_X, true)
	_step(24)
	var visited := [formation.selection]
	for i in 3:
		_key(KEY_D, true)
		visited.append(formation.selection)
	_check("D wraps through line, square and ring in placement", visited == [
		Formation.Shape.LINE, Formation.Shape.SQUARE, Formation.Shape.RING, Formation.Shape.LINE])
	_key(KEY_A)
	_key(KEY_X, false)
	_mouse(MOUSE_BUTTON_LEFT)
	_step()
	_key(KEY_X, true)
	_key(KEY_X, false)
	_step()
	_check("Quick X uses the last confirmed preview after a ring order",
		formation.shape == Formation.Shape.RING and formation.x_shape == Formation.Shape.RING)
	_reset()
	script_input.move = Vector3.FORWARD
	_step(110)
	var followed := 0
	for ally: Unit in arena.allies:
		followed += int(ally.position.distance_to(hero.position + hero.basis * ally.formation) < 0.5)
	_check("24 slots travel in the four rows behind the hero", followed >= 22)
	measured.follow_slots = followed


func _basic_combat() -> void:
	_reset()
	soldier.position = Vector3(0, 0, 0)
	soldier.rotation.y = 0.0
	_clean(enemy, 100)
	enemy.position = Vector3.BACK * 1.88
	arena._strike(soldier, [enemy], regiment)
	_check("Overhand thrust hits at 1.88 m for 8 HP and weak stagger", enemy.health == 92 and enemy.control_state == CombatControl.State.STAGGER_WEAK)
	_clean(enemy, 100)
	enemy.position = Vector3.BACK.rotated(Vector3.UP, deg_to_rad(36.0)) * 1.7
	arena._strike(soldier, [enemy], regiment)
	enemy.position = Vector3.BACK * 2.12
	arena._strike(soldier, [enemy], regiment)
	_check("Overhand thrust rejects targets beyond 35 degrees or 2.10 m", enemy.health == 100)
	soldier.request_attack()
	soldier.advance(0.119, 0.0)
	var before_release := not soldier.strike
	soldier.advance(0.001, 0.0)
	var on_release := soldier.strike
	soldier.advance(0.25, 0.0)
	_check("Overhand thrust releases at 0.12 s and recovers 0.25 s later", before_release and on_release and soldier.action == Unit.Action.IDLE)
	_clean(soldier, 1000)
	var front := soldier.damage(100, Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(70.0)), CombatControl.State.STAGGER_WEAK)
	var guard_after := soldier.guard_value
	soldier.advance_control(1.90)
	_check("Passive guard covers 70 degrees and uses shared 25/s recharge", front == -1 and guard_after == 30 and soldier.guard_value >= 39.999)
	var back := soldier.damage(100, Vector3.BACK, CombatControl.State.STAGGER_WEAK)
	_check("Passive guard takes 100 percent damage and weak stagger from the back", back == 100 and soldier.health == 900 \
		and soldier.control_state == CombatControl.State.STAGGER_WEAK)
	_clean(soldier, 1000)
	soldier.request_attack()
	_check("Passive guard is down during a thrust", soldier.damage(100, Vector3.FORWARD, CombatControl.State.STAGGER_WEAK) == 100)


func _auto_attack() -> void:
	measured.auto_attack = {}
	var battle: Dictionary = measured.auto_attack
	var flank := _line_attack(50.0, 1.80)
	battle.standing_50 = flank
	_check("Standing line hits its 50 degree target and returns to the slot heading within 1 s",
		flank.hit_s >= 0.0 and flank.hit_s <= 1.50 and flank.return_s >= 0.40 - DT and flank.return_s <= 1.0 and flank.return_error_deg < 3.0
		and flank.max_body_yaw_deg > 40.0 and flank.max_body_yaw_deg <= 60.01)
	var outside := _line_attack(70.0, 1.80)
	battle.standing_70 = outside
	_check("Standing line ignores the 70 degree target", outside.attacks == 0 and outside.damage == 0 and outside.max_body_yaw_deg <= 0.01)
	battle.standing_2m = _line_attack(0.0, 2.0)
	battle.standing_2_4m = _line_attack(50.0, 2.4)
	battle.standing_2_8m = _line_attack(0.0, 2.8)
	_check("Standing line strikes at 2 m, tracks without striking at 2.4 m, and cannot strike at 2.8 m",
		battle.standing_2m.hit_s >= 0.0 and battle.standing_2_4m.attacks == 0 and battle.standing_2_4m.max_body_yaw_deg > 40.0
		and battle.standing_2_8m.attacks == 0 and battle.standing_2_8m.damage == 0)
	var braced := _line_attack(35.0, 1.90, true)
	battle.braced_35 = braced
	_check("Braced line strikes at 35 degrees with its spear and keeps body and shield still", braced.hit_s >= 0.0 and braced.hit_s <= 1.5
		and braced.max_body_yaw_deg <= 1.0 and braced.aim_error_deg <= 8.0 and braced.max_shield_yaw_deg <= 1.0
		and braced.tip_to_target_m <= arena.UNIT_RADIUS and braced.return_error_deg <= 3.0 and braced.shaft_crossings == 0)
	battle.braced_50 = _line_attack(50.0, 1.90, true)
	_check("Braced line ignores the 50 degree target", battle.braced_50.attacks == 0 and battle.braced_50.damage == 0)
	battle.braced_tip = _line_attack(0.0, 2.60, true)
	_check("Braced tip range can hit past the body range", battle.braced_tip.hit_s >= 0.0)
	_check("All standing soldiers stay within 0.02 m of their settled positions when turning", flank.max_slot_drift_m <= 0.02)
	battle.rear_rank = _rear_rank_attack()
	_check("An ally standing between the rear rank and an enemy does not block the spear",
		battle.rear_rank.front_distance_m > 0.0 and battle.rear_rank.front_distance_m < battle.rear_rank.range_m
		and battle.rear_rank.hit_s >= 0.0 and battle.rear_rank.damage == 8)

	_reset()
	_key(KEY_F3)
	_step(230)
	var ring_hits := {}
	var directions := {"north": Vector3.FORWARD, "east": Vector3.RIGHT, "south": Vector3.BACK, "west": Vector3.LEFT}
	var targets := {}
	for cardinal: String in directions:
		var foe: Unit = arena.enemies[targets.size()]
		_clean(foe, 100)
		foe.position = formation.center + directions[cardinal] * 3.9
		targets[cardinal] = foe
		ring_hits[cardinal] = -1.0
	for t in 120:
		_step()
		for cardinal: String in targets:
			if ring_hits[cardinal] < 0.0 and targets[cardinal].health < 100:
				ring_hits[cardinal] = (t + 1) * DT
	battle.ring_hit_s = ring_hits
	_check("Standing ring strikes in all four cardinal directions within 2 s",
		ring_hits.values().all(func(time: float) -> bool: return time >= 0.0 and time <= 2.0))


func _line_attack(angle: float, reach: float, braced := false) -> Dictionary:
	_reset()
	_key(KEY_F1)
	_step(230)
	var edge: Unit = formation.assigned.keys()[0]
	for ally: Unit in formation.assigned:
		if ally.position.x < edge.position.x:
			edge = ally
	if braced:
		_order(1)
		_step(36)
	var settled := {}
	for ally: Unit in formation.assigned:
		settled[ally] = ally.position
	var heading: Vector3 = formation.assigned_directions[edge]
	var shield_normal := edge.shield.global_basis.x.normalized()
	_clean(enemy, 100)
	enemy.position = edge.position + heading.rotated(Vector3.UP, deg_to_rad(angle)) * reach
	var result := {"angle_deg": angle, "range_m": edge.position.distance_to(enemy.position), "hit_s": -1.0, "damage": 0, "attacks": 0,
		"max_body_yaw_deg": 0.0, "max_shield_yaw_deg": 0.0, "max_slot_drift_m": 0.0, "aim_error_deg": -1.0,
		"return_s": -1.0, "return_error_deg": -1.0, "tip_to_target_m": -1.0}
	for t in 90:
		var already_attacking := edge.action == Unit.Action.ATTACK
		var hp := enemy.health
		_step()
		if not already_attacking and edge.action == Unit.Action.ATTACK:
			result.attacks += 1
		result.max_body_yaw_deg = maxf(result.max_body_yaw_deg, rad_to_deg(heading.angle_to(edge.basis.z)))
		result.max_shield_yaw_deg = maxf(result.max_shield_yaw_deg, _flat_angle(shield_normal, edge.shield.global_basis.x))
		for ally: Unit in settled:
			result.max_slot_drift_m = maxf(result.max_slot_drift_m, ally.position.distance_to(settled[ally]))
		if result.hit_s < 0.0 and edge.strike and enemy.health < hp and edge.ai_target == enemy and regiment.in_thrust_range(edge, enemy):
			result.hit_s = (t + 1) * DT
			var shaft := edge.weapon_tip() - edge.pose_weapon.to_global(SpearPose.BUTT)
			result.aim_error_deg = _flat_angle(shaft, enemy.position - edge.position)
			var gap := enemy.position - edge.weapon_tip()
			result.tip_to_target_m = Vector2(gap.x, gap.z).length()
			if braced:
				result.shaft_crossings = _brace_spear_crossings()
	result.damage = 100 - enemy.health
	_clean(enemy, 0)
	for t in 60:
		_step()
		var direction := edge.pose_weapon.global_basis.z if braced else edge.basis.z
		var error := _flat_angle(heading, direction)
		if result.return_s < 0.0 and error < 3.0:
			result.return_s = (t + 1) * DT
			result.return_error_deg = error
	return result


func _rear_rank_attack() -> Dictionary:
	_reset()
	_key(KEY_F2)
	_step(250)
	var front: Unit
	var rear: Unit
	var nearest := INF
	var northern_edge := INF
	for ally: Unit in formation.assigned:
		var slot: Vector3 = formation.assigned[ally]
		northern_edge = minf(northern_edge, slot.z)
		ally.ai_ready_at = INF
	for ally: Unit in formation.assigned:
		var slot: Vector3 = formation.assigned[ally]
		if absf(slot.z - northern_edge) < 0.01 and absf(slot.x) < nearest:
			front = ally
			nearest = absf(slot.x)
	var position_at: Vector3 = formation.assigned[front] + Vector3.BACK * Formation.SPACING
	for ally: Unit in formation.assigned:
		var slot: Vector3 = formation.assigned[ally]
		if slot.distance_squared_to(position_at) < 0.0001:
			rear = ally
			break
	_clean(enemy, 100)
	enemy.position = rear.position + Vector3.FORWARD * 2.06
	rear.ai_ready_at = 0.0
	var result := {"front_distance_m": front.position.distance_to(rear.position), "range_m": rear.position.distance_to(enemy.position),
		"hit_s": -1.0, "damage": 0}
	for t in 90:
		_step()
		if rear.strike and enemy.health < 100:
			result.hit_s = (t + 1) * DT
			result.damage = 100 - enemy.health
			break
	return result


func _flat_angle(a: Vector3, b: Vector3) -> float:
	return absf(rad_to_deg(Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z))))


func _key(key: Key, pressed: bool = true) -> void:
	var input := InputEventKey.new()
	input.physical_keycode = key
	input.pressed = pressed
	arena._handle_gameplay_input(input, true)


func _mouse(button: MouseButton, pressed: bool = true) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	arena._handle_gameplay_input(event, true)


func _brace_variants() -> void:
	var drift := 0.0
	var panel := {"min_center_forward_m": INF, "max_center_lateral_m": 0.0, "min_plane_deg": INF,
		"max_plane_deg": 0.0, "max_tip_height_m": 0.0, "min_tip_forward_m": INF, "max_tip_forward_m": 0.0,
		"shaft_mesh_crossings": 0}
	var facing_up_and_out := true
	for key: Key in [KEY_F1, KEY_F2, KEY_F3, KEY_NONE]:
		_reset()
		if key != KEY_NONE:
			_key(key)
			_step(230)
		var previous := {}
		for ally: Unit in arena.allies:
			previous[ally] = ally.position
		_order(1)
		_step(34)
		var lowered_early := regiment.phase == &"braced"
		_step()
		_check("Brace deploys after 36 frames in layout " + str(key), not lowered_early and regiment.phase == &"braced"
			and formation.assigned.size() == 24 and is_equal_approx(regiment.skill(&"brace").weight, 1.0))
		for ally: Unit in formation.assigned:
			var shield_mesh := ally.shield as MeshInstance3D
			var center_at := ally.to_local(shield_mesh.to_global(shield_mesh.get_aabb().get_center()))
			var tip_at := ally.to_local(shield_mesh.to_global(SpearPose.SHIELD_TIP))
			var face := (ally.global_basis.inverse() * shield_mesh.global_basis.x).normalized()
			var plane := rad_to_deg(acos(clampf(face.y, -1.0, 1.0)))
			panel.min_center_forward_m = minf(panel.min_center_forward_m, center_at.z)
			panel.max_center_lateral_m = maxf(panel.max_center_lateral_m, absf(center_at.x))
			panel.min_plane_deg = minf(panel.min_plane_deg, plane)
			panel.max_plane_deg = maxf(panel.max_plane_deg, plane)
			panel.max_tip_height_m = maxf(panel.max_tip_height_m, tip_at.y)
			panel.min_tip_forward_m = minf(panel.min_tip_forward_m, tip_at.z)
			panel.max_tip_forward_m = maxf(panel.max_tip_forward_m, tip_at.z)
			facing_up_and_out = facing_up_and_out and face.z > 0.0 and face.y > 0.0
		if key in [KEY_F1, KEY_F3]:
			panel.shaft_mesh_crossings += _brace_spear_crossings()
		script_input.move = Vector3.FORWARD
		_step(40)
		script_input.move = Vector3.ZERO
		var shape_drift := 0.0
		for ally: Unit in arena.allies:
			shape_drift = maxf(shape_drift, ally.position.distance_to(previous[ally]))
		drift = maxf(drift, shape_drift)
		_check("Brace locks translation and hero departure keeps the stance in layout " + str(key), shape_drift < 0.05
			and regiment.phase == &"braced")
		# 冷却只从拒马落下时开始：冷却中也能随时起身，起身不重置冷却。
		var cooldown_before: float = regiment.skill(&"brace").remaining
		_order(1)
		var started: bool = regiment.phase == &"rising" and cooldown_before > 0.5 \
			and regiment.skill(&"brace").remaining <= cooldown_before + 0.00001 and regiment.skill(&"brace").remaining >= cooldown_before - 2.0 * DT - 0.00001
		_check("Standing up is allowed during cooldown and keeps the cooldown from deployment in layout " + str(key), started)
		_step(22)
		var still_rising := regiment.phase == &"rising"
		_step()
		_check("Rise requires 24 frames in layout " + str(key), still_rising and regiment.phase == &"")
		var remaining: float = regiment.skill(&"brace").remaining
		_order(1)
		_check("Brace cooldown from the last deployment rejects re-bracing in layout " + str(key),
			remaining > 0.5 and regiment.phase == &"")
		_step(ceili(regiment.skill(&"brace").remaining / DT) + 1)
		_order(1)
		_check("Brace is available again exactly when the deployment cooldown ends in layout " + str(key),
			regiment.phase == &"lowering" and absf(regiment.skill(&"brace").remaining + DT - 3.0) < 0.00001)
	_check("Brace centers the shield in front in all four layouts, face out and up, angle 35 to 45 degrees, point at ground",
		panel.min_center_forward_m >= 0.15 and panel.max_center_lateral_m <= 0.10
		and panel.min_plane_deg >= 35.0 and panel.max_plane_deg <= 45.0 and panel.max_tip_height_m <= 0.05
		and facing_up_and_out and panel.shaft_mesh_crossings == 0)
	measured.brace = {"lower_s": 36 * DT, "rise_s": 24 * DT, "cooldown_s": 3.0, "drift_m": drift, "shield": panel}


func _brace_spear_crossings() -> int:
	var geometry := {}
	var crossings := 0
	for soldier: Unit in formation.assigned:
		var butt := soldier.pose_weapon.to_global(SpearPose.BUTT)
		var tip := soldier.weapon_tip()
		for neighbor: Unit in formation.assigned:
			for part: MeshInstance3D in [neighbor.shield, neighbor.parts.head, neighbor.parts.body]:
				var from := part.to_local(butt)
				var to := part.to_local(tip)
				if part.get_aabb().intersects_segment(from, to) == null:
					continue
				if not geometry.has(part.mesh):
					geometry[part.mesh] = part.mesh.get_faces()
				var triangles: PackedVector3Array = geometry[part.mesh]
				for i in range(0, triangles.size(), 3):
					if Geometry3D.segment_intersects_triangle(from, to, triangles[i], triangles[i + 1], triangles[i + 2]) != null:
						crossings += 1
						break
	return crossings


func _brace_defence() -> void:
	_reset()
	_key(KEY_F3)
	_step(220)
	var outer: Unit
	for ally: Unit in formation.assigned:
		var dir: Vector3 = formation.assigned_directions[ally]
		if dir.dot(Vector3.FORWARD) > 0.99:
			outer = ally
			break
	outer.health = 1000
	var normal := outer.damage(100, outer.basis.x, CombatControl.State.KNOCKBACK, 2.0)
	_check("Standing ring receives full flank damage and ordinary knockback", normal == 100 and outer.control_state == CombatControl.State.KNOCKBACK)
	_clean(outer, 1000)
	_order(1)
	_step(36)
	var front := -outer.basis.z
	var weak := outer.damage(100, front, CombatControl.State.STAGGER_WEAK)
	var absorbed := weak == 30 and outer.control_state == CombatControl.State.NONE
	var push := outer.damage(100, front.rotated(Vector3.UP, deg_to_rad(70)), CombatControl.State.KNOCKBACK, 2.0)
	_check("Brace grants 70 percent frontal reduction and blocks stagger and knockback through 70 degrees", absorbed and push == 30
		and outer.control_state == CombatControl.State.NONE)
	var flank := outer.damage(100, outer.basis.x, CombatControl.State.KNOCKBACK, 2.0)
	_check("Brace does not mitigate flank knockback", flank == 100 and outer.control_state == CombatControl.State.KNOCKBACK)
	_clean(outer, 1000)
	outer.spear_braced = true
	var down := outer.damage(100, front, CombatControl.State.KNOCKDOWN)
	var knocked_down := down == 30 and outer.control_state == CombatControl.State.KNOCKDOWN
	_clean(outer, 1000)
	outer.spear_braced = true
	var launch := outer.damage(100, front, CombatControl.State.LAUNCH)
	_check("Brace takes knockdown and launch at reduced frontal damage", knocked_down and launch == 30 and outer.control_state == CombatControl.State.LAUNCH)
	_clean(outer, 1000)
	outer.spear_braced = true
	outer.pose_phase = &"BRACE"
	outer.spear_brace_weight = 1.0
	for i in 15:
		outer.pose(0.0, DT)
	var tip := outer.weapon_tip()
	var butt := outer.pose_weapon.to_global(SpearPose.BUTT)
	var low_shield := outer.shield.to_global(SpearPose.SHIELD_TIP).y
	var top := _mesh_top(outer.parts.head as MeshInstance3D)
	_check("Brace stance plants the shield and keeps the spear point low", tip.y >= 0.30 and tip.y <= 0.50
		and absf(low_shield - 0.016) < 0.02 and butt.y < 0.16 and top < 0.69)
	measured.brace.pose = {"helmet_m": top, "tip_m": tip.y, "butt_m": butt.y, "shield_bottom_m": low_shield}
	tip.y = 0.0
	_clean(enemy, 100)
	enemy.position = tip + outer.basis.z * 1.60
	var start := enemy.position
	for frame in 25:
		if not enemy.can_move():
			break
		arena._move_unit(enemy, -outer.basis.z * 3.5, DT)
	var stopped := enemy.position
	var damage := 100 - enemy.health
	arena._move_unit(enemy, Vector3.ZERO, DT)
	_check("Brace stops a 3.5 m/s guard with 20 damage and normal stagger", regiment.skill(&"brace").repel_hits == 1
		and absf(regiment.skill(&"brace").last_repel_speed - 3.5) < 0.001 and damage == 20
		and enemy.control_state == CombatControl.State.STAGGER and stopped.distance_to(enemy.position) < 0.001)
	measured.brace.incoming_mps = regiment.skill(&"brace").last_repel_speed
	measured.brace.stop_m = start.distance_to(stopped)
	_clean(enemy, 100)
	enemy.position = tip + outer.basis.z * 0.62
	outer.ai_delay = 0.0
	_step(15)
	_check("A guard within one metre of a brace spear receives an automatic weak thrust", enemy.health < 100
		and enemy.control_state == CombatControl.State.STAGGER_WEAK)


func _advance_order() -> void:
	_reset()
	_key(KEY_F2)
	_step(220)
	var center := formation.center
	var heading := formation.heading
	var front := -INF
	for point: Vector3 in formation.slots:
		front = maxf(front, point.dot(heading))
	var column := 0
	for point: Vector3 in formation.slots:
		if point.dot(heading) < front - 0.05:
			continue
		var target: Unit = arena.enemies[column]
		_clean(target, 100)
		target.position = point + heading * (2.9 + float(column % 2) * 1.3)
		column += 1
	_order(1)
	_step(36)
	_order(2)
	var rose_first := regiment.phase == &"rising" and formation.center.is_equal_approx(center)
	_step(22)
	rose_first = rose_first and regiment.phase == &"rising"
	_step()
	_check("Advance waits for the full rise from brace, then starts on that frame", rose_first and regiment.phase == &"advancing")
	var cooldown: float = regiment.skill(&"shield_advance").remaining
	var drift := 0.0
	var native_push := Vector3.ZERO
	var elapsed := 0
	var last_contact := {}
	var damage_hits := {}
	var rehit_ok := true
	for i in 188:
		if regiment.phase != &"advancing":
			break
		_step()
		elapsed += 1
		for foe: Unit in regiment.skill(&"shield_advance").hit_at:
			var hit_time: float = regiment.skill(&"shield_advance").hit_at[foe]
			if last_contact.has(foe) and hit_time != last_contact[foe]:
				rehit_ok = rehit_ok and hit_time - float(last_contact[foe]) >= 1.50 - 0.00001
			if not last_contact.has(foe) or hit_time != last_contact[foe]:
				damage_hits[foe] = int(damage_hits.get(foe, 0)) + 1
			last_contact[foe] = hit_time
			if native_push.is_zero_approx() and foe.control_state == CombatControl.State.KNOCKBACK:
				native_push = foe.control_push
		drift = maxf(drift, _slot_error())
	var travel := formation.center.distance_to(center)
	var ahead: int = regiment.skill(&"shield_advance").end_gaps.filter(func(gap: float) -> bool: return gap >= -0.50).size()
	var target_count: int = regiment.skill(&"shield_advance").end_gaps.size()
	_check("Advance translates exactly 6 m at 2 m/s, maintains slots and finishes in its original formation",
		absf(travel - 6.0) < 0.02 and absf(elapsed * DT - 3.0) <= DT + 0.000001
		and drift <= 0.40 and regiment.phase == &"" and formation.shape == Formation.Shape.SQUARE)
	_check("Advance uses a 1.2 m forward knockback and keeps 80 percent of enemies at the front", target_count >= 5
		and ahead >= ceili(target_count * 0.8) and absf(native_push.length() - 1.20) < 0.01
		and native_push.normalized().dot(heading) > 0.999)
	for foe: Unit in damage_hits:
		rehit_ok = rehit_ok and foe.health == 100 - int(damage_hits[foe]) * 10
	_check("Advance hits any one enemy at most once per 1.50 s for 10 damage each",
		rehit_ok and regiment.skill(&"shield_advance").hits > target_count)
	_order(2)
	_check("Advance starts its 12 second cooldown and rejects reuse", absf(cooldown - 12.0) < 0.0001 and regiment.phase == &"")
	measured.advance = {"path_m": travel, "speed_mps": travel / (elapsed * DT), "drift_m": drift,
		"knockback_m": native_push.length(), "front_count": ahead, "target_count": target_count, "hits": regiment.skill(&"shield_advance").hits, "cooldown_s": cooldown}
	_reset()
	_order(2)
	_step(32)
	var before := formation.center
	_order(2)
	_check("2 stops an active advance immediately and holds its formation", regiment.phase == &""
		and formation.center.is_equal_approx(before) and formation.state != Formation.State.FOLLOW)


func _commands() -> void:
	for key: Key in [KEY_C, KEY_F1, KEY_F2, KEY_F3, KEY_X, KEY_V]:
		_reset()
		_order(1)
		_step(42)
		_key(key)
		if key == KEY_X:
			_key(key, false)
		_step(23)
		var still := regiment.phase == &"rising"
		_step()
		var finished := regiment.phase == &""
		finished = finished and ((formation.state == Formation.State.FOLLOW) == (key == KEY_C))
		finished = finished and ((formation.state == Formation.State.FREE) == (key == KEY_V))
		_check("An order waits until standing at frame 24, key " + str(key), still and finished)
	_reset()
	arena.queue_action("b")
	_step(30)
	_order(1)
	_check("Mounted hero can order the regiment", arena.riding.state == arena.riding.State.RIDING and regiment.phase == &"lowering")


func _command_headings() -> void:
	_reset()
	var center := regiment.free_center()
	_clean(enemy, 100)
	enemy.show()
	enemy.position = center + Vector3.RIGHT * 7.0
	var distant: Unit = arena.enemies[1]
	_clean(distant, 100)
	distant.position = center + Vector3.LEFT * 15.0
	distant.ai_ready_at = INF
	_key(KEY_V)
	_step()
	var locked := 0
	for ally: Unit in arena.allies:
		locked += int(ally.ai_target == enemy)
	_check("Free Attack releases 24 slots and selects the nearest enemy inside 12 m",
		formation.state == Formation.State.FREE and formation.assigned.is_empty() and locked == 24)
	_step(170)
	var damage := 100 - enemy.health
	_check("Free Attack chases and delivers a normal spear thrust", damage > 0 and distant.health == 100)
	_clean(enemy, 0)
	_clean(distant, 0)
	_step(60)
	var positions := {}
	var headings := {}
	for i in arena.allies.size():
		var ally: Unit = arena.allies[i]
		# Distinct headings catch accidental reuse of a shared direction.
		ally.rotation.y = TAU * i / arena.allies.size()
		headings[ally] = ally.basis.z
		positions[ally] = ally.position
	arena._look(Vector2(PI * 0.5, 0.0))
	script_input.move = Vector3.FORWARD
	_step(45)
	script_input.move = Vector3.ZERO
	var rest_error := _headings_error(headings)
	var rest_drift := _position_error(positions)
	_check("Free Attack with no targets holds rather than following", rest_error <= 0.01 and rest_drift <= 0.001)
	_order(1)
	_step(39)
	var free_error := _headings_error(headings)
	var free_drift := _position_error(positions)
	_check("Brace from Free Attack preserves each individual facing", regiment.phase == &"braced"
		and regiment.command_state() == Formation.State.FREE and free_error <= 3.0 and free_drift <= 0.001)
	_key(KEY_C)
	_step(24)
	_check("C exits Free Attack after raising the brace", formation.state == Formation.State.FOLLOW)
	measured.command_headings = {"free_targets": locked, "free_damage": damage, "free_idle_deg": rest_error,
		"free_idle_drift_m": rest_drift, "free_brace_deg": free_error, "free_brace_drift_m": free_drift}
	for label: String in ["marching", "settled"]:
		_reset()
		_key(KEY_F3)
		_step(1 if label == "marching" else 350)
		var state := formation.state
		headings = formation.assigned_directions.duplicate()
		arena._look(Vector2(PI * 0.5, 0.0))
		_order(1)
		_step(39)
		var error := _headings_error(headings)
		_check("Brace uses radial slot heading from " + label, error <= 3.0
			and state == (Formation.State.MARCH if label == "marching" else Formation.State.HOLD))
		measured.command_headings[label + "_brace_deg"] = error
	for mounted: bool in [false, true]:
		_reset()
		if mounted:
			arena.queue_action("b")
			_step(30)
		var north := hero.basis.z
		arena._look(Vector2(-PI * 0.5, 0.0))
		var aim: Vector3 = arena.stage.reticle_heading(arena.yaw, arena._camera_pitch())
		_order(1)
		_step(39)
		headings.clear()
		for ally: Unit in arena.allies:
			headings[ally] = north
		var error := _headings_error(headings)
		var label := "mount" if mounted else "follow"
		_check("Brace from Follow uses body heading with east-facing camera: " + label,
			error <= 3.0 and north.dot(Vector3.FORWARD) > 0.999 and aim.dot(Vector3.RIGHT) > 0.999)
		measured.command_headings[label + "_brace_deg"] = error
	_reset()
	arena._look(Vector2(-PI * 0.5, 0.0))
	_order(2)
	var follow_advance_error := rad_to_deg(regiment.skill(&"shield_advance").heading.angle_to(Vector3.FORWARD))
	_check("Advance from Follow uses body heading", regiment.phase == &"advancing" and follow_advance_error <= 3.0)
	measured.command_headings.follow_advance_deg = follow_advance_error
	_reset()
	_key(KEY_F2)
	_step()
	_key(KEY_V)
	_step()
	for ally: Unit in arena.allies:
		ally.rotation.y = PI * 0.5
	var start := regiment.free_center().slide(Vector3.UP)
	_order(2)
	var formed_at := formation.center
	var advance_error := rad_to_deg(regiment.skill(&"shield_advance").heading.angle_to(Vector3.RIGHT))
	var reforming := regiment.phase == &"reforming" and formation.shape == Formation.Shape.SQUARE
	var locked_distance := 0.0
	var reform_frames := 0
	while regiment.phase == &"reforming" and reform_frames < 350:
		locked_distance = maxf(locked_distance, regiment.skill(&"shield_advance").distance)
		_step()
		reform_frames += 1
	_check("Advance from Free Attack forms the remembered shape at the centroid before moving", reforming
		and formed_at.distance_to(start) <= 0.001 and advance_error <= 3.0
		and reform_frames > 0 and locked_distance == 0.0 and regiment.phase == &"advancing")
	measured.command_headings.free_advance = {"centroid_error_m": formed_at.distance_to(start), "heading_error_deg": advance_error,
		"reform_frames": reform_frames, "advance_distance_during_reform_m": locked_distance}


func _headings_error(expected: Dictionary) -> float:
	var peak := 0.0
	for ally: Unit in expected:
		peak = maxf(peak, rad_to_deg(ally.basis.z.angle_to(expected[ally])))
	return peak


func _position_error(expected: Dictionary) -> float:
	var peak := 0.0
	for ally: Unit in expected:
		peak = maxf(peak, ally.position.distance_to(expected[ally]))
	return peak


func _x_memory() -> void:
	_reset()
	var shapes := []
	var largest_anchor_error := 0.0
	var largest_heading_error := 0.0
	var on_release := true
	for current: Formation.Shape in [Formation.Shape.LINE, Formation.Shape.SQUARE, Formation.Shape.RING]:
		var before := formation.order_number
		_key(KEY_X, true)
		_step(3)
		# 单击在松开时才下令：按住期间不得下令。
		on_release = on_release and formation.order_number == before
		_key(KEY_X, false)
		_step()
		on_release = on_release and formation.order_number == before + 1 and formation.shape == current
		var start := formation.center
		var forward := formation.heading
		_step(10)
		hero.position += Vector3.RIGHT * 0.30
		arena.prior_position = hero.position
		arena._look(Vector2(0.22, 0.0))
		_key(KEY_X, true)
		_step()
		shapes.append(formation.shape)
		on_release = on_release and formation.shape == formation.x_shape
		largest_anchor_error = maxf(largest_anchor_error, formation.center.distance_to(start))
		largest_heading_error = maxf(largest_heading_error, rad_to_deg(formation.heading.angle_to(forward)))
		_key(KEY_X, false)
		_step(25)
	_check("X taps order on release and double taps cycle line, square, ring and back to line",
		on_release and shapes == [Formation.Shape.SQUARE, Formation.Shape.RING, Formation.Shape.LINE]
		and not shapes.has(Formation.Shape.WEDGE) and largest_anchor_error <= 0.001 and largest_heading_error <= 0.01)
	_key(KEY_F2)
	_step()
	_key(KEY_V)
	_step()
	_key(KEY_X, true)
	_step(3)
	_key(KEY_X, false)
	_step()
	_check("F2 remembers Square for the next tap of X and exits Free Attack",
		formation.shape == Formation.Shape.SQUARE and formation.x_shape == Formation.Shape.SQUARE
		and formation.state == Formation.State.MARCH)
	_step(25)
	var before_order := formation.order_number
	_key(KEY_X, true)
	_step(20)
	var before_hold := formation.is_advanced(arena.raw_clock)
	_step()
	var in_preview := formation.is_advanced(arena.raw_clock)
	var silent_hold := formation.order_number == before_order
	_key(KEY_D)
	_key(KEY_X, false)
	_step()
	var silent_release := formation.order_number == before_order and formation.is_advanced(arena.raw_clock)
	_mouse(MOUSE_BUTTON_LEFT)
	_step()
	var confirmed_shape := formation.x_shape
	_check("Holding X opens preview at frame 21 without a tap order first, and remembers its confirmed shape",
		not before_hold and in_preview and silent_hold and silent_release and formation.order_number == before_order + 1
		and formation.was_advanced and formation.shape == Formation.Shape.RING and formation.x_shape == Formation.Shape.RING)
	_key(KEY_F3)
	_step()
	hero.position.x = Stage.FIELD_LIMIT - 1.0
	arena.prior_position = hero.position
	arena.yaw = 0.0
	_step(25)
	_key(KEY_X, true)
	_step(3)
	_key(KEY_X, false)
	_step()
	var edge_anchor := formation.center
	_step(8)
	_key(KEY_X, true)
	_step()
	var edge_error := edge_anchor.distance_to(formation.center)
	_check("Double X keeps the same in-bounds anchor when cycling Ring to Line at the field edge",
		formation.shape == Formation.Shape.LINE and edge_error <= 0.001)
	_key(KEY_X, false)
	measured.x_memory = {"cycle": shapes, "tap_orders_on_release": on_release, "hold_issued_no_tap": silent_hold, "release_issued_no_order": silent_release, "largest_anchor_error_m": largest_anchor_error,
		"largest_heading_error_deg": largest_heading_error, "preview_frames": 21, "preview_shape": confirmed_shape,
		"edge_anchor_error_m": edge_error}


func _open_placement() -> void:
	_key(KEY_X)
	_step(21)
	_key(KEY_X, false)
	_step()


func _x_placement() -> void:
	measured.x_placement = {}
	for mounted: bool in [false, true]:
		_reset()
		var label := "mounted" if mounted else "foot"
		if mounted:
			arena.queue_action("b")
			_step(30)
		var before := formation.order_number
		_open_placement()
		_step(30)
		var released_orders := formation.order_number - before
		var active := formation.is_advanced(arena.raw_clock) and not formation.is_holding()
		_check("X release keeps placement open without sending an order: " + label, active and released_orders == 0)
		var visited := [formation.selection]
		for key: Key in [KEY_A, KEY_A, KEY_A, KEY_D, KEY_D, KEY_D, KEY_D]:
			_key(key)
			visited.append(formation.selection)
		_check("Placement A and D both wrap among the three player shapes: " + label, visited == [
			Formation.Shape.LINE, Formation.Shape.RING, Formation.Shape.SQUARE, Formation.Shape.LINE,
			Formation.Shape.SQUARE, Formation.Shape.RING, Formation.Shape.LINE, Formation.Shape.SQUARE])
		arena._update_camera(1.0)
		formation.draw_preview(arena.raw_clock, hero.position, arena.yaw, arena._camera_pitch())
		var initial := formation.preview_center
		var motion := InputEventMouseMotion.new()
		motion.screen_relative = Vector2(-350.0, 0.0)
		arena._handle_gameplay_input(motion, true)
		arena._update_camera(1.0)
		formation.draw_preview(arena.raw_clock, hero.position, arena.yaw, arena._camera_pitch())
		var point := formation.preview_center
		var forward := formation.preview_heading
		var aim_travel := initial.distance_to(point)
		_check("Camera input moves the released preview and D picks its shape: " + label,
			aim_travel >= 1.0 and formation.selection == Formation.Shape.SQUARE)
		_mouse(MOUSE_BUTTON_LEFT)
		var queued: bool = arena.requests.has("attack")
		var attack_frames := 0
		var buffered_frames := 0
		# The click owns its pose even if the camera moves again before physics.
		arena._handle_gameplay_input(motion, true)
		for frame in 24:
			_step()
			attack_frames += int(hero.action == Unit.Action.ATTACK or arena.riding.slash_index >= 0)
			buffered_frames += int(not arena.buffered_action.is_empty())
		var confirmed_orders := formation.order_number - before
		var point_error := point.distance_to(formation.center)
		var heading_error := rad_to_deg(forward.angle_to(formation.heading))
		_check("Placement left click sends one order and cannot attack or buffer an attack: " + label,
			confirmed_orders == 1 and not queued and attack_frames == 0 and buffered_frames == 0
			and not formation.is_advanced(arena.raw_clock) and formation.was_advanced
			and formation.x_shape == Formation.Shape.SQUARE and formation.shape == Formation.Shape.SQUARE
			and point_error <= 0.001 and heading_error <= 0.01
			and arena.riding.state == (arena.riding.State.RIDING if mounted else arena.riding.State.FOOT))
		measured.x_placement[label] = {"orders_after_release": released_orders, "active_after_release": active,
			"preview_travel_m": aim_travel, "orders_after_click": confirmed_orders, "attack_request": queued,
			"attack_frames": attack_frames, "buffered_frames": buffered_frames, "anchor_error_m": point_error,
			"heading_error_deg": heading_error, "shape_path": visited, "confirmed_shape": formation.x_shape, "cancels": {}}
		for cancel: String in ["right_click", "esc", "x"]:
			_reset()
			if mounted:
				arena.queue_action("b")
				_step(30)
			before = formation.order_number
			arena.hud.set_capture(true)
			_open_placement()
			if cancel == "right_click":
				_mouse(MOUSE_BUTTON_RIGHT)
				script_input.guard = true
			else:
				var key := KEY_ESCAPE if cancel == "esc" else KEY_X
				_key(key)
				_key(key, false)
			var guard_frames := 0
			for frame in 12:
				_step()
				guard_frames += int(hero.guard_pressed)
			var orders := formation.order_number - before
			var still_active := formation.is_advanced(arena.raw_clock)
			var captured: bool = arena.hud.captured
			var guard_restored := true
			if cancel == "right_click":
				_mouse(MOUSE_BUTTON_RIGHT, false)
				if not mounted:
					_mouse(MOUSE_BUTTON_RIGHT)
					_step()
					guard_restored = hero.guard_pressed
				_mouse(MOUSE_BUTTON_RIGHT, false)
			_check("X placement cancels without order, loss of capture, or guard: " + label + " " + cancel,
				orders == 0 and not still_active and captured and guard_frames == 0 and guard_restored)
			measured.x_placement[label].cancels[cancel] = {"orders": orders, "active": still_active,
				"captured": captured, "guard_frames": guard_frames, "guard_restored": guard_restored}
	measured.x_placement.commands = {}
	for key: Key in [KEY_F1, KEY_F2, KEY_F3, KEY_C, KEY_V, KEY_1, KEY_2]:
		_reset()
		if key == KEY_C:
			_key(KEY_V)
			_step()
		_open_placement()
		var before := formation.order_number
		_key(key)
		_step()
		var orders := formation.order_number - before
		var passed := false
		match key:
			KEY_F1, KEY_F2, KEY_F3:
				passed = orders == 1 and formation.shape == [Formation.Shape.LINE, Formation.Shape.SQUARE, Formation.Shape.RING][key - KEY_F1]
			KEY_C, KEY_V:
				passed = orders == 0 and formation.state == (Formation.State.FOLLOW if key == KEY_C else Formation.State.FREE)
			KEY_1, KEY_2:
				passed = orders == 0 and regiment.phase == (&"lowering" if key == KEY_1 else &"advancing")
		_check("Regiment command cancels placement and executes: " + OS.get_keycode_string(key),
			not formation.is_advanced(arena.raw_clock) and passed)
		measured.x_placement.commands[OS.get_keycode_string(key)] = {"executed": passed, "orders": orders}


func _player_shapes_only() -> void:
	_reset()
	var samples: Array[Array] = []
	for direct: Key in [KEY_F1, KEY_F2, KEY_F3]:
		_key(direct)
		_step()
		samples.append(_shape_state())
		for tap in 3:
			_key(KEY_X)
			_step(3)
			_key(KEY_X, false)
			_step()
			samples.append(_shape_state())
			_key(KEY_X)
			_step()
			samples.append(_shape_state())
			_key(KEY_X, false)
			_step(25)
			samples.append(_shape_state())
		_open_placement()
		for turn: Key in [KEY_A, KEY_A, KEY_A, KEY_A, KEY_D, KEY_D, KEY_D, KEY_D]:
			_key(turn)
			samples.append(_shape_state())
		_mouse(MOUSE_BUTTON_LEFT)
		_step()
		samples.append(_shape_state())
	var allowed := [Formation.Shape.LINE, Formation.Shape.SQUARE, Formation.Shape.RING]
	var wedge_states := 0
	var valid := true
	for sample in samples:
		wedge_states += int(sample.has(Formation.Shape.WEDGE))
		for shape in sample:
			valid = valid and shape in allowed
	var visible_choices := 0
	for choice in formation._hud._choices:
		visible_choices += int(choice.visible)
	_check("Mixed F1-F3, double taps, A/D and placements never expose Wedge in x_shape, selection or shape",
		valid and wedge_states == 0)
	_check("Placement HUD only shows the three player shapes",
		visible_choices == 3 and not formation._hud._choices[Formation.Shape.WEDGE].visible)
	measured.player_shapes = {"snapshots": samples.size(), "wedge_states": wedge_states,
		"visible_choices": visible_choices, "sample_fields": ["x_shape", "selection", "shape"], "states": samples}


func _shape_state() -> Array:
	return [formation.x_shape, formation.selection, formation.shape]


## 武将与己方兵团互不碰撞：步战跟随、列阵、骑乘都能穿过己方士兵，士兵也不被推开；敌人照常阻挡。
func _hero_passes_allies() -> void:
	var result := {}
	for case: String in ["foot_follow", "foot_line", "mounted", "foot_enemy"]:
		_reset()
		if case == "foot_line":
			_key(KEY_F1)
			_step(240)
			# 离开横阵 3 m 再测，避免被相邻战友挤动
			hero.position += Vector3.FORWARD * 3.0
			arena.prior_position = hero.position
		if case == "mounted":
			arena.queue_action("b")
			_step(30)
		for ally: Unit in arena.allies:
			ally.ai_ready_at = INF
		var blocker: Unit = enemy if case == "foot_enemy" else arena.allies[11]
		if case == "foot_enemy":
			_clean(enemy, 100)
			enemy.show()
		var ahead := 1.6 if case == "mounted" else 0.6
		blocker.position = hero.position + Vector3.FORWARD * ahead
		var start := blocker.position
		var hero_start := hero.position
		script_input.move = Vector3.FORWARD
		_step(90)
		script_input.move = Vector3.ZERO
		result[case] = {"blocker_moved_m": start.distance_to(blocker.position),
			"hero_past_m": start.z - hero.position.z, "hero_travel_m": hero_start.distance_to(hero.position)}
		if case == "foot_enemy":
			_clean(enemy, 0)
	measured.hero_passes_allies = result
	for case: String in ["foot_follow", "foot_line", "mounted"]:
		_check("Hero passes through its own shield spear without pushing it (%s)" % case,
			result[case].blocker_moved_m <= 0.01 and result[case].hero_past_m >= 0.4)
	_check("Enemies still collide with the hero", result.foot_enemy.blocker_moved_m > 0.05 or result.foot_enemy.hero_past_m < 0.0)



## 我方士兵之间间距缩小到 ALLY_SPACING；我方对敌方、敌方之间仍保持 UNIT_RADIUS * 2。
func _body_spacing() -> void:
	var result := {}
	var second: Unit = arena.enemies[1]
	for case: String in ["ally_ally", "ally_enemy", "enemy_enemy"]:
		_reset()
		for ally: Unit in arena.allies:
			ally.ai_ready_at = INF
		var a: Unit = enemy if case == "enemy_enemy" else arena.allies[5]
		var b: Unit = arena.allies[6] if case == "ally_ally" else (second if case == "enemy_enemy" else enemy)
		for foe: Unit in [a, b]:
			if foe.team < 0:
				_clean(foe, 100)
				foe.show()
		var at := hero.position + Vector3(4.0, 0.0, -5.0)
		a.position = at
		b.position = at + Vector3.RIGHT * 0.2
		_step(30)
		result[case] = a.position.distance_to(b.position)
		for foe: Unit in [a, b]:
			if foe.team < 0:
				_clean(foe, 0)
	measured.body_spacing_m = result
	_check("Allies keep %.2f m apart from each other" % arena.ALLY_SPACING, absf(result.ally_ally - arena.ALLY_SPACING) <= 0.02)
	_check("Ally-enemy and enemy-enemy spacing stays %.2f m" % (arena.UNIT_RADIUS * 2.0),
		absf(result.ally_enemy - arena.UNIT_RADIUS * 2.0) <= 0.02 and absf(result.enemy_enemy - arena.UNIT_RADIUS * 2.0) <= 0.02)

func _pose_clearance() -> void:
	_reset()
	var minimum := INF
	var body_clear := true
	var body: MeshInstance3D = soldier.parts.body
	var head: MeshInstance3D = soldier.parts.head
	var shield_mesh := soldier.shield as MeshInstance3D
	var shield_tops := {}
	var helmet_tops := {}
	for stance in SpearPose.STANCES:
		soldier.pose_phase = stance
		soldier.spear_brace_weight = 1.0 if stance == &"BRACE" else 0.0
		for sample in 24:
			soldier.pose(Unit.RUN_SPEED if stance == &"ADVANCE" else 0.0, DT)
			var point := soldier.weapon_tip()
			var butt := soldier.pose_weapon.to_global(SpearPose.BUTT)
			minimum = minf(minimum, minf(point.y, butt.y))
			body_clear = body_clear and not _shaft_crosses(body, butt, point) and not _shaft_crosses(head, butt, point)
		shield_tops[stance] = _mesh_top(shield_mesh)
		helmet_tops[stance] = _mesh_top(head)
	var transitions := _scan_spear_transitions()
	minimum = minf(minimum, transitions.minimum_height_m)
	body_clear = body_clear and transitions.crossings == 0
	measured.transition_shaft_crossings = transitions.crossings
	measured.transition_shaft_samples = transitions.samples
	measured.transition_shaft_pairs = transitions.pairs
	_check("All spear stances keep each end of the shaft above ground through blends", minimum >= -0.001)
	_check("Spear shaft stays outside the torso and helmet through stance transitions", body_clear)
	measured.minimum_shaft_height_m = minimum
	var reaction_clear := true
	for state in [CombatControl.State.STAGGER_WEAK, CombatControl.State.STAGGER, CombatControl.State.STAGGER_HEAVY,
			CombatControl.State.STUN, CombatControl.State.KNOCKBACK, CombatControl.State.KNOCKDOWN, CombatControl.State.LAUNCH,
			CombatControl.State.GUARD_BREAK]:
		_clean(soldier, 135)
		soldier.pose_phase = &"FOLLOW"
		soldier.pose(0.0, 0.15)
		soldier._begin_control(state, Vector3.BACK, 0.0, 1.5)
		for frame in ceili(soldier.control_duration / DT):
			soldier.advance(DT, 0.0)
			var tip := soldier.weapon_tip()
			var butt := soldier.pose_weapon.to_global(SpearPose.BUTT)
			reaction_clear = reaction_clear and minf(tip.y, butt.y) >= -0.001 \
				and not _shaft_crosses(body, butt, tip) and not _shaft_crosses(head, butt, tip)
	_check("Spear shaft clears the ground, torso and helmet in eight control reactions", reaction_clear)


func _scan_spear_transitions() -> Dictionary:
	const PHASES := 16
	const SETTLE_FRAMES := 30
	const TRANSITION_FRAMES := 24
	var probe := Unit.new()
	arena.add_child(probe)
	probe.setup("shield_spear", 135, 0.0)
	var body: MeshInstance3D = probe.parts.body
	var head: MeshInstance3D = probe.parts.head
	var result := {"crossings": 0, "samples": 0, "minimum_height_m": INF, "pairs": []}
	for from: StringName in SpearPose.STANCES:
		for to: StringName in SpearPose.STANCES:
			if from == to:
				continue
			var pair := {"from": String(from), "to": String(to),
				"phases": PHASES, "samples": PHASES * TRANSITION_FRAMES, "crossings": 0, "crossing_phases": 0}
			for phase_index in PHASES:
				probe.gait = phase_index * TAU / PHASES
				probe.pose_phase = from
				probe.spear_brace_weight = float(from == &"BRACE")
				for frame in SETTLE_FRAMES:
					probe.pose(Unit.RUN_SPEED if from == &"ADVANCE" else 0.0, DT)
				probe.pose_phase = to
				probe.spear_brace_weight = float(to == &"BRACE")
				var phase_crossed := false
				for frame in TRANSITION_FRAMES:
					probe.pose(Unit.RUN_SPEED if to == &"ADVANCE" else 0.0, DT)
					var tip := probe.weapon_tip()
					var butt := probe.pose_weapon.to_global(SpearPose.BUTT)
					result.minimum_height_m = minf(result.minimum_height_m, minf(tip.y, butt.y))
					var torso_crossed := _shaft_crosses(body, butt, tip)
					var helmet_crossed := _shaft_crosses(head, butt, tip)
					if torso_crossed or helmet_crossed:
						phase_crossed = true
						pair.crossings += 1
						if not pair.has("first_crossing"):
							pair.first_crossing = {"phase": phase_index, "frame": frame + 1,
								"torso": torso_crossed, "helmet": helmet_crossed}
				pair.crossing_phases += int(phase_crossed)
			result.crossings += pair.crossings
			result.samples += pair.samples
			result.pairs.append(pair)
	probe.free()
	return result


func _march_carry() -> void:
	_reset()
	var intact := true
	var torso: MeshInstance3D = soldier.parts.body
	var helmet: MeshInstance3D = soldier.parts.head
	var measured_angles: Array[float] = []
	var measured_depths: Array[float] = []
	for speed in [Unit.RUN_SPEED, 0.0]:
		for sample in 22:
			soldier.pose(speed, DT)
			var point := soldier.weapon_tip()
			var butt := soldier.pose_weapon.to_global(SpearPose.BUTT)
			intact = intact and minf(point.y, butt.y) >= 0.0 and not _shaft_crosses(torso, butt, point) and not _shaft_crosses(helmet, butt, point)
		var axis := (soldier.weapon_tip() - soldier.pose_weapon.to_global(SpearPose.BUTT)).normalized()
		measured_angles.append(rad_to_deg(asin(clampf(axis.y, -1.0, 1.0))))
		measured_depths.append(axis.dot(soldier.basis.z))
	var idle_butt := soldier.pose_weapon.to_global(SpearPose.BUTT).y
	_check("Marching carries the spear about 45 degrees rearward; idle holds it upright near the ground",
		intact and absf(measured_angles[0] - 45.0) < 1.0 and measured_depths[0] < -0.69
		and measured_angles[1] >= 89.0 and idle_butt < 0.06)
	measured.carry = {"march_elevation_deg": measured_angles[0], "march_forward_dot": measured_depths[0],
		"idle_elevation_deg": measured_angles[1], "idle_butt_m": idle_butt}


func _shaft_crosses(mesh: MeshInstance3D, butt: Vector3, tip: Vector3) -> bool:
	return mesh.get_aabb().intersects_segment(mesh.to_local(butt), mesh.to_local(tip)) != null


func _mesh_top(mesh: MeshInstance3D) -> float:
	var top := -INF
	var bounds := mesh.get_aabb()
	for corner in 8:
		top = maxf(top, mesh.to_global(bounds.get_endpoint(corner)).y)
	return top


func _slot_error() -> float:
	var maximum := 0.0
	for ally: Unit in formation.assigned:
		maximum = maxf(maximum, ally.position.distance_to(formation.assigned[ally]))
	return maximum


func _check(name: String, passed: bool) -> void:
	checks.append({"check": name, "passed": passed})
