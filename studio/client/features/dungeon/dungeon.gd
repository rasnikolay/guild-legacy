extends Node2D

@export var light: GradientTexture2D

var _seconds := 0.0


## Абсолютное время показа. Пауза и перемотка не требуют сброса частиц.
func set_time(seconds: float) -> void:
	if seconds == _seconds:
		return
	_seconds = seconds
	queue_redraw()


func _draw() -> void:
	# Неподвижная кладка и тени остаются на отдельном Sprite2D.
	var drift := sin(_seconds * 0.59)
	draw_set_transform(Vector2(293.0 + drift * 9.0, 196.0), -0.51)
	_glow(Vector2.ZERO, Vector2(82, 226), Color(0.62, 0.84, 0.97, 0.09 + 0.03 * drift))
	draw_set_transform(Vector2.ZERO)
	_brazier(Vector2(981, 144), 1.0, 0.0)
	_brazier(Vector2(104, 454), 0.86, 2.7)
	_ripples(Vector2(333, 223), 0.07)
	_ripples(Vector2(1005, 475), 0.62)
	_ripples(Vector2(856, 585), 0.38)
	_glints(Vector2(313, 227), 37.0, Color("b0dce1"))
	_glints(Vector2(1020, 477), 41.0, Color("8ec5ce"))
	_glints(Vector2(827, 577), 53.0, Color("86bccb"))
	_glints(Vector2(105, 520), 14.0, Color("f6ae57"))
	_dust()


func _glow(center: Vector2, radius: Vector2, color: Color) -> void:
	draw_texture_rect(light, Rect2(center - radius, radius * 2.0), false, color)


func _brazier(at: Vector2, size: float, phase: float) -> void:
	var t := _seconds * 6.1 + phase
	var pulse := sin(t) * 0.65 + sin(t * 2.3) * 0.35
	draw_set_transform(at, 0.0, Vector2.ONE * size)
	_glow(Vector2(0, -9), Vector2(116, 87), Color(1.0, 0.47, 0.14, 0.2 + 0.07 * pulse))
	_glow(Vector2(3, 60), Vector2(99, 22), Color(1.0, 0.63, 0.29, 0.1 + 0.04 * pulse))
	for i in range(-2, 3):
		var x := 6.0 * i
		var reach := 26.0 - absf(x) + 4.0 * sin(t + i * 2.4) + pulse * 3.0
		var bend := 3.5 * sin(t * 1.35 + i)
		var flame := PackedVector2Array([
			Vector2(x - 5, -2), Vector2(x - 4, -reach * 0.45),
			Vector2(x + bend, -reach), Vector2(x + 4, -reach * 0.36),
			Vector2(x + 5, -2),
		])
		draw_colored_polygon(flame, Color(1.0, 0.49, 0.08, 0.86))
		draw_line(Vector2(x, -2), Vector2(x + bend * 0.4, -reach * 0.61),
				Color(1.0, 0.9, 0.42, 0.85), 3.5, true)
	_glow(Vector2(0, -5), Vector2(23, 12), Color(1.0, 0.95, 0.59, 0.81))
	var rise := fposmod(_seconds * 0.42 + phase, 1.0)
	if rise < 0.5:
		var ember := Vector2(6.0 * sin(t * 0.61), -13.0 - 57.0 * rise)
		draw_circle(ember, 1.0, Color(1.0, 0.74, 0.38, sin(TAU * rise)))
	draw_set_transform(Vector2.ZERO)


func _ripples(at: Vector2, phase: float) -> void:
	draw_set_transform(at, 0.0, Vector2(1.0, 0.34))
	for i in range(2):
		var age := fposmod(_seconds * 0.34 + phase + i * 0.5, 1.0)
		var edge := Color(0.71, 0.87, 0.92, 0.35 * sin(PI * age))
		draw_arc(Vector2.ZERO, 3.0 + age * 27.0, 2.6, 5.8, 21, edge, 1.9, true)
	draw_set_transform(Vector2.ZERO)


func _glints(at: Vector2, spread: float, color: Color) -> void:
	for i in range(9):
		var t := _seconds * (1.3 + i * 0.1) + i * 2.4 + at.x
		var strength := maxf(0.0, sin(t))
		if strength > 0.0:
			var px := spread * sin(i * 3.8) + 3.0 * cos(t)
			var py := i * 1.7 - 7.0 + sin(t * 0.86)
			var start := at + Vector2(px, py)
			color.a = 0.56 * strength
			draw_line(start, start + Vector2(3 + 9 * strength, 0), color, 1.0, true)


func _dust() -> void:
	for i in range(9):
		var age := fposmod(_seconds * (0.12 + i * 0.007) + i * 0.39, 1.0)
		var x := 238.0 + i * 15.0 + 26.0 * age + 6.0 * sin(_seconds + i)
		var y := 105.0 + 144.0 * age
		draw_circle(Vector2(x, y), 1.1, Color(0.79, 0.94, 1.0, 0.5 * sin(PI * age)), true, -1.0, true)
