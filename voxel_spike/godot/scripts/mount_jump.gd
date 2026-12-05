extends RefCounted

enum Phase { GROUND, CROUCH, AIR, LAND }

const WINDUP := 0.10
const AIR_TIME := 0.70
const RECOVERY := 0.22
const REJUMP_DELAY := 0.20
const HEIGHT := 0.90
const COST := 12.0
const LAND_SPEED := 0.85
const TURN_SHARE := 0.70
const MAX_AIR_TURN := PI * 0.5

# Body drop, body pitch, head pitch, front/rear leg pitch, hoof lift and knee bend.
# Godot pitches local +Z downward for a positive X rotation.
const NEUTRAL := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
const COILED := [-0.16, 0.095, -0.32, -0.16, 0.57, 0.0, 0.0, 0.14, -1.12]
const KICK := [-0.020, -0.17, -0.19, 0.87, 0.47, 0.20, 0.0, 0.74, -0.03]
const TUCK := [0.0, -0.175, -0.065, 1.08, -0.76, 0.25, 0.22, 0.78, 1.02]
const REACH := [0.0, 0.175, 0.025, -0.55, -0.50, 0.07, 0.18, 0.16, 0.61]
const CONTACT := [-0.015, 0.155, 0.01, -0.22, -0.38, 0.0, 0.10, 0.06, 0.40]
const ABSORB := [-0.16, 0.11, -0.15, 0.42, 0.42, 0.0, 0.0, -1.03, -0.83]

var phase := Phase.GROUND
var age := 0.0
var heading := 0.0
var speed := 0.0
var turn := 0.0
var turn_limit := 0.0
var detached := false
var took_off := false
var landed := false
var pose: Array[float] = []


func begin(at_heading: float, at_speed: float, ground_turn_limit: float) -> void:
	phase = Phase.CROUCH
	age = 0.0
	heading = at_heading
	speed = at_speed
	turn = 0.0
	turn_limit = minf(ground_turn_limit * TURN_SHARE, MAX_AIR_TURN / AIR_TIME)
	detached = false
	took_off = false
	landed = false
	pose = _shape()


func advance(delta: float, air_target: Vector3) -> Vector3:
	took_off = false
	landed = false
	var phase_delta := minf(delta, maxf(0.0, AIR_TIME - age)) if phase == Phase.AIR else delta
	age += delta
	var frame_speed := speed
	match phase:
		Phase.CROUCH:
			if age + 0.000001 >= WINDUP:
				phase = Phase.AIR
				age = 0.0
				took_off = true
		Phase.AIR:
			turn = 0.0
			if not detached and not air_target.is_zero_approx() and delta > 0.0:
				var desired := atan2(air_target.x, air_target.z)
				var limit := turn_limit * phase_delta
				var step := clampf(angle_difference(heading, desired), -limit, limit)
				heading = wrapf(heading + step, -PI, PI)
				turn = step / delta
			if age + 0.000001 >= AIR_TIME:
				phase = Phase.LAND
				age = 0.0
				speed *= LAND_SPEED
				landed = true
		Phase.LAND:
			turn = 0.0
			if age + 0.000001 >= RECOVERY:
				phase = Phase.GROUND
		_:
			pass
	pose = _shape()
	return Vector3(sin(heading), 0.0, cos(heading)) * frame_speed


func progress() -> float:
	match phase:
		Phase.CROUCH: return clampf(age / WINDUP, 0.0, 1.0)
		Phase.AIR: return clampf(age / AIR_TIME, 0.0, 1.0)
		Phase.LAND: return clampf(age / RECOVERY, 0.0, 1.0)
		_: return 1.0


func height() -> float:
	if phase != Phase.AIR:
		return 0.0
	var u := progress()
	return 4.0 * HEIGHT * u * (1.0 - u)


func _shape() -> Array[float]:
	var u := progress()
	match phase:
		Phase.CROUCH:
			return _mix(NEUTRAL, COILED, u / 0.70) if u < 0.70 else _mix(COILED, KICK, (u - 0.70) / 0.30)
		Phase.AIR:
			if u < 0.30:
				return _mix(KICK, TUCK, u / 0.30)
			if u < 0.79:
				return _mix(TUCK, REACH, (u - 0.30) / 0.49)
			return _mix(REACH, CONTACT, (u - 0.79) / 0.21)
		Phase.LAND:
			return _mix(CONTACT, ABSORB, u / 0.35) if u < 0.35 else _mix(ABSORB, NEUTRAL, (u - 0.35) / 0.65)
		_:
			return _mix(NEUTRAL, NEUTRAL, 0.0)


func clears_infantry() -> bool:
	return phase == Phase.AIR and height() + minf(pose[5], pose[6]) > 0.45


static func _mix(from: Array, to: Array, u: float) -> Array[float]:
	var weight := smoothstep(0.0, 1.0, u)
	var result: Array[float] = []
	for channel in from.size():
		result.append(lerpf(from[channel], to[channel], weight))
	return result
