extends "res://scripts/skills/regiment_skill.gd"

const Mounted = preload("res://scripts/regiments/mounted_regiment.gd")

var hiding_age := 0.0
var _seek_assignments := {}
var _finished_riders := {}
var _seen_order := -1


func can_start() -> String:
	if phase == &"hiding":
		return ""
	if owner().active_skill:
		return "技能进行中"
	return "%.1fs" % remaining if remaining > 0.000001 else ""


func status_text() -> String:
	match phase:
		&"windup":
			return "侧挂"
		&"hiding":
			return "潜驰 · 1 翻身斩"
		&"dismount_slash":
			return "翻身"
	return "%.1fs" % remaining if remaining > 0.0 else "就绪"


func start(_target := {}) -> void:
	var regiment := owner() as Mounted
	if phase == &"hiding":
		for unit: Unit in regiment.rider_states:
			var rider: Dictionary = regiment.rider_states[unit]
			if rider.skill_phase == &"hiding":
				_begin_slash(unit, rider, true)
		enter(&"dismount_slash")
		return
	_seek_assignments.clear()
	_finished_riders.clear()
	_seen_order = formation.order_number
	var seek_range := float(params.get("seek_range", 30.0))
	var scan_interval := float(params.get("scan_interval", 0.15))
	for unit: Unit in regiment.rider_states:
		if unit.health <= 0 or unit.is_pinned() or not unit.can_move():
			continue
		var rider: Dictionary = regiment.rider_states[unit]
		var threat := regiment.nearest(unit, INF, true, host.enemies)
		rider.hide_side = -regiment.side_of(unit, threat.position) if threat else 1.0
		rider.hide_heading = unit.basis.z
		rider.reached_order = false
		var target := regiment.pick_charge_target(unit, seek_range, _seek_assignments, host.enemies)
		rider.seek_target = target
		rider.seek_scan_at = host.clock + scan_interval + fposmod(unit.clock, 0.07)
		if target:
			_seek_assignments[target] = int(_seek_assignments.get(target, 0)) + 1
			var toward := Mounted._horizontal(target.position - unit.position)
			if toward.length_squared() > 0.0001:
				rider.hide_heading = toward.normalized()
		rider.skill_phase = &"windup"
		rider.skill_age = 0.0
		if unit.action == Unit.Action.ATTACK:
			unit.action = Unit.Action.IDLE
			unit.elapsed = 0.0
			unit.strike = false
	hiding_age = 0.0
	enter(&"windup")


func step(delta: float) -> void:
	var regiment := owner() as Mounted
	if formation.order_number != _seen_order:
		_seen_order = formation.order_number
		for unit: Unit in regiment.rider_states:
			var rider: Dictionary = regiment.rider_states[unit]
			rider.reached_order = false
			_finished_riders.erase(unit)
	if phase == &"windup" and phase_age + 0.000001 >= float(params.windup):
		enter(&"hiding")
		for unit: Unit in regiment.rider_states:
			var rider: Dictionary = regiment.rider_states[unit]
			if rider.skill_phase != &"windup":
				continue
			rider.skill_phase = &"hiding"
			rider.hide_weight = 1.0
			unit.statuses.apply(&"saddle_hide", params.duration,
				{&"side": rider.hide_side, &"arrow_multiplier": params.arrow_multiplier,
					&"exposed_cos": params.exposed_cos})
	elif phase == &"hiding":
		hiding_age += delta


func mounted_order(unit: Unit, rider: Dictionary, delta: float) -> Dictionary:
	var regiment := owner() as Mounted
	match rider.skill_phase:
		&"windup":
			rider.hide_weight = smoothstep(0.0, params.windup, phase_age)
			if formation.state == Formation.State.MARCH and not bool(rider.get("reached_order", false)):
				var march := regiment._command_order(unit, rider, delta)
				if not march.is_empty() and not march.get("braking", false):
					return march
			var seek := _seek_direction(unit, rider)
			if not seek.is_zero_approx():
				if formation.state == Formation.State.MARCH:
					rider.reached_order = true
				return {"heading": seek, "speed": params.speed}
			return regiment._command_order(unit, rider, delta)
		&"hiding":
			var near := regiment.nearest(unit, params.trigger_range)
			if not near:
				return _charge_order(unit, rider, delta)
			unit.statuses.remove(&"saddle_hide")
			_begin_slash(unit, rider, true, near)
		&"":
			if _finished_riders.has(unit) and bool(params.get("finish_to_free", false)):
				return regiment.free_order(unit, rider, delta)
			return {}
	unit.statuses.remove(&"saddle_hide")
	rider.skill_age += delta
	rider.hide_weight = 1.0 - smoothstep(0.0, params.slash_time, rider.skill_age)
	if rider.skill_phase == &"dismount_slash":
		rider.slash_age = rider.skill_age
		rider.slash_side = rider.hide_side
	if float(rider.skill_age) + 0.000001 >= float(params.slash_time):
		mounted_interrupt(unit, rider)
		if bool(params.get("finish_to_free", false)):
			_finished_riders[unit] = true
			rider.ai_phase = &"APPROACH"
			rider.scan_at = -INF
			rider.stuck_age = 0.0
			rider.escaping = false
			return regiment.free_order(unit, rider, delta)
		return {}
	return _slash_order(unit, rider)


func _charge_order(unit: Unit, rider: Dictionary, delta: float) -> Dictionary:
	var regiment := owner() as Mounted
	if formation.state == Formation.State.MARCH and not bool(rider.get("reached_order", false)):
		var order := regiment._command_order(unit, rider, delta)
		if not order.is_empty():
			if not order.get("braking", false):
				order.speed = params.speed
				return order
			var seek := _seek_direction(unit, rider)
			if not seek.is_zero_approx():
				rider.reached_order = true
				return {"heading": seek, "speed": params.speed}
			order.speed = minf(order.speed, params.speed)
			return order
	var seek := _seek_direction(unit, rider)
	if not seek.is_zero_approx():
		return {"heading": seek, "speed": params.speed}
	return {"heading": regiment._avoid_obstacles(unit, rider.hide_heading), "speed": params.speed}


func _slash_order(unit: Unit, rider: Dictionary) -> Dictionary:
	var regiment := owner() as Mounted
	return {"heading": regiment._avoid_obstacles(unit, rider.hide_heading), "speed": params.speed}


func _seek_direction(unit: Unit, rider: Dictionary) -> Vector3:
	var regiment := owner() as Mounted
	var seek_range := float(params.get("seek_range", 30.0))
	var target := rider.get("seek_target") as Unit
	var target_invalid := not is_instance_valid(target) or target.health <= 0 \
		or Mounted._horizontal(target.position - unit.position).length_squared() > seek_range * seek_range
	if target_invalid or host.clock >= float(rider.get("seek_scan_at", -INF)):
		_release_seek(rider)
		target = regiment.pick_charge_target(unit, seek_range, _seek_assignments)
		rider.seek_target = target
		rider.seek_scan_at = host.clock + float(params.get("scan_interval", 0.15)) + fposmod(unit.clock, 0.07)
		if target:
			_seek_assignments[target] = int(_seek_assignments.get(target, 0)) + 1
	if not target:
		return Vector3.ZERO
	var toward := Mounted._horizontal(target.position - unit.position)
	if toward.length_squared() <= 0.0001:
		return Vector3.ZERO
	var heading := regiment._avoid_obstacles(unit, toward.normalized())
	rider.hide_heading = heading
	return heading


func _release_seek(rider: Dictionary) -> void:
	var old := rider.get("seek_target") as Unit
	if old != null and is_instance_valid(old) and _seek_assignments.has(old):
		var left := int(_seek_assignments[old]) - 1
		if left <= 0:
			_seek_assignments.erase(old)
		else:
			_seek_assignments[old] = left
	rider.seek_target = null


func _begin_slash(unit: Unit, rider: Dictionary, slash: bool, near: Unit = null) -> void:
	var regiment := owner() as Mounted
	_release_seek(rider)
	rider.hide_heading = unit.basis.z
	if slash:
		var target := near if near else regiment.nearest(unit, float(params.trigger_range) + 1.0)
		if target:
			var toward := Mounted._horizontal(target.position - unit.position)
			if toward.length_squared() > 0.0001:
				rider.hide_heading = toward.normalized()
	_recover(rider, slash)


func _recover(rider: Dictionary, slash: bool) -> void:
	rider.skill_phase = &"dismount_slash" if slash else &"reseat"
	rider.skill_age = 0.0
	rider.slash_duration = params.slash_time
	rider.slash_fired = false


func mounted_after_move(unit: Unit, rider: Dictionary, _from: Vector3, _delta: float) -> void:
	if rider.skill_phase != &"dismount_slash" or rider.slash_fired or float(rider.skill_age) + 0.000001 < float(params.slash_release):
		return
	var regiment := owner() as Mounted
	var direction := unit.basis.z
	var lateral := unit.basis.x * float(rider.hide_side)
	rider.slash_fired = true
	regiment.emit_slash(unit, rider.hide_side, &"saddle_slash")
	for enemy in regiment.threats:
		var offset := Mounted._horizontal(enemy.position - unit.position)
		if enemy.health <= 0 or offset.length_squared() > float(params.reach) ** 2 \
				or (offset.dot(lateral) < 0.0 and offset.dot(direction) <= 0.0):
			continue
		enemy.damage(params.damage, offset.normalized(), params.control)


func mounted_brace_multiplier(rider: Dictionary) -> float:
	return params.brace_multiplier if rider.skill_phase == &"windup" or float(rider.hide_weight) > 0.0 else 1.0


func mounted_interrupt(unit: Unit, rider: Dictionary) -> void:
	_release_seek(rider)
	_finished_riders.erase(unit)
	if rider.skill_phase == &"":
		return
	unit.statuses.remove(&"saddle_hide")
	rider.skill_phase = &""
	rider.skill_age = 0.0
	rider.hide_weight = 0.0
	rider.slash_age = -1.0


func interrupt() -> void:
	var regiment := owner() as Mounted
	for unit: Unit in regiment.rider_states:
		mounted_interrupt(unit, regiment.rider_states[unit])
	_seek_assignments.clear()
	_finished_riders.clear()
	remaining = params.cooldown
	finish()


func complete_step() -> void:
	var regiment := owner() as Mounted
	var any_hiding := false
	var any_active := false
	for unit: Unit in regiment.rider_states:
		var rider: Dictionary = regiment.rider_states[unit]
		if unit.health <= 0 or unit.is_pinned():
			mounted_interrupt(unit, rider)
		any_hiding = any_hiding or rider.skill_phase == &"hiding"
		any_active = any_active or rider.skill_phase != &""
	if not any_active:
		remaining = params.cooldown
		_seek_assignments.clear()
		_finished_riders.clear()
		complete()
	elif phase == &"hiding" and (not any_hiding or hiding_age + 0.000001 >= float(params.duration)):
		for unit: Unit in regiment.rider_states:
			var rider: Dictionary = regiment.rider_states[unit]
			if rider.skill_phase == &"hiding":
				_begin_slash(unit, rider, false)
		enter(&"dismount_slash")
