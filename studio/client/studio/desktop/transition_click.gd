extends RefCounted

## Порог движения тот же, что у вывесок, но в пикселях окна.
## Главы и двор при одном размере окна используют разные холсты.
const RADIUS := 6.0
var _point := Vector2.ZERO
var _from_layer := 0
var _first: InputEventMouseButton
var _blocked: InputEventMouseButton


func reset() -> void:
	_first = null
	_blocked = null


func consume(event: InputEvent, yard: Control, covered := false, sheet := false) -> bool:
	if event is InputEventKey and event.pressed:
		_first = null
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return false
	if not event.pressed:
		# При отпускании после второго нажатия уже нет признака double_click.
		if _blocked != null and event.device == _blocked.device:
			_blocked = null
			return true
		if event.canceled:
			_first = null
		return false

	var layer := 0
	if yard.is_visible_in_tree():
		layer = 3 if covered else (2 if sheet else 1)
	var pixel: Vector2 = yard.get_viewport().get_final_transform() * event.position
	_blocked = null
	if event.double_click and _first != null and _from_layer != layer \
			and event.device == _first.device and _point.distance_to(pixel) <= RADIUS:
		_blocked = event
		_first = null
		return true
	_first = event
	_from_layer = layer
	_point = pixel
	return false
