extends Node3D

enum Action { IDLE, WALK, RUN, ATTACK, GUARD, DEATH, ROLL, SKILL }

signal control_applied(state: CombatControl.State)
signal shot_block_reacted(kind: StringName, seq: int, guard_before: float, guard_after: float)

const CombatControl = preload("res://scripts/control.gd")
const RegimentProfile = preload("res://scripts/regiment_profile.gd")
const ControlPose = preload("res://scripts/control_pose.gd")

const SkillPose = preload("res://scripts/skill_pose.gd")

const UnitData = preload("res://scripts/data/units.gd")
const Statuses = preload("res://scripts/systems/statuses.gd")
const POSES := {
	&"spear_shield": "res://scripts/poses/spear_shield_pose.gd",
	&"blade_shield": "res://scripts/poses/blade_shield_pose.gd",
	&"crossbow": "res://scripts/poses/crossbow_pose.gd",
	&"cavalry_sabre": "res://scripts/poses/cavalry_sabre_pose.gd",
}
static var pose_scripts := {}

const FACES := ["face_open", "face_tight", "face_happy"]
const SHOT_RECOVERY := &"shot_guard_recovery_delay"
const SHOT_BLOCK_POSE_TIME := 0.24
const SHOT_BREAK_POSE_TIME := 0.40
const GUARD_FRONT_COS := 0.3420201433
const STRIKE_AT := 0.43
const HIT_FLASH_TIME := 0.075
const HIT_FLASH_STRENGTH := 0.50
const DEATH_DURATION := 0.72
const CORPSE_LINGER := 3.0
const CORPSE_SINK := 0.62
const SADDLE_PITCH_COMPENSATION := 0.91
const SADDLE_UPRIGHT_LEAN := 0.023
const SABRE_REST := Vector3(0.13, -0.73, -1.25)
const ROLL_DURATION := 0.54
const WALK_SPEED := UnitData.WALK_SPEED
const RUN_SPEED := UnitData.RUN_SPEED

# Weapon pitch/yaw/roll angles are in the actor's space. Each row is a
# three-beat attack, with the right hand staying at the weapon pivot.
const SWORD_WINDUP := [
	Vector3(-36, -103, -25), Vector3(-24, 107, 28), Vector3(-73, -51, 18),
]
const SWORD_RELEASE := [
	Vector3(9, 106, 21), Vector3(-1, -106, -23), Vector3(44, 62, -19),
]
const SWORD_SHOULDER_WINDUP := [
	Vector3(-65, -39, -77), Vector3(-93, 29, 48), Vector3(-156, -32, -20),
]
const SWORD_SHOULDER_RELEASE := [
	Vector3(-68, 42, 61), Vector3(-59, -38, -66), Vector3(-38, 20, 16),
]

static var voxel_material: ShaderMaterial
static var outline_material: ShaderMaterial

var kind: String
var health: int
var max_health: int
# The overhead bars use this data-derived display flag.
var commander: bool:
	get: return guard_ai
var profile: Dictionary
var ai: Dictionary
var archetype: StringName
var pose_driver: RefCounted
var player_actions := false
var guard_ai := false
var passive_guard := false
var tight_formation := false
var can_combo := true
var attack_durations: Array
var fixed_release := -1.0
var strike_epsilon := 0.0
var weapon_tip_local := Vector3(0.0, 0.045, 0.48)
var brace_aim_limit := 0.0
var pose_phase: StringName = &"FOLLOW"
var pose_phase_age := 0.0
var aim_yaw := 0.0
var aim_pitch := 0.0
var windup_weight := 0.0
var kneel_weight := 0.0
var reload_side := 0.0
var reload_reach := 0.0
var magazine_out := 0.0
var last_shot_at := -INF
var shot_recoil_age := INF
var walk_speed := WALK_SPEED
var run_speed := RUN_SPEED
var move_speed := 0.0
var sprinting := false
var statuses := Statuses.new()
var shot_guard := 0.0
var shot_guard_max := 0.0
var shot_guard_hit_at := -INF
var shot_block_reaction_total := 0
var shot_break_reaction_total := 0
var shot_block_pose_at := -INF
var shot_break_at := -INF
var shot_block_guard_before := 0.0
var shot_guard_regen_at := -INF
var _shot_block_direction := Vector3.ZERO
var _shot_brace_block := false
var _shot_overlay := false
var _shot_base_rig: Transform3D
var _shot_base_arm: Transform3D
var _shot_base_weapon_tip: Vector3
var shot_block_lean := 0.0
var shot_shield_drop := 0.0
var regiment_profile: RegimentProfile
var spear_braced := false
var spear_brace_weight := 0.0
var spear_brace_shield_width := 1.0
var spear_brace_inner_lane := INF
var spear_brace_target := Vector3.ZERO
var spear_at_slot := false
var spear_scan_at := -INF
var spear_return_at := -INF
var action := Action.IDLE
var elapsed := 0.0
var combo := 0
var queued_attack := false
var strike := false
var guard_pressed := false
var guard_weight := 0.0
var cast_armor := CombatControl.Armor.NONE
var mounted_skill_armor := CombatControl.Armor.NONE
var armor_level: CombatControl.Armor:
	get:
		if not player_actions or action == Action.DEATH:
			return CombatControl.Armor.NONE
		if action == Action.SKILL:
			return cast_armor
		if mounted_skill_armor != CombatControl.Armor.NONE:
			return mounted_skill_armor
		if action == Action.ROLL or foot_slash_age >= 0.0 or (action == Action.ATTACK and elapsed + 0.000001 >= 0.10):
			return CombatControl.Armor.STAGGER
		return CombatControl.Armor.NONE
var control_state := CombatControl.State.NONE
var control_source := CombatControl.State.NONE
var control_elapsed := 0.0
var control_duration := 0.0
var control_direction := Vector3.ZERO
var last_armor_resisted_at := -INF
var last_guard_break_at := -INF
var guard_value := 0.0
var guard_max := 0.0
var guard_hit_at := -INF
var guard_ai_until := -INF
var commander_attack_count := 0
var control_push := Vector3.ZERO
var push_elapsed := 0.0
var push_duration := 0.0
var pose_blend_remaining := 0.0
var pose_blend_duration := 0.11
var pose_from_heading := 0.0
var control_foot_offsets := false
var control_fall_yaw := 0.0
var control_pose_bank: Dictionary
var active_control_clip: Array[ControlPose.Sample]
var control_clip_last := 0
var guarded_knockback_sample: ControlPose.Sample
var last_control_sample: ControlPose.Sample
var guard_break_shield := false
var pose_from: Array[Transform3D] = []
var pose_joints: Array[Node3D] = []
var skill_pose_key: StringName
var skill_pose_phase := 0.0
var skill_pose_recovery := 0.0
var skill_pose_side := 1.0
var skill_pose_settle := false
var skill_pose_offsets := false
var roll_dir := Vector3.BACK
var recoil := Vector3.ZERO
var impact_time := 0.0
var distance_moved := 0.0
var gait := 0.0
var clock := 0.0
var ai_delay := 0.0
var ai_ready_at := 0.0
var regiment_clear_until := 0.0
var ram_rehit_at := 0.0
var team := 0
var ai_target: Node3D
var formation := Vector3.ZERO
var mount: Node3D
var mounted_pose := false
var death_position := Vector3.INF
var mounted_control := false
var trail_window := false
var jump_trail := false
var head_home: Vector3
var foot_a_home: Vector3
var foot_b_home: Vector3
var arm_a_home: Vector3
var arm_b_home: Vector3
var arm_a_grip: Vector3
var forward_sabre := false
var foot_sprint_weight := 0.0
var foot_jump_crouch := 0.0
var foot_jump_tuck := 0.0
var foot_slash_age := -1.0
var foot_action_locked := false
var foot_jump_offsets := false

var rig: Node3D
var pose_head: Node3D
var pose_left: Node3D
var pose_right: Node3D
var pose_foot_a: Node3D
var pose_foot_b: Node3D
var pose_weapon: Node3D
var parts: Dictionary
var surfaces: Array[MeshInstance3D] = []
var weapon_rest: Basis
var shield_rest: Basis
var shield_origin: Vector3
var shield: Node3D
var shield_engaged := false
var mounted_offsets := false
var accessories: Array[Node3D] = []
var plume: Node3D
var face := -1
var flash := 0.0
var hanging := Vector2.ZERO


func setup(key: String, hp: int, phase: float, regiment_guard: float = -1.0) -> void:
	kind = key
	profile = UnitData.UNITS[key]
	ai = profile.get("ai", UnitData.AI_DEFAULT)
	archetype = profile.archetype
	player_actions = profile.get("player_actions", false)
	guard_ai = profile.get("guard_ai", false)
	passive_guard = profile.get("passive_guard", false)
	tight_formation = profile.get("tight_formation", false)
	can_combo = profile.get("combo", true)
	attack_durations = profile.get("attack_durations", UnitData.ATTACK_DURATIONS)
	fixed_release = profile.get("attack_release", -1.0)
	strike_epsilon = profile.get("strike_epsilon", 0.0)
	weapon_tip_local = profile.get("weapon_tip", weapon_tip_local)
	brace_aim_limit = profile.get("brace_aim_limit", 0.0)
	walk_speed = profile.get("walk", WALK_SPEED)
	run_speed = profile.get("run", RUN_SPEED)
	guard_max = regiment_guard if regiment_guard >= 0.0 else profile.guard
	guard_value = guard_max
	shot_guard_max = profile.shot_guard
	shot_guard = shot_guard_max
	health = hp
	max_health = hp
	clock = phase
	statuses.clock = phase
	gait = phase
	if voxel_material == null:
		voxel_material = ShaderMaterial.new()
		voxel_material.shader = preload("res://shaders/voxel.gdshader")
		outline_material = ShaderMaterial.new()
		outline_material.shader = preload("res://shaders/outline.gdshader")
	rig = Node3D.new()
	rig.name = "PoseRoot"
	add_child(rig)
	var model: Node3D = profile.model.instantiate()
	rig.add_child(model)
	_collect(model)
	pose_head = parts.head
	pose_left = parts.armA
	pose_right = parts.armB
	pose_foot_a = parts.footA
	pose_foot_b = parts.footB
	pose_weapon = parts.weapon
	weapon_rest = pose_weapon.basis.orthonormalized()
	head_home = pose_head.position
	foot_a_home = parts.footA.position
	foot_b_home = parts.footB.position
	arm_a_home = parts.armA.position
	arm_b_home = parts.armB.position
	arm_a_grip = Vector3(0, parts.weapon.position.y, parts.weapon.position.z)
	shield = parts.get("shield")
	if shield:
		shield_rest = shield.basis.orthonormalized()
		shield_origin = shield.position
		shield.basis = shield_rest
	control_pose_bank = ControlPose.clips(kind, weapon_rest, foot_a_home, foot_b_home, pose_foot_a.get_parent_node_3d().scale.x)
	guarded_knockback_sample = control_pose_bank[ControlPose.KNOCKBACK_GUARD][0]
	pose_joints.assign([rig, parts.head, parts.armA, parts.armB, parts.footA, parts.footB, parts.weapon])
	if shield:
		pose_joints.append(shield)
	plume = parts.get("plume")
	for key_name in ["hairback", "tail", "belt_tie", "head_tie", "plume", "tassel"]:
		if parts.has(key_name):
			accessories.append(parts[key_name])
	if POSES.has(archetype):
		if not pose_scripts.has(archetype):
			pose_scripts[archetype] = load(POSES[archetype])
		pose_driver = pose_scripts[archetype].new()
		pose_driver.setup(self)
	set_face(0)


func _collect(node: Node) -> void:
	if node is MeshInstance3D:
		if String(node.name).begins_with("outline_"):
			node.material_override = outline_material
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			parts[String(node.name)] = node
			node.material_override = voxel_material
			surfaces.append(node)
	for child in node.get_children():
		_collect(child)


func set_face(index: int) -> void:
	if face == index:
		return
	face = index
	for i in FACES.size():
		parts[FACES[i]].visible = i == index


func face_direction(direction: Vector3, delta: float, rate: float = 20.0) -> void:
	if direction.length_squared() > 0.0001:
		rotation.y = lerp_angle(rotation.y, atan2(direction.x, direction.z), 1.0 - exp(-delta * rate))


func attack_duration() -> float:
	return attack_durations[combo]


func attack_release() -> float:
	return fixed_release if fixed_release >= 0.0 else STRIKE_AT * attack_duration()


func attack_has_released() -> bool:
	return action == Action.ATTACK and elapsed + 0.000001 >= attack_release()


func can_request_attack() -> bool:
	return can_act() or (action == Action.ATTACK and can_combo
		and combo < 2 and elapsed > 0.12 * attack_duration())


func start_action_blend(duration: float = 0.10) -> void:
	_capture_pose_transition(duration)


func request_attack() -> void:
	if action == Action.ATTACK:
		if combo < 2 and can_combo and elapsed / attack_duration() > 0.12:
			queued_attack = true
	elif can_act():
		exit_knockback_for_attack()
		action = Action.ATTACK
		elapsed = 0.0
		combo = 0
		queued_attack = false


func can_move() -> bool:
	return control_state == CombatControl.State.NONE and health > 0


func can_act() -> bool:
	return (can_move() or knockback_can_attack()) and action <= Action.GUARD and action != Action.ATTACK and not foot_action_locked


func knockback_can_attack() -> bool:
	return control_state == CombatControl.State.KNOCKBACK and control_elapsed + 0.000001 >= CombatControl.KNOCKBACK_LOCK


func exit_knockback_for_attack() -> void:
	if knockback_can_attack():
		clear_control()


func can_roll() -> bool:
	return not mounted_pose and (can_act() and can_move() or CombatControl.can_roll_out(control_state))


func begin_roll(direction: Vector3) -> void:
	if not can_roll():
		return
	if control_state != CombatControl.State.NONE:
		clear_control()
		_set_push(Vector3.ZERO, 0.0, 0.0)
	roll_dir = direction
	action = Action.ROLL
	elapsed = 0.0


func try_commander_guard(attacker_position: Vector3) -> void:
	if not guard_ai or not can_act() or guard_pressed or guard_value <= 0.0:
		return
	var toward := attacker_position - position
	if toward.length_squared() > 9.0 or basis.z.dot(toward.normalized()) <= 0.0:
		return
	var decision := posmod(hash(int(clock * 60000.0)), 100)
	if decision < 50:
		_equip_commander_shield()
		guard_pressed = true
		action = Action.GUARD
		guard_ai_until = clock + 1.2 + 0.8 * float(decision) / 49.0


func _equip_commander_shield() -> void:
	if shield:
		return
	var model: Node3D = profile.shield_source.instantiate()
	shield = model.find_child("shield", true, false).duplicate() as MeshInstance3D
	model.free()
	shield.material_override = voxel_material
	var outline := shield.get_child(0) as MeshInstance3D
	outline.material_override = outline_material
	outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parts.armA.add_child(shield)
	shield_origin = shield.position
	shield_rest = shield.basis.orthonormalized()
	surfaces.append(shield)
	pose_joints.append(shield)
	if pose_blend_remaining > 0.0:
		pose_from.append(shield.transform)


var melee_skill: RefCounted
var melee_guard_regen_at := -INF
var pressure_guard_frame := -1
var pressure_guard_source: Node3D
var melee_contact_time := -INF
var melee_contact_reactions := 0
var melee_contact_direction := Vector3.ZERO
var melee_contact_kind: StringName
var melee_pose_overlay := false
var melee_base_arm := Transform3D.IDENTITY
var dodge_arrow_total := -1.0
var dodge_front_cos := 1.0
var dodge_hit_cutoff := CombatControl.State.NONE


func try_melee_pressure_guard(source: Node3D, max_range: float, frame: int) -> void:
	if pressure_guard_frame == frame or not guard_ai or not can_act() or guard_pressed or guard_value <= 0.0:
		return
	var hold: float = profile.get("pressure_guard_hold", 0.0)
	if hold <= 0.0 or action == Action.ATTACK:
		return
	var toward := (source.position - position).slide(Vector3.UP)
	if toward.length_squared() > max_range * max_range or basis.z.dot(toward) <= 0.0:
		return
	pressure_guard_frame = frame
	_equip_commander_shield()
	pressure_guard_source = source
	guard_pressed = true
	action = Action.GUARD
	guard_ai_until = clock + hold


func react_to_melee_contact(event: Dictionary) -> void:
	melee_contact_time = clock
	melee_contact_direction = event.direction
	melee_contact_kind = event.kind
	melee_contact_reactions += 1
	if melee_contact_kind == &"block" and not spear_braced:
		statuses.clock = clock
		statuses.apply_min_speed_factor(&"melee_block_recoil", 0.15, 0.45)


func arrow_category_multiplier() -> float:
	if dodge_arrow_total >= 0.0:
		return dodge_arrow_total
	var factors: Dictionary = profile.get("damage_taken_by_tag", {})
	return factors.get(&"arrow", 1.0)


func filter_dodge_control(hit: CombatControl.State, direction: Vector3) -> CombatControl.State:
	if dodge_arrow_total >= 0.0 and hit <= dodge_hit_cutoff 			and basis.z.dot(-direction.normalized()) >= dodge_front_cos:
		return CombatControl.State.NONE
	return hit


func damage(amount: int, direction: Vector3, hit: CombatControl.State,
		distance: float = 0.0, stun_time: float = CombatControl.STUN_DEFAULT, unhorse: bool = false, push_override: float = -1.0, push_direction := Vector3.ZERO, context: Dictionary = {}) -> int:
	if health <= 0 or amount <= 0:
		return 0
	direction.y = 0.0
	direction = direction.normalized() if not direction.is_zero_approx() else -basis.z
	var frontage := basis.z.dot(-direction)
	var bypass_guard := false
	var parry_reaction: Dictionary
	var tagged_amount := float(amount)
	if not context.is_empty():
		var source: Node3D = context.get("source")
		var tag: StringName = context.get("damage_tag", &"")
		var factors: Dictionary = profile.get("damage_taken_by_tag", {})
		tagged_amount *= float(factors.get(tag, 1.0))
		if melee_skill and source != null and bool(context.get("allow_parry", true)):
			var response: Dictionary = melee_skill.melee_incoming(self, source, context)
			if not response.is_empty():
				bypass_guard = true
				parry_reaction = response.get("reaction", {})
				tagged_amount *= float(response.get("factor", 1.0))
				hit = mini(hit, int(response.get("control_max", hit))) as CombatControl.State
	if not bypass_guard and passive_guard:
		var guard_start := Time.get_ticks_usec() if regiment_profile else 0
		if spear_braced and frontage + 0.000001 >= GUARD_FRONT_COS:
			tagged_amount *= 0.30
			if CombatControl.is_stagger(hit) or hit == CombatControl.State.KNOCKBACK:
				hit = CombatControl.State.NONE
		elif can_act() and can_move() and guard_value > 0.0 and frontage + 0.000001 >= GUARD_FRONT_COS:
			_spend_guard(hit, direction, distance, stun_time, context)
			_set_push(direction, CombatControl.guard_push(hit), 0.32)
			if guard_start:
				regiment_profile.add(RegimentProfile.Part.GUARD, guard_start)
			return -1
		if guard_start:
			regiment_profile.add(RegimentProfile.Part.GUARD, guard_start)
	elif not bypass_guard and guard_max > 0.0 and guard_pressed and can_act() and frontage > -0.15:
		_spend_guard(hit, direction, distance, stun_time, context)
		_set_push(direction, CombatControl.guard_push(hit), 0.32)
		return -1

	amount = maxi(1, roundi(tagged_amount)) if bypass_guard else roundi(tagged_amount)
	hit = filter_dodge_control(hit, direction)
	var health_before := health
	var result := _take_damage(amount, push_direction.normalized() if not push_direction.is_zero_approx() else direction,
		hit, distance, stun_time, unhorse, push_override)
	if not parry_reaction.is_empty():
		parry_reaction.hp_loss = health_before - health
	return result


func presents_shot_shield(direction: Vector3) -> bool:
	if basis.z.dot(-direction) + 0.000001 < GUARD_FRONT_COS:
		return false
	if passive_guard and spear_braced and can_move():
		return true
	if not profile.shield or shot_guard_max <= 0.0 or not can_act() or not can_move():
		return false
	return not player_actions or (guard_pressed and not mounted_pose)


func presents_melee_shield(direction: Vector3) -> bool:
	var frontage := basis.z.dot(-direction)
	if passive_guard:
		return frontage + 0.000001 >= GUARD_FRONT_COS and (spear_braced or (can_move() and can_act() and guard_value > 0.0))
	return guard_max > 0.0 and guard_pressed and can_act() and frontage > -0.15


func brace_faces(source: Vector3, travel: Vector3, cosine: float) -> bool:
	if not spear_braced or health <= 0 or not can_move():
		return false
	var forward := basis.z
	return forward.dot(travel) < 0.0 and forward.dot(source.normalized()) >= cosine


func saddle_arrow_multiplier(direction: Vector3, descending_arc: bool) -> float:
	if not statuses.has(&"saddle_hide") or is_pinned():
		return 1.0
	var side: float = statuses.param(&"saddle_hide", &"side", 1.0)
	var exposed_cos: float = statuses.param(&"saddle_hide", &"exposed_cos", 0.65)
	if not descending_arc and -direction.dot(basis.x) * side >= exposed_cos:
		return 1.0
	return statuses.param(&"saddle_hide", &"arrow_multiplier", 1.0)


func block_projectile(direction: Vector3, rule: StringName, guard_cost: float) -> bool:
	if rule == &"none" or not presents_shot_shield(direction):
		return false
	if passive_guard and spear_braced:
		return true
	if rule == &"low" or shot_guard <= 0.0:
		return false
	shot_guard = maxf(0.0, shot_guard - guard_cost)
	shot_guard_hit_at = clock
	return true


func react_to_projectile_block(direction: Vector3, guard_before: float, on_block: Dictionary) -> Dictionary:
	var brace_block := passive_guard and spear_braced
	var broken := not brace_block and guard_before > 0.0 and shot_guard == 0.0
	var reaction := &"break" if broken else (&"brace_block" if brace_block else &"block")
	statuses.clock = clock
	if broken:
		var delay: float = on_block.get("shot_guard_break_recovery_delay", 0.0)
		if delay > 0.0:
			statuses.apply(SHOT_RECOVERY, delay, {"fx_style": on_block.get("fx_style", &"")})
		else:
			statuses.remove(SHOT_RECOVERY)
		shot_break_at = clock
		shot_guard_regen_at = INF
		shot_break_reaction_total += 1
		# Preserve stronger control and let the existing receiver adjudicate armor.
		if control_state <= CombatControl.State.STAGGER_WEAK:
			_receive_control(CombatControl.State.STAGGER_WEAK, direction, 0.0,
				CombatControl.STUN_DEFAULT, false, 0.0)
			if control_state == CombatControl.State.STAGGER_WEAK and control_elapsed == 0.0 \
					and last_armor_resisted_at != clock:
				control_duration = SHOT_BREAK_POSE_TIME
	elif not brace_block:
		var delay: float = on_block.get("shot_guard_recovery_delay", 0.0)
		if delay > 0.0 and clock + delay > statuses.until(SHOT_RECOVERY):
			statuses.apply(SHOT_RECOVERY, delay, {"fx_style": on_block.get("fx_style", &"")})
		statuses.apply_min_speed_factor(&"shot_block_recoil", 0.15, 0.45)
	shot_block_pose_at = clock
	_shot_block_direction = direction
	_shot_brace_block = brace_block
	shot_block_guard_before = guard_before
	shot_block_reaction_total += 1
	shot_block_reacted.emit(reaction, shot_block_reaction_total, guard_before, shot_guard)
	return {"kind": reaction, "seq": shot_block_reaction_total,
		"guard_before": guard_before, "guard_after": shot_guard}


func shot_shield_broken() -> bool:
	return shot_guard_max > 0.0 and shot_guard == 0.0 and shot_break_at > -INF


func reset_shot_block_pose() -> void:
	_remove_shot_block_overlay()
	shot_block_pose_at = -INF
	shot_break_at = -INF
	shot_guard_regen_at = -INF
	shot_block_guard_before = 0.0


func _remove_shot_block_overlay() -> void:
	if _shot_overlay:
		rig.transform = _shot_base_rig
		pose_left.transform = _shot_base_arm
		_shot_overlay = false
	shot_block_lean = 0.0
	shot_shield_drop = 0.0


func _apply_shot_block_overlay() -> void:
	if health <= 0:
		return
	var age := clock - shot_block_pose_at
	var break_age := clock - shot_break_at
	var break_pose := break_age < SHOT_BREAK_POSE_TIME
	var drop := smoothstep(0.0, 0.08, break_age) * (1.0 - smoothstep(0.0, 0.20, clock - shot_guard_regen_at)) if shot_break_at > -INF else 0.0
	if not break_pose and age >= SHOT_BLOCK_POSE_TIME and drop <= 0.0:
		return
	var recoil_weight := smoothstep(0.0, 0.05, age) * (1.0 - smoothstep(0.05, SHOT_BLOCK_POSE_TIME, age))
	var shield_weight := smoothstep(0.0, 0.04, age) * (1.0 - smoothstep(0.04, SHOT_BLOCK_POSE_TIME, age))
	var amplitude := 0.30 if _shot_brace_block else 1.0
	if _shot_brace_block:
		shield_weight *= absf(cos(age * TAU * 15.0))
	var lean := 12.0 * amplitude * recoil_weight
	var twist := 8.0 * amplitude * recoil_weight
	var travel := 0.10 * amplitude * shield_weight
	if break_pose:
		lean = 22.0 * smoothstep(0.0, 0.08, break_age) * (1.0 - smoothstep(0.08, SHOT_BREAK_POSE_TIME, break_age))
		twist = 0.0
		travel = 0.0
	_shot_base_rig = rig.transform
	_shot_base_arm = pose_left.transform
	_shot_base_weapon_tip = _shot_local_transform(pose_weapon) * weapon_tip_local
	_shot_overlay = true
	shot_block_lean = lean
	shot_shield_drop = 35.0 * drop
	var pivot := Vector3.UP * 0.41
	var rotation_offset := Basis.from_euler(Vector3(-deg_to_rad(lean), deg_to_rad(twist), 0.0))
	rig.transform = Transform3D(rotation_offset, pivot - rotation_offset * pivot) * _shot_base_rig
	# Move the shield and gripping hand together in the arm parent's space.
	var arm := _shot_base_arm
	if travel > 0.0:
		var parent_basis := global_basis * _shot_local_transform(pose_left.get_parent_node_3d()).basis
		arm.origin += parent_basis.inverse() * _shot_block_direction * travel
	if drop > 0.0:
		arm.basis *= Basis(Vector3.RIGHT, deg_to_rad(shot_shield_drop))
	pose_left.transform = arm


func _shot_local_transform(node: Node3D) -> Transform3D:
	var relative := Transform3D.IDENTITY
	while node != self:
		relative = node.transform * relative
		node = node.get_parent_node_3d()
	return relative


func arrow_damage(amount: int, direction: Vector3, hit: CombatControl.State) -> int:
	if health <= 0:
		return 0
	return _take_damage(amount, direction, filter_dodge_control(hit, direction), 0.0, CombatControl.STUN_DEFAULT, false, -1.0)


func apply_tagged_damage(components: Dictionary, source_team: int, direction: Vector3,
		control: CombatControl.State, area_factor: float = 1.0, multiplier: float = 1.0,
		push_override: float = 0.0, context: Dictionary = {}) -> int:
	if health <= 0 or team == 0 or source_team == 0 or source_team == team:
		return 0
	var health_before := health
	var total := 0.0
	var factors: Dictionary = profile.get("damage_taken_by_tag", {})
	for tag: StringName in components:
		var component := float(components[tag]) * float(factors.get(tag, 1.0))
		if tag == &"pierce" and context.get("category", &"") == &"arrow":
			component *= arrow_category_multiplier()
		total += component
	total *= area_factor * multiplier
	if total <= 0.0:
		return 0
	direction = direction.slide(Vector3.UP).normalized()
	if direction.is_zero_approx():
		direction = -basis.z
	var result := _take_damage(maxi(1, roundi(total)), direction, control, 0.0, CombatControl.STUN_DEFAULT,
		false, push_override, true)
	if melee_skill and health < health_before:
		melee_skill.melee_tagged_hit(self, {"tags": components, "source_team": source_team,
			"hp_loss": health_before - health, "direction": direction, "time": clock})
	return result


func matches_effect_filter(filter: Dictionary) -> bool:
	var any_status: Array = filter.get("any_status", [])
	for name: StringName in any_status:
		if statuses.has(name):
			return true
	var tag: StringName = filter.get("vulnerable_tag", &"")
	var factors: Dictionary = profile.get("damage_taken_by_tag", {})
	return tag != &"" and float(factors.get(tag, 1.0)) > 1.0


func _deal_periodic_damage(components: Dictionary, source_team: int, multiplier: float) -> void:
	apply_tagged_damage(components, source_team, Vector3.ZERO, CombatControl.State.NONE, 1.0, multiplier)


func is_pinned() -> bool:
	return statuses.has(&"pinned")


func status_velocity(velocity: Vector3) -> Vector3:
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	if is_pinned():
		flat = flat.limit_length(walk_speed)
	flat *= float(statuses.param(&"slowed", &"speed_factor", 1.0))
	return Vector3(flat.x, velocity.y, flat.z)


func _take_damage(amount: int, direction: Vector3, hit: CombatControl.State,
		distance: float, stun_time: float, unhorse: bool, push_override: float, preserve_control: bool = false) -> int:
	health = maxi(0, health - amount)
	impact_time = HIT_FLASH_TIME
	_paint_hit()
	if health == 0:
		statuses.clear_periodic_damage()
		reset_shot_block_pose()
		death_position = position
		_capture_pose_transition()
		clear_control(false)
		control_direction = direction
		action = Action.DEATH
		elapsed = 0.0
		recoil = direction * 2.2
	elif hit == CombatControl.State.NONE:
		if not preserve_control and CombatControl.is_rising(control_state):
			clear_control()
	else:
		_receive_control(hit, direction, distance, stun_time, unhorse, push_override)
	return amount


func _spend_guard(hit: CombatControl.State, direction: Vector3, distance: float, stun_time: float,
		context: Dictionary = {}) -> void:
	var base_cost: float = CombatControl.GUARD_COST.get(hit, 0.0)
	guard_value = maxf(0.0, guard_value - float(context.get("melee_guard_cost", base_cost)))
	guard_hit_at = clock
	var delay: float = context.get("melee_guard_recovery_delay", CombatControl.GUARD_REGEN_DELAY)
	melee_guard_regen_at = maxf(melee_guard_regen_at, clock + delay) if delay > CombatControl.GUARD_REGEN_DELAY else melee_guard_regen_at
	if guard_value > 0.0:
		return
	last_guard_break_at = clock
	_begin_control(CombatControl.State.GUARD_BREAK, direction, 0.0, stun_time)
	if not CombatControl.is_stagger(hit) and hit != CombatControl.State.NONE:
		_receive_control(hit, direction, distance, stun_time, false)
		guard_value = 0.0


func _receive_control(hit: CombatControl.State, direction: Vector3, distance: float, stun_time: float, unhorse: bool, push_override: float = -1.0) -> void:
	var armor := armor_level
	var stagger_immune := armor == CombatControl.Armor.STAGGER and CombatControl.is_stagger(hit)
	if armor == CombatControl.Armor.ALL or (stagger_immune and not unhorse):
		last_armor_resisted_at = clock
		return
	hit = CombatControl.incoming(control_state, CombatControl.State.UNHORSED if unhorse else hit)
	if hit == CombatControl.State.NONE:
		return
	if mounted_control and hit in [CombatControl.State.KNOCKBACK, CombatControl.State.KNOCKDOWN, CombatControl.State.LAUNCH]:
		_begin_control(CombatControl.State.STAGGER_WEAK, direction, distance, stun_time, push_override, hit)
	else:
		_begin_control(hit, direction, distance, stun_time, push_override)


func _begin_control(state: CombatControl.State, direction: Vector3, distance: float, stun_time: float,
		push_override: float = -1.0, source: CombatControl.State = CombatControl.State.NONE) -> void:
	_capture_pose_transition(0.045 if state == CombatControl.State.STAGGER_WEAK else 0.11)
	clear_control(false)
	control_state = state
	control_source = state if source == CombatControl.State.NONE else source
	_select_control_clip()
	last_control_sample = null
	control_duration = CombatControl.duration(state, mounted_control, stun_time)
	control_direction = direction
	if state in [CombatControl.State.KNOCKDOWN, CombatControl.State.LAUNCH, CombatControl.State.UNHORSED]:
		control_fall_yaw = _fall_yaw()
	action = Action.IDLE
	elapsed = 0.0
	strike = false
	queued_attack = false
	guard_pressed = false
	guard_ai_until = -INF
	recoil = Vector3.ZERO
	var settle := 0.36
	if state == CombatControl.State.KNOCKBACK or state == CombatControl.State.STAGGER_HEAVY:
		settle = 0.55
	_set_push(direction, push_override if push_override >= 0.0 else CombatControl.push_distance(state, distance), settle)
	control_applied.emit(state)


func clear_control(blend: bool = true) -> void:
	if control_state == CombatControl.State.NONE:
		return
	if blend:
		_capture_pose_transition()
	if control_state == CombatControl.State.GUARD_BREAK:
		guard_value = guard_max * 0.5
	control_state = CombatControl.State.NONE
	control_source = CombatControl.State.NONE
	control_elapsed = 0.0
	control_duration = 0.0


func _set_push(direction: Vector3, distance: float, duration: float) -> void:
	control_push = direction * distance
	push_duration = duration
	push_elapsed = 0.0


func take_control_step(delta: float) -> Vector3:
	if control_push.is_zero_approx():
		return Vector3.ZERO
	var before := clampf(push_elapsed / push_duration, 0.0, 1.0)
	push_elapsed = minf(push_duration, push_elapsed + delta)
	var after := push_elapsed / push_duration
	var step := control_push * ((after - before) * (2.0 - before - after))
	if after >= 1.0:
		control_push = Vector3.ZERO
	return step


func _select_control_clip() -> void:
	active_control_clip = control_pose_bank[control_state]
	control_clip_last = active_control_clip.size() - 1


func advance_control(delta: float) -> void:
	var before := clock
	clock += delta
	statuses.clock = clock
	if not statuses.periodic_damage.is_empty():
		statuses.step_periodic_damage(_deal_periodic_damage)
	impact_time = maxf(impact_time - delta, 0.0)
	if guard_value < guard_max and control_state != CombatControl.State.GUARD_BREAK:
		var regen_time := maxf(0.0, clock - maxf(before, maxf(guard_hit_at + CombatControl.GUARD_REGEN_DELAY, melee_guard_regen_at)))
		guard_value = minf(guard_max, guard_value + regen_time * CombatControl.GUARD_REGEN_RATE)
	if shot_guard < shot_guard_max:
		var regen_start := maxf(shot_guard_hit_at + CombatControl.GUARD_REGEN_DELAY, statuses.until(SHOT_RECOVERY))
		var regen_time := maxf(0.0, clock - maxf(before, regen_start))
		if regen_time > 0.0 and shot_shield_broken():
			shot_guard_regen_at = maxf(before, regen_start)
		shot_guard = minf(shot_guard_max, shot_guard + regen_time * CombatControl.GUARD_REGEN_RATE)
	if guard_ai and guard_pressed:
		var lost_front: bool = is_instance_valid(pressure_guard_source) and (
			pressure_guard_source.health <= 0 or basis.z.dot(pressure_guard_source.position - position) <= 0.0)
		if clock >= guard_ai_until or lost_front:
			guard_pressed = false
	if not guard_pressed:
		pressure_guard_source = null
	if control_state == CombatControl.State.NONE:
		return
	control_elapsed += delta
	if control_elapsed + 0.000001 < control_duration:
		return
	if control_state == CombatControl.State.KNOCKDOWN or control_state == CombatControl.State.LAUNCH:
		control_elapsed = maxf(0.0, control_elapsed - control_duration)
		control_state = CombatControl.State.RISE_FROM_KNOCKDOWN if control_state == CombatControl.State.KNOCKDOWN else CombatControl.State.RISE_FROM_LAUNCH
		control_duration = CombatControl.TIMES[control_state]
		_select_control_clip()
	else:
		clear_control()

func advance(delta: float, speed: float) -> void:
	strike = false
	if shot_recoil_age < INF:
		shot_recoil_age += delta
	elapsed += delta
	advance_control(delta)
	match action:
		Action.ATTACK:
			var duration := attack_duration()
			var release := attack_release()
			strike = elapsed + strike_epsilon >= release and elapsed - delta + strike_epsilon < release
			if elapsed >= duration:
				elapsed = 0.0
				if queued_attack:
					combo += 1
					queued_attack = false
				else:
					action = Action.IDLE
		Action.ROLL:
			if elapsed >= ROLL_DURATION:
				action = Action.IDLE
	if can_act():
		if guard_pressed:
			action = Action.GUARD
		elif not can_move():
			action = Action.IDLE
		elif speed > 2.35:
			action = Action.RUN
		elif speed > 0.14:
			action = Action.WALK
		else:
			action = Action.IDLE
	guard_weight = move_toward(guard_weight, 1.0 if action == Action.GUARD and not foot_action_locked else 0.0, delta * 8.0)
	if not mounted_pose:
		pose(speed if can_move() else 0.0, delta)

func pose(speed: float, delta: float) -> void:
	_remove_melee_overlay()
	if _shot_overlay:
		_remove_shot_block_overlay()
	_solve_pose(speed, delta)
	if clock - shot_block_pose_at < SHOT_BLOCK_POSE_TIME \
			or (shot_break_at > -INF and clock - shot_guard_regen_at < 0.20):
		_apply_shot_block_overlay()
	if melee_contact_kind != &"" and clock - melee_contact_time < 0.24 and health > 0 and shield:
		_apply_melee_overlay()


func _remove_melee_overlay() -> void:
	if melee_pose_overlay:
		pose_left.transform = melee_base_arm
		melee_pose_overlay = false


func _apply_melee_overlay() -> void:
	var age := clock - melee_contact_time
	var lifetime := 0.24 if melee_contact_kind == &"break" else 0.15
	var recoil_weight := smoothstep(-0.018, 0.035, age) * (1.0 - smoothstep(0.035, lifetime, age))
	if recoil_weight <= 0.0:
		return
	melee_base_arm = pose_left.transform
	melee_pose_overlay = true
	var arm := melee_base_arm
	var parent_basis := pose_left.get_parent_node_3d().global_basis
	arm.origin += parent_basis.inverse() * melee_contact_direction * (0.08 * recoil_weight)
	if melee_contact_kind == &"break":
		arm.basis *= Basis(Vector3.RIGHT, 0.30 * recoil_weight)
	pose_left.transform = arm


func _solve_pose(speed: float, delta: float) -> void:
	if control_state != CombatControl.State.NONE:
		if pose_driver:
			pose_driver.controlled(self, delta)
		else:
			pose_control(delta)
		return
	if control_foot_offsets:
		pose_foot_a.position = foot_a_home
		pose_foot_b.position = foot_b_home
		control_foot_offsets = false
	if mounted_offsets:
		parts.footA.position = foot_a_home
		parts.footB.position = foot_b_home
		parts.armA.position = arm_a_home
		parts.armB.position = arm_b_home
		mounted_offsets = false
	if pose_driver and action != Action.DEATH:
		var started := Time.get_ticks_usec() if regiment_profile else 0
		pose_driver.pose(self, speed, delta)
		if started:
			regiment_profile.add(RegimentProfile.Part.SPEAR_POSE, started)
		return
	if action == Action.SKILL:
		_pose_skill(delta)
		_blend_control_pose(delta)
		return
	if skill_pose_offsets:
		parts.footA.position = foot_a_home
		parts.footB.position = foot_b_home
		parts.armB.position = arm_b_home
		parts.armB.scale = Vector3.ONE
		skill_pose_offsets = false
	var motion := clampf(speed / run_speed, 0.0, 1.0)
	var sprint_pose := foot_sprint_weight * (1.0 - guard_weight) if action <= Action.GUARD and action != Action.ATTACK else 0.0
	gait += delta * speed * (6.3 + 0.62 * sprint_pose)
	var cycle := sin(gait)
	var step_height := absf(cos(gait))
	var bob := sin(clock * 3.5) * 0.009 + motion * step_height * 0.085
	var lean := 0.02 + motion * 0.27
	var twist := cycle * motion * 0.17
	var bank := cycle * motion * 0.09
	var right := Vector3(-0.14 - cycle * motion * 1.12, 0.0, -0.15)
	var left := Vector3(-0.18 + cycle * motion * 1.12, 0.0, 0.14)
	var feet := cycle * motion * 1.57
	var left_foot := feet
	var right_foot := -feet
	var blade := Basis.from_euler(Vector3(0.04 + cycle * motion * 0.28, 0.1, 0.0))
	if player_actions and not forward_sabre:
		blade = Basis.from_euler(SABRE_REST + Vector3(cycle * motion * 0.20, 0.0, motion * 0.21))
	var express := 0
	var shield_yaw := 0.0
	var arc := 0.0
	var fall_yaw := _fall_yaw() if action == Action.DEATH else 0.0
	if player_actions and action <= Action.GUARD and action != Action.ATTACK:
		lean = lerpf(0.02 + motion * 0.10, 0.34, sprint_pose)
		bob += step_height * 0.021 * sprint_pose
		twist *= 1.0 - 0.58 * sprint_pose
		bank *= 1.0 - 0.53 * sprint_pose
		var upper_body := Basis.from_euler(Vector3(lean, twist, bank)).inverse()
		if not forward_sabre:
			var running_carry := upper_body * Vector3(-0.45, 0.87, 0.24).normalized()
			blade = blend_basis(blade, Basis(Quaternion(Vector3.BACK, running_carry)) * Basis(Vector3.BACK, -0.72), smoothstep(0.40, 0.86, motion))
			right = right.lerp(Vector3(-0.95 + cycle * 0.27, 0.0, -0.30), smoothstep(0.40, 0.86, motion))
		left = left.lerp(Vector3(-0.37 + cycle * 1.45, 0.0, 0.25), sprint_pose)
		right = right.lerp(Vector3(1.76 + cycle * 0.12, 0.0, -0.80), sprint_pose)
		left_foot *= 1.0 + 0.14 * sprint_pose
		right_foot *= 1.0 + 0.14 * sprint_pose
		var carry := upper_body * Vector3(0.42, 0.08, -0.90).normalized()
		blade = blend_basis(blade, Basis(Quaternion(Vector3.BACK, carry)) * Basis(Vector3.BACK, -0.60), sprint_pose)
		var tuck := foot_jump_tuck
		var crouch := foot_jump_crouch
		if tuck > 0.0 or crouch > 0.0:
			bob = lerpf(bob, 0.0, maxf(tuck, crouch)) - crouch * 0.20
			lean += 0.18 * crouch
			left_foot = lerpf(left_foot, -0.78 * tuck - 0.28 * crouch, maxf(tuck, crouch))
			right_foot = lerpf(right_foot, 0.68 * tuck + 0.26 * crouch, maxf(tuck, crouch))
			left = left.lerp(Vector3(-0.83, 0.0, 0.60), tuck)
			right = right.lerp(Vector3(-0.70, 0.0, -0.67), tuck)
			blade = blend_basis(blade, Basis.from_euler(Vector3(-0.14, -1.12, -0.86)), tuck)
			express = 1
		if foot_slash_age >= 0.0:
			var windup := smoothstep(0.0, 0.38, foot_slash_age)
			var swing := smoothstep(0.39, 0.56, foot_slash_age)
			var strength := windup * (1.0 - smoothstep(0.64, 1.0, foot_slash_age))
			var blade_yaw := lerpf(-2.02, 1.96, swing)
			var blade_up := lerpf(1.00, -0.09, swing)
			twist = lerpf(twist, lerpf(-0.72, 0.80, swing), strength)
			lean = lerpf(lean, lerpf(0.19, 0.38, swing), strength)
			bank = lerpf(bank, lerpf(-0.19, 0.23, swing), strength)
			left = left.lerp(Vector3(-0.89, 0.26, 0.80), strength)
			right = right.lerp(Vector3(-2.10, -0.28, -1.00).lerp(Vector3(-1.34, 0.37, 0.81), swing), strength)
			var slash_axis := Vector3(sin(blade_yaw), blade_up, cos(blade_yaw)).normalized()
			slash_axis = Basis.from_euler(Vector3(lean, twist, bank)).inverse() * slash_axis
			blade = blend_basis(blade, Basis(Quaternion(Vector3.BACK, slash_axis)) * Basis(Vector3.BACK, -0.78), strength)
			express = 1 if swing < 0.5 else 2
	if guard_ai:
		blade = Basis.from_euler(Vector3(0.08 + cycle * motion * 0.22, 0.0, 0.18 + motion * 0.22))
	if guard_weight > 0.0:
		var w := guard_weight
		express = 1
		lean = lerpf(lean, 0.14, w)
		bob -= 0.094 * w
		var protected_arm := Vector3(-1.30, 0.0, 0.25) if shield else Vector3(-1.34, 0.0, -0.66)
		left = left.lerp(protected_arm, w)
		right = right.lerp(Vector3(-1.28, -0.32, -0.13), w)
		left_foot = lerpf(left_foot, 0.44, w)
		right_foot = lerpf(right_foot, -0.48, w)
		shield_yaw = -0.79 * w
		var guard_blade := Basis.from_euler(Vector3(-0.20, -0.53, -1.35)) if guard_ai else Basis.from_euler(Vector3(-0.18, 1.17, -0.55))
		blade = blend_basis(blade, guard_blade, w)

	match action:
		Action.ATTACK:
			var u := clampf(elapsed / attack_duration(), 0.0, 1.0)
			var build := smoothstep(0.0, 0.27, u)
			var release := smoothstep(0.27, 0.56, u)
			var settle := smoothstep(0.58, 1.0, u)
			arc = build * (1.0 - settle)
			express = 1 if u < 0.55 else 2
			bob += (-0.076 + 0.17 * sin(release * PI * 0.87)) * arc
			lean += lerpf(-0.31, 0.32, release) * arc
			left_foot = lerpf(left_foot, 0.55 - release * 1.1, arc)
			right_foot = lerpf(right_foot, -0.67 + release * 1.18, arc)
			var windup_turn := -0.50 if combo != 1 else 0.51
			twist = lerpf(twist, lerpf(windup_turn, -windup_turn, release), arc)
			if guard_ai:
				var yaw := lerpf(-2.25, 2.21, release)
				var elevation := lerpf(0.37, 0.08, release)
				var tip := Vector3(sin(yaw), elevation, cos(yaw)).normalized()
				blade = blend_basis(blade, Basis(Quaternion(Vector3.UP, tip)), arc)
				right = right.lerp(Vector3(-1.05, yaw * 0.5, sin(yaw) * 0.95), arc)
			else:
				var lever: Vector3 = SWORD_SHOULDER_WINDUP[combo].lerp(SWORD_SHOULDER_RELEASE[combo], release)
				right = right.lerp(lever * PI / 180.0, arc)
				var aim: Vector3 = SWORD_WINDUP[combo].lerp(SWORD_RELEASE[combo], release)
				blade = blend_basis(blade, Basis.from_euler(aim * PI / 180.0), arc)
				left = left.lerp(Vector3(-0.94, 0.30, 0.63), arc)
		Action.DEATH:
			var u := clampf(elapsed / DEATH_DURATION, 0.0, 1.0)
			var fall := smoothstep(0.04, 0.77, u)
			lean = -1.56 * fall
			bank = -0.17 * sin(fall * PI)
			bob = 0.08 * sin(fall * PI) - 0.065 * fall - 1.1 * smoothstep(DEATH_DURATION + CORPSE_LINGER, DEATH_DURATION + CORPSE_LINGER + CORPSE_SINK, elapsed)
			if elapsed > DEATH_DURATION + CORPSE_LINGER + CORPSE_SINK:
				hide()
			twist = 0.13 * fall
			if not control_direction.is_zero_approx():
				twist = fall_yaw * fall
				bob -= 0.12 * fall
			left = Vector3(-0.21, -0.17, 1.01) * fall
			right = Vector3(-0.60, -0.29, -0.95) * fall
			left_foot = 0.28 * fall
			right_foot = -0.26 * fall
			express = 1
		Action.ROLL:
			var u := clampf(elapsed / ROLL_DURATION, 0.0, 1.0)
			var spin := smoothstep(0.07, 0.90, u)
			var tuck := sin(u * PI)
			lean = TAU * spin + 0.20 * tuck
			bob = -0.12 * tuck + 0.37 * sin(spin * PI)
			left = Vector3(-1.47, 0.0, -0.28) * tuck
			right = Vector3(-1.81, 0.0, 0.36) * tuck
			left_foot = 1.36 * tuck
			right_foot = 1.13 * tuck
			blade = blend_basis(blade, Basis.from_euler(Vector3(0.92, 0.05, 0.3)), tuck)
			express = 1


	if foot_jump_crouch > 0.0 or foot_jump_tuck > 0.0 or foot_jump_offsets:
		var tuck := foot_jump_tuck if action <= Action.GUARD else 0.0
		var crouch := foot_jump_crouch if action <= Action.GUARD else 0.0
		parts.footA.position = foot_a_home + Vector3(0.02 * tuck, 0.19 * tuck + 0.13 * crouch, 0.17 * tuck)
		parts.footB.position = foot_b_home + Vector3(-0.03 * tuck, 0.23 * tuck + 0.13 * crouch, -0.14 * tuck)
		foot_jump_offsets = tuck > 0.0 or crouch > 0.0
	var head_tilt := -0.20 * lean if action != Action.ROLL else -0.35
	rig.rotation = Vector3(lean, twist, bank)
	var pivot := Vector3.UP * 0.41
	rig.position = pivot - rig.basis * pivot + Vector3.UP * bob
	parts.head.rotation = Vector3(head_tilt, -twist * 0.39, -bank * 0.40)
	parts.armA.rotation = left
	parts.armB.rotation = right
	parts.footA.rotation = Vector3(left_foot, 0, 0)
	parts.footB.rotation = Vector3(right_foot, 0, 0)
	parts.weapon.basis = parts.armB.basis.inverse() * blade * weapon_rest
	if guard_ai and shield:
		shield.visible = guard_pressed or guard_weight > 0.0 or control_state == CombatControl.State.GUARD_BREAK or pose_blend_remaining > 0.0
	if shield and (guard_weight > 0.0 or shield_engaged):
		if guard_weight > 0.0:
			var shield_basis := Basis(Vector3.UP, shield_yaw) * shield_rest
			shield.basis = blend_basis(shield_rest, parts.armA.basis.inverse() * shield_basis, guard_weight)
			shield.position = shield_origin + Vector3.DOWN * (0.07 * guard_weight)
		else:
			shield.basis = shield_rest
			shield.position = shield_origin
		shield_engaged = guard_weight > 0.0
	if guard_ai and (guard_weight > 0.0 or arc > 0.0):
		# Aim the off-hand at a reachable point on the pole while the right hand drives it.
		var grip: Vector3 = parts.armB.transform * parts.weapon.position
		var along: Vector3 = blade.y
		var shoulder: Vector3 = parts.armA.position
		var separation := clampf((shoulder - grip).dot(along), -0.40, 0.61)
		var direction := (grip + along * separation - shoulder).normalized()
		var support := Basis(Quaternion(Vector3.DOWN, direction))
		parts.armA.basis = blend_basis(parts.armA.basis, support, arc if shield else maxf(guard_weight, arc))

	var lag_target := Vector2(-motion * 0.43 - sin(gait - 0.73) * motion * 0.22 - lean * 0.21, -twist * 0.62)
	if action == Action.ROLL:
		lag_target.x = -0.72 * sin(elapsed / ROLL_DURATION * PI)
	hanging = hanging.lerp(lag_target, 1.0 - exp(-delta * 12.0))
	var flutter := sin(clock * 5.2) * 0.045
	for accessory in accessories:
		var amount := -0.6 if accessory == plume else 1.0
		accessory.rotation = Vector3(hanging.x * amount + flutter, 0.0, hanging.y)
	set_face(express)
	_paint_hit()

	_blend_control_pose(delta)

	if pose_driver:
		pose_driver.death(self)


func fired_projectile(at: float) -> void:
	last_shot_at = at
	shot_recoil_age = 0.0


func pose_control(delta: float) -> void:
	var reset := mounted_offsets or skill_pose_offsets or foot_jump_offsets
	if pose_driver:
		reset = pose_driver.prepare_control(self, last_control_sample == null)
	if reset:
		pose_left.position = arm_a_home
		pose_right.position = arm_b_home
		pose_right.scale = Vector3.ONE
		mounted_offsets = false
		skill_pose_offsets = false
		foot_jump_offsets = false
		last_control_sample = null
	var guarding := action == Action.GUARD
	var e := control_elapsed
	if control_state == CombatControl.State.STUN and e >= TAU:
		e = fmod(e, TAU)
	var index := mini(roundi(e * ControlPose.FPS), control_clip_last)
	var sample := guarded_knockback_sample if guarding else active_control_clip[index]
	if last_control_sample != sample or pose_blend_remaining > 0.0:
		var changed := ControlPose.ALL_JOINTS
		if pose_blend_remaining <= 0.0 and last_control_sample != null and sample.prior == last_control_sample:
			changed = sample.changed_joints
		var yaw := control_fall_yaw * sample.fall_weight
		if changed & ControlPose.ROOT:
			if is_zero_approx(yaw):
				rig.transform = sample.root
			else:
				var yaw_basis := Basis(Vector3.UP, yaw)
				rig.transform = Transform3D(yaw_basis * sample.root.basis, yaw_basis * sample.root.origin)
		if changed & ControlPose.HEAD:
			pose_head.basis = sample.head if is_zero_approx(yaw) else sample.head * Basis(Vector3.UP, -0.39 * yaw)
		if changed & ControlPose.LEFT:
			pose_left.basis = sample.left
		if changed & ControlPose.RIGHT:
			pose_right.basis = sample.right
		if changed & ControlPose.WEAPON:
			pose_weapon.basis = sample.weapon
		if changed & ControlPose.FOOT_A:
			pose_foot_a.transform = sample.foot_a
		if changed & ControlPose.FOOT_B:
			pose_foot_b.transform = sample.foot_b
		if pose_driver:
			pose_driver.adjust_control(self, sample)
		control_foot_offsets = true
		set_face(sample.face)
		last_control_sample = sample
	if shield and (pose_blend_remaining > 0.0 or shield_engaged != guarding
		or (guard_ai and guard_break_shield != (control_state == CombatControl.State.GUARD_BREAK))):
		shield_engaged = guarding
		guard_break_shield = control_state == CombatControl.State.GUARD_BREAK
		var shield_basis := shield_rest
		if guarding:
			shield_basis = Basis(Vector3.UP, -0.5) * shield_rest
		elif guard_break_shield:
			# The shield model's face points along local +X.
			shield_basis = sample.left.transposed() * Basis(Vector3.UP, -0.58)
		shield.transform = Transform3D(shield_basis, shield_origin)
		if guard_ai:
			shield.visible = guarding or guard_break_shield
	if impact_time > 0.0 or flash > 0.0:
		_paint_hit()
	if pose_blend_remaining > 0.0:
		_blend_control_pose(delta)
		if pose_driver:
			pose_driver.after_control_blend(self)


func launch_height() -> float:
	return CombatControl.launch_height(control_elapsed) if control_state == CombatControl.State.LAUNCH else 0.0


func _fall_yaw() -> float:
	if control_direction.is_zero_approx():
		return 0.0
	var away := global_basis.inverse() * control_direction
	return atan2(-away.x, -away.z)


func _capture_pose_transition(duration: float = 0.11) -> void:
	_remove_melee_overlay()
	_remove_shot_block_overlay()
	pose_from.clear()
	pose_from_heading = rotation.y
	for joint in pose_joints:
		pose_from.append(joint.transform)
	if pose_driver:
		pose_driver.capture(self)
	pose_blend_duration = duration
	pose_blend_remaining = duration


func _blend_control_pose(delta: float) -> void:
	if pose_blend_remaining <= 0.0:
		return
	pose_blend_remaining = maxf(0.0, pose_blend_remaining - delta)
	var weight := 1.0 - smoothstep(0.0, pose_blend_duration, pose_blend_remaining)
	var source_root := pose_from[0]
	var heading_offset := angle_difference(rotation.y, pose_from_heading)
	if not is_zero_approx(heading_offset):
		var carried := Basis(Vector3.UP, heading_offset)
		source_root = Transform3D(carried * source_root.basis, carried * source_root.origin)
	rig.transform = source_root.interpolate_with(rig.transform, weight)
	for i in range(1, pose_joints.size()):
		pose_joints[i].transform = pose_from[i].interpolate_with(pose_joints[i].transform, weight)
	if player_actions and control_state == CombatControl.State.NONE and not mounted_pose:
		var tip := weapon_tip()
		var grip := pose_weapon.global_position
		var minimum := global_position.y + 0.026
		if tip.y < minimum and grip.y > minimum:
			var axis := tip - grip
			var up := (minimum - grip.y) / axis.length()
			var flat := Vector3(axis.x, 0.0, axis.z).normalized()
			if not flat.is_zero_approx():
				var adjusted := flat * sqrt(1.0 - up * up) + Vector3.UP * up
				pose_weapon.global_basis = Basis(Quaternion(axis.normalized(), adjusted)) * pose_weapon.global_basis


func _pose_skill(delta: float) -> void:
	skill_pose_offsets = true
	var frame := SkillPose.frame(skill_pose_key, skill_pose_phase, skill_pose_recovery, skill_pose_settle)
	var body := frame[0] * PI / 180.0
	var arm := frame[1].normalized()
	var steel := frame[3].normalized()
	var stance := frame[4]
	var shift := frame[5]
	var side := skill_pose_side
	var spin := 0.0
	if skill_pose_key in [&"spin", &"spin_low"]:
		spin = SkillPose.spin_angle(skill_pose_phase, skill_pose_recovery)
	var pose_yaw := Basis(Vector3.UP, (body.y + spin) * side)
	rig.basis = pose_yaw * Basis.from_euler(Vector3(body.x, 0.0, body.z * side))
	var pivot := Vector3.UP * 0.24
	rig.position = pivot - rig.basis * pivot + pose_yaw * shift + Vector3.UP * stance.z
	parts.head.rotation = Vector3(-body.x * 0.42, -body.y * 0.28 * side, -body.z * 0.38 * side)
	var raised := smoothstep(0.1, 0.84, arm.y)
	parts.armB.position = arm_b_home + Vector3(-0.038, 0.103, 0.015) * raised
	parts.armB.basis = Basis(Quaternion(Vector3.DOWN, arm)).scaled_local(Vector3(1.0, 1.0 + 0.23 * raised, 1.0))
	parts.armA.basis = Basis(Quaternion(Vector3.DOWN, frame[2].normalized()))
	var stride_lift := 0.07 * sin(PI * smoothstep(0.45, 0.99, skill_pose_phase))
	var stance_yaw := Basis(Vector3.UP, spin * side) if spin > 0.0 else Basis.IDENTITY
	_place_skill_foot(parts.footA, foot_a_home, stance_yaw, stance.x, stance.x * -0.38, stride_lift)
	_place_skill_foot(parts.footB, foot_b_home, stance_yaw, stance.y, stance.y * -0.52, 0.0)
	var blade := Basis(Quaternion(Vector3.BACK, pose_yaw * steel))
	var grip := to_local(parts.weapon.global_position)
	var contact := smoothstep(0.66, 1.0, skill_pose_phase) * (1.0 - smoothstep(0.0, 0.44, skill_pose_recovery))
	if skill_pose_key in [&"cleave", &"plant"] and contact > 0.0:
		blade = blend_basis(blade, _skill_floor_blade(grip.y, 0.05 * side), contact)
	if grip.y + (blade * weapon_rest * Vector3(0.0, 0.045, 0.48)).y < 0.026:
		blade = _skill_floor_blade(grip.y, atan2(blade.z.x, blade.z.z))
	parts.weapon.global_basis = global_basis * blade * weapon_rest
	hanging = hanging.lerp(Vector2(-body.x * 0.25, -body.y * side * 0.62), 1.0 - exp(-delta * 12.0))
	for accessory in accessories:
		accessory.rotation = Vector3(hanging.x, 0.0, hanging.y)
	set_face(2 if skill_pose_phase >= 0.95 and skill_pose_recovery < 0.54 else 1)
	_paint_hit()


func _skill_floor_blade(grip_height: float, heading: float) -> Basis:
	var pitch := asin(clampf((grip_height - 0.026) / Vector2(0.48, 0.045).length(), -0.99, 0.99)) + atan2(0.045, 0.48)
	return Basis(Vector3.UP, heading) * Basis(Vector3.RIGHT, pitch)


func _place_skill_foot(foot_part: MeshInstance3D, home: Vector3, stance_yaw: Basis,
		reach: float, pitch: float, lift: float) -> void:
	var basis := stance_yaw * Basis(Vector3.RIGHT, pitch)
	var sole := foot_part.get_aabb()
	var ground := minf((basis * sole.position).y, (basis * Vector3(sole.position.x, sole.position.y, sole.end.z)).y)
	var placement := stance_yaw * Vector3(home.x, 0.0, home.z + reach)
	placement.y = -ground + lift
	foot_part.global_transform = global_transform * Transform3D(basis, placement)


func _paint_hit() -> void:
	var highlight := HIT_FLASH_STRENGTH * smoothstep(0.0, 0.050, impact_time)
	if not is_equal_approx(flash, highlight):
		flash = highlight
		for surface in surfaces:
			surface.set_instance_shader_parameter(&"hit_flash", flash)



func ride_pose(origin: Vector3, reins: Vector3, world_bank: float, sit: float, slash_side: float,
		slash: float, crouch: float, flip: float, descent: float, tuck: float, delta: float, saddle_pitch: float = 0.0, sprint_lean: float = 0.0) -> void:
	mounted_offsets = true
	var windup := smoothstep(0.0, 0.25, slash)
	var swing := smoothstep(0.24, 0.59, slash)
	var settle := 1.0 - smoothstep(0.62, 1.0, slash)
	var force := windup * settle
	var impact := smoothstep(0.0, 0.14, impact_time)
	if CombatControl.is_stagger(control_state):
		match control_state:
			CombatControl.State.STAGGER_WEAK:
				impact = 0.85 * (1.0 - smoothstep(0.06, 0.15, control_elapsed))
			CombatControl.State.STAGGER:
				impact = 1.94
			CombatControl.State.STAGGER_HEAVY:
				impact = 3.39
	elif control_state == CombatControl.State.STUN:
		world_bank += 0.25 * sin(control_elapsed * 8.0)
		impact = 0.85 + sin(control_elapsed * 5.0) * 0.7
	var twist := slash_side * lerpf(-0.66, 1.12, swing) * force
	var lean := (SADDLE_UPRIGHT_LEAN + sprint_lean + saddle_pitch * (1.0 - SADDLE_PITCH_COMPENSATION)) * sit + crouch * 0.39 + tuck * 0.26 + descent * 0.65 - impact * 0.18
	var pivot := Vector3.UP * 0.38
	rig.rotation = Vector3(flip + lean, twist, world_bank - slash_side * 0.32 * force * swing)
	rig.position = to_local(origin) + pivot - rig.basis * pivot
	parts.head.rotation = Vector3(-lean * lerpf(0.43, 0.89, sit), twist * -0.24, -world_bank * 0.70)
	var leg_turn := 0.31 + 0.36 * tuck
	parts.footA.position = foot_a_home + Vector3(0.14, -0.025, 0.05) * sit
	parts.footB.position = foot_b_home + Vector3(-0.14, -0.025, 0.05) * sit
	parts.footA.rotation = Vector3(-0.76 * sit - tuck * 0.50, -0.56 * sit, leg_turn * sit)
	parts.footB.rotation = Vector3(-0.80 * sit - tuck * 0.60, 0.56 * sit, -leg_turn * sit)
	parts.armA.position = arm_a_home
	parts.armB.position = arm_b_home
	var hold := Vector3(-0.74, 0.0, 0.24) * sit + Vector3(-0.95, 0.0, 0.60) * tuck
	parts.armA.rotation = hold
	if sit > 0.1 and reins != Vector3.ZERO:
		var body_part: Node3D = parts.body
		var arm: Node3D = parts.armA
		var joint := body_part.to_local(reins) - arm_a_home
		var aim := Basis(Quaternion(arm_a_grip.normalized(), joint.normalized()))
		arm.basis = blend_basis(Basis.from_euler(hold), aim, sit * (1.0 - force * 0.46))
		arm.position += (joint - arm.basis * arm_a_grip).limit_length(0.21) * sit * (1.0 - force * 0.46)
	var shoulder := Vector3(-0.39, 0.02, -0.48)
	var blade := Basis.from_euler(Vector3(-0.07, -1.36, -1.10))
	if force > 0.0:
		var yaw := slash_side * lerpf(0.52, 2.60, swing)
		var yaw_arm := slash_side * lerpf(0.45, 1.72, swing)
		var rider_basis := rig.basis.inverse()
		var sweep_hand := rider_basis * Vector3(sin(yaw_arm), -0.04, cos(yaw_arm))
		# The hand comes forward of the chest before a cross-body sweep.
		parts.armB.position += Vector3(0.29 * maxf(slash_side, 0.0) * swing, 0.085, 0.14) * force
		var direction := rider_basis * Vector3(sin(yaw), 0.06, cos(yaw))
		var weapon_basis := Basis(Quaternion(Vector3.BACK, direction.normalized())) * Basis(Vector3.BACK, -slash_side * 1.27)
		blade = blend_basis(blade, weapon_basis, force)
		parts.armB.basis = blend_basis(Basis.from_euler(shoulder), Basis(Quaternion(Vector3.DOWN, sweep_hand.normalized())), force)
	else:
		shoulder = shoulder.lerp(Vector3(-2.54, 0.0, -0.42), maxf(crouch, tuck))
		shoulder = shoulder.lerp(Vector3(-1.24, 0.0, -0.10), descent)
		parts.armB.rotation = shoulder
		var blade_y := -1.36 * (1.0 - maxf(maxf(crouch, tuck), descent))
		blade = Basis.from_euler(Vector3(-0.07 - 0.85 * crouch - 0.44 * tuck + 0.74 * descent, blade_y, -1.10))
	parts.weapon.basis = parts.armB.basis.inverse() * blade * weapon_rest
	hanging = hanging.lerp(Vector2(-0.29 - 0.26 * tuck - 0.22 * force, -world_bank - twist * 0.42), 1.0 - exp(-delta * 12.0))
	for key in ["hairback", "tail", "tassel"]:
		parts[key].rotation = Vector3(hanging.x, 0.0, hanging.y)
	set_face(1 if crouch > 0.2 or impact > 0.0 or descent > 0.35 else (2 if force > 0.7 else 0))
	_paint_hit()

	_blend_control_pose(delta)


func leap_blade(angle: float) -> void:
	var blade_heading := Vector3.BACK.rotated(Vector3.RIGHT, angle - 0.65)
	var blade := Basis(Quaternion(Vector3.BACK, (rig.basis.inverse() * blade_heading).normalized()))
	parts.armB.basis = Basis(Quaternion(Vector3.DOWN, Vector3(-0.20, -0.32, 1.0).normalized()))
	parts.weapon.basis = parts.armB.basis.inverse() * blade * weapon_rest


func clear_hit_flash() -> void:
	impact_time = 0.0
	_paint_hit()


func weapon_tip() -> Vector3:
	return to_global(_shot_base_weapon_tip) if _shot_overlay else pose_weapon.to_global(weapon_tip_local)


static func blend_basis(from: Basis, to: Basis, weight: float) -> Basis:
	return Basis(from.get_rotation_quaternion().slerp(to.get_rotation_quaternion(), weight))
