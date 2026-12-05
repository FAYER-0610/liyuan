extends MultiMeshInstance3D

const CAPACITY := 32
const LIFE := 0.30
const NORMAL_PUFFS := 2
const SPRINT_PUFFS := 4
const COLOR := Color("#ab946f")

var puffs: Array = []
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	rng.seed = 413801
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
	hide()


func step(delta: float, contacts: Array[Vector3], forward: Vector3, emit: bool, sprinting: bool) -> void:
	if emit:
		for contact in contacts:
			for i in (SPRINT_PUFFS if sprinting else NORMAL_PUFFS):
				if puffs.size() == CAPACITY:
					puffs.pop_front()
				var scatter := Vector3(rng.randf_range(-0.29, 0.29), rng.randf_range(0.20, 0.42), rng.randf_range(-0.26, 0.26))
				puffs.append([contact + Vector3.UP * 0.032, scatter - forward * 0.90, 0.0, rng.randf_range(0.045, 0.085)])
	for i in range(puffs.size() - 1, -1, -1):
		puffs[i][2] += delta
		if puffs[i][2] >= LIFE:
			puffs.remove_at(i)
	if puffs.is_empty():
		if visible:
			multimesh.visible_instance_count = 0
			hide()
		return
	multimesh.visible_instance_count = puffs.size()
	show()
	for i in puffs.size():
		var puff: Array = puffs[i]
		var phase: float = puff[2] / LIFE
		var scale_amount: float = puff[3] * (0.62 + phase * 1.16)
		var position_now: Vector3 = puff[0] + puff[1] * puff[2]
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * scale_amount), position_now))
		multimesh.set_instance_color(i, Color(COLOR, 0.32 * (1.0 - phase)))
