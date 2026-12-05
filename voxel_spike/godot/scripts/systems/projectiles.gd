extends Node3D

const Unit = preload("res://scripts/unit.gd")
const CombatControl = preload("res://scripts/control.gd")
const GroundHazards = preload("res://scripts/systems/ground_hazards.gd")
const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const Statuses = preload("res://scripts/systems/statuses.gd")

const CAPACITY := 256
const UnitData = preload("res://scripts/data/units.gd")
const TARGET_RADIUS := 0.32
const CELL_SIZE := 2.0
const EVENT_LIFETIME := 1.0

signal launched(arrow: Arrow)
signal sprint_interrupted(target: Unit)

class Burst:
	var hits := {}

class Cast:
	var id: int
	var zone: Dictionary
	var spawned_zone := false
	var sources: Dictionary = {}
	var recipients: Dictionary = {}

class Arrow:
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO
	var kind: StringName
	var alive := false
	var team := 0
	var damage := 0
	var distance_left := 0.0
	var burst: Burst
	var cast: Cast
	var spec: Dictionary
	var speed := 0.0
	var gravity := 0.0
	var flight_left := INF
	var landing := Vector3.INF
	var penetration := 0
	var pierced := {}
	var basis := Basis.IDENTITY
	var draw_bolt := true

var arrows: Array[Arrow] = []
var hit_events: Array[Dictionary] = []
var expire_events: Array[Dictionary] = []
## 累计事件数（只增不减），特效用它找出这一帧新增的事件。
var hit_total := 0
var expire_total := 0
var ground_contacts: Array[Transform3D] = []
var _free: Array[Arrow] = []
var _active: Array[Arrow] = []
var _cells := {}
var _teams := {}
var _instances: MultiMesh
var hazards := GroundHazards.new()
var area_factor: Callable
var impact_effect_events: Array[Dictionary] = []
var impact_effect_total := 0
var overflow := 0
var delayed_overflow := 0
const DELAYED_CAPACITY := 32
var delayed_bursts: Array[Dictionary] = []
var delayed_count := 0
var _next_cast_id := 0
var _cast_arrows := 0
var _target_order: Dictionary = {}


func _ready() -> void:
	delayed_bursts.resize(DELAYED_CAPACITY)
	add_to_group(&"projectiles")
	for i in CAPACITY:
		var arrow := Arrow.new()
		arrows.append(arrow)
		_free.append(arrow)
	_instances = MultiMesh.new()
	_instances.transform_format = MultiMesh.TRANSFORM_3D
	_instances.mesh = bolt_mesh()
	_instances.instance_count = CAPACITY
	_instances.visible_instance_count = 0
	_instances.custom_aabb = AABB(Vector3(-55.0, -1.0, -55.0), Vector3(110.0, 48.0, 110.0))
	var display := MultiMeshInstance3D.new()
	display.multimesh = _instances
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(display)


## 弩箭网格（特效里插地的箭也用这一份）。
static func bolt_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_box(surface, 0.415, -0.0425, Color("#8e613d"))
	_append_box(surface, 0.085, 0.2075, Color("#f2eee0"))
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	surface.set_material(material)
	surface.index()
	return surface.commit()


static func _append_box(surface: SurfaceTool, length: float, center: float, color: Color) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.05, 0.05, length)
	var arrays := box.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		surface.set_color(color)
		surface.set_normal(normals[index])
		surface.add_vertex(vertices[index] + Vector3.BACK * center)


static func arc_flight_time(distance: float, spec: Dictionary) -> float:
	var arc: Dictionary = spec.get("arc", spec)
	if arc.has("flight"):
		var flight: Dictionary = arc.flight
		return float(flight.base) + float(flight.per_m) * distance
	return distance / float(spec.speed)


## 按目标弧顶和总飞行时间反解每一支箭的重力。
static func arc_gravity(origin: Vector3, landing: Vector3, spec: Dictionary, max_pitch: float = PI * 0.5) -> float:
	var arc: Dictionary = spec.get("arc", spec)
	if not arc.has("apex"):
		return float(spec.get("gravity", 0.0))
	var distance := (landing - origin).slide(Vector3.UP).length()
	var flight := arc_flight_time(distance, spec)
	if flight <= 0.000001:
		return float(spec.get("gravity", 0.0))
	var apex: Dictionary = arc.apex
	var rise := clampf(float(apex.base) + float(apex.per_m) * distance, float(apex.min), float(apex.max))
	var drop := landing.y - origin.y
	var root := (sqrt(2.0 * rise) + sqrt(maxf(0.0, 2.0 * rise - 2.0 * drop))) / flight
	var gravity := root * root
	if max_pitch < PI * 0.5:
		var capped := 2.0 * (distance * tan(max_pitch) - drop) / (flight * flight)
		gravity = minf(gravity, maxf(0.0, capped))
	return gravity


static func launch_velocity(origin: Vector3, landing: Vector3, spec: Dictionary, max_pitch: float = PI * 0.5) -> Vector3:
	var offset := (landing - origin).slide(Vector3.UP)
	var flight := arc_flight_time(offset.length(), spec)
	if flight <= 0.000001:
		return Vector3.ZERO
	var gravity := arc_gravity(origin, landing, spec, max_pitch)
	return offset / flight + Vector3.UP * ((landing.y - origin.y) / flight + 0.5 * gravity * flight)


func make_cast(zone: Dictionary) -> Cast:
	var cast := Cast.new()
	_next_cast_id += 1
	cast.id = _next_cast_id
	cast.zone = zone.duplicate(true)
	return cast


func fire(origin: Vector3, direction: Vector3, kind: StringName, team: int, damage: int, reach: float,
		burst: Burst = null, landing := Vector3.INF, cast: Cast = null, max_pitch: float = PI * 0.5) -> bool:
	if _free.is_empty():
		overflow += 1
		return false
	var arrow: Arrow = _free.pop_back()
	var spec: Dictionary = UnitData.PROJECTILES[kind]
	if spec.height_mode == &"low":
		origin.y = spec.height
	arrow.alive = true
	arrow.position = origin
	arrow.landing = landing
	if landing != Vector3.INF:
		arrow.gravity = arc_gravity(origin, landing, spec, max_pitch)
		arrow.velocity = launch_velocity(origin, landing, spec, max_pitch)
		arrow.speed = arrow.velocity.slide(Vector3.UP).length()
		arrow.flight_left = arc_flight_time((landing - origin).slide(Vector3.UP).length(), spec)
	else:
		arrow.speed = spec.speed
		arrow.gravity = spec.gravity
		arrow.flight_left = INF
		arrow.velocity = direction * arrow.speed
	arrow.spec = spec
	arrow.draw_bolt = StringName(spec.fx.get("style", &"")) == &""
	arrow.kind = kind
	arrow.team = team
	arrow.damage = damage
	arrow.distance_left = reach
	arrow.burst = burst
	arrow.cast = cast
	if cast != null:
		_cast_arrows += 1
	arrow.penetration = spec.penetration
	arrow.pierced.clear()
	arrow.basis = _flight_basis(arrow.velocity, arrow.gravity)
	_active.append(arrow)
	_teams[team] = int(_teams.get(team, 0)) + 1
	launched.emit(arrow)
	return true


static func _flight_basis(velocity: Vector3, gravity: float) -> Basis:
	if gravity == 0.0 or velocity.is_zero_approx():
		return Basis(Vector3.UP, atan2(velocity.x, velocity.z))
	var up := Vector3.BACK if velocity.slide(Vector3.UP).is_zero_approx() else Vector3.UP
	return Basis.looking_at(velocity, up, true)


func has_flying() -> bool:
	return not _active.is_empty()


func clear() -> void:
	for arrow in _active:
		arrow.alive = false
		arrow.burst = null
		arrow.cast = null
		_free.append(arrow)
	_active.clear()
	hit_events.clear()
	expire_events.clear()
	ground_contacts.clear()
	_teams.clear()
	_cast_arrows = 0
	for i in delayed_count:
		delayed_bursts[i] = {}
	delayed_count = 0
	delayed_overflow = 0
	overflow = 0
	impact_effect_events.clear()
	hazards.clear()
	_instances.visible_instance_count = 0


func step(delta: float, now: float, targets: Array[Unit]) -> void:
	var redraw_contact := not ground_contacts.is_empty()
	ground_contacts.clear()
	while not hit_events.is_empty() and now - float(hit_events[0].time) > EVENT_LIFETIME:
		hit_events.pop_front()
	while not expire_events.is_empty() and now - float(expire_events[0].time) > EVENT_LIFETIME:
		expire_events.pop_front()
	while not impact_effect_events.is_empty() and now - float(impact_effect_events[0].time) > EVENT_LIFETIME:
		impact_effect_events.pop_front()
	if _active.is_empty() and delayed_count == 0:
		if redraw_contact:
			_draw()
		return
	_cells.clear()
	var chains := delayed_count > 0 or _cast_arrows > 0
	var only_team: int = _active[0].team if not chains and _teams.size() == 1 else 0
	if chains:
		_target_order.clear()
	for index in targets.size():
		var target := targets[index]
		if chains:
			_target_order[target] = index
		if target.health <= 0 or target.team == 0 or target.team == only_team:
			continue
		var cell := Vector2i(floori(target.position.x / CELL_SIZE), floori(target.position.z / CELL_SIZE))
		if not _cells.has(cell):
			_cells[cell] = []
		_cells[cell].append(target)
	_step_delayed(now)
	for i in range(_active.size() - 1, -1, -1):
		var arrow := _active[i]
		var targeted := arrow.landing != Vector3.INF
		var elapsed := minf(delta, arrow.flight_left if targeted else arrow.distance_left / arrow.speed)
		var grounded := arrow.flight_left <= elapsed + 0.000001
		if not targeted:
			var ground_time := _time_to_ground(arrow)
			if ground_time <= elapsed:
				grounded = true
				elapsed = ground_time
		var travel := arrow.velocity * elapsed - Vector3.UP * (0.5 * arrow.gravity * elapsed * elapsed)
		var end := arrow.position + travel
		var contact_start := arrow.position
		var can_hit := true
		var contact_time := 0.0
		var descending_only := bool(arrow.spec.get("descending_only", false))
		if descending_only and arrow.velocity.y >= 0.0:
			var to_apex := arrow.velocity.y / arrow.gravity if arrow.gravity > 0.0 else INF
			# 最高点本身的竖直速度为零。下降段从它之后开始。
			contact_time = to_apex + 0.0000001
			can_hit = contact_time < elapsed
			if can_hit:
				contact_start += arrow.velocity * contact_time - Vector3.UP * (0.5 * arrow.gravity * contact_time ** 2)
		if can_hit and bool(arrow.spec.get("hit_units", true)) and not _resolve_segment(
				arrow, contact_start, end, now, contact_time, elapsed if descending_only else 0.0):
			_release(i)
			continue
		arrow.position = end
		arrow.velocity.y -= arrow.gravity * elapsed
		if arrow.gravity > 0.0:
			arrow.basis = _flight_basis(arrow.velocity, arrow.gravity)
		arrow.distance_left -= elapsed * arrow.speed
		arrow.flight_left -= elapsed
		if grounded or (not targeted and arrow.distance_left <= 0.00001):
			if grounded:
				arrow.position.y = 0.0
				# Render the moving mesh at the final contact for this physics frame.
				if arrow.draw_bolt:
					ground_contacts.append(Transform3D(arrow.basis, arrow.position - arrow.basis.z * 0.25))
				_ground_effects(arrow, now)
			expire_total += 1
			expire_events.append({"position": arrow.position, "velocity": arrow.velocity, "kind": arrow.kind, "time": now,
				"reason": &"ground" if grounded else &"range"})
			_release(i)
	_step_delayed(now)
	_draw()


static func _time_to_ground(arrow: Arrow) -> float:
	if arrow.position.y <= 0.0 and arrow.velocity.y <= 0.0:
		return 0.0
	if arrow.gravity == 0.0:
		return -arrow.position.y / arrow.velocity.y if arrow.velocity.y < 0.0 else INF
	var speed_y := arrow.velocity.y
	return (speed_y + sqrt(maxf(0.0, speed_y * speed_y + 2.0 * arrow.gravity * arrow.position.y))) / arrow.gravity


func _resolve_segment(arrow: Arrow, origin: Vector3, end: Vector3, now: float,
		contact_time: float, elapsed: float) -> bool:
	var travel := end - origin
	var radius := float(arrow.spec.get("hit_radius", TARGET_RADIUS))
	var left := floori((minf(origin.x, end.x) - radius) / CELL_SIZE)
	var right := floori((maxf(origin.x, end.x) + radius) / CELL_SIZE)
	var near := floori((minf(origin.z, end.z) - radius) / CELL_SIZE)
	var far := floori((maxf(origin.z, end.z) + radius) / CELL_SIZE)
	var level := is_zero_approx(travel.y)
	while true:
		var first := INF
		var hit: Unit
		for x in range(left, right + 1):
			for z in range(near, far + 1):
				var cell := Vector2i(x, z)
				if not _cells.has(cell):
					continue
				for target: Unit in _cells[cell]:
					if target.team == arrow.team or target.team == 0 or target.health <= 0 or arrow.pierced.has(target):
						continue
					var base := 0.0 if target.mounted_pose else target.position.y
					var height := origin.y - base
					var top := 1.9 if target.mounted_pose else 1.14
					var along: float
					if level:
						if height < 0.0 or height > top:
							continue
						along = _contact(origin - target.position, travel, radius)
					else:
						along = _arc_contact(origin - target.position, travel, height, top, radius)
					if along < first:
						first = along
						hit = target
		if hit == null:
			return true
		arrow.position = origin + travel * first
		var velocity := arrow.velocity
		if elapsed > 0.0:
			var touch := lerpf(contact_time, elapsed, first)
			velocity.y -= arrow.gravity * touch
		if _resolve(arrow, hit, now, velocity) or arrow.penetration == 0:
			return false
		arrow.pierced[hit] = true
		arrow.penetration -= 1
	return true


static func _contact(offset: Vector3, travel: Vector3, radius: float) -> float:
	offset.y = 0.0
	var c := offset.length_squared() - radius * radius
	if c <= 0.0:
		return 0.0
	var along := offset.dot(travel)
	if along >= 0.0:
		return INF
	var size := travel.length_squared()
	var discriminant := along * along - size * c
	if discriminant < 0.0:
		return INF
	var contact := (-along - sqrt(discriminant)) / size
	return contact if contact <= 1.0 else INF


# Intersect the swept segment with the height slab before testing the
# horizontal cylinder, allowing descending shots to enter from above.
static func _arc_contact(offset: Vector3, travel: Vector3, height: float, top: float, radius: float) -> float:
	var enter := 0.0
	var leave := 1.0
	if absf(travel.y) > 0.000001:
		var bottom_time := -height / travel.y
		var top_time := (top - height) / travel.y
		enter = maxf(0.0, minf(bottom_time, top_time))
		leave = minf(1.0, maxf(bottom_time, top_time))
	elif height < 0.0 or height > top:
		return INF
	if enter > leave:
		return INF
	var along := _contact(offset + travel * enter, (travel * (leave - enter)).slide(Vector3.UP), radius)
	return enter + along * (leave - enter) if along < INF else INF


func _resolve(arrow: Arrow, target: Unit, now: float, contact_velocity: Vector3) -> bool:
	var direction := arrow.velocity.slide(Vector3.UP) / arrow.speed if arrow.speed > 0.0 else Vector3.ZERO
	var guard_before := target.shot_guard
	var health_before := target.health
	var blocked := target.block_projectile(direction, arrow.spec.block, arrow.spec.guard_cost)
	var reaction: Dictionary = {}
	if blocked:
		var on_block: Dictionary = arrow.spec.get("on_block", {})
		reaction = target.react_to_projectile_block(direction, guard_before, on_block)
	var weights: Dictionary = arrow.spec.get("damage_weights", {})
	var multiplier := 1.0
	if not blocked and arrow.spec.get("category") == &"arrow" and arrow.spec.height_mode != &"low":
		var descends := arrow.velocity.y < 0.0 or (not weights.is_empty() and bool(arrow.spec.get("descending_only", false)))
		multiplier = target.saddle_arrow_multiplier(direction, arrow.gravity > 0.0 and descends)
	hit_total += 1
	var event := {"position": arrow.position, "velocity": contact_velocity, "target": target, "blocked": blocked,
		"kind": arrow.kind, "time": now, "deflected": multiplier < 1.0, "hit_id": hit_total,
		"source_team": arrow.team, "direct_hp_loss": 0, "guard_before": guard_before,
		"guard_after": target.shot_guard, "block_reaction": reaction.get("kind", &""),
		"block_reaction_seq": reaction.get("seq", 0), "hp_before": health_before}
	hit_events.append(event)
	if blocked:
		return true
	if not weights.is_empty():
		resolve_contact_effects(arrow, target, now, multiplier, direction)
		event.direct_hp_loss = maxi(0, health_before - target.health)
		return false
	var control := CombatControl.State.NONE
	var interrupt := false
	target.statuses.clock = target.clock
	for effect: Dictionary in arrow.spec.on_hit:
		match effect.effect:
			&"burst_stagger":
				if not target.presents_shot_shield(direction) and arrow.burst != null:
					var count := int(arrow.burst.hits.get(target, 0)) + 1
					arrow.burst.hits[target] = count
					if count == int(effect.count):
						control = effect.control
			&"hit_threshold":
				var count := target.statuses.count_in_window(effect.counter, effect.window)
				if count >= int(effect.count) and target.clock + 0.000001 >= target.statuses.until(effect.lockout):
					target.statuses.apply(effect.lockout, effect.retrigger)
					target.statuses.apply(effect.status, effect.duration, effect.params)
					control = effect.control
			&"apply_status":
				target.statuses.apply(effect.status, effect.duration, effect.params)
			&"interrupt_sprint":
				interrupt = target.move_speed >= float(effect.speed) or target.action == Unit.Action.RUN \
					or target.foot_sprint_weight > 0.0001 or target.sprinting
				if interrupt:
					control = effect.control
					target.recoil = Vector3.ZERO
					target.foot_sprint_weight = 0.0
					target.move_speed = minf(target.move_speed, target.walk_speed)
	if multiplier < 1.0 and control == CombatControl.State.STAGGER_WEAK:
		control = CombatControl.State.NONE
	var category_factor := target.arrow_category_multiplier() if arrow.spec.get("category") == &"arrow" else 1.0
	var direct_factor := multiplier * category_factor
	target.arrow_damage(maxi(1, roundi(arrow.damage * direct_factor)) if direct_factor != 1.0 else arrow.damage, direction, control)
	event.direct_hp_loss = maxi(0, health_before - target.health)
	if interrupt and target.health > 0:
		sprint_interrupted.emit(target)
	return false


func _release(index: int) -> void:
	var arrow := _active[index]
	_active[index] = _active.back()
	_active.pop_back()
	arrow.alive = false
	arrow.burst = null
	if arrow.cast != null:
		_cast_arrows -= 1
		arrow.cast = null
	var count := int(_teams[arrow.team]) - 1
	if count == 0:
		_teams.erase(arrow.team)
	else:
		_teams[arrow.team] = count
	_free.append(arrow)


func _draw() -> void:
	var visible_count := 0
	for arrow in _active:
		if arrow.draw_bolt:
			_instances.set_instance_transform(visible_count, Transform3D(arrow.basis, arrow.position - arrow.basis.z * 0.25))
			visible_count += 1
	for contact in ground_contacts:
		_instances.set_instance_transform(visible_count, contact)
		visible_count += 1
	if _instances.visible_instance_count != visible_count:
		_instances.visible_instance_count = visible_count


func _ground_effects(arrow: Arrow, now: float) -> void:
	var cast := arrow.cast
	if cast == null or cast.spawned_zone:
		return
	var effects: Array = arrow.spec.get("on_ground", [])
	for effect: Dictionary in effects:
		if effect.effect == &"spawn_hazard":
			cast.spawned_zone = true
			cast.zone.first_contact = arrow.position
			hazards.spawn_zone(cast.zone, arrow.team, cast.id, now, effect)
			return


func resolve_contact_effects(arrow: Arrow, target: Unit, now: float, multiplier: float, direction: Vector3) -> void:
	var effects: Array = arrow.spec.on_hit
	var root_effect: Dictionary = {}
	for effect: Dictionary in effects:
		if effect.effect == &"chain_burst":
			var filter: Dictionary = effect.filter
			if filter.is_empty() or target.matches_effect_filter(filter):
				root_effect = effect
	var components := {}
	var weights: Dictionary = arrow.spec.damage_weights
	for tag: StringName in weights:
		components[tag] = arrow.damage * float(weights[tag])
	var root_at := target.position
	if target.apply_tagged_damage(components, arrow.team, direction, CombatControl.State.NONE, 1.0, multiplier, 0.0,
			{"category": arrow.spec.get("category", &"")}) <= 0:
		return
	if target.health > 0:
		for effect: Dictionary in effects:
			if effect.effect == &"damage_over_time":
				Statuses.apply_dot(target.statuses, effect, arrow.team, multiplier)
	var cast := arrow.cast
	if cast != null and not root_effect.is_empty() and not cast.recipients.has(target) \
			and _reserve_source(cast, target, 0, root_effect):
		_emit_burst(cast, arrow.team, root_effect, root_at, root_at, 0, now)


func _reserve_source(cast: Cast, source: Unit, depth: int, effect: Dictionary) -> bool:
	if cast.sources.has(source) or cast.sources.size() >= int(effect.max_emitters):
		return false
	cast.sources[source] = depth
	return true


func _emit_burst(cast: Cast, team: int, effect: Dictionary, at: Vector3, parent: Vector3, depth: int, now: float) -> void:
	var radius := float(effect.radius)
	var candidates: Array[Dictionary] = []
	for x in range(floori((at.x - radius) / CELL_SIZE), floori((at.x + radius) / CELL_SIZE) + 1):
		for z in range(floori((at.z - radius) / CELL_SIZE), floori((at.z + radius) / CELL_SIZE) + 1):
			var cell := Vector2i(x, z)
			if not _cells.has(cell):
				continue
			for target: Unit in _cells[cell]:
				if target.health <= 0 or target.team == team or target.team == 0 \
						or cast.sources.has(target) or cast.recipients.has(target):
					continue
				var distance := (target.position - at).slide(Vector3.UP).length_squared()
				if distance <= radius * radius + 0.000001:
					candidates.append({"unit": target, "distance": distance, "order": _target_order[target]})
	candidates.sort_custom(GroundTarget.near_first)
	var count := mini(candidates.size(), int(effect.max_victims_per_emission))
	var victims: Array[Unit] = []
	for i in count:
		var target: Unit = candidates[i].unit
		cast.recipients[target] = depth + 1
		victims.append(target)
		var factor: float = area_factor.call(target) if area_factor.is_valid() else 1.0
		target.apply_tagged_damage(effect.damage, team, target.position - at, effect.get("control", CombatControl.State.NONE),
			factor, 1.0, effect.get("push_override", 0.0))
		if target.health <= 0:
			continue
		Statuses.apply_dot(target.statuses, effect.get("dot", {}), team)
		if depth < int(effect.max_hops) and _reserve_source(cast, target, depth + 1, effect):
			_queue_burst(cast, target, team, effect, at, depth + 1, now)
	impact_effect_total += 1
	impact_effect_events.append({"effect": &"chain_burst", "cast_id": cast.id, "depth": depth,
		"position": at, "from": parent, "radius": radius, "victim_count": count, "victims": victims, "time": now,
		"fx_style": effect.get("fx_style", &"")})


func _queue_burst(cast: Cast, source: Unit, team: int, effect: Dictionary, parent: Vector3, depth: int, now: float) -> void:
	if delayed_count == DELAYED_CAPACITY:
		delayed_overflow += 1
		return
	var delay := float(effect.get("hop_delay", 0.0))
	delayed_bursts[delayed_count] = {"cast": cast, "source": source, "source_pos": source.position,
		"from": parent, "team": team, "effect": effect, "depth": depth, "born": now, "due": now + delay}
	delayed_count += 1


func _step_delayed(now: float) -> void:
	# 移走到期项后再结算，零延时项也能按入队次序处理。
	var i := 0
	while i < delayed_count:
		var entry: Dictionary = delayed_bursts[i]
		if now + 0.000001 < float(entry.due):
			i += 1
			continue
		delayed_count -= 1
		for j in range(i, delayed_count):
			delayed_bursts[j] = delayed_bursts[j + 1]
		delayed_bursts[delayed_count] = {}
		var unit: Unit = entry.source
		var at: Vector3 = entry.source_pos
		if is_instance_valid(unit):
			at = unit.death_position if unit.health <= 0 and unit.death_position != Vector3.INF else unit.position
		_emit_burst(entry.cast, entry.team, entry.effect, at, entry.from, entry.depth, now)
