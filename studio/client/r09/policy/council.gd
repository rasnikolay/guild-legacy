extends Control

const INK := Color("09151e")
const BRASS := Color("ae8454")
const LIGHT := Color("ffda96")


func _draw() -> void:
	var brush := RandomNumberGenerator.new()
	brush.seed = 904
	draw_rect(Rect2(0, 0, 1280, 720), INK)
	_pass(brush)

	_wash(Rect2(44, 119, 1192, 516), Color("203542"), Color("101e29"))
	_wash(Rect2(44, 119, 326, 395), Color("182b38"), Color("0d1924"))
	_wash(Rect2(370, 395, 866, 119), Color("12212d"), Color("142734"))
	for i in 560:
		var p := Vector2(brush.randf_range(50, 1190), brush.randf_range(125, 629))
		draw_line(p, p + Vector2(brush.randf_range(3, 40), -1), Color("bacddf06"))
	draw_rect(Rect2(44, 119, 1192, 516), BRASS, false)
	draw_rect(Rect2(48, 123, 1184, 508), Color("cda67645"), false)
	draw_line(Vector2(370, 120), Vector2(370, 514), BRASS)
	draw_line(Vector2(858, 200), Vector2(858, 376), Color("8c7657"))
	draw_line(Vector2(68, 173), Vector2(346, 173), Color("75674f"))
	draw_line(Vector2(398, 184), Vector2(1208, 184), Color("8c7657"))
	draw_line(Vector2(370, 395), Vector2(1232, 395), Color("866d50"))
	draw_line(Vector2(48, 514), Vector2(1232, 514), BRASS)
	for x in [44, 370, 1236]:
		_pin(Vector2(x, 119))
		_pin(Vector2(x, 514))
	for x in [44, 1236]:
		_pin(Vector2(x, 635))
	for i in 4:
		_pennon(Vector2(90, 224 + i * 78), i)
	_shield(Vector2(878, 59))
	# Разные знаки на полях для преимущества и уязвимости.
	_diamond(Vector2(890, 215), 8, Color("a6e2d5"))
	_diamond(Vector2(890, 215), 4, INK)
	_shape(Color("ffb28e"), [Vector2(881, 301), Vector2(899, 301), Vector2(890, 316)])


func _wash(box: Rect2, top: Color, bottom: Color) -> void:
	var a := box.position
	var b := box.end
	draw_polygon(PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]),
			PackedColorArray([top, top, bottom, bottom]))


func _shape(tint: Color, points: Array) -> void:
	draw_colored_polygon(PackedVector2Array(points), tint)


func _diamond(p: Vector2, r: float, tint: Color) -> void:
	_shape(tint, [p - Vector2(0, r), p + Vector2(r, 0), p + Vector2(0, r), p - Vector2(r, 0)])


func _pin(p: Vector2) -> void:
	_diamond(p, 8, INK)
	_diamond(p, 6, BRASS)
	_diamond(p - Vector2(0, 1), 3, LIGHT)


func _pass(brush: RandomNumberGenerator) -> void:
	_wash(Rect2(0, 0, 1280, 119), Color("345167"), Color("fdb470"))
	var sun := Vector2(609, 64)
	for r in range(110, 22, -4):
		draw_circle(sun, r, Color("ffb55b0c"))
	draw_circle(sun, 24, Color("ffe6ac"), true, -1.0, true)
	for i in 55:
		var p := Vector2(brush.randf_range(375, 860), brush.randf_range(4, 85))
		_shape(Color("ffe7bb26"), [p, p + Vector2(33, -4), p + Vector2(brush.randf_range(48, 162), -3)])
	for layer in 3:
		var tint: Color = [Color("826c66"), Color("47495a"), Color("253541")][layer]
		var ridge := [Vector2(320, 119)]
		for x in range(320, 968, 8):
			var y := 76.0 + layer * 17.0 - absf(x - 619.0) * 0.16
			y += 10.0 * sin(x * 0.038 + layer * 2.0) + brush.randf_range(-4, 4)
			y = minf(y, 118)
			ridge.append(Vector2(x, y))
			if layer == 2:
				var tip := Vector2(x, y - brush.randf_range(5, 23))
				_shape(tint, [tip, Vector2(x + 6, y + 4), Vector2(x - 5, y + 4)])
		ridge.append(Vector2(960, 119))
		_shape(tint, ridge)
	_shape(INK, [Vector2(554, 119), Vector2(630, 99), Vector2(656, 83), Vector2(687, 80),
			Vector2(723, 56), Vector2(782, 64), Vector2(840, 119)])
	_standard(Vector2(672, 34), 0.73)
	_standard(Vector2(712, 17), 1.0)
	for p in [Vector2(548, 37), Vector2(560, 29), Vector2(536, 30)]:
		draw_line(p, p - Vector2(5, 3), INK, 1.4, true)
		draw_line(p, p + Vector2(4, -2), INK, 1.4, true)
	draw_rect(Rect2(0, 0, 362, 119), INK)
	draw_rect(Rect2(870, 0, 410, 119), INK)
	for span in [Vector2(362, 558), Vector2(870, 752)]:
		draw_polygon(PackedVector2Array([Vector2(span.x, 0), Vector2(span.y, 0),
				Vector2(span.y, 119), Vector2(span.x, 119)]),
				PackedColorArray([INK, Color(INK, 0), Color(INK, 0), INK]))


func _standard(p: Vector2, factor: float) -> void:
	draw_set_transform(p, 0, Vector2.ONE * factor)
	draw_line(Vector2(0, -6), Vector2(0, 73), INK, 3)
	_diamond(Vector2(0, -6), 4, LIGHT)
	_shape(Color("802e23"), [Vector2(1, 0), Vector2(29, -5), Vector2(49, 0), Vector2(74, -1),
			Vector2(59, 9), Vector2(70, 18), Vector2(50, 21), Vector2(28, 17), Vector2(1, 23)])
	_shape(Color("b84b2a"), [Vector2(1, 0), Vector2(29, -5), Vector2(22, 18), Vector2(1, 23)])
	draw_line(Vector2(1, 0), Vector2(29, -5), LIGHT, 1.5, true)
	_diamond(Vector2(12, 9), 6, LIGHT)
	draw_set_transform(Vector2.ZERO)


func _shield(p: Vector2) -> void:
	draw_set_transform(p)
	for tint in [LIGHT, Color("1d4947")]:
		var f := 1.0 if tint == LIGHT else 0.88
		_shape(tint, [Vector2(-20, -19) * f, Vector2(0, -25) * f, Vector2(20, -19) * f,
				Vector2(17, 8) * f, Vector2(0, 25) * f, Vector2(-17, 8) * f])
	draw_line(Vector2(-9, -1), Vector2(-2, 6), LIGHT, 3, true)
	draw_line(Vector2(-2, 6), Vector2(10, -9), LIGHT, 3, true)
	draw_set_transform(Vector2.ZERO)


func _pennon(p: Vector2, index: int) -> void:
	draw_set_transform(p)
	var tint: Color = [Color("316267"), Color("3c566f"), Color("85442c"), Color("634261")][index]
	_shape(tint, [Vector2(-17, -23), Vector2(17, -23), Vector2(17, 14),
			Vector2(0, 28), Vector2(-17, 14)])
	_shape(Color("00000033"), [Vector2(0, -23), Vector2(17, -23), Vector2(17, 14), Vector2(0, 28)])
	draw_line(Vector2(-21, -24), Vector2(21, -24), BRASS, 3)
	draw_line(Vector2(-17, 14), Vector2(0, 28), BRASS, 1.5, true)
	draw_line(Vector2(17, 14), Vector2(0, 28), BRASS, 1.5, true)
	for i in index + 1:
		var angle := TAU * i / (index + 1) - PI / 2
		var offset := Vector2.from_angle(angle) * (0 if index == 0 else 9)
		_diamond(Vector2(0, -3) + offset, 7 if index == 0 else 4, LIGHT)
	draw_set_transform(Vector2.ZERO)
