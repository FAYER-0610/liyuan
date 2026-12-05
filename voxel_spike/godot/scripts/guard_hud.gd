extends Control
## 武将格挡值“盾弧”（Claude 设计）：准星左右两道弧，从上往下消耗、从下往上回满。
## 和小兵头顶的白色直条刻意区分：弧形、居中、带刻度，挡下时闪亮外扩，破防时碎裂。

const Stage = preload("res://scripts/stage.gd")
const CombatControl = preload("res://scripts/control.gd")

const INK := Color("#1b120e")
const IVORY := Color("#f4ecd6")
const BRIGHT := Color("#fff1c2")
const EMBER := Color("#ffae42")
const RUST := Color("#b8471a")
const RADIUS := 27.0
const WIDTH := 4.0
const SPAN := deg_to_rad(104.0)
const SEGMENTS := 28
const SHATTER_TIME := 0.5

var host: Node3D
var _alpha := 0.0
var review := "--hud-review=1" in OS.get_cmdline_user_args()
var _review_done := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	if host == null or not is_instance_valid(host) or host.hero == null:
		return
	var hero = host.hero
	var clock: float = host.clock
	if review:
		_review(hero)
	var full: bool = hero.guard_value >= hero.guard_max - 0.01
	var broken: bool = hero.control_state == CombatControl.State.GUARD_BREAK
	var target := 0.0
	if hero.guard_pressed or broken or clock - hero.last_guard_break_at < SHATTER_TIME:
		target = 1.0
	elif not full or clock - hero.guard_hit_at < 1.0:
		target = 0.75
	_alpha = move_toward(_alpha, target, delta * (8.0 if target > _alpha else 2.5))
	queue_redraw()


func _draw() -> void:
	if host == null or not is_instance_valid(host) or host.hero == null or _alpha <= 0.001:
		return
	var hero = host.hero
	var clock: float = host.clock
	var center := (get_viewport_rect().size * Stage.RETICLE_SCREEN).round() + Vector2(0.5, 0.5)
	var share := clampf(hero.guard_value / maxf(hero.guard_max, 1.0), 0.0, 1.0)
	var broken: bool = hero.control_state == CombatControl.State.GUARD_BREAK
	var since_hit: float = clock - hero.guard_hit_at
	var since_break: float = clock - hero.last_guard_break_at
	var kick := 4.0 * clampf(1.0 - since_hit / 0.16, 0.0, 1.0)
	var radius := RADIUS + kick
	var a := _alpha
	if since_break >= 0.0 and since_break < SHATTER_TIME:
		_shatter(center, since_break / SHATTER_TIME, a)
	if broken:
		# 破防期间：只剩暗色残弧，慢闪。
		var pulse := 0.35 + 0.25 * absf(sin(clock * 6.0))
		for side: float in [-1.0, 1.0]:
			_arc(center, radius, side, 0.0, 1.0, WIDTH + 3.0, Color(INK, 0.55 * a))
			_dashed(center, radius, side, Color(RUST, pulse * a))
		return
	var flash := clampf(1.0 - since_hit / 0.2, 0.0, 1.0)
	var low := share < 0.3
	var color := IVORY.lerp(EMBER, 0.85 if low else 0.0).lerp(BRIGHT, flash)
	if low:
		color.a = 0.75 + 0.25 * absf(sin(clock * 9.0))
	for side: float in [-1.0, 1.0]:
		_arc(center, radius, side, 0.0, 1.0, WIDTH + 3.0, Color(INK, 0.6 * a))
		_arc(center, radius, side, 0.0, 1.0, WIDTH, Color(0.30, 0.28, 0.26, 0.55 * a))
		_arc(center, radius, side, 0.0, share, WIDTH, Color(color, color.a * a))
		# 三道刻度：25%、50%、75%。
		for mark in [0.25, 0.5, 0.75]:
			var angle := _angle(side, mark)
			var direction := Vector2(cos(angle), sin(angle))
			draw_line(center + direction * (radius - WIDTH * 0.5 - 1.0), center + direction * (radius + WIDTH * 0.5 + 1.0), Color(INK, 0.9 * a), 1.5)
	# 正在举盾：上方加一道“盾檐”。
	if hero.guard_pressed:
		var top := center + Vector2(0, -radius - 7.0)
		draw_line(top + Vector2(-7, 0), top + Vector2(7, 0), Color(INK, 0.8 * a), 4.0)
		draw_line(top + Vector2(-6, 0), top + Vector2(6, 0), Color(color, a), 2.0)


## side=-1 为左弧，+1 为右弧。t=0 在弧的最下端，t=1 在最上端，所以填充从下往上。
## 屏幕 y 向下：右弧以 0 为中心，左弧以 PI 为中心，上下各 SPAN/2。
func _angle(side: float, t: float) -> float:
	if side > 0.0:
		return SPAN * 0.5 - SPAN * t
	return PI - SPAN * 0.5 + SPAN * t


func _arc(center: Vector2, radius: float, side: float, from: float, to: float, width: float, color: Color) -> void:
	if to <= from:
		return
	var points := PackedVector2Array()
	var steps := maxi(2, int(SEGMENTS * (to - from)) + 1)
	for i in steps + 1:
		var angle := _angle(side, lerpf(from, to, float(i) / steps))
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	draw_polyline(points, color, width, true)


func _dashed(center: Vector2, radius: float, side: float, color: Color) -> void:
	for i in 5:
		var start := i / 5.0 + 0.04
		_arc(center, radius, side, start, start + 0.11, WIDTH * 0.7, color)


func _shatter(center: Vector2, p: float, a: float) -> void:
	var fade := (1.0 - p) * a
	for side: float in [-1.0, 1.0]:
		for i in 6:
			var t := (i + 0.5) / 6.0
			var angle := _angle(side, t)
			var direction := Vector2(cos(angle), sin(angle))
			var spin: float = (p * 2.6 + i * 0.7) * side
			var at := center + direction * (RADIUS + p * (26.0 + 9.0 * (i % 3))) + Vector2(0, p * p * 18.0)
			var tangent := Vector2(-direction.y, direction.x).rotated(spin) * 5.0
			draw_line(at - tangent, at + tangent, Color(INK, 0.8 * fade), WIDTH + 2.0)
			draw_line(at - tangent, at + tangent, Color(EMBER.lerp(IVORY, 1.0 - p), fade), WIDTH)


## 录屏评审：举盾挨四下 → 低格挡 → 破防 → 回复；顺带给几个单位掉血和扣格挡，检查头顶条。
func _review(hero) -> void:
	var at: float = host.raw_clock
	if at >= 2.0 and at < 9.5:
		hero.guard_pressed = true
	for moment: float in [3.0, 3.9, 4.8, 5.7, 6.6]:
		if at >= moment and not _review_done.has(moment):
			_review_done[moment] = true
			hero._spend_guard(CombatControl.State.STAGGER, Vector3.BACK, 0.0, 1.5)
	if at >= 3.0 and not _review_done.has("bars"):
		_review_done["bars"] = true
		for i in mini(6, host.allies.size()):
			var ally = host.allies[i]
			ally.health -= 20 + i * 15
			if i % 2 == 0:
				ally.guard_value = ally.guard_max * 0.25
				ally.guard_hit_at = host.clock
		for i in mini(4, host.enemies.size()):
			host.enemies[i].health = maxi(1, host.enemies[i].health - 10 - i * 12)
