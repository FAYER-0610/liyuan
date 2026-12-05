extends "res://scripts/tests/harness.gd"

const Ranged = preload("res://scripts/regiments/ranged_regiment.gd")
const ZoneVolley = preload("res://scripts/skills/zone_volley.gd")
const Stage = preload("res://scripts/stage.gd")
const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const CombatFx = preload("res://scripts/fx/combat_fx.gd")
const Projectiles = preload("res://scripts/systems/projectiles.gd")
const Statuses = preload("res://scripts/systems/statuses.gd")
const CombatControl = preload("res://scripts/control.gd")
const Data = preload("res://scripts/data/units.gd")
const BAND := &"hazard_payload"
const CHAIN := &"chain_arc"
const BOLT := &"ignition_bolt"
const PRIMED_BOLT := &"ignition_bolt_primed"
const NORMAL := &"incendiary_arc"
const FIRE := &"fire"
const BURNING := &"burning"
const FUSE := &"fuse_primed"
const EPS := 0.00001

var ranged: Ranged
var wall: ZoneVolley
var chain: ZoneVolley
var locked: ZoneVolley
var shots: Array[Dictionary] = []


func run(host: Node3D, output: String) -> int:
	arena = host
	formation = arena.formation
	ranged = arena.regiment
	wall = ranged.skills[0]
	locked = ranged.skills[1]
	chain = ZoneVolley.new()
	chain.setup(ranged, {"slot": 2, "id": &"disk_mix", "name": "圆盘齐射回归", "params": {
		"pattern": &"disk_mix", "cost": 1, "cooldown": 12.0, "cooldown_start": &"confirm",
		"windup": 0.50, "shots": 1, "interval": 0.0, "reload_delay": 0.15, "reload": 0.65,
		"reload_speed": 0.50, "turn_tolerance": deg_to_rad(10.0), "aimed_every": 2, "aimed_jitter": 0.10,
		"aimed_margin": 0.0, "aimed_per_target": 2, "lead_max_speed": 6.6,
		"projectile": CHAIN, "damage": 8, "labels": {"windup": "搭矢", "raining": "齐射", "reloading": "补箭"},
		"interrupt_by": [&"x", &"v", &"c"], "finish_to_free": false,
		"target": {"shape": &"circle", "size": Vector2(4.0, 0.0), "min_range": 6.0, "max_range": 32.0,
			"timeout": 8.0, "highlight_filter": Data.IGNITABLE_FILTER, "highlight_label": "可传火目标",
			"preview_style": &"chain_disk"}}})
	arena.set_physics_process(false)
	await _field_normal_effective_damage()
	ranged.projectiles.launched.connect(_record)
	var rocks: Array = arena.stage.obstacles.duplicate()
	arena.stage.obstacles.clear()
	_architecture()
	_roster()
	_model()
	_aiming()
	_preview()
	_aim_hold()
	_normal()
	_near_pitch()
	_dot()
	_wall_distribution()
	await _wall_contact()
	_chain_distribution()
	_chain_bound()
	_locked_rate()
	_locked_effects()
	_ordinary_shots_do_not_prime()
	_fuse_wall_lock_free_combo()
	_area()
	_commands()
	_idle()
	_poses()
	_x_preview()
	await _projectile_block_feedback()
	await _projectile_shot_guard_break()
	_burn_ring_pixels()
	await _lock_preview_hierarchy()
	var stagger := _ordinary_stagger(ranged, Vector2i(408, 432), 8)
	_case("ordinary_fire_stagger", stagger.checks, stagger.measurements)
	arena.stage.obstacles.assign(rocks)
	await _performance()
	var saved := write_json(output, {"physics_fps": 60, "checks": checks, "measurements": rows})
	if not saved or not _failures().is_empty():
		push_error("火箭手校验失败：" + JSON.stringify(_failures()))
		return 1
	return 0


func _case(name: String, assertions: Dictionary, measurements: Dictionary = {}) -> void:
	var passed := true
	for label: String in assertions:
		if not bool(assertions[label]):
			passed = false
			print("FAILED fire_archer_", name, " / ", label)
	_check(name, passed)
	rows[name] = measurements
	if passed:
		print("VALIDATED fire_archer_", name, ": ", JSON.stringify(measurements))
	else:
		print("MEASURED fire_archer_", name, ": ", JSON.stringify(measurements))


func _record(arrow: Projectiles.Arrow) -> void:
	var cast_id := arrow.cast.id if arrow.cast else 0
	var shooter := -1
	if arrow.kind in [BOLT, PRIMED_BOLT]:
		for i in arena.allies.size():
			var behavior: Ranged = arena.regiment
			if behavior.muzzle(arena.allies[i]).distance_squared_to(arrow.position) <= 0.000001:
				shooter = i
				break
	shots.append({"shooter": shooter, "kind": arrow.kind, "time": arena.clock, "landing": arrow.landing, "from": arrow.position,
		"velocity": arrow.velocity, "cast": cast_id})


func _reset(count: int = 24, seed_value: int = 104) -> void:
	shots.clear()
	ranged.projectiles.clear()
	if ranged.active_skill:
		ranged.active_skill.finish()
	wall.ready_at = 0.0
	chain.ready_at = 0.0
	locked.ready_at = 0.0
	ranged.auto_fire_not_before = -INF
	ranged.reset_gunners()
	ranged.zone.clear()
	ranged.ammo = ranged.ammo_max
	ranged.ammo_arrows = ranged.ammo_max * int(ranged.definition.count)
	ranged.retreat_ready_at = 0.0
	ranged.next_retreat_scan_at = 0.0
	ranged.random.seed = seed_value
	arena.ground_target.cancel()
	arena.input_capture.right_held = false
	arena.hitstop = 0.0
	arena.requests.clear()
	formation.cancel_input()
	formation.unformed_request = -1
	formation.pending = -1
	_clean(arena.hero, arena.hero.max_health)
	arena.hero.position = Vector3(0, 0, 8)
	arena.prior_position = arena.hero.position
	arena.hero.rotation.y = PI
	arena.yaw = 0.0
	ranged.set_unformed(Formation.State.FOLLOW)
	for i in arena.allies.size():
		var unit: Unit = arena.allies[i]
		_clean(unit, 90 if i < count else 0)
		unit.clock = arena.clock
		unit.statuses.clock = unit.clock
		unit.rotation.y = PI
		unit.last_shot_at = -INF
		unit.shot_recoil_age = INF
		unit.position = arena.hero.position + arena.hero.basis * unit.formation
		Ranged.clear_pose(unit)
		unit.pose(0.0, 0.0)
	for unit: Unit in arena.enemies:
		_clean(unit, 0)
		unit.team = -1
		unit.player_actions = false
		unit.mounted_pose = false
		unit.mounted_skill_armor = CombatControl.Armor.NONE
		unit.profile = Data.UNITS[unit.kind]
		unit.shot_guard_max = float(unit.profile.shot_guard)
		unit.shot_guard = unit.shot_guard_max
		unit.ai_ready_at = INF
		unit.position = Vector3(0, 0, -19)
		unit.clock = arena.clock
		unit.statuses.clock = unit.clock
	formation.update_roster()


func _step(ticks: int = 1) -> void:
	for i in ticks:
		arena._physics_process(DT)


func _setup_target(index: int, point: Vector3, weak: bool = false, shield: bool = false) -> Unit:
	var unit: Unit = arena.enemies[index]
	_enemy_at(unit, point)
	unit.clock = arena.clock
	unit.statuses.clock = unit.clock
	unit.profile = Data.UNITS[unit.kind]
	unit.shot_guard_max = float(unit.profile.shot_guard) if shield else 0.0
	unit.shot_guard = unit.shot_guard_max
	if weak:
		unit.profile = unit.profile.duplicate()
		unit.profile["damage_taken_by_tag"] = {FIRE: 1.60}
	return unit


func _zone(shape: StringName, center: Vector3 = Vector3(0, 0, -10), heading: Vector3 = NORTH) -> Dictionary:
	return {"center": center, "heading": heading, "shape": shape,
		"size": Vector2(9.0, 2.2) if shape == &"rect" else Vector2(4.0, 0.0)}


func _kind(kind: StringName) -> Array[Dictionary]:
	return shots.filter(func(shot: Dictionary) -> bool: return shot.kind == kind)


func _near(actual: float, expected: float, margin: float = EPS) -> bool:
	return absf(actual - expected) <= margin


func _architecture() -> void:
	var files := ["unit.gd", "arena.gd", "hud.gd", "formation.gd", "riding.gd", "horse.gd",
		"regiments/mounted_regiment.gd", "regiments/ranged_regiment.gd", "skills/zone_volley.gd",
		"skills/timed_volley.gd", "skills/locked_volley.gd", "skills/curved_sweep.gd", "systems/ground_target.gd", "systems/projectiles.gd",
		"systems/ground_hazards.gd", "systems/statuses.gd", "fx/regiment_fx.gd", "fx/combat_fx.gd", "fx/ink_canvas.gd", "overhead_bars.gd"]
	var allowed := {'&"crossbow": "res://scripts/poses/crossbow_pose.gd",': true, "var commander: bool:": true}
	var pattern := RegEx.create_from_string("\\b(shield_spear|crossbow|wall_guard|commander|light_cav|steppe_pony|fire_archer)\\b")
	var unexpected: Array[String] = []
	var missing: Array[String] = []
	for file: String in files:
		var path := "res://scripts/" + file
		if not FileAccess.file_exists(path):
			missing.append(file)
			continue
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			if pattern.search(lines[i]) != null and not (file == "unit.gd" and allowed.has(lines[i].strip_edges())) \
					and not (file == "overhead_bars.gd" and lines[i].strip_edges() == "var boss: bool = unit.commander"):
				unexpected.append("%s:%d" % [file, i + 1])
	_case("architecture_no_unit_branches", {"扫描完整": missing.is_empty(), "零兵种分支": unexpected.is_empty()},
		{"branch_count": unexpected.size(), "missing_files": missing.size(), "files": files, "unexpected": unexpected, "missing": missing})


func _roster() -> void:
	var initial_ammo := ranged.ammo
	var properties: Array[Dictionary] = []
	var initial: bool = arena.allies.size() == 24 and ranged.ammo_max == 14
	var shares := 0
	for unit: Unit in arena.allies:
		shares += int(unit.last_shot_at > -INF)
		var info := {"hp": unit.health, "guard": unit.guard_max, "shot_guard": unit.shot_guard_max,
			"walk": unit.walk_speed, "run": unit.run_speed, "shield": bool(unit.profile.shield)}
		if info not in properties:
			properties.append(info)
		initial = initial and unit.health == 90 and unit.guard_max == 0.0 and unit.shot_guard_max == 0.0 \
			and _near(unit.run_speed, 3.5) and _near(unit.walk_speed, 1.55) and not bool(unit.profile.shield)
	initial = initial and ranged.ammo_arrows == 336 - shares
	var geometry := true
	var counts := []
	var grids := []
	for shape: Formation.Shape in [Formation.Shape.ECHELON, Formation.Shape.SKIRMISH]:
		var columns := 8 if shape == Formation.Shape.ECHELON else 6
		var spacing := 1.05 if shape == Formation.Shape.ECHELON else 1.60
		var depth := 1.0 if shape == Formation.Shape.ECHELON else 1.60 * sqrt(0.75)
		_set_slots(shape, Vector3.ZERO)
		var grid: Dictionary = {}
		var anchor := INF
		for point: Vector3 in formation.assigned.values():
			anchor = minf(anchor, point.z)
		for point: Vector3 in formation.assigned.values():
			var row := roundi((point.z - anchor) / depth)
			if not grid.has(row):
				grid[row] = []
			grid[row].append(point.x)
			geometry = geometry and _near(point.z - anchor, row * depth, 0.01)
		var sorted: Array = grid.keys()
		sorted.sort()
		var starts: Array[float] = []
		for row: int in sorted:
			var xs: Array = grid[row]
			xs.sort()
			geometry = geometry and xs.size() == columns
			starts.append(xs[0])
			for col in range(1, xs.size()):
				geometry = geometry and _near(float(xs[col]) - float(xs[col - 1]), spacing, 0.01)
		for i in range(1, starts.size()):
			geometry = geometry and _near(absf(starts[i] - starts[i - 1]), spacing * 0.5, 0.01)
		counts.append(formation.assigned.size())
		grids.append(grid)
	var order := formation.order_number
	_key(KEY_F3)
	_step()
	var no_f3 := formation.order_number == order
	_clean(arena.allies[0], 0)
	formation.update_roster()
	for shape: Formation.Shape in [Formation.Shape.ECHELON, Formation.Shape.SKIRMISH]:
		_set_slots(shape, Vector3.ZERO)
		counts.append(formation.assigned.size())
	_case("roster_and_formation", {"编制和基础属性": initial, "星级统御": ranged.definition.stars == 2 and ranged.definition.command_cost == 35,
		"阵型间距和唯一槽": geometry and counts == [24, 24, 23, 23], "F3 无效": no_f3},
		{"units": arena.allies.size(), "slots": counts, "ammo_rounds_after_spawn": initial_ammo, "spawn_launches": shares, "properties": properties, "row_x": grids})


func _model() -> void:
	var unit: Unit = arena.allies[2]
	var model: Node3D = unit.profile.model.instantiate()
	var root_part := model.find_child("body", true, false)
	var root := root_part.get_parent()
	var expected := {"footA": root.name, "footB": root.name, "body": root.name, "head": root.name, "armA": "body",
		"armB": "body", "face_open": "head", "face_tight": "head", "face_happy": "head", "rocket_case": "body",
		"weapon": "armB", "magazine": "weapon"}
	arena.add_child(model)
	var hierarchy := root == model or root.get_parent() == model
	var parents := {}
	var height := 0.0
	var case_width := INF
	for part: String in expected:
		var mesh := model.find_child(part, true, false) as MeshInstance3D
		if mesh == null:
			hierarchy = false
			continue
		parents[part] = str(mesh.get_parent().name)
		hierarchy = hierarchy and str(mesh.get_parent().name) == str(expected[part])
		height = maxf(height, (mesh.global_transform * mesh.get_aabb()).end.y)
		if part == "rocket_case":
			case_width = (mesh.global_transform * mesh.get_aabb()).size.x
	var magazine := model.find_child("magazine", true, false) as MeshInstance3D
	var arrow_tip_z := (magazine.transform * magazine.get_aabb()).end.z
	var origin: Vector3 = unit.profile.muzzle
	var tip: Vector3 = unit.profile.weapon_tip
	var anchor_error := maxf(absf(tip.z - arrow_tip_z), origin.distance_to(Vector3(0.0, 0.035, 0.364)))
	model.queue_free()
	_case("model_parts_and_anchors", {"部件和父子关系": hierarchy, "高度": height <= 1.05 + EPS,
		"背箱宽": case_width <= 0.252 + EPS, "箭轴和出箭点": anchor_error <= 0.01 and _near(origin.y, tip.y) and _near(origin.x, tip.x)},
		{"height_m": height, "case_width_m": case_width, "anchor_error_m": anchor_error, "parents": parents})


func _aiming() -> void:
	_reset()
	var target: GroundTarget = arena.ground_target
	var unpaid := true
	var cancelled := true
	var fees := []
	var times := []
	var gates := true
	for i in 2:
		var skill := ranged.skills[i] as ZoneVolley
		var key := KEY_1 if i == 0 else KEY_2
		for cancel in 4:
			_key(key)
			_step()
			unpaid = unpaid and target.active and ranged.ammo_arrows == 336 and skill.ready_at == 0.0
			match cancel:
				0:
					_mouse(MOUSE_BUTTON_RIGHT)
				1:
					_key(KEY_ESCAPE)
				2:
					_key(key)
				3:
					for tick in 479:
						target.step(DT)
					cancelled = cancelled and target.active
					target.step(DT)
			cancelled = cancelled and not target.active and ranged.ammo_arrows == 336 and skill.ready_at == 0.0
		_key(key)
		_step()
		if i == 1:
			_aim_reticle_enemy()
		var confirmed := float(arena.clock)
		_mouse(MOUSE_BUTTON_LEFT)
		fees.append(336 - ranged.ammo_arrows)
		times.append(skill.ready_at - confirmed)
		skill.finish()
		arena.clock = skill.ready_at - DT
		gates = gates and not skill.can_start().is_empty()
		arena.clock += DT
		gates = gates and skill.can_start().is_empty()
		ranged.ammo_arrows = 336
		ranged.ammo = 14
	_reset()
	for i in 90:
		arena._update_camera(DT)
	var base_pitch: float = arena._camera_pitch()
	var base_distance: float = arena.camera_distance
	arena.begin_ground_target(1, wall.target_params())
	for i in 60:
		arena._update_camera(DT)
	var pitch := float(arena._camera_pitch()) - base_pitch
	var zoom := float(arena.camera_distance) - base_distance
	target.cancel()
	for i in 60:
		arena._update_camera(DT)
	var restored := _near(arena._camera_pitch(), base_pitch, 0.5) and _near(arena.camera_distance, base_distance, 0.15)
	arena.begin_ground_target(1, wall.target_params())
	ranged.ammo_arrows = 47
	_mouse(MOUSE_BUTTON_LEFT)
	var rejected := ranged.active_skill == null and ranged.ammo_arrows == 47
	ranged.ammo_arrows = 8
	arena.begin_ground_target(2, locked.target_params())
	_mouse(MOUSE_BUTTON_LEFT)
	var empty: bool = target.active and ranged.ammo_arrows == 8 and locked.ready_at == 0.0 \
		and arena.hud.feedback.text == "需锁定敌方目标"
	var foe := _aim_reticle_enemy()
	var selection := target.selection()
	var invalid := true
	for team: int in [1, 0]:
		foe.team = team
		ranged.issue(2, selection)
		invalid = invalid and ranged.active_skill == null and ranged.ammo_arrows == 8 and locked.ready_at == 0.0
	foe.team = -1
	foe.health = 0
	ranged.issue(2, selection)
	invalid = invalid and ranged.active_skill == null and ranged.ammo_arrows == 8 and locked.ready_at == 0.0
	foe.health = 1000
	for unit: Unit in arena.allies:
		unit._begin_control(CombatControl.State.STAGGER_HEAVY, NORTH, 0.0, 1.0, 0.0)
	ranged.issue(2, selection)
	invalid = invalid and ranged.active_skill == null and ranged.ammo_arrows == 8 and locked.ready_at == 0.0
	for unit: Unit in arena.allies:
		unit.clear_control(false)
	ranged.ammo_arrows = 7
	ranged.issue(2, selection)
	invalid = invalid and ranged.active_skill == null and ranged.ammo_arrows == 7 and locked.ready_at == 0.0
	ranged.ammo_arrows = 8
	_mouse(MOUSE_BUTTON_LEFT)
	var paid_last: bool = ranged.active_skill == locked and ranged.ammo_arrows == 0 and not arena.requests.has("attack")
	_case("aim_enter_confirm_cancel", {"进入无费用": unpaid, "四种取消": cancelled, "确认扣弹和冷却": fees == [48, 8]
		and _near(times[0], 16.0) and _near(times[1], 12.0) and gates,
		"镜头": pitch > arena.AIM_VIEW_PITCH * 0.90 and zoom > arena.AIM_VIEW_DISTANCE * 0.85 and restored,
		"逐支费用边界": rejected and paid_last, "空点保留与拒绝条件": empty and invalid}, {"fees": fees, "cooldowns": times, "pitch_lift": pitch, "zoom_gain": zoom})


func _aim_reticle_enemy() -> Unit:
	arena._update_camera(0.0)
	arena._update_ground_target()
	var foe := _setup_target(0, arena.ground_target.point)
	arena._update_ground_target()
	return foe


func _lock_zone(unit: Unit) -> Dictionary:
	var zone := _zone(&"unit_lock", unit.position)
	zone.locked_unit = unit
	zone.size = Vector2(0.42, 0.0)
	return zone


func _preview() -> void:
	_reset()
	var target: GroundTarget = arena.ground_target
	target.begin(1, wall.target_params())
	target.aim_at(NORTH * 60, Vector3.ZERO)
	var limits := _near(target.point.length(), 30.0, 0.005)
	target.aim_at(Vector3.ZERO, Vector3.ZERO)
	limits = limits and _near(target.point.length(), 6.0, 0.005)
	target.aim_at(NORTH * 10, Vector3.ZERO)
	var original := target.selection()
	var center: Vector3 = original.center
	var along := Vector3.UP.cross(NORTH)
	var swaps := GroundTarget.contains(original, center + along * 4.40) \
		and not GroundTarget.contains(original, center + along * 4.60) \
		and GroundTarget.contains(original, center + NORTH * 1.05) \
		and not GroundTarget.contains(original, center + NORTH * 1.20)
	_hold_aim_key(KEY_D, 45, DT)
	target.aim_at(NORTH * 10, Vector3.ZERO)
	var turned := target.selection()
	var clockwise := rad_to_deg(NORTH.signed_angle_to(target.heading, Vector3.DOWN))
	swaps = swaps and _near(clockwise, 90.0, 0.01) and center.distance_to(target.point) <= 0.005 \
		and not GroundTarget.contains(turned, center + along * 4.4) and GroundTarget.contains(turned, center + NORTH * 4.4)
	arena._regiment_status()
	var rect_hud: String = arena.hud.regiment_label.text
	_hold_aim_key(KEY_A, 45, DT)
	target.aim_at(NORTH * 10, Vector3.ZERO)
	swaps = swaps and target.heading.distance_to(NORTH) < EPS
	_key(KEY_D)
	target.cancel()
	target.begin(1, wall.target_params())
	target.aim_at(NORTH * 10, Vector3.ZERO)
	swaps = swaps and target.heading.distance_to(NORTH) < EPS
	target.begin(2, chain.target_params())
	target.aim_at(NORTH * 60, Vector3.ZERO)
	limits = limits and _near(target.point.length(), 32.0, 0.005)
	target.aim_at(Vector3.ZERO, Vector3.ZERO)
	limits = limits and _near(target.point.length(), 6.0, 0.005)
	target.aim_at(NORTH * 10, Vector3.ZERO)
	var burning := _setup_target(0, center + Vector3.RIGHT * 3.99)
	burning.statuses.apply(BURNING, 4.0)
	var weak := _setup_target(1, center + Vector3.LEFT, true)
	_setup_target(2, center + Vector3.BACK)
	var friend := _setup_target(3, center + Vector3.LEFT * 2.0, true)
	friend.team = 1
	var dead := _setup_target(4, center, true)
	dead.health = 0
	_setup_target(5, center + Vector3.LEFT * 4.01, true)
	var still := target.heading
	_key(KEY_D)
	target.refresh_candidates(arena.enemies, 1)
	arena._regiment_status()
	var circle_hud: String = arena.hud.regiment_label.text
	var selected := target.highlighted == [burning, weak]
	var unrotated := not target.rotatable and target.heading == still
	target.cancel()
	var lock_bounds := _lock_boundaries()
	_release_aim_keys()
	_case("rotated_rect_and_disk_preview", {"距离夹取": limits, "旋转与范围交换": swaps, "圆盘不旋转": unrotated,
		"候选筛选清理": selected and target.highlighted.is_empty(), "吸附、射程和同距顺序": lock_bounds, "HUD": "按住 A / D 旋转" in rect_hud and "可传火目标 2" in circle_hud},
		{"held_rotation_deg": clockwise, "circle_highlights": 2 if selected else -1})


func _lock_boundaries() -> bool:
	var aim: GroundTarget = arena.ground_target
	aim.begin(2, locked.target_params())
	var first := _setup_target(0, NORTH * 10)
	var candidates: Array[Unit] = [first]
	var passes := true
	for gap: float in [1.99, 2.01]:
		aim.aim_at(first.position + Vector3.RIGHT * gap, Vector3.ZERO)
		aim.refresh_candidates(candidates, 1)
		passes = passes and (aim.locked_unit == first if gap < 2.0 else aim.locked_unit == null) and aim.chain_preview.is_empty()
	for radius: float in [5.99, 6.00, 32.00, 32.01]:
		first.position = NORTH * radius
		aim.aim_at(first.position, Vector3.ZERO)
		aim.refresh_candidates(candidates, 1)
		passes = passes and (aim.locked_unit == first if radius >= 6.0 and radius <= 32.0 else aim.locked_unit == null)
	first.position = NORTH * 10.0 + Vector3.RIGHT
	var second := _setup_target(1, NORTH * 10.0 + Vector3.LEFT, true)
	second.statuses.apply(FUSE, 4.0)
	aim.aim_at(NORTH * 10.0, Vector3.ZERO)
	aim.refresh_candidates([first, second], 1)
	passes = passes and aim.locked_unit == first and aim.chain_preview.is_empty()
	aim.refresh_candidates([second, first], 1)
	passes = passes and aim.locked_unit == second and aim.chain_preview == [first]
	aim.cancel()
	return passes and aim.locked_unit == null and aim.chain_preview.is_empty()


func _fire_at(kind: StringName, target: Unit, damage: int, cast: Projectiles.Cast = null,
		origin: Vector3 = Vector3(0, 0.5, 0), team: int = 1) -> void:
	var landing := target.position.slide(Vector3.UP)
	var offset := (landing - origin).slide(Vector3.UP)
	ranged.projectiles.fire(origin, offset.normalized(), kind, team, damage, offset.length(), null, landing, cast)


func _simulate(ticks: int, targets: Array[Unit]) -> void:
	for i in ticks:
		arena.clock += DT
		for unit in targets:
			unit.advance_control(DT)
		ranged.projectiles.step(DT, arena.clock, targets)


func _until_hit(targets: Array[Unit]) -> Dictionary:
	var previous := ranged.projectiles.hit_total
	for i in 130:
		_simulate(1, targets)
		if ranged.projectiles.hit_total > previous:
			return ranged.projectiles.hit_events.back()
	return {}


func _normal() -> void:
	_reset(1)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var unit: Unit = arena.allies[0]
	unit.position = Vector3.ZERO
	unit.pose(0.0, 0.0)
	var enemy := _setup_target(0, NORTH * 33.9)
	arena.ready_enemy_list.assign([enemy])
	var gunner: Ranged.Gunner = ranged.gunners[unit]
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	var pitch_error := INF
	var actual_pitch := INF
	if shots.size() == 1:
		var launch: Vector3 = shots[0].velocity
		actual_pitch = rad_to_deg(atan2(launch.y, launch.slide(Vector3.UP).length()))
		var weapon_axis := unit.pose_weapon.global_basis.z.normalized()
		pitch_error = absf(actual_pitch - rad_to_deg(asin(weapon_axis.y)))
	var anchor := gunner.phase_ready_at
	arena.clock = anchor
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	if not shots.is_empty():
		var launch: Vector3 = shots[0].velocity
		actual_pitch = rad_to_deg(atan2(launch.y, launch.slide(Vector3.UP).length()))
		pitch_error = absf(actual_pitch - rad_to_deg(asin(unit.pose_weapon.global_basis.z.normalized().y)))
	var jitter := lerpf(1.0 - float(ranged.attack.shot_jitter), 1.0 + float(ranged.attack.shot_jitter), float(gunner.stagger_state) / Ranged.STAGGER_DIVISOR)
	var fast_reload := _near(gunner.next_shot_at - anchor, ranged._reload_base(2.76) * gunner.cadence_factor * jitter) and _near(ranged.shoot_reload(), 2.76)
	_simulate(120, [enemy])
	var range_hit := enemy.health == 991 and ranged.ammo_arrows == 335
	ranged.projectiles.clear()
	gunner.next_shot_at = 0.0
	shots.clear()
	enemy.position = NORTH * 34.1
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	var outside := shots.is_empty()
	enemy.position = NORTH.rotated(Vector3.UP, deg_to_rad(61.0)) * 14.0
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	var sector := shots.is_empty()
	ranged.set_unformed(Formation.State.FREE)
	var normal_reload := _near(ranged.shoot_reload(), 3.0)
	enemy.position = NORTH * 4.0
	arena.clock += 0.11
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	arena.clock = gunner.phase_ready_at
	ranged._try_basic(unit, gunner, NORTH, 0.0, DT)
	var near_pitch := INF
	var near_error := INF
	if shots.size() == 1:
		var launch: Vector3 = shots[0].velocity
		near_pitch = rad_to_deg(atan2(launch.y, launch.slide(Vector3.UP).length()))
		near_error = absf(near_pitch - rad_to_deg(asin(unit.pose_weapon.global_basis.z.normalized().y)))
	_reset(1)
	enemy = _setup_target(0, NORTH * 10, false, true)
	var guard_before := enemy.shot_guard
	_fire_at(NORMAL, enemy, 9)
	var block := _until_hit([enemy])
	var shield: bool = not block.is_empty() and block.blocked and _near(enemy.shot_guard, guard_before - 18.0) \
		and enemy.health == 1000 and not enemy.statuses.has(BURNING)
	enemy.passive_guard = true
	enemy.spear_braced = true
	guard_before = enemy.shot_guard
	_fire_at(NORMAL, enemy, 9)
	block = _until_hit([enemy])
	shield = shield and not block.is_empty() and block.blocked and _near(guard_before, enemy.shot_guard)
	enemy.passive_guard = false
	enemy.spear_braced = false
	enemy.rotation.y = deg_to_rad(71.0)
	_fire_at(NORMAL, enemy, 9)
	block = _until_hit([enemy])
	shield = shield and not block.is_empty() and not block.blocked and enemy.health == 991
	enemy = _setup_target(0, NORTH * 10)
	# 鞍侧减伤通过真实下降段与周期结算同时检验。
	enemy.statuses.apply(&"saddle_hide", 5.0, {"arrow_multiplier": 0.30})
	_fire_at(NORMAL, enemy, 9)
	var deflect := _until_hit([enemy])
	var saddle: bool = not deflect.is_empty() and deflect.deflected and enemy.health == 997
	for i in 3:
		_simulate(60, [enemy])
		saddle = saddle and enemy.health == 996 - i
	enemy = _setup_target(0, NORTH * 0.25)
	_fire_at(NORMAL, enemy, 9, null, Vector3(0, 0.25, 0))
	_simulate(10, [enemy])
	var descend := ranged.projectiles.has_flying() and enemy.health == 1000
	var contact := _until_hit([enemy])
	descend = descend and not contact.is_empty() and Vector3(contact.velocity).y < 0.0
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	enemy = _setup_target(0, NORTH * 15)
	_step(ceili(ranged.shoot_reload() * float(ranged.attack.first_shot_spread) / DT) + 1)
	var volley := _kind(NORMAL).size() == 24 and ranged.ammo == 13 and ranged.ammo_arrows == 312
	_reset(1)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	ranged.ammo = 0
	ranged.ammo_arrows = 0
	unit.position = Vector3.ZERO
	enemy = _setup_target(0, NORTH * 1.15)
	_step(30)
	var melee := enemy.health == 996
	_case("normal_arc_and_guard", {"33.9 命中与 34.1 拒射": range_hit and outside, "射界": sector,
		"装填": fast_reload and normal_reload, "下降段限定": descend, "盾与拒马": shield, "潜驰直击与三跳": saddle,
		"满员一轮": volley, "空弹近战": melee, "实际出射角和枪口": pitch_error <= 1.0 and actual_pitch <= 55.0 + EPS,
		"近距上限": _near(near_pitch, 55.0, 0.01) and near_error <= 1.0},
		{"pitch_deg": actual_pitch, "weapon_error_deg": pitch_error, "near_pitch_deg": near_pitch,
		"near_weapon_error_deg": near_error, "melee_hp": enemy.health})


func _dot() -> void:
	_reset(1)
	var direct := []
	var ticks := []
	for weak: bool in [false, true]:
		var target := _setup_target(0, NORTH * 12, weak)
		_fire_at(NORMAL, target, 9)
		_until_hit([target])
		direct.append(1000 - target.health)
		var chunks := []
		for i in 3:
			var hp := target.health
			_simulate(59, [target])
			chunks.append(target.health == hp)
			_simulate(1, [target])
			chunks.append(hp - target.health)
		var last := target.health
		_simulate(60, [target])
		chunks.append(last == target.health)
		ticks.append(chunks)
	var dummy := _setup_target(0, NORTH * 12)
	Statuses.apply_dot(dummy.statuses, Data.IGNITION_DOT, 1)
	_simulate(30, [dummy])
	Statuses.apply_dot(dummy.statuses, Data.HAZARD_DOT, 1)
	_simulate(60, [dummy])
	Statuses.apply_dot(dummy.statuses, Data.IGNITION_DOT, 1)
	var refreshed := [1000 - dummy.health]
	for i in 3:
		_simulate(60, [dummy])
		refreshed.append(1000 - dummy.health)
	_simulate(60, [dummy])
	refreshed.append(1000 - dummy.health)
	var excluded := true
	for reason in 3:
		dummy = _setup_target(0, NORTH * 12)
		Statuses.apply_dot(dummy.statuses, Data.IGNITION_DOT, 1)
		_simulate(40, [dummy])
		match reason:
			0:
				dummy.apply_tagged_damage({FIRE: 1000.0}, 1, NORTH, CombatControl.State.NONE)
				excluded = excluded and dummy.statuses.periodic_damage.is_empty()
			1:
				dummy.statuses.clear()
			2:
				dummy.team = 1
		var before := dummy.health
		_simulate(120, [dummy])
		excluded = excluded and dummy.health == before
		dummy.team = -1
	_case("dot_refresh_and_fire_multiplier", {"直击": direct == [9, 11],
		"首跳末跳与易燃倍率": ticks == [[true, 3, true, 3, true, 3, true], [true, 5, true, 5, true, 5, true]],
		"最强跳量与原相位": refreshed == [5, 10, 15, 20, 20], "死亡、清场、转队": excluded},
		{"direct": direct, "ticks": ticks, "refreshed_loss": refreshed})


func _wall_distribution() -> void:
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var heading := NORTH.rotated(Vector3.DOWN, PI / 2)
	var zone := _zone(&"rect", NORTH * 10, heading)
	var width_axis := Vector3.UP.cross(heading)
	var center: Vector3 = zone.center
	var confirm := float(arena.clock)
	ranged.issue(1, zone)
	_step(41)
	var before := _kind(BAND).is_empty()
	_step()
	var first := _kind(BAND).size()
	_step(7)
	var still := _kind(BAND).size()
	_step()
	var volley := _kind(BAND)
	var slots := {}
	var chunks := PackedInt32Array()
	chunks.resize(12)
	var wave_rows := [0, 0]
	var distribution := true
	var cast_id := 0
	for i in volley.size():
		var shot := volley[i]
		var offset := Vector3(shot.landing) - center
		var along := offset.dot(width_axis)
		var across := offset.dot(heading)
		var j := i % 24
		var wave := floori(float(i) / 24.0)
		var index := 2 * j + wave
		distribution = distribution and _near(along, (float(index) + 0.5) / 48.0 * 9.0 - 4.5, 0.01) \
			and _near(across, -0.55 if (j + wave) % 2 == 0 else 0.55, 0.01)
		chunks[clampi(floori((along / 9.0 + 0.5) * 12), 0, 11)] += 1
		if across < 0.0 and wave < 2:
			wave_rows[wave] += 1
		slots[roundi(along * 1000)] = true
		cast_id = shot.cast
	var born := -INF
	var ground := -INF
	for i in 180:
		_step()
		if not ranged.projectiles.hazards.active_zones.is_empty():
			born = ranged.projectiles.hazards.active_zones[0].born
			var events := ranged.projectiles.expire_events
			ground = events.back().time if not events.is_empty() else -INF
			break
	var hazards := ranged.projectiles.hazards
	var started: bool = hazards.events.size() == 1 and born == ground and hazards.events[0].id == cast_id
	if started:
		var live: Dictionary = hazards.active_zones[0]
		started = live.center == center and live.heading == heading and live.size == zone.size
	_step(420)
	var expired := hazards.events.size() == 2 and hazards.active_zones.is_empty()
	var expiration := float(hazards.events.back().time) - born if expired else -1.0
	var target := _setup_target(0, center)
	_step()
	var crossed := GroundTarget.intersects_segment(zone, center - heading * 3.0, center + heading * 3.0)
	var bounds := GroundTarget.contains(zone, center + heading * 1.09) and not GroundTarget.contains(zone, center + heading * 1.11)
	_case("wall_distribution_and_lifetime", {"两波帧时序": before and first == 24 and still == 24 and volley.size() == 48
		and _near(volley[0].time - confirm, 0.70, DT + EPS) and _near(volley[24].time - volley[0].time, 0.12, DT + EPS),
		"槽位、行和分段": distribution and slots.size() == 48 and wave_rows == [12, 12] and Array(chunks).all(func(x: int) -> bool: return x == 4),
		"实际触地建区和到期": started and expired and _near(expiration, 7.0, DT + EPS) and target.health == 1000,
		"横穿与 90° 边界": crossed and bounds},
		{"shots": volley.size(), "long_segments": Array(chunks), "negative_rows": wave_rows, "life_s": expiration})


func _hazard(zone: Dictionary, team: int = 1) -> void:
	var effects: Array = Data.PROJECTILES[BAND].on_ground
	ranged.projectiles.hazards.spawn_zone(zone, team, 77, arena.clock, effects[0])


func _on_zone(ticks: int, targets: Array[Unit], previous: PackedVector3Array = PackedVector3Array()) -> void:
	for i in ticks:
		arena.clock += DT
		for unit in targets:
			unit.advance_control(DT)
		ranged.projectiles.hazards.step(arena.clock, targets, previous, arena.area_damage_factor)


func _wall_contact() -> void:
	_reset()
	var zone := _zone(&"rect")
	var center: Vector3 = zone.center
	var plain := _setup_target(0, center)
	var weak := _setup_target(1, center + Vector3.RIGHT * 0.8, true)
	var friend := _setup_target(2, center)
	friend.team = 1
	var neutral := _setup_target(3, center)
	neutral.team = 0
	var rider := _setup_target(4, center + NORTH * 1.84)
	rider.mounted_pose = true
	var edge := _setup_target(5, center + NORTH * 1.86)
	edge.mounted_pose = true
	var walker := _setup_target(6, center + NORTH * 1.84)
	var armor_one := _setup_target(7, center + Vector3.RIGHT)
	armor_one.player_actions = true
	armor_one.mounted_pose = true
	armor_one.mounted_skill_armor = CombatControl.Armor.STAGGER
	var armor_all := _setup_target(8, center + Vector3.LEFT)
	armor_all.player_actions = true
	armor_all.mounted_pose = true
	armor_all.mounted_skill_armor = CombatControl.Armor.ALL
	rider.statuses.apply(&"slowed", 1.0, {"speed_factor": 0.65})
	var targets: Array[Unit] = [plain, weak, friend, neutral, rider, edge, walker, armor_one, armor_all]
	_hazard(zone)
	var system := ranged.projectiles.hazards
	system.step(arena.clock, targets, PackedVector3Array(), arena.area_damage_factor)
	var draws: int = arena.combat_fx.fear_overlay_draw_count
	arena.combat_fx.step(DT)
	await RenderingServer.frame_post_draw
	var fear_draws := int(arena.combat_fx.fear_overlay_draw_count) - draws
	var immediate := plain.health == 990 and weak.health == 984 and plain.control_state == CombatControl.State.NONE \
		and plain.statuses.has(FUSE) and weak.statuses.has(FUSE)
	var valid_fear := rider.statuses.has(&"frightened") and _near(rider.status_velocity(NORTH).length(), 0.65, 0.01)
	var excluded := friend.health == 1000 and neutral.health == 1000 and not friend.statuses.has(BURNING) \
		and not neutral.statuses.has(BURNING) and not edge.statuses.has(&"frightened") and not walker.statuses.has(&"frightened") \
		and not armor_one.statuses.has(&"frightened") and not armor_all.statuses.has(&"frightened") and armor_one.health == 990 and armor_all.health == 990
	for unit: Unit in [friend, neutral, rider, edge, walker]:
		excluded = excluded and not unit.statuses.has(FUSE)
	rider.position = center + NORTH * 3.0
	_on_zone(60, targets)
	var dot := plain.health == 985 and weak.health == 976
	_on_zone(1, targets)
	var blended_fear := rider.status_velocity(NORTH).length()
	valid_fear = valid_fear and _near(blended_fear, 0.70, 0.01)
	_on_zone(59, targets)
	valid_fear = valid_fear and _near(rider.status_velocity(NORTH).length(), 1.00, 0.01)
	plain.position = center + NORTH * 4
	_on_zone(58, targets)
	plain.position = center
	_on_zone(1, targets)
	var last: float = system.active_zones[0].hit_at[plain.get_instance_id()]
	var throttle := system.hit_total == 4
	_on_zone(1, targets)
	throttle = throttle and _near(float(system.active_zones[0].hit_at[plain.get_instance_id()]) - last, 3.0, DT + EPS)
	_on_zone(234, targets)
	throttle = throttle and system.hit_total == 12
	var crossing := _setup_target(9, center + NORTH * 3)
	crossing.mounted_pose = true
	_on_zone(1, [crossing], PackedVector3Array([center - NORTH * 3]))
	var sweep := crossing.health == 990 and crossing.statuses.has(&"frightened")
	# 区熄灭之后验证最后一轮附着伤害仍然单独按四跳结算。
	var elapsed_losses := []
	_reset()
	plain = _setup_target(0, center)
	_hazard(zone)
	system.step(arena.clock, [plain], PackedVector3Array(), arena.area_damage_factor)
	plain.position += NORTH * 4.0
	for i in 5:
		_on_zone(60, [plain])
		elapsed_losses.append(1000 - plain.health)
	dot = dot and elapsed_losses == [15, 20, 25, 30, 30]
	_case("wall_contact_and_fear", {"接触和易燃": immediate and dot, "每三秒限频": throttle, "敌我和霸体": excluded,
		"减速来源独立": valid_fear, "单帧跨区": sweep, "受惊覆盖层绘制": fear_draws >= 1}, {"single_contact_losses": elapsed_losses, "rehit_s": 3.0,
		"fear_margin_m": 0.75, "remaining_speed_factor": blended_fear, "overlay_draws": fear_draws})


func _chain_distribution() -> void:
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var center := NORTH * 12.0
	var zone := _zone(&"circle", center)
	chain.start(zone)
	_step(30)
	var lands := _kind(CHAIN)
	var quadrants := [0, 0, 0, 0]
	var gap := INF
	var clipped := true
	for i in lands.size():
		var at: Vector3 = lands[i].landing
		var offset := at - center
		clipped = clipped and offset.length() <= 4.001 and _near(lands[i].time, lands[0].time)
		quadrants[int(offset.x < 0.0) + 2 * int(offset.z < 0.0)] += 1
		for j in i:
			gap = minf(gap, at.distance_to(lands[j].landing))
	var spread := lands.size() == 24 and clipped and gap >= 0.90 \
		and quadrants.all(func(number: int) -> bool: return number >= 4)
	var records: Array[Dictionary] = []
	var rate := true
	for speed: float in [0.0, 1.2]:
		for seed_value: int in [104, 502, 1204]:
			var record := _chain_hit_trial(zone, speed, seed_value)
			records.append(record)
			rate = rate and int(record.direct) >= (10 if speed == 0.0 else 8) \
				and int(record.reached) >= (6 if speed == 0.0 else 5) and int(record.bursts) >= 1 \
				and int(record.max_aimed_per_target) <= 2 and int(record.shots) == 24 \
				and int(record.launch_ticks) == 1
	_case("chain_distribution_and_hit_rate", {"空圈不扎堆": spread, "实弹命中率和补准上限": rate},
		{"empty_min_gap_m": gap, "quadrants": quadrants, "trials": records})


func _chain_hit_trial(zone: Dictionary, speed: float, seed_value: int) -> Dictionary:
	_reset(24, seed_value)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var center: Vector3 = zone.center
	var targets: Array[Unit] = []
	for i in 12:
		var point := center + Vector3((i % 4 - 1.5) * 1.18 - 0.80, 0, (floori(float(i) / 4.0) - 1.0) * 1.26)
		var dummy := _setup_target(i, point, true)
		dummy.shot_guard_max = 0.0
		targets.append(dummy)
	chain.start(zone)
	var direct := 0
	var next_hit := ranged.projectiles.hit_total
	var victims := {}
	var launches := {}
	var aim_slots := {}
	var bursts := 0
	for i in 140:
		arena.clock += DT
		ranged.advance(DT)
		for target in targets:
			target.position.x += speed * DT
			target.advance_control(DT)
		for shooter: Unit in ranged.gunners:
			if i == 29:
				chain.pose_unit(shooter, DT)
		ranged.complete_step()
		if i == 29:
			var volley := _kind(CHAIN)
			for index in volley.size():
				var shot := volley[index]
				launches[shot.time] = true
				if index % 2 == 0:
					continue
				var landing: Vector3 = shot.landing
				var from: Vector3 = shot.from
				var delay := Projectiles.arc_flight_time((landing - from).slide(Vector3.UP).length(), Data.PROJECTILES[CHAIN])
				var best_distance := INF
				var best: Unit
				for target in targets:
					var distance := landing.distance_squared_to(target.position + Vector3.RIGHT * speed * delay)
					if distance < best_distance:
						best_distance = distance
						best = target
				if best != null:
					aim_slots[best] = int(aim_slots.get(best, 0)) + 1
		ranged.projectiles.step(DT, arena.clock, targets)
		var events := ranged.projectiles.hit_events
		var fresh := mini(ranged.projectiles.hit_total - next_hit, events.size())
		for event_index in range(events.size() - fresh, events.size()):
			if events[event_index].blocked:
				continue
			direct += 1
			victims[events[event_index].target] = true
		next_hit = ranged.projectiles.hit_total
		for event: Dictionary in ranged.projectiles.impact_effect_events:
			if not _near(event.time, arena.clock):
				continue
			bursts += 1
			for target: Unit in event.victims:
				victims[target] = true
	var max_aimed := 0
	for count: int in aim_slots.values():
		max_aimed = maxi(max_aimed, count)
	return {"seed": seed_value, "mps": speed, "direct": direct, "reached": victims.size(), "bursts": bursts,
		"max_aimed_per_target": max_aimed, "shots": _kind(CHAIN).size(), "launch_ticks": launches.size()}


func _chain_bound() -> void:
	_reset(1)
	var center := NORTH * 9
	var root := _setup_target(0, center, true)
	var b := _setup_target(1, center + Vector3.RIGHT * 2.40)
	var c := _setup_target(2, center + Vector3.RIGHT * 4.80)
	var d := _setup_target(3, center + Vector3.RIGHT * 7.20)
	var friend := _setup_target(4, center + Vector3.LEFT * 0.50)
	friend.team = 1
	var cast := ranged.projectiles.make_cast(_zone(&"circle", center))
	var targets: Array[Unit] = [root, b, c, d, friend]
	_fire_at(CHAIN, root, 8, cast)
	var hit := _until_hit(targets)
	var b0 := b.position
	var effects := ranged.projectiles.impact_effect_events
	var root_frame := effects.size() == 1 and not hit.is_empty() and _near(effects[0].time, hit.time) \
		and root.health == 987 and b.health == 988 and b.control_state == CombatControl.State.STAGGER \
		and _near(b.control_duration, 1.0) and c.health == 1000
	var start := float(arena.clock)
	_simulate(13, targets)
	var none_early := c.health == 1000
	_simulate(1, targets)
	var delay := float(effects[1].time) - start if effects.size() > 1 else -1.0
	var phase := c.health == 988 and d.health == 1000 and root.health == 987 and friend.health == 1000 \
		and b0.distance_to(b.position + b.take_control_step(DT)) <= 0.01 \
		and _near(delay, 0.22, DT + EPS) and effects.size() == 2 and int(effects[1].depth) == 1 and effects[1].has("from")
	var before := ranged.projectiles.impact_effect_total
	_fire_at(CHAIN, c, 8, cast, Vector3(c.position.x, 0.5, 0))
	_until_hit(targets)
	var no_reset := ranged.projectiles.impact_effect_total == before
	_reset()
	root = _setup_target(0, center, true)
	b = _setup_target(1, center + Vector3.RIGHT * 2.49)
	c = _setup_target(2, center + Vector3.LEFT * 2.51)
	cast = ranged.projectiles.make_cast(_zone(&"circle", center))
	_fire_at(CHAIN, root, 8, cast)
	_until_hit([root, b, c])
	var radius := b.health == 988 and c.health == 1000
	var splash_ticks := []
	for i in 4:
		_simulate(60, [root, b, c])
		splash_ticks.append(1000 - b.health)
	_reset()
	var clear := _setup_target(0, center)
	cast = ranged.projectiles.make_cast(_zone(&"circle", center))
	_fire_at(CHAIN, clear, 8, cast)
	_until_hit([clear])
	var clean := clear.health == 992 and not clear.statuses.has(BURNING) and ranged.projectiles.impact_effect_events.is_empty()
	_reset()
	root = _setup_target(0, center, true)
	root.health = 1
	b = _setup_target(1, center + Vector3.RIGHT * 1.9)
	cast = ranged.projectiles.make_cast(_zone(&"circle", center))
	_fire_at(CHAIN, root, 8, cast)
	_until_hit([root, b])
	var died := root.health == 0 and b.health == 988
	_reset()
	var many: Array[Unit] = []
	cast = ranged.projectiles.make_cast(_zone(&"circle", center))
	for i in 16:
		var unit := _setup_target(i, center + Vector3((i % 4 - 1.5) * 1.01, 0, (floori(float(i) / 4.0) - 1.5) * 1.01), true)
		unit.shot_guard_max = 0.0
		many.append(unit)
	for i in many.size():
		var target := many[i]
		_fire_at(CHAIN, target, 8, cast, target.position + Vector3.UP * 0.5 + Vector3.BACK * 7.0)
	_simulate(120, many)
	var bounded := not cast.sources.is_empty() and cast.sources.size() <= 8 and ranged.projectiles.delayed_overflow == 0 \
		and ranged.projectiles.impact_effect_total - before >= 0
	for event: Dictionary in ranged.projectiles.impact_effect_events:
		bounded = bounded and int(event.depth) <= 1 and int(event.victim_count) <= 4
	var guarded := _setup_target(0, center, true, true)
	guarded.shot_guard_max = 30.0
	guarded.shot_guard = 30.0
	var guard_at := ranged.projectiles.impact_effect_total
	_fire_at(CHAIN, guarded, 8, ranged.projectiles.make_cast(_zone(&"circle", center)), Vector3(0, 0.5, 0))
	var shield := _until_hit([guarded])
	_case("chain_radius_control_and_bound", {"根和第一跳同帧": root_frame, "延迟跳火与深度": none_early and phase and no_reset,
		"半径和四跳": radius and splash_ticks == [16, 20, 24, 28], "无传火资格只掉 8": clean,
		"死亡根": died, "次数上限": bounded, "盾挡不迸溅": not shield.is_empty() and shield.blocked
		and ranged.projectiles.impact_effect_total == guard_at and guarded.health == 1000},
		{"hop_delay_s": delay, "splash_losses": splash_ticks, "dense_sources": cast.sources.size(),
		"dense_recipients": cast.recipients.size(), "queue_overflow": ranged.projectiles.delayed_overflow})


func _area() -> void:
	_reset()
	_set_slots(Formation.Shape.SKIRMISH, Vector3.ZERO)
	var target: Unit = arena.allies[0]
	var start := target.position
	var zone := _zone(&"rect", start)
	_hazard(zone, -1)
	var health := target.health
	_on_zone(1, [target])
	var contact := health - target.health
	_on_zone(60, [target])
	var tick := health - target.health - contact
	_clean(target, 90)
	var other: Unit = arena.allies[1]
	_clean(other, 90)
	other.statuses.apply(BURNING, 10.0)
	other.position = start + Vector3.RIGHT * 2.4
	var cast := ranged.projectiles.make_cast(_zone(&"circle", start))
	_fire_at(CHAIN, other, 8, cast, other.position + Vector3(0, 0.5, 9), -1)
	_until_hit([target, other])
	var splash := 90 - target.health
	var chain_direct := 90 - other.health
	_simulate(60, [target, other])
	var splash_tick := 90 - target.health - splash
	_clean(target, 90)
	_fire_at(NORMAL, target, 9, null, target.position + Vector3(0, 0.5, 9), -1)
	_until_hit([target])
	var normal_direct := 90 - target.health
	_clean(target, 90)
	_clean(other, 90)
	var detonation := ranged.projectiles.make_cast(_zone(&"circle", start))
	_fire_at(PRIMED_BOLT, other, 8, detonation, other.position + Vector3(0, 0.5, 9), -1)
	_until_hit([target, other])
	var locked_direct := 90 - other.health
	var locked_splash := 90 - target.health
	_key(KEY_V)
	_step()
	var free := _near(arena.area_damage_factor(target), 1.0)
	_set_slots(Formation.Shape.SKIRMISH, Vector3.ZERO)
	_key(KEY_C)
	_step()
	var follow := _near(arena.area_damage_factor(target), 1.0)
	_case("skirmish_area_damage", {"只减接触和溅射": contact == 6 and splash == 7 and tick == 5 and splash_tick == 4 and normal_direct == 9 and chain_direct == 8,
		"自由及跟随恢复": free and follow, "引爆溅射 9→5，直击仍为 8": locked_splash == 5 and locked_direct == 8}, {"contact": contact, "splash": splash, "dot": tick, "splash_dot": splash_tick,
		"normal": normal_direct, "chain_direct": chain_direct, "locked_direct": locked_direct, "locked_splash": locked_splash})


func _commands() -> void:
	var commands_ok := true
	var timers_ok := true
	var labels_ok := true
	var natural_ok := true
	var armor_ok := true
	var records := []
	for slot: int in [1, 2]:
		for key: Key in [KEY_X, KEY_V, KEY_C]:
			_reset()
			_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
			var skill := ranged.skills[slot - 1] as ZoneVolley
			_issue_command_test_skill(slot)
			var ready := skill.ready_at
			var stock := ranged.ammo_arrows
			labels_ok = labels_ok and skill.status_text() == ("点火" if slot == 1 else "锁定")
			_key(key)
			if key == KEY_X:
				_key(KEY_X, false)
			_step()
			var right_command := formation.state in [Formation.State.MARCH, Formation.State.HOLD] if key == KEY_X \
				else formation.state == (Formation.State.FREE if key == KEY_V else Formation.State.FOLLOW)
			commands_ok = commands_ok and ranged.active_skill == null and _kind(BAND).is_empty() and _kind(BOLT).is_empty() and right_command
			timers_ok = timers_ok and ranged.ammo_arrows == stock and _near(ready, skill.ready_at)
			records.append({"slot": slot, "key": OS.get_keycode_string(key), "state": formation.state, "active": ranged.active_skill != null})
		for order: Formation.State in [Formation.State.HOLD, Formation.State.MARCH, Formation.State.FOLLOW, Formation.State.FREE]:
			_reset()
			_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
			if order == Formation.State.MARCH:
				formation.translate_slots(Vector3.LEFT * 7.0)
				formation.state = order
			elif order == Formation.State.FOLLOW or order == Formation.State.FREE:
				ranged.set_unformed(order)
			var skill := ranged.skills[slot - 1] as ZoneVolley
			_issue_command_test_skill(slot)
			_step(42 if slot == 1 else 24)
			labels_ok = labels_ok and skill.status_text() == ("齐射" if slot == 1 else "连珠")
			_step(20 if slot == 1 else 35)
			labels_ok = labels_ok and skill.status_text().begins_with("补箭")
			for unit: Unit in arena.allies:
				armor_ok = armor_ok and unit.armor_level == CombatControl.Armor.NONE
			_step(90)
			natural_ok = natural_ok and ranged.active_skill == null and formation.state == order
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var original := wall.params
	wall.params = original.duplicate()
	wall.params.finish_to_free = true
	var shooter: Unit = arena.allies[0]
	shooter._begin_control(CombatControl.State.STAGGER_HEAVY, NORTH, 0.0, 1.5, 0.0)
	ranged.issue(1, _zone(&"rect"))
	_step(42)
	var disabled := _kind(BAND).size() == 23 and shooter.last_shot_at == -INF
	_step(100)
	var force_free := formation.state == Formation.State.FREE and ranged.active_skill == null
	wall.params = original
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	ranged.issue(1, _zone(&"rect"))
	_step(63)
	var in_flight := wall.phase == &"reloading" and _kind(BAND).size() == 48
	_key(KEY_C)
	_step()
	var interrupted := ranged.active_skill == null and ranged.projectiles.has_flying()
	_step(90)
	var persists := not ranged.projectiles.hazards.active_zones.is_empty()
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var center := NORTH * 10.0
	var root := _setup_target(0, center, true)
	root.statuses.apply(FUSE, 4.0)
	_setup_target(1, center + Vector3.RIGHT * 2.4)
	_setup_target(2, center + Vector3.RIGHT * 4.8)
	ranged.issue(2, _lock_zone(root))
	_step(59)
	var chain_reloading := locked.phase == &"reloading" and _kind(PRIMED_BOLT).size() == 8
	_key(KEY_V)
	_step()
	var chain_interrupted := ranged.active_skill == null and ranged.projectiles.has_flying()
	var effects_before := ranged.projectiles.impact_effect_total
	_step(85)
	var completed_hop := ranged.projectiles.impact_effect_events.any(func(event: Dictionary) -> bool:
		return int(event.depth) == 1)
	# 用累计数保留事件过期后的事实。
	var continued := ranged.projectiles.impact_effect_total >= effects_before + 2 and root.health < 1000
	_case("interrupt_and_finish", {"前摇 X/V/C": commands_ok, "费用冷却保留": timers_ok, "自然收尾保持指令": natural_ok,
		"HUD 阶段": labels_ok, "无霸体、受控拒射": armor_ok and disabled, "按数据转 V": force_free,
		"中断时已发弹继续": in_flight and interrupted and persists and chain_reloading and chain_interrupted and continued and completed_hop}, {"commands": records})


func _issue_command_test_skill(slot: int) -> void:
	if slot == 1:
		ranged.issue(1, _zone(&"rect"))
	else:
		var target := _setup_target(0, NORTH * 10.0)
		ranged.issue(2, _lock_zone(target))


func _idle() -> void:
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	_key(KEY_V)
	_step()
	var start := ranged.free_center()
	var positions := PackedVector3Array()
	for ally: Unit in arena.allies:
		positions.append(ally.position)
	_step(120)
	var drift := start.distance_to(ranged.free_center())
	var max_move := 0.0
	var min_gap := INF
	for i in arena.allies.size():
		var ally: Unit = arena.allies[i]
		max_move = maxf(max_move, ally.position.distance_to(positions[i]))
		for j in i:
			min_gap = minf(min_gap, ally.position.distance_to(arena.allies[j].position))
	var soldier: Unit = arena.allies[0]
	var enemy := _setup_target(0, soldier.position + NORTH * 1.1)
	_step()
	_clean(enemy, 0)
	_step(100)
	var after := ranged.free_center()
	_step(60)
	var after_move := after.distance_to(ranged.free_center())
	_case("free_idle_spacing", {"空场自由稳定": drift <= 0.05 and max_move <= 0.05 and min_gap >= 0.59,
		"清敌后无向心移动": after_move <= 0.05}, {"centroid_drift_m": drift, "max_move_m": max_move,
		"nearest_gap_m": min_gap, "after_retreat_m": after_move})


func _poses() -> void:
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var sample := {"frames": 0, "floor": INF, "torso_gap": INF, "case_crossings": 0, "apron_crossings": 0}
	for frame in 192:
		for soldier: Unit in arena.allies:
			var phase := floori(frame / 12.0)
			if frame % 12 == 0:
				soldier.clear_control(false)
				Ranged.clear_pose(soldier)
				soldier.action = Unit.Action.IDLE
				soldier.elapsed = 0.0
			match phase:
				0:
					soldier.pose(0.0, DT)
				1:
					soldier.pose(3.5, DT)
				2:
					soldier.pose_phase = &"aimed_release"
					soldier.aim_pitch = deg_to_rad(18.0 + (frame % 12) * 37.0 / 11.0)
					soldier.pose(0.0, DT)
				3, 4, 5, 6, 7, 8:
					var skill := wall if phase < 6 else locked
					var stage := (phase - 3) % 3
					skill.phase = [&"windup", &"raining", &"reloading"][stage]
					skill.phase_age = (frame % 12) / 12.0 * float(skill.params.reload if stage == 2 else skill.params.windup)
					skill.pose_unit(soldier, DT)
					if stage == 1:
						ranged.aim_arc(soldier, NORTH * 10, Data.PROJECTILES[BAND if skill == wall else BOLT], PI * 0.5 if skill == wall else deg_to_rad(55.0))
					soldier.pose(1.75 if stage == 2 else 0.0, DT)
				9:
					soldier.action = Unit.Action.ATTACK
					soldier.elapsed = (frame % 12) / 24.0
					soldier.pose(0.0, DT)
				10, 11, 12, 13, 14:
					var control: CombatControl.State = [CombatControl.State.STAGGER_WEAK, CombatControl.State.STAGGER, CombatControl.State.STAGGER_HEAVY,
						CombatControl.State.KNOCKDOWN, CombatControl.State.RISE_FROM_KNOCKDOWN][phase - 10]
					if frame % 12 == 0:
						soldier._begin_control(control, Vector3.RIGHT, 0.0, 1.5, 0.0)
					soldier.control_elapsed = (frame % 12) * soldier.control_duration / 12.0
					soldier.pose(0.0, DT)
				15:
					soldier.health = 0
					soldier.action = Unit.Action.DEATH
					soldier.elapsed = (frame % 12) / 12.0
					soldier.pose(0.0, DT)
			_pose_clearance(soldier, sample, phase)
	wall.phase = &""
	locked.phase = &""
	_case("poses_and_attachment_clearance", {"样本量": int(sample.frames) >= 2000, "离地": float(sample.floor) >= 0.017,
		"前方空间": float(sample.torso_gap) >= -EPS, "背箱零穿插": int(sample.case_crossings) == 0,
		"围裙零穿插": int(sample.apron_crossings) == 0}, sample)


func _pose_clearance(soldier: Unit, sample: Dictionary, phase: int) -> void:
	var weapon: MeshInstance3D = soldier.parts.weapon
	var magazine: MeshInstance3D = soldier.parts.magazine
	var body: MeshInstance3D = soldier.parts.body
	var case_node: MeshInstance3D = soldier.parts.rocket_case
	var head: MeshInstance3D = soldier.parts.head
	var body_inverse := body.global_transform.affine_inverse()
	for item: MeshInstance3D in [weapon, magazine]:
		sample.floor = minf(sample.floor, (item.global_transform * item.get_aabb()).position.y)
		sample.torso_gap = minf(sample.torso_gap, ((body_inverse * item.global_transform) * item.get_aabb()).position.z - body.get_aabb().end.z)
	sample.frames += 1
	# 按可见部件分段。背箱上段后倾，单个 AABB 会把缺口误计为实物。
	var case_boxes := [
		AABB(Vector3(-1.8, -2.7, -0.9) * 0.07, Vector3(3.6, 3.7, 1.8) * 0.07),
		AABB(Vector3(-1.8, 1.0, -1.4) * 0.07, Vector3(3.6, 2.6, 1.72) * 0.07),
		AABB(Vector3(-1.45, 3.6, -0.86) * 0.07, Vector3(2.9, 1.0, 0.72) * 0.07),
	]
	var head_boxes := [
		AABB(Vector3(-4, 0, -0.5) * 0.07, Vector3(8, 4.6, 4) * 0.07),
		AABB(Vector3(-5, 4.6, -3.5) * 0.07, Vector3(10, 0.55, 8.1) * 0.07),
		AABB(Vector3(-4, 5.15, -3.5) * 0.07, Vector3(8, 3.15, 7) * 0.07),
	]
	var case_crossing := false
	for box: AABB in case_boxes:
		for limb: MeshInstance3D in [soldier.parts.armA, soldier.parts.armB]:
			case_crossing = case_crossing or _overlap(case_node.global_transform, box, limb.global_transform, limb.get_aabb())
		for head_box: AABB in head_boxes:
			case_crossing = case_crossing or _overlap(case_node.global_transform, box, head.global_transform, head_box)
	if case_crossing:
		sample.case_crossings += 1
		var phases: Dictionary = sample.get("case_collision_phases", {})
		phases[phase] = int(phases.get(phase, 0)) + 1
		sample.case_collision_phases = phases
	var apron := AABB(Vector3(-2.2, 2.0, 1.9) * 0.07, Vector3(4.4, 1.85, 0.30) * 0.07)
	for foot: MeshInstance3D in [soldier.parts.footA, soldier.parts.footB]:
		var ankle := AABB(Vector3(-0.5, -2.0, -0.5) * 0.07, Vector3(1, 2, 1) * 0.07)
		var toe := AABB(Vector3(-0.5, -2.0, 0.5) * 0.07, Vector3(1, 1, 1) * 0.07)
		if _overlap(body.global_transform, apron, foot.global_transform, ankle) \
				or _overlap(body.global_transform, apron, foot.global_transform, toe):
			sample.apron_crossings += 1
			var phases: Dictionary = sample.get("apron_collision_phases", {})
			phases[phase] = int(phases.get(phase, 0)) + 1
			sample.apron_collision_phases = phases
			break


static func _overlap(a: Transform3D, box_a: AABB, b: Transform3D, box_b: AABB) -> bool:
	if not (a * box_a).intersects(b * box_b):
		return false
	var difference := b * box_b.get_center() - a * box_a.get_center()
	var a_edges := [a.basis.x * box_a.size.x * 0.5, a.basis.y * box_a.size.y * 0.5, a.basis.z * box_a.size.z * 0.5]
	var b_edges := [b.basis.x * box_b.size.x * 0.5, b.basis.y * box_b.size.y * 0.5, b.basis.z * box_b.size.z * 0.5]
	var axes := a_edges + b_edges
	for s: Vector3 in a_edges:
		for t: Vector3 in b_edges:
			axes.append(s.cross(t))
	for normal: Vector3 in axes:
		if normal.length_squared() < 0.000000000001:
			continue
		var axis := normal.normalized()
		var radius := 0.0
		for edge: Vector3 in a_edges:
			radius += absf(edge.dot(axis))
		for edge: Vector3 in b_edges:
			radius += absf(edge.dot(axis))
		if absf(difference.dot(axis)) >= radius - EPS:
			return false
	return true


var bench_stats: Dictionary
var bench_system: Projectiles


func _performance() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var records := {}
	var threshold := true
	var coverage := true
	var pools := true
	for scenario: String in ["normal", "two_skills", "live_shield"]:
		var dual := scenario == "two_skills"
		var live_shields := scenario == "live_shield"
		var fire_runs: Array[Dictionary] = []
		var spear_runs: Array[Dictionary] = []
		for use_fire: bool in [true, false, false, true]:
			var result := await _benchmark_run(use_fire, dual, live_shields)
			print("MEASURED fire_archer_sample: ", JSON.stringify(result))
			coverage = coverage and int(result.frames) > 60
			if use_fire:
				var counts: Dictionary = result.by_kind
				var normal := int(counts.get(String(NORMAL), 0))
				if dual:
					coverage = coverage and normal >= 24 and int(counts.get(String(BAND), 0)) == 48 and int(counts.get(String(PRIMED_BOLT), 0)) == 8 \
						and result.wall_hits >= 1 and result.bursts >= 1 and result.wall_frames >= 240
				else:
					coverage = coverage and normal >= 48
				if live_shields:
					coverage = coverage and int(result.blocked) > 0 and int(result.shot_breaks) > 0
				pools = pools and result.max_arrows <= 96 and result.max_zones <= 1 and result.overflow == 0 and result.clear and float(result.target_ms) <= 0.05
				fire_runs.append(result)
			else:
				spear_runs.append(result)
		var fire_ms := _average_ms(fire_runs)
		var spear_ms := _average_ms(spear_runs)
		var limit := spear_ms * 1.15 + 0.20
		threshold = threshold and fire_ms <= limit
		records[scenario] = {"fire_archer_ms": fire_ms, "spear_ms": spear_ms,
			"limit_ms": limit, "fire_archer_runs": fire_runs, "spear_runs": spear_runs}
	records.gpu = RenderingServer.get_video_adapter_name()
	records.viewport = [arena.get_window().size.x, arena.get_window().size.y]
	records.allies = 24
	records.enemies = 26
	_case("performance_and_pool", {"四次交错与有效负载": coverage, "三种负载均在阈值内": threshold, "池上限和清理": pools}, records)


func _benchmark_run(use_fire: bool, dual: bool, live_shields: bool) -> Dictionary:
	arena.set_physics_process(false)
	if arena.regiment is Ranged:
		arena.regiment.projectiles.queue_free()
	arena.regiment_fx.queue_free()
	arena.combat_fx.queue_free()
	formation.set_unformed(Formation.State.FOLLOW)
	for unit: Unit in arena.allies:
		arena.units.erase(unit)
		unit.queue_free()
	arena.allies.clear()
	await arena.get_tree().process_frame
	var key := "fire_archer" if use_fire else Data.DEFAULT_REGIMENT
	arena.regiment_definition = Data.REGIMENTS[key]
	formation.configure(arena.regiment_definition.get("formation_params", {}))
	var random := RandomNumberGenerator.new()
	random.seed = 104
	arena._spawn_allies(random)
	arena._setup_regiment()
	formation.set_playable_shapes(Formation.resolve_shapes(arena.regiment_definition.shapes))
	arena.hero.position = Vector3(0, 0, 7)
	arena.hero.rotation.y = PI
	arena.prior_position = arena.hero.position
	arena.camera_target = arena.hero.position
	arena.zoom_offset = 8.0
	arena.pitch_offset = 13.0
	arena.yaw = 0.0
	arena.hitstop = 0.0
	for i in arena.enemies.size():
		var unit: Unit = arena.enemies[i]
		_clean(unit, 4000)
		unit.team = -1
		unit.mounted_pose = false
		unit.player_actions = false
		unit.shot_guard_max = float(unit.profile.shot_guard) if live_shields else 0.0
		unit.shot_guard = unit.shot_guard_max
		unit.shot_block_reaction_total = 0
		unit.shot_break_reaction_total = 0
		unit.ai_ready_at = INF
		unit.position = Vector3((i % 7 - 3.0) * 1.32, 0, -8.2 - floori(i / 7.0) * 1.25)
		unit.rotation.y = 0.0
	for unit: Unit in arena.allies:
		_clean(unit, 4000)
	formation.update_roster()
	_set_slots(Formation.Shape.ECHELON if use_fire else Formation.Shape.LINE, Vector3.ZERO)
	arena._set_capture(false)
	shots.clear()
	bench_stats = {"by_kind": {}, "max_arrows": 0, "max_zones": 0, "wall_frames": 0, "active": false}
	bench_system = arena.regiment.projectiles if use_fire else null
	if use_fire:
		var behavior: Ranged = arena.regiment
		behavior.measure_projectiles = true
		bench_system.launched.connect(_record)
		arena.get_tree().physics_frame.connect(_bench_tick)
	arena.set_physics_process(true)
	var sample := await _measure(func() -> int: return shots.size(), func() -> void:
		bench_stats.active = true
		if use_fire and dual:
			var center := Vector3(0, 0, -9.35)
			var wall_timer: SceneTreeTimer = arena.get_tree().create_timer(0.20, true, true)
			var chain_timer: SceneTreeTimer = arena.get_tree().create_timer(2.70, true, true)
			wall_timer.timeout.connect(func() -> void: arena.regiment.issue(1, _zone(&"rect", center)))
			chain_timer.timeout.connect(func() -> void:
				var victim: Unit = arena.enemies[10]
				for enemy: Unit in arena.enemies:
					if enemy.health > 0 and enemy.statuses.has(FUSE):
						victim = enemy
						break
				arena.regiment.issue(2, _lock_zone(victim))))
	arena.set_physics_process(false)
	if use_fire:
		arena.get_tree().physics_frame.disconnect(_bench_tick)
	var start := shots.size() - int(sample.arrows)
	for i in range(start, shots.size()):
		var name := String(shots[i].kind)
		bench_stats.by_kind[name] = int(bench_stats.by_kind.get(name, 0)) + 1
	sample.merge(bench_stats, true)
	sample.erase("active")
	sample.dual = dual
	sample.live_shields = live_shields
	sample.fire_archer = use_fire
	if use_fire:
		var behavior: Ranged = arena.regiment
		sample.target_ms = float(behavior.target_usecs) / maxi(behavior.target_steps, 1) / 1000.0
		sample.blocked = 0
		sample.shot_breaks = 0
		if live_shields:
			for unit: Unit in arena.enemies:
				sample.blocked += unit.shot_block_reaction_total
				sample.shot_breaks += unit.shot_break_reaction_total
		sample.wall_hits = bench_system.hazards.hit_total
		sample.bursts = bench_system.impact_effect_total
		sample.overflow = bench_system.overflow + bench_system.delayed_overflow + bench_system.hazards.overflow
		if arena.regiment.active_skill:
			arena.regiment.active_skill.finish()
		bench_system.clear()
		sample.clear = not bench_system.has_flying() and bench_system.hazards.active_zones.is_empty() \
			and bench_system.delayed_count == 0 and bench_system.arrows.all(func(arrow: Projectiles.Arrow) -> bool: return arrow.cast == null)
	return sample


func _bench_tick() -> void:
	if not bool(bench_stats.active):
		return
	var arrows := 0
	for arrow in bench_system.arrows:
		arrows += int(arrow.alive)
	var zones := bench_system.hazards.active_zones.size()
	bench_stats.max_arrows = maxi(bench_stats.max_arrows, arrows)
	bench_stats.max_zones = maxi(bench_stats.max_zones, zones)
	bench_stats.wall_frames += int(zones > 0)


static func _average_ms(samples: Array[Dictionary]) -> float:
	var time_ms := 0.0
	var total_frames := 0
	for sample in samples:
		time_ms += float(sample.frame_ms) * int(sample.frames)
		total_frames += int(sample.frames)
	return time_ms / maxi(total_frames, 1)


func _aim_hold() -> void:
	_reset()
	var target: GroundTarget = arena.ground_target
	var values: Array[float] = []
	var continuous := true
	for frequency: int in [30, 60, 120]:
		target.begin(1, wall.target_params())
		var frames := floori(0.75 * frequency)
		var trace: Array[float] = []
		_hold_aim_key(KEY_D, frames, 1.0 / frequency, func() -> void: trace.append(target._rotation))
		if float(frames) / frequency < 0.75:
			_hold_aim_key(KEY_D, 1, 0.75 - float(frames) / frequency)
		var angle := rad_to_deg(target._rotation)
		values.append(angle)
		continuous = continuous and _near(angle, 90.0, 0.01)
		for i in range(1, trace.size()):
			continuous = continuous and _near(trace[i] - trace[i - 1], deg_to_rad(120.0) / frequency)
		for i in 12:
			arena._process(1.0 / frequency)
		continuous = continuous and _near(rad_to_deg(target._rotation), angle, 0.001)
	target.begin(1, wall.target_params())
	_aim_key_event(KEY_D, true)
	_aim_key_event(KEY_D, false)
	arena._process(DT)
	var tap := rad_to_deg(target._rotation)
	arena._process(DT)
	var stationary := _near(rad_to_deg(target._rotation), tap, 0.001)
	_aim_key_event(KEY_A, true)
	_aim_key_event(KEY_D, true)
	arena._process(DT)
	stationary = stationary and _near(rad_to_deg(target._rotation), tap, 0.001)
	_release_aim_keys()
	_hold_aim_key(KEY_D, 110, DT)
	var wrapped := target._rotation >= -PI and target._rotation <= PI
	_aim_key_event(KEY_D, true)
	_aim_key_event(KEY_D, false)
	target.cancel()
	target.begin(1, wall.target_params())
	arena._process(DT)
	var cleared := _near(target._rotation, 0.0)
	arena._regiment_status()
	var text_ok: bool = "按住 A / D 旋转" in arena.hud.regiment_label.text
	var original_mouse := Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	target.begin(2, locked.target_params())
	var before: Vector3 = arena.hero.position
	_aim_key_event(KEY_D, true)
	_step(12)
	_aim_key_event(KEY_D, false)
	var drift: float = absf(arena.hero.position.x - before.x)
	var fallback := aim_input_fallback
	_release_aim_keys()
	Input.mouse_mode = original_mouse
	target.cancel()
	_case("aim_hold_rotation_continuity", {"积分与松开": continuous, "轻点和对按": _near(tap, 2.0, 0.01) and stationary,
		"边界与重开": wrapped and cleared, "提示及锁定移动": text_ok and drift > 0.05},
		{"angles_deg": values, "tap_deg": tap, "lock_movement_m": drift, "physical_key_fallback": fallback})


func _near_pitch() -> void:
	var rows_by_distance: Array[Dictionary] = []
	var correct := true
	for i in 2:
		_reset(1)
		var distance := 4.0 + i * 4.0
		var flight := 0.78 + i * 0.08
		var expect_gravity: float = [21.4089153, 33.0589077][i]
		var expect_apex: float = [1.2527158, 2.6693838][i]
		var apex_at: float = [0.3420928, 0.4018614][i]
		var target := _setup_target(0, NORTH * distance)
		var interception := _setup_target(1, NORTH * 0.10)
		var origin := Vector3.UP * 0.80
		var start: float = arena.clock
		ranged.projectiles.fire(origin, NORTH, NORMAL, 1, 9, distance, null, target.position, null, deg_to_rad(55.0))
		var arrow: Projectiles.Arrow
		for projectile: Projectiles.Arrow in ranged.projectiles.arrows:
			if projectile.alive:
				arrow = projectile
				break
		var velocity := arrow.velocity
		var measured_flight := arrow.flight_left
		var gravity := arrow.gravity
		var degrees := rad_to_deg(atan2(velocity.y, velocity.slide(Vector3.UP).length()))
		var apex := velocity.y ** 2 / (2.0 * gravity)
		var end := origin + velocity * arrow.flight_left - Vector3.UP * (0.5 * gravity * arrow.flight_left ** 2)
		correct = correct and _near(arrow.flight_left, flight) and _near(degrees, 55.0, 0.01) 			and _near(gravity, expect_gravity, 0.01) and _near(apex, expect_apex, 0.003) and end.distance_to(target.position) <= 0.01
		_simulate(60, [target, interception])
		var intercept_hp := interception.health
		var hits := ranged.projectiles.hit_events
		var contact: Dictionary = hits[0] if hits.size() == 1 else {}
		correct = correct and not contact.is_empty() and contact.target == target and Vector3(contact.velocity).y < 0 			and float(contact.time) - start >= apex_at - DT and interception.health == 1000
		_reset(1)
		_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
		var shooter: Unit = arena.allies[0]
		shooter.position = Vector3.ZERO
		shooter.pose(0.0, 0.0)
		target = _setup_target(0, NORTH * distance)
		arena.ready_enemy_list.assign([target])
		var gunner: Ranged.Gunner = ranged.gunners[shooter]
		ranged._try_basic(shooter, gunner, NORTH, 0.0, DT)
		arena.clock = gunner.phase_ready_at
		ranged._try_basic(shooter, gunner, NORTH, 0.0, DT)
		var launched := _kind(NORMAL)
		var real_angle := INF
		var weapon_error := INF
		if launched.size() == 1:
			var actual: Vector3 = launched[0].velocity
			real_angle = rad_to_deg(atan2(actual.y, actual.slide(Vector3.UP).length()))
			weapon_error = rad_to_deg(actual.normalized().angle_to(shooter.pose_weapon.global_basis.z.normalized()))
		_simulate(60, [target])
		correct = correct and real_angle <= 55.01 and weapon_error <= 1.0 and target.health < 1000
		rows_by_distance.append({"distance": distance, "gravity": gravity, "apex_m": apex, "pitch_deg": degrees,
			"normal_pitch_deg": real_angle, "muzzle_error_deg": weapon_error, "normal_hp": target.health,
			"flight": measured_flight, "landing_error": end.distance_to(target.position), "interceptor_hp": intercept_hp,
			"intercepted": contact.get("target") == interception, "contact_age": float(contact.get("time", start)) - start,
			"contact_y": Vector3(contact.get("velocity", Vector3.ZERO)).y})
	_reset(1)
	var origin := Vector3.UP * 0.20
	var end := NORTH * 1.25
	var gravity := Projectiles.arc_gravity(origin, end, Data.PROJECTILES[NORMAL], deg_to_rad(55.0))
	var launch := Projectiles.launch_velocity(origin, end, Data.PROJECTILES[NORMAL], deg_to_rad(55.0))
	var apex_at := launch.y / gravity
	var root := _setup_target(0, launch.slide(Vector3.UP) * apex_at)
	var start: float = arena.clock
	ranged.projectiles.fire(origin, NORTH, NORMAL, 1, 9, 1.25, null, end, null, deg_to_rad(55.0))
	var crossing := _until_hit([root])
	var exact := not crossing.is_empty() and Vector3(crossing.velocity).y < 0.0 \
		and absf(float(crossing.time) - start - apex_at) <= DT + EPS
	_case("near_arc_pitch_priority", {"真实弹道、下降命中与姿势": correct, "跨顶帧事件速度为负": exact},
		{"distances": rows_by_distance, "cross_apex_contact_y": Vector3(crossing.get("velocity", Vector3.ZERO)).y})


func _drive_locked(targets: Array[Unit], focus: Unit, speed: float = 0.0, ticks: int = 285) -> Dictionary:
	var contacts: Array[Dictionary] = []
	var effects: Array[Dictionary] = []
	var previous_hits := ranged.projectiles.hit_total
	var previous_effects := ranged.projectiles.impact_effect_total
	var direct_damage := 0
	var before_health := focus.health
	var previous_health := focus.health
	var primed_at_first_hit := false
	for tick in ticks:
		arena.clock += DT
		ranged.advance(DT)
		focus.position.x += speed * DT
		for unit in targets:
			unit.advance_control(DT)
		ranged.complete_step()
		previous_health = focus.health
		ranged.projectiles.step(DT, arena.clock, targets)
		var hits := ranged.projectiles.hit_events
		var fresh := mini(ranged.projectiles.hit_total - previous_hits, hits.size())
		for i in range(hits.size() - fresh, hits.size()):
			contacts.append(hits[i])
		previous_hits = ranged.projectiles.hit_total
		if fresh > 0:
			direct_damage += previous_health - focus.health
			primed_at_first_hit = primed_at_first_hit or focus.statuses.has(BURNING)
		var bursts := ranged.projectiles.impact_effect_events
		fresh = mini(ranged.projectiles.impact_effect_total - previous_effects, bursts.size())
		for i in range(bursts.size() - fresh, bursts.size()):
			effects.append(bursts[i])
		previous_effects = ranged.projectiles.impact_effect_total
	return {"contacts": contacts, "effects": effects, "direct": direct_damage, "total": before_health - focus.health,
		"burned": primed_at_first_hit}


func _locked_rate() -> void:
	var good := true
	var trials: Array[Dictionary] = []
	for speed: float in [0.0, 1.2]:
		for seed_value: int in [104, 502, 1204]:
			var casts_hit := 0
			var arrows_hit := 0
			var min_hits := 8
			for focus_index in 12:
				_reset(24, seed_value)
				_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
				var targets: Array[Unit] = []
				for i in 12:
					targets.append(_setup_target(i, Vector3((i % 4 - 1.5) * 2.5, 0, -10 - floori(i / 4.0) * 5)))
				var focus := targets[focus_index]
				ranged.issue(2, _lock_zone(focus))
				var trial := _drive_locked(targets, focus, speed, 150)
				var launches := _kind(BOLT)
				var shooters := {}
				good = good and launches.size() == 8
				for i in launches.size():
					shooters[launches[i].shooter] = true
					if i > 0:
						good = good and _near(float(launches[i].time) - float(launches[i - 1].time), 0.06, DT + EPS)
				good = good and shooters.size() == 8 and not shooters.has(-1)
				var contacted: Array = trial.contacts
				var hits := contacted.filter(func(event: Dictionary) -> bool: return event.target == focus and not event.blocked).size()
				casts_hit += int(hits > 0)
				arrows_hit += hits
				min_hits = mini(min_hits, hits)
			trials.append({"seed": seed_value, "speed": speed, "casts_hit": casts_hit, "arrows_hit": arrows_hit, "min_hits": min_hits})
			good = good and (casts_hit == 12 and min_hits >= 7 if speed == 0.0 else casts_hit >= 10 and arrows_hit >= 58)
	_reset(1)
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var focus := _setup_target(0, NORTH * 10.0)
	var blocker := _setup_target(1, focus.position + Vector3.BACK * 0.55)
	ranged.issue(2, _lock_zone(focus))
	var clip := _drive_locked([focus, blocker], focus, 0.0, 150)
	var contacts: Array = clip.contacts
	var intercepted := contacts.any(func(event: Dictionary) -> bool: return event.target == blocker)
	_case("locked_shot_hit_rate", {"独立射手、节拍和目标命中": good, "下降段截箭归于截线者": intercepted},
		{"trials": trials, "intercepted": intercepted})


func _locked_effects() -> void:
	var matrix := []
	var basic := true
	var shields := true
	for scenario: int in [0, 1, 2, 3, 4, 5]:
		_reset()
		_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
		var root := _setup_target(0, NORTH * 10.0, scenario == 1, scenario in [2, 3, 4])
		if scenario in [2, 3, 4]:
			root.shot_guard = 30.0 if scenario <= 3 else 60.0
			root.shot_guard_max = root.shot_guard
			root.spear_braced = scenario == 3
			root.passive_guard = scenario == 3
			root.statuses.apply(FUSE, 4.0)
		if scenario == 5:
			ranged.auto_fire_not_before = INF
			_fire_at(NORMAL, root, 9)
			_until_hit([root])
			basic = basic and root.statuses.has(BURNING) and not root.statuses.has(FUSE)
			root.health = 1000
			root.statuses.clear()
			root.statuses.apply(BURNING, 3.0)
		ranged.auto_fire_not_before = INF
		var preview := _aim_lock_at(root)
		if scenario in [0, 1, 5]:
			basic = basic and arena.ground_target.highlighted.is_empty() and preview == 0
		_mouse(MOUSE_BUTTON_LEFT)
		var result := _drive_locked([root], root)
		var hits: Array = result.contacts
		var blocks := hits.filter(func(hit: Dictionary) -> bool: return bool(hit.blocked)).size()
		var effects: Array = result.effects
		if scenario == 0 or scenario == 5:
			basic = basic and result.direct == 64 and result.total == 73 and effects.is_empty() and result.burned
		elif scenario == 1:
			basic = basic and result.direct == 104 and result.total == 119 and effects.is_empty()
		elif scenario == 2:
			shields = shields and blocks == 6 and hits.size() == 8 and not hits[6].blocked and not hits[7].blocked 				and result.direct == 16 and effects.size() == 1 and _near(hits[6].time, effects[0].time)
		else:
			shields = shields and blocks == 8 and effects.is_empty() and result.total == 0
		if scenario in [0, 1, 5]:
			basic = basic and _kind(BOLT).size() == 8 and _kind(PRIMED_BOLT).is_empty() and effects.is_empty()
		matrix.append({"case": scenario, "blocked": blocks, "direct": result.direct, "total": result.total, "effects": effects.size()})
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var center := NORTH * 10.0
	var root := _setup_target(0, center)
	var first := _setup_target(1, center + Vector3.RIGHT * 1.6, false, true)
	var second := _setup_target(2, center + Vector3.LEFT * 1.6)
	var third := _setup_target(3, first.position + Vector3.RIGHT * 2.50)
	var fourth := _setup_target(4, second.position + Vector3.LEFT * 2.50)
	var outside := _setup_target(5, first.position + Vector3.BACK * 2.51)
	var friend := _setup_target(6, center + Vector3.BACK * 0.8)
	friend.team = 1
	var neutral := _setup_target(7, center + Vector3.FORWARD * 0.8)
	neutral.team = 0
	var targets: Array[Unit] = [root, first, second, third, fourth, outside, friend, neutral]
	var zone := _zone(&"rect", center)
	_hazard(zone)
	ranged.projectiles.hazards.step(arena.clock, targets, PackedVector3Array(), arena.area_damage_factor)
	var was_burning := root.statuses.has(BURNING) and root.statuses.has(FUSE)
	var target: GroundTarget = arena.ground_target
	target.begin(2, locked.target_params())
	target.aim_at(center, Vector3.ZERO)
	target.refresh_candidates(targets, 1)
	var planned: Array[Unit] = target.chain_preview.duplicate()
	var distance_before := first.position
	ranged.issue(2, target.selection())
	target.cancel()
	var combo := _drive_locked(targets, root, 0.0, 94)
	var effects: Array = combo.effects
	var receivers: Array[Unit] = []
	var unique := true
	for event: Dictionary in effects:
		for receiver: Unit in event.victims:
			unique = unique and not receivers.has(receiver)
			receivers.append(receiver)
	var chain_ok := was_burning and effects.size() == 3 and unique and receivers.size() <= 6 		and receivers.size() == planned.size() and planned.all(func(unit: Unit) -> bool: return receivers.has(unit)) 		and receivers.has(third) and receivers.has(fourth) and not receivers.has(outside) 		and not receivers.has(friend) and not receivers.has(neutral) and _near(first.control_duration, 1.0, DT + EPS) 		and distance_before.distance_to(first.position) <= 0.01
	if effects.size() >= 2:
		chain_ok = chain_ok and int(effects[0].depth) == 0 and _near(float(effects[1].time) - float(effects[0].time), 0.22, DT + EPS)
	var opened := first.control_state == CombatControl.State.STAGGER and not first.block_projectile(NORTH, &"shield", 3.0)
	var origin := first.position + Vector3.BACK * 1.25 + Vector3.UP * 0.8
	var shooter: Unit = arena.allies[0]
	ranged.fire(shooter, origin, NORTH, NORMAL, 9, 1.25, null, first.position, null, deg_to_rad(55.0))
	_simulate(48, targets)
	var impact := ranged.projectiles.hit_events.filter(func(event: Dictionary) -> bool: return event.kind == NORMAL)
	opened = opened and impact.size() == 1 and impact[0].target == first and not impact[0].blocked
	_case("locked_shot_effect_and_combo", {"确认引信快照、直伤与附着": basic and _fuse_snapshot(), "正面格挡、拒马与破盾": shields,
		"两拍、半径、硬直和预演": chain_ok, "火墙引爆后普射穿盾": opened},
		{"damage_cases": matrix, "sources": effects.size(), "receivers": receivers.size(), "preview": planned.size(), "opened": opened})


func _point_reticle(at: Vector3) -> void:
	var camera: Camera3D = arena.stage.camera
	var pixel := camera.get_viewport().get_visible_rect().size * Stage.RETICLE_SCREEN
	arena._update_camera(0.0)
	var ray := camera.project_ray_normal(pixel)
	var ground: Variant = Plane(Vector3.UP, 0.0).intersects_ray(camera.project_ray_origin(pixel), ray)
	if ground is Vector3:
		arena.camera_target += at.slide(Vector3.UP) - Vector3(ground)
		arena._update_camera(0.0)
	arena._update_ground_target()


func _aim_lock_at(unit: Unit) -> int:
	var target: GroundTarget = arena.ground_target
	_key(KEY_2)
	_step()
	_point_reticle(unit.position)
	return target.chain_preview.size() if target.locked_unit == unit else -1


func _fuse_snapshot() -> bool:
	var valid := true
	for primed: bool in [true, false]:
		_reset()
		ranged.auto_fire_not_before = INF
		_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
		var root := _setup_target(0, NORTH * 8.0)
		_setup_target(1, root.position + Vector3.RIGHT * 1.5)
		if primed:
			root.statuses.apply(FUSE, 2.0 * DT)
		var preview := _aim_lock_at(root)
		valid = valid and (preview == 1 if primed else preview == 0)
		_mouse(MOUSE_BUTTON_LEFT)
		if primed:
			root.advance(2.0 * DT, 0.0)
			valid = valid and not root.statuses.has(FUSE)
		else:
			root.statuses.apply(FUSE, 4.0)
		var outcome := _drive_locked([root, arena.enemies[1]], root, 0.0, 140)
		var effects: Array = outcome.effects
		valid = valid and _kind(PRIMED_BOLT if primed else BOLT).size() == 8 and effects.is_empty() != primed
		if primed:
			var target: GroundTarget = arena.ground_target
			target.begin(2, locked.target_params())
			_point_reticle(root.position)
			valid = valid and target.locked_unit == root and target.chain_preview.is_empty() and target.highlighted.is_empty()
			target.cancel()
	return valid


func _ordinary_shots_do_not_prime() -> void:
	var original: Dictionary = ranged.attack
	ranged.attack = original.duplicate()
	var filter: Dictionary = locked.params.prime_filter
	var results: Array[Dictionary] = []
	var valid := true
	for seed_value: int in [104, 502, 2204]:
		_reset()
		_stagger_scene(ranged, 5, Formation.Shape.SKIRMISH, true, seed_value)
		var vulnerable: Unit = arena.enemies[0]
		vulnerable.profile = vulnerable.profile.duplicate()
		vulnerable.profile.damage_taken_by_tag = {FIRE: 1.60}
		for enemy: Unit in arena.enemies.slice(0, 5):
			enemy.shot_guard = 0.0
			enemy.shot_guard_max = 0.0
			enemy.max_health = 100000
		var eligible := 0
		var struck: Dictionary = {}
		var burned: Dictionary = {}
		var zones := 0
		var effects_before := ranged.projectiles.impact_effect_total
		var old_total := ranged.projectiles.hit_total
		for tick in 1800:
			_step()
			var count := 0
			for enemy: Unit in arena.enemies.slice(0, 5):
				var limits: Dictionary = locked.params.target
				var distance := enemy.position.slide(Vector3.UP).distance_to(ranged.free_center().slide(Vector3.UP))
				count += int(enemy.health > 0 and distance >= float(limits.min_range) and distance <= float(limits.max_range)
					and enemy.matches_effect_filter(filter))
				if enemy.statuses.has(BURNING):
					burned[enemy] = true
			eligible = maxi(eligible, count)
			zones = maxi(zones, ranged.projectiles.hazards.active_zones.size())
			var events := ranged.projectiles.hit_events
			var fresh := mini(events.size(), ranged.projectiles.hit_total - old_total)
			for i in range(events.size() - fresh, events.size()):
				var event: Dictionary = events[i]
				if event.kind == NORMAL and not event.blocked:
					struck[event.target] = true
			old_total = ranged.projectiles.hit_total
		var verified := struck.keys().filter(func(unit: Unit) -> bool: return burned.has(unit)).size()
		var focus: Unit
		for enemy: Unit in struck:
			if enemy.statuses.has(BURNING):
				focus = enemy
				break
		var preview := -1
		var cancel_ok := false
		if focus:
			preview = _aim_lock_at(focus)
			var arrows_before := ranged.ammo_arrows
			var ready_before := locked.ready_at
			_key(KEY_ESCAPE)
			cancel_ok = not arena.ground_target.active and ranged.ammo_arrows == arrows_before and locked.ready_at == ready_before
			_aim_lock_at(focus)
			_mouse(MOUSE_BUTTON_LEFT)
			_step(160)
		var white := _kind(BOLT).size()
		var primed := _kind(PRIMED_BOLT).size()
		var bursts := ranged.projectiles.impact_effect_total - effects_before
		valid = valid and eligible == 0 and zones == 0 and verified >= 3 and preview == 0 and cancel_ok \
			and white == 8 and primed == 0 and bursts == 0
		results.append({"seed": seed_value, "max_eligible": eligible, "struck_and_burning": verified,
			"zones": zones, "preview": preview, "white": white, "primed": primed, "bursts": bursts, "free_cancel": cancel_ok})
	ranged.attack = original
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var contact := _setup_target(0, NORTH * 9.0)
	ranged.issue(1, _zone(&"rect", contact.position))
	_step(140)
	var control := contact.matches_effect_filter(filter)
	_case("ordinary_shots_do_not_prime", {"三个种子普射与白板弹": valid, "真实火墙正对照": control},
		{"seeds": results, "positive_control": int(control)})


func _fuse_wall_lock_free_combo() -> void:
	_reset()
	_set_slots(Formation.Shape.ECHELON, Vector3.ZERO)
	var root := _setup_target(0, Vector3(-1.55, 0, -8.0))
	var first := _setup_target(1, Vector3(-0.8, 0, -7.06), false, true)
	var second := _setup_target(2, Vector3(0.90, 0, -8.4), false, true)
	var horse := _setup_target(3, Vector3(3.9, 0, -9.55))
	horse.mounted_pose = true
	horse.armor_level = CombatControl.Armor.NONE
	var center := Vector3(0, 0, -8.0)
	first.rotation.y = 0.0
	first.passive_guard = true
	second.passive_guard = true
	ranged.auto_fire_not_before = INF
	_key(KEY_1)
	_step()
	_point_reticle(center)
	_mouse(MOUSE_BUTTON_LEFT)
	var ticks := 1
	while not root.statuses.has(FUSE) and ticks < 180:
		_step()
		ticks += 1
	var simultaneous := root.statuses.has(FUSE) and root.statuses.has(BURNING)
	var excluded := horse.statuses.has(&"frightened") and not horse.statuses.has(FUSE)
	var contact_at := float(arena.clock)
	var contact_clock := root.statuses.clock
	var duration := root.statuses.until(FUSE) - contact_clock
	# 移到墙边以外，保持锁定和连锁仍落在本场交战距离。
	root.position.z -= 1.30
	horse.position = Vector3(-13.0, 0, -10.0)
	while ranged.active_skill != null and ticks < 200:
		_step()
		ticks += 1
	var guard_at_start := first.presents_shot_shield(NORTH) and first.shot_guard > 0.0
	var preview := _aim_lock_at(root)
	ticks += 1
	_mouse(MOUSE_BUTTON_LEFT)
	var confirmed := ranged.active_skill == locked
	while _kind(PRIMED_BOLT).size() < 8 and ticks < 270:
		_step()
		ticks += 1
	var v_tick := ticks + 1
	var volley_size := _kind(PRIMED_BOLT).size()
	var resumes: Dictionary = {}
	var last_deadline: Dictionary = {}
	for gunner: Ranged.Gunner in ranged.gunners.values():
		last_deadline[gunner.index] = gunner.next_shot_at
	var first_shot_at := func(index: int, at: float, due: float, _nominal: float,
			_scheduled: float, _skipped: int, _burst_end: bool) -> void:
		if not resumes.has(index):
			resumes[index] = [at, due]
	ranged.normal_schedule_sampled.connect(first_shot_at)
	ranged.auto_fire_not_before = -INF
	_key(KEY_V)
	_step()
	ticks += 1
	var free := formation.state == Formation.State.FREE
	var window: Dictionary = {}
	var normal_hits: Array[Dictionary] = []
	var recipient_contacts: Array[Dictionary] = []
	var old_hits := ranged.projectiles.hit_total
	var old_effects := ranged.projectiles.impact_effect_total
	var effect_starts: Array[float] = []
	var expiry := -1.0
	for i in 260:
		_step()
		ticks += 1
		var effects := ranged.projectiles.impact_effect_events
		var fresh := mini(effects.size(), ranged.projectiles.impact_effect_total - old_effects)
		for j in range(effects.size() - fresh, effects.size()):
			effect_starts.append(float(effects[j].time))
			for unit: Unit in effects[j].victims:
				window[unit] = {"index": arena.enemies.find(unit), "start_tick": ticks,
					"end_tick": ticks + roundi(unit.control_duration / DT)}
		old_effects = ranged.projectiles.impact_effect_total
		var hits := ranged.projectiles.hit_events
		fresh = mini(hits.size(), ranged.projectiles.hit_total - old_hits)
		for j in range(hits.size() - fresh, hits.size()):
			var event: Dictionary = hits[j]
			var unit: Unit = event.target
			if event.kind != NORMAL or not window.has(unit):
				continue
			var timing: Dictionary = window[unit]
			var travel := Vector3(event.velocity).slide(Vector3.UP).normalized()
			var forward := travel.dot(unit.basis.z)
			if ticks >= int(timing.end_tick):
				continue
			recipient_contacts.append({"target": timing.index, "tick": ticks, "front_dot": forward,
				"shield": unit.presents_shot_shield(travel), "guard": unit.shot_guard, "blocked": event.blocked})
			if not event.blocked and int(event.direct_hp_loss) > 0 and forward < -0.34 and unit.shot_guard > 0.0 \
					and CombatControl.is_stagger(unit.control_state) and not unit.presents_shot_shield(travel):
				normal_hits.append({"target": timing.index, "tick": ticks, "front_dot": forward, "guard": unit.shot_guard})
		old_hits = ranged.projectiles.hit_total
		if expiry < 0.0 and not root.statuses.has(FUSE):
			expiry = float(arena.clock) - contact_at
	ranged.normal_schedule_sampled.disconnect(first_shot_at)
	var resume_ok := not resumes.is_empty()
	for gunner: Ranged.Gunner in ranged.gunners.values():
		if resumes.has(gunner.index):
			var sample: Array = resumes[gunner.index]
			var due := maxf(float(last_deadline[gunner.index]), gunner.phase_ready_at)
			resume_ok = resume_ok and _near(float(sample[1]), due) and _near(float(sample[0]), due, DT + EPS)
	var phased := effect_starts.size() >= 2 and _near(effect_starts[1] - effect_starts[0], 0.22, DT + EPS)
	var all_primed := _kind(PRIMED_BOLT).size() == 8 and volley_size == 8 and _kind(BOLT).is_empty() and _kind(BAND).size() == 48
	_case("fuse_wall_lock_free_combo", {"首触同时上状态且外扩只惊骑": simultaneous and excluded,
		"离墙后四秒到期": _near(duration, 4.0, DT + EPS) and _near(expiry, 4.0, DT + EPS),
		"确认与八支引信箭": confirmed and preview >= 2 and all_primed,
		"下一输入 V、分相位续射且两拍继续": free and phased and resume_ok,
		"硬直中正面普射穿盾": guard_at_start and not normal_hits.is_empty()},
		{"v_tick": v_tick, "expiry_s": expiry, "initial_duration_s": duration, "preview": preview,
			"receivers": window.values(), "normal_hits": normal_hits, "primed": _kind(PRIMED_BOLT).size(),
			"effect_starts_s": effect_starts, "resume_shooters": resumes.size(), "guard_at_start": guard_at_start,
			"recipient_normal_contacts": recipient_contacts})


func _x_preview() -> void:
	_reset()
	arena.regiment_fx.markers.clear()
	arena.regiment_fx.arcs.clear()
	arena.regiment_fx.stars.clear()
	arena.regiment_fx.slashes.clear()
	arena.regiment_fx.stamp.clear()
	var ok := true
	var errors: Array[float] = []
	for side: float in [-1.0, 1.0]:
		var at := Vector3(8.0 * side, 0.0, 4.0)
		arena.hero.position = at
		arena.prior_position = at
		arena.camera_target = at
		arena.yaw = -0.6 * side
		arena._update_camera(1.0)
		formation.preview_center = Vector3(-12.0 * side, 0, 2.0)
		_key(KEY_X)
		_step(21)
		arena._process(DT)
		var expected: Vector3 = formation._fit_center(
			formation._aim_ground(at, formation.preview_heading, arena.yaw, arena._camera_pitch()),
			formation.preview_heading, formation.selection)
		var error := expected.distance_to(formation.preview_center)
		errors.append(error)
		var bounds: AABB = arena.regiment_fx.canvas.geometry.get_aabb()
		var stale := bounds.position.x < -1.0 if side > 0.0 else bounds.end.x > 1.0
		ok = ok and formation.is_advanced(arena.raw_clock) and error <= 0.01 and not stale
		var previous: Formation.Shape = formation.selection
		_key(KEY_D)
		arena._process(DT)
		ok = ok and formation.selection != previous
		_key(KEY_X, false)
		formation.cancel_placement()
	_case("formation_x_preview_first_frame", {"新准星和换阵首帧": ok}, {"center_errors_m": errors})

func _field_normal_effective_damage() -> void:
	var field := await _field_ranged_output(ranged, Data.PROJECTILES[NORMAL], true, true)
	var shielded: Dictionary = field.shielded
	var unshielded: Dictionary = field.unshielded
	var old: Dictionary = field.old_guard
	_case("field_normal_effective_damage", {
		"默认敌阵与首帧距离": shielded.enemies == 26 and shielded.initial_hp == 1626
			and shielded.nearest_m >= 27.0 and shielded.nearest_m <= 30.0,
		"掉血与首破": shielded.loss_ratio >= 0.35 and shielded.first_break != null and shielded.first_break <= 8.0,
		"无盾两种比值": unshielded.loss_ratio >= 1.30 * shielded.loss_ratio and unshielded.t35 != null
			and shielded.t35 != null and shielded.t35 >= 1.30 * unshielded.t35,
		"被挡占比与命中守恒": shielded.blocked_ratio >= 0.35 and shielded.damaging_hits > 0
			and shielded.hits == shielded.blocked + shielded.damaging_hits and unshielded.hits == unshielded.damaging_hits,
		"独立反馈计数": _field_feedback_matches(shielded) and _field_feedback_matches(unshielded)
			and unshielded.blocked == 0 and unshielded.breaks == 0,
		"旧削盾值复现全挡": old.hits > 0 and old.hp_lost == 0 and old.breaks == 0 and old.blocked == old.hits,
	}, field)
	var render: Dictionary = shielded.render
	var samples := await _shot_front_pixels(true)
	render["projected"] = samples
	_case("projectile_block_render_budget", {
		"真箭压力": shielded.blocked >= 30 and shielded.breaks >= 2,
		"粒子配额": render.max_cubes_per_tick <= 48 and render.max_break_slots <= 6
			and render.pool_full == 0 and render.high_water < 900,
		"每人一道挡箭盾条": render.max_shield_strips_per_unit == 1,
		"两种机位实际跨径": samples.all(func(row: Dictionary) -> bool:
			return row.star_px >= row.min_px and row.break_px >= row.min_px),
		"28 米回读": samples.filter(func(row: Dictionary) -> bool: return row.nominal_m == 28.0).all(
			func(row: Dictionary) -> bool: return row.star_contrast.get("passed", false) and row.break_contrast.get("passed", false)),
	}, render)

func _feedback_shot(kind: StringName, target: Unit, damage := 9) -> Dictionary:
	var origin := target.position + Vector3.BACK * 7.0 + Vector3.UP * 0.72
	if kind in [&"normal", &"pin"]:
		ranged.projectiles.fire(origin, NORTH, kind, 1, damage, 8.0)
	else:
		_fire_at(kind, target, damage, null, origin)
	return _until_hit([target])


func _shot_front_pixels(readback := false) -> Array[Dictionary]:
	var camera: Camera3D = arena.stage.camera
	var original := camera.global_transform
	var fx: CombatFx = arena.combat_fx
	var result: Array[Dictionary] = []
	var origin := Vector3.BACK * 8.0
	var target: Unit
	if readback:
		target = _setup_target(0, Vector3.ZERO, false, true)
		target.pose(0.0, 0.0)
	for profile: Vector2 in [Vector2(4.35, 22.0), Vector2(4.35 + 4.65, 22.0 + 13.0)]:
		arena.stage.follow(origin, profile.x, 0.0, profile.y, Stage.FEET_SCREEN_Y)
		for distance: float in [22.0, 28.0, 30.0]:
			var axes := camera.global_basis
			var at := camera.global_position - axes.z * distance + axes.x * 4.0
			at += axes.y * ((0.88 - at.y) / axes.y.y)
			if readback and distance == 28.0:
				# 用实际举盾单位作背景，取与投影深度相符的盾面接触点。
				target.position = at.slide(Vector3.UP)
				var face := fx._shot_face(target, NORTH)
				var depth_error := (camera.global_position - face).dot(axes.z) - distance
				var forward := axes.z.slide(Vector3.UP)
				target.position += forward * (depth_error / forward.length_squared())
				at = fx._shot_face(target, NORTH)
			var star: Dictionary = fx.shot_mark_extents(camera, at, false, 2 * DT)
			var ring: Dictionary = fx.shot_mark_extents(camera, at, true, 4 * DT)
			var row := {"camera_m": profile.x, "pitch_deg": profile.y, "distance_m": star.depth_m,
				"nominal_m": distance, "star_px": star.pixels, "break_px": ring.pixels,
				"min_px": 26.0 if distance == 22.0 else (20.0 if distance == 28.0 else 18.0)}
			if readback and distance == 28.0:
				row.star_contrast = await _render_shot_sample(fx, at, false, 2 * DT)
				row.break_contrast = await _render_shot_sample(fx, at, true, 4 * DT)
			result.append(row)
	camera.global_transform = original
	return result


func _render_shot_sample(fx: CombatFx, at: Vector3, broken: bool, age: float) -> Dictionary:
	var camera: Camera3D = arena.stage.camera
	var canvas := fx.canvas
	var original_process := arena.is_processing()
	arena.set_process(false)
	fx._shot_marks.append({"at": at, "time": canvas.now - age, "id": -1, "broken": broken})
	fx._draw_pending = false
	canvas.begin(true)
	fx._draw_shot_marks(camera)
	canvas.finish()
	await RenderingServer.frame_post_draw
	var image := arena.get_viewport().get_texture().get_image()
	fx._shot_marks.pop_back()
	fx._draw_pending = true
	arena.set_process(original_process)
	return CombatFx.shot_mark_contrast(camera, image, at, broken, age)


func _projectile_block_feedback() -> void:
	_reset()
	var enemy := _setup_target(0, NORTH * 10.0, false, true)
	var initial := enemy.shot_block_reaction_total
	var heard := [0]
	var listener := func(_kind: StringName, _seq: int, _before: float, _after: float) -> void: heard[0] += 1
	enemy.shot_block_reacted.connect(listener)
	var first := _feedback_shot(NORMAL, enemy)
	var reaction: bool = not first.is_empty() and first.blocked and first.guard_before == 30.0 and first.guard_after == 12.0 \
		and first.direct_hp_loss == 0 and first.block_reaction == &"block" and enemy.health == 1000 \
		and not enemy.statuses.has(BURNING)
	var strip: Dictionary = {}
	arena.hud.overhead.measure_shot_strips = true
	await RenderingServer.frame_post_draw
	strip = arena.hud.overhead.shot_strip_draws.get(enemy, {})
	arena.hud.overhead.measure_shot_strips = false
	var ratio := float(strip.get("fill_px", -1.0)) / maxf(1.0, float(strip.get("width", 0.0)))
	var pose_ok := true
	var shield_mount := enemy.shield.transform
	var hand_attachment := true
	var peak := 0.0
	var peak_recoil_m := 0.0
	var slow_ticks := 0
	var rest_tick := -1
	for i in 318:
		enemy.advance_control(DT)
		enemy.pose(0.0, DT)
		var elapsed := (i + 1) * DT
		var velocity := enemy.status_velocity(Vector3.RIGHT)
		if elapsed <= 0.25:
			pose_ok = pose_ok and enemy.presents_shot_shield(NORTH) and enemy.control_state == CombatControl.State.NONE \
				and enemy.impact_time == 0.0 and enemy.flash == 0.0 and enemy.health == 1000
			hand_attachment = hand_attachment and enemy.shield.get_parent() == enemy.pose_left \
				and enemy.shield.transform.is_equal_approx(shield_mount)
			if enemy._shot_overlay:
				var pose_delta := enemy.rig.basis * enemy._shot_base_rig.basis.inverse()
				peak = maxf(peak, -rad_to_deg(pose_delta.get_euler().x))
				var offset := enemy.pose_left.position - enemy._shot_base_arm.origin
				var parent_at := enemy.pose_left.get_parent_node_3d().global_basis
				peak_recoil_m = maxf(peak_recoil_m, (parent_at * offset).length())
			if _near(velocity.x, 0.45, 0.01):
				slow_ticks += 1
			if i >= 3 and rest_tick < 0 and is_zero_approx(enemy.shot_block_lean):
				rest_tick = i + 1
		if elapsed < 5.0 - EPS:
			pose_ok = pose_ok and _near(enemy.shot_guard, 12.0, EPS)
	var recovered := enemy.shot_guard
	var ordinary_count: bool = heard[0] == 1 and enemy.shot_block_reaction_total - initial == 1
	enemy.shot_block_reacted.disconnect(listener)

	var boss := _setup_target(Data.FIELD_LEADER_SLOT, NORTH * 10.0, false, true)
	var hit_start := ranged.projectiles.hit_total
	var boss_initial := boss.shot_block_reaction_total
	for i in 2:
		ranged.projectiles.fire(boss.position + Vector3.BACK * 7.0 + Vector3.UP * 0.72,
			NORTH, &"normal", 1, 9, 8.0)
	var same_tick := _until_hit([boss])
	var same_tick_block: bool = not same_tick.is_empty() and ranged.projectiles.hit_total - hit_start == 2 \
		and boss.shot_block_reaction_total - boss_initial == 2 and boss.shot_guard == 44.0 and boss.health == 1000
	enemy = _setup_target(0, NORTH * 10.0, false, true)
	enemy.passive_guard = true
	enemy.spear_braced = true
	var brace := _feedback_shot(NORMAL, enemy)
	var brace_ok: bool = not brace.is_empty() and brace.block_reaction == &"brace_block" and enemy.shot_guard == 30.0 \
		and enemy.shot_break_at == -INF and not enemy.statuses.has(&"slowed")
	enemy.spear_braced = false
	enemy.passive_guard = false
	var total := enemy.shot_block_reaction_total
	# A true projectile whose rule is none can make contact without a reaction.
	var unblocked := ranged.projectiles.fire(Vector3(0.0, 0.7, -3.0), NORTH, &"normal", 1, 9, 8.0)
	for arrow: Projectiles.Arrow in ranged.projectiles.arrows:
		if arrow.alive:
			arrow.spec = arrow.spec.duplicate(true)
			arrow.spec.block = &"none"
	var none_hit := _until_hit([enemy])
	enemy.rotation.y = PI
	var rear := _feedback_shot(NORMAL, enemy)
	enemy.statuses.apply(&"saddle_hide", 5.0, {"arrow_multiplier": 0.3})
	var deflected := _feedback_shot(NORMAL, enemy)
	var no_reaction: bool = unblocked and not none_hit.is_empty() and not rear.is_empty() and not deflected.is_empty() \
		and not none_hit.blocked and not rear.blocked and deflected.deflected and enemy.shot_block_reaction_total == total
	var pixels := await _shot_front_pixels()
	_case("projectile_block_feedback", {"30 到 12，同帧反馈且不掉血": reaction and ordinary_count,
		"无受控、闪白或提前回盾": pose_ok and _near(recovered, 19.5, 0.1),
		"动作和顿步窗口": _near(peak, 12.0, 1.0) and _near(peak_recoil_m, 0.10, 0.01)
			and absf(rest_tick * DT - 0.24) <= DT and absi(slow_ticks - 9) <= 1,
		"盾件和手始终相连": hand_attachment and not enemy._shot_overlay,
		"下一显示帧盾条": _near(ratio, 0.4), "同刻第二箭仍挡": same_tick_block,
		"拒马免耗及三种无反馈对照": brace_ok and no_reaction,
		"两种机位星芒像素": pixels.all(func(row: Dictionary) -> bool: return row.star_px >= row.min_px),
	}, {"guard_after_one": first.get("guard_after"), "recovered_at_5_3": recovered, "peak_deg": peak,
		"peak_recoil_m": peak_recoil_m, "shield_attachment": hand_attachment, "reset_ticks": rest_tick, "slow_ticks_observed": slow_ticks, "feedback_signals": heard[0],
		"shield_fill_ratio": ratio, "projected": pixels})


func _projectile_shot_guard_break() -> void:
	_reset()
	var enemy := _setup_target(0, NORTH * 10.0, false, true)
	var root := enemy.position
	var first := _feedback_shot(NORMAL, enemy)
	var before := enemy.shot_break_reaction_total
	var broken_at := _feedback_shot(NORMAL, enemy)
	var broke: bool = not first.is_empty() and not broken_at.is_empty() and broken_at.blocked and broken_at.guard_before == 12.0 \
		and broken_at.guard_after == 0.0 and broken_at.direct_hp_loss == 0 and not enemy.statuses.has(BURNING) \
		and enemy.shot_break_reaction_total - before == 1 and enemy.control_state == CombatControl.State.STAGGER_WEAK
	var control_ticks := 0
	var drop_peak := 0.0
	var return_tick := -1
	var regen_ok := true
	var drop_ok := true
	var sword_attachment := true
	_fire_at(NORMAL, enemy, 9)
	var third: Dictionary = {}
	var contact_id := ranged.projectiles.hit_total
	var regen_sample := 0.0
	for i in 206:
		_simulate(1, [enemy])
		var t := (i + 1) * DT
		enemy.pose(0.0, DT)
		enemy.position += enemy.take_control_step(DT)
		control_ticks += int(enemy.control_state == CombatControl.State.STAGGER_WEAK)
		drop_peak = maxf(drop_peak, enemy.shot_shield_drop)
		sword_attachment = sword_attachment and enemy.shield.get_parent() == enemy.pose_left \
			and enemy.shield.position.is_equal_approx(enemy.shield_origin)
		if t >= 0.10 and t < 3.2 - EPS:
			drop_ok = drop_ok and _near(enemy.shot_shield_drop, 35.0, 3.0)
			regen_ok = regen_ok and enemy.shot_guard <= EPS
		if _near(t, 3.30):
			regen_sample = enemy.shot_guard
		if t > 3.2 and return_tick < 0 and is_zero_approx(enemy.shot_shield_drop):
			return_tick = i + 1
		if third.is_empty() and ranged.projectiles.hit_total > contact_id:
			third = ranged.projectiles.hit_events.back()
			third = third.duplicate()
			third.burning = enemy.statuses.has(BURNING)
			third.primed = enemy.statuses.has(FUSE)
	var passed_through: bool = not third.is_empty() and third.direct_hp_loss == 9 and third.burning and not third.primed
	var root_shift := enemy.position.distance_to(root)
	var boss := _setup_target(Data.FIELD_LEADER_SLOT, NORTH * 10.0, false, true)
	var boss_shields: Array[float] = []
	for i in 4:
		_feedback_shot(NORMAL, boss)
		boss_shields.append(boss.shot_guard)
	enemy = _setup_target(0, NORTH * 10.0, false, true)
	_feedback_shot(NORMAL, enemy)
	var long_until := enemy.statuses.until(Unit.SHOT_RECOVERY)
	_simulate(42, [enemy])
	var mixed := _feedback_shot(&"normal", enemy)
	var kept: bool = not mixed.is_empty() and mixed.blocked and mixed.guard_before == 12.0 \
		and mixed.guard_after == 4.0 and _near(enemy.statuses.until(Unit.SHOT_RECOVERY), long_until)
	var last := _feedback_shot(BOLT, enemy)
	var reset_to_base: bool = not last.is_empty() and last.block_reaction == &"break" and not enemy.statuses.has(Unit.SHOT_RECOVERY)
	_simulate(90, [enemy])
	reset_to_base = reset_to_base and enemy.shot_guard <= EPS
	_simulate(6, [enemy])
	reset_to_base = reset_to_base and _near(enemy.shot_guard, 2.5, 0.05)
	enemy = _setup_target(0, NORTH * 10.0, false, true)
	_feedback_shot(NORMAL, enemy)
	_feedback_shot(&"normal", enemy)
	var normal_break := _feedback_shot(&"normal", enemy)
	var recovery: float = Data.PROJECTILES[&"normal"].on_block.shot_guard_break_recovery_delay
	var normal_delay: bool = not normal_break.is_empty() and normal_break.block_reaction == &"break" \
		and _near(enemy.statuses.until(Unit.SHOT_RECOVERY) - enemy.clock, recovery)
	enemy.advance_control(recovery - 0.01)
	normal_delay = normal_delay and enemy.shot_guard == 0.0
	enemy.advance_control(0.11)
	normal_delay = normal_delay and _near(enemy.shot_guard, 2.5, 0.05)

	enemy = _setup_target(0, NORTH * 10.0, false, true)
	enemy.player_actions = true
	enemy.guard_pressed = true
	enemy.mounted_skill_armor = CombatControl.Armor.ALL
	_feedback_shot(NORMAL, enemy)
	var armored := _feedback_shot(NORMAL, enemy)
	var resisted: bool = not armored.is_empty() and armored.block_reaction == &"break" \
		and enemy.last_armor_resisted_at == enemy.clock and enemy.control_state == CombatControl.State.NONE
	enemy.player_actions = false
	var spear := arena.spawn("shield_spear", NORTH * 10.0, 135, arena.clock) as Unit
	spear.team = -1
	var shield_parent := spear.shield.get_parent()
	spear.pose(0.0, 0.0)
	var tip := spear.weapon_tip()
	spear.spear_braced = true
	_feedback_shot(NORMAL, spear)
	spear.advance_control(0.05)
	spear.pose(0.0, 0.0)
	var drift := tip.distance_to(spear.weapon_tip())
	var brace := spear.shot_break_reaction_total == 0 and spear.shot_guard == spear.shot_guard_max \
		and spear.shield.get_parent() == shield_parent and drift <= 0.001
	spear.spear_braced = false
	spear.pose(0.0, 0.0)
	var spear_block := _feedback_shot(NORMAL, spear)
	spear.advance_control(0.05)
	spear.pose(0.0, 0.05)
	var spear_attachment: bool = not spear_block.is_empty() and spear.shot_block_lean >= 11.0 \
		and spear.shield.get_parent() == spear.pose_left
	_feedback_shot(NORMAL, spear)
	var spear_break := _feedback_shot(NORMAL, spear)
	spear.advance_control(0.08)
	spear.pose(0.0, 0.08)
	var spear_drop := spear.shot_shield_drop
	spear_attachment = spear_attachment and not spear_break.is_empty() and spear_break.block_reaction == &"break" \
		and _near(spear_drop, 35.0, 3.0) and spear.shield.get_parent() == spear.pose_left
	for i in 205:
		spear.advance_control(DT)
		spear.pose(0.0, DT)
		spear_attachment = spear_attachment and spear.shield.get_parent() == spear.pose_left
	spear_attachment = spear_attachment and not spear._shot_overlay and _near(spear.shot_shield_drop, 0.0)
	arena.units.erase(spear)
	spear.queue_free()
	var pixels := await _shot_front_pixels()
	_case("projectile_shot_guard_break", {"标准盾两发": broke,
		"零推移弱硬直": absi(control_ticks - 24) <= 1 and root_shift <= 0.001,
		"回盾边界": regen_ok and _near(regen_sample, 2.5, 0.05),
		"第三发直伤灼烧与零引信": passed_through,
		"垂盾到开始回复再收回": drop_ok and _near(drop_peak, 35.0, 3.0) and absf(return_tick * DT - 3.4) <= DT + EPS,
		"60 盾四发": boss_shields == [42.0, 24.0, 6.0, 0.0],
		"混合弹种延迟": kept and reset_to_base and normal_delay, "护甲裁决": resisted, "拒马与挂点": brace,
		"两种原型的盾臂固定与姿势复位": sword_attachment and spear_attachment,
		"两种机位八角环像素": pixels.all(func(row: Dictionary) -> bool: return row.break_px >= row.min_px),
	}, {"weak_ticks_observed": control_ticks, "root_shift": root_shift, "shield_at_3_3": regen_sample,
		"drop_peak_deg": drop_peak, "drop_return_ticks": return_tick, "boss_shields": boss_shields,
		"brace_tip_drift_m": drift, "spear_drop_deg": spear_drop, "sword_attachment": sword_attachment,
		"spear_attachment": spear_attachment, "projected": pixels})


func _burn_ring_pixels() -> void:
	var camera: Camera3D = arena.stage.camera
	var original := camera.global_transform
	var fx: CombatFx = arena.combat_fx
	var measurements: Array[Dictionary] = []
	var passed := true
	for profile: Vector2 in [Vector2(4.35, 22.0), Vector2(4.35 + 4.65, 22.0 + 13.0)]:
		arena.stage.follow(Vector3.ZERO, profile.x, 0.0, profile.y, Stage.FEET_SCREEN_Y)
		var eye := camera.global_position
		for distance: float in [20.0, 22.0]:
			for lateral: float in [-2.0, 0.0, 2.0]:
				var depth := sqrt(distance * distance - eye.y * eye.y - lateral * lateral)
				var at := Vector3(eye.x + lateral, 0.0, eye.z - depth)
				for phase in 8:
					var row := fx.burn_geometry_extents(camera, at, phase * TAU / 64.0)
					row.merge({"camera_m": profile.x, "pitch_deg": profile.y, "camera_xyz": [eye.x, eye.y, eye.z],
						"distance_m": eye.distance_to(at), "offset_m": lateral, "phase": phase})
					passed = passed and _near(row.distance_m, distance, 0.05) and CombatFx.readable_burn_ring(row)
					measurements.append(row)
	camera.global_transform = original
	_case("burn_ring_20_22m_pixels", {"两种机位全部相位和靶位": passed and measurements.size() == 96},
		{"samples": measurements})


func _lock_preview_hierarchy() -> void:
	_reset()
	arena.set_process(false)
	var root := _setup_target(0, Vector3(0.0, 0.0, -12.0))
	var positions := [Vector3(-1.5, 0.0, -12.0), Vector3(1.5, 0.0, -12.0), Vector3(-3.0, 0.0, -12.0),
		Vector3(-2.3, 0.0, -13.5), Vector3(3.0, 0.0, -12.0), Vector3(2.3, 0.0, -13.5),
		Vector3(-4.0, 0.0, -16.5)]
	var units: Array[Unit] = [root]
	for i in positions.size():
		units.append(_setup_target(i + 1, positions[i]))
	for unit: Unit in units:
		unit.statuses.apply(FUSE, 4.0)
	var fx: CombatFx = arena.combat_fx
	fx.measure_marks = true
	fx._watch_units()
	fx.step(DT)
	var aim: GroundTarget = arena.ground_target
	var params: Dictionary = locked.target_params()
	aim.begin(2, params)
	aim.aim_at(root.position, Vector3.ZERO)
	aim.refresh_candidates(units, 1)
	fx._overlay.queue_redraw()
	await RenderingServer.frame_post_draw
	var marks := fx.mark_extents_px.duplicate(true)
	var visible_badges := fx.fuse_overlay_draw_count
	var sizes: Array = marks.get("receiver_diamonds", [])
	var diameter: float = marks.get("lock_diamond", 0.0)
	var depth: Array = marks.get("link_depths", [])
	var strokes: Array = marks.get("link_strokes", [])
	var valid: bool = not marks.is_empty() and marks.logical_receivers == 6 and marks.displayed_receivers == 4 \
		and marks.main_diamond_rgb == "ffe14d" and marks.main_core_rgb == "fff9d6" \
		and marks.receiver_white_cores == 0 and marks.duplicate_fuse_badges == 0 and visible_badges == 1
	var min_area_ratio := INF
	for i in sizes.size():
		var pixels: float = sizes[i]
		min_area_ratio = minf(min_area_ratio, pow(diameter / pixels, 2.0))
		valid = valid and pixels >= 10.0 and pixels <= 12.0 and strokes[i] == 3 - depth[i]
	aim.cancel()
	fx._overlay.queue_redraw()
	await RenderingServer.frame_post_draw
	var restored := fx.fuse_overlay_draw_count
	root.statuses.remove(FUSE)
	aim.begin(2, params)
	aim.aim_at(root.position, Vector3.ZERO)
	aim.refresh_candidates(units, 1)
	fx._overlay.queue_redraw()
	await RenderingServer.frame_post_draw
	var plain := fx.mark_extents_px.duplicate()
	aim.cancel()
	fx.measure_marks = false
	arena.set_process(true)
	_case("lock_preview_hierarchy", {"六逻辑四可见、颜色面积连线": valid and min_area_ratio >= 3.0 - EPS and depth.has(0) and depth.has(1),
		"退出下一帧恢复徽标": restored == units.size(),
		"未引信与取消": plain.get("logical_receivers", -1) == 0 and plain.get("main_diamond_rgb", "") == "ffbe2e"
			and not aim.active and aim.chain_preview.is_empty(),
	}, {"marks": marks, "plain": plain, "visible_badges_during_lock": visible_badges,
		"restored_badges": restored, "min_area_ratio": min_area_ratio})
