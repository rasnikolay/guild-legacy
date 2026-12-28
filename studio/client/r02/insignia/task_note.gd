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
	draw_rect(Rect2(Vector2.ZERO, size), SLATE)
