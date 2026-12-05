extends "res://scripts/skills/regiment_skill.gd"

const CombatControl = preload("res://scripts/control.gd")
const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const Stage = preload("res://scripts/stage.gd")

const UNREACHABLE := 1000000.0
const UNASSIGNED := 10000.0
const EPSILON := 0.000001

var members: Dictionary = {}
var landings: Dictionary = {}
var hits: Dictionary = {}
var zone: Dictionary
var cast_id := 0
var last_order := 0
var free_intent := false
var casting_from_march := false
var reserved: Array[Vector3] = []
var active_windows := 0


func melee_hooks() -> Array[MeleeHook]:
	return [MeleeHook.RESET, MeleeHook.CLEARANCE]


func can_start() -> String:
	if not members.is_empty():
		return "等待翻滚收尾"
	return "%s %.1f 秒" % [display_name, remaining] if remaining > EPSILON else ""


func target_params() -> Dictionary:
	return params.target


func status_text() -> String:
	if phase != &"":
		return "翻滚突进"
	return "就绪" if remaining <= 0.0 else "%.1f 秒" % remaining


func start(target := {}) -> void:
	if target.is_empty():
		return
	var roster: Array[Unit] = []
	for unit: Unit in host.allies:
		if unit.health > 0 and unit.control_state <= CombatControl.State.STAGGER_WEAK and not unit.is_pinned():
			roster.append(unit)
	var slots := _legal_slots(target)
	var assignment := _assign(roster, slots)
	if assignment.is_empty():
		host.hud.announce("落点无可达槽位", host.clock)
		return
	var current: RefCounted = owner().active_skill
	if current and current != self:
		if current.melee_defer_handoff(start.bind(target.duplicate())):
			return
		if not current.melee_handoff():
			return
	landings.clear()
	hits.clear()
	cast_id += 1
	zone = target.duplicate()
	last_order = formation.order_number
	free_intent = formation.state == Formation.State.FREE
	casting_from_march = formation.state == Formation.State.MARCH
	owner().cancel_attacks()
	for i in roster.size():
		var unit := roster[i]
		if not assignment.has(unit):
			continue
		var point: Vector3 = assignment[unit]
		var lead := float(params.windup) + (i % int(params.phase_index_count)) * float(params.phase_gap)
		members[unit] = {"state": &"windup", "age": 0.0, "delay": lead, "slot": point,
			"spent": 0.0, "window": false, "next_slot": true,
			"duration": _travel_time(unit.position, point)}
		unit.melee_skill = self
	reserved = slots
	remaining = float(params.cooldown)
	enter(&"rolling_assault")
	host.record_melee_event(&"roll_commit", roster[0], roster[0], zone.heading, 0.0, 0,
		{"origin": &"roll", "cast_id": cast_id})


func step(delta: float) -> void:
	if formation.order_number != last_order:
		last_order = formation.order_number
		_retarget()
	free_intent = free_intent or formation.state == Formation.State.FREE
	active_windows = 0
	for unit: Unit in members:
		var entry: Dictionary = members[unit]
		var state: StringName = entry.state
		if state == &"free":
			continue
		if unit.health <= 0 or unit.control_state > CombatControl.State.STAGGER_WEAK or unit.is_pinned():
			_finish_unit(unit, entry)
			continue
		entry.age += delta
		if state == &"windup":
			var delay: float = entry.delay
			if casting_from_march:
				var old_slot: Vector3 = formation.assigned.get(unit, unit.position)
				# A marcher already at its cut-in point starts the roll without a stop.
				if old_slot.distance_squared_to(unit.position) <= float(params.march_cut_in_radius) ** 2:
					delay = 0.0
				else:
					delay = minf(delay, float(params.march_lead_max))
			if float(entry.age) + EPSILON >= delay:
				entry.duration = _travel_time(unit.position, entry.slot)
				_change(entry, &"roll")
		elif state == &"settle" and float(entry.age) + EPSILON >= float(params.settle):
			_change(entry, &"slash")
		entry.window = _window_open(entry)
		if entry.window:
			unit.dodge_arrow_total = float(params.dodge_arrow_total)
			unit.dodge_front_cos = cos(deg_to_rad(float(params.dodge_half_angle)))
			unit.dodge_hit_cutoff = int(params.dodge_hit_cutoff) as CombatControl.State
			active_windows += 1
		else:
			unit.dodge_arrow_total = -1.0


func _change(entry: Dictionary, next: StringName) -> void:
	entry.state = next
	entry.age = 0.0


func _window_open(entry: Dictionary) -> bool:
	return entry.state == &"roll" and float(entry.age) + EPSILON >= float(params.pass_margin_start) \
		and float(entry.age) < float(entry.duration) - float(params.pass_margin_end)


func melee_partial_free() -> bool:
	return not landings.is_empty()


func melee_uses_free(unit: Unit) -> bool:
	var entry: Dictionary = members.get(unit, {})
	return not entry.is_empty() and entry.state == &"free"


func melee_suppresses_basic(unit: Unit) -> bool:
	return members.has(unit) and not melee_uses_free(unit)


func melee_pose(unit: Unit, _delta: float) -> bool:
	var entry: Dictionary = members.get(unit, {})
	if entry.is_empty() or entry.state == &"free":
		return false
	unit.pose_phase = StringName("ROLL_" + String(entry.state).to_upper())
	unit.pose_phase_age = float(entry.age)
	return true


func melee_movement(unit: Unit, delta: float) -> Vector3:
	var entry: Dictionary = members.get(unit, {})
	if entry.is_empty() or entry.state == &"free":
		return Vector3.INF
	var point: Vector3 = entry.slot
	var offset := (point - unit.position).slide(Vector3.UP)
	var rate: float = params.steer_rate
	match entry.state:
		&"windup":
			if casting_from_march and formation.assigned.has(unit):
				return formation.slot_velocity(unit, float(owner().definition.speed), delta)
			unit.face_direction(offset, delta, rate)
		&"roll":
			unit.face_direction(offset, delta, rate)
			var available := maxf(0.0, float(params.roll_distance_max) - float(entry.spent))
			var travel := offset.limit_length(minf(available, float(params.roll_speed) * delta))
			var block := _brace_contact(unit, travel)
			if block:
				_finish_unit(unit, entry)
				return Vector3.ZERO
			return travel / delta
		&"settle":
			unit.face_direction(zone.heading, delta, rate)
			var available := maxf(0.0, float(params.roll_distance_max) - float(entry.spent))
			return offset.limit_length(minf(available, float(params.roll_speed) * delta)) / delta
		&"slash":
			unit.face_direction(zone.heading, delta, rate)
	return Vector3.ZERO


func melee_after_move(unit: Unit, from: Vector3, to: Vector3, _delta: float) -> void:
	var entry: Dictionary = members.get(unit, {})
	if entry.is_empty() or entry.state == &"free":
		return
	if entry.state in [&"roll", &"settle"]:
		entry.spent += from.distance_to(to)
	for source: Node in host.hazard_sources:
		if source.hazards.crosses_tagged_zone(from, to, unit.team, &"fire", host.clock):
			_fire_interrupt(unit, entry, Vector3.ZERO, 0)
			return


func melee_pair_clearance(a: Unit, b: Unit) -> bool:
	if active_windows <= 0:
		return false
	if a.team == b.team:
		return _unit_window(a) and _unit_window(b)
	var rolling := a if a.team > 0 else b
	if not _unit_window(rolling):
		return false
	var other := b if rolling == a else a
	if other.team == 0 or other.mounted_pose or other.mount != null or bool(other.profile.get("roll_solid", false)):
		return false
	var offset := (rolling.position - other.position).slide(Vector3.UP)
	var probe: Dictionary = params.brace_probe
	return not other.brace_faces(offset, rolling.basis.z, cos(float(probe.cone)))


func _unit_window(unit: Unit) -> bool:
	var entry: Dictionary = members.get(unit, {})
	return not entry.is_empty() and bool(entry.window)


func _brace_contact(unit: Unit, travel: Vector3) -> Unit:
	if travel.length_squared() <= EPSILON * EPSILON:
		return null
	var probe: Dictionary = params.brace_probe
	var cosine := cos(float(probe.cone))
	var limit := float(probe.reach) ** 2
	var at := unit.position + travel
	for enemy: Unit in host.ready_enemy_list:
		if enemy.position.distance_squared_to(at) <= limit and enemy.brace_faces(unit.position - enemy.position, travel, cosine):
			return enemy
	return null


func complete_step() -> void:
	for unit: Unit in members:
		var entry: Dictionary = members[unit]
		if entry.state != &"roll" or float(entry.age) + EPSILON < float(entry.duration):
			continue
		entry.window = false
		unit.dodge_arrow_total = -1.0
		var at: Vector3 = entry.slot
		var radius: float = params.arrival_radius
		if unit.position.distance_squared_to(at) > radius * radius and bool(entry.next_slot):
			entry.slot = _alternate(unit, at)
			entry.next_slot = false
		_change(entry, &"settle")


func melee_release(unit: Unit) -> void:
	var entry: Dictionary = members.get(unit, {})
	if entry.is_empty() or entry.state != &"slash" or float(entry.age) + EPSILON < float(params.land_release):
		return
	if unit.health > 0 and unit.control_state <= CombatControl.State.STAGGER_WEAK and not unit.is_pinned():
		var target := _slash_target(unit)
		if target:
			_slash(unit, target)
	landings[unit] = {"slot": entry.slot, "at": unit.position, "frame": int(host.physics_tick)}
	_finish_unit(unit, entry)
	if landings.size() == members.size():
		_complete()


func melee_flush_reactions() -> void:
	if members.is_empty():
		return
	for entry: Dictionary in members.values():
		if entry.state != &"free":
			return
	_complete()


func _slash_target(unit: Unit) -> Unit:
	var best := INF
	var selected: Unit
	var cosine := cos(deg_to_rad(float(params.slash_half_angle)))
	var reach := float(params.slash_reach) ** 2
	for enemy: Unit in host.ready_enemy_list:
		if enemy.health <= 0 or hits.has(enemy) or not GroundTarget.contains(zone, enemy.position):
			continue
		var offset := (enemy.position - unit.position).slide(Vector3.UP)
		var distance := offset.length_squared()
		if distance > reach or unit.basis.z.dot(offset.normalized()) < cosine:
			continue
		var score := distance - (100.0 if enemy.statuses.has(params.consume_status) else 0.0)
		if score < best:
			best = score
			selected = enemy
	return selected


func _slash(unit: Unit, target: Unit) -> void:
	var tag: StringName = params.consume_status
	var chasing := target.statuses.has(tag)
	var status_seq: int = target.statuses.param(tag, &"seq", 0)
	var direction := (target.position - unit.position).slide(Vector3.UP).normalized()
	var amount := roundi(float(params.damage) * float(params.chase_multiplier)) if chasing else int(params.damage)
	var origin := &"chase" if chasing else &"slash"
	var result: int = host.melee_contact(unit, target, amount, direction,
		params.chase_control if chasing else params.control,
		{"origin": origin, "cast_id": cast_id, "damage_tag": params.damage_tag, "status_seq": status_seq,
			"melee_guard_cost": params.chase_guard_cost if chasing else params.melee_guard_cost},
		float(params.chase_push) if chasing else 0.0)
	if result == 0:
		return
	hits[target] = origin
	if chasing:
		target.statuses.remove(tag)
		target.statuses.remove_min_speed_factor(tag)


func _finish_unit(unit: Unit, entry: Dictionary) -> void:
	entry.window = false
	entry.state = &"free"
	unit.melee_skill = null
	unit.dodge_arrow_total = -1.0
	unit.pose_phase = &"FOLLOW"


func melee_on_unformed(command: Formation.State) -> void:
	if command == Formation.State.FOLLOW and interrupts_on(&"c"):
		interrupt()
	elif phase != &"":
		free_intent = true


func interrupt() -> void:
	for unit: Unit in members:
		_finish_unit(unit, members[unit])
	members.clear()
	active_windows = 0
	finish()


func _complete() -> void:
	members.clear()
	active_windows = 0
	complete()


func melee_tagged_hit(unit: Unit, event: Dictionary) -> void:
	var entry: Dictionary = members.get(unit, {})
	var components: Dictionary = event.tags
	if not entry.is_empty() and entry.state != &"free" and float(components.get(&"fire", 0.0)) > 0.0:
		_fire_interrupt(unit, entry, event.direction, int(event.hp_loss))


func _fire_interrupt(unit: Unit, entry: Dictionary, direction: Vector3, loss: int) -> void:
	_finish_unit(unit, entry)
	host.record_melee_event(&"fire_interrupt", unit, unit, direction, unit.guard_value,
		loss, {"origin": &"roll", "cast_id": cast_id})
	host.show_fire_interrupt()


func _retarget() -> void:
	var roster: Array[Unit] = []
	var center := Vector3.ZERO
	var budget := 0.0
	for unit: Unit in members:
		var entry: Dictionary = members[unit]
		if entry.state not in [&"windup", &"roll"]:
			continue
		roster.append(unit)
		center += unit.position
		budget += _remaining_travel(entry)
	if roster.is_empty():
		return
	center /= roster.size()
	var next := zone.duplicate()
	next.center = center + (formation.center - center).slide(Vector3.UP).limit_length(budget / roster.size())
	next.heading = formation.heading
	var slots := _legal_slots(next)
	for unit: Unit in members:
		if unit not in roster:
			var entry: Dictionary = members[unit]
			slots.erase(entry.slot)
	var assignment := _assign(roster, slots)
	if assignment.is_empty():
		return
	zone = next
	reserved = slots
	for unit: Unit in assignment:
		var entry: Dictionary = members[unit]
		entry.slot = assignment[unit]


func _remaining_travel(entry: Dictionary) -> float:
	var distance := maxf(0.0, float(params.roll_distance_max) - float(entry.get("spent", 0.0)))
	if entry.get("state") == &"roll":
		distance = minf(distance, maxf(0.0, float(entry.duration) - float(entry.age)) * float(params.roll_speed))
	return distance


func _travel_time(from: Vector3, to: Vector3) -> float:
	return clampf(from.distance_to(to) / float(params.roll_speed),
		float(params.roll_time_min), float(params.roll_time_max))


func _legal_slots(target: Dictionary) -> Array[Vector3]:
	var slots: Array[Vector3] = []
	var grid: Vector2i = params.slot_grid
	var size: Vector2 = target.size
	var forward: Vector3 = target.heading
	var across := Vector3.UP.cross(forward)
	var center: Vector3 = target.center
	var limit := Stage.FIELD_LIMIT - float(host.UNIT_RADIUS)
	var rock_limit := Stage.ROCK_RADIUS + float(host.UNIT_RADIUS)
	var spacing: float = params.slot_spacing
	for row in grid.y:
		for column in grid.x:
			var lateral := (column - (grid.x - 1) * 0.5) * spacing
			var depth := (row - (grid.y - 1) * 0.5) * spacing
			if absf(lateral) > size.x * 0.5 - float(params.slot_margin) + EPSILON or absf(depth) > size.y * 0.5 - float(params.slot_margin) + EPSILON:
				continue
			var slot := center + across * lateral + forward * depth
			if absf(slot.x) > limit or absf(slot.z) > limit:
				continue
			var legal := true
			for rock: Vector3 in host.stage.obstacles:
				if slot.distance_squared_to(rock) < rock_limit * rock_limit:
					legal = false
					break
			if legal:
				for enemy: Unit in host.enemies:
					if enemy.health > 0 and (enemy.spear_braced or enemy.mounted_pose or bool(enemy.profile.get("roll_solid", false))) \
							and slot.distance_squared_to(enemy.position) < float(params.enemy_clearance) ** 2:
						legal = false
						break
			if legal:
				slots.append(slot)
	return slots


func _alternate(unit: Unit, current: Vector3) -> Vector3:
	var best := unit.position.distance_squared_to(current)
	var selected := current
	var left := float(params.roll_distance_max) - float(members[unit].spent)
	for slot: Vector3 in reserved:
		var distance := unit.position.distance_squared_to(slot)
		if distance >= best or distance > left * left or distance > (float(params.roll_speed) * float(params.settle)) ** 2:
			continue
		var taken := false
		for entry: Dictionary in members.values():
			if entry.slot == slot:
				taken = true
				break
		if not taken:
			best = distance
			selected = slot
	return selected


# Rectangular minimum-cost matching. Dummy columns cost more than all reachable
# edges combined, so the assignment first maximizes the number of occupied slots.
func _assign(roster: Array[Unit], slots: Array[Vector3]) -> Dictionary:
	var result := {}
	var rows := roster.size()
	var columns := slots.size() + rows
	if rows == 0 or slots.is_empty():
		return result
	var u := PackedFloat64Array()
	var v := PackedFloat64Array()
	var matching := PackedInt32Array()
	var way := PackedInt32Array()
	u.resize(rows + 1)
	v.resize(columns + 1)
	matching.resize(columns + 1)
	way.resize(columns + 1)
	for row in range(1, rows + 1):
		matching[0] = row
		var column := 0
		var distances := PackedFloat64Array()
		var used := PackedByteArray()
		distances.resize(columns + 1)
		distances.fill(INF)
		used.resize(columns + 1)
		while true:
			used[column] = 1
			var index := matching[column]
			var unit := roster[index - 1]
			var entry: Dictionary = members.get(unit, {})
			var budget := _remaining_travel(entry)
			var next := 0
			var gain := INF
			for j in range(1, columns + 1):
				if used[j]:
					continue
				var cost := UNASSIGNED
				if j <= slots.size():
					cost = unit.position.distance_squared_to(slots[j - 1])
					if cost > budget * budget + EPSILON:
						cost = UNREACHABLE
				var reduced := cost - u[index] - v[j]
				if reduced < distances[j]:
					distances[j] = reduced
					way[j] = column
				if distances[j] < gain:
					gain = distances[j]
					next = j
			for j in range(columns + 1):
				if used[j]:
					u[matching[j]] += gain
					v[j] -= gain
				else:
					distances[j] -= gain
			column = next
			if matching[column] == 0:
				break
		while column != 0:
			var next := way[column]
			matching[column] = matching[next]
			column = next
	for column in range(1, slots.size() + 1):
		if matching[column] != 0:
			result[roster[matching[column] - 1]] = slots[column - 1]
	return result


func melee_anchors_contact(unit: Unit) -> bool:
	var entry: Dictionary = members.get(unit, {})
	if entry.is_empty():
		return false
	var state: StringName = entry.state
	return state in [&"settle", &"slash"] or (state == &"roll" and not bool(entry.window)
		and float(entry.age) >= float(entry.duration) - float(params.pass_margin_end))
