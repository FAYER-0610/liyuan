extends RefCounted

const CombatControl = preload("res://scripts/control.gd")

var _weapon_box: AABB
var _arm_length := 0.0
var _rig_to_body := Transform3D.IDENTITY
var _body_to_rig := Transform3D.IDENTITY
var _body_rot_basis := Basis.IDENTITY
var _direct_chain := false
var _body: Node3D
var _head_tie: Node3D
var _tassel: Node3D
var _feet_placed := false
var _last_foot_hide := -1.0
var _carried_right_xform := Transform3D.IDENTITY
var _right_is_carried := false
var _idle_weapon_pos := Basis.IDENTITY
var _idle_weapon_neg := Basis.IDENTITY


func setup(unit: Node3D) -> void:
	_weapon_box = unit.pose_weapon.get_aabb()
	_arm_length = unit.pose_weapon.position.length()
	_body = unit.parts.body
	_head_tie = unit.parts.get("head_tie")
	_tassel = unit.parts.get("tassel")
	var xform := Transform3D.IDENTITY
	var cursor: Node3D = _body
	while cursor != null and cursor != unit.rig:
		xform = cursor.transform * xform
		cursor = cursor.get_parent_node_3d()
	_rig_to_body = xform
	_body_to_rig = xform.affine_inverse()
	_body_rot_basis = xform.basis.orthonormalized()
	_direct_chain = unit.pose_right.get_parent() == _body and unit.pose_weapon.get_parent() == unit.pose_right
	var carried_off := Vector3(-0.36, -0.13, 0.21)
	var carried_b := Basis(Quaternion(Vector3.DOWN, carried_off.normalized()))
	var carried_p: Vector3 = (unit.arm_b_home as Vector3) + (carried_off - carried_b * Vector3(0.0, -_arm_length, 0.0)).limit_length(0.16)
	_carried_right_xform = Transform3D(carried_b, carried_p)
	var idle_dir := Vector3(-0.54, 0.22, 0.84).normalized()
	var idle_look := Basis.looking_at(idle_dir, Vector3.UP, true)
	_idle_weapon_pos = idle_look.rotated(idle_dir, -0.7)
	_idle_weapon_neg = idle_look.rotated(idle_dir, 0.7)


func capture(_unit: Node3D) -> void:
	pass


func pose(unit: Node3D, _speed: float, delta: float) -> void:
	unit._paint_hit()
	unit._blend_control_pose(delta)


func controlled(unit: Node3D, delta: float) -> void:
	unit.pose_control(delta)


func mounted(unit: Node3D, horse: Node3D, rider: Dictionary, delta: float) -> void:
	var hide: float = rider.hide_weight
	var side: float = rider.hide_side
	var slash: float = rider.slash_age
	var slash_side: float = rider.slash_side
	var sweeping: bool = rider.sweeping
	var sweep_ready: bool = rider.skill_phase == &"sweep"
	var swing := 0.0
	var force := 0.0
	if slash >= 0.0:
		var slash_length: float = unit.attack_duration()
		if rider.skill_phase == &"dismount_slash":
			slash_length = rider.slash_duration
		elif sweeping:
			slash_length = 0.31
		var age := clampf(slash / slash_length, 0.0, 1.0)
		swing = smoothstep(0.16, 0.60, age)
		force = smoothstep(0.0, 0.22, age) * (1.0 - smoothstep(0.64, 1.0, age))
	var lean := float(sweep_ready) * 0.36 + minf(float(rider.speed), 8.4) * 0.021
	var bank: float = horse.bank + side * deg_to_rad(65.0) * hide
	var impact := 0.0
	if unit.control_state != CombatControl.State.NONE:
		impact = (1.0 - smoothstep(0.0, 0.45, unit.control_elapsed))
		lean -= 0.38 * impact
		bank += sin(unit.control_elapsed * 11.0) * impact * 0.25
	var death := 0.0
	if unit.health <= 0:
		death = smoothstep(0.0, 0.72, unit.elapsed)
		side = 1.0 if unit.control_direction.dot(unit.basis.x) >= 0.0 else -1.0
		bank += side * 1.45 * death
		lean += 0.27 * death

	var aligned_roots: bool = horse.position == unit.position and horse.rotation.y == unit.rotation.y
	var saddle: Vector3 = horse.seat_in_root() if aligned_roots else unit.to_local(horse.seat_world())
	var slide := smoothstep(0.0, 0.75, hide)
	var drop := smoothstep(0.36, 1.0, hide)
	var hip := saddle - Vector3(0.0, 0.20, 0.0) + Vector3(-0.54 * side * slide, -0.29 * drop, -0.08 * hide)
	if death > 0.0:
		hip += Vector3(-side * 0.84 * smoothstep(0.0, 0.75, death), -0.70 * smoothstep(0.30, 1.0, death), -0.12 * death)
	var twist := slash_side * lerpf(-0.32, 0.78, swing) * force
	var rig_basis := Basis.from_euler(Vector3(lean, twist, bank))
	var rig_pos := hip + Vector3(0.0, 0.23, 0.0) - rig_basis * Vector3(0.0, 0.23, 0.0)
	unit.rig.transform = Transform3D(rig_basis, rig_pos)
	unit.pose_head.rotation = Vector3(-lean * 0.65, -twist * 0.32, -bank * 0.15)
	if not _feet_placed:
		unit.pose_foot_a.position = unit.foot_a_home + Vector3(0.17, -0.022, 0.065)
		unit.pose_foot_b.position = unit.foot_b_home + Vector3(-0.17, -0.022, 0.065)
		_feet_placed = true
	if hide != _last_foot_hide:
		_last_foot_hide = hide
		unit.pose_foot_a.rotation = Vector3(-0.77 + hide * 0.34, -0.45, 0.32)
		unit.pose_foot_b.rotation = Vector3(-0.80 + hide * 0.34, 0.45, -0.32)

	var hold_a: Vector3
	if aligned_roots:
		var hold_unit: Vector3 = horse.rein_in_root()
		if hide > 0.0:
			hold_unit = hold_unit.lerp(saddle + Vector3(side * 0.12, 0.0, 0.0), hide)
		hold_a = _body_to_rig * (rig_basis.transposed() * (hold_unit - rig_pos))
	else:
		var rein := horse.rein_world() as Vector3
		var saddle_hold: Vector3 = horse.seat_world() + unit.basis.x * side * 0.12
		hold_a = _body.to_local(rein.lerp(saddle_hold, hide))
	_aim_arm(unit.pose_left, unit.arm_a_home, hold_a)

	var idle_blade := hide == 0.0 and force == 0.0 and not sweeping
	var right_xform: Transform3D
	if idle_blade:
		right_xform = _carried_right_xform
		if not _right_is_carried:
			unit.pose_right.transform = right_xform
			_right_is_carried = true
	else:
		_right_is_carried = false
		var carried := Vector3(-0.36, -0.13, 0.21) if hide == 0.0 else Vector3(-0.36, -0.13, 0.21).lerp(Vector3(-0.10, -0.12, -0.35), hide)
		var reach := carried
		var reach_w := maxf(force, float(sweeping) * 0.82) * (1.0 - hide * 0.82)
		if reach_w > 0.0:
			var extended := Vector3(slash_side * 0.39, -0.06, lerpf(0.23, 0.03, swing))
			reach = carried.lerp(extended, reach_w)
		var hand: Vector3 = unit.arm_b_home + reach
		if slash_side > 0.0 and force > 0.0:
			hand.x += slash_side * force * 0.20
			hand.z += slash_side * force * 0.22
		right_xform = _aim_arm(unit.pose_right, unit.arm_b_home, hand)
	if _direct_chain:
		var weapon_in_unit: Basis
		if idle_blade:
			weapon_in_unit = _idle_weapon_pos if slash_side > 0.0 else _idle_weapon_neg
		else:
			var blade := Vector3(slash_side * 0.93, 0.12, 0.36) if sweeping else Vector3(-0.54, 0.22, 0.84)
			if force > 0.0:
				var sweep_heading := slash_side * lerpf(0.55, 2.16, swing)
				blade = blade.lerp(Vector3(sin(sweep_heading), 0.13, cos(sweep_heading)), force)
			if hide > 0.0:
				blade = blade.lerp(Vector3(0.0, 0.07, -1.0), hide * (1.0 - force))
			var dir_local := blade.normalized()
			weapon_in_unit = Basis.looking_at(dir_local, Vector3.UP, true).rotated(dir_local, -0.7 * slash_side)
		var right_in_unit := rig_basis * _body_rot_basis * right_xform.basis
		var weapon_local_basis: Basis = right_in_unit.transposed() * weapon_in_unit * (unit.weapon_rest as Basis)
		unit.pose_weapon.basis = weapon_local_basis
		if not idle_blade or death > 0.0 or impact > 0.0:
			var body_in_unit := Transform3D(rig_basis, rig_pos) * _rig_to_body
			var weapon_xform := body_in_unit * right_xform * Transform3D(weapon_local_basis, unit.pose_weapon.position as Vector3)
			var low_y := unit.position.y + (weapon_xform * _weapon_box.position).y
			var wb := weapon_xform.basis
			low_y += minf(wb.x.y, 0.0) * _weapon_box.size.x + minf(wb.y.y, 0.0) * _weapon_box.size.y + minf(wb.z.y, 0.0) * _weapon_box.size.z
			if low_y < 0.025:
				unit.rig.position.y = rig_pos.y + (0.025 - low_y)
	else:
		var blade := Vector3(slash_side * 0.93, 0.12, 0.36) if sweeping else Vector3(-0.54, 0.22, 0.84)
		if force > 0.0:
			var sweep_heading := slash_side * lerpf(0.55, 2.16, swing)
			blade = blade.lerp(Vector3(sin(sweep_heading), 0.13, cos(sweep_heading)), force)
		if hide > 0.0:
			blade = blade.lerp(Vector3(0.0, 0.07, -1.0), hide * (1.0 - force))
		var root_direction: Vector3 = unit.basis * blade.normalized()
		var weapon_global := Basis.looking_at(root_direction, Vector3.UP, true).rotated(root_direction, -0.7 * slash_side)
		unit.pose_weapon.basis = unit.pose_right.global_basis.inverse() * weapon_global * unit.weapon_rest
		_keep_blade_above_ground(unit)

	var tie := Vector3(-0.06 - minf(float(rider.speed), 8.4) * 0.045, 0.0, -bank * 0.55)
	if _head_tie:
		_head_tie.rotation = tie
	if _tassel:
		_tassel.rotation = tie * 1.7 + Vector3(-force * 0.24, 0.0, twist)
	unit.set_face(1 if hide > 0.45 or impact > 0.0 else (2 if force > 0.65 else 0))
	unit._paint_hit()


func _aim_arm(arm: Node3D, shoulder: Vector3, hand: Vector3) -> Transform3D:
	var offset := hand - shoulder
	var basis := Basis(Quaternion(Vector3.DOWN, offset.normalized())) if not offset.is_zero_approx() else Basis.IDENTITY
	var pos := shoulder + (offset - basis * Vector3(0.0, -_arm_length, 0.0)).limit_length(0.16)
	var xform := Transform3D(basis, pos)
	arm.transform = xform
	return xform


func _keep_blade_above_ground(unit: Node3D) -> void:
	var weapon: Node3D = unit.pose_weapon
	var transform := weapon.global_transform
	var low := transform * _weapon_box.position
	var far := transform.basis
	low.y += minf(far.x.y, 0.0) * _weapon_box.size.x + minf(far.y.y, 0.0) * _weapon_box.size.y + minf(far.z.y, 0.0) * _weapon_box.size.z
	if low.y < 0.025:
		unit.rig.position.y += 0.025 - low.y
