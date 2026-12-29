extends Control

const COUNT := 20
const MINT := Color("a6ebce")
const COPPER := Color("ffa986")
const INK := Color("091722")

var _rows: Array[Array] = []


func present(panels: Array) -> void:
	_rows.clear()
	for i in 2:
		var panel: Dictionary = panels[i] if i < panels.size() else {}
		var outcomes: Array = panel.get("outcomes", [])
		_rows.append(outcomes.duplicate())
	queue_redraw()


func _draw() -> void:
	_mark(Vector2(951, 133), true)
	_mark(Vector2(1081, 133), false)
	var font := get_theme_default_font()
	for i in COUNT:
		var x := 332 + 28 * i + 8 * floori(i / 5.0)
		draw_string(font, Vector2(x - 14, 176), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER,
				28, 15, Color("c2d4d7"))
		draw_line(Vector2(x, 184), Vector2(x, 365), Color("9abcbf1b"))
		if i > 0 and i % 5 == 0:
			draw_line(Vector2(x - 18, 163), Vector2(x - 18, 368), Color("ad8b5a65"))
		for row in _rows.size():
			var center := Vector2(x, 233 + row * 98)
			var outcomes := _rows[row]
			if i < outcomes.size() and outcomes[i] is bool:
				_mark(center, outcomes[i])
			else:
				draw_circle(center, 4, Color("8ba3ab"), false, 1.5, true)


func _mark(center: Vector2, won: bool) -> void:
	draw_set_transform(center)
	if won:
		var shield := PackedVector2Array([Vector2(-10, -11), Vector2(0, -13),
				Vector2(10, -11), Vector2(9, 3), Vector2(6, 8), Vector2(0, 13),
				Vector2(-6, 8), Vector2(-9, 3)])
		draw_colored_polygon(shield, MINT)
		draw_colored_polygon(PackedVector2Array([Vector2(0, -12), Vector2(9, -10),
				Vector2(8, 3), Vector2(5, 8), Vector2(0, 12)]), Color("65bfab"))
		draw_polyline(PackedVector2Array([Vector2(-6, -2), Vector2(-1, 3), Vector2(6, -6)]),
				INK, 2.5, true)
	else:
		var rim := PackedVector2Array([Vector2(0, -14), Vector2(11, 0), Vector2(0, 14),
				Vector2(-11, 0), Vector2(0, -14)])
		draw_colored_polygon(rim.slice(0, 4), INK)
		draw_polyline(rim, COPPER, 1.7, true)
		for side in [-1, 1]:
			draw_line(Vector2(-4, 4 * side), Vector2(4, -4 * side), COPPER, 2.3, true)
	draw_set_transform(Vector2.ZERO)
