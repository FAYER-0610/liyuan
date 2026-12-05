extends Node3D

const MountJump = preload("res://scripts/mount_jump.gd")
const Unit = preload("res://scripts/unit.gd")
const MODEL := preload("res://assets/horse.glb")
const LEG_NAMES := ["legFL", "legFR", "legBL", "legBR"]
const WALK_OFFSETS := [0.0, 0.5, 0.75, 0.25]
const RUN_OFFSETS := [0.20, 0.08, -0.12, -0.25]
const WALK_STRIDE := 0.67
const RUN_STRIDE := 1.40
const WALK_STANCE := 0.65
const RUN_STANCE := 0.31
const WALK_BOB := 0.008
const RUN_BOB := 0.013
const WALK_PITCH := 0.019
const RUN_PITCH := 0.025
const MAX_BANK := 0.08726646
const BANK_GAIN := 0.012
const BANK_FILTER := 9.0
const CAPSULE_RADIUS := 0.43
const CAPSULE_BACK := 0.49
const CAPSULE_FRONT := 0.77

static var _skinned_meshes := {}

var capsule_radius := CAPSULE_RADIUS
var capsule_front := CAPSULE_FRONT
var capsule_back := CAPSULE_BACK
var speed := 0.0

var parts := {}
var shell_material: ShaderMaterial
var _outlines: Array[MeshInstance3D] = []
var cells: Array = []
var body: MeshInstance3D
var _head: MeshInstance3D
var _mane: MeshInstance3D
var _tail: MeshInstance3D
var _leg_nodes: Array[MeshInstance3D] = []
var _body_parent_in_horse := Transform3D.IDENTITY
var _body_in_horse := Transform3D.IDENTITY
var _leg_parent_in_horse := Transform3D.IDENTITY
var _leg_parent_is_body := false
var _model_scale := 1.0
var seat := Vector3.ZERO
var rein := Vector3.ZERO
var voxel_size := 0.0
var leg_length := 0.0
var leg_homes: Array[Vector3] = []
var _leg_neutral_local: Array[Vector3] = []
var foot_points: Array[Vector3] = []
var swing_from: Array[Vector3] = []
var in_swing: Array[bool] = []
var hoof_contacts: Array[Vector3] = []
var neutral_seat_height := 0.0
var initialized := false
var rest_body: Vector3
var cycle := 0.0
var clock := 0.0
var gait_weight := 0.0
var running := 0.0
var bank := 0.0
var head_lag := Vector2.ZERO
var tail_lag := Vector2.ZERO
var settle := 0.0
var flash := 0.0
var jump_body_from: Transform3D
var jump_head_from: Transform3D
var jump_mane_from: Transform3D
var jump_tail_from: Transform3D
var jump_legs_from: Array[Transform3D] = []
var gait_blend_remaining := 0.0
var knees: Array[Skeleton3D] = []
var knee_offsets: Array[Vector3] = []
var knee_from: Array[Quaternion] = []
var _knee_bound: Array[bool] = []
var _knee_skins: Array[Skin] = []
var _knee_hinges: Array[float] = []
var _knee_unit := 0.0


func build(model_scene: PackedScene = MODEL, json_path: String = "res://assets/horse.json", options := {}) -> bool:
	var file := FileAccess.open(json_path, FileAccess.READ)
	if file == null:
		return false
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or not data.has_all(["seat", "rein", "parts", "mane_pivot", "palette", "unit", "scale"]):
		return false
	shell_material = Unit.outline_material
	var capsule: Dictionary = data.get("capsule", {})
	capsule_radius = options.get("capsule_radius", capsule.get("radius", CAPSULE_RADIUS))
	capsule_front = options.get("capsule_front", capsule.get("front", CAPSULE_FRONT))
	capsule_back = options.get("capsule_back", capsule.get("back", CAPSULE_BACK))
	var imported: Node3D = model_scene.instantiate()
	add_child(imported)
	_collect(imported)
	if not parts.has_all(["body", "head", "mane", "tail"] + LEG_NAMES):
		return false
	body = parts.body
	_head = parts.head
	_mane = parts.mane
	_tail = parts.tail
	rest_body = body.position
	_body_parent_in_horse = _relative_to_root(body.get_parent_node_3d())
	_body_in_horse = _body_parent_in_horse * body.transform
	_model_scale = float(data.scale)
	var unit: float = data.unit
	voxel_size = unit * float(data.scale)
	var origin := _vector(data.parts.body.pivot)
	seat = _axes(_vector(data.seat) - origin) * unit
	rein = _axes(_vector(data.rein) - origin) * unit
	neutral_seat_height = (rest_body.y + seat.y) * float(data.scale)
	leg_length = origin.z * voxel_size
	for key in data.parts:
		if not parts.has(key):
			return false
		var part: Dictionary = data.parts[key]
		var pivot := _vector(part.pivot)
		var mane_pivot := _vector(data.mane_pivot)
		for cell in part.voxels:
			var point := Vector3(cell[0], cell[1], cell[2]) + Vector3.ONE * 0.5
			var is_mane: bool = key == "head" and cell[3] in [data.palette.mane, data.palette.mane_hi]
			var part_name: String = "mane" if is_mane else key
			var local := _axes(point - (mane_pivot if is_mane else pivot)) * unit
			cells.append([parts[part_name], local, Color(cell[3])])
	for key in LEG_NAMES:
		var leg: MeshInstance3D = parts[key]
		_leg_nodes.append(leg)
		leg_homes.append(leg.position)
		_leg_neutral_local.append(Vector3(leg.position.x * _model_scale, 0.0, leg.position.z * _model_scale))
		foot_points.append(Vector3.ZERO)
		swing_from.append(Vector3.ZERO)
		in_swing.append(false)
		_add_knee(leg, unit)
	var leg_parent := _leg_nodes[0].get_parent_node_3d()
	_leg_parent_is_body = leg_parent == body
	if not _leg_parent_is_body:
		_leg_parent_in_horse = _relative_to_root(leg_parent)
	return not cells.is_empty()


func _relative_to_root(node: Node3D) -> Transform3D:
	var xform := Transform3D.IDENTITY
	var cursor := node
	while cursor != null and cursor != self:
		xform = cursor.transform * xform
		cursor = cursor.get_parent_node_3d()
	return xform


func _collect(node: Node) -> void:
	if node is MeshInstance3D:
		if String(node.name).begins_with("outline_"):
			_outlines.append(node)
			node.material_override = shell_material
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			var part_key := String(node.name)
			parts[part_key] = node
			node.material_override = Unit.voxel_material
			if part_key == "mane" or part_key == "tail":
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_collect(child)


func seat_world() -> Vector3:
	return body.to_global(seat)


func rein_world() -> Vector3:
	return body.to_global(rein)


func seat_in_root() -> Vector3:
	return _body_in_horse * seat


func rein_in_root() -> Vector3:
	return _body_in_horse * rein


func hoof_world(index: int) -> Vector3:
	var leg: MeshInstance3D = parts[LEG_NAMES[index]]
	return leg.to_global(knee_offsets[index])


func _exit_tree() -> void:
	for knee in knees:
		if is_instance_valid(knee) and knee.get_parent() == null:
			knee.free()


func _add_knee(leg: MeshInstance3D, unit: float) -> void:
	# Create the knee hinge skeleton; attach and bind GPU skinning on first actual knee bend
	# (gait IK moves rigid legs from the hip socket while keeping knee at rest).
	var knee := Skeleton3D.new()
	var midpoint := Vector3.DOWN * (leg_length * 0.5 / _model_scale)
	knee.add_bone("upper")
	knee.add_bone("lower")
	knee.set_bone_parent(1, 0)
	knee.set_bone_rest(1, Transform3D(Basis.IDENTITY, midpoint))
	knee.reset_bone_poses()
	knees.append(knee)
	knee_offsets.append(midpoint * 2.0)
	_knee_bound.append(false)
	_knee_skins.append(knee.create_skin_from_rest_transforms())
	_knee_hinges.append(midpoint.y)
	_knee_unit = unit


func _ensure_knee_skin(index: int) -> void:
	if _knee_bound[index]:
		return
	_knee_bound[index] = true
	var leg := _leg_nodes[index]
	var outline := leg.get_child(0) as MeshInstance3D
	var knee := knees[index]
	if knee.get_parent() == null:
		leg.add_child(knee)
	var skin := _knee_skins[index]
	var hinge_y := _knee_hinges[index]
	for mesh_instance: MeshInstance3D in [leg, outline]:
		mesh_instance.mesh = _knee_mesh(mesh_instance.mesh, hinge_y, _knee_unit)
		mesh_instance.skin = skin
		mesh_instance.skeleton = mesh_instance.get_path_to(knee)


static func _knee_mesh(source: Mesh, hinge_y: float, unit: float) -> ArrayMesh:
	var key := Vector2(hinge_y, unit)
	if not _skinned_meshes.has(source):
		_skinned_meshes[source] = {}
	var variants: Dictionary = _skinned_meshes[source]
	if variants.has(key):
		return variants[key]
	var skinned := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		for vertex in vertices:
			var lower := 1.0 - smoothstep(hinge_y - unit, hinge_y + unit, vertex.y)
			bones.append_array([0, 1, 0, 0])
			weights.append_array([1.0 - lower, lower, 0.0, 0.0])
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		skinned.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	variants[key] = skinned
	return skinned

func _bend_knee(index: int, bend: Quaternion) -> void:
	if not _knee_bound[index] and not bend.is_equal_approx(Quaternion.IDENTITY):
		_ensure_knee_skin(index)
	var knee := knees[index]
	knee.set_bone_pose_rotation(1, bend)
	var half := knee.get_bone_rest(1).origin
	knee_offsets[index] = half + bend * half


func step(delta: float, velocity: Vector3, turn: float, crouch: float) -> void:
	clock += delta
	speed = velocity.length()
	var weight := smoothstep(0.07, 0.9, speed)
	gait_weight = move_toward(gait_weight, weight, delta * 5.0)
	running = move_toward(running, smoothstep(2.0, 5.5, speed), delta * 3.7)
	var stride := lerpf(WALK_STRIDE, RUN_STRIDE, running)
	cycle = fposmod(cycle + delta * speed / stride, 1.0)
	var gallop := cycle * TAU
	var walk := gallop * 2.0
	settle = move_toward(settle, 0.0, delta * 2.9)
	var was_flashing := flash > 0.0
	flash = move_toward(flash, 0.0, delta * 6.8)
	var lift := lerpf(WALK_BOB * sin(walk + 0.8), RUN_BOB * cos(gallop - 1.1), running) * gait_weight
	var idle_w := 1.0 - gait_weight
	var idle := sin(clock * 2.9) * 0.009 * idle_w if idle_w > 0.001 else 0.0
	bank = lerpf(bank, clampf(-turn * speed * BANK_GAIN, -MAX_BANK, MAX_BANK), 1.0 - exp(-delta * BANK_FILTER))
	var body_pos := rest_body + Vector3(0.0, lift + idle - 0.075 * settle - crouch * 0.095, 0.0)
	var body_pitch := lerpf(WALK_PITCH * sin(walk), RUN_PITCH * sin(gallop - 0.38), running) * gait_weight + crouch * 0.09
	var body_xform_local := Transform3D(Basis.from_euler(Vector3(body_pitch, 0.0, bank)), body_pos)
	body.transform = body_xform_local
	_body_in_horse = _body_parent_in_horse * body_xform_local
	var toss := sin(clock * 10.0) * pow(maxf(sin(clock * 0.87 + 0.5), 0.0), 18.0) * idle_w if idle_w > 0.001 else 0.0
	var nod := lerpf(0.12 * sin(walk - 0.65), 0.26 * sin(gallop - 0.90), running) * gait_weight
	_head.rotation = Vector3(-0.32 * body_pitch + nod + 0.13 * toss - crouch * 0.24, toss * 0.27 + bank * 0.65, -bank * 0.35)
	head_lag = head_lag.lerp(Vector2(-nod * 0.54 + speed * 0.025, bank * 0.7), 1.0 - exp(-delta * 10.0))
	_mane.rotation = Vector3(head_lag.x, toss * -0.06, head_lag.y + 0.05 * sin(gallop - 0.9) * gait_weight)
	var flick_base := maxf(sin(clock * 1.23 - 0.7), 0.0)
	var flick := pow(flick_base, 11.0) * sin(clock * 13.0) if flick_base > 0.5 else 0.0
	tail_lag = tail_lag.lerp(Vector2(speed * 0.10 + sin(gallop - 1.25) * 0.19 * gait_weight, -bank * 2.8), 1.0 - exp(-delta * 7.0))
	_tail.rotation = Vector3(tail_lag.x, tail_lag.y + flick * 0.36, flick * 0.12)
	_legs(delta, velocity, turn, stride)
	if gait_blend_remaining > 0.0:
		gait_blend_remaining = maxf(0.0, gait_blend_remaining - delta)
		var jump_blend := 1.0 - smoothstep(0.0, 0.08, gait_blend_remaining)
		_blend_jump_pose(jump_blend)
		_body_in_horse = _body_parent_in_horse * body.transform
		for i in LEG_NAMES.size():
			_bend_knee(i, knee_from[i].slerp(Quaternion.IDENTITY, jump_blend))
	if was_flashing:
		_update_flash()


func remember_jump_pose() -> void:
	jump_body_from = body.transform
	jump_head_from = parts.head.transform
	jump_mane_from = parts.mane.transform
	jump_tail_from = parts.tail.transform
	jump_legs_from.clear()
	knee_from.clear()
	for i in LEG_NAMES.size():
		jump_legs_from.append(global_transform.affine_inverse() * parts[LEG_NAMES[i]].global_transform)
		knee_from.append(knees[i].get_bone_pose_rotation(1))


func resume_gait() -> void:
	remember_jump_pose()
	initialized = false
	gait_blend_remaining = 0.08


func pose_jump(delta: float, leap: MountJump) -> void:
	clock += delta
	var was_flashing := flash > 0.0
	flash = move_toward(flash, 0.0, delta * 6.8)
	var shape := leap.pose
	bank = move_toward(bank, 0.0, delta * 0.8)
	body.position = rest_body + Vector3.UP * shape[0]
	body.rotation = Vector3(shape[1], 0.0, bank)
	parts.head.rotation = Vector3(shape[2], 0.0, -bank * 0.35)
	parts.mane.rotation = Vector3(-shape[2] * 0.28, 0.0, bank)
	parts.tail.rotation = Vector3(absf(shape[1]) * 1.3, -bank * 2.8, 0.0)
	hoof_contacts.clear()
	var scale_factor := body.global_basis.y.length()
	for i in LEG_NAMES.size():
		var front := i < 2
		var pitch: float = shape[3] if front else shape[4]
		var lift: float = shape[5] if front else shape[6]
		var bend: float = shape[7] if front else shape[8]
		var joint := Quaternion(Vector3.RIGHT, bend)
		if leap.phase == MountJump.Phase.CROUCH:
			joint = knee_from[i].slerp(joint, smoothstep(0.0, 0.56, leap.progress()))
		_bend_knee(i, joint)
		var aligned := Basis(Vector3.UP, rotation.y) * Basis(Vector3.RIGHT, pitch)
		var socket := body.to_global(leg_homes[i])
		socket.y = global_position.y + lift - (aligned * knee_offsets[i]).y * scale_factor
		var leg: MeshInstance3D = parts[LEG_NAMES[i]]
		leg.global_transform = Transform3D(aligned.scaled(Vector3.ONE * scale_factor), socket)
	if leap.phase == MountJump.Phase.CROUCH:
		_blend_jump_pose(smoothstep(0.0, 0.56, leap.progress()))
	if leap.landed:
		for i in 2:
			var contact := hoof_world(i)
			contact.y = 0.0
			hoof_contacts.append(contact)
	if was_flashing:
		_update_flash()


func _blend_jump_pose(weight: float) -> void:
	var posed: Array[Transform3D] = []
	for key in LEG_NAMES:
		posed.append(global_transform.affine_inverse() * parts[key].global_transform)
	body.transform = jump_body_from.interpolate_with(body.transform, weight)
	parts.head.transform = jump_head_from.interpolate_with(parts.head.transform, weight)
	parts.mane.transform = jump_mane_from.interpolate_with(parts.mane.transform, weight)
	parts.tail.transform = jump_tail_from.interpolate_with(parts.tail.transform, weight)
	for i in LEG_NAMES.size():
		parts[LEG_NAMES[i]].global_transform = global_transform * jump_legs_from[i].interpolate_with(posed[i], weight)


func _legs(delta: float, velocity: Vector3, turn: float, stride: float) -> void:
	hoof_contacts.clear()
	var stance := lerpf(WALK_STANCE, RUN_STANCE, running)
	var yaw_basis := Basis(Vector3.UP, rotation.y)
	var horse_xform := Transform3D(yaw_basis, position)
	var horse_y := position.y
	var body_xform := horse_xform * _body_in_horse
	var scale_factor := _model_scale
	var leg_parent_inv := (body_xform if _leg_parent_is_body else horse_xform * _leg_parent_in_horse).affine_inverse()
	var speed_sq := velocity.length_squared()
	var can_swing := speed_sq > 0.025
	var fast_hoof := initialized and speed_sq > 7.0
	var swing_dir := (velocity / sqrt(speed_sq)).rotated(Vector3.UP, turn * 0.13) if can_swing else Vector3.ZERO
	var swing_lift := lerpf(0.115, 0.27, running)
	var inv_swing_span := 1.0 / (1.0 - stance)
	var leg_len_sq := leg_length * leg_length
	var max_horiz := leg_length * 0.77
	var voxel_edge := voxel_size * 1.42
	var idle_gait := gait_weight < 0.19
	var idle_idx := int(clock / 4.8) % 4 if idle_gait else -1
	var idle_shift := pow(maxf(sin(clock * 1.3 + 1.2), 0.0), 18.0) * 0.075 if idle_gait else 0.0
	for i in 4:
		var leg := _leg_nodes[i]
		var socket := body_xform * leg_homes[i]
		var neutral := horse_xform * _leg_neutral_local[i]
		neutral.y = horse_y
		var phase := cycle + lerpf(WALK_OFFSETS[i], RUN_OFFSETS[i], running)
		if phase >= 1.0:
			phase -= 1.0
		elif phase < 0.0:
			phase += 1.0
		if not initialized:
			foot_points[i] = neutral
			swing_from[i] = neutral
		var swing := phase >= stance and can_swing
		if idle_gait:
			var fp := foot_points[i].move_toward(neutral, delta * 1.7)
			fp.y = neutral.y + (idle_shift if i == idle_idx else 0.0)
			foot_points[i] = fp
		elif swing:
			if not in_swing[i]:
				swing_from[i] = foot_points[i]
			var u := (phase - stance) * inv_swing_span
			var travel := (1.0 - phase + stance * 0.5) * stride
			var next := neutral + swing_dir * travel
			var fp := swing_from[i].lerp(next, smoothstep(0.0, 1.0, u))
			fp.y = neutral.y + sin(u * PI) * swing_lift
			foot_points[i] = fp
		elif in_swing[i]:
			foot_points[i].y = neutral.y
			if fast_hoof:
				hoof_contacts.append(foot_points[i])
		in_swing[i] = swing
		var hoof := foot_points[i]
		var dx := hoof.x - socket.x
		var dz := hoof.z - socket.z
		var h_sq := dx * dx + dz * dz
		if h_sq > max_horiz * max_horiz:
			var inv_h := max_horiz / sqrt(h_sq)
			dx *= inv_h
			dz *= inv_h
			h_sq = max_horiz * max_horiz
		var reach_y := -sqrt(leg_len_sq - h_sq)
		var down := Vector3(dx, reach_y, dz) / leg_length
		var aligned := Basis(Quaternion(Vector3.DOWN, down)) * yaw_basis
		# The upper end can slide inside the barrel while a planted hoof stays on the ground.
		var hoof_edge := voxel_edge * (absf(aligned.x.y) + absf(aligned.z.y))
		var joint := Vector3(socket.x, clampf(hoof.y + hoof_edge - reach_y, socket.y - 0.16, socket.y + 0.14), socket.z)
		leg.transform = leg_parent_inv * Transform3D(aligned * scale_factor, joint)
	initialized = true


func _update_flash() -> void:
	if shell_material == Unit.outline_material:
		shell_material = shell_material.duplicate()
		for outline in _outlines:
			outline.material_override = shell_material
	var ink := Color("#2e2238").lerp(Color("#fffaf1") * 1.35, flash)
	shell_material.set_shader_parameter(&"ink", Color(ink, 1.0))


func landing() -> void:
	settle = 1.0
	flash = 1.0
	_update_flash()


static func _axes(point: Vector3) -> Vector3:
	return Vector3(point.x, point.z, -point.y)


static func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])
