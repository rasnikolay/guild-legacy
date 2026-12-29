extends Node2D
## Декоративное движение зависит только от времени показа.

const START := Vector2(419, 389)
const WARM := Color("f5c27b")
const COLD := Color("9bbdce")

var _lines: Array[PackedVector2Array] = []
var _level := PackedFloat32Array()
var _selected := -1
var _time := 0.0


func set_stops(centers: PackedFloat32Array) -> void:
	_lines.clear()
	_level.clear()
	_selected = -1
	_time = 0.0
	for y in centers:
		var end := Vector2(647, y)
		var points := PackedVector2Array()
		for i in 49:
			points.append(START.bezier_interpolate(
				Vector2(527, 378), end - Vector2(113, 0), end, i / 48.0
			))
		_lines.append(points)
		_level.append(0.0)
	queue_redraw()


func highlight(index: int) -> void:
	_selected = index


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	for i in _lines.size():
		_level[i] = move_toward(_level[i], 1.0 if _selected == i else 0.0, delta * 5)
	queue_redraw()


func _draw() -> void:
	var pulse := 0.5 + 0.35 * sin(_time * 3.5) + 0.15 * sin(_time * 7.3)
	for i in 5:
		draw_circle(Vector2(398, 389), 16 + i * 6, Color(WARM, 0.045 * pulse))
	for i in 12:
		var age := fmod(_time * 0.16 + 0.31 * i, 1.0)
		var p := Vector2(392 + 50 * sin(i * 5.3 + age * 2.8), 406 - 111 * age)
		draw_circle(p, 0.9 + 0.5 * (i % 3), Color(WARM, 0.68 * sin(PI * age)))
	for i in _lines.size():
		var length := clampi(int((_time - 0.06 * i) * 90), 0, 49)
		if length < 2:
			continue
		var points := _lines[i] if length == 49 else _lines[i].slice(0, length)
		var level := _level[i]
		var ink := COLD.lerp(WARM, level)
		draw_polyline(points, Color("07101b92"), 4.5, true)
		draw_polyline(points, Color(ink, 0.53 + 0.47 * level), 1.3 + level, true)
		if level > 0.0:
			var progress := fmod(_time * 0.48, 1.0) * (length - 1)
			var n := int(progress)
			var point := points[n].lerp(points[n + 1], progress - n)
			draw_circle(point, 8, Color(WARM, 0.2 * level))
			draw_circle(point, 2.6, Color(WARM, level))
