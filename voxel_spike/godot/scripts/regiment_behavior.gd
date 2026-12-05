@abstract
extends RefCounted

const Unit = preload("res://scripts/unit.gd")
const Formation = preload("res://scripts/formation.gd")

const Skill = preload("res://scripts/skills/regiment_skill.gd")

var skills: Array[Skill] = []
var active_skill: Skill
var attack: Dictionary
var ammo := 0
var ammo_max := 0
var zone: Dictionary
var skill_id: StringName:
	get: return active_skill.id if active_skill else &""
var phase: StringName:
	get: return active_skill.phase if active_skill else &""
var phase_age: float:
	get: return active_skill.phase_age if active_skill else 0.0
var heading := Vector3.FORWARD
var definition: Dictionary
var host: Node3D
var formation: Formation


func setup(arena: Node3D, unit_definition: Dictionary) -> void:
	host = arena
	formation = arena.formation
	definition = unit_definition
	attack = definition.attack
	for data: Dictionary in definition.skills:
		var mechanic := load(data.mechanic) as Script
		var skill: Skill = mechanic.new()
		skill.setup(self, data)
		skills.append(skill)


func skill(id: StringName) -> Skill:
	for item in skills:
		if item.id == id:
			return item
	return null


func issue(slot: int, target := {}) -> void:
	for item in skills:
		if item.slot != slot:
			continue
		var reason := item.can_start()
		if not reason.is_empty():
			host.hud.announce(reason, host.clock)
		elif target.is_empty() and not item.target_params().is_empty():
			host.begin_ground_target(slot, item.target_params())
		else:
			item.start(target)
		return


func _hero_heading() -> Vector3:
	var forward: Vector3 = host.hero.basis.z
	if host.riding.has_capsule():
		forward = host.riding.horse.basis.z
	return forward.slide(Vector3.UP).normalized()


func command_state() -> Formation.State:
	return formation.state


func after_standing(action: Callable) -> void:
	if action.is_valid():
		action.call()


func interrupt_skill(command: StringName = &"") -> void:
	if active_skill and (command == &"" or active_skill.interrupts_on(command)):
		active_skill.interrupt()


func follow() -> void:
	formation.cancel_input()
	set_unformed(Formation.State.FOLLOW)


func set_unformed(command: Formation.State) -> void:
	formation.set_unformed(command)
	formation.issued_at = host.raw_clock


func advance(delta: float) -> void:
	for item in skills:
		item.tick_cooldown(delta)
	if active_skill:
		active_skill.phase_age += delta
		active_skill.step(delta)


func complete_step() -> void:
	if active_skill:
		active_skill.complete_step()


func prepare_units() -> void:
	pass


func step_projectiles(_delta: float, _at: float, _targets: Array[Unit]) -> void:
	pass


func present() -> void:
	pass


func configure_ground_target(_target: RefCounted) -> void:
	pass


func locks_slots() -> bool:
	return false


func intercept(_unit: Unit, movement: Vector3, _delta: float) -> Vector3:
	return movement


@abstract func step_unit(unit: Unit, delta: float) -> void
@abstract func strike(unit: Unit) -> void


func free_center() -> Vector3:
	var center := Vector3.ZERO
	for soldier: Unit in host.allies:
		if soldier.health > 0:
			center += soldier.position
	return center / maxi(formation.living_count, 1)


func advance_clearance(_a: Unit, _b: Unit) -> bool:
	return false


static func _horizontal(offset: Vector3) -> Vector3:
	return Vector3(offset.x, 0.0, offset.z)


static func _in_sector(offset: Vector3, squared: float, forward: Vector3, cosine: float) -> bool:
	var along := offset.dot(forward)
	return along > 0.0 and along * along + 0.000001 >= squared * cosine * cosine


func in_thrust_range(_soldier: Unit, _enemy: Unit) -> bool:
	return false


func intercepts_movement() -> bool:
	return false


func melee_release(_unit: Unit) -> void:
	pass


func melee_flush_reactions() -> void:
	pass


func owns_ground_hazards(system: Node) -> bool:
	var owner: Node = system.get_parent()
	return owner == host and system == get("projectiles") if definition.attack.has("projectile") else false


func anchors_contact(_unit: Unit) -> bool:
	return false
