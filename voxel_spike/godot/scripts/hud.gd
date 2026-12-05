extends CanvasLayer

const Stage = preload("res://scripts/stage.gd")
const MountGauge = preload("res://scripts/mount_gauge.gd")
const SkillBar = preload("res://scripts/skill_bar.gd")
const OverheadBars = preload("res://scripts/overhead_bars.gd")
const GuardHud = preload("res://scripts/guard_hud.gd")

const INK := Color("#f4f0d8")
const GOLD := Color("#fbdfa2")

var health: ProgressBar
var overhead: OverheadBars
var fx_overlay: Control
var guard_hud: GuardHud
var hp_text: Label
var objective: Label
var feedback: Label
var prompt: Label
var marquee: Label
var regiment_panel: PanelContainer
var regiment_label: Label
var message_until := 0.0
var panel: PanelContainer
var skill_bar: SkillBar
var reticle: Control
var gauge: MountGauge
var captured := true
var mounted := false


func _ready() -> void:
	var screen := Control.new()
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE

	panel = PanelContainer.new()
	panel.position = Vector2(24, 22)
	panel.custom_minimum_size = Vector2(254, 0)
	panel.add_theme_stylebox_override("panel", _box(Color("#243320e8"), Color("#819759"), 8))
	screen.add_child(panel)
	var group := VBoxContainer.new()
	group.add_theme_constant_override("separation", 5)
	panel.add_child(group)

	group.add_child(_label("LIYUAN   /   SIEGE FIELD", 18, GOLD))
	hp_text = _label("", 15, INK)
	group.add_child(hp_text)
	health = ProgressBar.new()
	health.custom_minimum_size.y = 8
	health.show_percentage = false
	health.add_theme_stylebox_override("background", _box(Color("#18241a"), Color.TRANSPARENT, 4))
	health.add_theme_stylebox_override("fill", _box(Color("#d5e587"), Color.TRANSPARENT, 4))
	group.add_child(health)
	objective = _label("", 15, INK)
	group.add_child(objective)

	# 头顶血条画在最底层，面板和提示压在它上面；武将格挡盾弧围着准星。
	overhead = OverheadBars.new()
	screen.add_child(overhead)
	screen.move_child(overhead, 0)
	fx_overlay = Control.new()
	fx_overlay.name = "FxOverlay"
	fx_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(fx_overlay)
	screen.move_child(fx_overlay, 1)
	fx_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	guard_hud = GuardHud.new()
	screen.add_child(guard_hud)

	regiment_panel = PanelContainer.new()
	regiment_panel.position = Vector2(24, 155)
	regiment_panel.add_theme_stylebox_override("panel", _box(Color("#243320e8"), Color("#819759"), 3))
	screen.add_child(regiment_panel)
	regiment_label = _label("", 14, INK)
	regiment_panel.add_child(regiment_label)
	regiment_panel.hide()

	reticle = Control.new()
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(reticle)
	reticle.set_anchor(SIDE_LEFT, Stage.RETICLE_SCREEN.x)
	reticle.set_anchor(SIDE_RIGHT, Stage.RETICLE_SCREEN.x)
	reticle.set_anchor(SIDE_TOP, Stage.RETICLE_SCREEN.y)
	reticle.set_anchor(SIDE_BOTTOM, Stage.RETICLE_SCREEN.y)
	reticle.offset_left = 0.0
	reticle.offset_right = 0.0
	reticle.offset_top = 0.0
	reticle.offset_bottom = 0.0
	for piece in [Rect2(-4, 0, 3, 1), Rect2(2, 0, 3, 1), Rect2(0, -4, 1, 3), Rect2(0, 2, 1, 3), Rect2(0, 0, 1, 1)]:
		var line := ColorRect.new()
		line.color = Color("#fff2b5")
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		reticle.add_child(line)
		line.position = piece.position
		line.size = piece.size

	gauge = MountGauge.new()
	screen.add_child(gauge)
	gauge.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	gauge.offset_top = -82.0
	gauge.offset_bottom = -82.0

	skill_bar = SkillBar.new()
	skill_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(skill_bar)
	skill_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	skill_bar.offset_left = -217.0
	skill_bar.offset_top = -86.0
	skill_bar.offset_right = -28.0
	skill_bar.offset_bottom = -23.0
	skill_bar.hide()

	# 按键提示放左下角（列阵提示的下面），避开正下方的马体力圈和右下角技能栏。
	prompt = _label("", 14, INK)
	screen.add_child(prompt)
	prompt.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	prompt.position += Vector2(24, -16)

	feedback = _label("", 26, GOLD)
	screen.add_child(feedback)
	feedback.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	feedback.grow_horizontal = Control.GROW_DIRECTION_BOTH
	feedback.grow_vertical = Control.GROW_DIRECTION_BEGIN
	feedback.position.y -= 124

	marquee = _label("", 20, INK)
	screen.add_child(marquee)
	marquee.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	marquee.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	marquee.position.x -= 26
	marquee.position.y += 26


func refresh(hp: int, capacity: int, alive: int, clock: float, on_horse: bool = false) -> void:
	health.max_value = capacity
	health.value = hp
	hp_text.text = "HP  %d / %d" % [hp, capacity]
	objective.text = "ENEMIES   %02d" % alive
	mounted = on_horse
	_prompt()
	if clock > message_until:
		feedback.text = ""


## 武将格挡值改由准星旁的盾弧（guard_hud.gd）直接读取武将状态显示。
func guard_status(_value: float, _capacity: float) -> void:
	pass


func attach_world(host: Node3D) -> void:
	overhead.host = host
	guard_hud.host = host


func mount_status(stamina: float, sprinting: bool, cooldown: float) -> void:
	gauge.update_status(stamina, sprinting, cooldown)


func skills_status(clock: float, cooldowns: Dictionary, on_horse: bool, leap: float, leap_total: float, aura: bool) -> void:
	skill_bar.update_status(clock, cooldowns, on_horse, leap, leap_total, aura)


func announce(message: String, clock: float, seconds: float = 0.75) -> void:
	feedback.text = message
	message_until = clock + seconds


func set_capture(enabled: bool) -> void:
	captured = enabled
	reticle.visible = enabled
	_prompt()


func _prompt() -> void:
	var host := get_parent()
	var formation = host.formation
	var shape: String = formation.SHAPE_LABELS[formation.x_shape] if formation else "Line"
	var orders := "\nX %s  Double X Cycle  Hold X Place" % shape
	if formation:
		for index in formation.playable_shapes.size():
			orders += "   F%d %s" % [index + 1, formation.SHAPE_LABELS[formation.playable_shapes[index]]]
	orders += "   V Free Attack  C Follow"
	if host.regiment:
		for skill in host.regiment.skills:
			orders += "   %d %s" % [skill.slot, skill.display_name]
	if not captured:
		prompt.text = "Click to resume     Esc  Quit"
	elif mounted:
		prompt.text = "WASD  Steer   Shift  Sprint   Ctrl  Walk   Space  Jump   LMB  Sweep   Q  Leap Slash   B  Dismount" + orders
	else:
		prompt.text = "WASD  Ctrl Walk  Shift Sprint  LMB Strike  Shift+LMB Slash  RMB Guard  Space Jump  Alt Roll  Q/E/T Skills  B Mount" + orders


func regiment_status(alive: int, total: int, shape: String, regiment: RefCounted, aiming: bool, target_shape := &"", rotatable := false,
		_rotation_speed := 0.0, highlight_label := "", highlighted := 0,
		locked := false, chain_count := 0) -> void:
	var status := "%s  %d / %d    %s" % [regiment.definition.name, alive, total, shape]
	if regiment.ammo_max > 0:
		status += "    备弹 %d / %d" % [regiment.ammo, regiment.ammo_max]
	status += "\n"
	var skill_text := PackedStringArray()
	for skill in regiment.skills:
		skill_text.append("%d %s  %s" % [skill.slot, skill.display_name, skill.status_text()])
	status += "     ".join(skill_text)
	if aiming:
		status += "\n"
		match target_shape:
			&"unit_lock":
				if not locked:
					status += "移动准星锁定敌兵 · 右键 / Esc / 再按技能键取消"
				elif highlighted > 0:
					status += "左键引爆 · 连锁波及 %d 人 · 右键 / Esc 取消" % chain_count
				else:
					status += "左键点名破盾连射（无引信 · 不连锁） · 右键 / Esc 取消"
			&"curved_sweep":
				status += "左键确认路径 · 右键 / Esc / 再按技能键取消 · 按住 A / D 调弯度"
			_:
				status += "左键确认落点 · 右键 / Esc / 再按技能键取消"
				if rotatable:
					status += " · 按住 A / D 旋转"
				if not highlight_label.is_empty():
					status += " · %s %d" % [highlight_label, highlighted]
	if regiment_label.text != status:
		regiment_label.text = status
	regiment_panel.show()


func crowd(count: int) -> void:
	panel.hide()
	overhead.hide()
	guard_hud.hide()
	prompt.hide()
	reticle.hide()
	gauge.hide()
	skill_bar.hide()
	marquee.text = "LIYUAN   /   %d ACTIVE UNITS" % count


static func _label(message: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = message
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color("#1e2a1e"))
	label.add_theme_constant_override("outline_size", 5)
	return label


static func _box(fill: Color, border: Color, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 9
	box.content_margin_bottom = 9
	return box
