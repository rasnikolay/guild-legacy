extends Control

signal chosen(key: String)

const Halls := preload("res://r11/estate/halls.gd")
const Workers := preload("res://r11/estate/workers.gd")
const CLOSE := 3.2
const GOLD := Color("ffce70")
const ICE := Color("9eeafa")

@onready var _halls: Halls = $Halls
@onready var _workers: Workers = $Halls/Workers

var interactive := false
var _plots: Array = []
var _zoom := 1.0
var _offset := Vector2.ZERO
var _cursor := 0
var _hover := -1
var _held := MOUSE_BUTTON_NONE
var _start := Vector2.ZERO
var _anchor := Vector2.ZERO
var _dragging := false


func _ready() -> void:
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	mouse_exited.connect(_hover_at.bind(Vector2(-1, -1)))
	visibility_changed.connect(_refresh_motion)


func present(plots: Array, tower: bool) -> void:
	cancel_press()
	var previous := _cursor
	var changed_layout := tower != _halls.tower
	_plots = plots
	for i in plots.size():
		if plots[i].selected:
			_cursor = i
			break
	_halls.tower = tower
	_halls.plots = plots
	_halls.queue_redraw()
	_workers.plots = plots
	if changed_layout or plots.is_empty():
		overview()
	elif previous != _cursor and _zoom > 1.0:
		_center(_cursor, _zoom)
	_refresh_motion()
	queue_redraw()


func cancel_press() -> void:
	_held = MOUSE_BUTTON_NONE
	_dragging = false
	_hover_at(get_local_mouse_position())


func overview() -> void:
	cancel_press()
	_camera(1.0, Vector2.ZERO)


func _refresh_motion() -> void:
	_workers.animate(is_visible_in_tree() and _zoom >= 1.65 and not _plots.is_empty())


func _camera(factor: float, shift: Vector2) -> void:
	_zoom = factor
	_offset = shift.clamp(size * (1.0 - factor), Vector2.ZERO)
	_halls.position = _offset
	_halls.scale = Vector2.ONE * _zoom
	_hover_at(get_local_mouse_position())
	_refresh_motion()
	queue_redraw()


func _zoom_at(point: Vector2, factor: float) -> void:
	var target := clampf(_zoom * factor, 1.0, 3.7)
	# Сохраняем координату под курсором, пока камера не упрётся в край.
	_camera(target, point - (point - _offset) * (target / _zoom))


func _center(index: int, factor: float) -> void:
	_camera(factor, size * 0.5 - Halls.box(index).get_center() * factor)


func _index_at(point: Vector2) -> int:
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return -1
	var local := (point - _offset) / _zoom
	for i in _plots.size():
		if Halls.box(i).has_point(local):
			return i
	return -1


func _hover_at(point: Vector2) -> void:
	var index := _index_at(point)
	if index != _hover:
		_hover = index
		queue_redraw()
	if _dragging:
		mouse_default_cursor_shape = CURSOR_DRAG
	elif index >= 0:
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
	else:
		mouse_default_cursor_shape = CURSOR_MOVE if _zoom > 1.0 else CURSOR_ARROW


func _get_tooltip(at_position: Vector2) -> String:
	var index := _index_at(at_position)
	if index < 0 or _dragging:
		return ""
	var plot: Dictionary = _plots[index]
	if plot.title.length() <= 16 and plot.level.length() <= 16:
		return ""
	return (plot.title + "\n" + plot.level).strip_edges()


func _choose(index: int) -> void:
	if not interactive or index < 0 or index >= _plots.size():
		return
	_cursor = index
	_center(index, CLOSE)
	var key: String = _plots[index].key
	if not key.is_empty():
		chosen.emit(key)


func _step(direction: int) -> void:
	var next := _cursor + direction
	if next < 0 or next >= _plots.size():
		return
	if (direction == 1 and _cursor % 4 == 3) or (direction == -1 and _cursor % 4 == 0):
		return
	_cursor = next
	_center(next, _zoom)


func _gui_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventMouseButton:
		_mouse_button(event)
	elif event is InputEventMouseMotion:
		if _held != MOUSE_BUTTON_NONE and event.position.distance_to(_start) >= 6.0:
			_dragging = true
		if _dragging:
			_camera(_zoom, _anchor + event.position - _start)
		_hover_at(event.position)
	elif event is InputEventMagnifyGesture:
		accept_event()
		cancel_press()
		_zoom_at(event.position, event.factor)
	elif event is InputEventPanGesture:
		accept_event()
		cancel_press()
		_camera(_zoom, _offset - event.delta * 22.0)
	elif event is InputEventKey and event.pressed:
		if event.is_action_pressed(&"ui_accept"):
			accept_event()
			_choose(_cursor)
		elif event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			accept_event()
			match event.keycode:
				KEY_LEFT: _step(-1)
				KEY_RIGHT: _step(1)
				KEY_UP: _step(-4)
				KEY_DOWN: _step(4)


func _mouse_button(event: InputEventMouseButton) -> void:
	accept_event()
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if event.pressed:
			cancel_press()
			var sign_y := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			var steps := event.factor if event.factor > 0 else 1.0
			_zoom_at(event.position, pow(1.22, sign_y * steps))
		return
	if event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
		return
	if event.pressed:
		grab_focus()
		_held = event.button_index
		_start = event.position
		_anchor = _offset
		_dragging = false
	elif event.button_index == _held:
		var click := _held == MOUSE_BUTTON_LEFT and not _dragging and _start.distance_to(event.position) < 6
		cancel_press()
		if click and _index_at(_start) == _index_at(event.position):
			_choose(_index_at(event.position))


func _draw() -> void:
	for i in _plots.size():
		var box := Halls.box(i)
		var bounds := Rect2(_offset + box.position * _zoom, box.size * _zoom)
		if not Rect2(Vector2.ZERO, size).intersects(bounds.grow(6)):
			continue
		var plot: Dictionary = _plots[i]
		var plate := Rect2(bounds.position + Vector2(0, 87 * _zoom), Vector2(bounds.size.x, 41 * _zoom))
		_plaque(plate, plot)
		if plot.selected:
			draw_rect(bounds.grow(2), Color("452410"), false, 5)
			draw_rect(bounds.grow(2), GOLD, false, 2.5)
		if i == _hover and not _dragging:
			draw_rect(bounds, Color("f6fff412"))
			draw_rect(bounds.grow(-1), Color("fdf3dd"), false, 1.5)
		if i == _cursor and has_focus():
			_corners(bounds.grow(5))
	if has_focus():
		draw_rect(Rect2(Vector2.ONE, size - Vector2.ONE * 2), Color("9eeafa99"), false, 2)


func _corners(box: Rect2) -> void:
	for x: int in [-1, 1]:
		for y: int in [-1, 1]:
			var p := box.get_center() + box.size * Vector2(x, y) * 0.5
			draw_line(p, p - Vector2(16 * x, 0), ICE, 3)
			draw_line(p, p - Vector2(0, 16 * y), ICE, 3)


func _plaque(area: Rect2, plot: Dictionary) -> void:
	var ink := Color("35271d") if plot.selected else Color("0d1b24")
	draw_rect(area, ink)
	draw_line(area.position, Vector2(area.end.x, area.position.y), Color("bb9358"), 1.5)
	var center := area.get_center()
	var title_size := mini(28, roundi(16 * _zoom))
	var level_size := mini(21, roundi(14 * _zoom))
	var color := Color("fff3db") if plot.occupied else Color("c2d7dc")
	if not plot.level.is_empty():
		_text(plot.level, center + Vector2(0, title_size * 0.60), area.size.x - 12, level_size, GOLD)
		center.y -= level_size * 0.65
	_text(plot.title, center, area.size.x - 12, title_size, color)


func _text(text: String, center: Vector2, width: float, pixels: int, tint: Color) -> void:
	var font := get_theme_default_font()
	while pixels > 13 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
		pixels -= 1
	var baseline := (font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5
	var start := (center + Vector2(-width * 0.5, baseline)).round()
	draw_string(font, start, text, HORIZONTAL_ALIGNMENT_CENTER, width, pixels, tint)
