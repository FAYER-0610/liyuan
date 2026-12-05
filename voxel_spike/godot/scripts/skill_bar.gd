extends Control

const Skills = preload("res://scripts/skills.gd")
const KEYS := ["q", "e", "t"]
const SIZE := Vector2(57, 63)
const GAP := 9.0
const GOLD := Color("#f1d99d")
const IVORY := Color("#f6ecd4")
const RED := Color("#d95635")
const SAND := Color("#fab05e")
const INK := Color("#191d18")

var cooldowns := {}
var riding := false
var leap_left := 0.0
var leap_duration := 1.0
var clock := 0.0
var empowered := false


func update_status(at: float, times: Dictionary, on_horse: bool, leap: float, leap_total: float, aura: bool) -> void:
	clock = at
	cooldowns = times
	riding = on_horse
	leap_left = leap
	leap_duration = leap_total
	empowered = aura
	show()
	queue_redraw()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	for index in KEYS.size():
		var key: String = KEYS[index]
		var offset := Vector2(index * (SIZE.x + GAP), 0)
		var center := offset + Vector2(SIZE.x * 0.5, 26)
		var disabled := riding and index > 0
		var left := leap_left if riding and index == 0 else float(cooldowns.get(key, 0.0))
		var total := leap_duration if riding and index == 0 else float(Skills.COOLDOWNS[key])
		var pulse := 0.74 + 0.19 * sin(clock * 2.3 + 0.61 * index)
		var ready := left <= 0.0 and not disabled
		var border := Color("#57554a") if disabled else (Color(GOLD, pulse) if ready else Color("#9a8460"))
		if empowered and index == 2:
			border = SAND
		draw_rect(Rect2(offset + Vector2(2, 3), SIZE), Color("#0d120dc6"))
		draw_rect(Rect2(offset, SIZE), Color("#2c2721ed") if not disabled else Color("#292a26db"))
		draw_rect(Rect2(offset + Vector2(4, 4), Vector2(49, 43)), Color("#372b23cb"))
		draw_rect(Rect2(offset + Vector2(4, 47), Vector2(49, 1)), Color(border, 0.48))
		draw_rect(Rect2(offset, SIZE), border, false, 1.0)
		if ready or (empowered and index == 2):
			draw_line(offset + Vector2(7, 1), offset + Vector2(50, 1), Color(border, 0.73), 2.0)
		_icon(index, center, disabled)
		if disabled:
			draw_line(center + Vector2(-9, 10), center + Vector2(9, -10), Color("#8c8a7f"), 1.0, true)
		elif left > 0.0:
			_sector(center, clampf(left / total, 0.0, 1.0))
			var count := "%d" % ceili(left)
			var width := font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
			var baseline := center + Vector2(-width * 0.5, 7)
			draw_string_outline(font, baseline, count, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, 5, INK)
			draw_string(font, baseline, count, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, IVORY)
		draw_string(font, offset + Vector2(8, 59), key.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
			Color("#929185") if disabled else GOLD)
		if empowered and index == 2:
			draw_string(font, offset + Vector2(32, 59), "+", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, SAND)


func _sector(center: Vector2, fraction: float) -> void:
	var fill := PackedVector2Array([center])
	var slices := maxi(2, ceili(fraction * 40.0))
	for i in range(slices + 1):
		var angle := -PI * 0.5 + TAU * fraction * float(i) / slices
		fill.append(center + Vector2.from_angle(angle) * 20.7)
	draw_colored_polygon(fill, Color("#141610cf"))
	draw_line(center, fill[-1], Color("#f2d291ae"), 1.0, true)


func _icon(index: int, center: Vector2, disabled: bool) -> void:
	var fire := Color("#68685e") if disabled else RED
	var gleam := Color("#9a9a91") if disabled else SAND
	var edge := Color("#aaa99e") if disabled else IVORY
	match index:
		0:
			if riding:
				_mark(center, [Vector2(-14, 11), Vector2(-8, -3), Vector2(1, -13),
					Vector2(12, -13), Vector2(6, -7), Vector2(0, -7), Vector2(-4, -1),
					Vector2(5, 0), Vector2(1, 9)], gleam)
				_mark(center, [Vector2(-1, -4), Vector2(1, -7), Vector2(12, -6),
					Vector2(11, -2), Vector2(10, 3), Vector2(5, 3)], edge)
			else:
				_mark(center, [Vector2(-13, 14), Vector2(-4, 4), Vector2(-6, -1),
					Vector2(3, -7), Vector2(12, -15), Vector2(9, -3), Vector2(3, 3),
					Vector2(4, 7), Vector2(-5, 10)], fire)
				draw_polyline(PackedVector2Array([center + Vector2(-9, 10), center + Vector2(-1, 4),
					center + Vector2(-2, 0), center + Vector2(6, -6), center + Vector2(11, -13)]), edge, 2.0, true)
				draw_rect(Rect2(center + Vector2(8, 4), Vector2(3, 4)), gleam)
		1:
			draw_arc(center + Vector2(0, 1), 14.0, -1.57, 2.55, 24, gleam, 2.2, true)
			draw_arc(center + Vector2(-1, 3), 9.2, 1.42, 4.83, 20, fire, 2.5, true)
			_mark(center, [Vector2(1, -15), Vector2(10, -11), Vector2(7, -4), Vector2(6, -10)], edge)
			_mark(center, [Vector2(-10, 8), Vector2(-14, 3), Vector2(-17, 10), Vector2(-9, 14)], fire)
		2:
			_mark(center, [Vector2(-16, 9), Vector2(-11, -4), Vector2(-5, 2),
				Vector2(-3, -8), Vector2(3, -15), Vector2(7, -6), Vector2(7, 0),
				Vector2(13, -4), Vector2(16, 12), Vector2(-14, 12)], fire)
			_mark(center, [Vector2(-8, 12), Vector2(-7, 5), Vector2(-3, 5),
				Vector2(2, -7), Vector2(5, -3), Vector2(4, 5), Vector2(9, 2),
				Vector2(9, 12)], gleam)
			draw_rect(Rect2(center + Vector2(-1, 4), Vector2(4, 7)), edge)


func _mark(center: Vector2, vertices: Array[Vector2], tone: Color) -> void:
	var path := PackedVector2Array()
	for at in vertices:
		path.append(center + at)
	draw_colored_polygon(path, tone)
