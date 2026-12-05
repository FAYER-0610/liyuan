extends Node3D

const PITCH := 22.0
const MOUNT_PITCH := 20.0
const FOV := 60.0
const FEET_SCREEN_Y := 0.78
const MOUNT_ROOT_SCREEN_Y := 0.737
const RETICLE_SCREEN := Vector2(0.50, 0.31)
const CAMERA_COLLISION := 1
const ROCK_RADIUS := 0.51
const FIELD_LIMIT := 22.0
const DIRECTIONS := [Vector3i.RIGHT, Vector3i.LEFT, Vector3i.UP, Vector3i.DOWN, Vector3i.BACK, Vector3i.FORWARD]
const QUADS := [
	[Vector3(1,0,0), Vector3(1,0,1), Vector3(1,1,1), Vector3(1,1,0)],
	[Vector3(0,0,1), Vector3(0,0,0), Vector3(0,1,0), Vector3(0,1,1)],
	[Vector3(0,1,0), Vector3(1,1,0), Vector3(1,1,1), Vector3(0,1,1)],
	[Vector3(0,0,1), Vector3(1,0,1), Vector3(1,0,0), Vector3(0,0,0)],
	[Vector3(1,0,1), Vector3(0,0,1), Vector3(0,1,1), Vector3(1,1,1)],
	[Vector3(0,0,0), Vector3(1,0,0), Vector3(1,1,0), Vector3(0,1,0)],
]
const TRIANGLES := [0, 1, 2, 0, 2, 3]

var camera: Camera3D
var sun: DirectionalLight3D
var obstacles: Array[Vector3] = []


func build() -> void:
	var world := WorldEnvironment.new()
	var lighting := Environment.new()
	lighting.background_mode = Environment.BG_COLOR
	lighting.background_color = Color("#b9d7bf")
	lighting.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lighting.ambient_light_color = Color("#e0ebff")
	lighting.ambient_light_energy = 0.45
	lighting.tonemap_mode = Environment.TONE_MAPPER_AGX
	lighting.tonemap_exposure = 1.04
	world.environment = lighting
	add_child(world)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -34.0, 0.0)
	sun.light_color = Color("#fff2d9")
	sun.light_energy = 1.65
	sun.light_angular_distance = 1.7
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 48.0
	sun.shadow_bias = 0.045
	sun.shadow_normal_bias = 0.37
	add_child(sun)

	var field := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(180, 180)
	field.mesh = plane
	var grass := ShaderMaterial.new()
	grass.shader = preload("res://shaders/grass.gdshader")
	field.material_override = grass
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(field)
	_decorate()
	_static_box(Vector3(0, -0.15, 0), Vector3(180, 0.30, 180))
	for sign_value in [-1.0, 1.0]:
		var edge: float = sign_value * (FIELD_LIMIT + 0.25)
		_static_box(Vector3(edge, 2.0, 0), Vector3(0.50, 4.0, FIELD_LIMIT * 2.0 + 1.0))
		_static_box(Vector3(0, 2.0, edge), Vector3(FIELD_LIMIT * 2.0 + 1.0, 4.0, 0.50))

	camera = Camera3D.new()
	camera.fov = FOV
	camera.near = 0.08
	camera.far = 105.0
	add_child(camera)
	camera.current = true


func frame(target: Vector3, distance: float, azimuth: float = 0.0, pitch: float = PITCH, collide: bool = false) -> void:
	var angle := deg_to_rad(pitch)
	var offset := Vector3(sin(azimuth) * cos(angle), sin(angle), cos(azimuth) * cos(angle))
	var position_wanted := target + distance * offset
	if collide:
		var query := PhysicsRayQueryParameters3D.create(target, position_wanted, CAMERA_COLLISION)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			position_wanted = Vector3(hit.position) - offset * 0.19
			if position_wanted.distance_squared_to(target) < 0.013:
				position_wanted = target + offset * 0.115
	camera.look_at_from_position(position_wanted, target)


func follow(root: Vector3, distance: float, azimuth: float, pitch: float, root_screen_y: float) -> void:
	var axes := view_basis(azimuth, pitch)
	var rise := distance * (root_screen_y * 2.0 - 1.0) * tan(deg_to_rad(camera.fov * 0.5))
	var screen_center := root + axes.y * rise
	var desired := screen_center + axes.z * distance
	var origin := root + Vector3.UP * 0.75
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(origin, desired, CAMERA_COLLISION))
	if not hit.is_empty():
		desired = Vector3(hit.position) - origin.direction_to(desired) * 0.19
	camera.global_transform = Transform3D(axes, desired)


func reticle_heading(azimuth: float, pitch: float) -> Vector3:
	var pixel := get_viewport().get_visible_rect().size * RETICLE_SCREEN
	var ray := view_basis(azimuth, pitch) * camera.project_local_ray_normal(pixel)
	return Vector3(ray.x, 0.0, ray.z).normalized()


static func view_basis(azimuth: float, pitch: float) -> Basis:
	return Basis.from_euler(Vector3(-deg_to_rad(pitch), azimuth, 0.0))


func _static_box(at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = CAMERA_COLLISION
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collider.shape = box
	body.add_child(collider)
	add_child(body)
	body.position = at


func _decorate() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 34170
	var geometry := SurfaceTool.new()
	geometry.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rocks := [Vector2(-3.6, 1.7), Vector2(4.1, 0.1), Vector2(-5.7, -3.7),
		Vector2(5.7, -4.6), Vector2(-6.7, 5.1), Vector2(7.2, 3.8),
		Vector2(-9, -6.0), Vector2(8.9, -8.0), Vector2(11.0, 6.0), Vector2(-12, 2.0)]
	for origin in rocks:
		var stone := {}
		var width := random.randi_range(3, 5)
		for x in range(-width, width + 1):
			for z in range(-3, 4):
				var radius := Vector2(float(x) / width, float(z) / 3.3).length()
				if radius > 1.0 + random.randf_range(-0.14, 0.10):
					continue
				var height := maxi(1, roundi((1.0 - radius) * 4.0 + random.randf()))
				for y in height:
					stone[Vector3i(x, y, z)] = Color("#858f83").lightened(random.randf_range(-0.01, 0.10))
		_voxels(geometry, stone, Vector3(origin.x, 0.0, origin.y), 0.13)
		var middle := Vector3(origin.x + 0.065, 0, origin.y + 0.065)
		obstacles.append(middle)
		_static_box(middle + Vector3.UP * 0.17, Vector3(width * 0.19 + 0.12, 0.34, 0.69))
	for i in 145:
		var at := Vector2(random.randf_range(-23, 23), random.randf_range(-23, 23))
		if i < 34:
			at = Vector2(random.randf_range(-7.2, 7.2), random.randf_range(-6.0, 5.2))
		if at.length() < 2.4:
			continue
		var blades := {}
		for j in random.randi_range(3, 7):
			var x := random.randi_range(-2, 2)
			var z := random.randi_range(-2, 2)
			var shade := Color("#477b45").lerp(Color("#9ab957"), random.randf_range(0.12, 0.86))
			for y in random.randi_range(1, 4):
				blades[Vector3i(x, y, z)] = shade
		_voxels(geometry, blades, Vector3(at.x, 0, at.y), 0.065)
	var props := MeshInstance3D.new()
	props.mesh = geometry.commit()
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.roughness = 0.95
	props.material_override = paint
	add_child(props)


static func _voxels(geometry: SurfaceTool, volume: Dictionary, origin: Vector3, size: float) -> void:
	for cell in volume:
		for side in DIRECTIONS.size():
			if volume.has(cell + DIRECTIONS[side]):
				continue
			for corner in TRIANGLES:
				geometry.set_color(volume[cell].srgb_to_linear())
				geometry.set_normal(Vector3(DIRECTIONS[side]))
				geometry.add_vertex(origin + (Vector3(cell) + QUADS[side][corner]) * size)
