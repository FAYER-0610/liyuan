@abstract
extends RefCounted

const Formation = preload("res://scripts/formation.gd")
const Unit = preload("res://scripts/unit.gd")

var id: StringName
var slot: int
var display_name: String
var params: Dictionary
var host: Node3D
var formation: Formation
var phase: StringName
var phase_age := 0.0
var remaining := 0.0
var _owner: WeakRef


func setup(regiment: RefCounted, data: Dictionary) -> void:
	_owner = weakref(regiment)
	id = data.id
	slot = data.slot
	display_name = data.name
	params = data.params
	host = regiment.host
	formation = regiment.formation


func owner() -> RefCounted:
	return _owner.get_ref()


func enter(next: StringName) -> void:
	phase = next
	phase_age = 0.0
	owner().active_skill = self


func finish() -> void:
	phase = &""
	phase_age = 0.0
	if owner().active_skill == self:
		owner().active_skill = null


func complete() -> void:
	var to_free := bool(params.get("finish_to_free", false))
	finish()
	if to_free:
		owner().set_unformed(Formation.State.FREE)


func interrupts_on(command: StringName) -> bool:
	var rule: Variant = params.get("interrupt_by", null)
	if rule is Array:
		return command in rule
	return true


func target_params() -> Dictionary:
	return {}


func tick_cooldown(delta: float) -> void:
	remaining = maxf(0.0, remaining - delta)


func cooldown_left() -> float:
	return remaining


func complete_step() -> void:
	pass


func interrupt() -> void:
	pass


func movement_factor() -> float:
	return 0.0


func pose_unit(_unit: Unit, _delta: float) -> void:
	pass


func mounted_order(_unit: Unit, _rider: Dictionary, _delta: float) -> Dictionary:
	return {}


func mounted_after_move(_unit: Unit, _rider: Dictionary, _from: Vector3, _delta: float) -> void:
	pass


func mounted_interrupt(_unit: Unit, _rider: Dictionary) -> void:
	pass


func mounted_brace_multiplier(_rider: Dictionary) -> float:
	return 1.0


@abstract func can_start() -> String
@abstract func start(target := {}) -> void
@abstract func step(delta: float) -> void
@abstract func status_text() -> String


enum MeleeHook {RESET, POSE, INTERCEPT, CLEARANCE, GEOMETRY}


func melee_hooks() -> Array[MeleeHook]:
	return []


func melee_command_state(state: Formation.State) -> Formation.State:
	return state


func melee_defer_order(_action: Callable) -> bool:
	return false


func melee_on_unformed(_command: Formation.State) -> void:
	pass


func melee_locks_slots() -> bool:
	return false


func melee_orders_slot(_unit: Unit) -> bool:
	return false


func melee_intercepts() -> bool:
	return false


func melee_intercept(_unit: Unit, movement: Vector3, _delta: float) -> Vector3:
	return movement


func melee_pair_clearance(_a: Unit, _b: Unit) -> bool:
	return false


func melee_hit_geometry(_unit: Unit) -> PackedFloat64Array:
	return PackedFloat64Array()


func melee_pose(_unit: Unit, _delta: float) -> bool:
	return false


func melee_movement(_unit: Unit, _delta: float) -> Vector3:
	return Vector3.INF


func melee_after_move(_unit: Unit, _from: Vector3, _to: Vector3, _delta: float) -> void:
	pass


func melee_suppresses_basic(_unit: Unit) -> bool:
	return false


func melee_partial_free() -> bool:
	return false


func melee_uses_free(_unit: Unit) -> bool:
	return false


func melee_incoming(_unit: Unit, _source: Unit, _context: Dictionary) -> Dictionary:
	return {}


func melee_tagged_hit(_unit: Unit, _event: Dictionary) -> void:
	pass


func melee_release(_unit: Unit) -> void:
	pass


func melee_flush_reactions() -> void:
	pass


func melee_handoff() -> bool:
	return false


func melee_defer_handoff(_action: Callable) -> bool:
	return false


func melee_fx_style() -> StringName:
	return params.get("fx_style", &"")


func melee_anchors_contact(_unit: Unit) -> bool:
	return false
