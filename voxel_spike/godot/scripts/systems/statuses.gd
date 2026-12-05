extends RefCounted

signal applied(name: StringName)

var clock := 0.0
var _states := {}
var _windows := {}
var periodic_damage: Dictionary = {}
var _speed_limits: Dictionary = {}
const EPSILON := 0.000001


func apply(name: StringName, duration: float, params := {}) -> void:
	_states[name] = {"until": clock + duration, "params": params}
	applied.emit(name)


func has(name: StringName) -> bool:
	return clock < until(name)


func until(name: StringName) -> float:
	var end: float = _states[name].until if _states.has(name) else -INF
	if periodic_damage.has(name):
		end = maxf(end, periodic_damage[name].until)
	if name == &"slowed":
		for source: StringName in _speed_limits:
			var limit: Dictionary = _speed_limits[source]
			end = maxf(end, float(limit.until))
	return end


func param(name: StringName, key: StringName, fallback: Variant = null) -> Variant:
	var value: Variant = fallback
	var has_value := false
	if _states.has(name):
		var state: Dictionary = _states[name]
		if clock < float(state.until):
			var params: Dictionary = state.params
			has_value = params.has(key)
			value = params.get(key, fallback)
	if name == &"slowed" and key == &"speed_factor":
		for source: StringName in _speed_limits:
			var limit: Dictionary = _speed_limits[source]
			var factor: float = limit.factor
			if clock + EPSILON < float(limit.until) and (not has_value or value == null or factor < float(value)):
				value = factor
				has_value = true
	return value


func remove(name: StringName) -> void:
	_states.erase(name)
	periodic_damage.erase(name)
	if name == &"slowed":
		_speed_limits.clear()


func clear() -> void:
	_states.clear()
	_windows.clear()
	clear_periodic_damage()
	_speed_limits.clear()


## Records an occurrence and returns the count in the inclusive trailing window.
func count_in_window(name: StringName, window: float) -> int:
	if not _windows.has(name):
		_windows[name] = PackedFloat64Array()
	var times: PackedFloat64Array = _windows[name]
	var first := 0
	while first < times.size() and clock - times[first] > window + 0.000001:
		first += 1
	if first > 0:
		times = times.slice(first)
	times.append(clock)
	_windows[name] = times
	return times.size()


func apply_periodic_damage(name: StringName, duration: float, source_team: int, damage: Dictionary,
		tick_interval: float, multiplier: float = 1.0) -> void:
	if duration <= 0.0 or tick_interval <= 0.0 or damage.is_empty():
		return
	var current: Dictionary = periodic_damage.get(name, {})
	if current.is_empty() or clock >= float(current.until) - EPSILON:
		current = {"next": clock + tick_interval, "interval": tick_interval, "power": -INF}
	var power := 0.0
	for amount: float in damage.values():
		power += amount * multiplier
	if power > float(current.power):
		current.merge({"power": power, "damage": damage, "source_team": source_team, "multiplier": multiplier}, true)
	current.until = clock + duration
	periodic_damage[name] = current
	applied.emit(name)


func step_periodic_damage(deal: Callable) -> void:
	for name: StringName in periodic_damage.keys():
		var entry: Dictionary = periodic_damage.get(name, {})
		while not entry.is_empty() and periodic_damage.has(name) \
				and float(entry.next) <= minf(clock, entry.until) + EPSILON:
			entry.next = float(entry.next) + float(entry.interval)
			deal.call(entry.damage, entry.source_team, entry.multiplier)
		if not entry.is_empty() and clock + EPSILON >= float(entry.until):
			periodic_damage.erase(name)


func clear_periodic_damage() -> void:
	periodic_damage.clear()


func apply_min_speed_factor(source: StringName, duration: float, speed_factor: float) -> void:
	# 移除已经过期的来源，避免长期交战累积旧区 ID。
	for name: StringName in _speed_limits.keys():
		var limit: Dictionary = _speed_limits[name]
		if clock + EPSILON >= float(limit.until):
			_speed_limits.erase(name)
	_speed_limits[source] = {"until": clock + duration, "factor": speed_factor}
	applied.emit(&"slowed")


static func apply_dot(target_statuses: RefCounted, effect: Dictionary, team: int, multiplier: float = 1.0) -> void:
	if not effect.is_empty():
		target_statuses.apply_periodic_damage(effect.status, effect.duration, team, effect.damage,
			float(effect.get("tick_interval", 1.0)), multiplier)


func remove_min_speed_factor(source: StringName) -> void:
	_speed_limits.erase(source)
