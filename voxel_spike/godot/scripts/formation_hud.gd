extends Control

const PAPER := Color("#f4f0d8")
const GOLD := Color("#f5d89c")
const BLUE := Color("#a8e5f8")

var shape_names: Array
var _advanced: VBoxContainer
var _choices: Array[PanelContainer] = []
var _labels: Array[Label] = []
var _dim: StyleBoxFlat
var _current: StyleBoxFlat
var _selection := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var help := _label("X 列阵  ·  C 跟随", 16, PAPER)
	add_child(help)
	help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	help.position += Vector2(24, -53)

	_advanced = VBoxContainer.new()
	_advanced.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_advanced.add_theme_constant_override("separation", 6)
	add_child(_advanced)
	_advanced.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_advanced.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_advanced.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_advanced.position.y -= 96

	var hint := _label("左键确认落点 · 右键取消", 17, PAPER)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_advanced.add_child(hint)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_advanced.add_child(row)
	row.add_child(_label("A ◀", 16, GOLD))
	_dim = _box(Color("#18262499"), Color("#778b78"))
	_current = _box(Color("#203c49c8"), Color("#97d7ee"))
	for title: String in shape_names:
		var cell := PanelContainer.new()
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var label := _label(title, 18, PAPER)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(label)
		row.add_child(cell)
		_choices.append(cell)
		_labels.append(label)
	row.add_child(_label("▶ D", 16, GOLD))
	update_selection(false, 0)


func update_selection(advanced: bool, selection: int) -> void:
	_advanced.visible = advanced
	var gauge = get_parent().get("gauge")
	if gauge is CanvasItem:
		gauge.modulate.a = 0.0 if advanced else 1.0
	if selection == _selection:
		return
	_selection = selection
	for i in _choices.size():
		_choices[i].add_theme_stylebox_override("panel", _current if i == selection else _dim)
		_labels[i].add_theme_color_override("font_color", BLUE if i == selection else PAPER)


func _label(message: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = message
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color("#192622"))
	label.add_theme_constant_override("outline_size", 6)
	return label


func _box(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.border_width_bottom = 2
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style
