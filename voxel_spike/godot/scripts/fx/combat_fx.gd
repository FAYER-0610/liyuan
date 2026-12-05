extends Node3D
## 砾垣 · 战斗特效（Claude 设计）
## 像素硬边风格。只看通用数据，不认兵种：
##   · 投射物（所有 group "projectiles" 里的投射物系统）：按种类数据 PROJECTILES[kind].fx 画
##       飞行拖尾（象牙白亮芯 + 深色描边）；命中 → 碎屑；被盾挡 → 火星；被侧挂偏折 → 苍蓝斜弹光屑；落地 → 插箭 + 尘点（fx.stick）；
##       飞满射程还在半空 → 箭失力翻落、躺地后沉没
##   · 抛射箭（有重力、有落点）：落下前在落点先显出一枚小阴影，越接近落地越深——箭雨的“预兆”
##   · 状态（unit.statuses）：pinned 脚下钉纹圈；slowed 身后拖曳短纹；charge_clearance 两侧疾风滑痕
##   · 动作：单位 kneel_weight 从 0 起来时膝前扬一小团尘

const Unit = preload("res://scripts/unit.gd")
const UnitData = preload("res://scripts/data/units.gd")
const Projectiles = preload("res://scripts/systems/projectiles.gd")
const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const InkCanvas = preload("res://scripts/fx/ink_canvas.gd")

const INK := Color("#1b120e")
const BLUE := Color("#3f78d6")
const BLUE_DEEP := Color("#24467f")
const BLUE_HI := Color("#a9c8ff")
const IVORY := Color("#f4ecd6")
const STEEL := Color("#c3cad4")
const SPARK_HOT := Color("#fff1c2")
const SPARK_WARM := Color("#ffae42")
const SPARK_COOL := Color("#b8471a")
const DUST := [Color("#b49a70"), Color("#a08660"), Color("#c6ae86"), Color("#8f7856")]
const MARK_Y := 0.03
const CUBES := 900
const BOLTS := 256
const STUCK_LIFE := 3.0
const SINK_TIME := 0.45
const FLAME_RED := Color("#A62216")
const FLAME_ORANGE := Color("#EB5E1B")
const FLAME_YELLOW := Color("#FFBE2E")
const FLAME_WHITE := Color("#FFF3B8")
const SMOKE_DARK := Color("#5E5A57")
const SMOKE_LIGHT := Color("#8F8B85")

var melee_marks: Dictionary = {}
var melee_mark_sizes: Dictionary = {}
var melee_seen_seq := 0
var melee_batches := 0
var melee_event_overflow := 0
var melee_active_marks := 0
var melee_active_peak := 0

var host: Node3D
var canvas := InkCanvas.new()
var bolts := MultiMesh.new()
var dropped: Array[Dictionary] = []
var seen_hits := {}
var seen_expires := {}
var kneeling := {}
var seen_effects := {}
var fire_sparks_left := 120
var ember_expiries: Array[float] = []
var ember_tick := 0
var overlay_draw_count := 0
var fear_overlay_draw_count := 0
var fuse_overlay_draw_count := 0
var mark_extents_px: Dictionary = {}
var measure_marks := false
var _overlay_was_active := false
var _frightened: Dictionary = {}
var _fuse_drop_at: Dictionary = {}
var _rings: Array[Dictionary] = []
var _overlay: Control
var _pending_shot_fx: Dictionary = {}
var _shot_marks: Array[Dictionary] = []
var _draw_systems: Array[Node] = []
var _draw_pending := false
var _smolder_due: Dictionary = {}
var _burn_order: Dictionary = {}
var shot_fx_cubes := 0
var shot_fx_break_slots := 0
var shot_fx_high_water := 0
var shot_fx_pool_full := 0
var measure_shot_fx := false
var shot_fx_usecs := 0
var shot_mark_draw_usecs := 0
const DETONATE_EDGE := Color("#5C0E12")
const DETONATE_CORE := Color("#FFF9D6")
const DETONATE_YELLOW := Color("#FFE14D")
const DETONATE_ARC := Color("#FFE64D")
const FEAR_EDGE := Color("#1F1815")
const LOCK_EDGE := Color("#24080A")
const LOCK_CORNER_HALF := 0.82
const LOCK_CORNER_LEG := 0.48
const LOCK_CORNER_STROKES := Vector3(7, 4, 2)
const LOCK_DIAMOND_RADIUS := 0.30
const LOCK_DIAMOND_HEIGHT := 2.15
const LOCK_DIAMOND_STROKES := Vector3(6, 3, 1)
const RECEIVER_DIAMOND_HEIGHT := 0.18
const BURN_RING_RADIUS := 0.56
const BURN_RING_OUTLINE := 0.22
const BURN_RING_CORE := 0.12
const BURN_RING_TILT_DEG := 29.0
const BURN_EMBER_SIZE := 0.105
const BURN_EDGE := Color("#1F1815")
const SHOT_STAR_EDGE := Color("#0D1117")
const SHOT_STAR_BODY := Color("#FFE45C")
const SHOT_STAR_LIFE := 0.12
const SHOT_STAR_LAYERS := [Vector2(0.46, 0.075), Vector2(0.40, 0.050), Vector2(0.26, 0.026)]
const SHOT_STAR_COLORS := [SHOT_STAR_EDGE, SHOT_STAR_BODY, Color.WHITE]
const SHOT_STAR_LIGHT := [0.0, 4.6, 5.5]
const SHOT_RING_EDGE := Color("#0B1626")
const SHOT_RING := Color("#7CE8FF")
const SHOT_RING_WIDTHS := [0.12, 0.085, 0.03]
const SHOT_RING_LIFE := 0.30
const SHOT_RING_SPAN := TAU / 8.0 * 0.84
const SHOT_CUBE_LIMIT := 48
const SHOT_BREAK_SLOTS := 6
const SHIELD_FRAGMENTS := [Color("#5D6B7D"), Color("#C8DCF2"), Color("#6E4A2E"), SHOT_RING]
const BURN_RING_HOT := Color("#FF5E1A")
const TAR_BASE := Color("#2A1E18")


func _ready() -> void:
	canvas.setup(CUBES, 731002, 2)
	add_child(canvas)
	bolts.transform_format = MultiMesh.TRANSFORM_3D
	bolts.mesh = Projectiles.bolt_mesh()
	bolts.instance_count = BOLTS
	bolts.visible_instance_count = 0
	bolts.custom_aabb = AABB(Vector3(-60.0, -2.0, -60.0), Vector3(120.0, 8.0, 120.0))
	var display := MultiMeshInstance3D.new()
	display.multimesh = bolts
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(display)
	_overlay = host.hud.fx_overlay
	_overlay.draw.connect(_draw_overlay)


func _process(_delta: float) -> void:
	if _draw_pending:
		_draw_pending = false
		_draw(_draw_systems)
	var active: bool = host.ground_target.shape == &"unit_lock" and host.ground_target.active
	active = active or not _frightened.is_empty() or not _rings.is_empty() or not _fuse_drop_at.is_empty()
	if host.melee_feedback_enabled:
		active = _present_melee() or active
	if active or _overlay_was_active:
		_overlay.queue_redraw()
	_overlay_was_active = active


func step(delta: float) -> void:
	if host == null:
		return
	fire_sparks_left = 120
	shot_fx_cubes = 0
	shot_fx_break_slots = 0
	var systems := get_tree().get_nodes_in_group(&"projectiles")
	for system: Projectiles in systems:
		_watch_events(system)
	var shot_start := Time.get_ticks_usec() if measure_shot_fx else 0
	_emit_shot_feedback()
	_watch_units()
	_emit_smolder()
	if measure_shot_fx:
		shot_fx_usecs = Time.get_ticks_usec() - shot_start
	for unit: Unit in _frightened.keys():
		if not is_instance_valid(unit) or unit.health <= 0 or not unit.statuses.has(&"frightened"):
			_frightened.erase(unit)
	while not _rings.is_empty() and float(host.clock) - float(_rings[0].time) > 0.37:
		_rings.pop_front()
	for unit: Unit in _fuse_drop_at.keys():
		if not is_instance_valid(unit) or unit.health <= 0 or not unit.statuses.has(&"fuse_primed"):
			_fuse_drop_at.erase(unit)
	_step_dropped(delta)
	_check_shot_pool()
	canvas.advance(delta)
	for i in range(_shot_marks.size() - 1, -1, -1):
		var mark: Dictionary = _shot_marks[i]
		if canvas.now - float(mark.time) >= (SHOT_RING_LIFE if mark.broken else SHOT_STAR_LIFE):
			_shot_marks.remove_at(i)
	for system: Projectiles in systems:
		if system.has_flying():
			_advance_embers()
			break
	_draw_systems = systems
	_draw_pending = true


# ---------------------------------------------------------------- 事件

func _watch_events(system: Projectiles) -> void:
	var key := system.get_instance_id()
	var fresh := mini(system.hit_total - int(seen_hits.get(key, 0)), system.hit_events.size())
	seen_hits[key] = system.hit_total
	for i in range(system.hit_events.size() - fresh, system.hit_events.size()):
		var event: Dictionary = system.hit_events[i]
		var feedback: StringName = event.get("block_reaction", &"")
		if feedback != &"":
			var unit: Unit = event.target
			if not _smolder_due.has(unit) and unit.statuses.param(Unit.SHOT_RECOVERY, &"fx_style", &"") == &"smolder":
				_smolder_due[unit] = canvas.now
			var previous: Dictionary = _pending_shot_fx.get(unit, {})
			if previous.is_empty() or previous.block_reaction != &"break":
				_pending_shot_fx[unit] = event
			continue
		var fx := _fx(event.kind)
		if fx.get("style") == &"ignition_bolt" and event.blocked:
			_block_sparks(event)
			var at: Vector3 = event.position
			for side: float in [-1.0, 1.0]:
				canvas.cube(at, Vector3(side, 1.8, 0.5), 0.085, 0.25, DETONATE_YELLOW, DETONATE_EDGE)
		elif _incendiary(fx):
			_fire_impact(event)
		elif event.blocked:
			_block_sparks(event)
		elif event.get("deflected", false):
			_deflect_glint(event)
		else:
			_ink_splash(event)
	fresh = mini(system.expire_total - int(seen_expires.get(key, 0)), system.expire_events.size())
	seen_expires[key] = system.expire_total
	for i in range(system.expire_events.size() - fresh, system.expire_events.size()):
		var event: Dictionary = system.expire_events[i]
		var fx := _fx(event.kind)
		if _incendiary(fx):
			if event.reason == &"ground":
				_fire_ground(event, fx, i)
			continue
		if event.get("reason") == &"ground":
			if fx.get("stick", false):
				_stick(event.position, event.velocity)
			_dust(event.position, 2, 0.6)
		else:
			_drop(event.position, event.velocity)
	fresh = mini(system.impact_effect_total - int(seen_effects.get(key, 0)), system.impact_effect_events.size())
	seen_effects[key] = system.impact_effect_total
	for i in range(system.impact_effect_events.size() - fresh, system.impact_effect_events.size()):
		var event: Dictionary = system.impact_effect_events[i]
		if event.effect == &"chain_burst":
			if event.get("fx_style") == &"detonate":
				_rings.append(event)
			var at: Vector3 = event.position
			_fire_particles(at + Vector3.UP * 0.15, 16, 3.3, 0.09)
			_fire_particles(at + Vector3.UP * 0.37, 4, 1.7, 0.13)


func _emit_shot_feedback() -> void:
	if _pending_shot_fx.is_empty():
		return
	for event: Dictionary in _pending_shot_fx.values():
		if event.block_reaction == &"break" and shot_fx_break_slots < SHOT_BREAK_SLOTS:
			shot_fx_break_slots += 1
			_shot_guard_break(event)
	for event: Dictionary in _pending_shot_fx.values():
		if event.block_reaction != &"break":
			_shot_block_hit(event)
	_pending_shot_fx.clear()


func _shot_face(unit: Unit, direction: Vector3) -> Vector3:
	var shield_center := unit.position + Vector3.UP * 0.67 + unit.basis.z * 0.18
	if unit.shield and unit.shield.visible:
		var mesh := unit.shield as MeshInstance3D
		if mesh:
			shield_center = mesh.to_global(mesh.get_aabb().get_center())
	return shield_center - _flat(direction) * 0.12


func _shot_block_hit(event: Dictionary) -> void:
	var dir := _flat(event.velocity)
	var at := _shot_face(event.target, dir)
	_shot_marks.append({"at": at, "time": canvas.now, "id": event.hit_id, "broken": false})
	_shot_scatter(at, -dir, 6, 45.0, Vector2(0.04, 0.06), Vector2(2.4, 4.4),
		Vector2(0.18, 0.28), [Color.WHITE], SHOT_STAR_BODY)
	_shot_warm_sparks(event, at, -dir)


func _shot_guard_break(event: Dictionary) -> void:
	var dir := _flat(event.velocity)
	var at := _shot_face(event.target, dir)
	_shot_marks.append({"at": at, "time": canvas.now, "id": event.hit_id, "broken": true})
	_shot_scatter(at, -dir, 8, 75.0, Vector2(0.10, 0.14), Vector2(2.6, 4.8),
		Vector2(0.55, 0.75), SHIELD_FRAGMENTS, Color("#5D6B7D"))
	_shot_scatter(at, -dir, 12, 75.0, Vector2(0.05, 0.07), Vector2(2.6, 4.8),
		Vector2(0.24, 0.36), [Color.WHITE], Color("#FF9B26"))
	_shot_warm_sparks(event, at, -dir)


func _shot_warm_sparks(event: Dictionary, at: Vector3, forward: Vector3) -> void:
	var fx := _fx(event.kind)
	if _incendiary(fx):
		_shot_scatter(at, forward, 2, 45.0, Vector2(0.045, 0.045), Vector2(2.4, 3.6),
			Vector2(0.18, 0.24), [FLAME_YELLOW], FLAME_ORANGE)


func _shot_scatter(at: Vector3, forward: Vector3, count: int, arc: float, sizes: Vector2,
		speeds: Vector2, lives: Vector2, colors: Array, cold: Color) -> void:
	var random := canvas.random
	for i in count:
		if shot_fx_cubes >= SHOT_CUBE_LIMIT:
			break
		var heading := forward.rotated(Vector3.UP, deg_to_rad(random.randf_range(-arc, arc)))
		var velocity := (heading + Vector3.UP * random.randf_range(0.4, 1.2)).normalized() \
			* random.randf_range(speeds.x, speeds.y)
		_shot_cube(at, velocity, random.randf_range(sizes.x, sizes.y), random.randf_range(lives.x, lives.y),
			colors[i % colors.size()], cold, 7.0, 1.2)


func _shot_cube(at: Vector3, velocity: Vector3, size: float, life: float, hot: Color,
		cold: Color, gravity: float, drag: float) -> void:
	if shot_fx_cubes >= SHOT_CUBE_LIMIT:
		return
	if canvas.particles.size() >= canvas.capacity:
		shot_fx_pool_full += 1
		return
	canvas.cube(at, velocity, size, life, hot, cold, gravity, drag)
	shot_fx_cubes += 1
	shot_fx_high_water = maxi(shot_fx_high_water, canvas.particles.size())


func _draw_shot_marks(camera: Camera3D) -> void:
	if _shot_marks.is_empty():
		return
	var axes := camera.global_basis
	for mark: Dictionary in _shot_marks:
		var age := canvas.now - float(mark.time)
		var at: Vector3 = mark.at
		if mark.broken:
			var radius := _shot_break_radius(age)
			var alpha := 1.0 - floorf(clampf(age / SHOT_RING_LIFE, 0.0, 1.0) * 5.0) / 5.0
			var tints := [Color(SHOT_RING_EDGE, alpha).srgb_to_linear(),
				Color(SHOT_RING, alpha).srgb_to_linear(), Color(1.0, 1.0, 1.0, alpha)]
			for segment in 8:
				for layer in 3:
					_shot_arc_piece(axes, at, _shot_ring_piece(segment, layer, radius), layer, tints[layer])
			if age <= 0.05:
				_shot_quad(axes, at, Vector2(0.09, 0.09), Color.WHITE, 0.008)
		else:
			var scale := _shot_star_scale(age)
			for layer in 3:
				var size: Vector2 = SHOT_STAR_LAYERS[layer] * scale
				var tint: Color = SHOT_STAR_COLORS[layer]
				var light: float = SHOT_STAR_LIGHT[layer]
				_shot_quad(axes, at, size, tint, 0.002 * layer, light)
				_shot_quad(axes, at, Vector2(size.y, size.x), tint, 0.002 * layer + 0.001, light)
			_shot_quad(axes, at, Vector2(0.045, 0.045) * scale, Color.WHITE, 0.008, SHOT_STAR_LIGHT[2])


func _shot_quad(axes: Basis, at: Vector3, size: Vector2, color: Color, lift: float, light := 0.0) -> void:
	var x := axes.x * size.x
	var y := axes.y * size.y
	var c := at + axes.z * lift
	canvas.quad(c - x - y, c - x + y, color, light, c + x - y, c + x + y, color, light)


static func _shot_ring_piece(segment: int, layer: int, radius: float) -> PackedVector2Array:
	var width: float = SHOT_RING_WIDTHS[layer]
	var inset := (SHOT_RING_WIDTHS[0] - width) * 0.5
	var start := segment * TAU / 8.0
	var a := Vector2.from_angle(start)
	var b := Vector2.from_angle(start + SHOT_RING_SPAN)
	var from := a.lerp(b, 0.20 * layer)
	var to := b.lerp(a, 0.20 * layer)
	return PackedVector2Array([from * (radius - inset), from * (radius - inset - width),
		to * (radius - inset), to * (radius - inset - width)])


func _shot_arc_piece(axes: Basis, at: Vector3, piece: PackedVector2Array, layer: int, color: Color) -> void:
	var c := at + axes.z * (0.002 * layer)
	canvas.quad_lin(c + _shot_world(axes, piece[0]), c + _shot_world(axes, piece[1]), color, Vector2.ZERO,
		c + _shot_world(axes, piece[2]), c + _shot_world(axes, piece[3]), color, Vector2.ZERO)


static func _shot_world(axes: Basis, p: Vector2) -> Vector3:
	return axes.x * p.x + axes.y * p.y


static func _shot_break_radius(age: float) -> float:
	return lerpf(0.28, 0.60, 1.0 - pow(1.0 - clampf(age / SHOT_RING_LIFE, 0.0, 1.0), 3.0))


static func _shot_star_scale(age: float) -> float:
	if age <= 0.05 + 0.000001:
		return 1.0
	return 0.85 if age < 0.085 else 0.70


func shot_mark_geometry(event: Dictionary) -> Dictionary:
	for mark: Dictionary in _shot_marks:
		if int(mark.id) == int(event.hit_id) and (mark.at as Vector3).distance_to(event.target.position) <= 2.0:
			return {"at": mark.at, "broken": mark.broken, "age": canvas.now - float(mark.time)}
	return {}


static func shot_mark_extents(camera: Camera3D, at: Vector3, broken: bool, age: float) -> Dictionary:
	var axes := camera.global_basis
	var bounds := Rect2(camera.unproject_position(at), Vector2.ZERO)
	if broken:
		var radius := _shot_break_radius(age)
		for segment in 8:
			for vertex: Vector2 in _shot_ring_piece(segment, 0, radius):
				bounds = bounds.expand(camera.unproject_position(at + _shot_world(axes, vertex)))
	else:
		var size: Vector2 = SHOT_STAR_LAYERS[0] * _shot_star_scale(age)
		for arm: Vector2 in [size, Vector2(size.y, size.x)]:
			for x: float in [-1.0, 1.0]:
				for y: float in [-1.0, 1.0]:
					var vertex := Vector2(x * arm.x, y * arm.y)
					bounds = bounds.expand(camera.unproject_position(at + _shot_world(axes, vertex)))
	return {"pixels": maxf(bounds.size.x, bounds.size.y), "bounds_px": bounds.size,
		"depth_m": (camera.global_position - at).dot(axes.z)}


static func shot_mark_contrast(camera: Camera3D, image: Image, at: Vector3, broken: bool, age: float) -> Dictionary:
	var axes := camera.global_basis
	var scale := _shot_star_scale(age)
	var sample_rect := Rect2(Vector2(2, 2), Vector2(image.get_size() - Vector2i(4, 4)))
	var rank := 0.0
	var best: Dictionary = {}
	for segment in (8 if broken else 4):
		for end in (2 if broken else 1):
			var body: Vector2
			var edge: Vector2
			var outline_end: Vector2
			if broken:
				var radius := _shot_break_radius(age)
				var edge_quad := _shot_ring_piece(segment, 0, radius)
				var body_quad := _shot_ring_piece(segment, 1, radius)
				var outer_a := (edge_quad[2 * end] + edge_quad[2 * end + 1]) * 0.5
				var outer_b := (edge_quad[2 * (1 - end)] + edge_quad[2 * (1 - end) + 1]) * 0.5
				var inner_a := (body_quad[2 * end] + body_quad[2 * end + 1]) * 0.5
				var inner_b := (body_quad[2 * (1 - end)] + body_quad[2 * (1 - end) + 1]) * 0.5
				outline_end = outer_a
				edge = outer_a.lerp(outer_b, 0.09)
				body = inner_a.lerp(inner_b, 0.24)
			else:
				var spoke := Vector2.from_angle(segment * TAU / 4.0) * scale
				body = spoke * 0.32
				edge = spoke * 0.43
				outline_end = spoke * SHOT_STAR_LAYERS[0].x
			var at_body := camera.unproject_position(at + _shot_world(axes, body))
			var at_edge := camera.unproject_position(at + _shot_world(axes, edge))
			var tip := camera.unproject_position(at + _shot_world(axes, outline_end))
			var at_back := tip + (tip - at_body).normalized() * 2.0
			if not sample_rect.has_point(at_body) or not sample_rect.has_point(at_edge) or not sample_rect.has_point(at_back):
				continue
			var body_rgb := _shot_rgb_median(image, Vector2i(at_body.round()))
			var edge_rgb := _shot_rgb_median(image, Vector2i(at_edge.round()))
			var back_rgb := _shot_rgb_median(image, Vector2i(at_back.round()))
			var body_luma := _shot_luma(body_rgb)
			var edge_contrast := (body_luma + 0.05) / (_shot_luma(edge_rgb) + 0.05)
			var back_contrast := (body_luma + 0.05) / (_shot_luma(back_rgb) + 0.05)
			var score := minf(edge_contrast / 3.0, back_contrast / 2.0)
			if score > rank:
				rank = score
				best = {"body_xy": [roundi(at_body.x), roundi(at_body.y)],
					"edge_xy": [roundi(at_edge.x), roundi(at_edge.y)], "background_xy": [roundi(at_back.x), roundi(at_back.y)],
					"body_rgb": body_rgb.to_html(false), "edge_rgb": edge_rgb.to_html(false),
					"background_rgb": back_rgb.to_html(false), "body_over_edge": edge_contrast,
					"body_over_background": back_contrast, "passed": score >= 1.0}
	return best


static func _shot_rgb_median(image: Image, at: Vector2i) -> Color:
	var red: Array[float] = []
	var green: Array[float] = []
	var blue: Array[float] = []
	for y in range(at.y - 1, at.y + 2):
		for x in range(at.x - 1, at.x + 2):
			var pixel := image.get_pixel(x, y)
			red.append(pixel.r)
			green.append(pixel.g)
			blue.append(pixel.b)
	red.sort()
	green.sort()
	blue.sort()
	return Color(red[4], green[4], blue[4])


static func _shot_luma(color: Color) -> float:
	var linear := color.srgb_to_linear()
	return 0.2126 * linear.r + 0.7152 * linear.g + 0.0722 * linear.b


func shot_mark_diameter(camera: Camera3D, at: Vector3, radius: float) -> float:
	var axis := camera.global_basis.x * radius
	return camera.unproject_position(at - axis).distance_to(camera.unproject_position(at + axis))

## 命中：几枚方块从中箭处顺着箭势溅出，夹两粒象牙白碎屑。
func _ink_splash(event: Dictionary) -> void:
	var at: Vector3 = event.position
	var dir := _dir(event.velocity)
	for i in 4:
		var spray := (dir * canvas.random.randf_range(1.2, 2.4) + Vector3(canvas.random.randf_range(-1.2, 1.2),
			canvas.random.randf_range(0.6, 1.8), canvas.random.randf_range(-1.2, 1.2)))
		canvas.cube(at, spray, canvas.random.randf_range(0.05, 0.085), canvas.random.randf_range(0.35, 0.55),
			INK, BLUE_DEEP, 8.0, 2.0)
	for i in 2:
		canvas.cube(at, -dir * 1.4 + Vector3.UP * canvas.random.randf_range(1.0, 2.0), 0.035, 0.3, IVORY, STEEL,
			9.0, 1.5, 0.8)


## 挡箭：盾面火星往回弹，外加一粒钢屑。
func _block_sparks(event: Dictionary) -> void:
	var at: Vector3 = event.position
	var dir := _dir(event.velocity)
	for i in 7:
		var bounce := -dir * canvas.random.randf_range(2.0, 4.2) + Vector3(canvas.random.randf_range(-1.8, 1.8),
			canvas.random.randf_range(0.8, 2.6), canvas.random.randf_range(-1.8, 1.8))
		canvas.cube(at, bounce, canvas.random.randf_range(0.028, 0.045), canvas.random.randf_range(0.2, 0.34),
			SPARK_HOT, SPARK_COOL, 7.0, 2.4, 2.2, 3.2)
	canvas.cube(at, -dir * 1.2 + Vector3.UP * 1.6, 0.05, 0.4, STEEL, INK, 9.0, 1.0)


## 侧挂偏折（如挂鞍潜驰减伤侧）：苍蓝+象牙白切向滑飞流光屑，区别于盾牌正面硬挡的炽黄火星。
func _deflect_glint(event: Dictionary) -> void:
	var at: Vector3 = event.position
	var dir := _dir(event.velocity)
	var side := Vector3.UP.cross(_flat(dir))
	var glance := (dir * 0.45 + side * (1.0 if canvas.random.randf() > 0.5 else -1.0) * 0.75 + Vector3.UP * 0.65).normalized()
	for i in 5:
		var scatter := (glance * canvas.random.randf_range(2.4, 4.4)
			+ Vector3(canvas.random.randf_range(-0.9, 0.9), canvas.random.randf_range(0.3, 1.4), canvas.random.randf_range(-0.9, 0.9)))
		canvas.cube(at, scatter, canvas.random.randf_range(0.026, 0.044), canvas.random.randf_range(0.22, 0.36),
			IVORY, BLUE_HI, 4.5, 2.0, 1.8, 3.4)
	canvas.cube(at, glance * 2.2 + Vector3.UP * 0.8, 0.045, 0.28, BLUE_HI, BLUE_DEEP, 6.0, 1.8, 0.9, 2.4)


func _dust(at: Vector3, count: int, scale: float) -> void:
	for i in count:
		var dust: Color = DUST[canvas.random.randi() % DUST.size()]
		canvas.cube(Vector3(at.x, 0.06, at.z), Vector3(canvas.random.randf_range(-0.5, 0.5), canvas.random.randf_range(0.3, 0.8),
			canvas.random.randf_range(-0.5, 0.5)), canvas.random.randf_range(0.09, 0.14) * scale, 0.55, dust, DUST[3],
			0.6, 2.2, 0.0, 1.0, true)


# ---------------------------------------------------------------- 插箭 / 落箭

## 落地的箭斜插在地上：箭头埋进土里 0.12 m，停一会儿再慢慢沉下去。
func _stick(at: Vector3, velocity: Vector3) -> void:
	var dir := _dir(velocity)
	if dir.y > -0.2:
		dir = (dir + Vector3.DOWN * 0.4).normalized()
	_add_bolt({"at": Vector3(at.x, 0.0, at.z), "dir": dir, "velocity": Vector3.ZERO, "born": canvas.now,
		"rest": canvas.now, "falling": false, "bury": 0.12})


## 飞满射程还在半空：失力往下翻落，落地后平躺。
func _drop(at: Vector3, velocity: Vector3) -> void:
	if at.y <= 0.08:
		_stick(at, velocity)
		return
	_add_bolt({"at": at, "dir": _dir(velocity), "velocity": velocity * 0.3, "born": canvas.now,
		"rest": INF, "falling": true, "bury": 0.0})


func _add_bolt(bolt: Dictionary) -> void:
	if dropped.size() >= BOLTS:
		dropped.remove_at(0)
	dropped.append(bolt)


func _step_dropped(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for bolt in dropped:
		if bolt.falling:
			var v: Vector3 = bolt.velocity + Vector3.DOWN * 14.0 * delta
			bolt.velocity = v
			bolt.at = Vector3(bolt.at) + v * delta
			# 箭头慢慢往下翻
			bolt.dir = (Vector3(bolt.dir) + Vector3.DOWN * 2.2 * delta).normalized()
			if Vector3(bolt.at).y <= 0.03:
				bolt.at = Vector3(Vector3(bolt.at).x, 0.03, Vector3(bolt.at).z)
				bolt.dir = _flat(bolt.dir)
				bolt.falling = false
				bolt.rest = canvas.now
				_dust(bolt.at, 1, 0.5)
		if bolt.falling or canvas.now - float(bolt.rest) < STUCK_LIFE + SINK_TIME:
			keep.append(bolt)
	dropped = keep


func _draw_bolts() -> void:
	var count := 0
	for bolt in dropped:
		var dir: Vector3 = bolt.dir
		var basis := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT, true)
		var sink := 0.0
		if not bolt.falling:
			sink = smoothstep(STUCK_LIFE, STUCK_LIFE + SINK_TIME, canvas.now - float(bolt.rest))
		# 网格原点在箭头后 0.25 m；插地的箭沿箭身往土里推 bury，结束时整支沉下去
		var head: Vector3 = Vector3(bolt.at) + dir * float(bolt.bury) + Vector3.DOWN * 0.5 * sink
		bolts.set_instance_transform(count, Transform3D(basis, head - basis.z * 0.25))
		count += 1
		if count >= BOLTS:
			break
	bolts.visible_instance_count = count


# ---------------------------------------------------------------- 单位状态

func _watch_units() -> void:
	for unit: Unit in host.units:
		if not is_instance_valid(unit):
			continue
		var down := unit.health > 0 and unit.kneel_weight > 0.25
		if down and not kneeling.get(unit, false):
			var front := unit.basis.z.slide(Vector3.UP).normalized()
			_dust(unit.position + front * 0.25, 2, 0.8)
		kneeling[unit] = down


func _emit_smolder() -> void:
	if _smolder_due.is_empty():
		return
	for unit: Unit in _smolder_due.keys():
		if canvas.now + 0.000001 < float(_smolder_due[unit]):
			continue
		if not is_instance_valid(unit) or unit.health <= 0 \
				or unit.statuses.param(Unit.SHOT_RECOVERY, &"fx_style", &"") != &"smolder":
			_smolder_due.erase(unit)
			continue
		_shot_cube(_shot_face(unit, -unit.basis.z), unit.basis.z * 0.28 + Vector3.UP * 0.62,
			0.065, 0.55, Color("#FF9B26"), TAR_BASE, 0.0, 0.6)
		_smolder_due[unit] = canvas.now + 0.35


func _draw_status(unit: Unit) -> void:
	if unit.health <= 0:
		return
	var statuses = unit.statuses
	if statuses.has(&"pinned"):
		_mark_pinned(unit, statuses.until(&"pinned") - statuses.clock)
	if statuses.has(&"slowed"):
		_mark_slowed(unit, statuses.until(&"slowed") - statuses.clock)
	if statuses.has(&"burning"):
		_mark_burning(unit)
	if statuses.has(&"fuse_primed"):
		_mark_fuse(unit)
	if statuses.has(&"frightened"):
		_mark_frightened(unit)
	if statuses.has(&"charge_clearance"):
		_mark_clearance(unit, statuses.until(&"charge_clearance") - statuses.clock)


## 钉足：脚下一圈暗环，四枚钉纹朝里钉住；快结束时淡出。
func _mark_pinned(unit: Unit, left: float) -> void:
	var alpha := clampf(left / 0.35, 0.0, 1.0)
	var c := Vector3(unit.position.x, MARK_Y, unit.position.z)
	var pulse := 0.5 + 0.5 * sin(canvas.now * 6.0 + unit.position.x)
	canvas.ring(c, 0.46, 0.13, Color(INK, 0.75 * alpha), 0.0, 20)
	canvas.ring(c + Vector3.UP * 0.001, 0.46, 0.06, Color(BLUE, 0.85 * alpha), 0.2 + 0.3 * pulse, 20)
	for k in 4:
		var dir := Vector3(sin(k * PI * 0.5 + PI * 0.25), 0.0, cos(k * PI * 0.5 + PI * 0.25))
		canvas.brush(c + dir * 0.62, c + dir * 0.34, 0.14, 0.04, Color(INK, 0.8 * alpha), 0.0)
		canvas.brush(c + dir * 0.6 + Vector3.UP * 0.001, c + dir * 0.36 + Vector3.UP * 0.001, 0.07, 0.02,
			Color(IVORY, 0.9 * alpha), 0.5)


## 减速：身后三道短拖纹，像脚下拖着泥。
func _mark_slowed(unit: Unit, left: float) -> void:
	var alpha := clampf(left / 0.3, 0.0, 1.0) * 0.6
	var back := -unit.basis.z.slide(Vector3.UP).normalized()
	var side := Vector3.UP.cross(back)
	var c := Vector3(unit.position.x, MARK_Y, unit.position.z)
	for k: float in [-1.0, 0.0, 1.0]:
		var from := c + side * 0.16 * k + back * 0.3
		canvas.brush(from, from + back * (0.32 - 0.08 * absf(k)), 0.07, 0.02, Color(INK, alpha), 0.0)


## 免粘滞脱出：两侧贴地双道青蓝疾风滑痕，提示可顺滑穿出人堆。
func _mark_clearance(unit: Unit, left: float) -> void:
	var alpha := clampf(left / 0.35, 0.0, 1.0) * 0.85
	var forward := _flat(unit.basis.z)
	var side := Vector3.UP.cross(forward)
	var c := Vector3(unit.position.x, MARK_Y + 0.002, unit.position.z)
	for s: float in [-1.0, 1.0]:
		var head := c + side * (0.44 * s) + forward * 0.25
		var tail := c + side * (0.50 * s) - forward * 0.95
		canvas.brush(head, tail, 0.09, 0.02, Color(BLUE_HI, alpha), 0.55)
		canvas.brush(head - Vector3.UP * 0.001, tail - Vector3.UP * 0.001, 0.14, 0.04, Color(INK, 0.45 * alpha), 0.0)


# ---------------------------------------------------------------- 绘制

func _draw(systems: Array) -> void:
	_draw_bolts()
	var has_status := false
	for unit: Unit in host.units:
		if is_instance_valid(unit) and unit.health > 0 and (unit.statuses.has(&"pinned") or unit.statuses.has(&"slowed") or unit.statuses.has(&"charge_clearance") or unit.statuses.has(&"burning") or unit.statuses.has(&"frightened") or unit.statuses.has(&"fuse_primed")):
			has_status = true
			break
	var flying := false
	var effects := false
	for source: Variant in systems:
		if not is_instance_valid(source):
			continue
		var system: Projectiles = source
		flying = flying or system.has_flying()
		effects = effects or system.delayed_count > 0 or not system.impact_effect_events.is_empty()
	if measure_shot_fx:
		shot_mark_draw_usecs = 0
	if not canvas.begin(flying or has_status or effects or not fire_sticks.is_empty() or not _shot_marks.is_empty()):
		return
	var started := Time.get_ticks_usec() if measure_shot_fx else 0
	_draw_shot_marks(host.stage.camera)
	if started:
		shot_mark_draw_usecs = Time.get_ticks_usec() - started
	if has_status:
		for unit: Unit in host.units:
			if is_instance_valid(unit):
				_draw_status(unit)
	var eye := get_viewport().get_camera_3d().global_position
	if effects:
		for system: Projectiles in systems:
			_draw_bursts(system)
	_draw_fire_sticks(eye)
	if flying:
		for system: Projectiles in systems:
			for arrow in system.arrows:
				if arrow.alive:
					_landing_shadow(arrow)
		for system: Projectiles in systems:
			for arrow in system.arrows:
				if arrow.alive:
					_trail(arrow, eye)
	new_ember_tick = false
	canvas.finish()
	_check_shot_pool()


func _check_shot_pool() -> void:
	if measure_shot_fx:
		shot_fx_high_water = maxi(shot_fx_high_water, canvas.particles.size())
		if canvas.particles.size() >= canvas.capacity:
			shot_fx_pool_full += 1


## 拖尾：从箭尾向后延伸，象牙白亮芯渐隐，下面垫一层深色描边；平射、抛射都顺着当前速度。
func _trail(arrow, eye: Vector3) -> void:
	var fx := _fx(arrow.kind)
	var dir := _dir(arrow.velocity)
	if _incendiary(fx):
		_fire_trail(arrow, eye, dir, fx)
		return
	var tail: Vector3 = arrow.position - dir * 0.5
	var length := float(fx.get("trail", 1.0))
	var width := float(fx.get("width", 0.07))
	var end := tail - dir * length
	if fx.get("skim", false):
		end.y = maxf(end.y, 0.05)
	canvas.ribbon(end, tail, 0.0, width + 0.04, Color(INK, 0.0), Color(INK, 0.45), 0.0, eye)
	canvas.ribbon(end, tail, 0.0, width, Color(IVORY, 0.0), Color(IVORY, 0.9), 0.7, eye)


## 抛射箭的落点阴影：最后 1.1 s 内从无到有、由大收小，落地那一刻最深。
func _landing_shadow(arrow) -> void:
	if arrow.gravity <= 0.0 or arrow.landing == Vector3.INF or arrow.flight_left == INF:
		return
	if _incendiary(_fx(arrow.kind)):
		if float(arrow.flight_left) <= 0.65:
			var at: Vector3 = arrow.landing + Vector3.UP * MARK_Y
			_cross(at, lerpf(0.08, 0.34, float(arrow.flight_left) / 0.65), FLAME_YELLOW)
		return
	var t := 1.0 - clampf(float(arrow.flight_left) / 1.1, 0.0, 1.0)
	if t <= 0.0:
		return
	var land: Vector3 = arrow.landing
	var c := Vector3(land.x, MARK_Y - 0.004, land.z)
	var radius := lerpf(0.34, 0.14, t)
	var alpha := 0.32 * smoothstep(0.0, 0.6, t)
	var half := radius * 0.5
	canvas.quad(c + Vector3(-radius, 0, -half), c + Vector3(-radius, 0, half), Color(INK, alpha), 0.0,
		c + Vector3(radius, 0, -half), c + Vector3(radius, 0, half), Color(INK, alpha), 0.0)
	canvas.quad(c + Vector3(-half, 0, -radius), c + Vector3(-half, 0, radius), Color(INK, alpha * 0.8), 0.0,
		c + Vector3(half, 0, -radius), c + Vector3(half, 0, radius), Color(INK, alpha * 0.8), 0.0)


func _fx(kind: StringName) -> Dictionary:
	var spec: Dictionary = UnitData.PROJECTILES.get(kind, {})
	return spec.get("fx", {})


static func _dir(v: Vector3) -> Vector3:
	return v.normalized() if v.length_squared() > 0.000001 else Vector3.FORWARD


static func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length_squared() > 0.000001 else Vector3.FORWARD


var fire_sticks: Array[Dictionary] = []
var new_ember_tick := false


static func _incendiary(fx: Dictionary) -> bool:
	var style: StringName = fx.get("style", &"")
	return style in [&"incendiary", &"incendiary_bright", &"ignition_bolt"]


func _fire_impact(event: Dictionary) -> void:
	var at: Vector3 = event.position
	_fire_particles(at, 7 if event.blocked else 6, 2.8, 0.06)
	if event.blocked:
		return
	for i in 2:
		canvas.cube(at, Vector3.UP * (0.7 + i * 0.2), 0.055, 0.27, Color("#1E1917"), SMOKE_DARK)
	var target: Unit = event.target
	if target.matches_effect_filter({"vulnerable_tag": &"fire"}):
		_fire_particles(at, 4, 2.1, 0.07)
		fire_sticks.append({"at": target.position, "until": canvas.now + 0.18, "flash": true})


func _fire_ground(event: Dictionary, fx: Dictionary, index: int) -> void:
	var at: Vector3 = event.position
	if fx.style == &"incendiary_bright":
		_fire_particles(at, 2, 1.6, 0.06)
	elif fx.get("stick", false):
		_fire_particles(at, 2, 1.25, 0.05)
		canvas.cube(at, Vector3.UP * 0.55, 0.075, 0.45, SMOKE_DARK, SMOKE_LIGHT, 0.0)
		fire_sticks.append({"at": at, "axis": _dir(event.velocity), "until": canvas.now + 1.5})
	elif index % 2 == 0:
		for i in 3:
			canvas.cube(at, Vector3((i - 1.0) * 0.7, 1.1, 0.4), 0.10, 0.25, Color("#2A1E18"), Color("#4A3122"))


func _draw_fire_sticks(eye: Vector3) -> void:
	for i in range(fire_sticks.size() - 1, -1, -1):
		var item: Dictionary = fire_sticks[i]
		if canvas.now > float(item.until):
			fire_sticks.remove_at(i)
			continue
		var at: Vector3 = item.at
		if item.get("flash", false):
			_fire_ring(at + Vector3.UP * MARK_Y, 0.325, 4, 0.06, FLAME_ORANGE, false)
		else:
			var dir: Vector3 = item.axis
			_rocket(at + dir * 0.16, dir, eye)


func _fire_particles(at: Vector3, count: int, speed: float, size: float) -> void:
	count = mini(count, fire_sparks_left)
	fire_sparks_left -= count
	for i in count:
		var angle := i * TAU / count
		var spread := Vector3(cos(angle), 0.5 + 0.12 * (i % 3), sin(angle))
		canvas.cube(at, spread * speed, size, 0.27, FLAME_YELLOW, FLAME_RED, 6.0, 1.5, 0.65, 1.6)


func _advance_embers() -> void:
	var tick := floori(canvas.now / 0.08)
	new_ember_tick = new_ember_tick or tick != ember_tick
	ember_tick = tick
	while not ember_expiries.is_empty() and ember_expiries[0] <= canvas.now:
		ember_expiries.pop_front()


func _rocket(tip: Vector3, dir: Vector3, eye: Vector3) -> void:
	var shank := tip - dir * 0.17
	_hard_ribbon(tip - dir * 0.55, shank, 0.043, Color("#6E4427"), 0.0, eye)
	_hard_ribbon(shank, tip - dir * 0.049, 0.084, Color("#E8451E"), 0.0, eye)
	_hard_ribbon(tip - dir * 0.049, tip, 0.047, FLAME_YELLOW, 0.52, eye)


func _fire_trail(arrow: Projectiles.Arrow, eye: Vector3, dir: Vector3, fx: Dictionary) -> void:
	var tip := arrow.position
	var tail := tip - dir * 0.55
	var end := tail - dir * 1.2
	var bright: bool = fx.style == &"incendiary_bright"
	var width := float(fx.get("width", 0.075))
	if fx.style == &"ignition_bolt":
		var far := tail - dir * float(fx.trail)
		_hard_ribbon(far, tip, width, DETONATE_EDGE, 0.0, eye)
		_hard_ribbon(far.lerp(tail, 0.12), tip, width * 0.69, DETONATE_YELLOW, 0.28, eye)
		_hard_ribbon(tail.lerp(far, 0.60), tip, width * 0.31, DETONATE_CORE, 0.34, eye)
		return
	var mantle := Color("#FF9B26") if bright else FLAME_ORANGE
	_hard_ribbon(end, tail, width, mantle, 0.42, eye)
	_hard_ribbon(tail.lerp(end, 0.65), tail, width * 0.37, FLAME_WHITE, 0.45, eye)
	_rocket(tip, dir, eye)
	if new_ember_tick and ember_expiries.size() < 70 and (not bright or floori(tip.x * 19) % 2 == 0):
		canvas.cube(tail, Vector3.UP * 0.4, canvas.random.randf_range(0.045, 0.065), 0.22, FLAME_YELLOW, FLAME_RED, 5.0, 0.9, 0.5)
		ember_expiries.append(canvas.now + 0.22)


func _draw_bursts(system: Projectiles) -> void:
	var combat_now := float(host.clock)
	for i in system.delayed_count:
		var entry: Dictionary = system.delayed_bursts[i]
		var effect: Dictionary = entry.effect
		if effect.get("fx_style") == &"detonate" or combat_now >= float(entry.due) or float(entry.due) <= float(entry.born):
			continue
		var source: Unit = entry.source
		var at: Vector3 = entry.source_pos
		if is_instance_valid(source):
			at = source.death_position if source.health <= 0 and source.death_position != Vector3.INF else source.position
		var start: Vector3 = entry.from
		_draw_hop(start, at, clampf(inverse_lerp(entry.born, entry.due, combat_now), 0.0, 1.0))
	for event: Dictionary in system.impact_effect_events:
		var age := combat_now - float(event.time)
		if event.get("fx_style") == &"detonate":
			if age >= 0.0 and age < 0.36:
				_draw_detonation_ring(event, age)
			continue
		if age >= 0.32:
			continue
		var fade := 1.0 - floorf(age / 0.08) * 0.25
		var at: Vector3 = Vector3(event.position).slide(Vector3.UP) + Vector3.UP * MARK_Y
		var radius := float(event.radius) * lerpf(0.80, 1.0, minf(age / 0.10, 1.0))
		_fire_ring(at, radius, 8, 0.18, Color(FLAME_ORANGE if int(event.depth) == 0 else Color("#FF7A26"), fade), false)
		_fire_ring(at + Vector3.UP * 0.002, radius, 8, 0.09, Color(FLAME_WHITE, fade), false)


func _draw_hop(start: Vector3, finish: Vector3, progress: float) -> void:
	start.y = 0.65
	finish.y = 0.65
	var previous := start
	for i in 6:
		var step := minf(progress, (i + 1.0) / 6.0)
		var at := start.lerp(finish, step) + Vector3.UP * sin(PI * step) * (0.40 + 0.10 * (i % 2))
		_fire_strip(previous, at, 0.10, FLAME_YELLOW)
		if step >= progress:
			_cross(at, 0.12, FLAME_WHITE)
			break
		previous = at
	for i in 3:
		var step := maxf(0.0, progress - i * 0.095)
		_cross(start.lerp(finish, step) + Vector3.UP * sin(PI * step) * 0.43, 0.09, FLAME_YELLOW)


func _mark_burning(unit: Unit) -> void:
	var camera: Camera3D = host.stage.camera
	var index := _burn_index(unit)
	var geometry := _burn_geometry(camera, unit.position, _burn_phase(index))
	var outline: PackedVector3Array = geometry.outline
	var core: PackedVector3Array = geometry.core
	for i in 8:
		var at := 4 * i
		canvas.quad(outline[at], outline[at + 1], Color(BURN_EDGE, 0.96), 0.0,
			outline[at + 2], outline[at + 3], Color(BURN_EDGE, 0.96), 0.0)
		var tint := BURN_RING_HOT if i % 2 == 0 else FLAME_YELLOW
		canvas.quad(core[at], core[at + 1], tint, 0.0, core[at + 2], core[at + 3], tint, 0.0)
		var from := (core[at] + core[at + 1]) * 0.5
		var to := (core[at + 2] + core[at + 3]) * 0.5
		var side := (core[at] - core[at + 1]) * (0.5 / 3.0)
		var lift: Vector3 = geometry.lift
		canvas.quad(from + side + lift, from - side + lift, DETONATE_YELLOW, 0.0,
			to + side + lift, to - side + lift, DETONATE_YELLOW, 0.0)
	if (floori(canvas.now * 60.0 + 0.001) + index) % 18 == 0:
		var at := unit.position + Vector3.UP * 0.48
		canvas.cube(at, Vector3.UP * 0.63, BURN_EMBER_SIZE, 0.42, FLAME_WHITE, FLAME_ORANGE, 0.0, 0.2, 0.38)


func _burn_index(unit: Unit) -> int:
	if not _burn_order.has(unit):
		_burn_order[unit] = host.units.find(unit)
	return _burn_order[unit]


func _burn_phase(index: int) -> float:
	return canvas.now * PI / 4.0 + index * 2.39996323


func _burn_geometry(camera: Camera3D, position: Vector3, phase: float) -> Dictionary:
	var right := camera.global_basis.x.slide(Vector3.UP).normalized()
	var tilt := deg_to_rad(BURN_RING_TILT_DEG)
	var forward := -camera.global_basis.z.slide(Vector3.UP).normalized()
	var depth := forward * cos(tilt) + Vector3.UP * sin(tilt)
	var normal := right.cross(depth)
	var center := position.slide(Vector3.UP) + Vector3.UP * (MARK_Y + (BURN_RING_RADIUS + BURN_RING_OUTLINE * 0.5) * sin(tilt))
	var outline := PackedVector3Array()
	var core := PackedVector3Array()
	var lift := normal * 0.003
	for i in 8:
		var a := i * TAU / 8.0 + phase
		var b := a + 0.68 * TAU / 8.0
		var from := center + (right * cos(a) + depth * sin(a)) * BURN_RING_RADIUS
		var to := center + (right * cos(b) + depth * sin(b)) * BURN_RING_RADIUS
		var side := (to - from).cross(normal).normalized() * 0.5
		outline.append_array(PackedVector3Array([from + side * BURN_RING_OUTLINE, from - side * BURN_RING_OUTLINE,
			to + side * BURN_RING_OUTLINE, to - side * BURN_RING_OUTLINE]))
		core.append_array(PackedVector3Array([from + side * BURN_RING_CORE + lift, from - side * BURN_RING_CORE + lift,
			to + side * BURN_RING_CORE + lift, to - side * BURN_RING_CORE + lift]))
	return {"outline": outline, "core": core, "lift": lift}


func burn_mark_extents(camera: Camera3D, unit: Unit) -> Dictionary:
	return burn_geometry_extents(camera, unit.position, _burn_phase(_burn_index(unit)))


func burn_geometry_extents(camera: Camera3D, position: Vector3, phase: float) -> Dictionary:
	var geometry := _burn_geometry(camera, position, phase)
	var outline: PackedVector3Array = geometry.outline
	var core: PackedVector3Array = geometry.core
	var bounds := Rect2(camera.unproject_position(outline[0]), Vector2.ZERO)
	for corner: Vector3 in outline:
		bounds = bounds.expand(camera.unproject_position(corner))
	var outline_px := 0.0
	var core_px := 0.0
	for i in range(0, outline.size(), 2):
		outline_px = maxf(outline_px, absf(camera.unproject_position(outline[i]).y - camera.unproject_position(outline[i + 1]).y))
		core_px = maxf(core_px, absf(camera.unproject_position(core[i]).y - camera.unproject_position(core[i + 1]).y))
	var ember := position + Vector3.UP * 0.48
	var dark := BURN_EDGE.srgb_to_linear().get_luminance()
	var light := BURN_RING_HOT.srgb_to_linear().get_luminance()
	return {"outer": [bounds.size.x, bounds.size.y], "outline": outline_px, "core": core_px,
		"ember": shot_mark_diameter(camera, ember, BURN_EMBER_SIZE * 0.5),
		"contrast": (light + 0.05) / (dark + 0.05), "segments": outline.size() / 4}


static func readable_burn_ring(ring: Dictionary) -> bool:
	var extent: Array = ring.outer
	return extent[0] >= 36.0 and extent[1] >= 20.0 and ring.outline >= 4.0 and ring.core >= 2.0 \
		and ring.ember >= 3.0 and ring.contrast >= 3.0 and int(ring.segments) == 8


func _mark_fuse(unit: Unit) -> void:
	var due: float = _fuse_drop_at.get(unit, -INF)
	if host.clock + 0.000001 >= due:
		_fuse_drop_at[unit] = host.clock + 0.35
		canvas.cube(unit.position + Vector3.UP * 0.55, Vector3.DOWN * 0.70, 0.08, 0.35,
			TAR_BASE, DETONATE_EDGE)


func _mark_frightened(unit: Unit) -> void:
	var left := unit.statuses.until(&"frightened") - float(unit.statuses.clock)
	var age := maxf(0.0, float(unit.statuses.param(&"frightened", &"duration", 2.0)) - left)
	var at := unit.position.slide(Vector3.UP) + Vector3.UP * 0.045
	var forward := _flat(unit.basis.z)
	var across := Vector3.UP.cross(forward)
	var mirror := 1.0 if floori(age / 0.25) % 2 == 0 else -1.0
	for side: float in [-1.0, 1.0]:
		var base := at + across * (0.80 * side)
		var previous := base - forward * 0.36
		for i in 3:
			var next := base + forward * (-0.12 + i * 0.24) + across * (0.12 * mirror * side * (1 if i % 2 == 0 else -1))
			_fire_strip(previous, next, 0.17, FEAR_EDGE)
			_fire_strip(previous + Vector3.UP * 0.002, next + Vector3.UP * 0.002, 0.09, Color("#F5C842"))
			previous = next
	var beat := floori(age / 0.14)
	var prior: Vector2 = _frightened.get(unit, Vector2(-1.0, -1.0))
	_frightened[unit] = Vector2(age, beat)
	if beat == int(prior.y) and age >= prior.x:
		return
	for i in 2 + beat % 2:
		var side := -1.0 if i % 2 == 0 else 1.0
		var spread := across * side * (0.42 + i * 0.12)
		canvas.cube(at + spread, spread - forward + Vector3.UP * (0.8 + i * 0.1), 0.11 + 0.02 * i, 0.38,
			Color("#C97A3A"), Color("#8F5A34"), 5.0)


func _draw_detonation_ring(event: Dictionary, age: float) -> void:
	var at := Vector3(event.position).slide(Vector3.UP) + Vector3.UP * 0.055
	var radius := float(event.radius) * lerpf(0.75, 1.0, clampf(age / 0.10, 0.0, 1.0))
	var alpha := 1.0 - clampf(floorf((age - 0.10) / 0.065), 0.0, 3.0) * 0.25
	var body := DETONATE_YELLOW if int(event.depth) == 0 else Color("#FF7A1A")
	_fire_ring(at, radius, 8, 0.34, Color("#24080A", alpha * 0.92), false)
	_fire_ring(at + Vector3.UP * 0.002, radius, 8, 0.18, Color(body, alpha), false)
	_fire_ring(at + Vector3.UP * 0.004, radius, 8, 0.08, Color(DETONATE_CORE, alpha), false)
	for i in 8:
		var radial := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 8.0)
		var joint := at + radial * radius + Vector3.UP * 0.006
		_fire_strip(joint - radial * 0.11, joint + radial * 0.11, 0.22, Color(body, alpha))


func _draw_overlay() -> void:
	fuse_overlay_draw_count = 0
	mark_extents_px.clear()
	var camera: Camera3D = host.stage.camera
	if not is_instance_valid(camera):
		return
	if host.melee_feedback_enabled:
		_draw_melee_overlay(camera)
	var target: GroundTarget = host.ground_target
	var locking := target.active and target.shape == &"unit_lock"
	if locking:
		_draw_lock(camera)
	var origin := target._center
	var minimum: float = target._params.get("min_range", 0.0)
	var maximum: float = target._params.get("max_range", 0.0)
	for unit: Unit in _fuse_drop_at:
		if not is_instance_valid(unit) or unit.health <= 0 or not unit.statuses.has(&"fuse_primed"):
			continue
		if locking and (unit == target.locked_unit or unit in target.chain_preview):
			continue
		var distance := unit.position.slide(Vector3.UP).distance_to(origin.slide(Vector3.UP))
		var eligible: bool = locking and target.locked_unit == null and unit.team != 0 and unit.team != host.hero.team \
			and distance >= minimum and distance <= maximum
		_draw_fuse_icon(camera, unit, eligible, 0.55 if locking else 1.0)
	for unit: Unit in _frightened:
		if is_instance_valid(unit) and unit.statuses.has(&"frightened"):
			var value: Vector2 = _frightened[unit]
			_draw_fear_icon(camera, unit, value.x)
	if _rings.is_empty():
		return
	for system: Projectiles in get_tree().get_nodes_in_group(&"projectiles"):
		for i in system.delayed_count:
			var entry: Dictionary = system.delayed_bursts[i]
			var effect: Dictionary = entry.effect
			if effect.get("fx_style") != &"detonate":
				continue
			var source: Unit = entry.source
			var end: Vector3 = entry.source_pos
			if is_instance_valid(source):
				end = source.position if source.health > 0 else source.death_position
			_draw_overlay_arc(camera, entry.from, end, clampf(inverse_lerp(entry.born, entry.due, host.clock), 0.0, 1.0))
	for event: Dictionary in _rings:
		if int(event.depth) > 0 and float(host.clock) - float(event.time) <= 0.15:
			_draw_overlay_arc(camera, event.from, event.position, 1.0)


func _draw_overlay_arc(camera: Camera3D, start: Vector3, end: Vector3, progress: float) -> void:
	start = start.slide(Vector3.UP) + Vector3.UP * 0.90
	end = end.slide(Vector3.UP) + Vector3.UP * 0.90
	var control := start.lerp(end, 0.5) + Vector3.UP * 1.20
	if camera.is_position_behind(start) or camera.is_position_behind(end) or camera.is_position_behind(control):
		return
	var a := camera.unproject_position(start)
	var b := camera.unproject_position(control)
	var c := camera.unproject_position(end)
	var pieces := ceili(progress * 6.0)
	var previous := a.round()
	for i in pieces:
		var t := minf(progress, (i + 1.0) / 6.0)
		var point := a.lerp(b, t).lerp(b.lerp(c, t), t).round()
		_overlay.draw_line(previous, point, DETONATE_EDGE, 5.0, false)
		_overlay.draw_line(previous, point, DETONATE_ARC, 3.0, false)
		if i >= pieces - 2:
			_overlay.draw_line(previous, point, DETONATE_CORE, 1.0, false)
		previous = point
	overlay_draw_count += 1


func _draw_lock(camera: Camera3D) -> void:
	var target: GroundTarget = host.ground_target
	var unit: Unit = target.locked_unit
	if not is_instance_valid(unit) or unit.health <= 0 or camera.is_position_behind(unit.position):
		return
	var primed := unit in target.highlighted
	var edge := LOCK_EDGE if primed else FEAR_EDGE
	var body := DETONATE_YELLOW if primed else FLAME_YELLOW
	var core := DETONATE_CORE if primed else FLAME_WHITE
	var center := unit.position.slide(Vector3.UP) + Vector3.UP * 0.04
	var rotation := target.age * PI / 2.0
	var corners := _lock_corners(center, rotation)
	var shortest := INF
	for i in 4:
		var joint := corners[i]
		var pixel := camera.unproject_position(joint).round()
		for neighbor: int in [posmod(i - 1, 4), (i + 1) % 4]:
			var leg := joint.move_toward(corners[neighbor], LOCK_CORNER_LEG)
			var end := camera.unproject_position(leg).round()
			_lock_line(pixel, end, edge, body, core, LOCK_CORNER_STROKES)
			shortest = minf(shortest, pixel.distance_to(end))
	var main_at := unit.position + Vector3.UP * LOCK_DIAMOND_HEIGHT
	var main_px := camera.unproject_position(main_at).round()
	var diameter := _diamond_pixels(camera, main_at, LOCK_DIAMOND_RADIUS, 7.0) * 2.0
	var receivers: Array[float] = []
	var widths: Array[int] = []
	var depths: Array[int] = []
	var shown: Dictionary = {unit: true}
	var receiver_radius := minf(6.0, diameter / (2.0 * sqrt(3.0)))
	for depth in 2:
		for link: Dictionary in target.chain_links:
			if receivers.size() >= 4 or int(link.depth) != depth:
				continue
			var source: Unit = link.from
			var receiver: Unit = link.to
			var at := receiver.position.slide(Vector3.UP) + Vector3.UP * RECEIVER_DIAMOND_HEIGHT
			if not shown.has(source) or camera.is_position_behind(at) or receiver_radius < 5.0:
				continue
			var point := camera.unproject_position(at).round()
			var separation := (point - main_px).abs()
			if separation.x + separation.y <= diameter * 0.5 + receiver_radius + 3.0:
				continue
			if not camera.get_viewport().get_visible_rect().has_point(point):
				continue
			var width := 3 - depth
			_draw_lock_link(camera, source, receiver, target.age, depth, width)
			_receiver_diamond(point, receiver_radius)
			shown[receiver] = true
			receivers.append(receiver_radius * 2.0)
			widths.append(width)
			depths.append(depth)
	_diamond(camera, main_at, LOCK_DIAMOND_RADIUS, 7.0, edge, body, core, LOCK_DIAMOND_STROKES, true)
	if measure_marks:
		var origin := target._center.slide(Vector3.UP)
		var direction := origin.direction_to(center.slide(Vector3.UP))
		var corner_size := _project_corner_extents(camera, corners)
		var far_corners := _lock_corners(origin + direction * 30.0 + Vector3.UP * 0.04, rotation)
		var far_diamond := origin + direction * 32.0 + Vector3.UP * LOCK_DIAMOND_HEIGHT
		mark_extents_px = {"corner": [corner_size.x, corner_size.y], "corner_leg": shortest,
			"lock_diamond": diameter, "receiver_diamonds": receivers, "link_strokes": widths, "link_depths": depths,
			"main_diamond_rgb": body.to_html(false), "main_core_rgb": core.to_html(false),
			"receiver_rgb": "ff9b26", "receiver_white_cores": 0, "duplicate_fuse_badges": 0,
			"logical_receivers": target.chain_preview.size(), "displayed_receivers": receivers.size(),
			"corner_width_at_30m": _project_corner_extents(camera, far_corners).x,
			"lock_diamond_at_32m": _diamond_pixels(camera, far_diamond, LOCK_DIAMOND_RADIUS, 7.0) * 2.0}


func _draw_lock_link(camera: Camera3D, source: Unit, receiver: Unit, age: float, depth: int, width: int) -> void:
	var start := source.position + Vector3.UP * 0.66
	var end := receiver.position + Vector3.UP * 0.66
	var length := start.distance_to(end)
	var offset := fposmod(age * 1.8, 0.52) - 0.52
	var alpha := 0.85 if depth == 0 else 0.60
	var color := Color(Color("#FF9B26") if depth == 0 else Color("#D97A2B"), alpha)
	while offset < length:
		var a := clampf(offset / length, 0.0, 1.0)
		var b := clampf((offset + 0.32) / length, 0.0, 1.0)
		if a < b:
			var from := start.lerp(end, a) + Vector3.UP * sin(PI * a) * 0.55
			var to := start.lerp(end, b) + Vector3.UP * sin(PI * b) * 0.55
			if not camera.is_position_behind(from) and not camera.is_position_behind(to):
				var from_px := camera.unproject_position(from).round()
				var to_px := camera.unproject_position(to).round()
				_overlay.draw_line(from_px, to_px, Color(LOCK_EDGE, alpha), width, false)
				_overlay.draw_line(from_px, to_px, color, 1.0, false)
		offset += 0.52


func _receiver_diamond(point: Vector2, radius: float) -> void:
	for layer in 2:
		var r := radius - layer
		var vertices := PackedVector2Array([point + Vector2.UP * r, point + Vector2.RIGHT * r,
			point + Vector2.DOWN * r, point + Vector2.LEFT * r])
		var color := LOCK_EDGE if layer == 0 else Color("#FF9B26")
		_overlay.draw_colored_polygon(vertices, Color(color, 0.88))


func _lock_corners(center: Vector3, rotation: float) -> PackedVector3Array:
	var corners := PackedVector3Array()
	for i in 4:
		var along := Vector3.RIGHT.rotated(Vector3.UP, rotation + i * PI / 2.0)
		var across := along.cross(Vector3.UP)
		corners.append(center + (along + across) * LOCK_CORNER_HALF)
	return corners


func _project_corner_extents(camera: Camera3D, corners: PackedVector3Array) -> Vector2:
	var bounds := Rect2(camera.unproject_position(corners[0]).round(), Vector2.ZERO)
	for corner in corners:
		bounds = bounds.expand(camera.unproject_position(corner).round())
	return bounds.size + Vector2.ONE * LOCK_CORNER_STROKES.x


func _diamond_pixels(camera: Camera3D, at: Vector3, radius: float, minimum: float) -> float:
	var point := camera.unproject_position(at).round()
	var projected := camera.unproject_position(at + camera.global_basis.x * radius)
	return maxf(minimum, roundf(point.distance_to(projected)))


func _diamond(camera: Camera3D, at: Vector3, radius: float, min_pixels: float, edge: Color,
		body: Color, core: Color, strokes: Vector3, center_dot := false, max_pixels := INF) -> float:
	var point := camera.unproject_position(at).round()
	var pixels := minf(max_pixels, _diamond_pixels(camera, at, radius, min_pixels))
	var vertices: Array[Vector2] = [point + Vector2.UP * pixels, point + Vector2.RIGHT * pixels,
		point + Vector2.DOWN * pixels, point + Vector2.LEFT * pixels]
	for i in 4:
		_lock_line(vertices[i], vertices[(i + 1) % 4], edge, body, core, strokes)
	if center_dot:
		_overlay.draw_rect(Rect2(point - Vector2(2, 2), Vector2(4, 4)), LOCK_EDGE)
		_overlay.draw_rect(Rect2(point - Vector2.ONE, Vector2(2, 2)), core)
	return pixels * 2.0


func _lock_line(a: Vector2, b: Vector2, edge: Color, body: Color, core: Color, strokes: Vector3) -> void:
	_overlay.draw_line(a, b, edge, strokes.x, false)
	_overlay.draw_line(a, b, body, strokes.y, false)
	_overlay.draw_line(a, b, core, strokes.z, false)


func _draw_fuse_icon(camera: Camera3D, unit: Unit, eligible: bool, alpha: float) -> void:
	var world := unit.position + Vector3.UP * (2.00 if unit.mounted_pose else 1.28)
	if camera.is_position_behind(world):
		return
	var point := (camera.unproject_position(world) + Vector2(0, -24)).round()
	if not camera.get_viewport().get_visible_rect().has_point(point):
		return
	var distant := camera.global_position.distance_to(world) > 26.0
	var scale := Vector2(10.0 / 12.0, 12.0 / 15.0) if distant else Vector2.ONE
	var left := unit.statuses.until(&"fuse_primed") - float(unit.statuses.clock)
	var yellow := DETONATE_YELLOW if left > 1.0 or floori(host.clock * 10.0) % 2 == 0 else Color("#FF9B26")
	var bob := floori(host.clock * 12.0) % 2 if left > 1.0 else 0
	var base := Rect2(-4, 2, 8, 4)
	var flame := Rect2(-4, -2, 8, 4)
	var tip := Rect2(-2, -5, 4, 3)
	for width: int in [2, 1]:
		var border := LOCK_EDGE if width == 2 else DETONATE_EDGE
		for rect: Rect2 in [base, flame, tip]:
			_fuse_rect(point, rect.grow(width), scale, Color(border, alpha))
	_fuse_rect(point, base, scale, Color(TAR_BASE, alpha))
	_fuse_rect(point, flame, scale, Color(yellow, alpha))
	_fuse_rect(point, tip, scale, Color(yellow, alpha))
	_fuse_rect(point, Rect2(-1, 3, 2, 2), scale, Color(Color("#6E4427"), alpha))
	_fuse_rect(point, Rect2(-1, -5 - bob, 2, 2), scale, Color(DETONATE_CORE, alpha))
	if eligible:
		for corner: Vector2 in [Vector2(-7, -8), Vector2(6, -8), Vector2(-7, 7), Vector2(6, 7)]:
			_overlay.draw_rect(Rect2(point + (corner * scale).round(), Vector2.ONE), Color(DETONATE_CORE, alpha))
	fuse_overlay_draw_count += 1


func _fuse_rect(point: Vector2, rect: Rect2, scale: Vector2, color: Color) -> void:
	var start := (rect.position * scale).round()
	var end := (rect.end * scale).round()
	_overlay.draw_rect(Rect2(point + start, end - start), color)


func _draw_fear_icon(camera: Camera3D, unit: Unit, age: float) -> void:
	var world := unit.position + _flat(unit.basis.z) * 0.45 + Vector3.UP * (2.25 if unit.mounted_pose else 1.55)
	if camera.is_position_behind(world):
		return
	var point := camera.unproject_position(world)
	if age < 0.45:
		var lift := floorf(age / 0.15) * 4.0
		for side: float in [-1.0, 1.0]:
			_fear_block(point + Vector2(side * 8.0, -8.0 - lift), side * deg_to_rad(12.0), 1.0)
	else:
		var scale := 1.0 if age < 1.70 else (0.72 if age < 1.85 else 0.52)
		_fear_block(point + Vector2(0, -14.0 + roundf(sin(age * TAU * 6.0) * 3.0)), 0.0, scale)
	fear_overlay_draw_count += 1
	overlay_draw_count += 1


func _fear_block(at: Vector2, angle: float, scale: float) -> void:
	for i in 3:
		var edge := float(2 - i)
		var tint := [FEAR_EDGE, Color("#C91E18"), Color("#FFF04D")][i] as Color
		for piece: Rect2 in [Rect2(-2, -12, 4, 12), Rect2(-2, 3, 4, 4)]:
			var rect := piece.grow(edge)
			var vertices := PackedVector2Array()
			for corner: Vector2 in [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]:
				vertices.append((at + (corner * scale).rotated(angle)).round())
			_overlay.draw_colored_polygon(vertices, tint)


func _cross(at: Vector3, radius: float, tint: Color) -> void:
	_fire_strip(at - Vector3.RIGHT * radius, at + Vector3.RIGHT * radius, 0.045, tint)
	_fire_strip(at - Vector3.BACK * radius, at + Vector3.BACK * radius, 0.045, tint)


func _fire_ring(at: Vector3, radius: float, sides: int, width: float, tint: Color, broken: bool, rotation: float = 0.0, alternate := Color.TRANSPARENT) -> void:
	for i in sides:
		var a := float(i) * TAU / sides + rotation
		var b := (i + (0.68 if broken else 1.0)) * TAU / sides + rotation
		var color := alternate if broken and i % 2 == 0 and alternate.a > 0.0 else tint
		_fire_strip(at + Vector3(cos(a), 0, sin(a)) * radius, at + Vector3(cos(b), 0, sin(b)) * radius, width, color)


func _fire_strip(a: Vector3, b: Vector3, width: float, tint: Color) -> void:
	var side := (b - a).cross(Vector3.UP).normalized() * width * 0.5
	canvas.quad(a + side, a - side, tint, 0.0, b + side, b - side, tint, 0.0)


func _hard_ribbon(a: Vector3, b: Vector3, width: float, tint: Color, glow: float, eye: Vector3) -> void:
	var side := (b - a).cross(eye - a).normalized() * width * 0.5
	canvas.quad(a + side, a - side, tint, glow, b + side, b - side, tint, glow)


func _present_melee() -> bool:
	var active := false
	melee_mark_sizes.clear()
	if melee_seen_seq > int(host.melee_event_seq):
		melee_seen_seq = 0
		melee_marks.clear()
	var at: float = host.clock
	for defender: Unit in melee_marks.keys():
		var mark: Dictionary = melee_marks[defender]
		if not is_instance_valid(defender) or at - float(mark.time) >= _melee_mark_lifetime(mark):
			melee_marks.erase(defender)
	if melee_seen_seq != int(host.melee_event_seq):
		var events: Array[Dictionary] = host.melee_events
		if not events.is_empty() and int(events[0].seq) > melee_seen_seq + 1:
			melee_event_overflow += int(events[0].seq) - melee_seen_seq - 1
		for event: Dictionary in events:
			if int(event.seq) <= melee_seen_seq:
				continue
			melee_seen_seq = int(event.seq)
			var priority := _melee_priority(event)
			if priority == 0:
				continue
			var defender: Unit = event.defender
			var prior: Dictionary = melee_marks.get(defender, {})
			if not prior.is_empty() and float(event.time) - float(prior.time) < 0.12 and priority <= _melee_priority(prior):
				continue
			melee_marks[defender] = event
		melee_batches += 1
	if int(host.melee_event_counts.get(&"parry", 0)) > 0:
		for enemy: Unit in host.enemies:
			if enemy.health > 0 and enemy.statuses.has(&"off_balance"):
				active = true
				break
	return active or not melee_marks.is_empty() or host.regiment.active_skill != null or host.ground_target.active


func _melee_priority(mark: Dictionary) -> int:
	match mark.kind:
		&"break": return 4
		&"parry": return 3
		&"block": return 2
		&"fire_interrupt": return 4
	if mark.origin in [&"slash", &"chase"]:
		return 4
	return 0


func _melee_mark_lifetime(mark: Dictionary) -> float:
	match mark.kind:
		&"block": return 0.12
		&"break": return 0.30
		&"parry": return 0.26
		&"fire_interrupt": return 0.22
	return 0.22 if mark.origin == &"chase" else 0.24


func _draw_melee_overlay(camera: Camera3D) -> void:
	var at: float = host.clock
	var target: GroundTarget = host.ground_target
	var roll_preview: bool = target.active and target.selection().get("preview_style") == &"roll_landing"
	if roll_preview:
		_draw_roll_arrows(camera, target, at)
	var skill: RefCounted = host.regiment.active_skill
	if skill and skill.melee_fx_style() == &"shield_glint":
		_draw_shield_glints(camera, skill.phase, skill.phase_age)
	var visible: Array[Dictionary] = []
	for mark: Dictionary in melee_marks.values():
		var position: Vector3 = mark.position
		if not camera.is_position_behind(position):
			visible.append(mark)
	visible.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var priority_a := _melee_priority(a)
		var priority_b := _melee_priority(b)
		return priority_a > priority_b if priority_a != priority_b else \
			camera.position.distance_squared_to(a.position) < camera.position.distance_squared_to(b.position))
	melee_active_marks = mini(26, visible.size())
	melee_active_peak = maxi(melee_active_peak, melee_active_marks)
	# 先选优先标记，再从低到高绘制，让破盾与反震盖过持续盾光。
	for i in range(melee_active_marks - 1, -1, -1):
		var mark := visible[i]
		var center := camera.unproject_position(mark.position).round()
		var age := at - float(mark.time)
		var progress := clampf(age / _melee_mark_lifetime(mark), 0.0, 1.0)
		var measured: Dictionary = {}
		var chase: bool = mark.origin == &"chase"
		var chase_step := floorf(maxf(age - 0.06, 0.0) / 0.053) if chase else 0.0
		if chase and mark.kind == &"hit":
			var half := 18.0 - chase_step * 2.0
			var edge := Color("#24080A")
			var core := Color("#FFF5C2")
			_melee_cross(center, half, Color("#FF9B26"), edge, 0.0, core)
			for j in 4:
				var diagonal := Vector2.from_angle((j + 0.5) * PI * 0.5)
				var from := (center + diagonal * (half * 0.50)).round()
				var to := (center + diagonal * (half * 0.82)).round()
				_overlay.draw_line(from, to, edge, 5.0)
				_overlay.draw_line(from, to, core, 2.0)
			melee_mark_sizes[mark.seq] = half * 2.0
			if measure_marks:
				measured = {"body_stroke_px": 4, "outline_each_side_px": 2, "status_fragments": 6}
		else:
			match mark.kind:
				&"block":
					var half := 13.0 - 2.0 * floorf(progress * 2.0)
					_melee_cross(center, half, Color("#F2F6FA"), Color("#0D1117"), PI / 4.0, Color.WHITE)
					_melee_squares(center, 4, 11.0 + 3.0 * progress, Color("#FFE484"))
					melee_mark_sizes[mark.seq] = ceilf(sqrt(2.0) * (half + 4.0))
					if measure_marks:
						measured = {"body_stroke_px": 4, "outline_each_side_px": 2, "sparks": 4}
				&"break":
					var step := floorf(maxf(age - 0.08, 0.0) / 0.055)
					var size := 20.0 + step * 5.0
					var alpha := 1.0 if step < 2.0 else 1.0 - (step - 1.0) * 0.17
					_melee_ring(center, size, Color(Color("#7CE8FF"), alpha), Color(Color("#0B1626"), alpha), true)
					_melee_shield_shards(center, size + 8.0, alpha)
					_melee_squares(center, 8, size + 14.0, Color("#C5F9FF", alpha))
					if age <= 0.08:
						_overlay.draw_rect(Rect2(center - Vector2(2, 2), Vector2(4, 4)), Color.WHITE)
					melee_mark_sizes[mark.seq] = 2.0 * size
					if measure_marks:
						measured = {"body_stroke_px": 5, "outline_each_side_px": 2.5, "shield_shards": 6, "sparks": 8}
				&"parry":
					var size := 13.0 + floorf(progress * 4.0) * 3.0
					_melee_ring(center, size, Color("#F2B632"), Color("#2B0E0A"), false)
					_melee_squares(center, 6, size + 4.0, Color("#FFF7D6"))
					var flash := age <= 0.05 + 0.000001
					if flash:
						_melee_cross(center, 8.0, Color.WHITE, Color("#2B0E0A"), 0.0, Color.WHITE)
					if bool(mark.heavy):
						_melee_squares(center + Vector2(0.0, 22.0), 4, size, Color("#B49A70"))
					melee_mark_sizes[mark.seq] = 2.0 * size
					if measure_marks:
						measured = {"body_stroke_px": 3, "outline_each_side_px": 2, "white_flash": flash}
				&"fire_interrupt":
					_melee_cross(center, 12.0, Color("#FF5E1A"), Color("#1B120E"), PI / 4.0)
					_melee_squares(center, 9, 17.0 + 9.0 * progress, Color("#FF6B1A"))
					_melee_squares(center - Vector2(0.0, 9.0 + 11.0 * progress), 4, 9.0, Color("#4A4644"))
				_:
					if mark.origin == &"slash":
						_melee_arc(center, progress)
		if chase:
			var spread := 14.0 + chase_step * 4.0
			for j in 6:
				var offset := Vector2.from_angle(j * TAU / 6.0) * spread
				_overlay.draw_rect(Rect2((center + offset).round(), Vector2(4, 4)), Color("#E048A8"))
		if measure_marks and not measured.is_empty():
			measured.center_px = [center.x, center.y]
			measured.width_px = melee_mark_sizes[mark.seq]
			var marks: Dictionary = mark_extents_px.get_or_add("melee_contacts", {})
			marks[str(mark.seq)] = measured
	if int(host.melee_event_counts.get(&"parry", 0)) > 0:
		for enemy: Unit in host.enemies:
			if enemy.health > 0 and enemy.statuses.has(&"off_balance"):
				_draw_off_balance(camera, enemy)
	if roll_preview:
		_draw_roll_highlights(camera, target.highlighted, at)


func _melee_cross(center: Vector2, half: float, body: Color, edge: Color, angle: float,
		core := Color("#FFF7D6")) -> void:
	for i in 2:
		var axis := Vector2.from_angle(angle + i * PI * 0.5)
		_overlay.draw_line((center - axis * half).round(), (center + axis * half).round(), edge, 8.0)
	for i in 2:
		var axis := Vector2.from_angle(angle + i * PI * 0.5)
		_overlay.draw_line((center - axis * half).round(), (center + axis * half).round(), body, 4.0)
	_overlay.draw_rect(Rect2(center - Vector2(2, 2), Vector2(4, 4)), core)


func _melee_ring(center: Vector2, radius: float, body: Color, edge: Color, broken: bool) -> void:
	var gap := 0.32 if broken else 0.0
	for layer in 2:
		var color := edge if layer == 0 else body
		var width := (10.0 if broken else 7.0) if layer == 0 else (5.0 if broken else 3.0)
		for i in 8:
			var from := center + Vector2.from_angle(i * TAU / 8.0) * radius
			var to := center + Vector2.from_angle((i + 1) * TAU / 8.0) * radius
			var tooth := center + Vector2.from_angle((i + 0.5) * TAU / 8.0) * (radius + 3.0)
			var points := PackedVector2Array([from.lerp(tooth, gap).round(), tooth.round(), to.lerp(tooth, gap).round()])
			_overlay.draw_polyline(points, color, width)
			if layer == 1 and not broken:
				_overlay.draw_line(points[0].lerp(center, 0.16).round(), points[2].lerp(center, 0.16).round(),
					Color("#C83E2B"), 2.0)


func _melee_shield_shards(center: Vector2, radius: float, alpha: float) -> void:
	for i in 6:
		var axis := Vector2.from_angle((i + 0.47) * TAU / 6.0)
		var at := center + axis * (radius + (2.0 if i % 2 == 0 else -2.0))
		var cross := axis.orthogonal()
		var tip := (at + axis * 5.0).round()
		var shard := PackedVector2Array([tip, (at + cross * 3.0).round(), (at - axis * 3.0).round(),
			(at - cross * 2.0).round(), tip])
		_overlay.draw_colored_polygon(shard, Color("#568CA8", alpha))
		_overlay.draw_polyline(shard, Color("#0B1626", alpha), 2.0)
		_overlay.draw_line(tip, (at + cross * 2.0).round(), Color("#DDF9FF", alpha), 2.0)


func _melee_squares(center: Vector2, count: int, radius: float, color: Color) -> void:
	for i in count:
		var offset := (Vector2.from_angle((i + 0.20) * TAU / count) * radius).round()
		_overlay.draw_rect(Rect2(center + offset - Vector2.ONE * 2.0, Vector2.ONE * 5.0), Color("#1B120E", color.a))
		_overlay.draw_rect(Rect2(center + offset - Vector2.ONE, Vector2.ONE * 3.0), color)


func _melee_arc(center: Vector2, progress: float) -> void:
	var size := 16.0 + floorf(progress * 4.0) * 2.0
	var points := PackedVector2Array()
	for i in 6:
		points.append((center + Vector2.from_angle(0.20 + i * 0.41) * size).round())
	_overlay.draw_polyline(points, Color("#1B120E"), 8.0)
	_overlay.draw_polyline(points, Color("#7ED957"), 4.0)


func _draw_shield_glints(camera: Camera3D, phase: StringName, age: float) -> void:
	var size := 15.0
	if phase == &"windup":
		size *= clampf(age / 0.20, 0.58, 1.0)
	elif phase == &"recover":
		size *= 0.70 if age < 0.10 else 0.37
	for unit: Unit in host.allies:
		if unit.health <= 0 or not String(unit.pose_phase).begins_with("SHIELD_") or not unit.shield:
			continue
		var at := unit.shield.global_position + unit.basis.z * 0.10
		if camera.is_position_behind(at):
			continue
		var center := camera.unproject_position(at).round()
		var upper := PackedVector2Array([center + Vector2(-size, 2), center + Vector2(-size * 0.58, -4),
			center + Vector2(0, -6), center + Vector2(size * 0.58, -4), center + Vector2(size, 2)])
		_overlay.draw_polyline(upper, Color("#1B120E"), 8.0)
		var edge := Color("#F2B632") if int(float(host.clock) * 8.0) % 2 == 0 else Color("#D78927")
		_overlay.draw_polyline(upper, edge, 5.0)
		_overlay.draw_polyline(upper, Color("#C83E2B"), 2.0)
		_overlay.draw_rect(Rect2(center - Vector2.ONE * 2.0, Vector2.ONE * 4.0), Color("#FFF0A6"))


func _draw_off_balance(camera: Camera3D, enemy: Unit) -> void:
	var at: Vector3 = host.hud.overhead._top(enemy)
	if camera.is_position_behind(at):
		return
	var left := enemy.statuses.until(&"off_balance") - enemy.clock
	if left < 1.0 and int(left * 12.0) % 2 == 1:
		return
	var center := camera.unproject_position(at).round() - Vector2(0, 27)
	var size := 7.0 if camera.position.distance_to(at) <= 26.0 else 5.5
	var halves: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(-1, -1), Vector2(-0.48, -1), Vector2(0.27, 0.73),
			Vector2(0.0, 1.0), Vector2(-0.70, 0.62), Vector2(-1, 0.20)]),
		PackedVector2Array([Vector2(-0.14, -1), Vector2(1, -1), Vector2(0.92, 0.18), Vector2(0.56, 0.64)]),
	]
	for i in halves.size():
		var polygon := PackedVector2Array()
		var pop := Vector2(2.0 * (2.0 * i - 1.0), 0.0) if left > 4.38 else Vector2.ZERO
		for point: Vector2 in halves[i]:
			polygon.append((center + point * size + pop).round())
		_overlay.draw_colored_polygon(polygon, Color("#E048A8"))
		polygon.append(polygon[0])
		_overlay.draw_polyline(polygon, Color("#230A1F"), 2.0)
	_overlay.draw_line(center + Vector2(-3, -5), center + Vector2(2, 3), Color("#FFD6F2"), 2.0)
	if measure_marks:
		var marks: Dictionary = mark_extents_px.get_or_add("off_balance_heads", {})
		marks[str(host.units.find(enemy))] = {"center_px": [center.x, center.y], "body_diameter_px": size * 2.0}


func _draw_roll_arrows(camera: Camera3D, target: GroundTarget, at: float) -> void:
	var heading := target.heading
	var lane := target.point + Vector3.UP * 0.07 + heading.cross(Vector3.UP) * -2.0
	var color := Color("#F2B632") if target.clamped else Color("#7ED957")
	for i in 3:
		var point := lane + heading * (-1.17 + fposmod(at * 1.60 + i * 0.82, 2.46))
		if camera.is_position_behind(point):
			continue
		var center := camera.unproject_position(point)
		var axis := center.direction_to(camera.unproject_position(point + heading * 0.45))
		var side := axis.orthogonal()
		var stroke := PackedVector2Array([(center - side * 20.0 - axis * 6.0).round(),
			(center + axis * 7.0).round(), (center + side * 20.0 - axis * 6.0).round()])
		_overlay.draw_polyline(stroke, Color("#1B120E"), 8.0)
		_overlay.draw_polyline(stroke, color, 4.0)
		if measure_marks:
			var arrows: Array = mark_extents_px.get_or_add("roll_arrows", [])
			arrows.append({"center_px": [center.x, center.y], "width_px": stroke[0].distance_to(stroke[2]),
				"points_px": [[stroke[0].x, stroke[0].y], [stroke[1].x, stroke[1].y], [stroke[2].x, stroke[2].y]]})


func _draw_roll_highlights(camera: Camera3D, highlighted: Array[Unit], at: float) -> void:
	for unit: Unit in highlighted:
		var point := unit.position + Vector3.UP * 0.052
		if camera.is_position_behind(point):
			continue
		var center := camera.unproject_position(point).round()
		var radius := 14.0 + 2.0 * sin(at * TAU * 3.0)
		var outline := PackedVector2Array([center + Vector2(-radius, 0), center + Vector2(0, -radius),
			center + Vector2(radius, 0), center + Vector2(0, radius), center + Vector2(-radius, 0)])
		_overlay.draw_polyline(outline, Color("#230A1F"), 8.0)
		_overlay.draw_polyline(outline, Color("#FF4DC4"), 4.0)
		_overlay.draw_line(center - Vector2(5, 0), center + Vector2(5, 0), Color.WHITE, 2.0)
		_overlay.draw_line(center - Vector2(0, 5), center + Vector2(0, 5), Color.WHITE, 2.0)
		if measure_marks:
			var highlights: Array = mark_extents_px.get_or_add("roll_highlights", [])
			highlights.append({"unit": host.units.find(unit), "center_px": [center.x, center.y],
				"diameter_px": radius * 2.0})
