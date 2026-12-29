extends Node2D

const END_TICK := 24
const INK := Color("#121625")
const GOLD := Color("#f5cb83")
const COPPER := Color("#ffab70")
const LIGHT := Color("#fff5cf")

var _age := END_TICK
var _attack := ""
var _number := ""
var _forward := Vector2.RIGHT


func play(attack: String, damage: int, facing: Vector2) -> void:
	_attack = attack
	_number = str(damage)
	var direction := global_transform.affine_inverse().basis_xform(facing)
	_forward = Vector2.RIGHT if direction.is_zero_approx() else direction.normalized()
	_age = 0
	queue_redraw()


func seek(age_ticks: int) -> void:
	var tick := clampi(age_ticks, 0, END_TICK)
	if tick != _age:
		_age = tick
		queue_redraw()


func _draw() -> void:
	if _age == END_TICK or _number.is_empty():
		return

	var tint := COPPER if _attack == "counter" else GOLD
	var strength := 1.4 if _attack == "power_strike" else 1.0
	if _age < 9:
		var flash := 1.0 - smoothstep(3.0, 9.0, float(_age))
		var size := strength * (0.6 + 0.4 * flash)
		draw_set_transform(Vector2.ZERO, _forward.angle(), Vector2.ONE * size)
		_draw_burst(tint, flash)
		draw_set_transform(Vector2.ZERO)

	if _age < 16:
		var flight := _age / 16.0
		_draw_spark(-0.88, 30.0 * strength, flight, tint)
		_draw_spark(-0.24, 42.0 * strength, flight, LIGHT)
		_draw_spark(0.47, 35.0 * strength, flight, tint)
		_draw_spark(1.17, 25.0 * strength, flight, LIGHT)
		if _attack == "power_strike":
			_draw_spark(-1.35, 44.0, flight, LIGHT)
			_draw_spark(0.09, 64.0, flight, GOLD)

	_draw_damage(tint)


func _draw_burst(tint: Color, flash: float) -> void:
	var rim := PackedVector2Array([
		Vector2(-7, -2), Vector2(-2, -3), Vector2(1, -12), Vector2(4, -4),
		Vector2(15, -8), Vector2(8, -2), Vector2(23, 1), Vector2(6, 3),
		Vector2(10, 11), Vector2(1, 5), Vector2(-4, 9), Vector2(-2, 2),
	])
	draw_colored_polygon(rim, Color(tint, 0.83 * flash))
	draw_colored_polygon(PackedVector2Array([
		Vector2(-5, 0), Vector2(1, -2), Vector2(2, -7), Vector2(4, -1),
		Vector2(16, 1), Vector2(4, 2), Vector2(5, 6), Vector2(0, 2),
	]), Color(LIGHT, flash))


func _draw_spark(angle: float, reach: float, flight: float, tint: Color) -> void:
	var axis := _forward.rotated(angle)
	var travel := 1.0 - (1.0 - flight) * (1.0 - flight)
	var tip := axis * lerpf(11.0, reach, travel) + Vector2.DOWN * 8.0 * flight * flight
	var tail := axis * (10.0 - 8.0 * flight)
	var edge := axis.orthogonal() * (1.6 - flight)
	var middle := tip - tail * 0.35
	draw_colored_polygon(PackedVector2Array([
		tip, middle + edge, tip - tail, middle - edge,
	]), Color(tint, 1.0 - smoothstep(0.45, 1.0, flight)))


func _draw_damage(tint: Color) -> void:
	var font := ThemeDB.fallback_font
	var size := 29 if _attack == "power_strike" else 24
	var width := font.get_string_size(_number, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var height := 55.0 if _attack == "counter" else 32.0
	var rise := 16.0 * (1.0 - pow(1.0 - _age / float(END_TICK), 2.0))
	var origin := Vector2(_forward.x * 22.0 - width * 0.5, -height - rise).round()
	# Keep the digits at full contrast even when the caller skips several ticks per frame.
	var opacity := 1.0 - smoothstep(20.0, float(END_TICK), float(_age))
	draw_string_outline(font, origin, _number, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(INK, opacity))
	draw_string(font, origin, _number, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(tint, opacity))
