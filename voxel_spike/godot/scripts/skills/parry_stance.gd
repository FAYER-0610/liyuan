extends "res://scripts/skills/regiment_skill.gd"

const CombatControl = preload("res://scripts/control.gd")

var participants: Dictionary = {}
var reflect_ready: Dictionary = {}
var reactions: Array[Dictionary] = []
var deferred := Callable()
var pending_handoff := Callable()
var admitted := 0
var reflected := 0
var absorbed := 0
var cast_id := 0
var front_cos := 1.0


func setup(regiment: RefCounted, data: Dictionary) -> void:
	super.setup(regiment, data)
	front_cos = cos(deg_to_rad(float(params.front_half_angle)))


func can_start() -> String:
	if phase != &"":
		return ""
	if owner().active_skill:
		return "等待当前技能收尾"
	return "%s %.1f 秒" % [display_name, remaining] if remaining > 0.000001 else ""


func start(_target := {}) -> void:
	if phase != &"":
		melee_defer_order(Callable())
		return
	cast_id += 1
	admitted = 0
	reflected = 0
	absorbed = 0
	reflect_ready.clear()
	owner().cancel_attacks()
	remaining = float(params.cooldown)
	for unit: Unit in host.allies:
		if unit.health > 0:
			participants[unit] = true
			unit.melee_skill = self
	enter(&"windup")


func status_text() -> String:
	match phase:
		&"windup": return "起势"
		&"guarding": return "架势中（再按 2 收盾）"
		&"recover": return "收盾"
	return "就绪" if remaining <= 0.0 else "%.1f 秒" % remaining


func step(_delta: float) -> void:
	match phase:
		&"windup":
			if phase_age + 0.000001 >= float(params.windup):
				enter(&"guarding")
		&"guarding":
			if phase_age + 0.000001 >= float(params.duration):
				enter(&"recover")
		&"recover":
			if phase_age + 0.000001 >= float(params.exit):
				var order := deferred
				var next := pending_handoff
				_release()
				if order.is_valid():
					order.call()
				if next.is_valid():
					next.call()


func melee_locks_slots() -> bool:
	return true


func melee_defer_order(action: Callable) -> bool:
	if phase != &"recover":
		enter(&"recover")
	deferred = action
	return true


func melee_handoff() -> bool:
	if phase == &"recover" and deferred.is_valid():
		return false
	_release()
	return true


func melee_defer_handoff(action: Callable) -> bool:
	if phase != &"recover" or not deferred.is_valid():
		return false
	pending_handoff = action
	return true


func melee_suppresses_basic(_unit: Unit) -> bool:
	return true


func melee_movement(unit: Unit, delta: float) -> Vector3:
	if not unit.can_move() or not participants.has(unit):
		return Vector3.ZERO
	var nearest: Unit
	var limit := float(params.reaction_radius) ** 2
	var best := limit
	var half_angle := deg_to_rad(float(params.front_half_angle))
	var min_turn := -PI
	var max_turn := PI
	var protected_min := -PI
	var protected_max := PI
	for enemy: Unit in host.ready_enemy_list:
		var offset := (enemy.position - unit.position).slide(Vector3.UP)
		var distance := offset.length_squared()
		if distance < limit:
			var relative := angle_difference(unit.rotation.y, atan2(offset.x, offset.z))
			min_turn = maxf(min_turn, relative - half_angle)
			max_turn = minf(max_turn, relative + half_angle)
			if absf(relative) <= half_angle:
				protected_min = maxf(protected_min, relative - half_angle)
				protected_max = minf(protected_max, relative + half_angle)
		if distance < best:
			best = distance
			nearest = enemy
	if nearest:
		if min_turn > max_turn:
			min_turn = protected_min
			max_turn = protected_max
		var offset := nearest.position - unit.position
		var relative := angle_difference(unit.rotation.y, atan2(offset.x, offset.z))
		var turn := clampf(relative, min_turn, max_turn)
		unit.face_direction(Vector3.BACK.rotated(Vector3.UP, unit.rotation.y + turn), delta, float(params.turn_rate))
	if formation.assigned.has(unit):
		return formation.slot_velocity(unit, float(params.movement_speed), delta)
	return Vector3.ZERO


func melee_pose(unit: Unit, _delta: float) -> bool:
	if not participants.has(unit):
		return false
	unit.pose_phase = StringName("SHIELD_" + String(phase).to_upper())
	unit.pose_phase_age = phase_age
	return true


func melee_incoming(unit: Unit, source: Unit, context: Dictionary) -> Dictionary:
	if phase != &"guarding" or not participants.has(unit) or not unit.can_move() \
			or source.health <= 0 or source.team == unit.team or source.team == 0:
		return {}
	var toward := (source.position - unit.position).slide(Vector3.UP)
	if toward.length_squared() > float(params.reaction_radius) ** 2 or unit.basis.z.dot(toward.normalized()) < front_cos:
		return {}
	var light_slash: bool = context.get("damage_tag") == &"slash" and int(context.control) <= int(params.immune_control_max)
	if not light_slash and not bool(params.heavy_passthrough):
		return {}
	var now: float = host.clock
	var reaction: Dictionary
	if now + 0.000001 >= float(reflect_ready.get(source, -INF)):
		reflect_ready[source] = now + float(params.reflect_rehit)
		reaction = {"striker": source, "guard": unit, "hp_loss": 0, "meter": unit.guard_value,
			"direction": -toward.normalized(), "heavy": not light_slash}
		reactions.append(reaction)
		admitted += 1
	else:
		absorbed += 1
	var response := {"reaction": reaction}
	if light_slash:
		response.merge({"factor": params.chip_factor, "control_max": CombatControl.State.NONE})
	return response


func melee_flush_reactions() -> void:
	for record: Dictionary in reactions:
		var enemy: Unit = record.striker
		var defender: Unit = record.guard
		var direction: Vector3 = record.direction
		var event: Dictionary = host.record_melee_event(&"parry", enemy, defender, direction, record.meter,
			int(record.hp_loss), {"origin": &"reflect", "cast_id": cast_id, "heavy": record.heavy})
		reflected += 1
		if enemy.health <= 0:
			continue
		host.melee_contact(defender, enemy, int(params.reflect_damage), -direction, params.reflect_control,
			{"origin": &"reflect", "cast_id": cast_id, "damage_tag": &"slash",
				"melee_guard_cost": params.melee_guard_cost, "allow_parry": false},
			float(params.reflect_push))
		if enemy.health > 0:
			enemy.statuses.apply(params.status, float(params.status_duration), {"seq": int(event.seq)})
			enemy.statuses.apply_min_speed_factor(params.status, float(params.status_duration), float(params.status_speed_factor))
	reactions.clear()


func melee_tagged_hit(unit: Unit, event: Dictionary) -> void:
	var components: Dictionary = event.tags
	if float(components.get(&"fire", 0.0)) <= 0.0 or not participants.erase(unit):
		return
	unit.melee_skill = null
	unit.pose_phase = &"FOLLOW"
	host.record_melee_event(&"fire_interrupt", unit, unit, event.direction, unit.guard_value,
		int(event.hp_loss), {"origin": &"guard", "cast_id": cast_id})
	host.show_fire_interrupt()


func _release() -> void:
	for unit: Unit in participants:
		unit.melee_skill = null
		unit.pose_phase = &"FOLLOW"
	participants.clear()
	deferred = Callable()
	pending_handoff = Callable()
	finish()
