extends Node2D

# Fixed to the clipped 1280 × 540 field, outside the formation.
const DARK := Color("#101d28")
const BRONZE := Color("#b17a50")
const RIM := Color("#efd092")
var _scene := 0
var _hard := false
var _time := 0.0
var _opacity := 1.0
var _light := 0.0


func place(scene_id: int, reinforced: bool) -> void:
	_scene = scene_id
	_hard = reinforced
	visible = scene_id >= 3 or reinforced


func seek(seconds: float, light: float, passage: float) -> void:
	_time = seconds
	_light = light
	_opacity = 1.0 - passage
	queue_redraw()


func _draw() -> void:
	if _scene >= 3 and _opacity > 0.0:
		for side in 2:
			var anchor := Vector2(0 if side == 0 else 1280, 0)
			var direction := Vector2(1 if side == 0 else -1, 1)
			draw_set_transform(anchor, 0.0, direction)
			var t := _time + 2.2 * side
			match _scene:
				3: _mooring(t)
				4: _pulley(t)
				5: _grass(t)
			draw_set_transform(Vector2.ZERO)
	if _hard:
		_standard()


func _mooring(t: float) -> void:
	var last := Vector2(52, 69)
	for i in 19:
		var point := Vector2(52 + sin(t * 0.89) * i * 0.74, 80 + i * 12)
		var width := 5.0 if i % 2 == 0 else 2.2
		draw_line(last, point, Color(DARK, _opacity), 7.0, true)
		draw_arc(point, width, 0.0, TAU, 8, Color(BRONZE, _opacity), 2.8, true)
		draw_arc(point, width, PI, 1.62 * PI, 6, Color(RIM, _opacity), 1.2, true)
		last = point
	draw_arc(last + Vector2(6, 14), 14, -0.35, PI * 1.39, 20, Color(DARK, _opacity), 8.0, true)
	draw_arc(last + Vector2(6, 14), 14, 0.25, PI, 12, Color(RIM, _opacity), 2.0, true)


func _pulley(t: float) -> void:
	var center := Vector2(84 + 6.0 * sin(t * 1.6), 320 + 43.0 * sin(t * 0.74))
	for sign_x: float in [-1.0, 1.0]:
		var root := Vector2(80 + 60 * sign_x, 72)
		var end := center + Vector2(sign_x * 27.0, 0.0)
		draw_line(root, end, Color(DARK, _opacity), 11.0, true)
		draw_line(root, end, Color(BRONZE, _opacity), 6.0, true)
		for i in 18:
			var point := root.lerp(end, i / 18.0)
			draw_line(point - Vector2(3, 2), point + Vector2(3, 2), Color(RIM, _opacity), 1.6)
	draw_circle(center, 32, Color(DARK, _opacity))
	draw_arc(center, 26, 0.0, TAU, 36, Color(BRONZE, _opacity), 6, true)
	var axis := Vector2.from_angle(center.y / 26.0)
	draw_line(center - 22 * axis, center + 22 * axis, Color(RIM, _opacity), 5, true)
	draw_circle(center, 8, Color(BRONZE, _opacity))


func _grass(t: float) -> void:
	for i in 24:
		var root := Vector2(8 + i * 8, 632)
		var length := 48.0 + fmod(23.0 * i, 96.0)
		var lean := 12.0 * sin(t * 2.0 + i * 0.32) + 31.0
		var tip := root + Vector2(lean, -length)
		var shade := Color("#534b35").lerp(Color("#283e52"), _light * 0.5)
		draw_colored_polygon(PackedVector2Array([root - Vector2(5, 0),
				root + Vector2(6, -length * 0.58), tip, root + Vector2(6, 0)]), Color(shade, _opacity))
		draw_line(tip, root.lerp(tip, 0.69), Color(RIM, _opacity * 0.69), 1.6, true)


func _standard() -> void:
	# Two metal bars also appear on strengthened enemy gauges.
	draw_set_transform(Vector2(227, 80))
	var plate := PackedVector2Array([Vector2(-19, 0), Vector2(19, 0), Vector2(19, 48),
			Vector2(0, 63), Vector2(-19, 48)])
	draw_colored_polygon(plate, DARK)
	draw_polyline(plate, RIM, 2.5, true)
	for y in [24, 37]:
		draw_polyline(PackedVector2Array([Vector2(-12, y), Vector2(0, y - 7), Vector2(12, y)]),
				Color("#ffa566"), 5.0, true)
	draw_set_transform(Vector2.ZERO)
