extends RefCounted

const CombatControl = preload("res://scripts/control.gd")
const FPS := 60.0
const KNOCKBACK_GUARD := CombatControl.State.UNHORSED + 1
const ROOT := 1
const HEAD := 2
const LEFT := 4
const RIGHT := 8
const WEAPON := 16
const FOOT_A := 32
const FOOT_B := 64
const ALL_JOINTS := 127

class Sample:
	var root: Transform3D
	var head: Basis
	var left: Basis
	var right: Basis
	var weapon: Basis
	var foot_a: Transform3D
	var foot_b: Transform3D
	var fall_weight: float
	var face: int
	var prior: Sample
	var changed_joints := ALL_JOINTS

static var by_rig: Dictionary


# Compile the same procedural motion once per rig and reuse stationary samples.
static func clips(kind: String, weapon_rest: Basis, foot_a_home: Vector3, foot_b_home: Vector3, model_scale: float) -> Dictionary:
	if by_rig.has(kind):
		return by_rig[kind]
	var bank := {}
	for state in CombatControl.TIMES:
		var duration: float = CombatControl.TIMES[state]
		var length := duration
		match state:
			CombatControl.State.STAGGER_WEAK:
				length = 0.15
			CombatControl.State.STUN:
				length = TAU
			CombatControl.State.KNOCKBACK:
				length = 0.95
			CombatControl.State.KNOCKDOWN:
				length = 0.24
			CombatControl.State.LAUNCH:
				length = CombatControl.LAUNCH_AIR_TIME
			CombatControl.State.UNHORSED:
				length = 0.0
		var samples: Array[Sample] = []
		for i in ceili(length * FPS) + 1:
			var frame := _sample(kind, state, i / FPS, duration, false, weapon_rest, foot_a_home, foot_b_home, model_scale)
			if i > 0:
				var prior := samples.back() as Sample
				frame.changed_joints = _changed_joints(prior, frame)
				if frame.changed_joints == 0 and frame.face == prior.face:
					samples.append(prior)
					continue
				frame.prior = prior
			samples.append(frame)
		bank[state] = samples
	var guarded: Array[Sample] = [_sample(kind, CombatControl.State.KNOCKBACK, 1.0, 2.2, true, weapon_rest, foot_a_home, foot_b_home, model_scale)]
	bank[KNOCKBACK_GUARD] = guarded
	by_rig[kind] = bank
	return bank


static func _changed_joints(from: Sample, to: Sample) -> int:
	var changed := 0
	if from.root != to.root or from.fall_weight != to.fall_weight:
		changed |= ROOT | HEAD
	if from.head != to.head:
		changed |= HEAD
	if from.left != to.left:
		changed |= LEFT
	if from.right != to.right:
		changed |= RIGHT
	if from.weapon != to.weapon:
		changed |= WEAPON
	if from.foot_a != to.foot_a:
		changed |= FOOT_A
	if from.foot_b != to.foot_b:
		changed |= FOOT_B
	return changed


static func _sample(kind: String, state: CombatControl.State, e: float, control_duration: float, guarding: bool,
		weapon_rest: Basis, foot_a_home: Vector3, foot_b_home: Vector3, model_scale: float) -> Sample:
	var body := Vector3.ZERO
	var head_pitch := 0.0
	var bob := 0.0
	var left := Vector3(-0.18, 0.0, 0.14)
	var right := Vector3(-0.14, 0.0, -0.15)
	var blade_angle := Vector3(0.04, 0.10, 0.0)
	var foot_a := Vector3.ZERO
	var foot_b := Vector3.ZERO
	var feet := Vector2.ZERO
	var air_height := 0.0
	var fall_weight := 0.0
	var face_index := 1
	match state:
		CombatControl.State.STAGGER_WEAK:
			var flinch := smoothstep(0.0, 0.045, e) * (1.0 - smoothstep(0.055, 0.15, e))
			body.x = lerpf(0.058, -0.155, flinch)
			head_pitch = lerpf(0.04, -0.01, flinch)
			bob = -0.022
			left.z += 0.10 * flinch
			right.z -= 0.13 * flinch
			face_index = 0 if e >= 0.15 else 1
		CombatControl.State.STAGGER:
			var recovery := 1.0 - smoothstep(0.79, 1.0, e)
			body = Vector3(-0.349, 0.06, 0.05) * recovery
			head_pitch = 0.06 * recovery
			right = Vector3(0.22, -0.32, -1.08) * recovery
			left = Vector3(-0.10, 0.08, 0.48) * recovery
			blade_angle = Vector3(0.22, -0.87, -0.13) * recovery
			var step := clampf((e - 0.04) / 0.31, 0.0, 1.0)
			foot_b = Vector3(0.03, 0.13 * sin(PI * step), -0.24 * step) * recovery
			feet = Vector2(-0.22, 0.28) * recovery
			bob = -0.044 * recovery
		CombatControl.State.STAGGER_HEAVY:
			var recovery := 1.0 - smoothstep(0.74, control_duration, e)
			var first := clampf(e / 0.27, 0.0, 1.0)
			var second := clampf((e - 0.24) / 0.31, 0.0, 1.0)
			var first_lift := sin(PI * first)
			var second_lift := sin(PI * second)
			body = Vector3(-0.611, -0.26, 0.14 + (first_lift - second_lift) * 0.10) * recovery
			head_pitch = 0.11 * recovery
			left = Vector3(0.30, 0.20, 0.91) * recovery
			right = Vector3(0.26, -0.92, -2.29) * recovery
			blade_angle = Vector3(-1.13, -2.62, -0.34) * recovery
			foot_a = Vector3(0.05, 0.13 * second_lift, lerpf(0.16, -0.22, second)) * recovery
			foot_b = Vector3(-0.06, 0.14 * first_lift, -0.30 * first) * recovery
			feet = Vector2(-0.48 + 0.65 * second_lift, 0.56 - 0.72 * first_lift) * recovery
			bob = (-0.14 + 0.035 * (first_lift + second_lift)) * recovery
		CombatControl.State.STUN:
			body = Vector3(0.25 + sin(e * 5.0) * 0.15, sin(e * 6.0) * 0.20, sin(e * 8.0) * 0.28)
			left = Vector3(-0.56, 0.0, 0.46 + body.z)
			right = Vector3(-0.23, 0.0, -0.60 + body.z)
		CombatControl.State.KNOCKBACK:
			var slide := 1.0 - smoothstep(0.08, 0.94, e)
			var stumble := sin(e * 21.0) * slide
			body = Vector3(lerpf(0.10, -0.74, slide) + 0.13 * stumble, 0.0, 0.16 * stumble)
			feet = Vector2(lerpf(-0.12, 0.76, slide) + 0.29 * stumble, lerpf(0.26, -0.83, slide) - 0.33 * stumble)
			left = Vector3(-0.68, 0.0, 0.32).lerp(Vector3(0.32, 0.0, 1.02), slide)
			right = Vector3(-0.67, -0.08, -0.35).lerp(Vector3(0.45, 0.0, -0.91), slide)
			blade_angle = Vector3(-0.14, 0.36, -0.26) * (1.0 - slide)
			if guarding:
				body.x = 0.22
				left = Vector3(-1.30, 0.0, 0.25) if kind != "hero" else Vector3(-1.34, 0.0, -0.66)
				right = Vector3(-1.28, -0.32, -0.13)
		CombatControl.State.GUARD_BREAK:
			var breath := sin(e * 7.0)
			body.x = 0.48 + 0.073 * breath
			head_pitch = 0.19
			bob = -0.075 + 0.025 * breath
			left = Vector3(0.25, -0.32, 0.95)
			right = Vector3(0.41, 0.25, -0.96)
			feet = Vector2(0.19, -0.20)
			blade_angle = Vector3(-0.10, -0.35, 1.32)
		_:
			var down := 1.0
			var rise := 0.0
			if state == CombatControl.State.KNOCKDOWN:
				down = smoothstep(0.0, 0.24, e)
			elif state == CombatControl.State.LAUNCH:
				down = smoothstep(0.0, CombatControl.LAUNCH_AIR_TIME, e)
				air_height = CombatControl.launch_height(e)
			elif CombatControl.is_rising(state):
				var u := e / control_duration
				down = 1.0 - smoothstep(0.0, 0.82, u)
				rise = sin(PI * smoothstep(0.25, 1.0, u))
			body = Vector3(-1.56 * down + 0.36 * rise, 0.0, 0.20 * down - 0.21 * rise)
			fall_weight = down
			bob = -0.13 * down - 0.23 * rise
			left += Vector3(-0.38, 0.0, 0.96) * down + Vector3(-0.92, 0.0, 0.34) * rise
			right += Vector3(-0.32, 0.0, -0.96) * down
			feet = Vector2(0.18 * down + 0.61 * rise, -0.16 * down - 0.70 * rise)
	var out := Sample.new()
	var basis_body := Basis.from_euler(body)
	var pivot := Vector3.UP * 0.41
	out.root = Transform3D(basis_body, pivot - basis_body * pivot + Vector3.UP * (bob + air_height))
	out.head = Basis.from_euler(Vector3(head_pitch - 0.16 * body.x, -0.39 * body.y, -0.40 * body.z))
	out.left = Basis.from_euler(left)
	out.right = Basis.from_euler(right)
	out.weapon = out.right.transposed() * Basis.from_euler(blade_angle) * weapon_rest
	out.foot_a = Transform3D(Basis(Vector3.RIGHT, feet.x), foot_a_home + foot_a)
	out.foot_b = Transform3D(Basis(Vector3.RIGHT, feet.y), foot_b_home + foot_b)
	if state == CombatControl.State.GUARD_BREAK:
		# Keep both boots planted while the upper body leans and breathes.
		var inverse := basis_body.transposed()
		var foot_offset := out.root.origin / model_scale
		out.foot_a = Transform3D(inverse, inverse * (foot_a_home + Vector3(0.055, 0.0, 0.055) - foot_offset))
		out.foot_b = Transform3D(inverse, inverse * (foot_b_home + Vector3(-0.055, 0.0, -0.055) - foot_offset))
	out.fall_weight = fall_weight
	out.face = face_index
	return out
