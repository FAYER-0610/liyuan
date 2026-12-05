extends MeshInstance3D

enum Style { FOOT, SWEEP, LEAP, SPRINT }

const TRAIL_TIME := 0.16
const SAMPLE_INTERVAL := 1.0 / 120.0
const SWEEP_TIME := 0.18
const SWEEP_RADIUS := 1.96
const SWEEP_WIDTH := 0.39
const LEAP_TIME := 0.59
const LEAP_RELEASE := 0.16
const LEAP_RADIUS := 1.24
const LEAP_WIDTH := 0.48
const SPRINT_TIME := 0.32
const SPRINT_RADIUS := 2.06
const SPRINT_WIDTH := 0.60
const LIFETIMES := [TRAIL_TIME, SWEEP_TIME, LEAP_TIME, SPRINT_TIME]
const FOOT_INK := Color("#e7fbff")
const SWEEP_INK := Color("#a5f7ff")
const LEAP_INK := Color("#48baff")
const HOT_EDGE := Color("#f1ffff")
const SPRINT_INK := Color(0.044, 0.012, 0.008)
const SPRINT_RED := Color(0.69, 0.052, 0.010)
const SPRINT_ORANGE := Color(1.0, 0.25, 0.022)

var geometry := ImmediateMesh.new()
var traces := {}


func _ready() -> void:
	mesh = geometry
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.vertex_color_use_as_albedo = true
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = glow


func clear_trails() -> void:
	traces.clear()
	geometry.clear_surfaces()


func update_trails(units: Array, clock: float) -> void:
	for unit in units:
		if unit.foot_slash_age >= 0.39 and unit.foot_slash_age <= 0.57:
			_sample(unit, Style.SPRINT, clock)
		elif unit.trail_window:
			_sample(unit, Style.LEAP if unit.jump_trail else Style.SWEEP, clock)
		elif unit.action == unit.Action.ATTACK:
			var phase: float = unit.elapsed / unit.attack_duration()
			if phase >= 0.31 and phase <= 0.56:
				_sample(unit, Style.FOOT, clock)

	geometry.clear_surfaces()
	var drawing := false
	for unit in traces.keys():
		var trace: Dictionary = traces[unit]
		var points: Array = trace.points
		var style: int = trace.style
		var duration: float = LIFETIMES[style]
		var release := 1.0
		if style == Style.LEAP:
			release = 1.0 - smoothstep(0.0, LEAP_RELEASE, clock - float(trace.updated))
		while not points.is_empty() and clock - points[0][0] > duration:
			points.pop_front()
		if points.is_empty() or release <= 0.0:
			traces.erase(unit)
			continue
		if points.size() < 2:
			continue
		if not drawing:
			geometry.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			drawing = true
		var ink := FOOT_INK if unit.kind == "hero" else Color("#ffd9a0")
		if style == Style.LEAP:
			ink = LEAP_INK
		elif style == Style.SWEEP:
			ink = SWEEP_INK
		for i in range(1, points.size()):
			var first: Array = points[i - 1]
			var second: Array = points[i]
			if second[0] - first[0] < 0.066:
				_pair(first, second, trace.origin, clock, duration, release, ink, style)
	if drawing:
		geometry.surface_end()


func _sample(unit: Node3D, style: int, clock: float) -> void:
	if not traces.has(unit) or int(traces[unit].style) != style or clock - float(traces[unit].updated) > 0.08:
		traces[unit] = {"style": style, "updated": -1.0, "points": [], "origin": Vector3.ZERO}
	var trace: Dictionary = traces[unit]
	# A 120 Hz cap avoids redundant sub-frame segments on high-refresh displays.
	if clock - float(trace.updated) < SAMPLE_INTERVAL:
		return
	trace.updated = clock
	var grip: Vector3 = unit.parts.weapon.global_position
	var tip: Vector3 = unit.weapon_tip()
	var inner := grip.lerp(tip, 0.57)
	var outer := tip
	match style:
		Style.SWEEP:
			var radial := Vector3(tip.x - grip.x, 0.0, tip.z - grip.z).normalized()
			var middle := Vector3(unit.global_position.x, grip.y + 0.075, unit.global_position.z)
			var width := SWEEP_WIDTH * (0.48 + 0.52 * absf(radial.dot(unit.global_basis.x)))
			inner = middle + radial * (SWEEP_RADIUS - width)
			outer = middle + radial * SWEEP_RADIUS
		Style.LEAP:
			# Preserve the blade's pitch samples in its plane as the rider moves forward.
			var side := unit.global_basis.x
			var heading := tip - grip
			var radial := (heading - side * heading.dot(side)).normalized()
			trace.origin = unit.rig.to_global(Vector3.UP * 0.38) - side * 0.24
			inner = radial * (LEAP_RADIUS - LEAP_WIDTH)
			outer = radial * LEAP_RADIUS
		Style.SPRINT:
			var radial := Vector3(tip.x - grip.x, 0.0, tip.z - grip.z).normalized()
			var middle := Vector3(unit.global_position.x, grip.y + 0.04, unit.global_position.z)
			inner = middle + radial * (SPRINT_RADIUS - SPRINT_WIDTH) + Vector3.DOWN * 0.10
			outer = middle + radial * SPRINT_RADIUS
	trace.points.append([clock, inner, outer])


func _pair(a: Array, b: Array, origin: Vector3, clock: float,
		duration: float, release: float, ink: Color, style: int) -> void:
	var a_in: Vector3 = origin + a[1]
	var a_out: Vector3 = origin + a[2]
	var b_in: Vector3 = origin + b[1]
	var b_out: Vector3 = origin + b[2]
	var fade_a := clampf(1.0 - (clock - float(a[0])) / duration, 0.0, 1.0)
	var fade_b := clampf(1.0 - (clock - float(b[0])) / duration, 0.0, 1.0)
	if style == Style.FOOT:
		_strip(a_in, a_out, b_in, b_out, Color(ink, fade_a * 0.06), Color(ink, fade_a * 0.82),
			Color(ink, fade_b * 0.06), Color(ink, fade_b * 0.82))
		return
	if style == Style.LEAP:
		_leap_pair(a_in, a_out, b_in, b_out, pow(fade_a, 0.88) * release, pow(fade_b, 0.88) * release)
		return
	if style == Style.SPRINT:
		_sprint_pair(a_in, a_out, b_in, b_out, fade_a, fade_b, float(a[0]), float(b[0]))
		return
	fade_a *= release
	fade_b *= release
	var a_lip := a_out.move_toward(a_in, 0.057)
	var b_lip := b_out.move_toward(b_in, 0.057)
	_strip(a_in, a_lip, b_in, b_lip, Color(ink, 0.0), Color(ink, fade_a * 0.83),
		Color(ink, 0.0), Color(ink, fade_b * 0.83))
	_strip(a_lip, a_out, b_lip, b_out, Color(ink, fade_a * 0.83), Color(HOT_EDGE, fade_a),
		Color(ink, fade_b * 0.83), Color(HOT_EDGE, fade_b))


func _sprint_pair(a_in: Vector3, a_out: Vector3, b_in: Vector3, b_out: Vector3,
		fade_a: float, fade_b: float, time_a: float, time_b: float) -> void:
	var a_rim := a_out.move_toward(a_in, 0.23)
	var b_rim := b_out.move_toward(b_in, 0.23)
	var a_flare := a_out + Vector3.UP * (0.13 + 0.10 * sin(time_a * 167.0))
	var b_flare := b_out + Vector3.UP * (0.13 + 0.10 * sin(time_b * 167.0))
	_strip(a_in, a_rim, b_in, b_rim, Color(SPRINT_INK, fade_a * 0.34), Color(SPRINT_RED, fade_a * 0.97),
		Color(SPRINT_INK, fade_b * 0.34), Color(SPRINT_RED, fade_b * 0.97))
	_strip(a_rim, a_out, b_rim, b_out, Color(SPRINT_RED, fade_a * 0.97), Color(SPRINT_ORANGE, fade_a),
		Color(SPRINT_RED, fade_b * 0.97), Color(SPRINT_ORANGE, fade_b))
	_strip(a_out, a_flare, b_out, b_flare, Color(SPRINT_ORANGE, fade_a), Color(SPRINT_RED, 0.0),
		Color(SPRINT_ORANGE, fade_b), Color(SPRINT_RED, 0.0))


func _leap_pair(a_in: Vector3, a_out: Vector3, b_in: Vector3, b_out: Vector3, fade_a: float, fade_b: float) -> void:
	var a_halo := a_out.move_toward(a_in, 0.14 * lerpf(0.35, 1.0, fade_a))
	var b_halo := b_out.move_toward(b_in, 0.14 * lerpf(0.35, 1.0, fade_b))
	var a_rim := a_out.move_toward(a_in, 0.030)
	var b_rim := b_out.move_toward(b_in, 0.030)
	var core := Color("#b6f2ff")
	_strip(a_in, a_halo, b_in, b_halo, Color(LEAP_INK, 0.0), Color(LEAP_INK, fade_a * 0.06),
		Color(LEAP_INK, 0.0), Color(LEAP_INK, fade_b * 0.06))
	_strip(a_halo, a_rim, b_halo, b_rim, Color(LEAP_INK, fade_a * 0.06), Color(core, fade_a * 0.95),
		Color(LEAP_INK, fade_b * 0.06), Color(core, fade_b * 0.95))
	_strip(a_rim, a_out, b_rim, b_out, Color(core, fade_a * 0.95), Color(LEAP_INK, fade_a * 0.36),
		Color(core, fade_b * 0.95), Color(LEAP_INK, fade_b * 0.36))


func _strip(a_in: Vector3, a_out: Vector3, b_in: Vector3, b_out: Vector3,
		a_inner: Color, a_outer: Color, b_inner: Color, b_outer: Color) -> void:
	_vertex(a_out, a_outer)
	_vertex(b_out, b_outer)
	_vertex(a_in, a_inner)
	_vertex(a_in, a_inner)
	_vertex(b_out, b_outer)
	_vertex(b_in, b_inner)


func _vertex(at: Vector3, color: Color) -> void:
	geometry.surface_set_color(color)
	geometry.surface_add_vertex(at)
