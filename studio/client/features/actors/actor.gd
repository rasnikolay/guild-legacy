extends Node2D

# The caller owns the clock, including loops, pause and seeking to the contact frame.
var _action := "idle"
var _phase := 0.0
var _forward := Vector2.RIGHT
var _right := Vector2.DOWN


func pose(action: String, phase: float, facing: Vector2) -> void:
	var direction := Vector2.RIGHT if facing.is_zero_approx() else facing.normalized()
	var progress := clampf(phase, 0.0, 1.0)
	if _action == action and _phase == progress and _forward == direction:
		return
	_action = action
	_phase = progress
	_forward = direction
	_right = Vector2(-direction.y, direction.x)
	queue_redraw()


func _shadow(at: Vector2, width: float, height: float, strength: float = 1.0) -> void:
	draw_set_transform(at, 0.0, Vector2(1.0, height / width))
	for radius: float in [1.0, 0.85, 0.7, 0.55, 0.4]:
		draw_circle(Vector2.ZERO, radius * width, Color(0.026, 0.043, 0.067, strength * 0.13))
	draw_set_transform(Vector2.ZERO)


# A tapered stroke, with both ends centred on their joints.
func _stroke(a: Vector2, b: Vector2, start: float, end: float, pigment: Color) -> void:
	var delta := b - a
	if delta.length_squared() < 0.001:
		return
	var edge := delta.orthogonal().normalized() * 0.5
	draw_colored_polygon(PackedVector2Array([
		a - edge * start, b - edge * end, b + edge * end, a + edge * start
	]), pigment)


func _detail(texture: Texture2D, at: Vector2, size: Vector2, angle: float = 0.0) -> void:
	draw_set_transform(at, angle)
	draw_texture_rect(texture, Rect2(size * -0.5, size), false)
	draw_set_transform(Vector2.ZERO)
