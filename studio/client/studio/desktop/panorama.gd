extends RefCounted

## Координаты в холсте двора. Состояние осмотра не попадает в снимок кампании.
const Outdoors := preload("res://studio/outdoors.gd")
const Warehouse := preload("res://studio/desktop/warehouse.gd")
const FRAME := Outdoors.Geometry.FRAME
const DURATION := 0.22
const SPEED := FRAME.y * 0.88
const DIRECTIONS := {
	KEY_A: Vector2.RIGHT, KEY_LEFT: Vector2.RIGHT,
	KEY_D: Vector2.LEFT, KEY_RIGHT: Vector2.LEFT,
	KEY_W: Vector2.DOWN, KEY_UP: Vector2.DOWN,
	KEY_S: Vector2.UP, KEY_DOWN: Vector2.UP,
}
enum Travel { IDLE, IN, INSIDE, OUT }

signal changed(view: Transform2D)
var travel := Travel.IDLE
var frame := FRAME
var view := Outdoors.yard_transform(1.0)
var _zoom := 1.0
var _rest := view
var _close := view
var _weight := 0.0
var _held := false
var _moving := false
var _start := Vector2.ZERO
var _keys: Dictionary[Key, Vector2] = {}


func _bound(origin: Vector2, scale: float) -> Vector2:
	return origin.clamp(frame - FRAME * scale, Vector2.ZERO)


func initial(factor: float) -> Transform2D:
	return Outdoors.yard_transform(factor, frame)


func set_frame(canvas: Vector2) -> void:
	if frame == canvas or not canvas.is_finite() or canvas.x <= 0 or canvas.y <= 0:
		return
	release()
	var previous := _rest if travel != Travel.IDLE else view
	# Доля хода между краями не теряется даже при временной смене
	# пропорций холста. На 80% по обеим осям остаётся ненулевой ход.
	var fraction := previous.origin / (frame - FRAME * previous.x.x)
	frame = canvas
	var next := initial(_zoom)
	next.origin = fraction * (frame - FRAME * next.x.x)
	if travel == Travel.IDLE:
		view = next
	else:
		_rest = next
		_close = _door_view()
		view = _rest.interpolate_with(_close, smoothstep(0, 1, _weight))
	changed.emit(view)


func _move(origin: Vector2, reframed := false) -> void:
	var bounded := _bound(origin, view.x.x)
	if not reframed and view.origin == bounded:
		return
	view.origin = bounded
	changed.emit(view)


func zoom(factor: float, reset := false, pivot := Vector2.INF) -> void:
	_zoom = factor
	var next := initial(factor)
	if not pivot.is_finite():
		pivot = Outdoors.PIVOT * (frame / FRAME)
	var anchor := view.affine_inverse() * pivot
	view = next
	_move(next.origin if reset else pivot - anchor * next.x.x, true)


func key(event: InputEventKey, inspecting: bool) -> bool:
	var code := event.physical_keycode if event.physical_keycode else event.keycode
	if not event.pressed:
		return _keys.erase(code)
	if code == KEY_TAB:
		_keys.clear()
		return false
	if event.is_command_or_control_pressed() or event.alt_pressed or not DIRECTIONS.has(code):
		return false
	if not inspecting and code in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		_keys.erase(code)
		return false
	if event.echo or _keys.has(code):
		return _keys.has(code)
	if travel == Travel.OUT:
		stop()
	if travel != Travel.IDLE:
		return false
	_keys[code] = DIRECTIONS[code]
	# Короткое нажатие между кадрами тоже даёт один шаг.
	_walk(1.0 / 60.0)
	return true


func _walk(delta: float) -> void:
	var direction := Vector2.ZERO
	for code in _keys:
		direction += _keys[code]
	if not direction.is_zero_approx():
		_move(view.origin + direction.normalized() * SPEED * delta)


func pan(delta: Vector2) -> void:
	if travel == Travel.OUT:
		stop()
	if travel == Travel.IDLE and delta.is_finite():
		_move(view.origin - delta * 32.0)


func press(point: Vector2) -> void:
	_keys.clear()
	_held = true
	_moving = false
	_start = point


func drag(event: InputEventMouseMotion) -> bool:
	if not _held or not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		return false
	var delta := event.position - _start
	if not _moving and delta.length() <= 6:
		return false
	_moving = true
	_move(view.origin + delta)
	_start = event.position
	return true


func release() -> void:
	_held = false
	_keys.clear()


func _door_view() -> Transform2D:
	# Даже при 200% остаётся короткий ход к двери. Панорама ограничена
	# краями пейзажа, временное приближение не меняет настройку игрока.
	var ratio := frame / FRAME
	var scale := minf(3.3 * maxf(ratio.x, ratio.y), _rest.x.x * 1.55)
	var origin := _bound(Vector2(856, 492) * ratio - Warehouse.DOOR * scale, scale)
	return Transform2D(0.0, Vector2.ONE * scale, 0.0, origin)


func approach() -> void:
	release()
	_rest = view
	_close = _door_view()
	_weight = 0.0
	travel = Travel.IN


func back() -> void:
	if travel == Travel.INSIDE:
		travel = Travel.OUT


func stop() -> void:
	release()
	if travel != Travel.IDLE:
		travel = Travel.IDLE
		view = _rest
		changed.emit(view)


# true только на единственном кадре отправки команды открытия.
func advance(delta: float) -> bool:
	if travel == Travel.IDLE and not _keys.is_empty():
		_walk(delta)
	if travel not in [Travel.IN, Travel.OUT]:
		return false
	_weight = move_toward(_weight, 1.0 if travel == Travel.IN else 0.0, delta / DURATION)
	if _weight == 0.0:
		stop()
		return false
	view = _rest.interpolate_with(_close, smoothstep(0, 1, _weight))
	changed.emit(view)
	if _weight == 1.0:
		travel = Travel.INSIDE
		return true
	return false
