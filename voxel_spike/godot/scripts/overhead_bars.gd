extends Control
## 头顶血条（Claude 设计）。我方钴蓝、敌方朱红、守将加金边和菱形标；
## 有格挡值的单位在血条下方加一道白色格挡条。只读单位状态，不改战斗逻辑。

const Unit = preload("res://scripts/unit.gd")
const CombatControl = preload("res://scripts/control.gd")

const INK := Color("#1b120e")
const ALLY := Color("#4f8ae0")
const ALLY_DEEP := Color("#24467f")
const ENEMY := Color("#d8492e")
const ENEMY_DEEP := Color("#6e1d12")
const GOLD := Color("#f2c46b")
const GUARD := Color("#f6f1e2")
const GHOST := Color("#fff1c2")
const BREAK := Color("#ff7a3d")
const SHOT_BG := Color("#1E2630")
const SHOT_BROKEN := Color("#FF5A2A")
const SHOT_BROKEN_DIM := Color("#5C1B12")
const SHOT_BREAK_FLASH := Color("#7CE8FF")
const SHOT_FILL := Color("#7EC8F2")
const SHOT_DIM := Color("#FF9B26")
const SHOT_LIGHT := Color("#FFD166")
const SHOT_SPENT := Color("#E8F6FF")
const SHOT_FLASH := Color("#F4FAFF")
const SHOT_HIGHLIGHT := Color("#D6F0FF")
const SHOT_EMBER := Color("#FFE14D")
const MAX_DISTANCE := 42.0
const BAR_METRES := 0.92
const GHOST_DELAY := 0.35
const GHOST_RATE := 0.9

var host: Node3D
var _tops := {}
var _ghost := {}
var _ghost_at := {}
var _last_hp := {}
var _hurt_at := {}
var measure_shot_strips := false
var shot_strip_draws: Dictionary = {}
var shot_strip_usecs := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if measure_shot_strips:
		shot_strip_draws.clear()
		shot_strip_usecs = 0
	if host == null or not is_instance_valid(host) or host.stage == null:
		return
	var camera: Camera3D = host.stage.camera
	if camera == null or not camera.is_inside_tree():
		return
	var view := get_viewport_rect().size
	var focal := view.y * 0.5 / tan(deg_to_rad(camera.fov) * 0.5)
	var clock: float = host.clock
	var eye := camera.global_position
	var order: Array = []
	for unit in host.units:
		if unit == host.hero or not unit.visible or unit.max_health <= 0:
			continue
		_track(unit, clock)
		if unit.health <= 0:
			continue
		var top := _top(unit)
		var distance := eye.distance_to(top)
		if distance > MAX_DISTANCE or camera.is_position_behind(top):
			continue
		var screen := camera.unproject_position(top)
		if screen.x < -60.0 or screen.x > view.x + 60.0 or screen.y < -30.0 or screen.y > view.y + 30.0:
			continue
		order.append([distance, unit, screen])
	# 远的先画，近的压在上面。
	order.sort_custom(func(a, b): return a[0] > b[0])
	for entry in order:
		_bar(entry[1], entry[2], entry[0], focal, clock)


func _bar(unit: Unit, at: Vector2, distance: float, focal: float, clock: float) -> void:
	var ally: bool = unit.team > 0
	var boss: bool = unit.commander
	var pixels := focal / maxf(distance, 0.5)
	var width := clampf(BAR_METRES * (1.35 if boss else 1.0) * pixels, 26.0, 74.0 if boss else 58.0)
	var height := 5.0 if width > 40.0 else 4.0
	var fade := 1.0 - smoothstep(MAX_DISTANCE * 0.7, MAX_DISTANCE, distance)
	var ratio := clampf(float(unit.health) / float(unit.max_health), 0.0, 1.0)
	var calm: bool = ally and ratio >= 0.999 and unit.guard_value >= unit.guard_max and clock - unit.guard_hit_at > 1.2
	if calm:
		fade *= 0.55
	var hurt := clampf(1.0 - (clock - float(_hurt_at.get(unit, -INF))) / 0.25, 0.0, 1.0)
	var origin := (at + Vector2(-width * 0.5, -10.0 - height)).round()
	var frame := Rect2(origin - Vector2(1, 1), Vector2(width + 2.0, height + 2.0))
	var has_guard: bool = unit.guard_max > 0.0
	var guard_h := 3.0 if width > 40.0 else 2.0
	if has_guard:
		frame.size.y += guard_h + 1.0
	var show_shot := _show_shot_strip(unit)
	var shot_offset := height + 1.0 + (guard_h + 1.0 if has_guard else 0.0)
	var melee_frame := frame
	if show_shot:
		frame.size.y += guard_h + 1.0
	draw_rect(frame.grow(1.0), Color(INK, 0.55 * fade))
	draw_rect(frame, Color(INK, 0.92 * fade))
	var deep := ALLY_DEEP if ally else ENEMY_DEEP
	draw_rect(Rect2(origin, Vector2(width, height)), Color(deep, 0.9 * fade))
	var ghost: float = _ghost.get(unit, ratio)
	if ghost > ratio:
		draw_rect(Rect2(origin + Vector2(width * ratio, 0), Vector2(width * (ghost - ratio), height)), Color(GHOST, 0.85 * fade))
	var fill := (ALLY if ally else ENEMY).lerp(Color.WHITE, hurt * 0.6)
	draw_rect(Rect2(origin, Vector2(width * ratio, height)), Color(fill, fade))
	# 顶部一道细高光，体素风的“厚度”。
	draw_rect(Rect2(origin, Vector2(width * ratio, 1.0)), Color(1, 1, 1, 0.28 * fade))
	if has_guard:
		_guard_strip(unit, origin + Vector2(0, height + 1.0), width, guard_h, fade, clock)
	if show_shot:
		_shot_strip(unit, origin + Vector2(0, shot_offset), width, guard_h, fade)
	if boss:
		_diamond(origin + Vector2(-5.0, (melee_frame.size.y - 2.0) * 0.5), 4.5, fade)
		draw_rect(frame.grow(1.0), Color(GOLD, 0.8 * fade), false, 1.0)


func _guard_strip(unit, origin: Vector2, width: float, h: float, fade: float, clock: float) -> void:
	var broken: bool = unit.control_state == CombatControl.State.GUARD_BREAK
	var share := clampf(unit.guard_value / unit.guard_max, 0.0, 1.0)
	var since: float = clock - unit.guard_hit_at
	if broken:
		var blink := 0.45 + 0.45 * absf(sin(clock * 14.0))
		draw_rect(Rect2(origin, Vector2(width, h)), Color(BREAK, blink * fade))
		return
	draw_rect(Rect2(origin, Vector2(width, h)), Color(0.16, 0.14, 0.13, 0.95 * fade))
	var flash := clampf(1.0 - since / 0.18, 0.0, 1.0)
	var color := GUARD.lerp(GHOST, flash)
	if share < 0.3:
		color = color.lerp(BREAK, 0.55)
	draw_rect(Rect2(origin, Vector2(width * share, h)), Color(color, minf(1.0, fade * 1.6)))


func _show_shot_strip(unit: Unit) -> bool:
	return unit.shot_guard_max > 0.0 and (unit.guard_max <= 0.0 or unit.shot_shield_broken() \
		or unit.shot_guard < unit.shot_guard_max - 0.01 or unit.clock - unit.shot_guard_hit_at <= 2.5)


func _shot_strip(unit: Unit, origin: Vector2, width: float, h: float, fade: float) -> void:
	var started := Time.get_ticks_usec() if measure_shot_strips else 0
	var share := clampf(unit.shot_guard / unit.shot_guard_max, 0.0, 1.0)
	var since := unit.clock - unit.shot_guard_hit_at
	var flash := clampf(1.0 - since / 0.18, 0.0, 1.0)
	var box := Rect2(origin, Vector2(width, h))
	draw_rect(Rect2(origin - Vector2.DOWN, Vector2(width, 1.0)), Color(INK, fade))
	var broken := unit.shot_shield_broken()
	if broken:
		var segment := (width - 6.0) / 4.0
		draw_rect(box, Color(INK, fade))
		var color := Color(SHOT_BROKEN if fposmod(unit.clock - unit.shot_break_at, 1.0 / 6.0) < 1.0 / 12.0
			else SHOT_BROKEN_DIM, fade)
		for i in 4:
			draw_rect(Rect2(origin + Vector2(i * (segment + 2.0), 0.0), Vector2(segment, h)), color)
		var break_flash := clampf(1.0 - (unit.clock - unit.shot_break_at) / 0.12, 0.0, 1.0)
		if break_flash > 0.0:
			draw_rect(box.grow(1.0), Color(SHOT_BREAK_FLASH, fade * break_flash), false, 1.0)
	else:
		draw_rect(box, Color(SHOT_BG, 0.95 * fade))
		var fill := SHOT_FILL
		if share > 0.0 and share < 0.30:
			fill = SHOT_DIM.lerp(SHOT_LIGHT, 0.5 + 0.5 * sin(unit.clock * TAU * 5.0))
		var span := width * share
		var ghost := width * clampf(unit.shot_block_guard_before / unit.shot_guard_max - share, 0.0, 1.0)
		if flash > 0.0 and ghost > 0.0:
			draw_rect(Rect2(origin + Vector2(span, 0.0), Vector2(ghost, h)), Color(SHOT_SPENT, flash * fade))
		if span > 0.0:
			draw_rect(Rect2(origin, Vector2(span, h)), Color(fill.lerp(SHOT_FLASH, flash), fade))
			if h > 2.0:
				draw_rect(Rect2(origin, Vector2(span, 1.0)), Color(SHOT_HIGHLIGHT, fade))
		if span > 0.0 and unit.statuses.param(Unit.SHOT_RECOVERY, &"fx_style", &"") == &"smolder":
			var hot := SHOT_DIM if fposmod(unit.clock, 0.25) < 0.125 else SHOT_EMBER
			var ember := minf(2.0, span)
			draw_rect(Rect2(origin + Vector2(span - ember, 0.0), Vector2(ember, h)), Color(hot, fade))
	if measure_shot_strips:
		var previous: Dictionary = shot_strip_draws.get(unit, {})
		shot_strip_draws[unit] = {"count": int(previous.get("count", 0)) + 1,
			"fill_px": width * share, "width": width, "segments": 4 if broken else 0, "flash": flash}
		shot_strip_usecs += Time.get_ticks_usec() - started


func _diamond(center: Vector2, r: float, fade: float) -> void:
	var points := PackedVector2Array([center + Vector2(0, -r - 1), center + Vector2(r + 1, 0), center + Vector2(0, r + 1), center + Vector2(-r - 1, 0)])
	draw_colored_polygon(points, Color(INK, fade))
	points = PackedVector2Array([center + Vector2(0, -r), center + Vector2(r, 0), center + Vector2(0, r), center + Vector2(-r, 0)])
	draw_colored_polygon(points, Color(GOLD, fade))


func _track(unit, clock: float) -> void:
	var ratio := clampf(float(unit.health) / float(maxi(unit.max_health, 1)), 0.0, 1.0)
	var last: int = _last_hp.get(unit, unit.health)
	if unit.health < last:
		_hurt_at[unit] = clock
		if not _ghost.has(unit) or _ghost[unit] < float(last) / float(unit.max_health):
			_ghost[unit] = float(last) / float(unit.max_health)
		_ghost_at[unit] = clock + GHOST_DELAY
	_last_hp[unit] = unit.health
	if _ghost.has(unit):
		if unit.health > last or _ghost[unit] <= ratio:
			_ghost[unit] = ratio
		elif clock >= _ghost_at[unit]:
			_ghost[unit] = maxf(ratio, _ghost[unit] - GHOST_RATE * get_process_delta_time())


func _top(unit) -> Vector3:
	var head: Node3D = unit.parts.get("head")
	if head == null:
		return unit.global_position + Vector3.UP * 1.9
	if not _tops.has(unit):
		var lift := 0.35
		if head is MeshInstance3D:
			lift = (head as MeshInstance3D).get_aabb().end.y * head.scale.y
		_tops[unit] = lift + 0.12
	return head.global_position + Vector3.UP * float(_tops[unit])
