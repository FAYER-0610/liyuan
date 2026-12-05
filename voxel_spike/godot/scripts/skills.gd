extends RefCounted

const CombatControl = preload("res://scripts/control.gd")
const Unit = preload("res://scripts/unit.gd")
const Fx = preload("res://scripts/skill_fx.gd")

const COOLDOWNS := {"q": 8.0, "e": 12.0, "t": 40.0}
const CAST_LENGTH := {"q": 1.00, "e": 1.40, "t": 3.40}
const TURN_SPEED := TAU * 1.5
const BURN_INTERVAL := 0.5
const BURN_TICKS := 3
const BURN_DAMAGE := 5
const AURA_TIME := 2.0
const AURA_MULTIPLIER := 1.30
const LUNGE_TIME := 0.17
const REACTION_WINDOW := 0.75

enum Shape { FAN, CIRCLE, LINE }

# Windup and impact times, pose keys, range and half-width (or fan half-angle),
# damage, optional displacement, control, lunge, and turn direction.
const TIMELINES := {
	"q": [
		[0.0, 0.22, &"rise", Shape.FAN, 1.65, 50.0, 12, 0.0, CombatControl.State.STAGGER, 0.32, 1.0],
		[0.32, 0.58, &"cleave", Shape.LINE, 4.0, 0.80, 46, 0.80, CombatControl.State.KNOCKDOWN, 0.54, 1.0],
	],
	"e": [
		[0.0, 0.36, &"spin", Shape.CIRCLE, 2.0, 0.0, 22, 0.0, CombatControl.State.STAGGER, 0.34, 1.0],
		[0.50, 0.86, &"spin_low", Shape.CIRCLE, 2.60, 0.0, 32, 2.0, CombatControl.State.KNOCKBACK, 0.52, -1.0],
	],
	"t": [
		[0.0, 0.28, &"cleave", Shape.FAN, 2.40, 49.0, 16, 0.0, CombatControl.State.STAGGER, 0.38, 1.0],
		[0.40, 0.64, &"sweep", Shape.FAN, 2.45, 90.0, 15, 0.0, CombatControl.State.STAGGER, 0.31, 1.0],
		[0.76, 1.04, &"spin", Shape.CIRCLE, 2.17, 0.0, 17, 0.0, CombatControl.State.STAGGER, 0.38, -1.0],
		[1.16, 1.44, &"thrust", Shape.LINE, 3.10, 0.59, 20, 0.0, CombatControl.State.STAGGER, 0.72, 1.0],
		[1.56, 1.86, &"rise", Shape.FAN, 2.45, 64.0, 17, 0.0, CombatControl.State.STAGGER, 0.45, -1.0],
		[2.00, 2.30, &"spin_low", Shape.CIRCLE, 2.65, 0.0, 20, 0.0, CombatControl.State.STAGGER, 0.45, 1.0],
		[2.44, 2.74, &"sweep", Shape.FAN, 2.85, 96.0, 22, 0.0, CombatControl.State.STAGGER_HEAVY, 0.50, -1.0],
		[2.88, 3.10, &"plant", Shape.CIRCLE, 3.50, 0.0, 63, 1.28, CombatControl.State.LAUNCH, 0.34, 1.0],
	],
}

enum Beat { START, IMPACT, POSE, SHAPE, REACH, WIDTH, DAMAGE, PUSH, CONTROL, STEP, SIDE }

var host: Node3D
var hero: Unit
var fx: Fx
var fx_accepts_skill_key := false
var fx_accepts_blade_tip := false
var skill := ""
var cooldowns := {"q": 0.0, "e": 0.0, "t": 0.0}
var elapsed := 0.0
var aura := 0.0
var segment := 0
var pending_beat: Array = []
var final_impact_at := INF
var fissure := {}
var cast_id := 0
var sample_sparks := 0.0
var sample_charge := 0.0
var recording := false
var casts: Array[Dictionary] = []
var strikes: Array[Dictionary] = []
var burns: Array[Dictionary] = []
var reaction_samples: Array[Dictionary] = []


func _init(arena: Node3D, player: Unit) -> void:
	host = arena
	hero = player
	fx = Fx.new(hero)
	# The renderer on disk at handoff has two extended signatures. Keep the
	# original gameplay contract available while that renderer is replaced.
	for method: Dictionary in fx.get_method_list():
		match method.name:
			&"strike":
				fx_accepts_skill_key = int(method.args[5].type) == TYPE_STRING
			&"fissure":
				fx_accepts_blade_tip = method.args.size() > 4
	host.add_child(fx)


func ready(key: String) -> bool:
	return cooldowns.has(key) and cooldowns[key] <= 0.000001


func request(key: String) -> bool:
	if not ready(key) or (not hero.can_act() and not hero.attack_has_released()):
		return false
	hero.start_action_blend()
	skill = key
	segment = 0
	elapsed = 0.0
	final_impact_at = INF
	cast_id += 1
	cooldowns[key] = COOLDOWNS[key]
	if key == "e":
		sample_charge = 0.0
	hero.exit_knockback_for_attack()
	hero.action = Unit.Action.SKILL
	hero.elapsed = 0.0
	hero.guard_pressed = false
	hero.queued_attack = false
	hero.recoil = Vector3.ZERO
	hero.cast_armor = CombatControl.Armor.ALL if key == "t" else CombatControl.Armor.STAGGER
	_set_pose(TIMELINES[key][0], float(TIMELINES[key][1][Beat.START]))
	if recording:
		casts.append({"id": cast_id, "skill": key, "input_s": host.raw_clock})
	return true


func can_cancel(delay: float) -> bool:
	return locked() and host.raw_clock + 0.000001 >= final_impact_at + delay


func finish_cast() -> void:
	hero.start_action_blend()
	_end_cast()
	hero.action = Unit.Action.IDLE
	hero.elapsed = 0.0


func advance_hitstop(delta: float) -> void:
	if locked() and final_impact_at != INF:
		elapsed += delta

func locked() -> bool:
	return hero.action == Unit.Action.SKILL


func advance(delta: float, aim: Vector3) -> Vector3:
	for key: String in COOLDOWNS:
		cooldowns[key] = maxf(0.0, cooldowns[key] - delta)
	aura = maxf(0.0, aura - delta) if hero.health > 0 else 0.0
	_advance_burn(delta)
	if skill.is_empty():
		return Vector3.ZERO
	if not locked():
		_end_cast()
		return Vector3.ZERO

	var before := elapsed
	elapsed += delta
	var timeline: Array = TIMELINES[skill]
	if elapsed + 0.000001 >= CAST_LENGTH[skill]:
		finish_cast()
		return Vector3.ZERO
	if segment + 1 < timeline.size() and elapsed + 0.000001 >= float(timeline[segment + 1][Beat.START]):
		hero.start_action_blend(minf(0.08, (float(timeline[segment + 1][Beat.IMPACT]) - float(timeline[segment + 1][Beat.START])) * 0.32))
		segment += 1

	var target_angle := atan2(aim.x, aim.z)
	var angle_step := clampf(angle_difference(hero.rotation.y, target_angle), -TURN_SPEED * delta, TURN_SPEED * delta)
	hero.rotation.y = wrapf(hero.rotation.y + angle_step, -PI, PI)

	var beat: Array = timeline[segment]
	var impact: float = beat[Beat.IMPACT]
	var recovery := float(timeline[segment + 1][Beat.START]) if segment + 1 < timeline.size() else float(CAST_LENGTH[skill])
	_set_pose(beat, recovery)
	if elapsed + 0.000001 >= impact and before + 0.000001 < impact:
		pending_beat = beat
	var windup := impact - float(beat[Beat.START])
	var start := impact - minf(LUNGE_TIME, windup * 0.70)
	var step := smoothstep(start, impact, elapsed) - smoothstep(start, impact, before)
	return hero.basis.z * (float(beat[Beat.STEP]) * step / delta)


func _set_pose(beat: Array, recovery: float) -> void:
	var impact: float = beat[Beat.IMPACT]
	hero.skill_pose_key = beat[Beat.POSE]
	hero.skill_pose_side = beat[Beat.SIDE]
	hero.skill_pose_phase = clampf(inverse_lerp(float(beat[Beat.START]), impact, elapsed), 0.0, 1.0)
	hero.skill_pose_recovery = clampf(inverse_lerp(impact, recovery, elapsed), 0.0, 1.0)
	hero.skill_pose_settle = segment == TIMELINES[skill].size() - 1 and skill != "t"

func finish_step(delta: float, yaw: float, aim: Vector3) -> void:
	if not reaction_samples.is_empty():
		_observe_reactions()
	if not pending_beat.is_empty() and locked():
		_release(pending_beat, yaw, aim)
		if segment == TIMELINES[skill].size() - 1:
			final_impact_at = host.raw_clock
		pending_beat = []
	sample_sparks = maxf(0.0, sample_sparks - delta)
	sample_charge = maxf(0.0, sample_charge - delta)
	if aura > 0.0 and sample_sparks <= 0.0:
		fx.aura(smoothstep(0.0, 0.52, aura))
		sample_sparks = 0.045
	if skill == "e" and locked() and sample_charge <= 0.000001 and elapsed + 0.000001 >= 0.05 \
		and elapsed <= float(TIMELINES.e[0][Beat.IMPACT]) + 0.000001:
		fx.charge(hero.weapon_tip())
		sample_charge = 0.06
	fx.advance(delta)


func attack_damage(amount: int) -> int:
	return roundi(amount * AURA_MULTIPLIER) if aura > 0.0 else amount


func _end_cast() -> void:
	skill = ""
	final_impact_at = INF
	hero.cast_armor = CombatControl.Armor.NONE
	pending_beat = []


func _release(beat: Array, yaw: float, aim: Vector3) -> void:
	var origin := hero.global_position
	var forward := hero.global_basis.z
	var pose: StringName = beat[Beat.POSE]
	var track_reactions := recording and ((skill == "q" and pose == &"cleave")
		or (skill == "e" and pose == &"spin_low") or (skill == "t" and pose == &"plant"))
	var reactions: Array[Dictionary] = []
	var damage := _hit(beat, origin, forward, reactions, track_reactions)
	var reach: float = beat[Beat.REACH]
	_strike_fx(origin, forward, pose, reach, float(beat[Beat.SIDE]), skill == "t")
	match skill:
		"q":
			if pose == &"cleave":
				fissure = {"origin": origin, "forward": forward, "next": BURN_INTERVAL, "elapsed": 0.0,
					"ticks": 0, "length": reach, "half_width": beat[Beat.WIDTH], "cast": cast_id}
				_fissure_fx(origin, forward, reach, BURN_INTERVAL * BURN_TICKS)
				host.shake = maxf(host.shake, 0.075)
		"e":
			host.shake = maxf(host.shake, 0.043 if segment == 0 else 0.061)
		"t":
			if pose == &"plant":
				aura = AURA_TIME
				host.start_hitstop(0.10)
				host.shake = 0.19
			else:
				host.shake = maxf(host.shake, 0.027)
	if recording:
		var angle := atan2(forward.x, forward.z)
		var reticle := atan2(aim.x, aim.z)
		# Camera +Z points toward the camera. Heading zero in this log
		# uses the camera convention, so the reticle points down camera -Z.
		var attack_yaw := wrapf(angle - PI, -PI, PI)
		var impact := {"skill": skill, "cast": cast_id, "segment": segment + 1, "pose": pose,
			"time_s": host.raw_clock, "cast_time_s": elapsed, "attack_yaw_deg": rad_to_deg(attack_yaw),
			"camera_yaw_deg": rad_to_deg(yaw), "direction_world_deg": rad_to_deg(angle),
			"origin_xz_m": [origin.x, origin.z],
			"yaw_error_deg": absf(rad_to_deg(angle_difference(attack_yaw, yaw))),
			"reticle_error_deg": absf(rad_to_deg(angle_difference(angle, reticle))),
			"hits": damage.x, "damage": damage.y, "damage_per_hit": beat[Beat.DAMAGE]}
		if track_reactions:
			impact.reactions = reactions
		strikes.append(impact)


func _strike_fx(origin: Vector3, forward: Vector3, pose: StringName, reach: float, side: float, is_t: bool) -> void:
	var cue: Variant = skill if fx_accepts_skill_key else is_t
	fx.call(&"strike", origin, forward, pose, reach, side, cue)


func _fissure_fx(origin: Vector3, forward: Vector3, reach: float, life: float) -> void:
	if fx_accepts_blade_tip:
		fx.call(&"fissure", origin, forward, reach, life, hero.weapon_tip())
	else:
		fx.call(&"fissure", origin, forward, reach, life)


func _advance_burn(delta: float) -> void:
	if fissure.is_empty():
		return
	fissure.elapsed += delta
	if float(fissure.elapsed) + 0.00001 < float(fissure.next):
		return
	var burn := [0.0, 0.0, &"", Shape.LINE, fissure.length, fissure.half_width, BURN_DAMAGE, 0.0, CombatControl.State.NONE, 0.0, 1.0]
	var damage := _hit(burn, fissure.origin, fissure.forward)
	if recording:
		burns.append({"cast": fissure.cast, "time_s": host.raw_clock, "hits": damage.x, "damage": damage.y})
	fissure.ticks += 1
	fissure.next += BURN_INTERVAL
	if fissure.ticks >= BURN_TICKS:
		fissure = {}


func _hit(beat: Array, origin: Vector3, forward: Vector3,
		reactions: Array[Dictionary] = [], track_reactions: bool = false) -> Vector2i:
	var total := Vector2i.ZERO
	for enemy: Unit in host.enemies:
		if enemy.health <= 0:
			continue
		var offset := enemy.global_position - origin
		offset.y = 0.0
		var depth := offset.dot(forward)
		var direction := offset.normalized() if offset.length_squared() > 0.00001 else forward
		var reach: float = beat[Beat.REACH]
		var width: float = beat[Beat.WIDTH]
		match int(beat[Beat.SHAPE]):
			Shape.LINE:
				if depth < 0.0 or depth > reach or absf(offset.dot(Vector3.UP.cross(forward))) > width:
					continue
			Shape.FAN:
				if offset.length_squared() > reach * reach or direction.dot(forward) < cos(deg_to_rad(width)):
					continue
			Shape.CIRCLE:
				if offset.length_squared() > reach * reach:
					continue
		var hp := enemy.health
		if enemy.damage(int(beat[Beat.DAMAGE]), direction, beat[Beat.CONTROL], beat[Beat.PUSH]) <= 0:
			continue
		total += Vector2i(1, hp - enemy.health)
		if beat[Beat.CONTROL] != CombatControl.State.NONE:
			fx.contact(enemy.global_position, direction)
		if track_reactions:
			_track_reaction(enemy, reactions)
	return total


func _track_reaction(enemy: Unit, reactions: Array[Dictionary]) -> void:
	var result := {"unit": String(enemy.name), "kind": enemy.kind, "displacement_m": 0.0, "peak_displacement_m": 0.0,
		"control": CombatControl.State.keys()[enemy.control_state], "died": enemy.action == Unit.Action.DEATH,
		"launch_peak_m": 0.0,
		"down_pose_visible": false, "window_s": REACTION_WINDOW}
	reactions.append(result)
	reaction_samples.append({"unit": enemy, "origin": enemy.global_position, "until": host.clock + REACTION_WINDOW, "result": result})


func _observe_reactions() -> void:
	for i in range(reaction_samples.size() - 1, -1, -1):
		var sample := reaction_samples[i]
		var enemy: Unit = sample.unit
		var offset: Vector3 = enemy.global_position - sample.origin
		var distance := Vector2(offset.x, offset.z).length()
		sample.result.displacement_m = distance
		sample.result.peak_displacement_m = maxf(sample.result.peak_displacement_m, distance)
		sample.result.launch_peak_m = maxf(sample.result.launch_peak_m, enemy.launch_height())
		if enemy.control_state == CombatControl.State.KNOCKDOWN and absf(enemy.rig.global_basis.y.y) < 0.22:
			sample.result.down_pose_visible = true
		if host.clock + 0.00001 >= float(sample.until):
			reaction_samples.remove_at(i)
