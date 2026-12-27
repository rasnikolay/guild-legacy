extends Node2D

@export var brush: GradientTexture2D

var _seconds := 0.0


## Время показа задаёт экран гильдии, в том числе при паузе и перемотке.
func set_time(seconds: float) -> void:
	if seconds == _seconds:
		return
	_seconds = seconds
	queue_redraw()


func _draw() -> void:
	_smoke(Vector2(647, 66), 0.78, 0.0)
	_smoke(Vector2(1062, 39), 1.15, 0.4)
	_smoke(Vector2(400, 40), 1.0, 0.7)

	_lamp(Vector2(734, 245), 0.0)
	_lamp(Vector2(934, 289), 2.8)
	_door(Vector2(616, 366), Vector2(638, 432), 1.5)
	_door(Vector2(1049, 372), Vector2(981, 435), 4.0)
	_hearth()


func _dab(center: Vector2, radius: Vector2, tint: Color) -> void:
	draw_texture_rect(brush, Rect2(center - radius, radius * 2.0), false, tint)


func _smoke(origin: Vector2, size: float, phase: float) -> void:
	# Клубы смещаются в сторону, пока растут и растворяются над трубой.
	for i in range(16):
		var age := fposmod(_seconds * 0.19 + phase + i / 16.0, 1.0)
		var drift := 9.0 * sin(age * 11.0 - _seconds * 1.4 + phase)
		var offset := Vector2(age * (drift - 62.0 * age), -109.0 * age)
		var width := 8.0 + age * 32.0
		var opacity := smoothstep(0.0, 0.09, age) * (1.0 - age) * 0.28
		_dab(origin + offset * size, Vector2(width, width * 0.79) * size,
				Color(0.65, 0.74, 0.8, opacity))


func _pulse(phase: float) -> float:
	var t := _seconds * 4.2 + phase
	return 0.55 * sin(t) + 0.26 * sin(t * 2.7) + 0.19 * sin(t * 4.1)


func _lamp(at: Vector2, phase: float) -> void:
	var pulse := _pulse(phase)
	_dab(at, Vector2(42, 48), Color(1.0, 0.52, 0.13, 0.16 + 0.09 * pulse))
	_dab(at, Vector2(9, 13), Color(1.0, 0.92, 0.57, 0.44 + 0.26 * pulse))


func _door(at: Vector2, reflection: Vector2, phase: float) -> void:
	var pulse := _pulse(phase)
	_dab(at, Vector2(65, 78), Color(1.0, 0.66, 0.19, 0.17 + 0.07 * pulse))
	_dab(reflection, Vector2(95, 31), Color(1.0, 0.55, 0.14, 0.12 + 0.06 * pulse))
	for i in range(4):
		var wave := sin(_seconds * 1.8 + phase + i * 2.4)
		var offset := Vector2(wave * 18.0, 7.0 * i)
		_dab(reflection + offset, Vector2(23, 1.7), Color(1.0, 0.8, 0.46, 0.23 + 0.19 * wave))


func _hearth() -> void:
	var pulse := _pulse(6.7)
	_dab(Vector2(1210, 348), Vector2(70, 53), Color(1.0, 0.63, 0.1, 0.21 + 0.1 * pulse))
	for i in range(10):
		var age := fposmod(_seconds * 0.65 + i * 0.1, 1.0)
		var x := 1210.0 + 19.0 * sin(i * 3.8) - age * 22.0 + 4.0 * sin(age * 9.0 + i)
		var pos := Vector2(x, 355.0 - age * 71.0)
		var tint := Color(1.0, 0.84, 0.42, sin(age * PI))
		draw_line(pos, pos + Vector2(0.9, 2.7), tint, 1.3, true)
