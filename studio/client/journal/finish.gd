extends TextureRect

const BRASS := Color("bd8c53")
const LIGHT := Color("ebc78a")
const UMBER := Color("462c21")


func _draw() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 733
	_valley(rng)
	_compass(Vector2(1060, 495))
	_grain(rng, Rect2(77, 58, 366, 549), Color("a4c4cc22"))
	_grain(rng, Rect2(474, 58, 717, 548), Color("7a411422"))
	_binding()
	_corner(Vector2(49, 35), Vector2(1, 1))
	_corner(Vector2(49, 645), Vector2(1, -1))
	_corner(Vector2(1231, 35), Vector2(-1, 1))
	_corner(Vector2(1231, 645), Vector2(-1, -1))


func _valley(rng: RandomNumberGenerator) -> void:
	for i in 76:
		var x := rng.randf_range(79, 431)
		var y := 580 - absf(x - 250) * 0.21 + rng.randf_range(-4, 6)
		_pine(Vector2(x, y), rng.randf_range(6, 24), Color("203440"))
	for i in 14:
		var x := rng.randf_range(202, 308)
		var y := 584 - absf(x - 244) * 0.22 + rng.randf_range(-2, 4)
		var p := Vector2(x, y)
		draw_circle(p, 6, Color("fdaa4214"))
		draw_circle(p, 2.8, Color("ffc65838"))
		draw_circle(p, rng.randf_range(0.65, 1.3), LIGHT)
	for i in 46:
		var x := rng.randf_range(80, 437)
		var slope := absf(x - 242) / 190
		var y := 608 - slope * 36 + rng.randf_range(-3, 5)
		_pine(Vector2(x, y), rng.randf_range(7, 18) + slope * slope * 54, Color("0d1922"))
	for x in [91, 112, 389, 423]:
		_pine(Vector2(x, 615), rng.randf_range(65, 102), Color("0a141c"))


func _pine(p: Vector2, height: float, ink: Color) -> void:
	draw_line(p, p - Vector2(0, height), ink)
	for i in 5:
		var tip := p - Vector2(0, height * (1.0 - i * 0.154))
		var branch := Vector2(height * (0.055 + i * 0.024), height * 0.32)
		draw_colored_polygon(PackedVector2Array([
			tip, tip + branch, tip + Vector2(0, height * 0.25), tip + Vector2(-branch.x, branch.y)
		]), ink)


func _compass(center: Vector2) -> void:
	var ink := Color("914d1e20")
	for radius in [83, 87, 100]:
		draw_arc(center, radius, 0, TAU, 96, ink, 1, true)
	for i in 64:
		var ray := Vector2.from_angle(i * TAU / 64)
		draw_line(center + ray * 87, center + ray * (99 if i % 4 == 0 else 92), ink, 1, true)
	for i in 8:
		var ray := Vector2.from_angle(i * TAU / 8)
		var tip := center + ray * (128 if i % 2 == 0 else 76)
		var base := center + ray * 19
		var side := ray.orthogonal() * 8
		draw_colored_polygon(PackedVector2Array([base, base + side, tip]), ink)
		draw_line(tip, base - side, ink, 1, true)


func _grain(rng: RandomNumberGenerator, area: Rect2, tint: Color) -> void:
	var fibers := PackedVector2Array()
	for i in int(area.get_area() / 175):
		var p := area.position + Vector2(rng.randf(), rng.randf()) * area.size
		var length := rng.randf()
		fibers.append(p)
		fibers.append(p + Vector2(0.7 + pow(length, 6) * 6, rng.randf_range(-1, 1)))
	draw_multiline(fibers, tint)
	for i in 36:
		var edge := rng.randf_range(1, 24)
		var x := area.position.x + edge if i % 2 == 1 else area.end.x - edge
		var origin := Vector2(x, rng.randf_range(area.position.y, area.end.y))
		for j in 6:
			var spot := origin + Vector2(rng.randfn() * 5, rng.randfn() * 8)
			draw_circle(spot, rng.randf_range(0.5, 2.5), tint)


func _binding() -> void:
	for x in [58, 1222]:
		draw_dashed_line(Vector2(x, 74), Vector2(x, 605), Color("c59a6499"), 1, 4)
	for x in [453, 457, 461]:
		draw_line(Vector2(x, 57), Vector2(x, 632), Color("130c0bba"), 3)
		draw_line(Vector2(x + 1, 57), Vector2(x + 1, 632), Color("c8894755"))
	for y in [86, 206, 338, 465, 586]:
		for i in 4:
			var a := Vector2(446, y + i * 4)
			var b := a + Vector2(21, 4)
			draw_line(a, b, Color("271411"), 5, true)
			draw_line(a, b, Color("885938"), 3, true)
			draw_line(a, b, Color("d7b17e"), 1, true)
			draw_circle(a, 2, UMBER)
			draw_circle(b, 2, UMBER)


func _corner(origin: Vector2, direction: Vector2) -> void:
	draw_set_transform(origin, 0, direction)
	var plate := PackedVector2Array([
		Vector2(0, 7), Vector2(7, 0), Vector2(68, 0), Vector2(52, 9),
		Vector2(36, 11), Vector2(31, 18), Vector2(19, 21), Vector2(14, 33),
		Vector2(9, 36), Vector2(6, 57), Vector2(0, 64)
	])
	draw_colored_polygon(plate, BRASS)
	plate.append(plate[0])
	draw_polyline(plate, UMBER, 2, true)
	draw_polyline(PackedVector2Array([Vector2(3, 51), Vector2(3, 8), Vector2(8, 3),
			Vector2(56, 3)]), LIGHT, 1.4, true)
	draw_line(Vector2(8, 27), Vector2(31, 6), UMBER, 1, true)
	for stud in [Vector2(11, 10), Vector2(6, 35), Vector2(40, 6)]:
		draw_circle(stud, 3.2, UMBER)
		draw_circle(stud - Vector2(0.3, 0.6), 2.3, BRASS)
		draw_circle(stud - Vector2.ONE, 1.2, LIGHT)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
