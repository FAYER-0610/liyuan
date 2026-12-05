extends RefCounted

const Unit = preload("res://scripts/unit.gd")
const Profile = preload("res://scripts/regiment_profile.gd")
const STANCES := [&"FOLLOW", &"RING_OUTER", &"RING_INNER", &"BRACE", &"ADVANCE"]
const ADVANCE_CLEARANCE := 0.16
const BUTT := Vector3(0.0, 0.0, -0.532)
# The imported kite has its painted face along local +X and its point along -Y.
const SHIELD_TIP := Vector3(0.175, -0.385, -0.105)
const SHIELD_GRIP := Vector3(0.145, -0.02, -0.161)
const SHIELD_ANGLE := deg_to_rad(44.8)

var stationary_key := -1
var stationary_height := 0.0
var stationary_brace := -1.0
var feet_adjusted := false
var pose_key := -1
var shaft_from := Transform3D.IDENTITY
var advance_blend := false


func setup(_unit: Unit) -> void:
	pass


func controlled(unit: Unit, delta: float) -> void:
	stationary_key = -1
	var started := Time.get_ticks_usec() if unit.regiment_profile else 0
	unit.pose_control(delta)
	_keep_above_ground(unit)
	if started:
		unit.regiment_profile.add(Profile.Part.SPEAR_POSE, started)


func prepare_control(unit: Unit, sample_changed: bool) -> bool:
	var reset := unit.mounted_offsets or unit.skill_pose_offsets or unit.foot_jump_offsets or sample_changed
	if reset:
		unit.pose_head.position = unit.head_home
	return reset


func adjust_control(unit: Unit, sample: Unit.ControlPose.Sample) -> void:
	# Keep the reaction clip's joints, carrying the shaft clear of the helmet and torso.
	unit.pose_right.position = unit.arm_b_home + Vector3.LEFT * 0.045
	unit.pose_right.basis = sample.right
	unit.pose_weapon.basis = sample.weapon
	_adjust_reaction(unit)


func after_control_blend(unit: Unit) -> void:
	_adjust_reaction(unit)


func capture(unit: Unit) -> void:
	advance_blend = false
	shaft_from = unit.pose_right.transform * unit.pose_weapon.transform


func death(unit: Unit) -> void:
	stationary_key = -1
	_adjust_reaction(unit)
	_keep_above_ground(unit)


func pose(unit: Unit, speed: float, delta: float) -> void:
	var motion := clampf(speed / unit.run_speed, 0.0, 1.0)
	var attacking := unit.action == Unit.Action.ATTACK
	var brace := unit.spear_brace_weight
	var ring_brace := brace > 0.0 and unit.spear_brace_shield_width > 1.0
	var inner_brace := unit.spear_brace_inner_lane < INF
	var mode := STANCES.find(unit.pose_phase) * 4
	if unit.pose_phase == &"FOLLOW":
		mode += 2 if unit.ai_target != null or attacking else (1 if speed > 0.23 else 0)
	if mode != pose_key:
		if pose_key >= 0 and (unit.pose_blend_remaining <= 0.0 or advance_blend):
			var continuing_advance_blend := advance_blend and unit.pose_blend_remaining > 0.0
			unit._capture_pose_transition(0.15)
			advance_blend = continuing_advance_blend or unit.pose_phase == &"ADVANCE" or pose_key == STANCES.find(&"ADVANCE") * 4
		pose_key = mode
	var readiness := smoothstep(0.0, 0.16, unit.clock - unit.guard_hit_at) if unit.clock - unit.guard_hit_at < 0.16 else 1.0
	var block := 1.0 - readiness
	if speed <= 0.0001 and not attacking and block == 0.0 and unit.pose_blend_remaining <= 0.0:
		var height := unit.position.y
		if stationary_key == mode and is_equal_approx(stationary_height, height) \
				and is_equal_approx(stationary_brace, unit.spear_brace_weight):
			if unit.impact_time > 0.0 or unit.flash > 0.0:
				unit._paint_hit()
			return
		stationary_key = mode
		stationary_height = height
		stationary_brace = unit.spear_brace_weight
	else:
		stationary_key = -1

	unit.gait += delta * speed * 6.0
	var cycle := sin(unit.gait)
	var lean := 0.04 + 0.11 * motion
	var drop := 0.0
	var carry := Vector3.UP
	var right := Vector3(-2.17, 0.0, -0.18)
	var left := Vector3(-0.58, 0.0, -0.26)
	var right_shift := Vector3(-0.12, 0.097, 0.02)
	var left_shift := Vector3.ZERO
	var shield_yaw := -0.98
	var shield_pitch := 0.0
	var shield_grip := unit.shield_origin
	match unit.pose_phase:
		&"FOLLOW":
			if mode == 1:
				carry = Vector3(0.0, 1.0, -1.0)
				right = Vector3(-1.43, 0.0, -0.28)
				right_shift.y = 0.085
			elif mode == 2:
				carry = Vector3(-0.025, 0.07, 1.0)
				right = Vector3(-2.27, 0.0, -0.12)
				right_shift = Vector3(-0.112, 0.11, 0.01)
				left = Vector3(-0.96, 0.0, 0.69)
				shield_yaw = -PI / 2.0
		&"RING_INNER":
			lean = 0.17
			carry = Vector3(0.08, 0.16, 1)
			right = Vector3(-2.21, 0.0, -0.17)
			right_shift = Vector3(-0.11, 0.14, 0.07)
			left = Vector3(-2.43, 0.0, 0.65)
			left_shift = Vector3(-0.035, 0.17, 0.11)
			shield_grip += Vector3.DOWN * 0.09
			shield_yaw = -PI / 2.0
			shield_pitch = 0.37
		&"RING_OUTER":
			lean = 0.16
			drop = 0.065
			carry = Vector3(-0.06, 0.0, 1)
			right = Vector3(-1.44, 0.0, -0.08)
			right_shift.y = 0.025
			left = Vector3(-1.37, 0.0, 0.60)
			shield_yaw = -PI / 2.0
			shield_pitch = 0.34906585
		&"BRACE":
			lean = lerpf(lean, 0.24, brace)
			drop = 0.325 * brace
			carry = carry.lerp(Vector3(-0.025, 0.198, 1.0), brace)
			right = right.lerp(Vector3(-1.55, 0.0, -0.14), brace)
			right_shift = right_shift.lerp(Vector3(-0.127, 0.122, 0.06), brace)
		&"ADVANCE":
			lean = 0.14
			carry = Vector3(0.0, 1.0, -1.0)
			right = Vector3(-1.43, 0.0, -0.28)
			right_shift.y = 0.085
			left = Vector3(-1.31, 0.0, 0.65)
			left_shift = Vector3(0.0, 0.08, 0.10)
			shield_yaw = -PI / 2.0
	var extension := 0.0
	if attacking:
		extension = smoothstep(0.0, unit.attack_release(), unit.elapsed) * (1.0 - smoothstep(unit.attack_release(), unit.attack_duration(), unit.elapsed))
		right_shift.z += extension * 0.14
		right.x = lerpf(right.x, -1.56, extension)
		right_shift.y += extension * 0.05
		carry = carry.lerp(Vector3(-0.025, 0.17 if unit.spear_braced else 0.025, 1), extension)
		lean += 0.09 * extension * (1.0 - brace)
	if ring_brace:
		carry = carry.lerp(Vector3(-0.025, 0.009 if inner_brace else 0.165, 1.0), brace)
	var aimed_thrust := unit.spear_braced and extension > 0.0 and not unit.spear_brace_target.is_zero_approx()
	var aim_yaw := clampf(atan2(unit.spear_brace_target.x, unit.spear_brace_target.z), -unit.brace_aim_limit, unit.brace_aim_limit) if aimed_thrust else 0.0
	var thrust_yaw := aim_yaw * extension
	var under_shield := smoothstep(0.0, 0.40, extension) * smoothstep(0.0, deg_to_rad(20.0), absf(aim_yaw))
	if not is_zero_approx(thrust_yaw):
		carry.x *= 1.0 - extension
		carry.y = lerpf(carry.y, 0.009 if ring_brace and inner_brace else 0.040, under_shield)
		carry = carry.rotated(Vector3.UP, thrust_yaw)
	left_shift.z += block * 0.12
	shield_yaw = lerpf(shield_yaw, -PI / 2.0, block)
	unit.rig.rotation = Vector3(lean, cycle * motion * 0.05, 0.0)
	var pivot := Vector3.UP * 0.41
	unit.rig.position = pivot - unit.rig.basis * pivot + Vector3.UP * (motion * absf(cos(unit.gait)) * 0.04 - drop)
	var tuck := Vector3.BACK * (0.23 * brace)
	unit.rig.position -= tuck
	unit.pose_head.rotation = Vector3(-lean * 0.65, 0, 0)
	var planted_feet := Vector3.ZERO
	if brace > 0.0 or feet_adjusted:
		var root_inverse := unit.rig.basis.transposed()
		unit.pose_head.position = unit.head_home - root_inverse * Vector3(0, 0.045, 0.045) * brace
		planted_feet = root_inverse * tuck
	unit.pose_right.position = unit.arm_b_home + right_shift + planted_feet
	unit.pose_left.position = unit.arm_a_home + left_shift
	unit.pose_right.rotation = right
	unit.pose_left.rotation = left
	if unit.spear_brace_weight > 0.0 or feet_adjusted:
		unit.pose_foot_a.position = unit.foot_a_home + Vector3(0.07, 0.31, 0.09) * brace + planted_feet
		unit.pose_foot_b.position = unit.foot_b_home + Vector3(-0.07, 0.31, -0.10) * brace + planted_feet
		feet_adjusted = unit.spear_brace_weight > 0.0
	unit.pose_foot_a.rotation.x = cycle * motion * 1.19 - drop * 2.2
	unit.pose_foot_b.rotation.x = -cycle * motion * 1.19 + drop * 2.2
	if not is_zero_approx(thrust_yaw):
		unit.pose_right.basis = unit.rig.basis.transposed() * Basis(Vector3.UP, thrust_yaw) * unit.rig.basis * unit.pose_right.basis
	unit.pose_weapon.basis = unit.pose_right.basis.inverse() * Basis(Quaternion(Vector3.BACK, (unit.rig.basis.inverse() * carry).normalized())) * unit.weapon_rest
	if ring_brace:
		# The inner spears pass close to the ground through gaps in the outer rank.
		var shaft := carry.normalized()
		var lane := unit.spear_brace_inner_lane if inner_brace else -0.433
		var butt := Vector3(lane, 0.025, -0.27)
		var grip := butt + shaft * (-BUTT.z + 0.15 * extension)
		var hand_at := unit.rig.transform * unit.pose_right.transform * unit.pose_weapon.position
		unit.pose_right.position += unit.rig.basis.transposed() * (grip - hand_at) * brace
	if aimed_thrust:
		# Follow through toward the near side of the target without moving the unit.shield.
		var shaft_pose := unit.rig.transform * unit.pose_right.transform * unit.pose_weapon.transform
		var tip := shaft_pose * unit.weapon_tip_local
		var butt := shaft_pose * BUTT
		var contact := unit.spear_brace_target - unit.spear_brace_target.normalized() * 0.24
		var reach := Vector3(contact.x - tip.x, 0.0, contact.z - tip.z).limit_length(0.30)
		reach *= extension
		reach.y = (0.025 - butt.y) * under_shield
		unit.pose_right.position += unit.rig.basis.transposed() * reach
	unit.shield.basis = unit.pose_left.basis.inverse() * unit.rig.basis.inverse() * Basis(Vector3.RIGHT, shield_pitch) * Basis(Vector3.UP, shield_yaw)
	unit.shield.position = shield_grip
	if unit.spear_brace_weight > 0.0:
		_pose_shield(unit, unit.spear_brace_weight)
	unit.set_face(2 if attacking else 0)
	unit._paint_hit()
	_blend(unit, delta)
	_keep_above_ground(unit)


func _blend(unit: Unit, delta: float) -> void:
	if not advance_blend or unit.pose_blend_remaining <= 0.0:
		unit._blend_control_pose(delta)
		return
	var target := unit.pose_right.transform * unit.pose_weapon.transform
	unit._blend_control_pose(delta)
	var weight := 1.0 - smoothstep(0.0, unit.pose_blend_duration, unit.pose_blend_remaining)
	# Move the grip out past the shoulder as the shaft sweeps between poses.
	# Interpolate the shaft independently and reach toward it with the arm.
	var held := shaft_from.interpolate_with(target, weight)
	held.origin.x -= ADVANCE_CLEARANCE * sin(PI * weight)
	if unit.pose_blend_remaining > 0.0:
		# Raise the grip when the shaft passes upright so the ground clamp
		# cannot flip its horizontal direction as the tip crosses vertical.
		var shoulder_parent := unit.pose_right.get_parent_node_3d().global_transform
		var shaft := shoulder_parent * held
		var bottom := shaft.origin.y + minf(shaft.basis.z.y * unit.weapon_tip_local.z, shaft.basis.z.y * BUTT.z)
		if bottom < 0.019:
			held.origin += shoulder_parent.basis.inverse() * (Vector3.UP * (0.019 - bottom))
	var hand := unit.pose_right.basis * unit.pose_weapon.position
	var reach := held.origin - unit.pose_right.position
	if not hand.is_zero_approx() and not reach.is_zero_approx():
		unit.pose_right.basis = Basis(Quaternion(hand.normalized(), reach.normalized())) * unit.pose_right.basis
	unit.pose_right.position = held.origin - unit.pose_right.basis * unit.pose_weapon.position
	unit.pose_weapon.basis = unit.pose_right.basis.transposed() * held.basis


func _pose_shield(unit: Unit, weight: float) -> void:
	var sine := sin(SHIELD_ANGLE)
	var cosine := cos(SHIELD_ANGLE)
	var panel := Basis(Vector3(0, cosine, sine), Vector3(0, sine, -cosine) * 0.96,
		Vector3.LEFT * unit.spear_brace_shield_width)
	var planted := Transform3D(panel, Vector3(0, 0.012, 0.40) - panel * SHIELD_TIP)
	var parent := unit.pose_left.get_parent_node_3d()
	var target := parent.global_transform.affine_inverse() * unit.global_transform * planted
	var held := (unit.pose_left.transform * unit.shield.transform).interpolate_with(target, weight)
	var grip := target * SHIELD_GRIP
	var arm := Basis(Quaternion(Vector3.DOWN, unit.arm_a_home.direction_to(grip)))
	var hand := Vector3.DOWN * 0.125
	var reach := Transform3D(arm, grip - arm * hand)
	unit.pose_left.transform = unit.pose_left.transform.interpolate_with(reach, weight)
	unit.shield.transform = unit.pose_left.transform.affine_inverse() * held


func _keep_above_ground(unit: Unit) -> void:
	var h := unit.pose_weapon.global_position.y - 0.018
	var axis := unit.pose_weapon.to_global(unit.weapon_tip_local) - unit.pose_weapon.global_position
	var shaft_scale := axis.length() / unit.weapon_tip_local.z
	var inclination := axis.normalized()
	var limit_up := clampf(h / (-BUTT.z * shaft_scale), 0.0, 1.0)
	var limit_down := -clampf(h / (unit.weapon_tip_local.z * shaft_scale), 0.0, 1.0)
	var corrected := clampf(inclination.y, limit_down, limit_up)
	if not is_equal_approx(corrected, inclination.y):
		var flat := Vector3(inclination.x, 0.0, inclination.z).normalized()
		if flat.is_zero_approx():
			flat = -unit.basis.x
		var target := flat * sqrt(1.0 - corrected * corrected) + Vector3.UP * corrected
		unit.pose_weapon.global_basis = Basis(Quaternion(inclination, target)) * unit.pose_weapon.global_basis


func _adjust_reaction(unit: Unit) -> void:
	var hand := unit.pose_right.basis * unit.pose_weapon.position
	var clearance := -0.325 - unit.pose_right.position.x
	if hand.x > clearance:
		var sideways := maxf(clearance, -hand.length() + 0.001)
		var outside := Vector3(0, hand.y, hand.z).normalized()
		if outside.is_zero_approx():
			outside = Vector3.DOWN
		var target_hand := outside * sqrt(hand.length_squared() - sideways * sideways) + Vector3.RIGHT * sideways
		unit.pose_right.basis = Basis(Quaternion(hand.normalized(), target_hand.normalized())) * unit.pose_right.basis
	var grip := unit.pose_weapon.global_position
	var original := (unit.weapon_tip() - grip).normalized()
	var normal := unit.rig.global_basis.x.normalized()
	var in_plane := (original - normal * original.dot(normal)).normalized()
	if in_plane.is_zero_approx():
		in_plane = unit.rig.global_basis.z.normalized()
	var up := (Vector3.UP - normal * normal.y).normalized()
	if absf(up.y) > 0.0001:
		var scale_on_spear := unit.pose_weapon.global_basis.z.length()
		var spare := maxf(grip.y - 0.022, 0.0) / (scale_on_spear * up.y)
		var rise := clampf(in_plane.dot(up), -minf(spare / unit.weapon_tip_local.z, 1.0), minf(spare / -BUTT.z, 1.0))
		var flat := up.cross(normal)
		var sign_along := -1.0 if in_plane.dot(flat) < 0.0 else 1.0
		in_plane = up * rise + flat * (sign_along * sqrt(1.0 - rise * rise))
	unit.pose_weapon.global_basis = Basis(Quaternion(original, in_plane)) * unit.pose_weapon.global_basis
