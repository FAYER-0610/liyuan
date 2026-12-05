extends MultiMeshInstance3D

const CAPACITY := 48
const LIFE := 0.35

var embers: Array = []
var random := RandomNumberGenerator.new()


func _ready() -> void:
	random.seed = 734153
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = BoxMesh.new()
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.vertex_color_use_as_albedo = true
	material_override = paint
	cast_shadow = SHADOW_CASTING_SETTING_OFF


func step(delta: float, point: Vector3, radial: Vector3, emitting: bool) -> void:
	if emitting:
		var tangent := radial.cross(Vector3.UP)
		for i in 3:
			if embers.size() == CAPACITY:
				embers.pop_front()
			var scatter := radial * random.randf_range(-0.10, 0.09) + Vector3.UP * random.randf_range(-0.08, 0.08)
			var velocity := tangent * random.randf_range(1.7, 3.9) + radial * random.randf_range(0.7, 2.2)
			velocity.y = random.randf_range(0.25, 1.75)
			embers.append([point + scatter, velocity, 0.0, random.randf_range(0.025, 0.073)])
	for i in range(embers.size() - 1, -1, -1):
		embers[i][2] += delta
		if embers[i][2] >= LIFE:
			embers.remove_at(i)
	if not visible and embers.is_empty():
		return
	visible = not embers.is_empty()
	multimesh.visible_instance_count = embers.size()
	for i in embers.size():
		var ember: Array = embers[i]
		var age: float = ember[2]
		var phase := age / LIFE
		var at: Vector3 = ember[0] + ember[1] * age + Vector3.DOWN * 3.3 * age * age
		var spin := Basis(Vector3(0.5, 1.0, 0.3).normalized(), age * 10.0 + i)
		var size: float = ember[3] * (1.0 - phase * 0.64)
		var tint := Color("#ffab50").lerp(Color("#b32a19"), phase).srgb_to_linear()
		tint.a = 1.0 - phase * phase
		multimesh.set_instance_transform(i, Transform3D(spin.scaled(Vector3.ONE * size), at))
		multimesh.set_instance_color(i, tint)
