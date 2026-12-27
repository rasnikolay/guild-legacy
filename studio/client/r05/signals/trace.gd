extends Node2D

const ORIGIN := Vector2(372, 96)
const PLACES := [
	Vector2(118, 203), Vector2(626, 203),
	Vector2(183, 356), Vector2(372, 356), Vector2(561, 356)
]
const INK := Color("09141e")
const BONE := Color("ffedc5")
const RUST := Color("b55932")
const BRASS := Color("edb469")
const MOON := Color("bcdae4")

var _frame := {}
var _step := 0
var _labels: Array[Label] = []
var _motion: Tween
var _amount := 1.0


func _ready() -> void:
	for point: Vector2 in PLACES:
		var label := Label.new()
		label.position = point + Vector2(-71, 46)
		label.size = Vector2(142, 28)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.add_theme_font_size_override("font_size", 16)
		add_child(label)
		_labels.append(label)


func display(frame: Dictionary, step: int, reduced: bool) -> void:
	stop()
	_frame = frame
	_step = step
	for i in _labels.size():
		var label := _labels[i]
		label.text = ""
		if frame.is_empty():
			continue
		var person: String = frame.slots[i]
		var aimed := i + 1 == int(frame.target)
		label.add_theme_color_override("font_color", INK if aimed else MOON)
		label.text = "%d  ·  %s" % [i + 1, "Свободно" if person.is_empty() else person.get_slice("\n", 0)]
	if not frame.is_empty() and not reduced:
		_amount = 0.0
		_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_motion.tween_method(_pose, 0.0, 1.0, 0.38)


func stop() -> void:
	if _motion != null:
		_motion.kill()
		_motion = null
	_pose(1.0)


func _pose(amount: float) -> void:
	_amount = amount
	queue_redraw()


func _draw() -> void:
	if _frame.is_empty():
		return
	var index := int(_frame.target) - 1
	var angle := 0.0
	var incline := 0.1
	if _frame.shape == "lane":
		var path: Vector2 = PLACES[index] - ORIGIN
		angle = Vector2.DOWN.angle_to(path)
		incline = [0.47, 1.0, 0.76][_step] - 0.38 * (1.0 - _amount)
		_lane(path)
	else:
		_area()
	_source(angle, incline)
	for i in PLACES.size():
		_place(PLACES[i], i == index, not _frame.slots[i].is_empty())


func _lane(path: Vector2) -> void:
	var direction := path.normalized()
	var across := direction.orthogonal()
	var start := ORIGIN + direction * 34
	var end := ORIGIN + path - direction * 37
	var width := 22.0 if _step == 0 else 27.0
	draw_line(start, end, Color("351509dc"), width * 2 + 7, true)
	draw_line(start, end, Color("e7773b9c"), width * 2, true)
	for sign_x: int in [-1, 1]:
		var edge := across * width * sign_x
		draw_line(start + edge, end + edge, BONE, 2.5, true)
		draw_line(start + edge * 0.8, end + edge * 0.8, BRASS, 1.4, true)
	for i in 4:
		var fraction := (i + 0.57 + 0.33 * _amount) / 4.0
		var tip := start.lerp(end, fraction)
		var rear := tip - direction * 14
		var arrow := PackedVector2Array([rear + across * 13, tip, rear - across * 13])
		draw_polyline(arrow, INK, 8, true)
		draw_polyline(arrow, BONE, 4, true)


func _area() -> void:
	var contour := PackedVector2Array()
	var center := Vector2(372, 285)
	var extent := Vector2(343, 167)
	for i in 80:
		var p := Vector2.from_angle(i * TAU / 80.0)
		contour.append(center + Vector2(signf(p.x) * sqrt(absf(p.x)), signf(p.y) * sqrt(absf(p.y))) * extent)
	draw_colored_polygon(contour, Color("c7642844"))
	contour.append(contour[0])
	draw_polyline(contour, INK, 12, true)
	draw_polyline(contour, RUST, 8, true)
	draw_polyline(contour, BONE, 2.5, true)
	var growth := (0.55 + 0.45 * _amount) * (0.7 + 0.23 * _step)
	for i in range(0, 80, 2):
		var base := contour[i]
		var axis := base.direction_to(center)
		var length := (20 + i % 7 * 3) * growth
		_branch(base, axis, length, -1 if i % 4 == 0 else 1)
	for side in [-1, 1]:
		for i in 4:
			_branch(Vector2(372 + side * (60 + 63 * i), 300), Vector2(side, -0.5), 37.0 * growth, side)


func _branch(base: Vector2, axis: Vector2, length: float, side: int) -> void:
	var bend := axis.orthogonal() * side
	var joint := base + axis * length * 0.5 + bend * 6
	var tip := base + axis * length - bend * 4
	var fork := joint + bend * 12 + axis * 7
	for part in [[base, joint, 9.0], [joint, tip, 5.0], [joint, fork, 3.0]]:
		draw_line(part[0], part[1], INK, part[2] + 3, true)
		draw_line(part[0], part[1], RUST, part[2], true)
		draw_line(part[0] + Vector2.UP, part[1], BRASS, 1.8, true)


func _source(angle: float, incline: float) -> void:
	draw_set_transform(ORIGIN, angle)
	draw_circle(Vector2(0, 3), 44, Color("061019a0"))
	for side in [-1, 1]:
		draw_set_transform(ORIGIN, angle, Vector2(side, 1))
		_fill([0, -36, 16, -42, 34, -22, 38, 2, 26, -4, 33, 15, 11, 24, 0, 19], "101923")
		_fill([0, -32, 16, -37, 27, -24, 35, -8, 24, -16, 29, 8, 12, 12, 0, 9], "61412e")
		_fill([0, -32, 14, -34, 24, -26, 12, -28, 16, -14, 0, -9], "ab7445")
		_fill([5, -12, 37, -23, 24, -6, 14, 0], "192431")
		var base := Vector2(13, -8 + 14 * incline)
		var elbow := Vector2(43 + 6 * incline, -32 + 48 * incline)
		var sweep := lerpf(-1.25, 1.95, incline)
		var tip := elbow + Vector2.from_angle(sweep) * 35
		var spur := elbow + Vector2.from_angle(sweep - 0.94) * 22
		_taper(base, elbow, 8, 5)
		_taper(elbow, tip, 5.5, 0.7)
		_taper(elbow, spur, 4.5, 0.6)
		_taper(base.lerp(elbow, 0.55), Vector2(23, -38 + 70 * incline), 3.8, 0.5)
		draw_set_transform(ORIGIN + Vector2.DOWN.rotated(angle) * incline * 12, angle, Vector2(side, 1))
		_fill([0, -17, 15, -12, 20, 2, 10, 15, 8, 30, 0, 35], "111c26")
		_fill([0, -14, 13, -10, 15, 3, 7, 16, 6, 25, 0, 27], "8a6544")
		_fill([0, -14, 9, -9, 3, 10, 0, 24], "ead5a9")
		_fill([5, 8, 18, 1, 12, 11, 6, 14], "131721")
		draw_line(Vector2(8, 10), Vector2(13, 7), BONE, 2.4, true)
	draw_set_transform(Vector2.ZERO)


func _taper(start: Vector2, end: Vector2, width: float, tip: float) -> void:
	var side := start.direction_to(end).orthogonal()
	draw_line(start, end, INK, width * 1.5, true)
	draw_colored_polygon(PackedVector2Array([start + side * width, end + side * tip,
		end - side * tip, start - side * width]), Color("ba8450"))
	draw_line(start + side * width * 0.65, end, BONE, 2.4, true)


func _place(point: Vector2, aimed: bool, occupied: bool) -> void:
	draw_set_transform(point, 0)
	draw_circle(Vector2.ZERO, 36, Color("06111bd1"))
	if occupied:
		draw_arc(Vector2.ZERO, 34, 0, TAU, 48, MOON, 1.7, true)
		_fill([-19, -10, 19, -10, 23, 17, 10, 29, 5, 25, -5, 30, -21, 21], "131b24")
		_fill([-17, -8, 17, -8, 19, 17, 9, 25, 3, 22, -6, 26, -17, 20], "883c29")
		_fill([-8, 4, -5, 24, -15, 19], "d8834f")
		for side in [-1, 1]:
			draw_set_transform(point, 0, Vector2(side, 1))
			_fill([8, -15, 18, -15, 27, -7, 22, 6, 13, 8, 7, 2], "101822")
			_fill([9, -12, 18, -13, 24, -7, 20, 3, 12, 6, 9, 2], "526b7a")
			draw_line(Vector2(11, -11), Vector2(21, -9), MOON, 3, true)
			draw_line(Vector2(12, 5), Vector2(21, 1), BRASS, 2, true)
		draw_set_transform(point, 0)
		draw_circle(Vector2(0, -6), 15, INK)
		draw_circle(Vector2(0, -7), 12, Color("526b81"))
		_fill([-11, -8, -7, -16, 0, -20, 0, 2, -7, 1], "95b4c6")
		_fill([-10, -14, 0, -22, 10, -14, 0, -15], "1e2b34")
		draw_line(Vector2(0, -20), Vector2(0, 5), BRASS, 3, true)
	else:
		for i in 12:
			draw_arc(Vector2.ZERO, 32, i * TAU / 12, (i + 0.55) * TAU / 12, 6, MOON, 2, true)
	if aimed:
		for i in 4:
			draw_set_transform(point, i * PI / 2.0)
			var corner := PackedVector2Array([Vector2(18, -39), Vector2(39, -39), Vector2(39, -18)])
			draw_polyline(corner, INK, 8, true)
			draw_polyline(corner, BONE, 4, true)
			_fill([-7, -43, 7, -43, 0, -34], "ffedc5")
	draw_set_transform(point, 0)
	var plaque := Rect2(-76, 46, 152, 28)
	draw_rect(plaque, BONE if aimed else INK)
	draw_rect(plaque, BRASS if aimed else Color("697f8a"), false, 1)
	draw_set_transform(Vector2.ZERO)


func _fill(coords: Array, tint: String) -> void:
	var points := PackedVector2Array()
	for i in range(0, coords.size(), 2):
		points.append(Vector2(coords[i], coords[i + 1]))
	draw_colored_polygon(points, Color(tint))
