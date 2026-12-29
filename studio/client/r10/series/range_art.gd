extends Control

const INK := Color("091720")
const BRASS := Color("a58050")
const GLINT := Color("f6d69d")


func _draw() -> void:
	var brush := RandomNumberGenerator.new()
	brush.seed = 1020
	_wash(Rect2(0, 0, 1280, 720), Color("233948"), Color("08151e"))
	_range(brush)
	_wash(Rect2(46, 110, 1188, 270), Color("203844"), Color("10222e"))
	_wash(Rect2(46, 380, 1188, 137), Color("423327"), Color("251f1d"))
	_wash(Rect2(46, 517, 1188, 129), Color("172b35"), Color("101e27"))
	draw_rect(Rect2(308, 156, 604, 224), Color("0711165c"))
	draw_rect(Rect2(47, 282, 1186, 98), Color("8abdd20a"))
	for i in 680:
		var p := Vector2(brush.randf_range(51, 1170), brush.randf_range(114, 641))
		draw_line(p, p + Vector2(brush.randf_range(5, 58), -1), Color("e6daa406"))
	for y in [156, 282, 380, 517]:
		draw_line(Vector2(47, y + 1), Vector2(1233, y + 1), INK)
		draw_line(Vector2(47, y), Vector2(1233, y), BRASS if y >= 380 else Color("495a5b"))
	for x in [308, 912]:
		draw_line(Vector2(x, 157), Vector2(x, 380), Color("5b6764"))
	draw_line(Vector2(564, 393), Vector2(564, 504), Color("806242"))
	draw_rect(Rect2(46, 110, 1188, 536), BRASS, false)
	draw_rect(Rect2(49, 113, 1182, 530), Color("d1ac6935"), false)
	for x in [46, 1234]:
		for y in [110, 380, 517, 646]:
			_rivet(Vector2(x, y), 6)
	_badge()


func _wash(box: Rect2, top: Color, bottom: Color) -> void:
	var a := box.position
	var b := box.end
	draw_polygon(PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]),
			PackedColorArray([top, top, bottom, bottom]))


func _rivet(p: Vector2, r: float) -> void:
	var dx := Vector2(r, 0)
	var dy := Vector2(0, r)
	draw_colored_polygon(PackedVector2Array([p - dx, p - dy, p + dx, p + dy]), BRASS)
	draw_colored_polygon(PackedVector2Array([p - dx, p - dy, p + dx]), GLINT)


func _range(brush: RandomNumberGenerator) -> void:
	_wash(Rect2(0, 0, 1280, 110), Color("465975"), Color("efad7f"))
	var sun := Vector2(896, 53)
	for r in range(110, 15, -4):
		draw_circle(sun, r, Color("ffbf7909"))
	draw_circle(sun, 17, Color("ffe6af"), true, -1, true)
	for i in 42:
		var p := Vector2(brush.randf_range(703, 1160), brush.randf_range(5, 72))
		var tail := Vector2(brush.randf_range(35, 136), -4)
		draw_colored_polygon(PackedVector2Array([p, p + tail * 0.6 - Vector2(0, 5),
				p + tail]), Color("ffdbad2a"))
	for layer in 3:
		var tint := [Color("705d63"), Color("394659"), Color("182e3c")]
		for x in range(650, 1280, 4):
			var y := 60.0 + layer * 17 + 12 * sin(x * 0.021 + layer) + 4 * sin(x * 0.048)
			y = minf(109.0, y + brush.randf_range(-2, 2))
			draw_rect(Rect2(x, y, 4, 110 - y), tint[layer])
			if layer > 0:
				var h := brush.randf_range(4, 19) + maxf(x - 1130, 0) * 0.32
				draw_colored_polygon(PackedVector2Array([Vector2(x - 5, y + 3),
						Vector2(x, y - h), Vector2(x + 6, y + 3)]), tint[layer])
	for y in [83, 98]:
		draw_line(Vector2(756, y + 9), Vector2(1280, y - 6), INK, 5)
	for x in range(764, 1280, 50):
		var y := 85.0 - (x - 764) * 0.03
		draw_rect(Rect2(x, y, 8, 110 - y), INK)
		draw_line(Vector2(x, y), Vector2(x + 8, y), BRASS, 1.4)
	_target(Vector2(994, 67), 0.62)
	_target(Vector2(1096, 49), 1.0)
	draw_rect(Rect2(0, 0, 650, 110), INK)
	draw_polygon(PackedVector2Array([Vector2(650, 0), Vector2(896, 0),
			Vector2(896, 110), Vector2(650, 110)]),
			PackedColorArray([INK, Color(INK, 0), Color(INK, 0), INK]))


func _target(p: Vector2, factor: float) -> void:
	draw_set_transform(p, 0, Vector2.ONE * factor)
	for side in [-1, 1]:
		var foot := Vector2(29 * side, 60)
		draw_line(Vector2.ZERO, foot, INK, 9)
		draw_line(Vector2(-3, 0), foot - Vector2(3, 0), Color("865636"), 2)
	draw_circle(Vector2(4, 2), 36, INK, true, -1, true)
	var rings := [Color("533424"), Color("c78c53"), Color("e6c793"),
			Color("9a4028"), Color("f2d89e"), Color("9a4028")]
	for i in rings.size():
		draw_circle(Vector2.ZERO, 36 - i * 6, rings[i], true, -1, true)
	for y in range(-28, 29, 6):
		var x := sqrt(32 * 32 - y * y)
		draw_line(Vector2(-x, y), Vector2(x, y), Color("57301c4a"))
	draw_arc(Vector2.ZERO, 34, 2.9, 5.0, 32, GLINT, 2, true)
	for angle in [0.19, 0.48]:
		draw_set_transform(p + Vector2(0, 6 if angle < 0.3 else -4) * factor,
				angle, Vector2.ONE * factor)
		draw_line(Vector2.ZERO, Vector2(-74, 0), INK, 4, true)
		draw_line(Vector2(0, -1), Vector2(-74, -1), GLINT, 1.4, true)
		draw_colored_polygon(PackedVector2Array([Vector2(-56, 0), Vector2(-64, -5),
				Vector2(-76, -5), Vector2(-72, 0), Vector2(-76, 5),
				Vector2(-64, 5)]), Color("873c29"))
		draw_line(Vector2(-56, 0), Vector2(-72, 0), GLINT, 1, true)
	draw_set_transform(Vector2.ZERO)


func _badge() -> void:
	var p := Vector2(105, 448)
	draw_circle(p, 39, Color("221e1d"))
	draw_arc(p, 39, 0, TAU, 64, BRASS, 1.5, true)
	draw_arc(p, 34, 0, TAU, 64, Color("6b5137"), 1, true)
	for angle in [-0.62, 0.62, 0.0]:
		draw_set_transform(p, angle)
		draw_line(Vector2(0, -18), Vector2(0, 25), GLINT, 2, true)
		draw_colored_polygon(PackedVector2Array([Vector2(0, -29), Vector2(5, -15),
				Vector2(0, -18), Vector2(-5, -15)]), GLINT)
		for side in [-1, 1]:
			draw_line(Vector2(0, 15), Vector2(side * 4, 24), BRASS, 2.5, true)
	draw_set_transform(Vector2.ZERO)
	_rivet(p, 5)
