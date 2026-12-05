extends RefCounted

var right_held := false


func intercept(event: InputEvent, capturing: bool, confirm: Callable, cancel: Callable) -> bool:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			right_held = event.pressed and (capturing or right_held)
			if event.pressed and capturing:
				cancel.call()
				return true
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed and capturing:
			confirm.call()
			return true
	elif capturing and event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			cancel.call()
			return true
	return false


static func skill_slot(key: Key) -> int:
	match key:
		KEY_1, KEY_KP_1:
			return 1
		KEY_2, KEY_KP_2:
			return 2
	return 0
