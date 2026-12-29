extends Control

const GOLD := Color("#dcb478")
const PATINA := Color("#b5905d85")
const CENTER := Vector2(307, 342)


func _draw() -> void:
	_draw_crest()
	draw_line(Vector2(64, 103), Vector2(1216, 103), PATINA)
	for x in [68, 1212]:
		_diamond(Vector2(x, 103), 4, GOLD)
	for side in [-1, 1]:
		var start := Vector2(CENTER.x + side * 72, 151)
		draw_line(start, start + Vector2(101 * side, 0), PATINA)
		_diamond(start, 3, GOLD)
	draw_line(Vector2(600, 456), Vector2(1216, 456), PATINA)
	_draw_mount()


func _draw_crest() -> void:
	var crest := PackedVector2Array([
		Vector2(70, 32), Vector2(114, 32), Vector2(110, 67),
		Vector2(92, 83), Vector2(74, 67)
	])
	draw_colored_polygon(crest, Color("#6a4831"))
	draw_colored_polygon([crest[0], Vector2(92, 32), crest[3], crest[4]], Color("#926538"))
	draw_polyline([crest[0], crest[1], crest[2], crest[3], crest[4], crest[0]], GOLD, 2, true)
	draw_colored_polygon([Vector2(89, 49), Vector2(95, 49),
		Vector2(94, 65), Vector2(92, 73), Vector2(90, 65)], Color("#fff1c8"))
	draw_line(Vector2(92, 39), Vector2(92, 50), GOLD, 3, true)
	draw_line(Vector2(81, 49), Vector2(103, 49), GOLD, 3, true)
	_diamond(Vector2(92, 39), 3, GOLD)


func _draw_mount() -> void:
	draw_circle(CENTER, 145, Color("#08191e50"), true, -1, true)
	draw_arc(CENTER, 145, 0, TAU, 144, PATINA, 1.5, true)
	draw_arc(CENTER, 132, 0, TAU, 144, Color("#ffedc32f"), 1, true)
	for tick in 72:
		var axis := Vector2.from_angle(tick * TAU / 72)
		var length := 12 if tick % 6 == 0 else 4
		draw_line(CENTER + axis * 139, CENTER + axis * (139 - length), PATINA, 1, true)
	for i in 4:
		var angle := i * TAU / 4
		var axis := Vector2.from_angle(angle)
		var across := axis.orthogonal()
		draw_arc(CENTER, 150, angle + 0.1, angle + PI / 2 - 0.1, 48, PATINA, 1, true)
		var point := CENTER + axis * 145
		draw_colored_polygon([point - axis * 22, point - across * 6,
			point + axis * 13, point + across * 6], Color("#584633"))
		draw_colored_polygon([point - axis * 22, point - across * 6,
			point + axis * 13], GOLD)
		_diamond(point, 3, Color("#fff1ce"))


func _diamond(center: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon([center + Vector2.LEFT * radius, center + Vector2.UP * radius,
		center + Vector2.RIGHT * radius, center + Vector2.DOWN * radius], color)
