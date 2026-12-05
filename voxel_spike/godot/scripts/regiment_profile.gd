extends RefCounted

enum Part { GUARD, ORDERS, SLOT_VELOCITY, TARGETING, REPEL, SPEAR_POSE, MOVEMENT, SEPARATION }
const LABELS := ["guard", "orders_and_roster", "slot_velocity", "spear_targeting", "repel", "spear_pose", "movement", "separation"]

var elapsed := PackedInt64Array()


func _init() -> void:
	elapsed.resize(LABELS.size())


func add(part: Part, from: int) -> void:
	elapsed[part] += Time.get_ticks_usec() - from
