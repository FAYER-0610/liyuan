extends Node3D

const CombatControl = preload("res://scripts/control.gd")
const Unit = preload("res://scripts/unit.gd")
const Dust = preload("res://scripts/hoof_dust.gd")
const Sparks = preload("res://scripts/sprint_sparks.gd")

enum Jump { GROUND, WINDUP, AIR, LAND }

const SPRINT_SPEED := Unit.RUN_SPEED * 1.35
const SPRINT_BLEND := 0.15
const JUMP_WINDUP := 0.08
const JUMP_AIR := 0.65
const JUMP_LAND := 0.12
const JUMP_HEIGHT := 1.0
const AIR_TURN_RATE := PI / 3.0
const SLASH_HIT := 0.25
const SLASH_END := 0.775
const SLASH_POSE_IMPACT := 0.475
const SLASH_COOLDOWN := 1.2
const SLASH_SPEED := SPRINT_SPEED * 0.70
const SLASH_REACH := 2.2
const SLASH_HALF_ANGLE := deg_to_rad(80.0)
const SLASH_DAMAGE := 28
const SLASH_PUSH := 2.0

var hero: Unit
var jump := Jump.GROUND
var jump_age := 0.0
var jump_velocity := Vector3.ZERO
var slash_age := -1.0
var slash_cooldown := 0.0
var slash_heading := Vector3.FORWARD
var slash_strike := false
var slash_impact_at := INF
var just_landed := false
var dust: Dust
var sparks: Sparks


func _ready() -> void:
	hero.control_applied.connect(_on_control)
	dust = Dust.new()
	add_child(dust)
	sparks = Sparks.new()
	add_child(sparks)


func tick(delta: float, sprint: bool) -> void:
	slash_cooldown = maxf(0.0, slash_cooldown - delta)
	slash_strike = false
	just_landed = false
	hero.foot_sprint_weight = move_toward(hero.foot_sprint_weight, float(sprint), delta / SPRINT_BLEND)


func speed(walk: bool) -> float:
	return lerpf(Unit.WALK_SPEED if walk else Unit.RUN_SPEED, SPRINT_SPEED, hero.foot_sprint_weight)


func begin_jump(velocity: Vector3) -> void:
	jump = Jump.WINDUP
	jump_age = 0.0
	jump_velocity = velocity
	hero.foot_action_locked = true


func begin_slash(aim: Vector3) -> void:
	slash_age = 0.0
	slash_impact_at = INF
	slash_cooldown = SLASH_COOLDOWN
	slash_heading = aim
	hero.foot_action_locked = true


func advance(delta: float, move: Vector3, aim: Vector3, walk: bool) -> Vector3:
	if jump != Jump.GROUND:
		return _advance_jump(delta, move, walk)
	if hero.action == Unit.Action.DEATH:
		_end_slash()
		return Vector3.ZERO
	var previous := slash_age
	slash_age += delta
	if slash_age + 0.0001 >= SLASH_END:
		_end_slash()
		return move * speed(walk)
	if slash_age < SLASH_HIT:
		slash_heading = aim
	if previous + 0.000001 < SLASH_HIT and slash_age + 0.000001 >= SLASH_HIT:
		slash_heading = aim
		slash_strike = true
		hero.rotation.y = atan2(aim.x, aim.z)
	else:
		hero.face_direction(slash_heading, delta, 22.0)
	hero.foot_slash_age = _slash_pose_time()
	return slash_heading * SLASH_SPEED


func _on_control(_state: CombatControl.State) -> void:
	if slash_age >= 0.0:
		_end_slash()
		slash_strike = false
	if jump != Jump.GROUND:
		jump = Jump.GROUND
		hero.position.y = 0.0
		hero.foot_jump_crouch = 0.0
		hero.foot_jump_tuck = 0.0
		hero.foot_action_locked = false


func can_cancel_slash(at: float, delay: float) -> bool:
	return slash_age >= 0.0 and at + 0.000001 >= slash_impact_at + delay


func finish_slash() -> void:
	hero.start_action_blend()
	_end_slash()


func _slash_pose_time() -> float:
	if slash_age <= SLASH_HIT:
		return slash_age * SLASH_POSE_IMPACT / SLASH_HIT
	return slash_age - SLASH_HIT + SLASH_POSE_IMPACT


func _end_slash() -> void:
	slash_age = -1.0
	hero.foot_slash_age = -1.0
	hero.foot_action_locked = false


func _advance_jump(delta: float, move: Vector3, walk: bool) -> Vector3:
	jump_age += delta
	match jump:
		Jump.WINDUP:
			if jump_age >= JUMP_WINDUP:
				jump_age -= JUMP_WINDUP
				jump = Jump.AIR
		Jump.AIR:
			if jump_age >= JUMP_AIR:
				jump_age -= JUMP_AIR
				jump = Jump.LAND
				just_landed = true
		Jump.LAND:
			if jump_age >= JUMP_LAND:
				jump = Jump.GROUND
				hero.foot_action_locked = false
	if jump == Jump.AIR and not move.is_zero_approx() and not jump_velocity.is_zero_approx():
		var heading := atan2(jump_velocity.x, jump_velocity.z)
		var target := atan2(move.x, move.z)
		var turn := clampf(angle_difference(heading, target), -delta * AIR_TURN_RATE, delta * AIR_TURN_RATE)
		jump_velocity = jump_velocity.rotated(Vector3.UP, turn)
	hero.face_direction(jump_velocity, delta)
	hero.position.y = 0.0
	hero.foot_jump_crouch = 0.0
	hero.foot_jump_tuck = 0.0
	match jump:
		Jump.WINDUP:
			hero.foot_jump_crouch = smoothstep(0.0, JUMP_WINDUP, jump_age)
			return jump_velocity
		Jump.AIR:
			var u := jump_age / JUMP_AIR
			hero.position.y = JUMP_HEIGHT * 4.0 * u * (1.0 - u)
			hero.foot_jump_crouch = 1.0 - smoothstep(0.0, 0.065, jump_age)
			hero.foot_jump_tuck = smoothstep(0.0, 0.23, u) * (1.0 - smoothstep(0.58, 1.0, u))
			return jump_velocity
		Jump.LAND:
			var u := jump_age / JUMP_LAND
			hero.foot_jump_crouch = smoothstep(-0.12, 0.20, u) * (1.0 - smoothstep(0.20, 1.0, u))
			return jump_velocity.lerp(move * speed(walk), u) * (0.78 + u * 0.22)
	return move * speed(walk)


func above_obstacles() -> bool:
	return jump == Jump.AIR and hero.position.y > 0.44


func strike(enemies: Array) -> Array[Unit]:
	var hits: Array[Unit] = []
	var cone := cos(SLASH_HALF_ANGLE)
	for enemy: Unit in enemies:
		var offset := enemy.position - hero.position
		offset.y = 0.0
		var direction := offset.normalized() if offset.length_squared() > 0.0001 else slash_heading
		if enemy.health > 0 and offset.length_squared() <= SLASH_REACH * SLASH_REACH and slash_heading.dot(direction) >= cone:
			if enemy.damage(SLASH_DAMAGE, direction, CombatControl.State.KNOCKBACK, SLASH_PUSH) > 0:
				hits.append(enemy)
	return hits


func update_effects(delta: float) -> void:
	var contacts: Array[Vector3] = []
	if just_landed:
		contacts.append(hero.position + hero.basis.x * 0.24)
		contacts.append(hero.position - hero.basis.x * 0.24)
	dust.step(delta, contacts, hero.basis.z, just_landed, true)
	var ember_position := Vector3.ZERO
	var radial := Vector3.ZERO
	var emitting := hero.foot_slash_age >= 0.39 and hero.foot_slash_age < 0.63
	if emitting:
		var grip: Vector3 = hero.parts.weapon.global_position
		var tip := hero.weapon_tip()
		radial = Vector3(tip.x - grip.x, 0.0, tip.z - grip.z).normalized()
		ember_position = Vector3(hero.position.x, grip.y, hero.position.z) + radial * 2.04
	sparks.step(delta, ember_position, radial, emitting)
