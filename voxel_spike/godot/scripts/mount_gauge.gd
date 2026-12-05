extends Control

const RADIUS := 28.0
const WIDTH := 2.0
const FLASH_TIME := 0.30
const PIXEL := 2.0
const ICON := [
	"   #   #    ",
	"   ##  ##   ",
	"   #+###++# ",
	"  #+++++++##",
	"  #+*++++++#",
	"  #++#+++++#",
	" #+++++##++#",
	" #++++# +++#",
	"##++++# +++#",
	"#*+++## +++#",
	"#####   +++#",
	"       #+++#",
	"       #####",
]

var stamina := 100.0
var sprinting := false
var cooldown := 0.0
var clock := 0.0
var flash := 0.0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_process(false)


func update_status(amount: float, boost: bool, remaining: float) -> void:
	if stamina > 0.0 and amount <= 0.0:
		flash = FLASH_TIME
	if amount == stamina and boost == sprinting and remaining == cooldown:
		return
	stamina = amount
	sprinting = boost
	cooldown = remaining
	set_process(sprinting or flash > 0.0)
	queue_redraw()


func _process(delta: float) -> void:
	clock += delta
	flash = maxf(0.0, flash - delta)
	if not sprinting and flash == 0.0:
		set_process(false)
	queue_redraw()


func _draw() -> void:
	var dim := cooldown > 0.0
	var ink := Color("#f9f7e8")
	var edge := Color("#372d24")
	var coat := Color("#d7ae75")
	var shine := Color("#fff0bf")
	if dim or stamina <= 0.0:
		edge = Color("#303337")
		coat = Color("#7d8589") if not dim else Color("#51555b")
		shine = Color("#b8bec0") if not dim else Color("#787c80")
	if flash > 0.0:
		var pulse := (flash / FLASH_TIME) * (0.6 + 0.4 * sin(clock * 44.0))
		coat = coat.lerp(ink, pulse)
	draw_circle(Vector2.ZERO, RADIUS + 5.0, Color("#1c211de6"))
	draw_arc(Vector2.ZERO, RADIUS, 0.0, TAU, 64, Color("#697066"), WIDTH, true)
	var start := -PI * 0.5 + TAU * (1.0 - stamina / 100.0)
	if stamina > 0.0:
		if sprinting:
			draw_arc(Vector2.ZERO, RADIUS, start, PI * 1.5, 64, Color(ink, 0.24 + 0.09 * sin(clock * 15.0)), 6.0, true)
		draw_arc(Vector2.ZERO, RADIUS, start, PI * 1.5, 64, Color(ink, 0.48 if dim else 1.0), WIDTH, true)
	for y in ICON.size():
		for x in ICON[y].length():
			var cell: String = ICON[y][x]
			if cell == " ":
				continue
			var color := edge if cell == "#" else (coat if cell == "+" else shine)
			draw_rect(Rect2(Vector2(x - 6, y - 7) * PIXEL, Vector2.ONE * PIXEL), color)
	var font := ThemeDB.fallback_font
	var key := str(ceili(cooldown)) if dim else "B"
	var label_size := 22 if dim else 10
	if dim:
		draw_circle(Vector2.ZERO, 13.0, Color("#1c211dcc"))
	var label_width := font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x
	draw_string(font, Vector2(-label_width * 0.5, 7.0 if dim else 23.0), key, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, ink)
