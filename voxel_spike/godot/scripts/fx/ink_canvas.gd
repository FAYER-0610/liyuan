extends Node3D
## 砾垣 · 青墨特效画布（Claude 设计）
## 所有兵团 / 战斗特效共用的两样画具：
##   · 笔触层：ImmediateMesh + skill_ink 着色器，画地面笔触、拖尾、震纹（顶点色给颜色透明度，UV.x 给提亮）
##   · 体素块：MultiMesh + skill_ember 着色器，画火星、尘、泥块（颜色可 >1）
## 用法：每帧 advance(delta) → begin() → 画笔触 → finish()；体素块用 cube() 生成，advance 时自动模拟和绘制。

class Particle:
	var at: Vector3
	var velocity: Vector3
	var spin: Vector3
	var from: Color
	var to: Color
	var size: float
	var life: float
	var inv_life: float
	var born: float
	var gravity: float
	var drag: float
	var glow: float
	var stretch: float
	var puff: bool

const DIRT := [Color("#8b7353"), Color("#735e43"), Color("#a38a65"), Color("#5f4c37")]

var geometry := ImmediateMesh.new()
var cubes := MultiMesh.new()
var random := RandomNumberGenerator.new()
var now := 0.0
var particles: Array[Particle] = []
var capacity := 640
var _drawn := false
var _open := false


func setup(cube_capacity: int, seed: int, render_priority := 1) -> void:
	capacity = cube_capacity
	random.seed = seed
	var paint := MeshInstance3D.new()
	paint.mesh = geometry
	paint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://shaders/skill_ink.gdshader")
	ink.render_priority = render_priority
	paint.material_override = ink
	add_child(paint)

	var voxels := MultiMeshInstance3D.new()
	voxels.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cubes.transform_format = MultiMesh.TRANSFORM_3D
	cubes.use_colors = true
	cubes.mesh = BoxMesh.new()
	cubes.instance_count = capacity
	cubes.visible_instance_count = 0
	voxels.multimesh = cubes
	var ember := ShaderMaterial.new()
	ember.shader = preload("res://shaders/skill_ember.gdshader")
	voxels.material_override = ember
	add_child(voxels)


func advance(delta: float) -> void:
	now += delta
	if particles.is_empty():
		if cubes.visible_instance_count != 0:
			cubes.visible_instance_count = 0
		return
	var write := 0
	var slot := 0
	var count := particles.size()
	for i in count:
		var p := particles[i]
		var age := now - p.born
		if age >= p.life:
			continue
		var v := p.velocity
		v.y -= p.gravity * delta
		v *= exp(-p.drag * delta)
		var at := p.at + v * delta
		if at.y < 0.02:
			at.y = 0.02
			v = Vector3(v.x * 0.45, 0.0, v.z * 0.45)
		p.velocity = v
		p.at = at
		particles[write] = p
		write += 1
		if slot >= capacity:
			continue
		var progress := age * p.inv_life
		var size: float
		if p.puff:
			# 尘团先鼓起再散掉
			var p3 := progress * progress * progress
			size = p.size * (0.55 + 0.9 * progress) * (1.0 - p3)
		else:
			size = p.size * (1.0 - pow(progress, 2.2))
		if size < 0.004:
			continue
		var color := p.from.lerp(p.to, progress)
		if p.glow > 0.0:
			var boost := 1.0 + p.glow * (1.0 - progress)
			color = Color(color.r * boost, color.g * boost, color.b * boost).srgb_to_linear()
		var basis: Basis
		var stretch := 1.0
		if p.stretch > 1.0:
			var speed_sq := v.length_squared()
			if speed_sq > 0.0001:
				var speed := sqrt(speed_sq)
				var dir := v / speed
				stretch = lerpf(1.0, p.stretch, minf(speed * 0.25, 1.0))
				basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT)
			else:
				basis = Basis.from_euler(p.spin * age)
		else:
			basis = Basis.from_euler(p.spin * age)
		var scaled := Basis(basis.x * size, basis.y * size, basis.z * (size * stretch))
		cubes.set_instance_transform(slot, Transform3D(scaled, at))
		cubes.set_instance_color(slot, color)
		slot += 1
	particles.resize(write)
	cubes.visible_instance_count = slot


# ---------------------------------------------------------------- 笔触层

## 开始这一帧的笔触。没有东西要画时传 false，会清空上一帧。
func begin(has_content: bool) -> bool:
	if not has_content:
		if _drawn:
			geometry.clear_surfaces()
			_drawn = false
		return false
	geometry.clear_surfaces()
	geometry.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	tri(Vector3.ZERO, Color(0, 0, 0, 0), 0.0, Vector3.ZERO, Color(0, 0, 0, 0), 0.0, Vector3.ZERO, Color(0, 0, 0, 0), 0.0)
	_open = true
	return true


func finish() -> void:
	if _open:
		geometry.surface_end()
		_open = false
		_drawn = true


## 平铺在地面上的一笔：起笔略圆、收笔出锋。
func brush(a: Vector3, b: Vector3, wa: float, wb: float, color: Color, glow: float) -> void:
	var along := b - a
	if along.length_squared() < 0.000001:
		return
	var dir := along.normalized()
	var side := Vector3.UP.cross(dir)
	if side.length_squared() < 0.000001:
		side = Vector3.RIGHT
	side = side.normalized()
	_stroke(a, b, dir, side, wa, wb, color, color, glow)


## 立在空中、侧面朝向镜头的一笔（拖尾用）：颜色从 a 端渐变到 b 端。
func ribbon(a: Vector3, b: Vector3, wa: float, wb: float, ca: Color, cb: Color, glow: float, eye: Vector3) -> void:
	var along := b - a
	if along.length_squared() < 0.000001:
		return
	var dir := along.normalized()
	var side := dir.cross(eye - a)
	if side.length_squared() < 0.000001:
		side = Vector3.UP.cross(dir)
	if side.length_squared() < 0.000001:
		return
	_stroke(a, b, dir, side.normalized(), wa, wb, ca, cb, glow)


## 地面上的圆环（可只画一段弧）：segments 段折线笔触。
func ring(center: Vector3, radius: float, width: float, color: Color, glow: float, segments := 24,
		from_angle := 0.0, to_angle := TAU) -> void:
	var last := center + Vector3(sin(from_angle), 0.0, cos(from_angle)) * radius
	for i in range(1, segments + 1):
		var angle := lerpf(from_angle, to_angle, float(i) / segments)
		var point := center + Vector3(sin(angle), 0.0, cos(angle)) * radius
		var outward := Vector3(sin(angle), 0.0, cos(angle))
		var prev_out := _flat(last - center)
		quad(last + prev_out * width * 0.5, last - prev_out * width * 0.5, color, glow,
			point + outward * width * 0.5, point - outward * width * 0.5, color, glow)
		last = point


func tri(a: Vector3, ca: Color, ga: float, b: Vector3, cb: Color, gb: float, c: Vector3, cc: Color, gc: float) -> void:
	vertex(a, ca, ga)
	vertex(b, cb, gb)
	vertex(c, cc, gc)


func quad(a0: Vector3, a1: Vector3, c0: Color, g0: float, b0: Vector3, b1: Vector3, c1: Color, g1: float) -> void:
	var l0 := c0.srgb_to_linear()
	var l1 := c1.srgb_to_linear()
	var uv0 := Vector2(maxf(g0, 0.0), 0.0)
	var uv1 := Vector2(maxf(g1, 0.0), 0.0)
	geometry.surface_set_uv(uv0)
	geometry.surface_set_color(l0)
	geometry.surface_add_vertex(a0)
	geometry.surface_add_vertex(a1)
	geometry.surface_set_uv(uv1)
	geometry.surface_set_color(l1)
	geometry.surface_add_vertex(b0)
	geometry.surface_set_uv(uv0)
	geometry.surface_set_color(l0)
	geometry.surface_add_vertex(a1)
	geometry.surface_set_uv(uv1)
	geometry.surface_set_color(l1)
	geometry.surface_add_vertex(b1)
	geometry.surface_add_vertex(b0)


## 预转换线性色与发光 UV 的快速四边形，供高频条带（刀光/震纹/扫掠弧）复用。
func quad_lin(a0: Vector3, a1: Vector3, l0: Color, uv0: Vector2, b0: Vector3, b1: Vector3, l1: Color, uv1: Vector2) -> void:
	geometry.surface_set_uv(uv0)
	geometry.surface_set_color(l0)
	geometry.surface_add_vertex(a0)
	geometry.surface_add_vertex(a1)
	geometry.surface_set_uv(uv1)
	geometry.surface_set_color(l1)
	geometry.surface_add_vertex(b0)
	geometry.surface_set_uv(uv0)
	geometry.surface_set_color(l0)
	geometry.surface_add_vertex(a1)
	geometry.surface_set_uv(uv1)
	geometry.surface_set_color(l1)
	geometry.surface_add_vertex(b1)
	geometry.surface_add_vertex(b0)


func vertex(at: Vector3, tint: Color, glow: float) -> void:
	geometry.surface_set_uv(Vector2(maxf(glow, 0.0), 0.0))
	geometry.surface_set_color(tint.srgb_to_linear())
	geometry.surface_add_vertex(at)


func _stroke(a: Vector3, b: Vector3, dir: Vector3, side: Vector3, wa: float, wb: float, ca: Color, cb: Color, glow: float) -> void:
	var a0 := a - dir * wa * 0.35
	var b1 := b + dir * wb * 0.9
	quad(a + side * wa * 0.5, a - side * wa * 0.5, ca, glow, b + side * wb * 0.5, b - side * wb * 0.5, cb, glow)
	tri(a + side * wa * 0.5, ca, glow, a - side * wa * 0.5, ca, glow, a0, ca, glow)
	tri(b + side * wb * 0.5, cb, glow, b - side * wb * 0.5, cb, glow, b1, Color(cb, cb.a * 0.6), glow)


# ---------------------------------------------------------------- 体素块

func cube(at: Vector3, velocity: Vector3, size: float, life: float, from: Color, to: Color,
		gravity: float = 9.0, drag: float = 1.2, glow: float = 0.0, stretch: float = 1.0, puff: bool = false) -> void:
	if particles.size() >= capacity:
		particles.remove_at(0)
	var p := Particle.new()
	p.at = at
	p.velocity = velocity
	p.size = size
	p.life = life
	p.inv_life = 1.0 / maxf(life, 0.001)
	p.born = now
	if glow > 0.0:
		p.from = from
		p.to = to
	else:
		p.from = from.srgb_to_linear()
		p.to = to.srgb_to_linear()
	p.gravity = gravity
	p.drag = drag
	p.glow = glow
	p.stretch = stretch
	p.puff = puff
	p.spin = Vector3(random.randf_range(-7, 7), random.randf_range(-7, 7), random.randf_range(-7, 7))
	particles.append(p)


func dirt() -> Color:
	return DIRT[random.randi() % DIRT.size()]


static func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length_squared() > 0.000001 else Vector3.FORWARD
