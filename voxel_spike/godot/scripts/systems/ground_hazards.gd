extends RefCounted
## 只在物理帧推进。区和事件供表现层借读。

const GroundTarget = preload("res://scripts/systems/ground_target.gd")
const Statuses = preload("res://scripts/systems/statuses.gd")
const CombatControl = preload("res://scripts/control.gd")
const Unit = preload("res://scripts/unit.gd")
const CAPACITY := 8
const EVENT_CAPACITY := 64
const EPSILON := 0.000001

var active_zones: Array[Dictionary] = []
var events: Array[Dictionary] = []
var overflow := 0
var hit_total := 0
var event_total := 0


func spawn_zone(zone: Dictionary, source_team: int, cast_id: int, now: float, params: Dictionary) -> void:
	if active_zones.size() >= CAPACITY:
		overflow += 1
		return
	var dimensions: Vector2 = zone.size
	var forward: Vector3 = zone.heading
	var across := Vector3.UP.cross(forward)
	var margin := float(params.get("fear_margin", 0.0))
	var half := dimensions * 0.5 + Vector2.ONE * margin
	var extent := across.abs() * half.x + forward.abs() * half.y
	if zone.shape == &"circle":
		extent = Vector3.ONE * (dimensions.x + margin)
	var area := zone.duplicate()
	area.merge({"id": cast_id, "team": source_team, "born": now, "expires": now + float(params.duration),
		"style": params.get("style", &""), "params": params, "hit_at": {}, "fear_at": {},
		"extent": extent + Vector3.ONE * EPSILON})
	active_zones.append(area)
	_event(area, &"zone_started", now)


func step(now: float, targets: Array[Unit], previous: PackedVector3Array, area_factor: Callable) -> void:
	for index in range(active_zones.size() - 1, -1, -1):
		var zone: Dictionary = active_zones[index]
		if now + EPSILON >= float(zone.expires):
			_event(zone, &"zone_expired", now)
			active_zones.remove_at(index)
			continue
		var born := now <= float(zone.born) + EPSILON
		var center: Vector3 = zone.center
		var extent: Vector3 = zone.extent
		for i in targets.size():
			var target := targets[i]
			if target.health <= 0 or target.team == 0 or target.team == int(zone.team):
				continue
			var to := target.position
			var from := to if born or i >= previous.size() else previous[i]
			var lo := from.min(to) - center
			var hi := from.max(to) - center
			if lo.x > extent.x or hi.x < -extent.x or lo.z > extent.z or hi.z < -extent.z:
				continue
			_contact(zone, target, from, to, now, area_factor)


func _contact(zone: Dictionary, target: Unit, from: Vector3, to: Vector3, now: float, area_factor: Callable) -> void:
	var params: Dictionary = zone.params
	var key := target.get_instance_id()
	var hits: Dictionary = zone.hit_at
	var fears: Dictionary = zone.fear_at
	if now + EPSILON >= float(hits.get(key, -INF)) and GroundTarget.intersects_segment(zone, from, to):
		hits[key] = now + float(params.rehit)
		var factor: float = area_factor.call(target) if area_factor.is_valid() else 1.0
		if target.apply_tagged_damage(params.get("damage", {}), zone.team, to - Vector3(zone.center), CombatControl.State.NONE, factor) > 0:
			hit_total += 1
			if target.health > 0:
				Statuses.apply_dot(target.statuses, params.get("dot", {}), zone.team)
				var status: Dictionary = params.get("contact_status", {})
				var name: StringName = status.get("name", &"")
				var lifetime: float = status.get("duration", 0.0)
				var modifiers: Dictionary = status.get("params", {})
				if name != &"" and lifetime > 0.0:
					target.statuses.apply(name, lifetime, modifiers)
	var duration := float(params.get("fear_duration", 0.0))
	if duration > 0.0 and target.health > 0 and target.mounted_pose and target.armor_level == CombatControl.Armor.NONE \
			and now + EPSILON >= float(fears.get(key, -INF)) \
			and GroundTarget.intersects_segment(zone, from, to, params.get("fear_margin", 0.0)):
		fears[key] = now + float(params.get("fear_rehit", 0.0))
		target.statuses.apply_min_speed_factor(StringName("hazard:%d" % int(zone.id)), duration, params.get("speed_factor", 1.0))
		target.statuses.apply(&"frightened", duration, {"duration": duration})


func _event(zone: Dictionary, kind: StringName, now: float) -> void:
	if events.size() == EVENT_CAPACITY:
		events.pop_front()
	event_total += 1
	events.append({"effect": kind, "id": zone.id, "time": now, "center": zone.center,
		"heading": zone.heading, "shape": zone.shape, "size": zone.size, "style": zone.style})


func clear() -> void:
	active_zones.clear()
	events.clear()
	overflow = 0
	hit_total = 0


func crosses_tagged_zone(from: Vector3, to: Vector3, target_team: int, tag: StringName, now: float) -> bool:
	for zone: Dictionary in active_zones:
		if int(zone.team) == target_team or now < float(zone.born) or now + EPSILON >= float(zone.expires):
			continue
		var damage: Dictionary = zone.params.get("damage", {})
		if float(damage.get(tag, 0.0)) <= 0.0:
			continue
		var center: Vector3 = zone.center
		var extent: Vector3 = zone.extent
		var low := from.min(to) - center
		var high := from.max(to) - center
		if low.x <= extent.x and high.x >= -extent.x and low.z <= extent.z and high.z >= -extent.z 				and GroundTarget.intersects_segment(zone, from, to):
			return true
	return false
