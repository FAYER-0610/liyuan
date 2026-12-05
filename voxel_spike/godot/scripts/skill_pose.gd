extends RefCounted

# For each pose: anticipation, impact and follow-through. Each row has
# body rotation, both arm directions, blade direction, feet/hip, and body shift.
const FRAMES := {
	&"rise": [
		[Vector3(27, -24, -9), Vector3(-0.58, -0.81, -0.30), Vector3(0.68, -0.56, 0.55), Vector3(-0.46, -0.47, -0.77), Vector3(0.08, -0.19, -0.13), Vector3(-0.07, 0, -0.06)],
		[Vector3(-31, 14, 9), Vector3(-0.51, 0.84, 0.18), Vector3(0.84, -0.30, -0.38), Vector3(-0.46, 0.88, 0.18), Vector3(0.32, -0.17, 0.04), Vector3(-0.04, 0, 0.07)],
		[Vector3(-22, 27, 13), Vector3(-0.72, 0.47, 0.45), Vector3(0.76, -0.58, -0.30), Vector3(-0.66, 0.72, 0.25), Vector3(0.21, -0.08, -0.03), Vector3(-0.02, 0, 0.05)],
	],
	&"cleave": [
		[Vector3(-29, -14, -9), Vector3(-0.39, 0.87, 0.29), Vector3(0.48, 0.37, 0.72), Vector3(-0.31, 0.89, -0.21), Vector3(0.12, -0.21, 0.095), Vector3(-0.035, 0, -0.12)],
		[Vector3(66, 4, 4), Vector3(-0.22, -0.60, 0.77), Vector3(0.74, -0.29, -0.61), Vector3(0.14, -0.64, 0.77), Vector3(0.43, -0.08, -0.12), Vector3(0.02, 0, 0.29)],
		[Vector3(44, 10, 7), Vector3(-0.35, -0.75, 0.58), Vector3(0.60, -0.70, -0.39), Vector3(0.14, -0.55, 0.83), Vector3(0.30, -0.07, -0.11), Vector3(0.02, 0, 0.18)],
	],
	&"spin": [
		[Vector3(17, -43, -13), Vector3(-0.55, -0.23, -0.81), Vector3(0.90, -0.28, 0.36), Vector3(-0.63, 0.01, -0.78), Vector3(0.10, -0.21, -0.10), Vector3(-0.055, 0, -0.03)],
		[Vector3(1, -27, 8), Vector3(-0.99, 0.10, 0.10), Vector3(0.96, 0.06, -0.26), Vector3(-0.98, -0.09, 0.20), Vector3(0.19, -0.12, -0.015), Vector3(0.015, 0, 0.035)],
		[Vector3(20, 17, 9), Vector3(-0.76, -0.30, 0.57), Vector3(0.84, -0.26, 0.48), Vector3(-0.64, -0.35, 0.68), Vector3(0.23, -0.19, -0.11), Vector3(0.06, 0, 0.04)],
	],
	&"spin_low": [
		[Vector3(23, -44, -13), Vector3(-0.73, -0.29, -0.62), Vector3(0.87, -0.13, 0.49), Vector3(-0.65, -0.18, -0.74), Vector3(0.18, -0.24, -0.135), Vector3(-0.06, 0, 0.04)],
		[Vector3(23, -21, 7), Vector3(-0.99, -0.06, 0.08), Vector3(0.94, 0.19, -0.22), Vector3(-1.0, -0.10, 0.04), Vector3(0.25, -0.18, -0.11), Vector3(0.01, 0, 0.10)],
		[Vector3(47, 15, 4), Vector3(-0.56, -0.56, 0.62), Vector3(0.70, -0.23, -0.65), Vector3(-0.54, 0.03, 0.84), Vector3(0.37, -0.08, -0.205), Vector3(0.01, 0, 0.22)],
	],
	&"sweep": [
		[Vector3(18, -54, -15), Vector3(-0.71, -0.05, -0.67), Vector3(0.63, 0.23, 0.75), Vector3(-0.80, -0.09, -0.58), Vector3(0.13, -0.18, -0.10), Vector3(-0.045, 0, -0.05)],
		[Vector3(22, 61, 15), Vector3(-0.48, 0.02, 0.88), Vector3(0.72, -0.13, -0.69), Vector3(0.30, -0.33, 0.90), Vector3(0.28, -0.20, -0.09), Vector3(0.10, 0, 0.16)],
		[Vector3(17, 64, 12), Vector3(-0.54, -0.20, 0.81), Vector3(0.76, -0.32, -0.56), Vector3(0.50, -0.42, 0.75), Vector3(0.18, -0.14, -0.07), Vector3(0.05, 0, 0.08)],
	],
	&"thrust": [
		[Vector3(-15, -36, -8), Vector3(-0.34, -0.43, -0.84), Vector3(0.48, 0.02, 0.87), Vector3(-0.24, 0.04, 0.97), Vector3(0.09, -0.23, -0.09), Vector3(-0.01, 0, -0.14)],
		[Vector3(32, -5, -7), Vector3(-0.15, 0.26, 0.95), Vector3(0.73, -0.16, -0.66), Vector3(0.02, 0.03, 1.0), Vector3(0.63, 0.055, -0.045), Vector3(-0.035, 0, 0.52)],
		[Vector3(25, 1, -6), Vector3(-0.26, 0.10, 0.95), Vector3(0.55, -0.28, -0.79), Vector3(0.04, -0.04, 1.0), Vector3(0.34, -0.075, -0.10), Vector3(-0.02, 0, 0.25)],
	],
	&"plant": [
		[Vector3(-36, -8, -6), Vector3(-0.26, 0.95, 0.13), Vector3(0.44, 0.77, 0.45), Vector3(-0.19, 0.97, 0.13), Vector3(0.17, -0.21, 0.10), Vector3(-0.025, 0, -0.10)],
		[Vector3(72, 5, 7), Vector3(-0.19, -0.70, 0.69), Vector3(0.65, -0.67, 0.36), Vector3(0.10, -0.78, 0.61), Vector3(0.44, -0.095, -0.12), Vector3(0.01, 0, 0.25)],
		[Vector3(39, 9, 9), Vector3(-0.50, -0.68, 0.54), Vector3(0.77, -0.50, -0.38), Vector3(-0.17, -0.60, 0.78), Vector3(0.29, -0.15, -0.11), Vector3(0.06, 0, 0.16)],
	],
}

const REST := [Vector3(1, 0, 0), Vector3(-0.12, -0.98, 0.14), Vector3(0.12, -0.98, 0.17),
	Vector3(-0.48, -0.55, 0.68), Vector3.ZERO, Vector3.ZERO]
const RAISE := [Vector3(-34, -7, -12), Vector3(-0.42, 0.89, 0.18), Vector3(0.58, 0.19, 0.78),
	Vector3(-0.31, 0.94, 0.12), Vector3(0.09, -0.19, 0.10), Vector3(-0.05, 0, -0.10)]


static func frame(key: StringName, phase: float, recovery: float, long_recovery: bool) -> Array[Vector3]:
	var poses: Array = FRAMES[key]
	var anticipation := smoothstep(0.0, 0.46, phase)
	var swing := smoothstep(0.54, 0.985, phase)
	var hold := 0.53 if long_recovery else 0.32
	var follow := smoothstep(0.0, hold, recovery)
	var reset := smoothstep(0.74 if long_recovery else 0.49, 1.0, recovery)
	var raise := smoothstep(0.0, 0.23, phase) * (1.0 - smoothstep(0.31, 0.56, phase)) if key == &"rise" else 0.0
	var result: Array[Vector3] = []
	for i in REST.size():
		var from: Vector3 = REST[i]
		var ready: Vector3 = poses[0][i]
		var contact: Vector3 = poses[1][i]
		var settling: Vector3 = poses[2][i]
		var lifted := from.lerp(ready, anticipation).lerp(RAISE[i], raise)
		result.append(lifted.lerp(contact, swing).lerp(settling, follow).lerp(from, reset))
	return result


static func spin_angle(phase: float, recovery: float) -> float:
	# Carry the fighter through the final quarter-turn in follow-through.
	return TAU * smoothstep(0.0, 1.0, clampf((phase - 0.46) / 0.54, 0.0, 1.0) * 0.70
		+ smoothstep(0.0, 0.46, recovery) * 0.30)
