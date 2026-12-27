extends Control

const INK := Color("09131c")
const BRASS := Color("ab8051")
const GILT := Color("f6d79e")


func _draw() -> void:
	var brush := RandomNumberGenerator.new()
	brush.seed = 6117
	_wash(Rect2(0, 0, 1280, 720), Color("1b3040"), INK)
	_valley(brush)
	_wash(Rect2(46, 130, 1188, 228), Color("1d323f"), Color("11212c"))
	_wash(Rect2(46, 358, 1188, 88), Color("101b24"), Color("14232b"))
	_wash(Rect2(46, 446, 1188, 195), Color("1b303a"), Color("0d1923"))
	for i in 550:
		var p := Vector2(brush.randf_range(54, 1170), brush.randf_range(133, 637))
		draw_line(p, p + Vector2(brush.randf_range(4, 58), -1), Color("bdd8df05"), 1.0)
	draw_rect(Rect2(46, 130, 1188, 511), BRASS, false)
	draw_rect(Rect2(49, 133, 1182, 505), Color("ac815333"), false)
	draw_line(Vector2(640, 134), Vector2(640, 446), Color("756047"))
	for y in [358, 446]:
		draw_line(Vector2(49, y), Vector2(1231, y), Color("846844"))
		draw_line(Vector2(49, y + 1), Vector2(1231, y + 1), INK)
		_stud(Vector2(640, y), 5)
	for x in [46, 640, 1234]:
		_stud(Vector2(x, 130), 6)
		_stud(Vector2(x, 641), 5)
	_banner(98, true)
	_banner(692, false)


func _wash(area: Rect2, top: Color, bottom: Color) -> void:
	var a := area.position
	var b := area.end
	draw_polygon(
			PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]),
			PackedColorArray([top, top, bottom, bottom]))


func _shape(tint: Color, points: Array) -> void:
	draw_colored_polygon(PackedVector2Array(points), tint)


func _valley(brush: RandomNumberGenerator) -> void:
	_wash(Rect2(0, 0, 1280, 130), Color("203447"), Color("94aeb0"))
	var moon := Vector2(842, 50)
	for radius in range(150, 17, -4):
		draw_circle(moon, radius, Color("c4e7ef08"))
	draw_circle(moon, 25, Color("e4f1de"), true, -1.0, true)
	for i in 70:
		var p := Vector2(brush.randf_range(400, 1180), brush.randf_range(2, 81))
		var tail := Vector2(brush.randf_range(12, 144), -brush.randf_range(1, 7))
		var mist := Color("daebeb24") if i % 3 else Color("1d30462d")
		_shape(mist, [p, p + tail * 0.6 - Vector2(0, brush.randf_range(1, 8)), p + tail])
	_shape(Color("425f74"), [Vector2(394, 130), Vector2(525, 16), Vector2(577, 42),
			Vector2(600, 34), Vector2(687, 77), Vector2(716, 62), Vector2(773, 95),
			Vector2(823, 73), Vector2(872, 90), Vector2(959, 32), Vector2(1072, 130)])
	_shape(Color("8ba3ab"), [Vector2(525, 16), Vector2(577, 42), Vector2(600, 34),
			Vector2(687, 77), Vector2(607, 48), Vector2(621, 60), Vector2(558, 39),
			Vector2(569, 55)])
	_shape(Color("97acb1"), [Vector2(872, 90), Vector2(959, 32), Vector2(932, 61),
			Vector2(934, 53), Vector2(910, 76), Vector2(917, 65)])
	var tint := [Color("334f60"), Color("213a4b"), Color("102330")]
	for layer in 3:
		for x in range(284, 1280, 4):
			var distance := absf(x - 813.0)
			var y := 99.0 + layer * 16.0 - minf(82.0, distance * 0.21)
			y += 9 * sin(x * 0.027 + layer * 2.4) + brush.randf_range(-2, 2)
			if y < 130:
				draw_rect(Rect2(x, y, 4, 130 - y), tint[layer])
				_fir(Vector2(x, y + 2), brush.randf_range(4, 10 + distance * 0.045), tint[layer])
	_shape(Color("132838"), [Vector2(844, 130), Vector2(931, 102), Vector2(953, 89),
			Vector2(1011, 81), Vector2(1039, 64), Vector2(1148, 130)])
	_tower(Vector2(952, 97), 0.58)
	_tower(Vector2(989, 93), 1.0)
	_tower(Vector2(1023, 83), 0.69)
	_shape(Color("a34d33"), [Vector2(989, 13), Vector2(966, 10), Vector2(950, 14),
			Vector2(966, 16), Vector2(970, 21), Vector2(989, 19)])
	draw_line(Vector2(989, 11), Vector2(989, 23), Color("152839"), 2)
	draw_line(Vector2(989, 13), Vector2(966, 10), Color("f3a965"), 1)
	for i in 20:
		var x := brush.randf_range(853, 1045)
		var y := 128.0 - (x - 853) * 0.17 + brush.randf_range(-4, 8)
		if y < 127:
			_light(Vector2(x, y), brush.randf_range(0.55, 1.4))
	draw_rect(Rect2(0, 0, 286, 130), INK)
	draw_polygon(
			PackedVector2Array([Vector2(286, 0), Vector2(700, 0), Vector2(700, 130), Vector2(286, 130)]),
			PackedColorArray([INK, Color(INK, 0), Color(INK, 0), INK]))


func _fir(p: Vector2, height: float, color: Color) -> void:
	_shape(color, [p + Vector2(-height * 0.22, 0), p - Vector2(0, height),
			p + Vector2(height * 0.19, 0)])


func _tower(p: Vector2, factor: float) -> void:
	draw_set_transform(p, 0, Vector2.ONE * factor)
	draw_rect(Rect2(-13, -39, 26, 42), Color("10202e"))
	draw_rect(Rect2(-13, -39, 8, 41), Color("354957"))
	_shape(Color("112432"), [Vector2(-19, -37), Vector2(0, -75), Vector2(18, -37)])
	_shape(Color("416071"), [Vector2(-19, -37), Vector2(0, -75), Vector2(-8, -39)])
	draw_line(Vector2(-19, -37), Vector2(0, -75), Color("9ab7bf"), 1.2, true)
	draw_line(Vector2(-16, -36), Vector2(11, -36), Color("8f7053"), 1)
	for x in [-9, -1, 7]:
		_light(Vector2(x, -28), 1.4)
	draw_set_transform(Vector2.ZERO)


func _light(p: Vector2, radius: float) -> void:
	draw_circle(p, radius * 6, Color("f7893c12"))
	draw_circle(p, radius * 3, Color("ff9f4b39"))
	draw_rect(Rect2(p, Vector2(radius * 1.5, radius * 3)), Color("ffd694"))


func _stud(p: Vector2, radius: float) -> void:
	var w := Vector2(radius, 0)
	var h := Vector2(0, radius)
	_shape(BRASS, [p - w, p - h, p + w, p + h])
	_shape(GILT, [p - w, p - h, p + w])


func _banner(x: float, first: bool) -> void:
	draw_set_transform(Vector2(x, 140))
	var cloth := Color("853f2c") if first else Color("28576b")
	_shape(INK, [Vector2(-30, 0), Vector2(32, 0), Vector2(32, 103),
			Vector2(3, 132), Vector2(-30, 103)])
	_shape(cloth, [Vector2(-30, 0), Vector2(30, 0), Vector2(30, 98),
			Vector2(20, 107), Vector2(15, 103), Vector2(16, 111), Vector2(0, 126),
			Vector2(-30, 98)])
	_shape(Color("09101d4b"), [Vector2(-23, 1), Vector2(-8, 1),
			Vector2(0, 126), Vector2(-19, 103)])
	_shape(Color("fff3cf1f"), [Vector2(9, 1), Vector2(24, 1),
			Vector2(22, 88), Vector2(15, 103)])
	draw_polyline(PackedVector2Array([Vector2(-26, 3), Vector2(-26, 95), Vector2(0, 119),
			Vector2(26, 95), Vector2(26, 3)]), Color("dcb477ae"), 1.4, true)
	draw_rect(Rect2(-33, -2, 66, 6), Color("63442e"))
	draw_line(Vector2(-33, -2), Vector2(33, -2), GILT, 1.5)
	for side in [-30, 30]:
		_stud(Vector2(side, 1), 4.5)
	var center := Vector2(0, 53)
	draw_arc(center, 20, 0, TAU, 48, Color("fae3b483"), 1.4, true)
	if first:
		_shape(GILT, [Vector2(-4, 64), Vector2(-4, 36), Vector2(0, 22),
				Vector2(4, 36), Vector2(4, 64)])
		draw_line(Vector2(0, 35), Vector2(0, 80), BRASS, 2)
		draw_line(Vector2(-13, 64), Vector2(13, 64), GILT, 3)
		_stud(Vector2(0, 81), 4)
	else:
		draw_polyline(PackedVector2Array([Vector2(-12, 35), Vector2(12, 35), Vector2(-12, 71),
				Vector2(12, 71), Vector2(-12, 35)]), GILT, 2.3, true)
		_shape(GILT, [Vector2(-7, 42), Vector2(7, 42), Vector2(0, 53)])
		_shape(GILT, [Vector2(-9, 69), Vector2(9, 69), Vector2(0, 63)])
		draw_line(Vector2(0, 51), Vector2(0, 66), GILT, 1)
	_stud(Vector2(0, 96), 3)
	draw_set_transform(Vector2.ZERO)
