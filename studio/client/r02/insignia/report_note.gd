extends "res://r02/insignia/task_note.gd"

# Match the handwriting on the map. The report button owns the arrow,
# keyboard focus and the decision about which attempt the text belongs to.
const WRITING := Rect2(18, 6, 348, 68)


func _init() -> void:
	super()
	position = Vector2(4, 2)
	size = Vector2(398, 80)
	_writing.position = WRITING.position
	_writing.size = WRITING.size


func present(text: String) -> bool:
	hide()
	_writing.text = text.strip_edges()
	if _writing.text.is_empty():
		return false
	var lines := _writing.get_line_count()
	var height := lines * _writing.get_line_height() + (lines - 1) * _writing.get_theme_constant("line_spacing")
	if lines < 1 or lines > 3 or height > WRITING.size.y:
		_writing.text = ""
		return false
	show()
	return true


func _draw() -> void:
	# Leave the button border exposed. The lower corner shows the same
	# ruled paper as the reverse of the plan at the destination.
	var sheet := PackedVector2Array([Vector2(2, 4), Vector2(395, 2),
			Vector2(396, 51), Vector2(371, 77), Vector2(3, 78)])
	draw_colored_polygon(sheet, SLATE)
	draw_polyline(sheet, Color("62817c"), 1.5, true)
	draw_line(sheet[-1], sheet[0], Color("62817c"), 1.5, true)
	draw_line(Vector2(11, 9), Vector2(12, 72), Color("63887b"), 1.0, true)
	draw_colored_polygon(PackedVector2Array([Vector2(368, 76), Vector2(369, 48),
			Vector2(395, 50)]), Color("0d2228"))
	draw_colored_polygon(PackedVector2Array([Vector2(371, 77), Vector2(372, 51),
			Vector2(396, 51)]), Color("d6b078"))
	draw_line(Vector2(372, 52), Vector2(394, 52), CHALK, 1.5, true)
	draw_line(Vector2(374, 61), Vector2(387, 55), Color("88603c"), 1.5, true)
	draw_line(Vector2(374, 67), Vector2(381, 64), Color("88603c"), 1.5, true)
