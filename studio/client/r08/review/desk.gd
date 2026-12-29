extends Control
## Неподвижная подложка. Координаты относятся к макету 1280 × 720.


func _draw() -> void:
	_wash(Rect2(0, 0, 1280, 720), "293f4d", "070e15")
	for i in 12:
		var x := 72.0 + i * 112
		draw_line(Vector2(x, 0), Vector2(x - 86, 720), Color("050e1544"), 4)
		draw_line(Vector2(x + 3, 0), Vector2(x - 83, 720), Color("7997a522"), 1)
	_wash(Rect2(0, 0, 1280, 106), "425e6e66", "081620c0")
	draw_line(Vector2(33, 105), Vector2(1247, 105), Color("947b58"))
	_mark()
	_plate(Rect2(36, 116, 758, 538))
	_plate(Rect2(814, 116, 430, 538))
	draw_line(Vector2(48, 160), Vector2(782, 160), Color("617683"))
	draw_line(Vector2(840, 398), Vector2(1218, 398), Color("516572"))
	_bench()


func _wash(bounds: Rect2, top: String, bottom: String) -> void:
	var a := bounds.position
	var b := bounds.end
	draw_polygon(
		PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]),
		PackedColorArray([Color(top), Color(top), Color(bottom), Color(bottom)])
	)


func _shape(points: Array, tint: String) -> void:
	var vertices := PackedVector2Array()
	for i in range(0, points.size(), 2):
		vertices.append(Vector2(points[i], points[i + 1]))
	draw_colored_polygon(vertices, Color(tint))


func _plate(bounds: Rect2) -> void:
	draw_rect(Rect2(bounds.position + Vector2(0, 5), bounds.size), Color("020609a6"))
	_wash(bounds, "213441", "0a151e")
	draw_rect(bounds, Color("566b74"), false, 1)
	for x in [bounds.position.x + 6, bounds.end.x - 6]:
		for y in [bounds.position.y + 6, bounds.end.y - 6]:
			draw_circle(Vector2(x, y), 3.5, Color("070e14"))
			draw_circle(Vector2(x, y - 1), 2.5, Color("987047"))
			draw_circle(Vector2(x - 0.6, y - 2), 1.1, Color("ffe6af"))


func _mark() -> void:
	_shape([36, 28, 70, 16, 104, 28, 99, 69, 70, 94, 41, 69], "080f16")
	_shape([39, 29, 70, 18, 101, 29, 96, 68, 70, 90, 44, 68], "c79c63")
	_shape([42, 31, 70, 21, 98, 31, 93, 66, 70, 86, 47, 66], "2a3c48")
	_shape([70, 22, 98, 31, 93, 66, 70, 86], "172632")
	_shape([50, 42, 70, 33, 90, 42, 70, 51], "f1d5a5")
	_shape([50, 45, 68, 54, 68, 73, 52, 63], "be8656")
	_shape([72, 54, 90, 45, 88, 63, 72, 73], "85472e")
	_shape([56, 38, 61, 36, 83, 46, 82, 59, 78, 61, 78, 49], "583b2d")


func _bench() -> void:
	_wash(Rect2(826, 126, 406, 100), "192733", "67432e")
	_shape([826, 126, 1044, 126, 959, 226, 826, 226], "8db2bd22")
	for i in 4:
		var p := Vector2(826, 145 + 25 * i)
		draw_line(p, p + Vector2(406, -12), Color("130f13a9"), 3)
		draw_line(p + Vector2.DOWN * 2, p + Vector2(406, -10), Color("efba7933"))
	for i in 110:
		var p := Vector2(829 + i * 127 % 351, 131 + i * 73 % 93)
		draw_line(p, p + Vector2(7 + i * 11 % 44, -1), Color("efc58d1c"), 1, true)
	_shape([851, 202, 1068, 152, 1146, 199, 1010, 216, 858, 220], "100e13b0")
	# Рукоять с потёртой кожаной обмоткой и стальным кольцом.
	_shape([854, 199, 1045, 147, 1049, 165, 860, 217, 852, 211], "351e1a")
	_shape([854, 199, 1045, 147, 1048, 158, 855, 211], "995637")
	_shape([854, 199, 1045, 147, 1033, 154, 862, 202], "d49457")
	for i in 10:
		var p := Vector2(865 + i * 9, 196 - i * 2.5)
		draw_line(p, p + Vector2(10, 15), Color("4a251f"), 3, true)
		draw_line(p + Vector2.RIGHT * 2, p + Vector2(12, 14), Color("f6bc795e"), 1, true)
	_shape([959, 169, 974, 165, 980, 184, 965, 188], "293239")
	_shape([959, 169, 974, 165, 977, 173, 962, 177], "aabac0")
	# Боёк, спинка и сколы на гранях.
	_shape([981, 139, 1026, 128, 1046, 139, 1065, 190, 1014, 207, 1000, 200], "171b21")
	_shape([981, 139, 1025, 128, 1043, 139, 994, 153], "96afbb")
	_shape([982, 139, 994, 153, 1013, 205, 1000, 199], "536977")
	_shape([994, 153, 1043, 139, 1062, 188, 1013, 204], "324552")
	_shape([994, 153, 1043, 139, 1035, 144, 999, 156, 1007, 181], "d2e0dc")
	_shape([1009, 190, 1058, 176, 1062, 188, 1013, 204], "875238")
	_shape([1010, 191, 1057, 176, 1045, 182, 1011, 194], "f8c885")
	_shape([1010, 159, 1037, 150, 1030, 157, 1016, 162, 1018, 172], "7b98a5")
	_ingot(Vector2(1072, 192))
	_ingot(Vector2(1127, 181))
	_ingot(Vector2(1096, 165))
	_wash(Rect2(826, 201, 406, 25), "10182000", "101e29d0")
	draw_line(Vector2(826, 226), Vector2(1232, 226), Color("93724f"))


func _ingot(at: Vector2) -> void:
	draw_set_transform(at)
	_shape([0, 12, 25, -5, 87, -13, 98, 2, 68, 21, 6, 28], "1a2127")
	_shape([0, 12, 26, -6, 87, -13, 61, 5], "afc1bf")
	_shape([0, 12, 61, 5, 67, 19, 5, 26], "5c727c")
	_shape([61, 5, 87, -13, 96, 1, 67, 19], "714932")
	_shape([0, 12, 61, 5, 87, -13, 65, 6, 69, 16, 60, 7], "f6d69d")
	_shape([21, 13, 42, 10, 35, 14, 27, 14, 26, 19], "2c4550")
	draw_set_transform(Vector2.ZERO)
