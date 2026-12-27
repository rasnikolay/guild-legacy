extends Control
# Неподвижный разрез. Его рисунок остаётся в кеше CanvasItem при движении камеры.

const NIGHT := Color("0d1922")
const OAK := Color("704536")
const EDGE := Color("b98350")
const GILT := Color("ffdb88")
const STEEL := Color("8ba3ab")

var plots: Array = []
var tower := false


static func box(index: int) -> Rect2:
	var y := 62 if index < 4 else (207 if index < 8 else 380)
	return Rect2(28 + index % 4 * 192, y, 176, 128)


func _draw() -> void:
	_landscape()
	_roofs()
	for i in plots.size():
		var plot: Dictionary = plots[i]
		draw_set_transform(box(i).position)
		_shell(i >= 8, plot.occupied)
		if plot.occupied:
			_furniture(plot.art)
		else:
			_scaffold()
	draw_set_transform(Vector2.ZERO)


func _shape(points: Array, tint: Color) -> void:
	var polygon := PackedVector2Array()
	for i in range(0, points.size(), 2):
		polygon.append(Vector2(points[i], points[i + 1]))
	draw_colored_polygon(polygon, tint)


func _wash(box_rect: Rect2, top: Color, bottom: Color) -> void:
	var a := box_rect.position
	var b := box_rect.end
	draw_polygon(PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]),
			PackedColorArray([top, top, bottom, bottom]))


func _landscape() -> void:
	_wash(Rect2(0, 0, 808, 349), Color("29495f"), Color("d3b38b"))
	for radius: int in [51, 36, 24]:
		draw_circle(Vector2(536, 29), radius, Color("f6f2cb10"))
	draw_circle(Vector2(536, 29), 17, Color("f0edca"), true, -1, true)
	var brush := RandomNumberGenerator.new()
	brush.seed = 1104
	for i in 55:
		var x := brush.randf_range(0, 808)
		var y := brush.randf_range(2, 92)
		_shape([x, y, x + 24, y - 3, x + brush.randf_range(28, 95), y], Color("fae2bb19"))
	_shape([0, 51, 78, 4, 192, 52, 248, 28, 284, 35, 348, 7, 443, 48, 512, 38,
			538, 52, 679, 12, 732, 39, 808, 21, 808, 349, 0, 349], Color("314b5d"))
	_shape([286, 35, 348, 7, 443, 48, 358, 21, 369, 34, 337, 17], Color("7a99a4"))
	_shape([540, 52, 679, 12, 732, 39, 685, 23, 682, 32, 664, 22], Color("7592a0"))
	for side: int in [0, 760]:
		for i in 16:
			var x: float = side + brush.randf_range(0, 48)
			var y := brush.randf_range(60, 297)
			_shape([x - 34, 349, x, y, x + 38, 349], Color("1c3439"))
			for j in 8:
				var h := y + j * 14
				_shape([x, h, x - 10 - j, h + 28, x + 13 + j, h + 30], Color("1c3439"))
	draw_rect(Rect2(14, 58, 780, 292), Color("281f20"))
	for y: int in [57, 199, 343]:
		draw_rect(Rect2(9, y - 5, 790, 10), OAK)
		draw_line(Vector2(9, y - 5), Vector2(799, y - 5), EDGE, 2)
		for x in range(20, 800, 192):
			draw_rect(Rect2(x - 5, y - 5, 10, 10), NIGHT)
			draw_circle(Vector2(x, y), 2.5, EDGE)
	_wash(Rect2(0, 349, 808, 183), Color("2c323b"), Color("111923"))
	for i in 225:
		var x := brush.randf_range(0, 808)
		var y := brush.randf_range(352, 532)
		var w := brush.randf_range(7, 37)
		_shape([x, y, x + w, y - 3, x + 0.6 * w, y + 6, x - 2, y + 3], Color("71838d29"))
	draw_line(Vector2(0, 349), Vector2(808, 349), Color("75816d"), 4)
	draw_rect(Rect2(332, 350, 144, 25), NIGHT)
	draw_string(get_theme_default_font(), Vector2(332, 368), "Под землёй",
			HORIZONTAL_ALIGNMENT_CENTER, 144, 15, Color("e1c192"))


func _roofs() -> void:
	for i in 4:
		var x := box(i).get_center().x
		draw_set_transform(Vector2(x, 0))
		if tower and i > 0:
			draw_rect(Rect2(-96, 29, 192, 26), Color("2d3e4c"))
			for brick in range(-96, 96, 32):
				draw_rect(Rect2(brick, 16, 20, 15), Color("324653"))
				draw_line(Vector2(brick, 16), Vector2(brick + 20, 16), STEEL, 2)
				draw_rect(Rect2(brick + 7, 36, 5, 11), GILT)
			draw_line(Vector2(-96, 30), Vector2(96, 30), STEEL)
		else:
			var apex := 11 if i % 2 == 0 else 24
			draw_rect(Rect2(47, 21, 15, 33), Color("352e31"))
			draw_rect(Rect2(44, 18, 21, 6), Color("765449"))
			_shape([-105, 54, -13, apex, 25, apex + 5, 105, 54], Color("152737"))
			_shape([-105, 54, -13, apex, -45, 54], Color("446171"))
			draw_line(Vector2(-105, 54), Vector2(-13, apex), STEEL, 2, true)
			for y in range(apex + 10, 51, 6):
				var t := float(y - apex) / (54 - apex)
				draw_line(Vector2(-13 - 86 * t, y), Vector2(-13 + 115 * t, y),
						Color("7897a142"), 1.4)
			_shape([-30, 54, 0, 30, 30, 54], Color("543627"))
			draw_polyline(PackedVector2Array([Vector2(-30, 54), Vector2(0, 30),
					Vector2(30, 54)]), EDGE, 2, true)
			draw_circle(Vector2(0, 45), 5, GILT)
			draw_line(Vector2(0, 40), Vector2(0, 50), OAK, 1.5)
	draw_set_transform(Vector2.ZERO)


func _shell(below: bool, occupied: bool) -> void:
	draw_rect(Rect2(-6, -5, 188, 139), Color("12171e"))
	if occupied:
		_wash(Rect2(0, 0, 176, 87), Color("242934"), Color("996344"))
	else:
		_wash(Rect2(0, 0, 176, 87), Color("121e29"), Color("30444d"))
	for y in range(10, 62, 12):
		draw_line(Vector2(0, y), Vector2(176, y), Color("080b1459"))
		for x in range(10 + y % 24, 175, 32):
			draw_line(Vector2(x, y), Vector2(x, y - 11), Color("080b1444"))
	_shape([0, 87, 18, 62, 158, 62, 176, 87], Color("2d2524") if occupied else NIGHT)
	for y: int in [63, 68, 75, 84]:
		draw_line(Vector2(6, y), Vector2(170, y), Color("dfbb812e"))
	for x in range(16, 176, 21):
		draw_line(Vector2(x, 62), Vector2(x + (x - 88) * 0.45, 87), Color("12151a90"))
	if below:
		_shape([0, 70, 0, 0, 176, 0, 176, 76, 158, 30, 137, 12, 96, 8, 41, 12, 19, 26],
				Color("39414b"))
		for x in range(4, 171, 17):
			draw_line(Vector2(x, 0), Vector2(x + 4, 9), Color("212a35"), 1.5)
	else:
		for x: int in [32, 144]:
			draw_circle(Vector2(x, 27), 10, Color("172431"))
			draw_rect(Rect2(x - 10, 27, 20, 23), Color("172431"))
			draw_circle(Vector2(x, 27), 7, Color("779caa"))
			draw_rect(Rect2(x - 7, 27, 14, 20), Color("779caa"))
			draw_line(Vector2(x, 19), Vector2(x, 47), NIGHT, 2)
			draw_line(Vector2(x - 8, 30), Vector2(x + 8, 30), NIGHT, 2)
			_shape([x - 7, 47, x + 7, 47, x + 21, 76, x + 1, 76], Color("a6cde51c"))
	var trim := Color("535765") if below else OAK
	for x: int in [0, 166]:
		draw_rect(Rect2(x, 0, 10, 87), trim)
		draw_line(Vector2(x + 2, 0), Vector2(x + 2, 86), Color("ffe6ae54"), 1.5)
		draw_rect(Rect2(x - 2, 72, 14, 15), Color("39414a"))
		draw_line(Vector2(x - 2, 72), Vector2(x + 12, 72), STEEL)
		draw_line(Vector2(x + 5, 29), Vector2(33 if x == 0 else 143, 3), trim, 7, true)
	draw_rect(Rect2(0, 0, 176, 6), trim)
	draw_line(Vector2(0, 0), Vector2(176, 0), Color("f3d9a475"), 1.6)
	if occupied:
		_lamp(122)


func _lamp(x: int) -> void:
	draw_line(Vector2(x, 6), Vector2(x, 21), NIGHT, 1.5)
	for radius: int in [31, 23, 14, 9]:
		draw_circle(Vector2(x, 25), radius, Color("ffc56a16"))
	draw_rect(Rect2(x - 5, 19, 10, 13), NIGHT)
	draw_rect(Rect2(x - 3, 21, 6, 9), GILT)
	draw_circle(Vector2(x, 25), 2, Color("fff7db"))


func _scaffold() -> void:
	for x: int in [49, 127]:
		draw_line(Vector2(x, 65), Vector2(x, 23), Color("556671"), 3)
		draw_line(Vector2(x, 54), Vector2(88, 23), Color("44565e"), 3)
	draw_line(Vector2(42, 23), Vector2(134, 23), STEEL, 2)
	draw_dashed_line(Vector2(41, 65), Vector2(135, 65), STEEL, 1.5, 5)
	_shape([88, 28, 104, 44, 88, 60, 72, 44], Color("253541"))
	draw_polyline(PackedVector2Array([Vector2(88, 28), Vector2(104, 44), Vector2(88, 60),
			Vector2(72, 44), Vector2(88, 28)]), STEEL, 1.6, true)
	draw_circle(Vector2(88, 44), 3, Color("b3cbd2"))


func _furniture(art: String) -> void:
	match art:
		"hall":
			_shape([62, 6, 112, 6, 112, 45, 87, 59, 62, 45], Color("963c30"))
			draw_rect(Rect2(59, 7, 56, 3), GILT)
			_shape([71, 22, 80, 31, 87, 17, 94, 31, 103, 22, 99, 40, 75, 40], GILT)
			draw_rect(Rect2(76, 42, 22, 2), EDGE)
			_table()
			_shape([58, 59, 83, 54, 112, 57, 104, 62, 81, 60], Color("f5d399"))
			draw_circle(Vector2(95, 59), 2.5, Color("ae4230"))
		"store":
			_crate(35, 39)
			_crate(78, 43)
			_crate(55, 13)
			_barrel(132)
		"rest":
			_barrel(40)
			_table()
			draw_arc(Vector2(99, 44), 9, -PI / 2, PI / 2, 20, GILT, 4, true)
			draw_rect(Rect2(73, 31, 27, 28), Color("be682c"))
			for x: int in [77, 85, 93]:
				draw_rect(Rect2(x, 33, 3, 24), Color("ec9836"))
			draw_rect(Rect2(72, 55, 29, 4), GILT)
			for x: int in [76, 84, 91, 98]:
				draw_circle(Vector2(x, 31 if x != 84 else 28), 6, Color("ffecc0"))
		"forge":
			_forge()
		"study":
			draw_rect(Rect2(48, 9, 67, 45), Color("2d1f20"))
			var covers := [Color("c05335"), Color("5b8387"), Color("d8954f"), Color("899958")]
			for y: int in [29, 49]:
				draw_rect(Rect2(46, y, 71, 3), EDGE)
				for i in 9:
					var height: int = 11 + (i * 3 + y) % 7
					draw_rect(Rect2(51 + i * 7, y - height, 5, height), covers[(i + y) % 4])
					draw_rect(Rect2(51 + i * 7, y - 5, 5, 1), GILT)
			_table()
			_shape([65, 50, 87, 54, 109, 50, 111, 60, 87, 64, 63, 60], Color("ffe7b0"))
			draw_line(Vector2(87, 54), Vector2(87, 64), EDGE, 2)
		"garden":
			for i in 7:
				var a := Vector2(88, 55)
				var d := Vector2(33 * sin(i * 0.93), -22 - (i * 11) % 23)
				var w := d.orthogonal().normalized() * 7
				var tint := Color("8cb962") if i % 2 else Color("4c916a")
				draw_colored_polygon(PackedVector2Array([a, a + d * 0.6 + w,
						a + d, a + d * 0.6 - w]), tint)
				draw_line(a, a + d, Color("c6da8266"), 1.5)
			_shape([65, 51, 111, 51, 104, 74, 72, 74], Color("b95837"))
			draw_rect(Rect2(61, 48, 54, 7), Color("e69858"))
		"range":
			for tilt: int in [-21, 21]:
				draw_line(Vector2(84, 22), Vector2(84 + tilt, 75), EDGE, 5)
			for radius: int in [26, 19, 12, 5]:
				var ring := GILT if radius % 2 == 0 else Color("b8432f")
				draw_circle(Vector2(84, 39), radius, ring, true, -1, true)
			draw_line(Vector2(84, 39), Vector2(133, 16), NIGHT, 3, true)
			_shape([120, 22, 123, 13, 135, 10, 133, 16, 139, 20, 126, 24], GILT)
		"home":
			draw_rect(Rect2(38, 22, 8, 53), EDGE)
			draw_rect(Rect2(46, 42, 83, 19), Color("eee0bf"))
			draw_rect(Rect2(50, 34, 23, 11), Color("fff2d6"))
			draw_rect(Rect2(71, 40, 56, 26), Color("316c7a"))
			draw_rect(Rect2(78, 40, 4, 26), GILT)
			draw_rect(Rect2(125, 35, 8, 41), EDGE)
			draw_rect(Rect2(42, 64, 88, 5), OAK)
		"mine":
			draw_line(Vector2(28, 75), Vector2(146, 75), STEEL, 3)
			for x: int in [65, 108]:
				draw_circle(Vector2(x, 67), 8, NIGHT)
				draw_circle(Vector2(x, 67), 4, STEEL)
			_shape([47, 41, 64, 28, 76, 34, 90, 22, 102, 30, 110, 29, 128, 41], STEEL)
			_shape([44, 39, 130, 39, 118, 63, 56, 63], OAK)
			draw_rect(Rect2(42, 37, 90, 5), EDGE)
			for x: int in [63, 108]:
				draw_rect(Rect2(x, 42, 5, 21), STEEL)
		_:
			_table()


func _table() -> void:
	for x: int in [55, 112]:
		draw_rect(Rect2(x, 63, 8, 13), OAK)
	draw_rect(Rect2(44, 58, 87, 8), OAK)
	draw_line(Vector2(43, 58), Vector2(132, 58), EDGE, 3)


func _barrel(x: int) -> void:
	draw_circle(Vector2(x, 54), 17, OAK)
	draw_rect(Rect2(x - 14, 36, 28, 36), OAK)
	for y: int in [38, 46, 63, 70]:
		draw_rect(Rect2(x - 15, y, 30, 3), STEEL)
	draw_line(Vector2(x - 5, 36), Vector2(x - 5, 72), Color("ffbe6b70"), 2)


func _crate(x: int, y: int) -> void:
	draw_rect(Rect2(x, y, 39, 30), OAK)
	draw_rect(Rect2(x, y, 39, 30), EDGE, false, 3)
	draw_line(Vector2(x, y), Vector2(x + 39, y + 30), EDGE, 3)
	draw_line(Vector2(x, y + 30), Vector2(x + 39, y), EDGE, 3)


func _forge() -> void:
	_shape([38, 70, 38, 33, 56, 17, 56, 6, 79, 6, 79, 17, 97, 33, 97, 70], Color("484046"))
	draw_circle(Vector2(67, 48), 20, NIGHT)
	draw_rect(Rect2(47, 48, 40, 17), NIGHT)
	for radius: int in [34, 25, 16]:
		draw_circle(Vector2(67, 53), radius, Color("ff6c171d"))
	_shape([50, 62, 55, 42, 64, 51, 70, 31, 74, 45, 82, 41, 84, 62], Color("f06421"))
	_shape([56, 62, 61, 52, 65, 56, 71, 42, 78, 62], GILT)
	draw_rect(Rect2(38, 64, 58, 7), EDGE)
	draw_rect(Rect2(91, 66, 26, 13), OAK)
	_shape([75, 49, 121, 49, 119, 56, 111, 58, 111, 63, 117, 67, 90, 67,
			98, 62, 98, 58, 86, 57], STEEL)
	draw_line(Vector2(75, 49), Vector2(121, 49), Color("f5d9bb"), 2)
