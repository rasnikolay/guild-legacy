extends Node2D

# Painted landmarks belong to a room. Their animation is mirrored with
# the room texture. The closer hanging props use a separate camera layer.
const LIGHT := preload("res://features/room_details/light.svg")
const BRASS := Color("#e6b56f")
const DARK := Color("#15222b")
var _scene := 0
var _room := 1
var _time := 0.0
var _crossing := false
var _passage := 0.0


func place(scene_id: int, room: int) -> void:
	_scene = scene_id
	_room = room
	visible = scene_id >= 3
	# Redraw even when the previous route ended on the same sampled tick.
	_crossing = false
	_passage = 0.0
	queue_redraw()


func seek(seconds: float, crossing: bool, passage: float) -> void:
	if not crossing:
		seconds = floorf(seconds * 30.0) / 30.0
		if _time == seconds and not _crossing and _passage == passage:
			return
	_time = seconds
	_crossing = crossing
	_passage = passage
	queue_redraw()


func _draw() -> void:
	if _crossing:
		_room_detail(_room - 1, -1280.0)
	_room_detail(_room, 0.0)


func _room_detail(number: int, offset: float) -> void:
	# The centre of the passage is open ground, including the mirrored side.
	if _passage >= 1.0:
		return
	var flipped := number == 2
	var origin := Vector2(offset + (1280.0 if flipped else 0.0), 0.0)
	draw_set_transform(origin, 0.0, Vector2(-1.0 if flipped else 1.0, 1.0))
	var t := _time + 2.7 * number
	# Dim room-bound mechanisms as the open path replaces the painting.
	var weight := 1.0 - _passage
	match _scene:
		3:
			_water(t, weight)
			_capstan(Vector2(196, 189.5), 33.0, 0.4 * sin(t * 0.81), weight)
			_salt(t, weight)
		4:
			_capstan(Vector2(118, 289), 76.0, 0.34 * t, weight)
			_capstan(Vector2(1145, 384), 85.0, -0.29 * t, weight)
			_fibres(t, weight)
		5:
			_updraft(t, weight)
		6:
			_court(t, weight, number)
		7:
			_current(t, weight, number)
		8, 9:
			for side in 2:
				_works(t + 0.6 * side, weight, side, number)
	draw_set_transform(Vector2.ZERO)


func _water(t: float, weight: float) -> void:
	for i in 36:
		var age := fposmod(t * 0.34 + 0.618 * i, 1.0)
		var x := 396.0 + fposmod(177.0 * i + age * 29.0, 506.0)
		var y := 96.0 + fmod(37.0 * i, 62.0) + 2.0 * sin(t * 2.2 + i)
		var length := 3.0 + 29.0 * sin(PI * age)
		var tint := Color("#ffefb9") if i % 4 == 0 else Color("#81e2d5")
		draw_line(Vector2(x, y), Vector2(x + length, y - 2),
				Color(tint, sin(PI * age) * 0.65 * weight), 1.6, true)


func _capstan(at: Vector2, radius: float, angle: float, strength: float) -> void:
	if strength <= 0.0:
		return
	for i in 6:
		var arm := Vector2.from_angle(angle + TAU * i / 6.0)
		var near := at + arm * (0.25 * radius)
		var far := at + arm * (0.92 * radius)
		draw_line(near, far, Color(DARK, strength), radius * 0.14, true)
		draw_line(near, far, Color(BRASS, strength), radius * 0.058, true)
		draw_circle(far, radius * 0.064, Color(DARK, strength))
		draw_circle(far - Vector2.ONE, radius * 0.042, Color(BRASS, strength))
	draw_arc(at, radius * 0.87, angle, angle + PI * 0.31, 14,
			Color(Color("#ffe3a2"), strength * 0.83), 2.0, true)


func _salt(t: float, strength: float) -> void:
	for i in 17:
		var age := fposmod(t * 0.22 + 0.39 * i, 1.0)
		var at := Vector2(63 + 13 * (i % 9), 396 + (31 * i) % 42)
		if i >= 9:
			at = Vector2(1045 + 15 * (i - 9), 247 + (17 * i) % 32)
		var gleam := pow(sin(PI * age), 12.0) * strength
		if gleam < 0.004:
			continue
		var tint := Color(0.94, 1.0, 0.94, gleam)
		draw_line(at - Vector2(3, 0), at + Vector2(3, 0), tint, 1.2)
		draw_line(at - Vector2(0, 6), at + Vector2(0, 6), tint, 1.4)


func _fibres(t: float, strength: float) -> void:
	for i in 22:
		var age := fposmod(t * 0.17 + i * 0.71, 1.0)
		var at := Vector2(96 + 9 * (i % 11), 338 + i * 4)
		if i >= 11:
			at.x += 985.0
		at += Vector2(sin(t * 1.8 + i) * 18.0, -152.0 * age)
		var tangent := Vector2.from_angle(2.4 * t + i) * 5.0
		draw_line(at, at + tangent, Color(BRASS, strength * 0.72 * sin(PI * age)), 1.6, true)


func _updraft(t: float, strength: float) -> void:
	for i in 10:
		var age := fposmod(t * 0.065 + 0.37 * i, 1.0)
		var center := Vector2(90.0 + 89.0 * sin(t * 0.37 + i), 548.0 - 341.0 * age)
		if i % 2 == 0:
			center.x = 1280.0 - center.x
		var size := Vector2(112, 52) * (0.63 + age)
		draw_texture_rect(LIGHT, Rect2(center - size, size * 2.0), false,
				Color(0.75, 0.89, 0.94, 0.36 * sin(PI * age) * strength))
	for i in 4:
		var age := fposmod(0.048 * t + i * 0.045, 1.0)
		var center := Vector2(389 + age * 479, 127 + sin(t * 0.72 + i * 0.4) * 21)
		var wing := Vector2(10, -5 * sin(t * 4.2 + i))
		var ink := Color(DARK, sin(PI * age) * strength)
		draw_polyline(PackedVector2Array([center + Vector2(-wing.x, wing.y),
				center + Vector2(-4, -2), center, center + Vector2(4, -2), center + wing]),
				ink, 1.8, true)


func _court(t: float, weight: float, number: int) -> void:
	if weight <= 0.0:
		return
	# These pendants belong to the architecture. Use a slow common breeze,
	# independent of the attack cadence and of which enemies are alive.
	for side in 2:
		var at := Vector2(158 if side == 0 else 1122, 296)
		var drift := 8 * sin(t * 0.96 + side) + 3 * sin(t * 1.87)
		var joint := at + Vector2(drift, 52)
		var end := joint + Vector2(drift * 0.68, 34)
		draw_line(at, joint, Color(DARK, weight), 6, true)
		draw_line(at, joint, Color(BRASS, weight), 2, true)
		draw_circle(joint, 7, Color(DARK, weight))
		draw_circle(joint, 4, Color(BRASS, weight))
		match number:
			1:
				for x in [-9, 9]:
					draw_line(joint, end + Vector2(x, 0), Color(DARK, weight), 7, true)
					draw_line(joint, end + Vector2(x, 0), Color(BRASS, weight), 4, true)
			2:
				for x in [-12, 0, 12]:
					draw_line(joint, end + Vector2(x, -absf(x) * 0.6),
							Color(0.69, 0.24, 0.14, weight), 7, true)
			3:
				var disk := end + Vector2(0, 9)
				draw_line(joint, disk, Color(BRASS, weight), 4, true)
				draw_circle(disk, 39, Color(DARK, weight), true, -1, true)
				for radius in [35, 29, 13]:
					draw_arc(disk, radius, 0, TAU, 40, Color(BRASS, weight), 3, true)
				draw_circle(disk, 9, Color(BRASS, weight))
				draw_arc(disk, 32, -2.7 + drift * 0.04, -1.5 + drift * 0.04,
						12, Color(1.0, 0.92, 0.65, weight), 4, true)
		for i in 7:
			var age := fposmod(t * 0.117 + i * 0.381 + side * 0.2, 1.0)
			var pos := at + Vector2(42 * sin(i * 6.7 + age * 5), age * 156 + 13)
			draw_line(pos, pos + Vector2(4, 1), Color(BRASS, sin(PI * age) * weight * 0.65), 2)


func _current(t: float, weight: float, number: int) -> void:
	if weight <= 0.0:
		return
	# Foam travels around the hull, through the gap under the stern
	# and over the two submerged stones upstream. It never crosses the deck.
	for i in 26:
		var age := fposmod(t * (0.25 + 0.024 * (i % 3)) + 0.618 * i, 1.0)
		var x := 16.0 + (i % 5) * 7.0 + 8.0 * sin(7.0 * age + i)
		var y := 100.0 + 385.0 * age
		if i >= 10:
			x = 119 + (i % 6) * 14 + sin(age * 5 + i) * 9
			y = 416 + age * 128
		if i >= 18:
			x = 510 + (i % 4) * 24 + 14 * sin(age * 4 + i)
			y = 60 + age * 78
		var point := Vector2(x, y)
		var curl := Vector2(4.5 * sin(i + 8 * age), 6 + 8 * sin(PI * age))
		var stroke := PackedVector2Array([point - curl, point,
				point + Vector2(curl.x * 0.35, curl.y * 0.36)])
		draw_polyline(stroke, Color(0.82, 1.0, 0.91, weight * sin(PI * age) * 0.73), 2, true)
	var mast := Vector2(109, 139)
	var wind := sin(t * 1.74) * 6 + sin(t * 3.2) * 2
	var end := mast + Vector2(-58, 12 + wind)
	var edge := PackedVector2Array([mast, end, end + Vector2(12, 6), end + Vector2(0, 13),
			mast + Vector2(3, 14)])
	draw_colored_polygon(edge, Color(0.70, 0.21, 0.13, weight))
	draw_line(mast, end, Color(BRASS, weight), 2, true)
	# One, two or three mooring knots distinguish the halls in still light.
	for i in number:
		var knot := Vector2(160, 406).bezier_interpolate(Vector2(193.333, 448),
				Vector2(218, 497), Vector2(234, 553), 0.18 + i * 0.17)
		draw_circle(knot, 7, Color(DARK, weight))
		draw_arc(knot, 5, 0, TAU, 12, Color(BRASS, weight), 2, true)


func _works(t: float, opacity: float, side: int, number: int) -> void:
	if opacity <= 0.0:
		return
	var sign_x := 1.0 if side == 0 else -1.0
	var center := Vector2(123 if side == 0 else 1157, 252)
	if _scene == 8:
		for i in 8:
			var axis := Vector2.from_angle(0.52 * t * sign_x + TAU * i / 8.0)
			var tip := center + axis * 73
			var fin := axis.orthogonal() * 11.0
			draw_line(center, tip, Color(DARK, opacity), 12, true)
			draw_line(center, tip, Color(BRASS, opacity), 5, true)
			draw_line(tip - fin, tip + fin, Color("#9bddd2", opacity), 4, true)
		draw_circle(center, 20, Color(DARK, opacity))
		draw_arc(center, 15, 0, TAU, 22, Color(BRASS, opacity), 6, true)
		for i in 8:
			var age := fposmod(t * 0.8 + i * 0.618, 1.0)
			var drop := center + Vector2((-79 + i * 3) * sign_x, 83 + 91 * age * age)
			draw_line(drop, drop + Vector2(-sign_x * 2, 4 + 8 * age),
					Color(0.74, 1, 0.94, opacity * sin(PI * age)), 2, true)
	else:
		var flicker := 0.67 + 0.11 * sin(3.1 * t) + 0.13 * sin(5.3 * t)
		draw_texture_rect(LIGHT, Rect2(center - Vector2(110, 82), Vector2(220, 236)),
				false, Color(1, 0.44, 0.1, flicker * opacity))
		for i in 13:
			var age := fposmod(t * (0.32 + 0.032 * (i % 5)) + i * 0.37, 1.0)
			var spark := center + Vector2((i * 8 - 52) * sign_x + 7 * sin(i + age * 5), 84 - 124 * age)
			draw_line(spark, spark + Vector2(2, 5), Color(1, 0.89, 0.53, opacity * sin(PI * age)), 2, true)
	for i in number:
		var stud := center + Vector2((76 - 5 * i) * sign_x, 124 + i * 26)
		draw_circle(stud, 7, Color(DARK, opacity))
		draw_circle(stud, 4, Color(BRASS, opacity))
