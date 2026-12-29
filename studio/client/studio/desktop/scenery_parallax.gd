extends RefCounted

# Доли текстуры передаются только фону. Предел задаётся в пикселях экрана,
# поэтому приближение камеры и масштаб интерфейса не усиливают движение.
var shift := Vector2.ZERO
var _surface: ShaderMaterial
var _limit := Vector2.ZERO
var _pose := Vector2.ZERO
var _pointer := Vector2.ZERO
var _camera := Vector2.ZERO
var _target := Vector2.ZERO


func fit(canvas: CanvasItem, surface: ShaderMaterial, size: Vector2, pixels: Vector2) -> void:
	_surface = surface
	var frame := canvas.get_viewport().get_final_transform() * canvas.get_global_transform_with_canvas()
	var extent := size * frame.get_scale().abs()
	_limit = pixels / extent.max(Vector2.ONE)
	_display(_pose)


func point(fraction: Vector2) -> void:
	if not fraction.is_finite():
		return
	var unit := fraction * 2.0 - Vector2.ONE
	_pointer = unit.sign() * Vector2(smoothstep(0.06, 0.94, absf(unit.x)),
			smoothstep(0.06, 0.94, absf(unit.y)))
	_aim()


func pan(travel: Vector2) -> void:
	_camera = travel / (travel.abs() + Vector2(120, 80))
	_aim()


func _aim() -> void:
	_target = (_pointer + _camera * 0.36).clamp(-Vector2.ONE, Vector2.ONE)
	if _target.length_squared() < 0.000001:
		_target = Vector2.ZERO


func center() -> void:
	_pointer = Vector2.ZERO
	_camera = Vector2.ZERO
	_target = Vector2.ZERO


func reset() -> void:
	center()
	_display(Vector2.ZERO)


func advance(delta: float) -> void:
	if _pose == _target:
		return
	var next := _pose.lerp(_target, 1.0 - exp(-11.0 * delta))
	_display(_target if next.distance_squared_to(_target) < 0.000001 else next)


func _display(pose: Vector2) -> void:
	_pose = pose
	var uv := pose * _limit
	if shift != uv:
		shift = uv
		_surface.set_shader_parameter(&"parallax", shift)
