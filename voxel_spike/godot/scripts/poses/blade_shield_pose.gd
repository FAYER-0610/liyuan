extends RefCounted

const Unit = preload("res://scripts/unit.gd")
const FLOOR_CLEARANCE := 0.050
const BODY_CLEARANCE := 0.020
const OUTLINE_ALLOWANCE := 0.013
const BODY_FORWARD := Vector3.BACK

var weapon_bounds: AABB
var shield_bounds: AABB
var stationary := false
var body_bounds := AABB()
var last_phase: StringName
var last_action: Unit.Action = Unit.Action.IDLE


func setup(unit: Unit) -> void:
	var weapon: MeshInstance3D = unit.pose_weapon
	var shield: MeshInstance3D = unit.shield
	weapon_bounds = weapon.get_aabb().grow(OUTLINE_ALLOWANCE)
	shield_bounds = shield.get_aabb().grow(OUTLINE_ALLOWANCE)
	body_bounds = unit.parts.body.get_aabb().grow(OUTLINE_ALLOWANCE)


func pose(unit: Unit, speed: float, delta: float) -> void:
	var mode := unit.pose_phase
	var attacking := unit.action == Unit.Action.ATTACK
	var still := speed <= 0.0001 and not attacking and unit.pose_blend_remaining <= 0.0 \
		and mode in [&"FOLLOW", &"RING_INNER", &"RING_OUTER"]
	if still and stationary and mode == last_phase:
		if unit.impact_time > 0.0 or unit.flash > 0.0:
			unit._paint_hit()
		return
	stationary = still
	if mode != last_phase or unit.action != last_action and attacking:
		if last_phase != &"" and unit.pose_blend_remaining <= 0.0:
			unit.start_action_blend(0.08)
		last_phase = mode
	last_action = unit.action
	var motion := clampf(speed / unit.run_speed, 0.0, 1.0)
	unit.gait += delta * speed * 6.1
	var swing := sin(unit.gait) * motion
	var lean := 0.05 + 0.14 * motion
	var turn := 0.0
	var height := absf(swing) * 0.036
	var crouch := 0.0
	var blade := Vector3(-0.28, 0.59, 0.75)
	var sword_arm := Vector3(-0.48 + swing * 0.28, 0.0, -0.52)
	var shield_arm := Vector3(-0.66 - swing * 0.18, 0.0, 0.45)
	var shield_yaw := 0.20
	var shield_pitch := 0.06
	var face_index := 0
	var attack_arc := attacking or mode == &"ROLL_SLASH"
	if attack_arc:
		var duration := unit.attack_duration() if attacking else 0.12
		var progress := smoothstep(0.0, duration, unit.elapsed if attacking else unit.pose_phase_age)
		blade = Vector3(lerpf(-0.78, 0.66, progress), lerpf(0.06, 0.67, progress), 0.83)
		sword_arm = Vector3(-1.10 - 0.53 * progress, 0.02, -0.48)
		shield_arm = Vector3(-0.51, 0.10, 0.79)
		turn = lerpf(-0.30, 0.29, progress)
		face_index = 1
	match mode:
		&"ROLL_WINDUP":
			crouch = smoothstep(0.0, 0.20, unit.pose_phase_age)
			lean = lerpf(lean, 0.62, crouch)
			blade = Vector3(-0.39, 0.45, -0.80)
			face_index = 1
		&"ROLL_ROLL":
			crouch = 1.0
			lean = 0.62 + TAU * unit.pose_phase_age / 0.72
			blade = Vector3(-0.46, 0.45, -0.77)
			sword_arm = Vector3(-0.12, 0.0, -0.64)
			shield_arm = Vector3(-1.20, 0.0, 0.40)
			shield_pitch = 0.76
			face_index = 1
		&"ROLL_SETTLE":
			crouch = 1.0 - smoothstep(0.0, 0.10, unit.pose_phase_age)
			lean = lerpf(lean, 0.63, crouch)
			blade = Vector3(-0.50, 0.40, -0.77)
			face_index = 1
		&"SHIELD_WINDUP", &"SHIELD_GUARDING", &"SHIELD_RECOVER":
			var guard_weight := 1.0
			if mode == &"SHIELD_WINDUP":
				guard_weight = smoothstep(0.0, 0.20, unit.pose_phase_age)
			elif mode == &"SHIELD_RECOVER":
				guard_weight = 1.0 - smoothstep(0.0, 0.20, unit.pose_phase_age)
			crouch = 0.48 * guard_weight
			turn = deg_to_rad(25.0) * guard_weight
			lean = lerpf(lean, 0.15, guard_weight)
			blade = blade.lerp(Vector3(-0.52, 0.39, -0.75), guard_weight)
			shield_arm = shield_arm.lerp(Vector3(-1.37, 0.0, 0.28), guard_weight)
			shield_yaw = lerpf(shield_yaw, -deg_to_rad(42.0), guard_weight)
			face_index = 1
	var root_basis := Basis.from_euler(Vector3(lean, turn, swing * 0.035))
	var pivot := Vector3.UP * (0.53 if mode == &"ROLL_ROLL" else 0.41)
	if mode == &"ROLL_ROLL":
		blade = root_basis.inverse() * Vector3(-0.77, 0.25, -0.58)
	unit.rig.transform = Transform3D(root_basis, pivot - root_basis * pivot + Vector3.UP * (height - crouch * 0.035))
	unit.pose_head.position = unit.head_home - Vector3.UP * (0.15 * crouch)
	unit.pose_head.basis = Basis(Vector3.UP, -turn * 0.58)
	unit.pose_right.transform = Transform3D(Basis.from_euler(sword_arm), unit.arm_b_home)
	unit.pose_left.transform = Transform3D(Basis.from_euler(shield_arm), unit.arm_a_home)
	unit.pose_weapon.basis = unit.pose_right.basis.inverse() * Basis.looking_at(blade, Vector3.UP, true)
	unit.shield.transform = Transform3D(unit.pose_left.basis.inverse() * Basis.from_euler(Vector3(shield_pitch, shield_yaw, 0.0)), unit.shield_origin)
	_feet(unit, swing, crouch, attack_arc)
	unit.set_face(face_index)
	if unit.pose_blend_remaining > 0.0:
		unit._blend_control_pose(delta)
	_keep_clear(unit, BODY_FORWARD if attack_arc else Vector3.LEFT)
	if unit.impact_time > 0.0 or unit.flash > 0.0:
		unit._paint_hit()


func _feet(unit: Unit, swing: float, crouch: float, attack_arc: bool) -> void:
	var stride := swing * (1.0 - crouch)
	var right_lead := 0.12 if attack_arc else 0.0
	unit.pose_foot_a.transform = Transform3D(Basis(Vector3.RIGHT, stride * 0.76),
		unit.foot_a_home + Vector3(0.04 * crouch, maxf(0.0, stride) * 0.085 + crouch * 0.08,
			-stride * 0.18 - 0.07 * crouch))
	unit.pose_foot_b.transform = Transform3D(Basis(Vector3.RIGHT, -stride * 0.76),
		unit.foot_b_home + Vector3(-0.04 * crouch, maxf(0.0, -stride) * 0.085 + crouch * 0.08,
			stride * 0.18 + right_lead - 0.07 * crouch))


func controlled(unit: Unit, delta: float) -> void:
	stationary = false
	last_phase = &""
	unit.pose_control(delta)
	_keep_clear(unit, Vector3.LEFT)


func prepare_control(unit: Unit, sample_changed: bool) -> bool:
	if sample_changed:
		unit.pose_head.position = unit.head_home
	return sample_changed


func adjust_control(unit: Unit, _sample: Unit.ControlPose.Sample) -> void:
	_reaction_equipment(unit)


func after_control_blend(unit: Unit) -> void:
	_keep_clear(unit, Vector3.LEFT)


func capture(_unit: Unit) -> void:
	pass


func death(unit: Unit) -> void:
	_reaction_equipment(unit)
	_keep_clear(unit, Vector3.LEFT)


func _reaction_equipment(unit: Unit) -> void:
	unit.pose_right.position = unit.arm_b_home
	unit.pose_left.position = unit.arm_a_home
	var blade := Vector3(-0.54, 0.20, 0.82)
	unit.pose_weapon.basis = unit.pose_right.basis.inverse() * Basis.looking_at(blade, Vector3.UP, true)
	unit.shield.transform = Transform3D(unit.pose_left.basis.inverse() * Basis(Vector3.UP, -0.26), unit.shield_origin)


func _keep_clear(unit: Unit, blade_plane: Vector3) -> void:
	_clear_equipment(unit.pose_right, unit.pose_weapon, weapon_bounds, blade_plane)
	_clear_equipment(unit.pose_left, unit.shield, shield_bounds, BODY_FORWARD)
	var sword := _projected_min(unit._shot_local_transform(unit.pose_weapon), weapon_bounds, Vector3.UP)
	var shield := _projected_min(unit._shot_local_transform(unit.shield), shield_bounds, Vector3.UP)
	var correction := FLOOR_CLEARANCE - minf(sword, shield)
	if correction > 0.0:
		unit.rig.position.y += correction


func _clear_equipment(arm: Node3D, equipment: Node3D, bounds: AABB, axis: Vector3) -> void:
	var lowest := _projected_min(arm.transform * equipment.transform, bounds, axis)
	var support := body_bounds.get_support(axis).dot(axis)
	if lowest < support + BODY_CLEARANCE:
		arm.position += axis * (support + BODY_CLEARANCE - lowest)


func _projected_min(transform: Transform3D, bounds: AABB, axis: Vector3) -> float:
	var projected_axis := transform.basis.transposed() * axis
	return transform.origin.dot(axis) + bounds.get_center().dot(projected_axis) \
		- (bounds.size * 0.5).dot(projected_axis.abs())
