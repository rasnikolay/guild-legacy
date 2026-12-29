extends "../design/dialog.gd"

# Нажатие, перемещение и отпускание должны относиться к одной кнопке.
# Увод с возвратом и вторая половина двойного щелчка не подтверждают заказ.
var _pressed := false
var _moving := false
var _device := 0
var _origin_point := Vector2.ZERO

func cancel_pointer() -> void:
	super.cancel_pointer()
	_pressed = false

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or focus_behavior_recursive == FOCUS_BEHAVIOR_DISABLED: return
	if _pressed and event is InputEventMouseMotion:
		if event.position.distance_to(_origin_point) > _slop:
			_moving = true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and action:
		var inside := action.get_global_rect().has_point(event.position)
		if event.pressed and inside:
			get_viewport().set_input_as_handled()
			_pressed = not (action.disabled or event.double_click or event.canceled)
			_device = event.device
			_origin_point = event.position
			_moving = false
			if _pressed: action.grab_focus()
			return
		if not event.pressed and _pressed:
			get_viewport().set_input_as_handled()
			_pressed = false
			if inside and not action.disabled and not event.canceled and not _moving \
					and event.device == _device and event.position.distance_to(_origin_point) <= _slop:
				action.pressed.emit()
			return
	if event is InputEventKey and event.pressed:
		_pressed = false
		if event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			get_viewport().set_input_as_handled()
			return
	super._input(event)
