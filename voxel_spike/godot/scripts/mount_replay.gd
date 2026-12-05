extends RefCounted

const Unit = preload("res://scripts/unit.gd")

const END_AT := 34.0
const MOMENTS := {
	"01_summon": 1.18,
	"02_idle": 3.13,
	"03_sprint": 15.83,
	"04_gallop": 6.25,
	"05_left_slash": 7.30,
	"06_right_slash": 8.15,
	"07_q_windup": 10.59,
	"08_q_apex": 10.83,
	"09_q_impact": 11.13,
	"10_dissolve": 10.74,
	"11_dismount": 30.45,
	"12_horse_jump": 3.85,
}
const BUTTONS := {
	1.0: "b",
	3.40: "jump",
	7.03: "attack", 7.88: "attack", 8.75: "attack", 8.98: "attack",
	10.55: "q",
	11.81: "roll", 12.45: "attack", 12.70: "attack", 13.20: "attack",
	14.45: "b", 30.0: "b",
	30.88: "roll", 31.54: "attack", 31.82: "attack", 32.38: "attack", 33.53: "roll",
}

const SECOND_ROUTE := Vector3(-0.49, 0, 0.88)

var previous := 0.0
var previous_yaw := 0.0
var output: String
var screenshots := {}
var events := {}
var final_events: Dictionary = {}
var camera_riding := 0.0
var timeline: Array = []
var complete := false
var gallop_time := INF
var charge_time := INF
var mounted_attackers_peak := 0
var charge_forward_speed := 0.0
var sprint_reverse_at := -INF
var sprint_uturn_elapsed := INF
var rider_threats: Array[Unit] = []
var rider_threat_positions: Array[Vector3] = []
var rider_threat_ready_times: Array[float] = []
var contact_target: Unit
var contact_target_position := Vector3.ZERO
var contact_target_ready_at := 0.0
var leap_targets: Array[Unit] = []
var leap_reserve_positions: Array[Vector3] = []
var late_reserves_prepared := false
var late_reserves_arrived := 0


func input(at: float) -> Dictionary:
	var move := Vector3.ZERO
	var walk := at < 2.35
	var view := _view(at)
	if at < 2.35:
		move = Vector3(0.12, 0, -1.0)
	elif at >= 4.52 and at < 5.15:
		move = Vector3(-0.55, 0, -1.0)
	elif at >= 5.15 and at < 6.13:
		move = Vector3(0.48, 0, -1.0)
	elif at >= 9.52 and at < 10.55:
		move = Vector3(-0.98, 0, -0.19)
		walk = true
	elif at >= 11.45 and at < 11.82:
		move = Vector3(-0.80, 0, 0.66)
	elif at >= 13.66 and at < 15.10:
		move = SECOND_ROUTE
	elif at >= 15.10 and at < 29.28:
		move = Vector3.FORWARD.rotated(Vector3.UP, view)
	elif at >= 30.44 and at < 30.88:
		move = Vector3(-0.6, 0, -0.8)
	elif at >= 33.40 and at < 33.53:
		move = Vector3(0.0, 0.0, -1.0)
	var sprint := (at >= 15.18 and at < 25.46) or (at >= 27.54 and at < 29.24)
	var command := {"move": move.normalized().rotated(Vector3.UP, -view), "walk": walk,
		"look": Vector2(view - previous_yaw, 0.0), "wheel": 0.0, "sprint": sprint,
		"jump": false, "roll": false}
	if previous < 2.90 and at >= 2.90:
		command.wheel = -1.0
	if previous < 3.75 and at >= 3.75:
		command.wheel = 1.0
	for button_time in BUTTONS:
		if previous < button_time and at >= button_time:
			command[BUTTONS[button_time]] = true
	previous = at
	previous_yaw = view
	return command


func _view(at: float) -> float:
	if at < 2.38:
		return -0.48 * smoothstep(1.35, 1.83, at)
	if at < 4.52:
		return lerpf(-0.48, TAU, smoothstep(2.38, 4.35, at))
	var yaw := TAU
	if at < 6.6:
		yaw -= 0.73 * sin(PI * smoothstep(4.52, 6.6, at))
	elif at < 7.58:
		yaw += 1.05 * smoothstep(6.61, 7.0, at) * (1.0 - smoothstep(7.35, 7.57, at))
	elif at < 8.48:
		yaw -= 1.07 * smoothstep(7.58, 7.84, at) * (1.0 - smoothstep(8.32, 8.47, at))
	elif at < 9.62:
		yaw += 0.95 * smoothstep(8.49, 8.73, at) * (1.0 - smoothstep(9.30, 9.61, at))
	elif at < 12.70:
		yaw += 1.22 * smoothstep(9.62, 10.50, at)
		yaw += 1.05 * smoothstep(10.72, 11.10, at)
		yaw -= 0.78 * smoothstep(11.45, 12.19, at)
		yaw += 3.23 * smoothstep(11.96, 12.68, at)
	else:
		var heading := atan2(-SECOND_ROUTE.x, -SECOND_ROUTE.z)
		yaw += lerpf(4.72, heading, smoothstep(13.58, 15.10, at))
		yaw += deg_to_rad(179.7) * smoothstep(16.04, 16.11, at)
		yaw -= clampf(at - 18.00, 0.0, 7.23) * 0.92
		yaw += 0.55 * smoothstep(25.42, 26.12, at)
		yaw -= 2.00 * smoothstep(26.35, 27.75, at)
		yaw -= 0.79 * smoothstep(28.45, 29.15, at)
		yaw -= 2.55 * smoothstep(30.40, 31.30, at)
	return yaw


func event(name: String, clock: float, position: Vector3, stamina: float) -> void:
	events[name] = events.get(name, 0) + 1
	if name == "sprint_reverse" and sprint_reverse_at == -INF:
		sprint_reverse_at = clock
	elif name == "uturn_complete":
		sprint_uturn_elapsed = clock - sprint_reverse_at
	timeline.append({"event": name, "time": snappedf(clock, 0.001),
		"stamina": snappedf(stamina, 0.01), "xy": [snappedf(position.x, 0.01), snappedf(position.z, 0.01)]})


func finish(clock: float, health: int, distance: float, allies_alive: int, enemies_alive: int) -> void:
	if complete or clock < END_AT:
		return
	complete = true
	var summary := FileAccess.open(output.path_join("showcase_events.json"), FileAccess.WRITE)
	if summary:
		summary.store_string(JSON.stringify({"counts": events, "timeline": timeline,
			"player_health_end": health, "player_distance": distance, "duration": clock,
			"allies_alive_end": allies_alive, "enemies_alive_end": enemies_alive,
			"mounted_attackers_peak": mounted_attackers_peak,
			"charge_forward_speed_mps": snappedf(charge_forward_speed, 0.01)}, "\t") + "\n")
	print("MOUNT REPLAY ", JSON.stringify(events), " allies_alive=", allies_alive, " enemies_alive=", enemies_alive)


func stage_combat(arena: Node3D, at: float) -> void:
	if not late_reserves_prepared:
		late_reserves_prepared = true
		for i in range(20, arena.enemies.size()):
			var reserve: Unit = arena.enemies[i]
			reserve.ai_ready_at = INF
			reserve.position.y = -12.0
	if late_reserves_arrived < 6 and at >= 22.35 + float(late_reserves_arrived) * 0.74:
		var reserve: Unit = arena.enemies[20 + late_reserves_arrived]
		late_reserves_arrived += 1
		_stage_late_attack(arena, reserve)
	if leap_targets.is_empty() and arena.riding.airborne() and arena.riding.age >= 0.18:
		var aim: Vector3 = arena.stage.reticle_heading(arena.yaw, arena._battle_camera_pitch())
		var across := aim.cross(Vector3.UP)
		for reserve: Unit in arena.enemies:
			if reserve.health <= 0 or reserve.ai_ready_at <= arena.clock:
				continue
			var lane := -1.0 if leap_targets.is_empty() else 1.0
			leap_targets.append(reserve)
			leap_reserve_positions.append(reserve.position)
			reserve.position = arena.hero.position + Vector3.DOWN * arena.hero.position.y + aim * 1.35 + across * lane * 0.87
			if leap_targets.size() == 2:
				break
	elif not leap_targets.is_empty() and at >= 11.77:
		for i in leap_targets.size():
			leap_targets[i].position = leap_reserve_positions[i]
		leap_targets.clear()
		leap_reserve_positions.clear()
	# Use four reserves in the mounted idle shot so the normal AI still
	# exercises its attack budget. Return them before the timed gallop.
	if at >= 2.62 and at < 2.65 and rider_threats.is_empty():
		var rider: Unit = arena.hero
		for offset in [Vector2(-1.27, -0.55), Vector2(1.27, -0.55), Vector2(-1.27, 0.78), Vector2(1.27, 0.78)]:
			var guard: Unit = arena.enemies[arena.enemies.size() - 1 - rider_threats.size()]
			rider_threats.append(guard)
			rider_threat_positions.append(guard.position)
			rider_threat_ready_times.append(guard.ai_ready_at)
			guard.ai_ready_at = 0.0
			guard.ai_delay = 0.0
			guard.position = rider.position + rider.basis * Vector3(offset.x, 0.0, offset.y)
	elif at >= 4.17 and not rider_threats.is_empty():
		for i in rider_threats.size():
			var guard := rider_threats[i]
			guard.position = rider_threat_positions[i]
			guard.ai_ready_at = rider_threat_ready_times[i]
			guard.ai_target = null
		rider_threats.clear()
	# Place contact targets for the mounted sweeps and foot combo after the
	# earlier steering, stagger, dash and curved leap have changed crowd spacing.
	if contact_target == null:
		if at >= 6.85 and at < 6.89:
			_stage_target(arena, arena.hero.position + arena.hero.basis * Vector3(1.38, 0.0, 0.12))
		elif at >= 7.55 and at < 7.59:
			_stage_target(arena, arena.hero.position + arena.hero.basis * Vector3(-1.38, 0.0, 0.12))
		elif at >= 12.45 and at < 12.48:
			var aim: Vector3 = arena.stage.reticle_heading(arena.yaw, arena._battle_camera_pitch())
			_stage_target(arena, arena.hero.position + aim * 1.14)
	elif (at >= 7.45 and at < 7.55) or (at >= 9.76 and at < 12.45) or at >= 13.56:
		contact_target.position = contact_target_position
		contact_target.ai_ready_at = contact_target_ready_at
		contact_target = null


func _stage_late_attack(arena: Node3D, reserve: Unit) -> void:
	# Keep the rear approach in the mount fixture now that the larger blue unit
	# clears the original front before the second half of the run.
	var flank: Unit
	var flank_entry := Vector3.ZERO
	var room := -INF
	for ally: Unit in arena.allies:
		if ally.health <= 0 or not ally.can_move():
			continue
		var candidate := ally.position - ally.basis.z * 1.08
		if absf(candidate.x) > 20.5 or absf(candidate.z) > 20.5 or candidate.distance_squared_to(arena.hero.position) < 4.0:
			continue
		var nearest := INF
		for other: Unit in arena.allies:
			if other != ally and other.health > 0:
				nearest = minf(nearest, candidate.distance_squared_to(other.position))
		if nearest > room:
			room = nearest
			flank_entry = candidate
			flank = ally
	if flank == null or reserve.health <= 0:
		return
	reserve.position = flank_entry
	reserve.rotation.y = flank.rotation.y
	reserve.ai_ready_at = arena.clock
	reserve.ai_delay = 0.0
	flank.ai_ready_at = arena.clock + 0.38


func _stage_target(arena: Node3D, point: Vector3) -> void:
	for index in range(arena.enemies.size() - 1, -1, -1):
		var enemy: Unit = arena.enemies[index]
		if enemy.health > 0 and enemy.ai_ready_at > arena.clock:
			contact_target = enemy
			break
	if contact_target == null:
		return
	contact_target_position = contact_target.position
	contact_target_ready_at = contact_target.ai_ready_at
	contact_target.ai_ready_at = INF
	contact_target.position = point

func rider_is_exposed(at: float) -> bool:
	return (at >= 13.35 and at < 13.85) or (at >= 32.5 and at < 33.35)
