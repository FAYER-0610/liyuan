extends "res://scripts/skills/timed_volley.gd"

var _fired := false
var _heading := Vector3.FORWARD


func start(_target := {}) -> void:
	_heading = regiment.current_heading()
	for unit: Unit in regiment.gunners:
		Ranged.clear_pose(unit)
	begin(&"kneeling")
	ready_at = host.clock + float(params.cooldown)
	_fired = false


func step(_delta: float) -> void:
	phase_age = host.clock - phase_started_at
	if phase_age + 0.000001 >= float(params.windup) + float(params.hold) + float(params.rise):
		finish()


func interrupt() -> void:
	for unit: Unit in regiment.gunners:
		Ranged.clear_pose(unit)
	finish()


func status_text() -> String:
	var text := super.status_text()
	return "跪射 / " + text if phase != &"" else text


func pose_unit(unit: Unit, delta: float) -> void:
	unit.pose_phase = &"low_release"
	unit.pose_phase_age = phase_age
	var hold_end := float(params.windup) + float(params.hold)
	unit.kneel_weight = smoothstep(0.0, params.windup, phase_age) \
		* (1.0 - smoothstep(hold_end, hold_end + float(params.rise), phase_age))
	if unit.can_move() and unit.action != Unit.Action.ATTACK:
		unit.face_direction(_heading, delta, params.turn_rate)


func complete_step() -> void:
	if _fired or phase_age + 0.000001 < float(params.windup):
		return
	_fired = true
	for unit: Unit in regiment.gunners:
		if not unit.can_act():
			continue
		var facing := unit.basis.z.slide(Vector3.UP).normalized()
		var target := regiment.nearest(unit.position, host.ready_enemy_list, INF, facing, params.angle_cos)
		var origin := regiment.muzzle(unit)
		var aim := (target.position - origin).slide(Vector3.UP).normalized() if target else _heading
		regiment.fire(unit, origin, _heading if aim.is_zero_approx() else aim, params.projectile, params.damage, params.reach)
