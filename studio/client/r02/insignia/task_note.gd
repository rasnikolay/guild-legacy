extends Control

# Only the host can match the campaign, both offers and the current goal.
const Interface := preload("res://r02/insignia/interface.gd")
const CHALK := Color("fff3d4")
const SLATE := Color("173438")
var _writing := Label.new()


func _init() -> void:
	position = Vector2(40, 622)
	size = Vector2(792, 58)
	clip_contents = true
	focus_mode = FOCUS_NONE
	mouse_filter = MOUSE_FILTER_IGNORE
	_writing.position = Vector2(52, 3)
	_writing.size = Vector2(714, 52)
	_writing.clip_text = true
	_writing.mouse_filter = MOUSE_FILTER_IGNORE
	_writing.focus_mode = FOCUS_NONE
	_writing.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_writing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Interface.label(_writing, "body")
	# Preserve the map's Cyrillic fallback list without changing the shared font.
	var hand := _writing.get_theme_font("font").duplicate() as SystemFont
	hand.font_italic = true
	_writing.add_theme_font_override("font", hand)
	_writing.add_theme_font_size_override("font_size", 18)
	_writing.add_theme_constant_override("line_spacing", 1)
	_writing.add_theme_color_override("font_color", CHALK)
	add_child(_writing)
	hide()


func present(text: String) -> bool:
	hide()
	_writing.text = text.strip_edges()
	if _writing.text.is_empty():
		return false
	var lines := _writing.get_line_count()
	if lines > 2 or lines * _writing.get_line_height() + lines - 1 > _writing.size.y:
		_writing.text = ""
		return false
	show()
	return true


func _draw() -> void:
	# The turned corner exposes the warm ruled face of the plan.
	var sheet := PackedVector2Array([Vector2(1, 3), Vector2(791, 1),
			Vector2(791, 36), Vector2(770, 56), Vector2(1, 57)])
	draw_colored_polygon(sheet, SLATE)
	draw_polyline(sheet, Color("62817c"), 1.5, true)
	draw_line(sheet[-1], sheet[0], Color("62817c"), 1.5)
	draw_colored_polygon(PackedVector2Array([Vector2(768, 54),
			Vector2(768, 34), Vector2(789, 34)]), Color("10252c"))
	draw_colored_polygon(PackedVector2Array([Vector2(770, 56),
			Vector2(771, 36), Vector2(791, 36)]), Color("d6b078"))
	draw_line(Vector2(772, 37), Vector2(788, 37), CHALK, 1.5)
	draw_line(Vector2(772, 44), Vector2(780, 40), Color("88603c"), 1.5)
	draw_line(Vector2(44, 9), Vector2(43, 51), Color("58736a"), 1.0)
	_chalk()


func _chalk() -> void:
	# Two short uneven strokes trail the chipped tip, outside the writing area.
	var trace := PackedVector2Array([Vector2(9, 43), Vector2(18, 40),
			Vector2(31, 39), Vector2(24, 42), Vector2(15, 47), Vector2(35, 44)])
	draw_polyline(trace, Color(CHALK, 0.64), 1.6, true)
	draw_line(Vector2(18, 49), Vector2(30, 46), Color(CHALK, 0.35), 1.2, true)
	draw_set_transform(Vector2(14, 37), -0.91)
	draw_rect(Rect2(1, -3, 29, 11), Color("0d2228"))
	var stick := PackedVector2Array([Vector2(-1, 2), Vector2(3, -5),
			Vector2(27, -5), Vector2(29, -2), Vector2(28, 4), Vector2(5, 5)])
	draw_colored_polygon(stick, Color("b3c2b9"))
	draw_colored_polygon(PackedVector2Array([Vector2(-1, 2), Vector2(3, -5),
			Vector2(27, -5), Vector2(25, 0), Vector2(6, 1)]), CHALK)
	draw_line(Vector2(4, -4), Vector2(7, 3), Color("82908c"), 1.2, true)
	draw_set_transform(Vector2.ZERO)
