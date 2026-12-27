extends Button

const Board := preload("res://r03/lineup/board.gd")

var _number := 0
var _role := ""
var _caption := ""
var _selected := false


func configure(number: int, role: String, caption: String, selected: bool, action: String) -> void:
	_number = number
	_role = role
	_caption = caption
	_selected = selected
	var who: String = "Место свободно" if number == 0 else "Участник %02d · %s" % [number, role]
	accessibility_name = "%s · %s" % [caption, who]
	if selected:
		accessibility_name += " · Выбран"
	accessibility_description = action
	tooltip_text = accessibility_name + ("\n" + action if not action.is_empty() else "")
	queue_redraw()


func _badge(center: Vector2) -> void:
	var face := get_theme_default_font()
	draw_circle(center + Vector2(2, 4), 31, Board.INK, true, -1, true)
	if _number == 0:
		draw_circle(center, 30, Color("#0e1c24"), true, -1, true)
		for i in 12:
			var start: float = TAU * i / 12
			draw_arc(center, 29, start, start + 0.32, 6, Color("#78919a"), 2, true)
		for axis in [Vector2.RIGHT, Vector2.UP]:
			draw_line(center - axis * 10, center + axis * 10, Board.SOFT, 2, true)
		return
	var edge := Board.GOLD if _number == 1 else Color("#bcdae3")
	var base := Color("#853f2b") if _number == 1 else Color("#325668")
	draw_circle(center, 30, base.darkened(0.35), true, -1, true)
	draw_circle(center - Vector2(1, 2), 25, base, true, -1, true)
	draw_arc(center, 30, 0, TAU, 56, edge.darkened(0.25), 3, true)
	draw_arc(center, 31, 3.2, 5.4, 24, edge, 2, true)
	draw_arc(center, 25, 0, TAU, 56, edge.darkened(0.2), 1, true)
	for direction in [Vector2.UP, Vector2.DOWN]:
		draw_circle(center + direction * 25, 2.5, edge, true, -1, true)
	var at := center + Vector2(-24, 8)
	draw_string(face, at + Vector2(1, 2), "%02d" % _number, HORIZONTAL_ALIGNMENT_CENTER, 48, 23, Board.INK)
	draw_string(face, at, "%02d" % _number, HORIZONTAL_ALIGNMENT_CENTER, 48, 23, Board.PAPER)


func _draw() -> void:
	var face := get_theme_default_font()
	var cy := size.y / 2.0
	if _selected:
		draw_rect(Rect2(3, 3, size.x - 6, size.y - 6), Color("#5d3c25"))
		draw_rect(Rect2(3, 3, 5, size.y - 6), Board.GOLD)
	_badge(Vector2(47, cy))
	var width := size.x - 98
	draw_string(face, Vector2(88, cy - 7), _caption, HORIZONTAL_ALIGNMENT_LEFT, width, 16, Board.GOLD)
	var label := _role if _number > 0 else "Свободно"
	var px := 20
	while px > 16 and face.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	draw_string(face, Vector2(88, cy + 20), label, HORIZONTAL_ALIGNMENT_LEFT, width, px,
		Board.PAPER if _number > 0 else Board.SOFT)
