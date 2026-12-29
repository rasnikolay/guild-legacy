extends Node2D
## Неподвижные слои пишутся один раз. Подсветка и линии живут в соседнем узле.


func _draw() -> void:
	_wash(Rect2(0, 0, 1280, 720), "0b1726", "537187")
	_sky()
	_distance()
	_crossing()
	_shore()
	_lantern()
	_wash(Rect2(0, 0, 1280, 181), "06101af5", "07121e00")
	_wash(Rect2(0, 462, 1280, 258), "070f1700", "050c14")
	draw_polygon(
		PackedVector2Array([Vector2(464, 0), Vector2(835, 0), Vector2(835, 720), Vector2(464, 720)]),
		PackedColorArray([Color("09121b00"), Color("09121b"), Color("09121b"), Color("09121b00")])
	)
	draw_rect(Rect2(835, 0, 445, 720), Color("09121b"))
	draw_line(Vector2(171, 53), Vector2(289, 53), Color("8c744f"), 1.0, true)
	_shape([164, 53, 169, 49, 174, 53, 169, 57], "cda363")


func _wash(bounds: Rect2, top: String, bottom: String) -> void:
	var a := bounds.position
	var b := bounds.end
	draw_polygon(
		PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]),
		PackedColorArray([Color(top), Color(top), Color(bottom), Color(bottom)])
	)


func _shape(coords: Array, ink: String) -> void:
	var points := PackedVector2Array()
	for i in range(0, coords.size(), 2):
		points.append(Vector2(coords[i], coords[i + 1]))
	draw_colored_polygon(points, Color(ink))


func _sky() -> void:
	var moon := Vector2(250, 222)
	for i in range(30, 0, -1):
		draw_circle(moon, 37 + i * 7, Color("9bc3d50a"))
	for i in 64:
		var point := Vector2((i * 193) % 691, 76 + (i * 71) % 185)
		draw_circle(point, 0.6 + (i % 3) * 0.27, Color("d9edf688"))
	draw_circle(moon, 38, Color("d2e6e9"), true, -1.0, true)
	draw_circle(moon + Vector2(6, -5), 27, Color("edf2e94f"))
	for i in 9:
		var p := moon + Vector2(cos(i * 5.3), sin(i * 5.3)) * (16 + i)
		draw_circle(p, 3 + i % 5, Color("7ea9ba20"))
	_shape([89, 205, 143, 191, 157, 194, 186, 190, 219, 197, 271, 204, 198, 202, 177, 209], "96b7c45b")
	_shape([199, 240, 318, 221, 370, 223, 411, 205, 515, 216, 410, 229, 317, 230], "6e93a6a6")
	_shape([94, 255, 156, 237, 177, 238, 201, 231, 262, 245, 330, 247, 253, 251], "86a7b67a")
	_shape([196, 252, 251, 246, 307, 250, 259, 250], "e8ede19c")


func _distance() -> void:
	_shape([0, 256, 91, 233, 164, 286, 187, 273, 227, 306, 269, 281, 282, 286, 304, 267, 337, 253, 351, 258, 413, 193, 520, 269, 850, 196, 850, 430, 0, 430], "48657a")
	_shape([251, 303, 304, 267, 337, 253, 293, 290, 300, 290, 241, 323], "8aafbf")
	_shape([348, 268, 413, 193, 393, 233, 383, 231], "7497ac")
	_shape([0, 200, 57, 234, 93, 218, 180, 311, 205, 318, 224, 340, 317, 314, 359, 277, 401, 287, 453, 233, 510, 256, 569, 183, 704, 197, 850, 250, 850, 421, 0, 421], "2e495f")
	_shape([93, 218, 134, 262, 114, 249, 119, 269], "658397")
	_shape([315, 315, 359, 277, 341, 313, 353, 301, 314, 340, 264, 340], "49687f")
	_wash(Rect2(0, 267, 834, 114), "91b5c600", "91b5c6db")
	_wash(Rect2(0, 381, 834, 224), "799cad", "0e1e2c")
	for i in 68:
		var x := 268 + sin(i * 1.77) * (31 + i * 0.68)
		var y := 382 + 2.4 * i
		draw_line(Vector2(x, y), Vector2(x + 4 + i % 19, y), Color("c2dfe88e"), 1 + i % 2, true)
	for i in 30:
		_pine(Vector2(334 + i * 13, 357 - i * 3.2), 28 + i % 6 * 5, "273e50")
	_shape([301, 364, 368, 341, 402, 320, 448, 319, 525, 263, 596, 276, 670, 212, 850, 176, 850, 400, 457, 400], "253d4f")
	_shape([0, 289, 98, 260, 121, 299, 174, 332, 232, 367, 150, 374, 0, 372], "253949")
	_watch(82, 292, 1.0)
	_watch(132, 317, 0.64)
	_wash(Rect2(0, 324, 828, 61), "849dae00", "849dae76")


func _watch(x: float, y: float, factor: float) -> void:
	draw_set_transform(Vector2(x, y), 0.0, Vector2.ONE * factor)
	_shape([-17, 0, -15, -52, -20, -60, 19, -60, 15, -52, 18, 0], "1e3040")
	_shape([6, -52, 15, -52, 18, 0, 7, 0], "3e5666")
	_shape([-24, -60, -8, -79, 0, -109, 9, -80, 23, -60], "152739")
	_shape([0, -109, 9, -80, 23, -60, 9, -63], "728794")
	for i in 3:
		draw_rect(Rect2(-10 + 9 * i, -47, 3, 10), Color("eab879"))
	draw_set_transform(Vector2.ZERO)


func _crossing() -> void:
	for i in 4:
		var x := 71 + 82 * i
		var point := Vector2(x + 41, 409)
		draw_arc(point, 41, PI, TAU, 28, Color("182c3a"), 15, true)
		draw_arc(point, 34, PI, TAU, 28, Color("567185"), 2, true)
		draw_rect(Rect2(x - 9, 392, 19, 62), Color("1b2b39"))
		draw_rect(Rect2(x + 6, 398, 4, 56), Color("486475"))
		draw_rect(Rect2(x - 13, 394, 27, 8), Color("1f3240"))
		for j in 8:
			var start := PI + j * PI / 8.0
			draw_arc(point, 44, start, start + 0.36, 7, Color("344957"), 5, true)
	draw_rect(Rect2(52, 353, 354, 16), Color("1b303f"))
	for i in 22:
		draw_rect(Rect2(52 + 16 * i, 351, 15, 5), Color("698493"))
	for i in 6:
		var p := Vector2(82 + i * 56, 339)
		draw_line(p, p + Vector2(0, 15), Color("132431"), 3)
		draw_circle(p, 7, Color("ffac4f30"))
		draw_circle(p, 2, Color("ffe6aa"))


func _pine(at: Vector2, height: float, ink: String) -> void:
	var tip := at - Vector2(0, height)
	draw_line(tip, at, Color(ink), maxf(1, height * 0.034))
	for i in range(1, 8):
		var y := height * i * 0.115
		var span := y * (0.25 + 0.04 * (i % 3))
		draw_colored_polygon(PackedVector2Array([
			tip + Vector2(0, y * 0.55), tip + Vector2(span, y),
			tip + Vector2(0, y * 0.9), tip + Vector2(-span * 0.94, y * 1.04)
		]), Color(ink))


func _shore() -> void:
	for i in 14:
		_pine(Vector2(-12 + i * 11, 408 + i * 3), 174 - 8 * i + (i % 4) * 17, "101f2a")
	_shape([0, 377, 97, 404, 180, 471, 203, 516, 327, 556, 313, 483, 355, 458, 407, 437, 432, 403, 501, 377, 542, 339, 671, 321, 850, 337, 850, 720, 0, 720], "101d29")
	_shape([315, 483, 379, 450, 414, 438, 455, 407, 489, 404, 431, 452, 387, 461], "405466")
	_shape([355, 468, 453, 450, 500, 399, 529, 407, 467, 466, 399, 490, 337, 494], "273948")
	_shape([353, 473, 399, 465, 407, 470, 370, 480], "ad7450")
	for i in 11:
		_pine(Vector2(526 + i * 19, 389 - i * 6), 147 + i % 5 * 21, "101f29")
	_pine(Vector2(6, 500), 335, "09141d")
	_pine(Vector2(91, 483), 178, "0b1620")
	_shape([0, 422, 75, 456, 144, 467, 161, 485, 219, 502, 224, 533, 289, 555, 0, 643], "09151d")


func _lantern() -> void:
	_shape([324, 490, 336, 457, 346, 306, 364, 298, 361, 454, 366, 476], "1e1b1a")
	_shape([331, 475, 346, 306, 353, 314, 345, 467], "584638")
	_shape([355, 329, 363, 322, 360, 444, 352, 427], "885637")
	_shape([330, 317, 435, 303, 429, 318, 331, 330], "39291e")
	_shape([330, 317, 435, 303, 424, 308, 331, 322], "ad8054")
	draw_line(Vector2(361, 344), Vector2(387, 321), Color("322822"), 6)
	for i in 5:
		draw_line(Vector2(337, 342 + i * 5), Vector2(365, 339 + i * 5), Color("936648"), 3, true)
	for i in 6:
		draw_arc(Vector2(398, 317 + i * 6), 4, 0, TAU, 12, Color("27211e"), 1.8, true)
	var origin := Vector2(398, 389)
	for i in range(18, 0, -1):
		draw_circle(origin, i * 5, Color("f47f2210"))
	_shape([375, 369, 398, 346, 421, 369, 415, 406, 398, 422, 380, 406], "2c211a")
	_shape([381, 371, 415, 371, 410, 402, 385, 402], "f69e40")
	_shape([386, 374, 402, 374, 400, 400, 388, 400], "ffe79f")
	_shape([395, 400, 392, 392, 398, 378, 404, 393, 401, 400], "fffae4")
	draw_line(Vector2(406, 371), Vector2(403, 404), Color("754529"), 3, true)
	draw_line(Vector2(380, 365), Vector2(398, 346), Color("e19b52"), 2, true)
	draw_line(Vector2(380, 406), Vector2(415, 406), Color("c68143"), 2, true)
