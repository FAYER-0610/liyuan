extends Node3D

const ControlReplay = preload("res://scripts/control_replay.gd")
const ControlValidate = preload("res://scripts/control_validate.gd")
const CombatControl = preload("res://scripts/control.gd")
const Unit = preload("res://scripts/unit.gd")
const Stage = preload("res://scripts/stage.gd")
const Hud = preload("res://scripts/hud.gd")
const Trails = preload("res://scripts/trails.gd")
const Lab = preload("res://scripts/lab.gd")
const Riding = preload("res://scripts/riding.gd")
const MountJumpReplay = preload("res://scripts/mount_jump_replay.gd")
const MountJumpValidate = preload("res://scripts/mount_jump_validate.gd")
const Horse = preload("res://scripts/horse.gd")
const Replay = preload("res://scripts/mount_replay.gd")
const Skills = preload("res://scripts/skills.gd")
const SkillComboReplay = preload("res://scripts/skill_combo_replay.gd")
const SkillTimingValidate = preload("res://scripts/skill_timing_validate.gd")
const SkillReplay = preload("res://scripts/skill_replay.gd")
const HeroMove = preload("res://scripts/hero_move.gd")
const LocomotionReplay = preload("res://scripts/locomotion_replay.gd")
const Formation = preload("res://scripts/formation.gd")
const FormationReplay = preload("res://scripts/formation_replay.gd")
const RegimentBehavior = preload("res://scripts/regiment_behavior.gd")
const UnitData = preload("res://scripts/data/units.gd")
const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const InputCapture = preload("res://scripts/systems/input_capture.gd")
const Showcase = preload("res://scripts/tests/showcase.gd")
const Harness = preload("res://scripts/tests/harness.gd")
const RegimentFx = preload("res://scripts/fx/regiment_fx.gd")
const CombatFx = preload("res://scripts/fx/combat_fx.gd")
const RegimentValidate = preload("res://scripts/regiment_validate.gd")
const RegimentReplay = preload("res://scripts/regiment_replay.gd")
const RegimentCommandsReplay = preload("res://scripts/regiment_commands_replay.gd")
const RegimentProfile = preload("res://scripts/regiment_profile.gd")
const RegimentBenchmark = preload("res://scripts/regiment_benchmark.gd")

const ACTION_BUFFER := 0.20
const ACTION_CANCEL_DELAY := 0.12
const MOVE_CANCEL_DELAY := 0.22
const BUFFERED_ACTIONS := ["q", "e", "t", "roll", "attack"]

const UNIT_RADIUS := 0.42
# 我方士兵之间的碰撞间距（两人中心最近距离）；我方对敌方、敌方之间仍用 UNIT_RADIUS * 2。
const ALLY_SPACING := 0.60
const MOTION_CELL_SIZE := 2.0
const CHASE_RANGE := 7.1
const AI_CHASE_SPEED := 2.94
const ALLY_DAMAGE := 7
const RESERVE_START := 19
const RESERVE_WAKE := 17.30
const MAX_ATTACKERS := 3
const MOUNT_GUARD_STANDOFF := 1.08
const CHARGE_LOOKAHEAD := 2.10
const CHARGE_HALF_ANGLE := PI / 6.0
const CAMERA_DISTANCE := 4.35
const CAM_HORSE_DISTANCE := 6.25
const CAM_ROOT_FILTER := 16.0
const CAM_PROFILE_FILTER := 7.8
const CAM_MIN := 3.3
const CAM_HORSE_MIN := 4.95
const CAM_MAX := 13.3
const CAM_HORSE_MAX := 13.45
const CAM_PITCH_MIN := 8.0
const CAM_PITCH_MAX := 60.0
const MOUSE_SENSITIVITY := 0.0031
const ZOOM_STEP := 0.86
## 技能落点瞄准时镜头抬高、拉远，看清整块落点区；确认 / 取消后平滑回到原视角。
const AIM_VIEW_PITCH := 14.0
const AIM_VIEW_DISTANCE := 5.0
const AIM_VIEW_FILTER := 7.0

var stage: Stage
var hud: Hud
var trails: Trails
var lab: Lab
var hero: Unit
var hero_move: HeroMove
var riding: Riding
var units: Array[Unit] = []
var enemies: Array[Unit] = []
var allies: Array[Unit] = []
var pitch_offset := 0.0
var yaw := 0.0
var zoom_offset := 0.0
var aim_view := 0.0
var camera_distance := CAMERA_DISTANCE
var camera_riding := 0.0
var raw_clock := 0.0
var clock := 0.0
var camera_target := Vector3.ZERO
var requests := {}
var input_capture := InputCapture.new()
var ground_target := GroundTarget.new()
var buffered_action := ""
var buffered_until := -INF
var buffered_sprint := false
var player_ring: MeshInstance3D
var boss_ring: MeshInstance3D
var boss: Unit
var replay: Replay
var mount_jump_replay: MountJumpReplay
var skills: Skills
var skill_replay: SkillReplay
var skill_combo_replay: SkillComboReplay
var control_replay: ControlReplay
var locomotion_replay: LocomotionReplay
var regiment: RegimentBehavior
var showcase: Showcase
var regiment_definition: Dictionary
var regiment_fx: RegimentFx
var combat_fx: CombatFx
var regiment_replay: RegimentReplay
var regiment_benchmark: RegimentBenchmark
var formation: Formation
var follow_speed := 0.0
var formation_replay: FormationReplay
var prior_position := Vector3.ZERO
var options := {}
var ground_velocity := Vector3.ZERO
var foot_attack_heading := Vector3.FORWARD
var hitstop := 0.0
var shake := 0.0
var capturing := false
var active: Array[Unit] = []
var motion_positions := PackedVector3Array()
var motion_indices := {}
var motion_cells := {}
var motion_cache_active := false
var ready_allies: Array[Unit] = []
var ready_enemy_list: Array[Unit] = []
var ally_locations := PackedVector3Array()
var enemy_locations := PackedVector3Array()
var engaged_targets := {}
var recorded := {}
var replay_reverse_heading := 0.0
var replay_straight_time := 0.0
var field_ready := false
const MELEE_EVENT_CAPACITY := 256
var melee_events: Array[Dictionary] = []
var melee_event_seq := 0
var melee_event_counts := {}
var physics_tick := 0
var hazard_sources: Array[Node] = []
var melee_feedback_enabled := false
var fire_interrupt_notice_at := -INF


func _ready() -> void:
	for item in OS.get_cmdline_user_args():
		if item.begins_with("--") and item.contains("="):
			var split := item.trim_prefix("--").split("=", true, 1)
			options[split[0]] = split[1]
	regiment_definition = UnitData.REGIMENTS.get(options.get("regiment", UnitData.DEFAULT_REGIMENT),
		UnitData.REGIMENTS[UnitData.DEFAULT_REGIMENT])
	stage = Stage.new()
	add_child(stage)
	stage.build()
	hud = Hud.new()
	add_child(hud)
	trails = Trails.new()
	add_child(trails)
	if options.has("benchmark") or options.has("control-microbenchmark") or options.has("capture-poses") or options.has("comparison") or options.has("mount-measure"):
		lab = Lab.new()
		add_child(lab)
		lab.start(self, options)
		return
	if options.has("regiment-commands-showcase"):
		regiment_replay = RegimentCommandsReplay.new()
		regiment_replay.output = options.get("output", ProjectSettings.globalize_path("res://../evidence/regiment/commands_v2"))
	elif options.has("regiment-showcase") or options.has("regiment-auto-attack-showcase"):
		regiment_replay = RegimentReplay.new()
		regiment_replay.auto_attack_only = options.has("regiment-auto-attack-showcase")
		var evidence := "res://../evidence/regiment/auto_attack" if regiment_replay.auto_attack_only else "res://../evidence/regiment"
		regiment_replay.output = options.get("output", ProjectSettings.globalize_path(evidence))
	if options.has("regiment-benchmark"):
		regiment_benchmark = RegimentBenchmark.new()
		regiment_benchmark.output = options.get("output", ProjectSettings.globalize_path("res://../evidence/regiment"))
	if options.has("control-showcase"):
		control_replay = ControlReplay.new()
		control_replay.output = options.get("output", "")
	if options.has("mount-jump-showcase"):
		mount_jump_replay = MountJumpReplay.new()
		mount_jump_replay.side = options["mount-jump-showcase"] == "side"
		mount_jump_replay.response = options["mount-jump-showcase"] == "response"
		mount_jump_replay.output = options.get("output", "")
	if options.has("formation-replay") and not formation_replay:
		formation_replay = FormationReplay.new()
		formation_replay.output = options.get("output", "")
		formation_replay.quit_on_completion = true
	if options.has("locomotion-showcase") and not locomotion_replay:
		locomotion_replay = LocomotionReplay.new()
		locomotion_replay.output = options["locomotion-showcase"]
		locomotion_replay.quit_on_completion = true
	if options.has("skill-combo-showcase"):
		skill_combo_replay = SkillComboReplay.new()
		skill_combo_replay.output = options.get("output", "")
		skill_replay = skill_combo_replay
	if options.has("skills-showcase") and not skill_replay:
		skill_replay = SkillReplay.new()
		skill_replay.output = options.get("output", "")
	if not regiment_definition.has("validation") and not regiment_replay and not regiment_benchmark and not control_replay and not mount_jump_replay and not skill_replay and not locomotion_replay and not formation_replay and not options.has("unit-showcase") and (options.has("showcase") or options.has("validate")):
		replay = Replay.new()
		replay.output = options.get("showcase", "")
		if not replay.output.is_empty() and DirAccess.make_dir_recursive_absolute(replay.output) != OK:
			_fail("Cannot create showcase output")
			return
	_spawn_game()
	if not field_ready:
		return
	if regiment_definition.has("validation") and options.has("validate"):
		_validate_regiment.call_deferred()
	elif options.has("unit-showcase") or (regiment_definition.has("validation") and options.has("showcase")):
		showcase = Showcase.new()
		var destination: String = options.get("unit-showcase", options.get("showcase", ""))
		if showcase.prepare(self, destination) != OK:
			_fail("Cannot open showcase output")
	elif regiment_replay:
		if regiment_replay.prepare(self) != OK:
			_fail("Cannot open regiment showcase output")
	elif regiment_benchmark:
		if regiment_benchmark.prepare(self) != OK:
			_fail("Cannot open regiment benchmark output")
	elif control_replay:
		if control_replay.prepare(self) != OK:
			_fail("Cannot open control showcase output")
	elif mount_jump_replay:
		if mount_jump_replay.prepare(self) != OK:
			_fail("Cannot open mount jump showcase output")
	elif skill_replay:
		if skill_replay.prepare(self) != OK:
			_fail("Cannot create skills showcase output")
	elif locomotion_replay:
		if locomotion_replay.prepare(self) != OK:
			_fail("Cannot create locomotion showcase output")
	elif formation_replay:
		if formation_replay.prepare(self) != OK:
			_fail("Cannot create formation replay output")
	elif replay:
		if options.has("validate"):
			_validate.call_deferred()
	else:
		_set_capture(true)


func _spawn_game() -> void:
	hero = spawn(UnitData.PLAYER, Vector3(0, 0, 7.05), UnitData.UNITS[UnitData.PLAYER].hp, 0.0)
	skills = Skills.new(self, hero)
	hero.team = 1
	hero.rotation.y = PI
	hero_move = HeroMove.new()
	hero_move.hero = hero
	add_child(hero_move)
	prior_position = hero.position
	riding = Riding.new()
	add_child(riding)
	if not riding.build(self, hero):
		_fail("Cannot build horse rig / voxel data")
		return
	var random := RandomNumberGenerator.new()
	random.seed = 98216
	for i in 26:
		var col := i % 7
		@warning_ignore("integer_division")
		var row := i / 7
		var key := UnitData.FIELD_LEADER if i == UnitData.FIELD_LEADER_SLOT else UnitData.FIELD_INFANTRY
		var hp: int = UnitData.UNITS[key].hp
		var point := Vector3((col - 3) * 1.58, 0, -3.06 - row * 1.54)
		point.x += random.randf_range(-0.19, 0.19)
		point.z += random.randf_range(-0.20, 0.19)
		var reserve := i >= RESERVE_START
		if reserve:
			point.z = -10.70 - float(i % 2) * 0.62
		var enemy := spawn(key, point, hp, random.randf_range(0.0, TAU))
		enemy.team = -1
		enemy.ai_delay = random.randf_range(0.14, 0.62)
		enemy.ai_ready_at = 0.85 + row * 0.80 + absf(col - 3.0) * 0.24
		if reserve:
			enemy.ai_ready_at = RESERVE_WAKE + absf(col - 3.0) * 0.28
		enemies.append(enemy)
		if i == UnitData.FIELD_LEADER_SLOT:
			boss = enemy
	formation = Formation.new()
	add_child(formation)
	formation.configure(regiment_definition.get("formation_params", {}), regiment_definition.get("mount", {}))
	_spawn_allies(random)
	formation.setup(allies, stage, hud, Formation.resolve_shapes(regiment_definition.shapes))
	if not formation_replay:
		get_window().focus_exited.connect(_cancel_targeting)
	_setup_regiment()
	hud.attach_world(self)
	_regiment_status()
	hud._prompt()
	player_ring = _ring(0.38, Color("#e0edaa"))
	boss_ring = _ring(0.48, Color("#eda451"))
	camera_target = hero.position
	_update_camera(0.0)
	hud.refresh(hero.health, hero.max_health, enemies.size(), clock)
	hud.skills_status(clock, skills.cooldowns, false, 0.0, Riding.Q_COOLDOWN, false)
	field_ready = true


func _spawn_allies(random: RandomNumberGenerator) -> void:
	var follow_offsets := formation.follow_offsets(regiment_definition.count)
	for point in follow_offsets:
		var offset := Vector3(point.x, 0, point.y)
		var ally := spawn(regiment_definition.unit, hero.position + hero.basis * offset,
			UnitData.UNITS[regiment_definition.unit].hp, random.randf_range(0.0, TAU))
		ally.rotation.y = PI
		ally.team = 1
		ally.formation = offset
		ally.ai_delay = random.randf_range(0.16, 0.70)
		if ally.profile.get("pose_on_spawn", false):
			ally.pose(0.0, 0.0)
		allies.append(ally)


func _setup_regiment() -> void:
	formation.configure(regiment_definition.get("formation_params", {}), regiment_definition.get("mount", {}))
	var behavior := load(regiment_definition.behavior) as Script
	regiment = behavior.new()
	regiment.setup(self, regiment_definition)
	melee_feedback_enabled = bool(regiment.attack.get("melee_feedback", false))
	regiment_fx = RegimentFx.new()
	regiment_fx.host = self
	add_child(regiment_fx)
	combat_fx = CombatFx.new()
	combat_fx.host = self
	add_child(combat_fx)


func spawn(key: String, at: Vector3, hp: int, phase: float, regiment_guard: float = -1.0) -> Unit:
	var unit := Unit.new()
	unit.name = key.capitalize()
	unit.setup(key, hp, phase, regiment_guard)
	add_child(unit)
	unit.position = at
	units.append(unit)
	return unit


func _set_capture(enabled: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if enabled else Input.MOUSE_MODE_VISIBLE
	hud.set_capture(enabled)
	if not enabled:
		requests.clear()
		buffered_action = ""
		_cancel_targeting()


func queue_action(button: String) -> void:
	# Dictionary order preserves the input event sequence within a physics tick.
	requests.erase(button)
	requests[button] = true


func _input(event: InputEvent) -> void:
	if not field_ready or showcase or regiment_replay or regiment_benchmark or replay or mount_jump_replay or formation_replay or locomotion_replay or skill_replay or control_replay:
		return
	_handle_gameplay_input(event, Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)


func _handle_gameplay_input(event: InputEvent, captured: bool) -> void:
	var aiming := captured and ground_target.active
	var placing := captured and formation.is_advanced(raw_clock)
	if aiming or not placing:
		if input_capture.intercept(event, aiming, _confirm_ground_target, ground_target.cancel):
			return
	elif formation.capture_input(input_capture, event, hero.position, yaw, _camera_pitch()):
		return
	if event is InputEventKey and event.pressed and not event.echo and captured:
		var key: Key = event.physical_keycode
		var slot := InputCapture.skill_slot(key)
		if aiming and ground_target.rotatable and key in [KEY_A, KEY_D]:
			ground_target.note_steer_press(-1 if key == KEY_A else 1)
			return
		if aiming and (slot > 0 or key in [KEY_X, KEY_C, KEY_V, KEY_F1, KEY_F2, KEY_F3]):
			var same_slot := slot == ground_target.skill_slot
			ground_target.cancel()
			if same_slot:
				return
		if placing and slot > 0:
			formation.cancel_placement()
	if event is InputEventKey:
		formation.handle_key(event, captured, raw_clock)
	if event is InputEventMouseMotion and captured:
		_look(Vector2(-event.screen_relative.x, event.screen_relative.y) * MOUSE_SENSITIVITY)
	elif event is InputEventMouseButton and event.pressed:
		if not captured:
			if event.button_index == MOUSE_BUTTON_LEFT:
				_set_capture(true)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			queue_action("attack")
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(-event.factor)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(event.factor)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				if captured:
					_set_capture(false)
				else:
					get_tree().quit()
			KEY_1, KEY_KP_1:
				if captured:
					queue_action("regiment_1")
			KEY_2, KEY_KP_2:
				if captured:
					queue_action("regiment_2")
			KEY_SPACE:
				if captured:
					queue_action("jump")
			KEY_ALT:
				if event.location != KEY_LOCATION_RIGHT:
					if captured:
						queue_action("roll")
			KEY_B:
				requests.b = captured
			KEY_Q:
				if captured:
					queue_action("q")
			KEY_E:
				if captured:
					queue_action("e")
			KEY_T:
				if captured:
					queue_action("t")
			KEY_R:
				if captured:
					get_tree().reload_current_scene()
			KEY_PAGEUP:
				_look(Vector2(0, deg_to_rad(2.0)))
			KEY_PAGEDOWN:
				_look(Vector2(0, deg_to_rad(-2.0)))


func _cancel_targeting() -> void:
	formation.cancel_input()
	ground_target.cancel()
	input_capture.right_held = false


func begin_ground_target(slot: int, params: Dictionary) -> void:
	formation.cancel_input()
	ground_target.begin(slot, params)
	_update_ground_target()


func _update_ground_target() -> void:
	if ground_target.active:
		regiment.configure_ground_target(ground_target)
		if showcase and showcase.aim_point != Vector3.INF:
			ground_target.aim_at(showcase.aim_point, regiment.free_center())
			if ground_target.shape == &"unit_lock" or not ground_target.highlight_filter.is_empty():
				ground_target.refresh_candidates(enemies, hero.team)
			return
		var camera := stage.camera
		var pixel := get_viewport().get_visible_rect().size * Stage.RETICLE_SCREEN
		ground_target.aim_from_ray(camera.project_ray_origin(pixel), camera.project_ray_normal(pixel),
			regiment.free_center())
		if ground_target.shape == &"unit_lock" or not ground_target.highlight_filter.is_empty():
			ground_target.refresh_candidates(enemies, hero.team)


func _confirm_ground_target() -> void:
	_update_camera(0.0)
	_update_ground_target()
	if ground_target.shape == &"unit_lock" and ground_target.locked_unit == null:
		hud.announce("需锁定敌方目标", clock, 1.0)
		return
	var slot := ground_target.skill_slot
	var target := ground_target.selection()
	ground_target.cancel()
	regiment.issue(slot, target)


func _default_pitch() -> float:
	return lerpf(Stage.PITCH, Stage.MOUNT_PITCH, camera_riding)


func _camera_pitch() -> float:
	return clampf(_default_pitch() + pitch_offset + AIM_VIEW_PITCH * _aim_ease(), CAM_PITCH_MIN, CAM_PITCH_MAX)


func _battle_camera_pitch() -> float:
	if replay == null:
		return _camera_pitch()
	return clampf(lerpf(Stage.PITCH, Stage.MOUNT_PITCH, replay.camera_riding) + pitch_offset,
		CAM_PITCH_MIN, CAM_PITCH_MAX)


func _aim_ease() -> float:
	return smoothstep(0.0, 1.0, aim_view)


func _look(relative: Vector2) -> void:
	yaw = wrapf(yaw + relative.x, -PI, PI)
	if not is_zero_approx(relative.y):
		var base := _default_pitch()
		pitch_offset = clampf(base + pitch_offset + rad_to_deg(relative.y), CAM_PITCH_MIN, CAM_PITCH_MAX) - base


func _zoom(steps: float) -> void:
	if not is_zero_approx(steps):
		var base := lerpf(CAMERA_DISTANCE, CAM_HORSE_DISTANCE, camera_riding)
		zoom_offset = clampf(base + zoom_offset + steps * ZOOM_STEP, lerpf(CAM_MIN, CAM_HORSE_MIN, camera_riding), lerpf(CAM_MAX, CAM_HORSE_MAX, camera_riding)) - base


func _update_camera(delta: float) -> void:
	var profile := 1.0 - exp(-delta * CAM_PROFILE_FILTER)
	camera_riding = lerpf(camera_riding, riding.camera_weight(), profile)
	camera_target = camera_target.lerp(hero.global_position + Vector3.UP * riding.jump_camera_height(), 1.0 - exp(-delta * CAM_ROOT_FILTER))
	aim_view = lerpf(aim_view, 1.0 if ground_target.active else 0.0, 1.0 - exp(-delta * AIM_VIEW_FILTER))
	if aim_view < 0.001 and not ground_target.active:
		aim_view = 0.0
	var base := lerpf(CAMERA_DISTANCE, CAM_HORSE_DISTANCE, camera_riding)
	camera_distance = lerpf(camera_distance, clampf(base + zoom_offset, lerpf(CAM_MIN, CAM_HORSE_MIN, camera_riding), lerpf(CAM_MAX, CAM_HORSE_MAX, camera_riding)) + AIM_VIEW_DISTANCE * _aim_ease(), profile)
	var jitter := Vector3(sin(raw_clock * 104.0), sin(raw_clock * 136.0 + 0.4), 0.0) * shake
	shake = move_toward(shake, 0.0, delta * 0.83)
	var root_screen_y := lerpf(Stage.FEET_SCREEN_Y, Stage.MOUNT_ROOT_SCREEN_Y, camera_riding)
	stage.follow(camera_target + jitter, camera_distance, yaw, _camera_pitch(), root_screen_y)


# 以同一读取入口处理真人、展示和合成键盘事件。
var aim_key_pressed := Input.is_physical_key_pressed


func _update_aim_steering(delta: float) -> void:
	if not ground_target.rotatable:
		return
	var a: bool = aim_key_pressed.call(KEY_A)
	var d: bool = aim_key_pressed.call(KEY_D)
	ground_target.steer(ground_target.take_steer_axis(a, d), delta)


func _process(delta: float) -> void:
	if not field_ready:
		return
	var benchmark_start := Time.get_ticks_usec() if regiment_benchmark else 0
	if regiment_replay:
		regiment_replay.capture_due(raw_clock)
	if control_replay:
		control_replay.present()
		return
	_update_camera(delta)
	_update_aim_steering(delta)
	_update_ground_target()
	regiment.present()
	if showcase:
		showcase.present(raw_clock)
	formation.draw_preview(raw_clock, hero.position, yaw, _camera_pitch())
	if is_instance_valid(regiment_fx) and not regiment_fx.is_queued_for_deletion():
		regiment_fx.present()
	if skill_combo_replay:
		skill_combo_replay.capture_due(self)
	if formation_replay:
		formation_replay.capture_due(self, raw_clock)
	if locomotion_replay:
		locomotion_replay.capture_due(self)
	if replay and not replay.output.is_empty() and not capturing:
		capturing = true
		_capture_moment.call_deferred()

	if regiment_benchmark:
		regiment_benchmark.add_script_time(benchmark_start)


func _physics_process(delta: float) -> void:
	if not field_ready:
		return
	var benchmark_start := Time.get_ticks_usec() if regiment_benchmark else 0
	raw_clock += delta
	physics_tick += 1
	ground_target.step(delta)
	var move := Vector3.ZERO
	var walk := false
	var sprint := false
	var guard := false
	if showcase:
		showcase.input(raw_clock)
	elif regiment_replay:
		move = regiment_replay.input(raw_clock)
	elif regiment_benchmark:
		move = regiment_benchmark.input(raw_clock)
	elif control_replay:
		move = control_replay.input(raw_clock)
		sprint = control_replay.sprinting
	elif mount_jump_replay:
		mount_jump_replay.input(self, raw_clock)
		move = mount_jump_replay.move
		sprint = mount_jump_replay.sprint
	elif skill_replay:
		skill_replay.input(self, raw_clock)
		move = skill_replay.move
		sprint = skill_replay.sprint
		guard = skill_replay.guard
	elif replay or locomotion_replay:
		var command := replay.input(raw_clock) if replay else locomotion_replay.input(raw_clock)
		_look(command.look)
		_zoom(command.wheel)
		if not is_zero_approx(command.wheel):
			mount_event("zoom_in" if command.wheel < 0.0 else "zoom_out")
		move = command.move
		walk = command.walk
		sprint = command.get("sprint", false)
		if replay:
			replay.camera_riding = lerpf(replay.camera_riding, riding.camera_weight(), 1.0 - exp(-delta * CAM_PROFILE_FILTER))
			replay.stage_combat(self, raw_clock)
		for button in ["b", "q", "attack", "jump", "roll"]:
			if command.get(button, false):
				requests[button] = true
				if button == "b":
					mount_event("b_input_%s" % Riding.State.keys()[riding.state].to_lower())
	elif formation_replay:
		move = formation_replay.input(self, raw_clock)
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		move = _movement()
		sprint = Input.is_physical_key_pressed(KEY_SHIFT)
		walk = Input.is_physical_key_pressed(KEY_CTRL)
		guard = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	guard = guard and not input_capture.right_held
	if hero.is_pinned():
		sprint = false
		walk = true
	_remember_actions(sprint and not guard and not move.is_zero_approx())
	if requests.get("b", false):
		riding.buffer_dismount()
	if hitstop > 0.000001:
		hitstop = maxf(0.0, hitstop - delta)
		skills.advance_hitstop(delta)
		riding.advance_hitstop(delta)
		requests.clear()
		return
	clock += delta
	var aim := stage.reticle_heading(yaw, _battle_camera_pitch())
	var order_start := Time.get_ticks_usec() if regiment_benchmark else 0
	formation.update_roster()
	if formation.unformed_request >= 0:
		var command := formation.unformed_request as Formation.State
		formation.unformed_request = -1
		if command == Formation.State.FREE:
			regiment.interrupt_skill(&"v")
		regiment.after_standing(regiment.set_unformed.bind(command))
	if formation.pending >= 0:
		var from_x := not formation.pending_direct
		var order := formation.take_order(hero.position, yaw, _commit_formation)
		if from_x:
			regiment.interrupt_skill(&"x")
		regiment.after_standing(order)
		hud._prompt()
	for key: String in requests:
		if key.begins_with("regiment_"):
			regiment.issue(int(key.get_slice("_", 1)))
	regiment.advance(delta)
	if order_start:
		regiment_benchmark.profile.add(RegimentProfile.Part.ORDERS, order_start)
	move = move.rotated(Vector3.UP, yaw)
	var previous_action := hero.action
	var previous_slash := hero_move.slash_age
	var previous_mounted_slash := riding.slash_index
	var previous_riding := riding.state
	var sprint_on_foot := riding.state == Riding.State.FOOT and not skills.locked() and sprint and not guard and not move.is_zero_approx()
	hero_move.tick(delta, sprint_on_foot)
	_try_foot_buffer(aim)
	if _recovering() and hero.can_move():
		var cancel_input: bool = guard or requests.get("jump", false)
		if (cancel_input and _can_cancel(ACTION_CANCEL_DELAY)) or (not move.is_zero_approx() and _can_cancel(MOVE_CANCEL_DELAY)):
			_leave_recovery()
	var cast_velocity := skills.advance(delta, aim)
	var desired := move * hero_move.speed(walk)
	var entering_velocity := desired
	if riding.state != Riding.State.FOOT or hero.action in [Unit.Action.WALK, Unit.Action.RUN]:
		entering_velocity = ground_velocity
	var velocity := riding.advance(delta, move, entering_velocity, aim, walk, requests.get("b", false),
		buffered_action == "q", buffered_action == "attack", sprint, buffered_action == "jump")
	if riding.accepted_input:
		buffered_action = ""
	if riding.state == Riding.State.FOOT:
		velocity = cast_velocity if skills.locked() else _foot_intent(move, aim, guard, desired, walk, delta)
	if (hero.action != previous_action and hero.action in [Unit.Action.ATTACK, Unit.Action.SKILL]) \
		or (previous_slash < 0.0 and hero_move.slash_age >= 0.0) \
		or (previous_mounted_slash < 0 and riding.slash_index >= 0) \
		or (previous_riding not in [Riding.State.WINDUP, Riding.State.AIR] and riding.state in [Riding.State.WINDUP, Riding.State.AIR]):
		_commander_guard()
	requests.clear()
	active.clear()
	motion_indices.clear()
	motion_cells.clear()
	motion_positions.resize(0)
	for unit in units:
		if unit.health > 0:
			motion_indices[unit] = active.size()
			var position := unit.position
			_add_motion_index(_motion_cell(position), active.size())
			active.append(unit)
			motion_positions.append(position)
	motion_cache_active = true
	var hazard_previous := motion_positions.duplicate() if melee_feedback_enabled else PackedVector3Array()
	hero.sprinting = riding.sprinting
	var hero_before_move := hero.position
	_move_unit(hero, velocity, delta)
	var hero_travel := hero.position - hero_before_move
	hero_travel.y = 0.0
	follow_speed = hero_travel.length() / delta
	formation.follow_at = hero.position
	formation.follow_basis = hero.basis
	if riding.charging():
		_charge_lane()
	engaged_targets.clear()
	for unit in active:
		if unit.action == Unit.Action.ATTACK and unit.ai_target != null:
			var target := unit.ai_target
			engaged_targets[target] = int(engaged_targets.get(target, 0)) + 1
	ready_enemy_list.clear()
	enemy_locations.resize(0)
	for enemy in enemies:
		if enemy.health > 0:
			ready_enemy_list.append(enemy)
			enemy_locations.append(enemy.position)
	if melee_feedback_enabled:
		hazard_sources = get_tree().get_nodes_in_group(&"projectiles").filter(
			func(source: Node) -> bool: return is_ancestor_of(source) and not source.hazards.active_zones.is_empty())
	regiment.prepare_units()
	for ally in allies:
		_ai_step(ally, enemies, delta)
	ready_allies.clear()
	ally_locations.resize(0)
	for ally in allies:
		if ally.health > 0:
			ready_allies.append(ally)
			ally_locations.append(ally.position)
	for enemy in enemies:
		_ai_step(enemy, allies, delta)
	motion_cache_active = false
	var separate_start := Time.get_ticks_usec() if regiment_benchmark else 0
	_separate()
	if separate_start:
		regiment_benchmark.profile.add(RegimentProfile.Part.SEPARATION, separate_start)
	regiment.complete_step()
	formation.update_arrival()
	regiment.step_projectiles(delta, clock, active)
	for source: Node in hazard_sources:
		if not regiment.owns_ground_hazards(source):
			source.hazards.step(clock, active, hazard_previous, area_damage_factor)
	regiment_fx.step(delta)
	combat_fx.step(delta)
	if formation_replay:
		formation_replay.observe(self, raw_clock)
	ground_velocity = (hero.position - prior_position) / delta
	if riding.state == Riding.State.FOOT:
		ground_velocity.y = 0.0
	hero.distance_moved += hero.position.distance_to(prior_position)
	prior_position = hero.position
	var previous_combo := hero.combo
	hero.advance(delta, minf(ground_velocity.length(), Riding.RUN_SPEED))
	skills.finish_step(delta, yaw, aim)
	if hero.action == Unit.Action.ATTACK and hero.combo != previous_combo:
		hero.rotation.y = atan2(foot_attack_heading.x, foot_attack_heading.z)
		hero.pose(0.0, 0.0)
		_commander_guard()
	if hero.strike:
		mount_event("foot_combo_%d" % (hero.combo + 1))
		_strike(hero, enemies)
		# Resolve a buffered skill only after this frame's basic attack deals damage.
		if skills.ready(buffered_action) and _try_foot_buffer(aim):
			hero.pose(0.0, 0.0)
			_commander_guard()
	if hero_move.slash_strike:
		hero_move.slash_impact_at = raw_clock
		var hits := hero_move.strike(enemies)
		if not hits.is_empty():
			shake = maxf(shake, 0.045)
		if locomotion_replay:
			locomotion_replay.on_slash(self, hits)
	for ally in allies:
		if ally.strike:
			regiment.strike(ally)
		if melee_feedback_enabled:
			regiment.melee_release(ally)
	for enemy in enemies:
		if enemy.strike:
			if enemy.ai_target == hero:
				_strike(enemy, [hero])
			else:
				_strike(enemy, allies)
	if melee_feedback_enabled:
		regiment.melee_flush_reactions()
	var mounted_combo := riding.slash_index
	riding.finish_step(delta)
	if _try_foot_buffer(aim):
		hero.pose(0.0, 0.0)
		if skills.locked() or hero.action == Unit.Action.ATTACK or hero_move.slash_age >= 0.0:
			_commander_guard()
	elif not buffered_action.is_empty() and riding.try_mounted_input(buffered_action == "q", buffered_action == "attack", aim, buffered_action == "jump"):
		buffered_action = ""
		_commander_guard()
	if mounted_combo == 0 and riding.slash_index == 1:
		_commander_guard()
	if replay:
		if riding.airborne() and hero.flash > 0.0:
			mount_event("air_flash")
		_replay_progress()
	# Regiment mounts publish slash events for their presentation layer.
	var trace_sources := units
	if regiment_definition.has("mount"):
		trace_sources = []
		for unit in units:
			if unit.mount == null:
				trace_sources.append(unit)
	trails.update_trails(trace_sources, clock)
	hero_move.update_effects(delta)
	player_ring.position = hero.position + Vector3.UP * 0.016
	if hero_move.jump == HeroMove.Jump.AIR:
		player_ring.position.y = 0.016
	boss_ring.position = boss.position + Vector3.UP * 0.017
	player_ring.visible = hero.health > 0
	boss_ring.visible = boss.health > 0
	var remaining := enemies.filter(func(enemy: Unit) -> bool: return enemy.health > 0).size()
	hud.refresh(hero.health, hero.max_health, remaining, clock, riding.state == Riding.State.RIDING)
	hud.skills_status(clock, skills.cooldowns, riding.state != Riding.State.FOOT, riding.q_cooldown, Riding.Q_COOLDOWN, skills.aura > 0.0)
	hud.mount_status(riding.stamina, riding.sprinting, riding.b_cooldown)
	hud.guard_status(hero.guard_value, hero.guard_max)
	_regiment_status()
	if hero.health <= 0:
		hud.announce("YOU FELL  /  R TO RESTART", clock)
	elif remaining == 0 and not control_replay and not mount_jump_replay and not regiment_replay:
		hud.announce("FIELD CLEAR  /  R TO RESTART", clock)
	if regiment_replay:
		regiment_replay.observe(raw_clock)
		if regiment_replay.complete:
			if not regiment_replay.failure.is_empty():
				_fail(regiment_replay.failure)
			else:
				get_tree().quit.call_deferred(0)
	if locomotion_replay:
		locomotion_replay.observe(self, delta)
	if mount_jump_replay and not mount_jump_replay.complete:
		mount_jump_replay.observe(self, raw_clock)
		if mount_jump_replay.complete:
			if not mount_jump_replay.failure.is_empty():
				_fail(mount_jump_replay.failure)
			else:
				get_tree().quit.call_deferred(0)
	if skill_replay and not skill_replay.complete:
		skill_replay.finish_if_due(self)
		if skill_replay.complete and (options.has("skills-showcase") or skill_combo_replay != null):
			if not skill_replay.failure.is_empty():
				_fail(skill_replay.failure)
			else:
				print(skill_replay.validation_line())
				print(skill_replay.reactions_line())
				get_tree().quit.call_deferred(0)

	if regiment_benchmark:
		regiment_benchmark.add_script_time(benchmark_start)


func _regiment_status() -> void:
	var command := regiment.command_state()
	var command_name: String = "Follow" if command == Formation.State.FOLLOW else (
		"Free Attack" if command == Formation.State.FREE else "Formation " + Formation.SHAPE_LABELS[formation.shape])
	hud.regiment_status(formation.living_count, allies.size(),
		"%s    X  %s" % [command_name, Formation.SHAPE_LABELS[formation.x_shape]],
		regiment, ground_target.active, ground_target.shape, ground_target.rotatable,
		ground_target.rotation_speed, ground_target.highlight_label, ground_target.highlighted.size(),
		is_instance_valid(ground_target.locked_unit), ground_target.chain_preview.size())


func area_damage_factor(target: Unit) -> float:
	return formation.area_damage_multiplier if formation.assigned.has(target) else 1.0


func _commit_formation(kind: Formation.Shape, point: Vector3, forward: Vector3, advanced: bool, cycled: bool) -> void:
	formation.was_advanced = advanced
	formation.order(kind, point, forward, raw_clock)
	if cycled:
		hud.announce("FORMATION  /  " + Formation.SHAPE_LABELS[kind].to_upper(), clock, 1.20)


func _remember_actions(sprint: bool) -> void:
	for button: String in requests:
		var mounted_jump := button == "jump" and riding.state == Riding.State.RIDING \
			and riding.stamina >= Riding.MountJump.COST
		if (button in BUFFERED_ACTIONS or mounted_jump) and requests[button]:
			buffered_action = button
			buffered_until = raw_clock + ACTION_BUFFER
			buffered_sprint = sprint
	if raw_clock > buffered_until + 0.000001:
		buffered_action = ""


func _recovering() -> bool:
	return skills.locked() or hero_move.slash_age >= 0.0 or riding.state == Riding.State.RECOVERY


func _can_cancel(delay: float) -> bool:
	return skills.can_cancel(delay) or hero_move.can_cancel_slash(raw_clock, delay) or riding.can_cancel_leap(raw_clock, delay)


func _leave_recovery() -> void:
	if skills.locked():
		skills.finish_cast()
	elif hero_move.slash_age >= 0.0:
		hero_move.finish_slash()
	else:
		riding.finish_leap_recovery()


func _try_foot_buffer(aim: Vector3) -> bool:
	if buffered_action.is_empty() or riding.state not in [Riding.State.FOOT, Riding.State.RECOVERY]:
		return false
	var recovering := _recovering()
	if recovering and (not hero.can_move() or not _can_cancel(ACTION_CANCEL_DELAY)):
		return false
	var button := buffered_action
	if button == "jump":
		buffered_action = ""
		return false
	match button:
		"q", "e", "t":
			if not skills.ready(button) or (not recovering and not hero.can_act() and not hero.attack_has_released()):
				return false
			if recovering:
				_leave_recovery()
			if not skills.request(button):
				return false
		"roll":
			if not recovering and not hero.can_roll():
				return false
			if recovering:
				_leave_recovery()
			hero.rotation.y = atan2(aim.x, aim.z)
			hero.begin_roll(aim)
			mount_event("foot_roll")
			hud.announce("ROLL", clock, 0.42)
		"attack":
			if not recovering and not hero.can_request_attack():
				return false
			var sprint_slash := buffered_sprint and (recovering or hero.can_act())
			if sprint_slash and hero_move.slash_cooldown > 0.000001:
				return false
			if recovering:
				_leave_recovery()
			if sprint_slash:
				hero.exit_knockback_for_attack()
				hero_move.begin_slash(aim)
			else:
				foot_attack_heading = aim
				if hero.can_act():
					hero.face_direction(aim, 1.0)
				hero.request_attack()
	buffered_action = ""
	return true


func _foot_intent(move: Vector3, aim: Vector3, guard: bool, velocity: Vector3, walk: bool, delta: float) -> Vector3:
	if hero.foot_action_locked:
		return hero_move.advance(delta, move, aim, walk)
	hero.guard_pressed = guard
	if not guard and requests.get("jump", false) and hero.can_act() and hero.can_move():
		var takeoff := ground_velocity if ground_velocity.dot(velocity) > 0.0 else velocity
		hero_move.begin_jump(takeoff.limit_length(HeroMove.SPRINT_SPEED))
		return hero_move.advance(delta, move, aim, walk)
	match hero.action:
		Unit.Action.ATTACK:
			var phase := hero.elapsed / hero.attack_duration()
			return hero.basis.z * (1.35 if phase > 0.26 and phase < 0.49 else 0.0)
		Unit.Action.ROLL:
			var phase := hero.elapsed / Unit.ROLL_DURATION
			return hero.roll_dir * (3.75 + 3.65 * sin(PI * phase))
		Unit.Action.DEATH:
			return Vector3.ZERO
		_:
			if not hero.can_move():
				if guard and hero.knockback_can_attack():
					hero.face_direction(aim, delta)
				return Vector3.ZERO
			hero.face_direction(aim if guard else move, get_physics_process_delta_time())
			return velocity * (0.36 if guard else 1.0)


func _movement() -> Vector3:
	var x := int(aim_key_pressed.call(KEY_D)) - int(aim_key_pressed.call(KEY_A))
	var z := int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W))
	var rotate_aim := ground_target.rotatable
	return Vector3(0 if rotate_aim or formation.is_holding() or formation.is_advanced(raw_clock) else x, 0.0, z).normalized()


func _commander_guard() -> void:
	if clock >= boss.ai_ready_at:
		boss.try_commander_guard(hero.position)


func _ai_step(unit: Unit, adversaries: Array[Unit], delta: float) -> void:
	if regiment_replay and regiment_replay.runner_moving and regiment_replay.runner == unit:
		_move_unit(unit, -regiment_replay.runner_face * 3.5, delta)
		unit.advance(delta, 3.5 if unit.can_move() else 0.0)
		return
	if unit.team > 0:
		regiment.step_unit(unit, delta)
		return
	var velocity := Vector3.ZERO
	if unit.can_act() and not unit.guard_pressed and clock >= unit.ai_ready_at:
		unit.ai_delay -= delta
		var under_orders := formation.assigned.has(unit)
		var target := formation.target_for(unit, adversaries) if under_orders else _pick_target(unit)
		unit.ai_target = target
		if target:
			var mounted_target := target == hero and riding.has_capsule()
			var toward := _body_offset(target, unit.position)
			var edge := toward.length()
			var direction := toward / maxf(edge, 0.001)
			var reach: float = unit.ai.reach
			var standby := reach - 0.10
			if mounted_target:
				standby = unit.ai.mounted_stop
				reach = standby + 0.13
			var engaged := int(engaged_targets.get(target, 0))
			unit.face_direction(direction, delta, 13.0)
			if edge <= reach and unit.ai_delay <= 0.0 and engaged < MAX_ATTACKERS:
				unit.request_attack()
				engaged_targets[target] = engaged + 1
				var delay: float = unit.ai.delay
				unit.ai_delay = delay + fposmod(unit.clock, 0.47)
			else:
				var approach := clampf((edge - standby) * 2.6, -0.56, 1.0)
				var chase_speed := AI_CHASE_SPEED if edge > 3.3 else float(unit.ai.chase)
				velocity = direction * approach * chase_speed
		elif under_orders:
			velocity = formation.slot_velocity(unit, AI_CHASE_SPEED, delta)
		elif unit.team > 0 and hero.health > 0:
			var follow := hero.position + hero.basis * unit.formation
			var offset := follow - unit.position
			unit.face_direction(offset, delta, 9.0)
			velocity = offset.limit_length(1.13) * 2.73
	if not unit.can_move() and unit.control_state != CombatControl.State.NONE:
		velocity = Vector3.ZERO
	_move_unit(unit, velocity, delta)
	unit.advance(delta, unit.move_speed if unit.is_pinned() or unit.statuses.has(&"slowed") else velocity.length())


func _pick_target(unit: Unit) -> Unit:
	if replay and unit in replay.rider_threats and hero.health > 0:
		return hero
	var target: Unit
	var origin := unit.position
	var best := CHASE_RANGE * CHASE_RANGE if unit.team < 0 else 16.0
	if unit.team < 0 and hero.health > 0 and (not replay or replay.rider_is_exposed(raw_clock)):
		var square := origin.distance_squared_to(hero.position)
		if square < best:
			var weighted := sqrt(square) + float(engaged_targets.get(hero, 0)) * 0.45
			best = weighted * weighted
			target = hero
	var candidates := ready_allies if unit.team < 0 else ready_enemy_list
	var locations := ally_locations if unit.team < 0 else enemy_locations
	for i in locations.size():
		var square := origin.distance_squared_to(locations[i])
		if square < best:
			best = square
			target = candidates[i]
	return target


func _interrupt_pinned_sprint(target: Unit) -> void:
	if target == hero:
		ground_velocity = ground_velocity.limit_length(Unit.WALK_SPEED)
		riding.sprinting = false
		riding.speed = minf(riding.speed, Riding.WALK_SPEED)
		riding.jump.speed = minf(riding.jump.speed, Riding.WALK_SPEED)


func _move_unit(unit: Unit, velocity: Vector3, delta: float) -> void:
	if unit.is_pinned() or unit.statuses.has(&"slowed"):
		velocity = unit.status_velocity(velocity)
	unit.move_speed = Vector2(velocity.x, velocity.z).length()
	var move_start := Time.get_ticks_usec() if regiment_benchmark else 0
	if unit == hero and hero_move.jump != HeroMove.Jump.GROUND:
		unit.recoil.y = 0.0
	var movement := (velocity + unit.recoil) * delta + unit.take_control_step(delta)
	var origin := unit.position
	var is_hero := unit == hero
	var mounted := riding.has_capsule()
	var hero_airborne := riding.clears_units() or hero_move.above_obstacles()
	if unit.health > 0 and unit.impact_time <= 0.0 and unit.clock >= unit.ram_rehit_at - Riding.CHARGE_REHIT + 0.23 \
			and not movement.is_zero_approx() and not (is_hero and (mounted or hero_airborne)):
		var tight_slots := unit.tight_formation and formation.assigned.has(unit)
		var foot_air := hero_move.jump == HeroMove.Jump.AIR
		const RADIUS := UNIT_RADIUS * 2.0 + 0.28
		var hero_index: int = motion_indices.get(hero, -1) if motion_cache_active else active.find(hero)
		var candidates := _motion_candidates(origin, hero_index if mounted else -1)
		for i in candidates:
			var other_hero := i == hero_index
			var apart := origin - (motion_positions[i] if motion_cache_active else active[i].position)
			if other_hero and mounted:
				apart = origin - _capsule_point(origin)
			if foot_air and (is_hero or other_hero):
				apart.y = 0.0
			var squared := apart.length_squared()
			if squared >= RADIUS * RADIUS or squared <= 0.000001:
				continue
			var other := active[i]
			if other == unit or other.health <= 0:
				continue
			if tight_slots and other.tight_formation:
				continue
			# 武将与己方兵团互不碰撞（步战、骑乘、跟随、列阵都一样）。
			if (other_hero and (hero_airborne or unit.team > 0)) \
					or (is_hero and other.team > 0) or regiment.advance_clearance(unit, other):
				continue
			var contact := contact_distance(unit, other)
			var soft := contact + 0.28
			if squared >= soft * soft:
				continue
			var distance := sqrt(squared)
			var normal := apart / distance
			var inward := movement.dot(normal)
			if inward < 0.0:
				movement -= normal * inward * (1.0 - smoothstep(contact - 0.15, soft, distance)) * 0.80
	if move_start:
		regiment_benchmark.profile.add(RegimentProfile.Part.MOVEMENT, move_start)
	if unit.team < 0 and regiment.intercepts_movement():
		var repel_start := Time.get_ticks_usec() if regiment_benchmark else 0
		movement = regiment.intercept(unit, movement, delta)
		if repel_start:
			regiment_benchmark.profile.add(RegimentProfile.Part.REPEL, repel_start)
	move_start = Time.get_ticks_usec() if regiment_benchmark else 0
	if not movement.is_zero_approx():
		unit.position = origin + movement
	_contain(unit)
	if motion_cache_active and motion_indices.has(unit):
		var index: int = motion_indices[unit]
		var position := unit.position
		if position != origin:
			var from_cell := _motion_cell(origin)
			var to_cell := _motion_cell(position)
			if from_cell != to_cell:
				motion_cells[from_cell].erase(index)
				_add_motion_index(to_cell, index)
			motion_positions[index] = position
	unit.recoil = unit.recoil.move_toward(Vector3.ZERO, delta * 11.0)
	if move_start:
		regiment_benchmark.profile.add(RegimentProfile.Part.MOVEMENT, move_start)


static func _motion_cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / MOTION_CELL_SIZE), floori(at.z / MOTION_CELL_SIZE))


func _add_motion_index(cell: Vector2i, index: int) -> void:
	if not motion_cells.has(cell):
		motion_cells[cell] = []
	motion_cells[cell].append(index)


func _motion_candidates(at: Vector3, mounted_index: int) -> Array[int]:
	var result: Array[int] = []
	if not motion_cache_active:
		result.assign(range(active.size()))
		return result
	var cell := _motion_cell(at)
	for z in range(-1, 2):
		for x in range(-1, 2):
			var neighbour := cell + Vector2i(x, z)
			if motion_cells.has(neighbour):
				result.append_array(motion_cells[neighbour])
	if mounted_index >= 0 and not result.has(mounted_index):
		result.append(mounted_index)
	# Preserve the stable order of the original collision solver.
	result.sort()
	return result


func _contain(unit: Unit) -> void:
	if unit.health <= 0:
		return
	var is_hero := unit == hero
	var mounted := is_hero and riding.has_capsule()
	var origin := unit.position
	var core := origin
	var axis := hero.basis.z if mounted else Vector3.ZERO
	var body_mount := unit.mount as Horse
	if body_mount:
		axis = unit.basis.z
	var radius := body_mount.capsule_radius if body_mount else (Horse.CAPSULE_RADIUS if mounted else UNIT_RADIUS)
	var front := body_mount.capsule_front if body_mount else Horse.CAPSULE_FRONT
	var back := body_mount.capsule_back if body_mount else Horse.CAPSULE_BACK
	var extent := (axis * front).abs() + Vector3.ONE * radius if mounted or body_mount else Vector3.ONE * radius
	core.x = clampf(core.x, -Stage.FIELD_LIMIT + extent.x, Stage.FIELD_LIMIT - extent.x)
	core.z = clampf(core.z, -Stage.FIELD_LIMIT + extent.z, Stage.FIELD_LIMIT - extent.z)
	if not (is_hero and (riding.airborne() or hero_move.above_obstacles())):
		var clearance := Stage.ROCK_RADIUS + radius
		var foot_air := is_hero and hero_move.jump == HeroMove.Jump.AIR
		var rock_reach := (front + clearance) ** 2 if body_mount else 3.2
		for rock in stage.obstacles:
			if core.distance_squared_to(rock) > rock_reach:
				continue
			var near := _capsule_center(rock, core, axis, front, back) if mounted or body_mount else core
			var apart := near - rock
			if foot_air:
				apart.y = 0.0
			var squared := apart.length_squared()
			if squared < clearance * clearance:
				var length := sqrt(squared)
				core += (apart / length if length > 0.001 else Vector3.RIGHT) * (clearance - length)
	if core != origin:
		unit.position = core


func contact_distance(a: Unit, b: Unit) -> float:
	return ALLY_SPACING if a.team > 0 and b.team > 0 and a != hero and b != hero else UNIT_RADIUS * 2.0


func _capsule_point(point: Vector3) -> Vector3:
	return _capsule_center(point, hero.position, hero.basis.z)


static func _capsule_center(point: Vector3, center: Vector3, axis: Vector3, front := Horse.CAPSULE_FRONT, back := Horse.CAPSULE_BACK) -> Vector3:
	var offset := clampf((point - center).dot(axis), -back, front)
	return center + axis * offset


func mount_horse_coast(at: Vector3, facing: Vector3) -> Vector3:
	var extent := (facing * Horse.CAPSULE_FRONT).abs() + Vector3.ONE * Horse.CAPSULE_RADIUS
	at.x = clampf(at.x, -Stage.FIELD_LIMIT + extent.x, Stage.FIELD_LIMIT - extent.x)
	at.z = clampf(at.z, -Stage.FIELD_LIMIT + extent.z, Stage.FIELD_LIMIT - extent.z)
	for rock in stage.obstacles:
		if at.distance_squared_to(rock) > 3.2:
			continue
		var apart := _capsule_center(rock, at, facing) - rock
		var clearance := Horse.CAPSULE_RADIUS + Stage.ROCK_RADIUS
		if apart.length_squared() < clearance * clearance:
			var d := apart.length()
			at += (apart / d if d > 0.001 else Vector3.RIGHT) * (clearance - d)
	for unit in active:
		if unit == hero or unit.health <= 0 or unit.position.distance_squared_to(at) > 2.76:
			continue
		var apart := unit.position - _capsule_center(unit.position, at, facing)
		var clearance := Horse.CAPSULE_RADIUS + UNIT_RADIUS
		if apart.length_squared() < clearance * clearance:
			var d := apart.length()
			var correction := (apart / d if d > 0.001 else Vector3.RIGHT) * (clearance - d)
			unit.position += correction * 0.65
			at -= correction * 0.35
	return at


func _body_offset(target: Unit, from: Vector3) -> Vector3:
	return (_capsule_point(from) if target == hero and riding.has_capsule() else target.position) - from


func _charge_lane() -> void:
	var forward := hero.basis.z
	var across := hero.basis.x
	var cone := tan(CHARGE_HALF_ANGLE)
	for enemy in enemies:
		var offset := enemy.position - hero.position
		var depth := offset.dot(forward)
		if depth <= 0.0 or depth > CHARGE_LOOKAHEAD:
			continue
		var lateral := offset.dot(across)
		if absf(lateral) <= depth * cone:
			var side := signf(lateral) if absf(lateral) > 0.025 else (1.0 if riding.charge_count % 2 == 0 else -1.0)
			riding.ram(enemy, side)


func _separate() -> void:
	var count := active.size()
	var positions := PackedVector3Array()
	var dirty := PackedByteArray()
	var assigned := PackedByteArray()
	var landings := PackedByteArray()
	if melee_feedback_enabled:
		landings.resize(count)
	positions.resize(count)
	dirty.resize(count)
	assigned.resize(count)
	for i in count:
		positions[i] = active[i].position
		assigned[i] = int(formation.assigned.has(active[i]))
		if melee_feedback_enabled:
			landings[i] = int(regiment.anchors_contact(active[i]))
	var hero_airborne := riding.clears_units() or hero_move.above_obstacles()
	var hero_mounted := riding.has_capsule()
	var hero_foot_air := hero_move.jump == HeroMove.Jump.AIR
	var horse_charging := riding.charging()
	var in_ring := formation.state != Formation.State.FOLLOW and formation.shape == Formation.Shape.RING
	var in_line := formation.state != Formation.State.FOLLOW and formation.shape == Formation.Shape.LINE
	var ordered := regiment.locks_slots()
	var horse_forward := hero.basis.z if hero_mounted else Vector3.ZERO
	for pass_index in 4:
		var touched := false
		for i in count:
			var a := active[i]
			var is_hero := a == hero
			if is_hero and hero_airborne:
				continue
			var origin := positions[i]
			var capsule := is_hero and hero_mounted
			var flat := is_hero and hero_foot_air
			var a_ordered := ordered and assigned[i] != 0
			var max_radius := MOUNT_GUARD_STANDOFF - 0.04 if capsule else UNIT_RADIUS * 2.0
			var max_squared := max_radius * max_radius
			for j in range(i + 1, count):
				var b_at := positions[j]
				if not capsule and absf(b_at.x - origin.x) >= max_radius:
					continue
				var center := _capsule_center(b_at, origin, horse_forward) if capsule else origin
				var apart := b_at - center
				if flat:
					apart.y = 0.0
				var squared := apart.length_squared()
				if squared >= max_squared:
					continue
				var b := active[j]
				var minimum := max_radius if capsule else contact_distance(a, b)
				var yielding := false
				if capsule:
					yielding = horse_charging and b.clock < b.ram_rehit_at - Riding.CHARGE_REHIT + 0.30
					if yielding or b.team >= 0:
						minimum = UNIT_RADIUS + Horse.CAPSULE_RADIUS
				elif (in_ring or in_line) and a.tight_formation and b.tight_formation:
					minimum = minf(minimum, 0.79 if in_ring else 0.74)
				if squared >= minimum * minimum or (is_hero and b.team > 0) or (b == hero and a.team > 0) \
						or regiment.advance_clearance(a, b):
					continue
				var b_ordered := ordered and assigned[j] != 0
				var a_landing := melee_feedback_enabled and landings[i] != 0 and _ordinary_contact(b, apart)
				var b_landing := melee_feedback_enabled and landings[j] != 0 and _ordinary_contact(a, -apart)
				var distance := sqrt(squared)
				var axis := apart / distance if distance > 0.001 else Vector3.RIGHT
				var correction := axis * (minimum - distance + 0.001)
				var share := (0.10 if yielding else 0.58) if capsule else 0.5
				if is_hero and skills.locked():
					share = 0.0
				if (a_ordered or a_landing or (a.spear_at_slot and b.team < 0)) and not b_ordered and a.can_move():
					share = 0.0
				elif (b_ordered or b_landing or (b.spear_at_slot and a.team < 0)) and not a_ordered and b.can_move():
					share = 1.0
				origin -= correction * share
				positions[j] = b_at + correction * (1.0 - share)
				dirty[i] = 1
				dirty[j] = 1
				touched = true
			positions[i] = origin
		if not touched:
			break
		for i in count:
			if not dirty[i]:
				continue
			var unit := active[i]
			if positions[i] != unit.position:
				unit.position = positions[i]
				_contain(unit)
				positions[i] = unit.position
			dirty[i] = 0


func _ordinary_contact(unit: Unit, away: Vector3) -> bool:
	return unit.team < 0 and is_finite(unit.ai_ready_at) and not unit.mounted_pose and unit.mount == null \
		and not bool(unit.profile.get("roll_solid", false)) \
		and not unit.brace_faces(-away, away, 0.7660444)


func _strike(attacker: Unit, targets: Array, line_attack: RegimentBehavior = null) -> void:
	var is_player := attacker == hero
	var reach := (1.70 if attacker.combo == 2 else 1.45) if is_player else float(attacker.ai.strike_reach)
	var hit := CombatControl.State.STAGGER_WEAK
	if is_player:
		hit = CombatControl.State.STAGGER_HEAVY if attacker.combo == 2 else CombatControl.State.STAGGER
	elif attacker.profile.get("heavy_attack", false):
		attacker.commander_attack_count += 1
		hit = CombatControl.State.KNOCKBACK if attacker.commander_attack_count % 3 == 0 else CombatControl.State.STAGGER_HEAVY
	for target: Unit in targets:
		if target.health == 0 or (target == hero and riding.airborne() and riding.rider_height > 0.70):
			continue
		var displacement := _body_offset(target, attacker.position)
		var length := displacement.length()
		var direction := displacement / maxf(length, 0.001)
		if line_attack:
			if not line_attack.in_thrust_range(attacker, target):
				continue
		elif length > reach or direction.dot(attacker.basis.z) < (-0.15 if is_player else 0.06):
			continue
		var amount: int = [18, 22, 36][attacker.combo] if is_player else (int(line_attack.attack.damage) if line_attack else (ALLY_DAMAGE if attacker.team > 0 else int(attacker.ai.damage)))
		if is_player:
			amount = skills.attack_damage(amount)
		if attacker.team < 0 and target.team > 0 and target != hero:
			amount = attacker.ai.ally_damage
		var on_horse := target == hero and riding.can_be_unhorsed()
		var heavy := on_horse and bool(attacker.profile.get("heavy_attack", false))
		var result: int
		if melee_feedback_enabled:
			var data: Dictionary = line_attack.attack if line_attack else attacker.ai
			if line_attack:
				hit = int(data.get("control", hit)) as CombatControl.State
			var context := {"damage_tag": data.get("damage_tag", &""), "origin": &"basic"}
			for field: String in ["melee_guard_cost", "melee_guard_recovery_delay"]:
				if data.has(field):
					context[field] = data[field]
			result = melee_contact(attacker, target, amount, direction, hit, context, -1.0, 2.0, heavy)
		else:
			result = target.damage(amount, direction, hit, 2.0, CombatControl.STUN_DEFAULT, heavy)
		if regiment_benchmark:
			regiment_benchmark.hit(result)
		if result < 0 and target == hero:
			hud.announce("BLOCK", clock)
		elif result > 0:
			if target == hero:
				shake = maxf(shake, 0.085 if heavy else 0.027)
			if on_horse and target.health == 0:
				riding.unhorse(direction)
			if is_player:
				mount_event("foot_hit")
			elif target != hero:
				mount_event("ally_hit" if attacker.team > 0 else "red_hits_ally")


func melee_contact(attacker: Unit, defender: Unit, amount: int, direction: Vector3,
		hit: CombatControl.State, context: Dictionary, push := 0.0, distance := 0.0, heavy := false) -> int:
	var guard_before := defender.guard_value
	var hp_before := defender.health
	context.source = attacker
	context.control = hit
	var result := defender.damage(amount, direction, hit, distance, CombatControl.STUN_DEFAULT, heavy,
		push, Vector3.ZERO, context)
	if result != 0:
		var kind: StringName = &"hit"
		if result < 0:
			kind = &"break" if guard_before > 0.0 and defender.guard_value <= 0.0 else &"block"
		record_melee_event(kind, attacker, defender, direction, guard_before,
			hp_before - defender.health, context)
	return result


func record_melee_event(kind: StringName, attacker: Unit, defender: Unit, direction: Vector3,
		guard_before: float, hp_loss: int, context: Dictionary) -> Dictionary:
	melee_event_seq += 1
	melee_event_counts[kind] = int(melee_event_counts.get(kind, 0)) + 1
	var blocked := kind in [&"block", &"break"]
	var contact_position := defender.position + Vector3.UP * 0.62 - direction * 0.28
	if kind != &"hit" and defender.shield:
		contact_position = defender.shield.global_position - direction * 0.10
	var event := {"seq": melee_event_seq, "frame": physics_tick, "time": clock, "kind": kind,
		"attacker": attacker, "defender": defender, "position": contact_position, "direction": direction,
		"guard_before": guard_before, "guard_after": defender.guard_value, "hp_loss": hp_loss,
		"blocked": blocked, "cast_id": context.get("cast_id", 0), "origin": context.get("origin", &""),
		"status_seq": context.get("status_seq", 0), "heavy": context.get("heavy", false)}
	if melee_events.size() == MELEE_EVENT_CAPACITY:
		melee_events.pop_front()
	melee_events.append(event)
	if blocked or kind == &"parry":
		defender.react_to_melee_contact(event)
	return event


func show_fire_interrupt() -> void:
	if clock >= fire_interrupt_notice_at + 1.0:
		hud.announce("畏火断势", clock)
		fire_interrupt_notice_at = clock


func mount_slash(side: float, radius: float, cutoff: float, amount: int) -> void:
	var limit := cos(deg_to_rad(cutoff))
	for enemy in enemies:
		var offset := enemy.position - hero.position
		var direction := offset.normalized()
		if enemy.health > 0 and offset.length_squared() <= radius * radius and absf(hero.basis.z.dot(direction)) <= limit and direction.dot(hero.basis.x) * side > 0.0:
			if enemy.damage(amount, direction, CombatControl.State.STAGGER) > 0:
				mount_event("left_hit" if side > 0.0 else "right_hit")


func mount_impact(at: Vector3, forward: Vector3, radius: float, amount: int) -> int:
	var hits := 0
	for enemy in enemies:
		var offset := enemy.position - at
		if enemy.health > 0 and offset.length_squared() <= radius * radius:
			var direction := offset.normalized() if offset.length_squared() > 0.01 else forward
			if enemy.damage(amount, direction, CombatControl.State.KNOCKDOWN, 1.43) > 0:
				hits += 1
				mount_event("q_hit")
	hud.announce("LEAP SLASH   /   %d HIT" % hits, clock, 0.82)
	return hits


func start_hitstop(duration: float) -> void:
	hitstop = duration
	shake = 0.155
	mount_event("hitstop")


func _ring(radius: float, color: Color) -> MeshInstance3D:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius
	torus.outer_radius = radius + 0.029
	torus.rings = 32
	torus.ring_segments = 5
	ring.mesh = torus
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.albedo_color = color
	ring.material_override = ink
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	return ring


func mount_event(key: String) -> void:
	if mount_jump_replay:
		mount_jump_replay.event(key, raw_clock, riding)
	if replay:
		replay.event(key, raw_clock, hero.position, riding.stamina)
		if key == "charge" and raw_clock > 5.25 and not recorded.has("charge_frame"):
			recorded.charge_frame = true
			replay.charge_time = raw_clock + 0.115
		if raw_clock > 22.0 and key in ["ally_hit", "red_hits_ally"]:
			replay.events[key + "_late"] = replay.events.get(key + "_late", 0) + 1


func _replay_progress() -> void:
	if riding.state == Riding.State.RIDING:
		replay.mounted_attackers_peak = maxi(replay.mounted_attackers_peak, int(engaged_targets.get(hero, 0)))
		if recorded.has("charge_frame") and absf(raw_clock - replay.charge_time) < 0.010:
			replay.charge_forward_speed = riding.actual.dot(hero.basis.z)
		if riding.actual.length() > 0.72 and riding.actual.length() < 1.95 and not recorded.has("walk"):
			recorded.walk = true
			mount_event("walk")
		if riding.actual.length() > 4.9 and not recorded.has("gallop"):
			recorded.gallop = true
			mount_event("gallop")
		if raw_clock > 5.40 and riding.actual.length() > 4.4 and riding.horse.running > 0.75 and not recorded.has("suspension"):
			var feet_up := true
			for i in Horse.LEG_NAMES.size():
				feet_up = feet_up and riding.horse.hoof_world(i).y > 0.075
			if feet_up:
				recorded.suspension = true
				replay.gallop_time = raw_clock
				mount_event("suspension")
		if riding.actual.length() > 3.4 and absf(riding.turn) > 0.75:
			var side := "left_arc" if riding.turn > 0.0 else "right_arc"
			if not recorded.has(side):
				recorded[side] = true
				mount_event(side)
			if not recorded.has("turn"):
				recorded.turn = true
				mount_event("turn")
		if riding.actual.length() >= Riding.RUN_SPEED * 0.94 and absf(riding.turn) < 0.045:
			if not recorded.has("uturn_start"):
				replay_reverse_heading = hero.rotation.y
			replay_straight_time += 1.0 / 60.0
			if replay_straight_time > 0.45 and not recorded.has("straight_gallop"):
				recorded.straight_gallop = true
				mount_event("straight_gallop")
		else:
			replay_straight_time = 0.0
		if riding.reversing and riding.speed >= Riding.RUN_SPEED * 0.94 and not recorded.has("uturn_start"):
			recorded.uturn_start = true
			if not recorded.has("straight_gallop"):
				replay_reverse_heading = hero.rotation.y
			mount_event("uturn_start")
		if recorded.has("uturn_start") and not recorded.has("uturn_complete"):
			if absf(angle_difference(replay_reverse_heading, hero.rotation.y)) >= deg_to_rad(175.0):
				recorded.uturn_complete = true
				mount_event("uturn_complete")
	if raw_clock >= 3.50 and not recorded.has("orbit"):
		recorded.orbit = true
		mount_event("orbit")
	if raw_clock >= Replay.END_AT and replay.final_events.is_empty():
		replay.final_events = replay.events.duplicate()
	if not replay.output.is_empty():
		replay.finish(raw_clock, hero.health, hero.distance_moved,
			allies.filter(func(unit: Unit) -> bool: return unit.health > 0).size(),
			enemies.filter(func(unit: Unit) -> bool: return unit.health > 0).size())


func _capture_moment() -> void:
	var pending: Array[String] = []
	for key in Replay.MOMENTS:
		var moment: float = Replay.MOMENTS[key]
		if key == "04_gallop":
			moment = replay.gallop_time
		if raw_clock >= moment and not replay.screenshots.has(key):
			pending.append(key)
			replay.screenshots[key] = true
	if not pending.is_empty():
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		for key in pending:
			if image.save_png(replay.output.path_join(key + ".png")) != OK:
				_fail("Cannot save frame " + key)
	capturing = false


func _validate_regiment() -> void:
	var output: String = options.get("output", ProjectSettings.globalize_path(regiment_definition.validation_output))
	var fixture := load(regiment_definition.validation) as Script
	var result: int = await fixture.new().run(self, output)
	get_tree().quit.call_deferred(result)


func _validate() -> void:
	var requested_output: String = options.get("output", "")
	var summary_output := requested_output.get_extension().to_lower() == "json"
	var checks_dir := requested_output.get_basename() + "_checks" if summary_output else requested_output
	var regiment_output := checks_dir if not checks_dir.is_empty() else ProjectSettings.globalize_path("res://../evidence/regiment")
	var regiment_failure := RegimentValidate.new().run(self, regiment_output)
	if not regiment_failure.is_empty():
		_fail(regiment_failure)
		return
	var locomotion_view := SubViewport.new()
	locomotion_view.own_world_3d = true
	locomotion_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var locomotion_arena := get_script().new() as Node3D
	var movement_check := LocomotionReplay.new()
	locomotion_arena.set("locomotion_replay", movement_check)
	locomotion_view.add_child(locomotion_arena)
	add_child(locomotion_view)
	for key in UnitData.UNITS:
		var data: Dictionary = UnitData.UNITS[key]
		if not data.get("verify_rig", false):
			continue
		var sample: Unit
		for unit in units:
			if unit.kind == key:
				sample = unit
				break
		var outside_roster := sample == null
		if outside_roster:
			sample = Unit.new()
			add_child(sample)
			sample.setup(key, 1, 0.0)
		var valid: bool = sample.parts.weapon.get_parent() == sample.parts.armB and sample.parts.armB.position.x < 0.0
		if data.get("verify_shield_joint", false):
			valid = valid and sample.parts.shield.get_parent() == sample.parts.armA and sample.parts.armA.position.x > 0.0
		if data.get("verify_plume", false):
			valid = valid and sample.parts.has("plume") and sample.parts.plume.get_parent() == sample.parts.head
		for i in Unit.FACES.size():
			sample.set_face(i)
			for j in Unit.FACES.size():
				valid = valid and sample.parts[Unit.FACES[j]].visible == (i == j)
		sample.set_face(0)
		if outside_roster:
			sample.free()
		if not valid:
			_fail("Invalid rig: " + key)
			return
	print("VALIDATED 5 rigs: right-hand weapons, left-hand shields, and 3 selectable faces each")
	if units.size() != 51 or allies.size() != Formation.CAPACITY or enemies.size() != 26 or riding.horse.cells.size() < 800:
		_fail("Unexpected roster or incomplete horse voxel data")
		return
	var horse := riding.horse
	if horse.parts.mane.get_parent() != horse.parts.head or horse.parts.head.get_parent() != horse.parts.body:
		_fail("Invalid horse rig")
		return
	print("VALIDATED horse rig, %s original voxels, 24 blue and 26 red" % horse.cells.size())
	for i in 300:
		await RenderingServer.frame_post_draw
	print("VALIDATED 300 Windows render frames; units=", units.size())
	while replay.final_events.is_empty():
		await get_tree().physics_frame
	var events := replay.final_events
	for event in ["summon", "mounted", "walk", "gallop", "turn", "charge", "slash_left", "slash_right",
			"mounted_combo", "left_hit", "right_hit", "suspension", "q_windup", "q_air", "q_landed", "q_hit", "hitstop", "dissolve",
			"dismounted", "ally_hit", "red_hits_ally", "ally_hit_late", "red_hits_ally_late",
			"foot_combo_3", "foot_roll", "foot_hit", "orbit", "zoom_in", "zoom_out",
			"straight_gallop", "left_arc", "right_arc", "uturn_start", "uturn_complete",
			"sprint_start", "sprint_reverse", "stamina_empty", "stamina_recovering", "sprint_restart",
			"horse_jump_windup", "horse_jump_air", "horse_jump_land"]:
		if events.get(event, 0) <= 0:
			_fail("Missing replay event " + event + " " + JSON.stringify(events))
			return
	if replay.sprint_uturn_elapsed <= 0.4 or replay.sprint_uturn_elapsed >= 1.5:
		_fail("Replay did not finish the first sprint U-turn")
		return
	if events.summon != 2 or events.dissolve != 2 or events.q_hit < 2:
		_fail("Incomplete mount sequence: " + JSON.stringify(events))
		return
	var alive := allies.filter(func(unit: Unit) -> bool: return unit.health > 0).size()
	if alive < ceili(Formation.CAPACITY * 4.0 / 9.0) or replay.mounted_attackers_peak > MAX_ATTACKERS or replay.charge_forward_speed < Riding.CHARGE_SPEED:
		_fail("Crowd replay failed: %d allies, %d simultaneous riders' attackers, %.2f m/s after charge" % [
			alive, replay.mounted_attackers_peak, replay.charge_forward_speed])
		return
	if events.has("air_flash") or not is_equal_approx(riding.last_q_peak, Riding.Q_HEIGHT) or riding.q_apex_frames not in [4, 5]:
		_fail("Leap height, apex hold or no-flash check failed")
		return
	if absf(riding.last_q_travel - Riding.Q_DISTANCE) > 0.15:
		_fail("Leap horizontal path length deviated from Q_DISTANCE: %s" % riding.last_q_travel)
		return
	var hold := Vector3(0, 0.80, Stage.FIELD_LIMIT - 0.90)
	stage.follow(hold, 14.0, 0.0, 22.0, Stage.FEET_SCREEN_Y)
	if stage.camera.position.z >= Stage.FIELD_LIMIT:
		_fail("Camera ray crossed the field boundary")
		return
	var viewport_size := get_viewport().get_visible_rect().size
	var reticle_pixel := viewport_size * Stage.RETICLE_SCREEN
	var ray := stage.camera.project_ray_normal(reticle_pixel)
	var flat_ray := Vector3(ray.x, 0.0, ray.z).normalized()
	if hud.reticle.get_global_rect().position.distance_to(reticle_pixel) > 1.0 or not flat_ray.is_equal_approx(stage.reticle_heading(0.0, 22.0)):
		_fail("HUD reticle and camera aim disagree")
		return
	if not _validate_heavy_hit():
		_fail("Mounted collision or damage validation failed")
		return
	var guard: Unit = enemies[0]
	guard.pose(Unit.RUN_SPEED, 1.0 / 60.0)
	var plume_pose: Basis = guard.parts.plume.basis
	guard.pose(Unit.RUN_SPEED, 0.17)
	if plume_pose.is_equal_approx(guard.parts.plume.basis):
		_fail("Guard plume failed to animate")
		return
	hero.damage(1, Vector3.BACK, CombatControl.State.NONE)
	if not is_equal_approx(hero.flash, Unit.HIT_FLASH_STRENGTH):
		_fail("Unexpected peak hit flash")
		return
	hero.advance(0.08, 0.0)
	hero.pose(0.0, 0.0)
	if not is_zero_approx(hero.flash):
		_fail("Hit flash lasted beyond 80 ms")
		return
	print("VALIDATED moving white plume, flash peak %.2f and duration %.0f ms" % [Unit.HIT_FLASH_STRENGTH, Unit.HIT_FLASH_TIME * 1000.0])
	print("VALIDATED leap %.2f m horizontal path, %.2f m high, %d apex frames; camera boundary and knockdown" % [
		riding.last_q_travel, riding.last_q_peak, riding.q_apex_frames])
	print("VALIDATED 60 degree FOV, 31 percent HUD reticle ray and both gallop turning directions")
	print("VALIDATED %d surviving allies, max %d simultaneous attackers, %.2f m/s after charge" % [
		alive, replay.mounted_attackers_peak, replay.charge_forward_speed])
	print("VALIDATED sprint exhaustion, partial restart and first U-turn %.3f s" % replay.sprint_uturn_elapsed)
	print("VALIDATED replay and dismount: ", JSON.stringify(events))
	var formation_failure := FormationReplay.validate(self)
	if not formation_failure.is_empty():
		_fail(formation_failure)
		return
	var movement_line := movement_check.validation_line()
	if not movement_check.complete or movement_line.is_empty():
		_fail("Locomotion replay failed: " + JSON.stringify(movement_check.summary()))
		return
	locomotion_view.queue_free()
	print(movement_line)
	var skill_failure := SkillReplay.validate(self)
	if not skill_failure.is_empty():
		_fail(skill_failure)
		return
	var output := checks_dir if not checks_dir.is_empty() else ProjectSettings.globalize_path("res://../evidence/control")
	var control_failure := ControlValidate.new().run(self, output)
	if not control_failure.is_empty():
		_fail(control_failure)
		return
	var timing_output: String = checks_dir if not checks_dir.is_empty() else ProjectSettings.globalize_path("res://../evidence/skills/r3")
	var timing_failure := SkillTimingValidate.new().run(self, timing_output)
	if not timing_failure.is_empty():
		_fail(timing_failure)
		return
	var jump_output: String = checks_dir if not checks_dir.is_empty() else ProjectSettings.globalize_path("res://../evidence/mount/jump")
	var jump_failure := MountJumpValidate.new().run(self, jump_output)
	if not jump_failure.is_empty():
		_fail(jump_failure)
		return
	if summary_output and not Harness.write_json(requested_output, {
			"passed": true, "checks_directory": checks_dir, "replay": events}):
		_fail("Cannot save validation summary")
		return
	get_tree().quit.call_deferred(0)


func _validate_heavy_hit() -> bool:
	hero.health = hero.max_health
	hero.clear_control()
	hero.action = Unit.Action.IDLE
	riding.b_cooldown = 0.0
	riding.advance(0.0, Vector3.ZERO, Vector3.ZERO, hero.basis.z, false, true, false, false)
	for i in 23:
		riding.advance(1.0 / 60.0, Vector3.ZERO, Vector3.ZERO, hero.basis.z, false, false, false, false)
		riding.finish_step(1.0 / 60.0)
	if riding.state != Riding.State.RIDING:
		return false
	hero.rotation.y = 0.0
	hero.position = Vector3(0.0, 0.0, Stage.FIELD_LIMIT - 0.10)
	_contain(hero)
	if hero.position.z + Horse.CAPSULE_FRONT + Horse.CAPSULE_RADIUS > Stage.FIELD_LIMIT + 0.001:
		return false
	hero.position = Vector3.ZERO
	var guard := enemies[0]
	guard.position = hero.position + hero.basis.z * 1.65
	guard.rotation.y = hero.rotation.y + PI
	var hp := hero.health
	_strike(guard, [hero])
	if hero.health >= hp or riding.state != Riding.State.RIDING:
		return false
	boss.position = guard.position
	boss.rotation.y = guard.rotation.y
	_strike(boss, [hero])
	return riding.state == Riding.State.FALL and hero.control_state == CombatControl.State.UNHORSED


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
