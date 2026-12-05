extends "res://scripts/skills/zone_volley.gd"

const Stage = preload("res://scripts/stage.gd")

var _locked: Unit
var _last_position := Vector3.ZERO
var _last_heading := Vector3.FORWARD
var _kind: StringName
var _tracking := false


func can_start() -> String:
	var reason := super.can_start()
	if reason.is_empty() and regiment.ammo_arrows < int(params.arrow_cost):
		return "备弹不足"
	return reason


func status_text() -> String:
	if phase == &"" and cooldown_left() <= 0.000001 and regiment.ammo_arrows < int(params.arrow_cost):
		return "备弹不足"
	return super.status_text()


func target_params() -> Dictionary:
	var target: Dictionary = super.target_params()
	var result := target.duplicate()
	var projectile: Dictionary = UnitData.PROJECTILES[params.primed_projectile]
	for effect: Dictionary in projectile.on_hit:
		if effect.effect == &"chain_burst":
			result.chain_effect = effect
			break
	return result


func start(target := {}) -> void:
	var locked: Unit = target.get("locked_unit")
	if not _valid_lock(locked) or not host.enemies.has(locked):
		host.hud.announce("需锁定敌方目标", host.clock, 1.0)
		return
	var position := locked.position.slide(Vector3.UP)
	var shooters := _available_shooters(position)
	if shooters.is_empty():
		host.hud.announce("没有射手可连射", host.clock, 1.0)
		return
	_locked = locked
	_tracking = true
	_last_position = position
	_last_heading = (_last_position - regiment.free_center()).normalized()
	_kind = params.primed_projectile if locked.matches_effect_filter(params.prime_filter) else params.projectile
	_shooters.assign(shooters.slice(0, int(params.shooters)))
	var selection := target.duplicate()
	selection.center = _last_position
	selection.heading = _last_heading
	regiment.spend_arrows(int(params.arrow_cost))
	super.start(selection)


func step(delta: float) -> void:
	if phase == &"windup":
		_update_lock()
		regiment.zone.center = _last_position
		regiment.zone.heading = _last_heading
	super.step(delta)


func _valid_lock(unit: Unit) -> bool:
	if not is_instance_valid(unit) or unit.health <= 0 or unit.team == 0 or unit.team == host.hero.team:
		return false
	var target: Dictionary = params.target
	var distance := (unit.position - regiment.free_center()).slide(Vector3.UP).length_squared()
	return distance <= float(target.max_range) ** 2 + 0.000001


func _update_lock() -> void:
	if not _tracking:
		return
	if not _valid_lock(_locked):
		_tracking = false
		return
	_last_position = _locked.position.slide(Vector3.UP)
	var toward := (_last_position - regiment.free_center()).normalized()
	if not toward.is_zero_approx():
		_last_heading = toward


func _available_shooters(at: Vector3) -> Array[Unit]:
	var roster: Array[Dictionary] = []
	var reach := float(params.shooter_reach)
	for i in host.allies.size():
		var unit: Unit = host.allies[i]
		var distance := (unit.position - at).slide(Vector3.UP).length_squared()
		if unit.can_act() and distance <= reach * reach + 0.000001:
			roster.append({"unit": unit, "distance": distance, "order": i})
	roster.sort_custom(GroundTarget.near_first)
	var result: Array[Unit] = []
	for entry: Dictionary in roster:
		result.append(entry.unit)
	return result


func _release_pattern(wave: int) -> void:
	_update_lock()
	var shooter := _shooters[wave % _shooters.size()]
	var reach := float(params.shooter_reach)
	if not shooter.can_act() or (shooter.position - _last_position).slide(Vector3.UP).length() > reach:
		var replacements := _available_shooters(_last_position)
		if replacements.is_empty():
			return
		shooter = replacements[wave % replacements.size()]
	var motion := Vector3.ZERO
	if _tracking and _step_seconds > 0.0:
		var previous: Vector3 = _target_positions.get(_locked, _locked.position)
		motion = ((_locked.position - previous).slide(Vector3.UP) / _step_seconds).limit_length(float(params.lead_max_speed))
	var spec: Dictionary = UnitData.PROJECTILES[_kind]
	var origin := regiment.muzzle(shooter)
	var center := shooter.position.slide(Vector3.UP)
	var landing := _last_position
	for sample in 4:
		var flight := Projectiles.arc_flight_time((landing - origin).slide(Vector3.UP).length(), spec)
		landing = center + (_last_position + motion * flight - center).limit_length(reach)
		landing.x = clampf(landing.x, -Stage.FIELD_LIMIT, Stage.FIELD_LIMIT)
		landing.z = clampf(landing.z, -Stage.FIELD_LIMIT, Stage.FIELD_LIMIT)
	var pitch := float(params.max_pitch)
	origin = regiment.aim_arc(shooter, landing, spec, pitch)
	_last_aim[shooter] = shooter.aim_yaw
	var travel := (landing - origin).slide(Vector3.UP)
	regiment.fire(shooter, origin, travel.normalized(), _kind, int(params.damage), travel.length(), null, landing, _cast, pitch)


func finish() -> void:
	_locked = null
	_tracking = false
	super.finish()
