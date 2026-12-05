extends RefCounted

const Unit = preload("res://scripts/unit.gd")
const FORE_GRIP := Vector3(0.0, -0.028, 0.21)
const MAGAZINE_LIFT := Vector3(0.0, 0.112, 0.0)
const SHOT_RECOIL_TIME := 0.06

var magazine: MeshInstance3D
var magazine_home := Vector3.ZERO
var weapon_bounds: AABB
var magazine_bounds: AABB
var body_front := 0.0
var idle_pose := false
var arm_length := 0.14


func setup(unit: Unit) -> void:
	magazine = unit.parts.magazine
	magazine_home = magazine.position
	arm_length = -unit.pose_weapon.position.y
	weapon_bounds = unit.parts.weapon.get_aabb()
	magazine_bounds = magazine.get_aabb()
	body_front = (unit.parts.body as MeshInstance3D).get_aabb().end.z


func controlled(unit: Unit, delta: float) -> void:
	unit.pose_control(delta)
	idle_pose = false
	stow(unit)


func prepare_control(unit: Unit, _sample_changed: bool) -> bool:
	return unit.mounted_offsets or unit.skill_pose_offsets or unit.foot_jump_offsets


func adjust_control(_unit: Unit, _sample: Unit.ControlPose.Sample) -> void:
	pass


func after_control_blend(_unit: Unit) -> void:
	pass


func capture(_unit: Unit) -> void:
	pass


func death(unit: Unit) -> void:
	idle_pose = false
	if unit.visible:
		stow(unit)


func pose(unit: Unit, speed: float, delta: float) -> void:
	var idle := unit.pose_phase == &"" and speed < 0.001 and unit.shot_recoil_age >= SHOT_RECOIL_TIME and unit.kneel_weight == 0.0 \
		and unit.windup_weight == 0.0 and unit.reload_reach == 0.0 and unit.aim_yaw == 0.0 and unit.aim_pitch == 0.0 \
		and unit.action != Unit.Action.ATTACK and unit.pose_blend_remaining <= 0.0
	if idle and idle_pose:
		if unit.flash > 0.0:
			unit._paint_hit()
		return
	idle_pose = idle
	var motion := clampf(speed / unit.run_speed, 0.0, 1.0)
	unit.gait += delta * speed * 7.0
	var step := sin(unit.gait) * motion
	var kneel := unit.kneel_weight
	var hips := Vector3.UP * 0.24
	unit.rig.basis = Basis.from_euler(Vector3(0.05 + 0.13 * motion + kneel * 0.12, unit.aim_yaw, 0.0))
	unit.rig.position = hips - unit.rig.basis * hips + Vector3.UP * (absf(step) * 0.038 - 0.14 * kneel)
	unit.pose_head.rotation = Vector3(-0.10 * kneel, -0.18 * unit.aim_yaw, 0.0)
	unit.pose_foot_a.position = unit.foot_a_home + Vector3(0.015, 0.13, 0.12) * kneel + Vector3.UP * maxf(0.0, step) * 0.05
	unit.pose_foot_b.position = unit.foot_b_home + Vector3(-0.015, 0.043, -0.12) * kneel - Vector3.UP * minf(0.0, step) * 0.05
	unit.pose_foot_a.rotation = Vector3(step * 0.83 - kneel * 0.10, 0.0, 0.0)
	unit.pose_foot_b.rotation = Vector3(-step * 0.83 + kneel * 1.12, 0.0, 0.0)
	if unit.pose_phase == &"aimed_release":
		var planted := Basis(Vector3.UP, -unit.aim_yaw)
		unit.pose_foot_a.transform = Transform3D(planted, Vector3.ZERO) * unit.pose_foot_a.transform
		unit.pose_foot_b.transform = Transform3D(planted, Vector3.ZERO) * unit.pose_foot_b.transform
	var carry := smoothstep(0.23, unit.run_speed, speed) * (1.0 - kneel)
	var kick := 0.043 * maxf(0.0, 1.0 - unit.shot_recoil_age / SHOT_RECOIL_TIME)
	var strike_pose := sin(PI * clampf(unit.elapsed / unit.attack_duration(), 0.0, 1.0)) if unit.action == Unit.Action.ATTACK else 0.0
	var tilt := Basis.from_euler(Vector3(-0.32 * carry - 0.50 * strike_pose, 0.57 * carry + 0.65 * strike_pose, -0.22 * carry))
	var grip := Vector3(-0.105, 0.414, 0.284 - kick + 0.105 * strike_pose)
	var bow := Transform3D(tilt, grip)
	if unit.pose_phase == &"aimed_release":
		var facing := Basis(Vector3.UP, unit.aim_yaw) * Basis(Vector3.RIGHT, -unit.aim_pitch)
		bow.basis = unit.rig.basis.inverse() * facing
	if kneel > 0.0:
		# Level the muzzle with the 0.4 m ground shot while the torso pitches down.
		var low_bow := Transform3D(Basis.IDENTITY, Vector3(-0.105, 0.365 - unit.position.y, 0.30 - kick))
		bow = bow.interpolate_with(unit.rig.transform.affine_inverse() * low_bow, kneel)
	_place(unit, bow, unit.windup_weight, unit.reload_reach,
		MAGAZINE_LIFT * unit.magazine_out + Vector3.RIGHT * (0.13 * unit.reload_side))
	unit.set_face(1 if kneel > 0.5 or unit.windup_weight > 0.0 or strike_pose > 0.0 else 0)
	unit._paint_hit()
	if unit.pose_blend_remaining > 0.0:
		unit._blend_control_pose(delta)
		_keep_clear(unit)


func stow(unit: Unit) -> void:
	unit.magazine_out = 0.0
	var tilt := Basis.from_euler(Vector3(-0.13, 0.28, -0.27))
	_place(unit, Transform3D(tilt, Vector3(-0.11, 0.27, 0.29)), 0.0, 0.0, Vector3.ZERO)


func _place(unit: Unit, bow: Transform3D, pull: float, left_reach: float, magazine_offset: Vector3) -> void:
	magazine.position = magazine_home + magazine_offset
	bow = _clear_transform(unit, bow)
	var stock_hand := bow.origin
	stock_hand = stock_hand.lerp(bow * Vector3(-0.037, 0.092, 0.036), pull)
	unit.pose_right.transform = _aim_arm(unit.arm_b_home, stock_hand, arm_length)
	unit.pose_weapon.transform = unit.pose_right.transform.affine_inverse() * bow
	var magazine_handle := magazine.position + Vector3(0.039, 0.065, 0.017)
	var fore := FORE_GRIP.lerp(magazine_handle, left_reach)
	unit.pose_left.transform = _aim_arm(unit.arm_a_home, bow * fore, arm_length)


func _keep_clear(unit: Unit) -> void:
	var bow := _clear_transform(unit, unit.pose_right.transform * unit.pose_weapon.transform)
	unit.pose_weapon.transform = unit.pose_right.transform.affine_inverse() * bow


func _clear_transform(unit: Unit, bow: Transform3D) -> Transform3D:
	var bow_box := bow * weapon_bounds
	var magazine_box := (bow * magazine.transform) * magazine_bounds
	var front := minf(bow_box.position.z, magazine_box.position.z)
	bow.origin.z += maxf(0.0, body_front + 0.015 - front)
	var model_space := unit.pose_right.get_parent_node_3d().global_transform
	var world_bow := model_space * bow
	var low := minf((world_bow * weapon_bounds).position.y,
		((world_bow * magazine.transform) * magazine_bounds).position.y)
	if low < 0.018:
		var lift := (model_space.basis.inverse() * Vector3.UP) * (0.018 - low)
		bow.origin += lift
		# If the torso faces down, lifting the bow also moves it back toward
		# the body. Restore the separation along the horizontal plane.
		var forward := model_space.basis.z.slide(Vector3.UP)
		if lift.z < 0.0 and forward.length_squared() > 0.0001:
			var lateral := forward * (-lift.z / forward.length_squared())
			bow.origin += model_space.basis.inverse() * lateral
	return bow


func _aim_arm(shoulder: Vector3, hand: Vector3, arm_length: float) -> Transform3D:
	var offset := hand - shoulder
	var aim := offset.normalized()
	var arm := Basis(Quaternion(Vector3.DOWN, aim))
	arm.y *= maxf(offset.length() / arm_length, 0.001)
	return Transform3D(arm, shoulder)
