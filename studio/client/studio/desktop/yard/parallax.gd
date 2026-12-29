extends MeshInstance2D

## Единственный холст с тем же рисунком и освещением, что у Depth.
## Смещения заданы в пикселях рисунка и дополнительно ограничены на экране.
const Planes := preload("parallax_planes.gd")
const MAX_SHIFT := Vector2(10, 4)
const SCREEN_LIMIT := Vector2(16, 6)
const SETTLED := 0.01
var shift := Vector2.ZERO
var _target := Vector2.ZERO
var _limit := MAX_SHIFT
var _pointer := Vector2.ZERO
var _camera := Vector2.ZERO
var _rest := Vector2.ZERO
var _frame := Vector2.ZERO
var _depth: Sprite2D
var _paint := ShaderMaterial.new()


func _init(depth: Sprite2D) -> void:
	name = "Parallax"
	_depth = depth
	texture = depth.texture
	hide()


func reset() -> void:
	_frame = Vector2.ZERO
	_camera = Vector2.ZERO
	_pointer = Vector2.ZERO
	_target = Vector2.ZERO
	_display(Vector2.ZERO)


func frame_yard(view: Transform2D) -> void:
	var frame := get_viewport_rect().size
	var focus := view.affine_inverse() * (frame * 0.5)
	if frame != _frame:
		_frame = frame
		_rest = focus
		_pointer = Vector2.ZERO
	# Вид меняется от клавиш, перетаскивания и приближения к указателю.
	# Чем дальше от исходной точки, тем мягче приближаемся к пределу.
	var travel := focus - _rest
	_camera = travel / (travel.abs() + Vector2(120, 80))
	var pixel := get_viewport().get_final_transform().get_scale() * view.get_scale() * _depth.scale
	var limit := MAX_SHIFT.min(SCREEN_LIMIT / pixel)
	if _limit != limit:
		# Даже в первом кадре приближения текущая поза остаётся в пределах.
		_display(shift / _limit * limit)
		_limit = limit
	_aim()


func point(at: Vector2, view: Transform2D) -> void:
	if not at.is_finite():
		return
	# При возврате Home разворачивает холст после показа двора. Если
	# ракурс прежний, Panorama не обязана присылать ещё одно изменение.
	if _frame != get_viewport_rect().size:
		frame_yard(view)
	if _frame == Vector2.ZERO:
		return
	var unit := at * 2.0 / _frame - Vector2.ONE
	_pointer = unit.sign() * Vector2(smoothstep(0.06, 0.94, absf(unit.x)),
			smoothstep(0.06, 0.94, absf(unit.y)))
	_aim()


func _aim() -> void:
	_target = _limit * (_pointer * 0.7 + _camera * 0.3)
	# Обратный пересчёт точки приближения через Transform2D на дробном
	# масштабе может оставить доли пикселя даже после возврата камеры.
	if _target.length_squared() < SETTLED * SETTLED:
		_target = Vector2.ZERO


func advance(delta: float) -> void:
	if shift == _target:
		return
	var next := shift.lerp(_target, 1.0 - exp(-11.0 * delta))
	_display(_target if next.distance_squared_to(_target) < SETTLED * SETTLED else next)


func _display(value: Vector2) -> void:
	if shift == value:
		return
	shift = value
	if mesh == null:
		mesh = Planes.new().build()
		_paint.shader = preload("parallax.gdshader")
		material = _paint
	if visible != (shift != Vector2.ZERO):
		visible = shift != Vector2.ZERO
		# self_modulate скрывает только спрайт. Тон неба от Depth.modulate
		# наследуется сеткой, её не нужно перекрашивать на каждом кадре.
		_depth.self_modulate = Color.TRANSPARENT if visible else Color.WHITE
	_paint.set_shader_parameter(&"shift", shift)
