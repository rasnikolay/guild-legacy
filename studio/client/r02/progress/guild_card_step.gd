extends Button

const UI := preload("res://studio/design/ui.gd")
const Art := preload("res://r02/progress/guild_card_art.gd")

var target := -1
var _icon := ""
var _title := UI.label("")
var _cost := UI.label("", "text", UI.GOLD)
var _extra := UI.label("", "note")


func _init() -> void:
	theme = UI.theme_for()
	theme_type_variation = UI.button_variant("plain")
	focus_mode = FOCUS_ALL
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	for label in [_title, _cost, _extra]:
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.clip_text = true
		add_child(label)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_extra.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_theme_stylebox_override("focus", UI.box(Color.TRANSPARENT, UI.FOCUS, 2))
	for state in ["hover", "pressed"]:
		add_theme_stylebox_override(state, UI.box(Color("36635965"), Color.TRANSPARENT, 0))


func present(node: Dictionary, cost: int, quantity: int, omitted: int, blocked: bool) -> void:
	target = int(node.get("id", -1))
	_icon = node.get("icon", "")
	_cost.text = str(cost)
	_extra.text = "+%d" % quantity if quantity > 1 else ""
	_title.text = node.name if target >= 0 else ("Ещё %d" if blocked else "Ещё %d · весь путь") % omitted
	_title.add_theme_color_override("font_color", UI.INK if target >= 0 else Art.MINT)
	disabled = blocked
	mouse_default_cursor_shape = CURSOR_ARROW if blocked else CURSOR_POINTING_HAND
	accessibility_name = "%s %s · цена %d" % [_title.text, _extra.text, cost]
	accessibility_description = node.get("effect", "")
	tooltip_text = _title.text if target >= 0 else ""
	queue_redraw()


func arrange(rect: Rect2, zoom: float) -> void:
	position = rect.position
	size = rect.size
	var px := roundi(14 * zoom)
	var font := UI.face("text")
	var cost := ceilf(font.get_string_size(_cost.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x) + 4
	var extra := 44 if not _extra.text.is_empty() else 0
	var inset := 32 if target >= 0 else 4
	_cost.add_theme_font_size_override("font_size", px)
	_cost.position = Vector2(size.x - cost - 19, 0)
	_cost.size = Vector2(cost, size.y)
	_extra.add_theme_font_size_override("font_size", roundi(13 * zoom))
	_extra.position = Vector2(_cost.position.x - extra - 9, 0)
	_extra.size = Vector2(extra, size.y)
	_title.position = Vector2(inset, 0)
	_title.size = Vector2(_extra.position.x - inset - 4, size.y)
	while px > 13 and font.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > _title.size.x:
		px -= 1
	_title.add_theme_font_size_override("font_size", px)


func _draw() -> void:
	var center := Vector2(14, size.y / 2)
	if target >= 0:
		draw_circle(center, 11, Color("102e2e"), true, -1, true)
		draw_arc(center, 11, 0, TAU, 48, Color("548d7e"), 1, true)
		draw_texture_rect(Art.icon(_icon), Rect2(center - Vector2.ONE * 9, Vector2.ONE * 18), false, Art.MINT)
	else:
		for y in [1, size.y - 1]:
			draw_dashed_line(Vector2(0, y), Vector2(size.x, y), Art.EDGE, 1, 3)
	Art.jewel(self, Vector2(size.x - 8, center.y), 15)
