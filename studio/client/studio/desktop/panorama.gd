extends RefCounted

## Координаты в холсте двора. Состояние осмотра не попадает в снимок кампании.
const Outdoors := preload("res://studio/outdoors.gd")
const Warehouse := preload("res://studio/desktop/warehouse.gd")
const FRAME := Vector2(1280, 720)
const DURATION := 0.22
enum Travel { IDLE, IN, INSIDE, OUT }

signal changed(view: Transform2D)
var travel := Travel.IDLE
var view := Outdoors.yard_transform(1.0)
var _rest := view
var _close := view
var _weight := 0.0
var _held := false
var _moving := false
var _start := Vector2.ZERO
var _initial := Vector2.ZERO


func _move(origin: Vector2) -> void:
	var limit := FRAME * (1.0 - view.x.x)
	view.origin = origin.clamp(limit, Vector2.ZERO)
	changed.emit(view)


func zoom(factor: float, reset := false) -> void:
	var next := Outdoors.yard_transform(factor)
	var anchor := view.affine_inverse() * Outdoors.PIVOT
	view = next
	_move(next.origin if reset else Outdoors.PIVOT - anchor * next.x.x)


func step(key: Key) -> bool:
	var direction: Vector2
	match key:
		KEY_A: direction = Vector2.RIGHT
		KEY_D: direction = Vector2.LEFT
		KEY_W: direction = Vector2.DOWN
		KEY_S: direction = Vector2.UP
		_: return false
	_move(view.origin + direction * 48)
	return true


func press(point: Vector2) -> void:
	_held = true
	_moving = false
	_start = point
	_initial = view.origin


func drag(event: InputEventMouseMotion) -> bool:
	if not _held or not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		return false
	var delta := event.position - _start
	if not _moving and delta.length() <= 6:
		return false
	_moving = true
	_move(_initial + delta)
	return true


func release() -> void:
	_held = false


func approach() -> void:
	release()
	_rest = view
	# Даже при 200% остаётся короткий ход к двери. Панорама ограничена
	# краями пейзажа, временное приближение не меняет настройку игрока.
	var scale := minf(2.85, view.x.x * 1.55)
	var origin := (Vector2(856, 492) - Warehouse.DOOR * scale).clamp(FRAME * (1.0 - scale), Vector2.ZERO)
	_close = Transform2D(0.0, Vector2.ONE * scale, 0.0, origin)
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
