extends Node2D

const CENTER := Vector2(408, 363)
const ASPECT := Vector2(1.0, 0.63)
const FIELD := Rect2(36, 105, 744, 486)
const METAL := Color("926f49")


func _draw() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 501
	draw_rect(Rect2(0, 0, 1280, 720), Color("09141e"))
	_glow(Vector2(155, 44), Vector2(440, 290), Color("5477960b"))
	draw_rect(FIELD, Color("101e27"))
	# Один неподвижный слой под всеми моментами записи.
	_paving(rng)
	_glow(Vector2(406, 301), Vector2(311, 171), Color("9bdafa08"))
	for x in [96, 720]:
		_lamp(Vector2(x, 184))
	_frame(FIELD, METAL)
	var panel := Rect2(800, 105, 444, 486)
	draw_rect(panel, Color("112431"))
	for i in 48:
		draw_rect(Rect2(801, 106 + i * 10, 442, 10), Color(0.01, 0.04, 0.06, i * 0.009))
	_frame(panel, Color("536772"))
	draw_line(Vector2(36, 612), Vector2(1244, 612), Color("43535a"), 1)
	for x in [626, 640, 654]:
		_jewel(Vector2(x, 612), 5 if x == 640 else 3)


func _paving(rng: RandomNumberGenerator) -> void:
	for band in 7:
		var count := 8 + band * 5
		var radius := band * 52.0
		for i in count:
			var a := TAU * (i + band * 0.43) / count
			var b := a + TAU / count
			var outer := radius + 50.0
			var inner := radius + 1.0
			var p := CENTER + Vector2.from_angle(a + 0.003) * inner * ASPECT
			var q := CENTER + Vector2.from_angle(a + 0.003) * outer * ASPECT
			var r := CENTER + Vector2.from_angle(b - 0.003) * outer * ASPECT
			var s := CENTER + Vector2.from_angle(b - 0.003) * inner * ASPECT
			var base := Color("203440").lerp(Color("526878"), rng.randf_range(0.1, 0.71))
			var light := base.lightened(0.09)
			var dark := base.darkened(0.21)
			draw_polygon(PackedVector2Array([p, q, r, s]), PackedColorArray([base, light, base, dark]))
			draw_line(q, r, Color("9ac1d145"), 1.3, true)
			draw_line(p, q, Color("08131b80"), 1.4, true)
			if rng.randf() < 0.4:
				var joint := q.lerp(r, 0.43)
				var split := joint.lerp(p, 0.31)
				draw_polyline(PackedVector2Array([joint, split, split + Vector2(4, 1),
					split + Vector2(9, -5)]), Color("0514257a"), 1.6, true)
	for i in 1350:
		var point := CENTER + Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * 361.0 * ASPECT
		var tint := Color("06141d32") if i % 3 else Color("adc6c624")
		draw_line(point, point + Vector2(rng.randf_range(1, 10), rng.randf_range(-2, 2)), tint, rng.randf_range(1, 3), true)
	draw_set_transform(CENTER, 0.0, ASPECT)
	for radius in [83, 92, 317, 325, 357]:
		draw_arc(Vector2.ZERO, radius, 0, TAU, 144, Color("101d28b5"), 5, true)
		draw_arc(Vector2.ZERO, radius, 0, TAU, 144, Color("b49762ac"), 1.7, true)
	for i in 96:
		var spoke := Vector2.from_angle(i * TAU / 96.0)
		draw_line(spoke * 331, spoke * (351 if i % 4 == 0 else 341), Color("d2ac7277"), 2, true)
	for i in 8:
		var axis := Vector2.from_angle(i * TAU / 8.0)
		var side := axis.orthogonal() * 12
		var tip := axis * (81 if i % 2 == 0 else 54)
		draw_colored_polygon(PackedVector2Array([axis * 12, axis * 26 + side, tip]), Color("cab27a66"))
		draw_colored_polygon(PackedVector2Array([axis * 12, axis * 26 - side, tip]), Color("111d2888"))
	draw_set_transform(Vector2.ZERO)


func _glow(at: Vector2, radius: Vector2, tint: Color) -> void:
	draw_set_transform(at, 0, Vector2(1.0, radius.y / radius.x))
	for i in range(16, 0, -1):
		draw_circle(Vector2.ZERO, radius.x * i / 16.0, tint)
	draw_set_transform(Vector2.ZERO)


func _lamp(at: Vector2) -> void:
	_glow(at, Vector2(58, 76), Color("ff894016"))
	draw_set_transform(at, 0.0)
	draw_circle(Vector2(0, 7), 24, Color("060f17c2"))
	draw_circle(Vector2.ZERO, 21, Color("683726"))
	draw_arc(Vector2.ZERO, 19, 0, TAU, 32, Color("c68a4d"), 3, true)
	draw_circle(Vector2.ZERO, 15, Color("2c1a17"))
	for i in range(-2, 3):
		var base := Vector2(5 * i, 7 - absi(i))
		var top := base + Vector2(3 * i - 5, -38 + absi(i) * 9)
		draw_colored_polygon(PackedVector2Array([base + Vector2(-5, 0),
			base.lerp(top, 0.5) + Vector2(-6, 0), top, base + Vector2(6, -7)]), Color("ff8c35d3"))
		draw_line(base, base.lerp(top, 0.56), Color("ffe6a4"), 4, true)
		draw_circle(top + Vector2(i * 6, -9), 1.3, Color("ffe3a3"))
	draw_set_transform(Vector2.ZERO)
	_glow(at, Vector2(30, 28), Color("ffc26110"))


func _frame(bounds: Rect2, edge: Color) -> void:
	draw_rect(bounds, edge, false, 1)
	draw_rect(bounds.grow(-5), Color(edge, 0.45), false, 1)
	for x in [-1, 1]:
		for y in [-1, 1]:
			var corner := bounds.get_center() + (bounds.size * 0.5 - Vector2(6, 6)) * Vector2(x, y)
			draw_line(corner - Vector2(21 * x, 0), corner - Vector2(0, 21 * y), METAL, 1.5, true)
			_jewel(corner, 4)


func _jewel(at: Vector2, extent: float) -> void:
	draw_set_transform(at, PI / 4.0)
	var square := Rect2(-extent, -extent, extent * 2, extent * 2)
	draw_rect(square, Color("c99c5c"))
	draw_rect(square.grow(-1.5), Color("723e25"))
	draw_set_transform(Vector2.ZERO)
