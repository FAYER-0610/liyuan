extends MultiMeshInstance3D

enum Mode { NONE, SUMMON, DISSOLVE, GROUND }

const MAX_CELLS := 480
const SUMMON_TIME := 0.36
const DISSOLVE_TIME := 0.82

var model: Node3D
var selected: Array = []
var starts := PackedVector3Array()
var offsets := PackedVector3Array()
var axes := PackedVector3Array()
var orientations: Array[Basis] = []
var colors := PackedColorArray()
var duration := 0.0
var age := 0.0
var size := 0.0
var mode := Mode.NONE
var random := RandomNumberGenerator.new()
var tint: ShaderMaterial


func _ready() -> void:
	random.seed = 75391
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = BoxMesh.new()
	multimesh.instance_count = MAX_CELLS
	multimesh.visible_instance_count = 0
	multimesh.custom_aabb = AABB(Vector3(-30, -1, -30), Vector3(60, 8, 60))
	tint = ShaderMaterial.new()
	tint.shader = preload("res://shaders/voxel_burst.gdshader")
	material_override = tint
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	hide()


func begin(horse: Node3D, assemble: bool, velocity: Vector3) -> void:
	model = horse if assemble else null
	var center := horse.global_position
	size = horse.voxel_size
	duration = SUMMON_TIME if assemble else DISSOLVE_TIME
	mode = Mode.SUMMON if assemble else Mode.DISSOLVE
	age = 0.0
	selected.clear()
	_resize(mini(MAX_CELLS, horse.cells.size()))
	var cells: Array = horse.cells
	var count := starts.size()
	for i in count:
		var index := mini(int((i + random.randf()) * cells.size() / count), cells.size() - 1)
		var cell: Array = cells[index]
		selected.append(cell)
		starts[i] = cell[0].to_global(cell[1])
		orientations[i] = cell[0].global_basis.orthonormalized()
		colors[i] = Color(cell[2]).srgb_to_linear()
		var outward := starts[i] - center - Vector3.UP * 0.70
		outward.y *= 0.30
		if assemble:
			outward = outward.normalized() * random.randf_range(0.76, 2.10)
			outward.y = random.randf_range(-0.06, 1.1)
		else:
			var trailing := clampf(outward.dot(velocity.normalized()) * 0.11 + 0.20, 0.06, 0.38)
			outward = outward.normalized() * random.randf_range(0.30, 1.32) + velocity * trailing
			outward.y = random.randf_range(0.22, 0.81)
		offsets[i] = outward
		axes[i] = _axis()
	_show_count(count)
	step(0.0)


func ground(at: Vector3, forward: Vector3) -> void:
	mode = Mode.GROUND
	age = 0.0
	duration = 0.63
	size = 0.087
	_resize(86)
	for i in starts.size():
		var theta := random.randf_range(0.0, TAU)
		var radial := forward.rotated(Vector3.UP, theta)
		starts[i] = at + Vector3.UP * 0.035 + radial * random.randf_range(0.08, 0.82)
		orientations[i] = Basis.IDENTITY
		offsets[i] = radial * random.randf_range(0.52, 2.18) + Vector3.UP * random.randf_range(0.24, 0.95)
		axes[i] = _axis()
		colors[i] = Color("#796343").lerp(Color("#d7af6e"), random.randf()).srgb_to_linear()
	_show_count(starts.size())
	step(0.0)


func _resize(count: int) -> void:
	starts.resize(count)
	offsets.resize(count)
	axes.resize(count)
	orientations.resize(count)
	colors.resize(count)


func _show_count(count: int) -> void:
	multimesh.visible_instance_count = count
	for i in count:
		multimesh.set_instance_color(i, colors[i])
	show()


func _axis() -> Vector3:
	return Vector3(random.randf_range(-1, 1), random.randf_range(0.2, 1), random.randf_range(-1, 1)).normalized()


func step(delta: float) -> void:
	if mode == Mode.NONE:
		return
	age += delta
	var u := clampf(age / duration, 0.0, 1.0)
	if u >= 1.0:
		stop()
		return
	var move := 1.0 - pow(1.0 - u, 1.8)
	var opacity := 1.0 - smoothstep(0.35, 1.0, u)
	var scale_factor := lerpf(1.0, 0.08, pow(u, 1.70))
	if mode == Mode.SUMMON:
		move = 1.0 - smoothstep(0.0, 1.0, u)
		opacity = smoothstep(0.0, 0.29, u)
		scale_factor = lerpf(0.44, 1.03, smoothstep(0.0, 1.0, u))
	tint.set_shader_parameter(&"opacity", opacity)
	var alpha_scale := size * scale_factor
	for i in starts.size():
		var at := starts[i]
		var orientation := orientations[i]
		if mode == Mode.SUMMON:
			var cell: Array = selected[i]
			at = cell[0].to_global(cell[1])
			orientation = cell[0].global_basis.orthonormalized()
		at += offsets[i] * move
		if mode == Mode.GROUND:
			at.y = maxf(0.035, at.y - u * u * 1.02)
		var spin := Basis(axes[i], move * (2.2 + float(i % 7) * 0.23)) * orientation
		multimesh.set_instance_transform(i, Transform3D(spin.scaled(Vector3.ONE * alpha_scale), at))


func stop() -> void:
	mode = Mode.NONE
	model = null
	hide()
