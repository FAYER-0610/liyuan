extends Node3D
## 砾垣 · 武将技能特效（Claude 设计，风格：赤墨）
##
## 一套视觉语言贯穿 Q / E / T：
## - 刀光 = 书法笔触。最外一线墨边，往里依次是白金、金、橙、朱；笔压在中段最粗，
##   起笔和收笔都收尖；尾部按“飞白”一丝一丝地断开，而不是整体淡出。
## - 火 = 体素火舌。方块从地面窜起，按温度从白金→金→橙→朱→赭→墨灰冷却，边升边缩。
##   每团火里混少量墨块，和刀光的墨边呼应。
## - 地面 = 墨色焦痕溅斑（硬边、带飞溅墨点）+ 发光裂缝 + 外缘描墨的冲击环。
## 公共接口与 skills.gd 的调用契约一致：strike / fissure / charge / contact / aura / advance。

const INK := Color("#1b120e")
const SCORCH := Color("#2b1c16")
const DIRT := Color("#6e523c")
# AgX 色调映射会把亮而饱和的橙洗成桃色，所以火的色阶整体压深、提饱和。
const HEAT := [Color("#ffe27a"), Color("#ffa21c"), Color("#f2560a"), Color("#c21f0a"),
	Color("#661106"), Color("#463c37")]
const GROUND_Y := 0.024
const CUBES := 1100

# 笔触横截面：0 = 内缘（朝圆心），1 = 外缘（刀尖走过的线）。
const BRUSH_F := [0.0, 0.08, 0.16, 0.24, 0.32, 0.40, 0.48, 0.56, 0.64, 0.72, 0.80, 0.87, 0.93, 0.955, 0.965, 1.0]
const BRUSH_HEAT := [0.62, 0.62, 0.61, 0.60, 0.59, 0.58, 0.56, 0.53, 0.50, 0.45, 0.38, 0.28, 0.16, 0.06, -1.0, -1.0]
# 内侧一深一浅交替 = 飞白丝；外侧实笔。
const BRUSH_ALPHA := [0.0, 0.85, 0.12, 0.8, 0.2, 0.95, 0.3, 1.0, 0.55, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
const BRUSH_GLOW := [0.0, 0.0, 0.0, 0.05, 0.05, 0.1, 0.1, 0.15, 0.2, 0.3, 0.4, 0.55, 0.75, 0.9, 0.0, 0.0]

var hero: Node3D
var random := RandomNumberGenerator.new()
var strokes: Array[Dictionary] = []
var decals: Array[Dictionary] = []
var cracks: Array[Dictionary] = []
var rings: Array[Dictionary] = []
var vents: Array[Dictionary] = []
var queued: Array[Dictionary] = []
var particles: Array[Dictionary] = []
var geometry := ImmediateMesh.new()
var cubes := MultiMesh.new()
var now := 0.0
var light: OmniLight3D
var light_time := 0.0
var light_total := 0.0
var light_strength := 0.0
var aura_ring_at := 0.0


func _init(player: Node3D) -> void:
	hero = player
	random.seed = 140321


func _ready() -> void:
	var paint := MeshInstance3D.new()
	paint.mesh = geometry
	paint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://shaders/skill_ink.gdshader")
	paint.material_override = ink
	add_child(paint)

	var voxels := MultiMeshInstance3D.new()
	voxels.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cubes.transform_format = MultiMesh.TRANSFORM_3D
	cubes.use_colors = true
	cubes.mesh = BoxMesh.new()
	cubes.instance_count = CUBES
	cubes.visible_instance_count = 0
	voxels.multimesh = cubes
	var ember := ShaderMaterial.new()
	ember.shader = preload("res://shaders/skill_ember.gdshader")
	voxels.material_override = ember
	add_child(voxels)

	light = OmniLight3D.new()
	light.light_color = Color("#ff8a2a")
	light.omni_range = 5.0
	light.light_energy = 0.0
	light.shadow_enabled = false
	add_child(light)


# ---------------------------------------------------------------- 公共接口

func strike(at: Vector3, forward: Vector3, pose: StringName, reach: float, side: float, skill: String) -> void:
	forward = Vector3(forward.x, 0.0, forward.z).normalized()
	var across := Vector3.UP.cross(forward)
	var ultimate := skill == "t"
	match pose:
		&"rise":
			_stroke(at, forward, pose, 1.7 if not ultimate else 1.85, 0.56, 0.0, side, 0.07, 0.32)
			_sparks_along(at + forward * 1.1 + Vector3.UP * 1.2, forward + Vector3.UP, 10, 1.6)
			if ultimate:
				_fire_burst(at + forward * 1.5 - across * side * 0.3, 0.9, 0.34, 26)
		&"cleave":
			_stroke(at, forward, pose, 1.8 if not ultimate else 1.95, 0.64, 0.0, side, 0.06, 0.34)
			if ultimate:
				var hit := at + forward * 1.75
				_fire_burst(hit, 1.0, 0.38, 30)
				_decal(hit, 0.5, 1.1, 0.9)
				_ring(hit, 1.1, 0.26, 0.16)
				_flash(hit + Vector3.UP * 0.4, 3.0, 0.22)
		&"sweep":
			var radius := reach * 0.80
			_stroke(at, forward, pose, radius, 0.50, 0.80, side, 0.08, 0.32, PI * 1.15)
			if ultimate:
				for k in 3:
					var angle := (float(k) - 1.0) * 0.55 * side
					var spot := at + forward.rotated(Vector3.UP, angle) * radius * 0.85
					queued.append({"time": now + 0.03 * k, "kind": "burst", "at": spot, "height": 0.75, "radius": 0.28, "count": 16})
		&"spin", &"spin_low":
			var low := pose == &"spin_low"
			var radius := reach if ultimate else (2.0 if not low else 2.6)
			var width := 0.50 if not low else 0.66
			var height := 0.66 if not low else 0.42
			_stroke(at, forward, pose, radius, width, height, side, 0.15 if not low else 0.17, 0.36 if not low else 0.42, TAU)
			_ring(at, radius + 0.25, 0.32 if not low else 0.40, 0.18 if not low else 0.26)
			_fling(at, radius, height, side, 14 if not low else 26)
			if low:
				_flash(at + Vector3.UP * 0.5, 2.0, 0.24)
			else:
				_flash(at + Vector3.UP * 0.6, 1.8, 0.2)
			if ultimate:
				for k in 4:
					var spot := at + forward.rotated(Vector3.UP, TAU * float(k) / 4.0 + 0.4) * radius * 0.7
					queued.append({"time": now + 0.04 * k, "kind": "burst", "at": spot, "height": 0.7, "radius": 0.26, "count": 14})
		&"thrust":
			_stroke(at, forward, pose, reach, 0.6, 0.74, side, 0.05, 0.28)
			var tip := at + forward * reach + Vector3.UP * 0.8
			_sparks_along(tip, forward + Vector3.UP * 0.3, 16, 2.4)
			_flash(tip, 2.6, 0.2)
			for k in 3:
				var spot := at + forward * (1.6 + 0.8 * k)
				queued.append({"time": now + 0.06 * k, "kind": "burst", "at": spot, "height": 1.0 + 0.15 * k, "radius": 0.3, "count": 22})
				queued.append({"time": now + 0.06 * k, "kind": "decal", "at": spot, "radius": 0.45, "life": 1.2})
		&"plant":
			_finale(at, forward, reach)
		_:
			_stroke(at, forward, &"sweep", reach * 0.8, 0.44, 0.8, side, 0.08, 0.3, PI)


func fissure(at: Vector3, forward: Vector3, reach: float, life: float, blade_tip: Vector3 = Vector3.INF) -> void:
	# 默认镜头在武将正后方，正前方一条细缝会被武将自己挡住。所以裂痕做成“三叉火裂”：
	# 主缝直行，两条副缝向两侧张开，到 4 m 处覆盖约 1.6 m 宽（与判定区一致），火舌沿缝窜起，高过帽顶也能看见。
	forward = Vector3(forward.x, 0.0, forward.z).normalized()
	var across := Vector3.UP.cross(forward)
	var start := Vector3(at.x, GROUND_Y, at.z) + forward * 0.45
	var length := reach - 0.45
	var lines: Array[PackedVector3Array] = []
	lines.append(_crack_points(start, forward, length, 14, 0.14))
	for sign_value in [-1.0, 1.0]:
		var dir := forward.rotated(Vector3.UP, sign_value * 0.33)
		var root := start + forward * 0.35
		lines.append(_crack_points(root, dir, length * 0.92, 11, 0.12))
	var branches: Array[PackedVector3Array] = []
	for line in lines:
		for k in 2:
			var root := line[3 + k * 4]
			var bend := (1.0 if (k + branches.size()) % 2 == 0 else -1.0) * random.randf_range(0.6, 1.0)
			branches.append(_crack_points(root, forward.rotated(Vector3.UP, bend), random.randf_range(0.35, 0.6), 3, 0.05))
	cracks.append({"lines": lines, "branches": branches, "born": now, "life": life + 0.4, "open": 0.16})
	_decal(start + forward * (length * 0.5), 1.0, life + 0.6, 0.0, forward, 2.2)
	for line in lines:
		for i in range(2, line.size(), 2):
			var p := line[i]
			var delay := 0.16 * float(i) / line.size()
			var far := float(i) / line.size()
			vents.append({"at": p, "born": now + delay, "until": now + delay + life * random.randf_range(0.7, 0.9),
				"next": now + delay, "rate": 22.0, "height": lerpf(0.55, 1.3, far) * random.randf_range(0.85, 1.1), "radius": 0.1})
	var contact_at := start if blade_tip == Vector3.INF else Vector3(blade_tip.x, GROUND_Y, blade_tip.z)
	_ring(contact_at, 1.4, 0.30, 0.18)
	_fire_burst(contact_at, 1.1, 0.32, 30)
	_dirt(contact_at, forward, 24)
	_flash(contact_at + Vector3.UP * 0.6, 4.0, 0.3)


func _crack_points(start: Vector3, dir: Vector3, length: float, count: int, jag: float) -> PackedVector3Array:
	var across := Vector3.UP.cross(dir)
	var points := PackedVector3Array()
	var wander := 0.0
	for i in count + 1:
		var u := float(i) / count
		if i > 0 and i < count:
			wander = clampf(wander + random.randf_range(-jag, jag), -jag * 1.6, jag * 1.6)
		points.append(start + dir * (u * length) + across * (wander if i < count else wander * 0.4))
	return points


func charge(at: Vector3) -> void:
	for i in 3:
		var angle := now * 14.0 + TAU * float(i) / 3.0
		var offset := Vector3(cos(angle), 0.0, sin(angle)) * 0.16
		_cube(at + offset, offset * 3.0 + Vector3.UP * random.randf_range(0.6, 1.4), random.randf_range(0.035, 0.06),
			random.randf_range(0.22, 0.34), 0.0, 0.55, Vector3.DOWN * 1.5, 2.5)
	if random.randf() < 0.35:
		_cube(at, Vector3(random.randf_range(-1, 1), random.randf_range(0.5, 1.5), random.randf_range(-1, 1)),
			0.03, 0.3, 0.0, 0.4, Vector3.DOWN * 4.0, 1.0)
	_flash(at, 0.9, 0.12)


func contact(at: Vector3, direction: Vector3) -> void:
	var base := at + Vector3.UP * 0.62
	for i in 6:
		var dir := direction.rotated(Vector3.UP, random.randf_range(-0.9, 0.9))
		_cube(base, dir * random.randf_range(1.2, 2.8) + Vector3.UP * random.randf_range(0.6, 2.2),
			random.randf_range(0.04, 0.08), random.randf_range(0.24, 0.4), random.randf_range(0.0, 0.2), 0.85,
			Vector3.DOWN * 7.0, 1.2)
	_cube(base, direction * 1.6 + Vector3.UP * 1.4, 0.06, 0.4, 0.0, 0.0, Vector3.DOWN * 7.0, 1.0, 1.0, true)


func aura(strength: float) -> void:
	var at := hero.global_position
	var count := 5 + int(round(6.0 * strength))
	for i in count:
		var angle := random.randf() * TAU
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var base := at + radial * random.randf_range(0.18, 0.42)
		base.y = random.randf_range(0.05, 0.95)
		var size := random.randf_range(0.06, 0.12) * lerpf(0.7, 1.0, strength)
		_cube(base, radial * random.randf_range(0.05, 0.35) + Vector3.UP * random.randf_range(1.6, 2.6),
			size, random.randf_range(0.26, 0.42), random.randf_range(0.05, 0.25), 0.95, Vector3.ZERO, 3.0, 1.5)
	if random.randf() < 0.18 * strength:
		_cube(at + Vector3.UP * random.randf_range(0.3, 1.0), Vector3(0, 1.8, 0), 0.05, 0.5, 0.0, 0.0,
			Vector3.ZERO, 2.0, 1.0, true)
	if now >= aura_ring_at:
		aura_ring_at = now + 0.32
		_ring(at, 0.75, 0.34, 0.12, 0.7 * strength)
	_flash(at + Vector3.UP * 0.7, 1.5 * strength, 0.1)


func advance(delta: float) -> void:
	now += delta
	if light_time > 0.0:
		light_time = maxf(light_time - delta, 0.0)
		light.light_energy = light_strength * pow(light_time / maxf(light_total, 0.001), 1.5)
	elif light.light_energy != 0.0:
		light.light_energy = 0.0
	for i in range(queued.size() - 1, -1, -1):
		var item: Dictionary = queued[i]
		if now >= float(item.time):
			queued.remove_at(i)
			match String(item.kind):
				"burst":
					_fire_burst(item.at, item.height, item.radius, item.count)
					_decal(item.at, item.radius * 0.9, 0.9, 0.8)
				"decal":
					_decal(item.at, item.radius, item.life, 0.6)
				"ring":
					_ring(item.at, item.radius, item.life, item.width)
	for vent in vents:
		while now >= float(vent.next) and now < float(vent.until):
			vent.next = float(vent.next) + 1.0 / float(vent.rate)
			var fade := 1.0 - smoothstep(float(vent.born), float(vent.until), now)
			var spot: Vector3 = vent.at + Vector3(random.randf_range(-1, 1), 0, random.randf_range(-1, 1)) * float(vent.radius)
			_cube(spot + Vector3.UP * 0.03, Vector3(random.randf_range(-0.2, 0.2), float(vent.height) * 3.6 * random.randf_range(0.7, 1.1), random.randf_range(-0.2, 0.2)),
				random.randf_range(0.05, 0.1) * lerpf(0.5, 1.0, fade), random.randf_range(0.26, 0.36),
				lerpf(0.25, 0.05, fade), 0.95, Vector3.ZERO, 3.6, 1.6)
	vents = vents.filter(func(v: Dictionary) -> bool: return now < float(v.until))
	_simulate(delta)
	_draw_ground_and_strokes()
	_draw_cubes()


# ---------------------------------------------------------------- 元素

func _stroke(at: Vector3, forward: Vector3, pose: StringName, radius: float, width: float, height: float,
		side: float, draw: float, life: float, sweep: float = PI) -> void:
	var cuts := PackedFloat32Array()
	for j in BRUSH_F.size():
		var inner := 1.0 - float(BRUSH_F[j])
		cuts.append(random.randf_range(0.0, 0.18) + inner * random.randf_range(0.10, 0.42))
	strokes.append({"at": at, "forward": forward, "pose": pose, "radius": radius, "width": width,
		"height": height, "side": side if side != 0.0 else 1.0, "draw": draw, "life": life,
		"sweep": sweep, "born": now, "cuts": cuts})


func _decal(at: Vector3, radius: float, life: float, glow: float, stretch_dir: Vector3 = Vector3.ZERO, stretch: float = 1.0) -> void:
	var edge := PackedFloat32Array()
	for i in 28:
		edge.append(random.randf_range(0.68, 1.0) + (0.38 if random.randf() < 0.22 else 0.0))
	var drops: Array[Vector3] = []
	for i in 6:
		var angle := random.randf() * TAU
		drops.append(Vector3(angle, random.randf_range(1.12, 1.5), random.randf_range(0.06, 0.13)))
	decals.append({"at": Vector3(at.x, GROUND_Y - 0.004 + 0.0005 * (decals.size() % 8), at.z), "radius": radius,
		"life": life, "born": now, "glow": glow, "edge": edge, "drops": drops,
		"dir": stretch_dir, "stretch": stretch})


## 终结爆炸的地面：放射状墨刺（像墨汁砸在纸上溅开），不铺满整块地。
func _splash(at: Vector3, reach: float, life: float) -> void:
	var spikes: Array[Vector3] = []
	for i in 17:
		var angle := TAU * float(i) / 17.0 + random.randf_range(-0.16, 0.16)
		var long_spike := random.randf() < 0.3
		spikes.append(Vector3(angle, reach * (random.randf_range(0.55, 0.75) if long_spike else random.randf_range(0.25, 0.45)),
			random.randf_range(0.12, 0.3)))
	decals.append({"at": Vector3(at.x, GROUND_Y - 0.002, at.z), "radius": 0.55, "life": life, "born": now,
		"glow": 1.0, "edge": PackedFloat32Array([1, 0.9, 1, 0.85, 1, 0.95, 0.9, 1, 0.88, 1, 0.92, 1]), "drops": [] as Array[Vector3],
		"dir": Vector3.ZERO, "stretch": 1.0, "spikes": spikes})


func _ring(at: Vector3, radius: float, life: float, width: float, strength: float = 1.0) -> void:
	rings.append({"at": Vector3(at.x, GROUND_Y + 0.006, at.z), "radius": radius, "life": life,
		"width": width, "born": now, "strength": strength})


func _fire_burst(at: Vector3, height: float, radius: float, count: int) -> void:
	for i in count:
		var angle := random.randf() * TAU
		var r := sqrt(random.randf()) * radius
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var base := Vector3(at.x, GROUND_Y + 0.04, at.z) + radial * r
		var lift := height * 3.4 * random.randf_range(0.75, 1.15) * (1.0 - 0.4 * r / maxf(radius, 0.01))
		var hot := random.randf_range(0.12, 0.38)
		_cube(base, radial * random.randf_range(0.2, 1.1) + Vector3.UP * lift,
			random.randf_range(0.06, 0.12), random.randf_range(0.34, 0.52), hot, 1.0, Vector3.ZERO, 3.4, 1.9)
	for i in maxi(2, count / 7):
		var radial := Vector3(cos(random.randf() * TAU), 0.0, sin(random.randf() * TAU))
		_cube(Vector3(at.x, 0.1, at.z), radial * random.randf_range(1.0, 2.2) + Vector3.UP * random.randf_range(2.0, 3.6),
			random.randf_range(0.05, 0.09), random.randf_range(0.45, 0.65), 0.0, 0.0, Vector3.DOWN * 8.0, 0.6, 1.0, true)


func _sparks_along(at: Vector3, direction: Vector3, count: int, speed: float) -> void:
	direction = direction.normalized()
	for i in count:
		var jitter := Vector3(random.randf_range(-0.5, 0.5), random.randf_range(-0.3, 0.5), random.randf_range(-0.5, 0.5))
		_cube(at + jitter * 0.3, (direction + jitter) * speed * random.randf_range(0.8, 1.6),
			random.randf_range(0.035, 0.07), random.randf_range(0.25, 0.42), 0.0, 0.8, Vector3.DOWN * 5.0, 1.4)


func _fling(at: Vector3, radius: float, height: float, side: float, count: int) -> void:
	for i in count:
		var angle := TAU * float(i) / count + random.randf_range(-0.1, 0.1)
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var tangent := Vector3.UP.cross(radial) * side
		var base := at + radial * radius * random.randf_range(0.85, 1.02) + Vector3.UP * height
		_cube(base, (tangent * 2.6 + radial * 1.2) * random.randf_range(0.7, 1.3) + Vector3.UP * random.randf_range(0.3, 1.6),
			random.randf_range(0.045, 0.09), random.randf_range(0.3, 0.5), random.randf_range(0.0, 0.25), 0.9,
			Vector3.DOWN * 5.5, 1.3, 1.0, i % 6 == 5)


func _dirt(at: Vector3, forward: Vector3, count: int) -> void:
	for i in count:
		var dir := forward.rotated(Vector3.UP, random.randf_range(-1.6, 1.6))
		var tint := SCORCH.lerp(DIRT, random.randf())
		_cube(at + Vector3.UP * 0.06, dir * random.randf_range(0.8, 2.4) + Vector3.UP * random.randf_range(2.0, 4.0),
			random.randf_range(0.06, 0.13), random.randf_range(0.5, 0.75), 0.0, 0.0, Vector3.DOWN * 11.0, 0.4, 1.0, false, tint)


func _finale(at: Vector3, forward: Vector3, reach: float) -> void:
	_splash(at, reach, 1.3)
	_ring(at, reach + 0.3, 0.42, 0.42)
	queued.append({"time": now + 0.09, "kind": "ring", "at": at, "radius": reach * 0.72, "life": 0.36, "width": 0.22})
	_fire_burst(at, 2.1, 0.55, 70)
	for k in 10:
		var angle := TAU * float(k) / 10.0 + random.randf_range(-0.15, 0.15)
		var spot := at + Vector3(cos(angle), 0.0, sin(angle)) * reach * random.randf_range(0.55, 0.82)
		queued.append({"time": now + 0.04 + 0.012 * k, "kind": "burst", "at": spot, "height": 0.95, "radius": 0.3, "count": 16})
	_dirt(at, forward, 30)
	_flash(at + Vector3.UP * 0.9, 6.0, 0.45)


func _cube(at: Vector3, velocity: Vector3, size: float, life: float, heat_from: float, heat_to: float,
		gravity: Vector3 = Vector3.DOWN * 6.0, drag: float = 1.5, stretch: float = 1.0, ink: bool = false,
		tint: Color = Color(0, 0, 0, 0)) -> void:
	if particles.size() >= CUBES:
		particles.remove_at(0)
	particles.append({"at": at, "velocity": velocity, "size": size, "life": life, "born": now,
		"from": heat_from, "to": heat_to, "gravity": gravity, "drag": drag, "stretch": stretch,
		"ink": ink, "tint": tint, "spin": Vector3(random.randf_range(-6, 6), random.randf_range(-6, 6), random.randf_range(-6, 6))})


func _flash(at: Vector3, energy: float, time: float) -> void:
	if energy >= light.light_energy:
		light.global_position = at
		light_strength = energy
		light_time = time
		light_total = time
		light.light_energy = energy


static func _heat(t: float) -> Color:
	var x := clampf(t, 0.0, 1.0) * (HEAT.size() - 1)
	var i := mini(int(x), HEAT.size() - 2)
	return (HEAT[i] as Color).lerp(HEAT[i + 1], x - i)


# ---------------------------------------------------------------- 模拟与绘制

func _simulate(delta: float) -> void:
	var alive: Array[Dictionary] = []
	for p in particles:
		if now - float(p.born) >= float(p.life):
			continue
		var v: Vector3 = p.velocity
		v += (p.gravity as Vector3) * delta
		v *= exp(-float(p.drag) * delta)
		var at: Vector3 = p.at + v * delta
		if at.y < 0.02:
			at.y = 0.02
			v = Vector3(v.x * 0.5, 0.0, v.z * 0.5)
		p.velocity = v
		p.at = at
		alive.append(p)
	particles = alive


func _draw_cubes() -> void:
	var slot := 0
	for p in particles:
		var progress := (now - float(p.born)) / float(p.life)
		var color: Color
		if p.ink:
			color = INK.lerp(HEAT[5], progress * 0.6)
		elif (p.tint as Color).a > 0.0:
			color = p.tint
		else:
			color = _heat(lerpf(float(p.from), float(p.to), progress))
			var boost := 1.0 + 0.5 * (1.0 - smoothstep(0.0, 0.3, lerpf(float(p.from), float(p.to), progress)))
			color = Color(color.r * boost, color.g * boost, color.b * boost)
		var shrink := 1.0 - pow(progress, 2.2)
		var size := float(p.size) * shrink
		if size < 0.004:
			continue
		var age := now - float(p.born)
		var spin: Vector3 = p.spin
		var basis := Basis.from_euler(spin * age)
		var s := Vector3(size, size * float(p.stretch), size)
		var scaled := Basis(basis.x * s.x, basis.y * s.y, basis.z * s.z)
		cubes.set_instance_transform(slot, Transform3D(scaled, p.at))
		cubes.set_instance_color(slot, color.srgb_to_linear())
		slot += 1
		if slot >= CUBES:
			break
	cubes.visible_instance_count = slot


func _draw_ground_and_strokes() -> void:
	geometry.clear_surfaces()
	decals = decals.filter(func(d: Dictionary) -> bool: return now - float(d.born) < float(d.life))
	cracks = cracks.filter(func(c: Dictionary) -> bool: return now - float(c.born) < float(c.life))
	rings = rings.filter(func(r: Dictionary) -> bool: return now - float(r.born) < float(r.life))
	strokes = strokes.filter(func(s: Dictionary) -> bool: return now - float(s.born) < float(s.life))
	if decals.is_empty() and cracks.is_empty() and rings.is_empty() and strokes.is_empty():
		return
	geometry.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	_tri(Vector3.ZERO, Color(0, 0, 0, 0), 0.0, Vector3.ZERO, Color(0, 0, 0, 0), 0.0, Vector3.ZERO, Color(0, 0, 0, 0), 0.0)
	for decal in decals:
		_draw_decal(decal)
	for crack in cracks:
		_draw_crack(crack)
	for ring in rings:
		_draw_ring(ring)
	for stroke in strokes:
		_draw_stroke(stroke)
	geometry.surface_end()


func _draw_decal(d: Dictionary) -> void:
	var age := now - float(d.born)
	var life := float(d.life)
	var grow := 1.0 - pow(1.0 - clampf(age / 0.12, 0.0, 1.0), 3.0)
	var alpha := 0.9 * (1.0 - smoothstep(life * 0.4, life, age))
	var glow := float(d.glow) * (1.0 - smoothstep(0.0, 0.3, age))
	var center: Vector3 = d.at
	var radius := float(d.radius) * grow
	var edge: PackedFloat32Array = d.edge
	var dir: Vector3 = d.dir
	var stretch := float(d.stretch)
	var n := edge.size()
	var core := SCORCH.lerp(HEAT[2], glow)
	var mid := SCORCH.lerp(HEAT[4], glow * 0.5)
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		var r0 := radius * edge[i]
		var r1 := radius * edge[(i + 1) % n]
		var p0 := _decal_point(center, a0, r0, dir, stretch)
		var p1 := _decal_point(center, a1, r1, dir, stretch)
		var m0 := _decal_point(center, a0, r0 * 0.55, dir, stretch)
		var m1 := _decal_point(center, a1, r1 * 0.55, dir, stretch)
		_tri(center, Color(core, alpha * 0.9), 1.2 * glow, m0, Color(mid, alpha * 0.85), 0.6 * glow, m1, Color(mid, alpha * 0.85), 0.6 * glow)
		_quad(m0, m1, Color(mid, alpha * 0.85), 0.3 * glow, p0, p1, Color(SCORCH, alpha * 0.8), 0.0)
	for drop: Vector3 in d.drops:
		var c := _decal_point(center, drop.x, radius * drop.y, dir, stretch)
		var r := radius * drop.z
		for k in 6:
			var b0 := c + Vector3(cos(TAU * k / 6.0), 0, sin(TAU * k / 6.0)) * r
			var b1 := c + Vector3(cos(TAU * (k + 1) / 6.0), 0, sin(TAU * (k + 1) / 6.0)) * r
			_tri(c, Color(SCORCH, alpha * 0.7), 0.0, b0, Color(SCORCH, alpha * 0.7), 0.0, b1, Color(SCORCH, alpha * 0.7), 0.0)
	if d.has("spikes"):
		var reach_grow := 1.0 - pow(1.0 - clampf(age / 0.18, 0.0, 1.0), 2.5)
		for spike: Vector3 in d.spikes:
			var ray := Vector3(cos(spike.x), 0.0, sin(spike.x))
			var side := Vector3.UP.cross(ray)
			var base := center + ray * 0.35
			var tip := center + ray * spike.y * reach_grow
			var half := side * spike.z * 0.5
			var hot := SCORCH.lerp(HEAT[2], glow)
			_tri(base - half, Color(hot, alpha), glow, base + half, Color(hot, alpha), glow, tip, Color(SCORCH, alpha * 0.85), 0.0)


func _decal_point(center: Vector3, angle: float, r: float, dir: Vector3, stretch: float) -> Vector3:
	var offset := Vector3(cos(angle), 0.0, sin(angle)) * r
	if dir != Vector3.ZERO and stretch != 1.0:
		var along := offset.dot(dir)
		offset += dir * along * (stretch - 1.0)
		offset -= (offset - dir * offset.dot(dir)) * 0.45
	return center + offset


func _draw_crack(c: Dictionary) -> void:
	var age := now - float(c.born)
	var life := float(c.life)
	var open := clampf(age / float(c.open), 0.0, 1.0)
	var cool := smoothstep(0.0, life * 0.95, age)
	var alpha := 1.0 - smoothstep(life * 0.8, life, age)
	var first := true
	for line: PackedVector3Array in c.lines:
		_crack_line(line, open, cool, alpha, 0.34 if first else 0.26, 0.10 if first else 0.075)
		first = false
	for branch: PackedVector3Array in c.branches:
		_crack_line(branch, clampf((open - 0.4) / 0.6, 0.0, 1.0), cool, alpha, 0.16, 0.05)


func _crack_line(points: PackedVector3Array, open: float, cool: float, alpha: float, scorch: float, core: float) -> void:
	var segments := points.size() - 1
	var shown := open * segments
	for i in segments:
		if float(i) >= shown:
			break
		var a := points[i]
		var b := points[i + 1]
		if float(i + 1) > shown:
			b = a.lerp(b, shown - float(i))
		var dir := (b - a).normalized()
		var across := Vector3.UP.cross(dir)
		var taper_a := 1.0 - 0.6 * float(i) / segments
		var taper_b := 1.0 - 0.6 * float(i + 1) / segments
		var flicker := 0.85 + 0.15 * sin(now * 31.0 + float(i) * 1.7)
		var hot := _heat(lerpf(0.05, 0.75, cool) + 0.08 * (1.0 - flicker))
		var hot_glow := (1.0 - cool) * 1.4 * flicker
		var lift := Vector3.UP * 0.004
		var offs := [-scorch, -scorch * 0.5, -core, 0.0, core, scorch * 0.5, scorch]
		var cols := [Color(SCORCH, 0.0), Color(SCORCH, 0.85 * alpha), Color(hot, alpha), Color(hot.lerp(HEAT[0], 0.5 * (1.0 - cool)), alpha),
			Color(hot, alpha), Color(SCORCH, 0.85 * alpha), Color(SCORCH, 0.0)]
		var glows := [0.0, 0.0, hot_glow * 0.7, hot_glow, hot_glow * 0.7, 0.0, 0.0]
		for k in offs.size() - 1:
			var o0: float = offs[k]
			var o1: float = offs[k + 1]
			_quad(a + lift + across * o0 * taper_a, a + lift + across * o1 * taper_a, cols[k], glows[k],
				b + lift + across * o0 * taper_b, b + lift + across * o1 * taper_b, cols[k + 1], glows[k + 1], true)


func _draw_ring(r: Dictionary) -> void:
	var age := now - float(r.born)
	var u := clampf(age / float(r.life), 0.0, 1.0)
	var radius := float(r.radius) * (1.0 - pow(1.0 - u, 2.6))
	var width := float(r.width) * lerpf(1.0, 0.35, u)
	var alpha := (1.0 - smoothstep(0.35, 1.0, u)) * float(r.strength)
	var center: Vector3 = r.at
	var fr := [-1.0, -0.55, -0.15, 0.0, 0.12]
	var cols := [Color(HEAT[3], 0.0), Color(HEAT[3], 0.6 * alpha), Color(HEAT[2], alpha), Color(INK, 0.9 * alpha), Color(INK, 0.0)]
	var glows := [0.0, 0.1, 0.4, 0.0, 0.0]
	var n := 48
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var broken := 0.75 + 0.25 * sin(a0 * 9.0 + float(r.born) * 7.0)
		for k in fr.size() - 1:
			var w0: float = float(fr[k]) * width * broken
			var w1: float = float(fr[k + 1]) * width * broken
			_quad(center + d0 * maxf(radius + w0, 0.0), center + d1 * maxf(radius + w0, 0.0), cols[k], glows[k],
				center + d0 * maxf(radius + w1, 0.0), center + d1 * maxf(radius + w1, 0.0), cols[k + 1], glows[k + 1])


func _draw_stroke(s: Dictionary) -> void:
	var age := now - float(s.born)
	var draw := float(s.draw)
	var life := float(s.life)
	# 刀光在命中帧才生成，而身体在出手前已经挥过大半，所以一出现就带着已挥过的那段弧。
	var spin := float(s.sweep) >= TAU
	var lead := 0.62 if spin else (0.3 if s.pose == &"thrust" else 0.45)
	var head := lerpf(lead, 1.0, 1.0 - pow(1.0 - clampf(age / draw, 0.0, 1.0), 2.4))
	var tail := head * smoothstep(draw * 0.5, life, age)
	tail = minf(tail + 0.0, head)
	if head - tail < 0.01:
		return
	var cool := smoothstep(draw, life, age) * 0.45
	var fade := 1.0 - smoothstep(life * 0.7, life, age)
	var pose: StringName = s.pose
	var rows := 44 if float(s.sweep) >= TAU else 28
	var cuts: PackedFloat32Array = s.cuts
	var previous := PackedVector3Array()
	var prev_cols: Array = []
	var prev_glow: Array = []
	for i in rows + 1:
		var t := float(i) / rows
		var arc := lerpf(tail, head, t)
		var frame := _stroke_frame(s, arc)
		var outer: Vector3 = frame[0]
		var inward: Vector3 = frame[1]
		# 笔压：刀刃所在的笔头最粗，往尾巴逐渐变细，只在最尖端收锋。
		# （以前是两头细中间粗，整圈旋斩的“中间”正好落在武将身后、离镜头最近，看起来像往后斩。）
		var pressure := pow(smoothstep(0.0, 0.82, t), 0.75) * (1.0 - 0.8 * smoothstep(0.94, 1.0, t))
		pressure = maxf(pressure, 0.06)
		var dry_age := smoothstep(draw * 0.4, life, age)
		var row := PackedVector3Array()
		var cols: Array = []
		var glows: Array = []
		for j in BRUSH_F.size():
			var f := float(BRUSH_F[j])
			row.append(outer + inward * float(s.width) * pressure * (1.0 - f))
			var h := float(BRUSH_HEAT[j])
			var color: Color = INK if h < 0.0 else _heat(h + cool)
			var dry := smoothstep(cuts[j] * (0.4 + dry_age), cuts[j] * (0.4 + dry_age) + 0.16, t)
			var a := float(BRUSH_ALPHA[j]) * fade * dry
			cols.append(Color(color, a))
			glows.append(float(BRUSH_GLOW[j]) * (1.0 - cool * 1.6))
		if i > 0:
			for j in BRUSH_F.size() - 1:
				_quad(previous[j], previous[j + 1], prev_cols[j], prev_glow[j], row[j], row[j + 1], cols[j], glows[j],
					false, prev_cols[j + 1], prev_glow[j + 1], cols[j + 1], glows[j + 1])
		previous = row
		prev_cols = cols
		prev_glow = glows


func _stroke_frame(s: Dictionary, arc: float) -> Array:
	var at: Vector3 = s.at
	var forward: Vector3 = s.forward
	var across := Vector3.UP.cross(forward)
	var side := float(s.side)
	var radius := float(s.radius)
	match StringName(s.pose):
		&"cleave", &"rise":
			var center := at + Vector3.UP * 0.62 - across * 0.45 * side
			var pitch := lerpf(1.95, -0.32, arc) if s.pose == &"cleave" else lerpf(-0.45, 1.75, arc)
			var tilt := (Vector3.UP - across * 0.9 * side).normalized()
			var radial := (forward * cos(pitch) + tilt * sin(pitch)).normalized()
			return [center + radial * radius, -radial]
		&"thrust":
			var start := at + Vector3.UP * float(s.height) + forward * 0.35
			var point := start + forward * (radius - 0.35) * arc
			return [point + across * float(s.width) * 0.5 * side, -across * side]
		_:
			var sweep := float(s.sweep)
			var angle := (arc - 0.5) * sweep * side
			if sweep >= TAU:
				angle = (arc - 1.0) * sweep * side
			var radial := forward.rotated(Vector3.UP, angle)
			var center := at + Vector3.UP * (float(s.height) + 0.1 * sin(arc * PI * 2.0))
			return [center + radial * radius, -radial]


func _tri(a: Vector3, ca: Color, ga: float, b: Vector3, cb: Color, gb: float, c: Vector3, cc: Color, gc: float) -> void:
	_vertex(a, ca, ga)
	_vertex(b, cb, gb)
	_vertex(c, cc, gc)


## 四边形：a0-a1 为一边，b0-b1 为对边。默认 a0/b0 同色、a1/b1 同色（横截面方向渐变）；
## 也可以分别给四个角的颜色。
func _quad(a0: Vector3, a1: Vector3, c0: Color, g0: float, b0: Vector3, b1: Vector3, c1: Color, g1: float,
		along: bool = false, c2: Variant = null, g2: Variant = null, c3: Variant = null, g3: Variant = null) -> void:
	var ca0: Color
	var ca1: Color
	var cb0: Color
	var cb1: Color
	var ga0: float
	var ga1: float
	var gb0: float
	var gb1: float
	if c2 != null:
		ca0 = c0; ga0 = g0; ca1 = c2; ga1 = g2; cb0 = c1; gb0 = g1; cb1 = c3; gb1 = g3
	elif along:
		ca0 = c0; ga0 = g0; ca1 = c1; ga1 = g1; cb0 = c0; gb0 = g0; cb1 = c1; gb1 = g1
	else:
		ca0 = c0; ga0 = g0; ca1 = c0; ga1 = g0; cb0 = c1; gb0 = g1; cb1 = c1; gb1 = g1
	_vertex(a0, ca0, ga0)
	_vertex(a1, ca1, ga1)
	_vertex(b0, cb0, gb0)
	_vertex(a1, ca1, ga1)
	_vertex(b1, cb1, gb1)
	_vertex(b0, cb0, gb0)


func _vertex(at: Vector3, tint: Color, glow: float) -> void:
	geometry.surface_set_uv(Vector2(maxf(glow, 0.0), 0.0))
	geometry.surface_set_color(tint.srgb_to_linear())
	geometry.surface_add_vertex(at)
