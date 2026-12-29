extends RefCounted

const UI := preload("res://studio/design/ui.gd")
const Art := preload("res://r02/gear/art.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const GOLD := preload("res://studio/design/resources/gold.svg")
const METAL := preload("res://studio/design/resources/metal.svg")
const NAMES := ["Золото", "Металл", "Сплав"]


static func texture(key: String) -> Texture2D:
	match key:
		"Золото": return GOLD
		"Металл": return METAL
	return Art.material("alloy") if key == "Сплав" else null


static func caption(c: Control, at: Vector2, width: float, text: String, role: String,
		points: int, color: Color) -> void:
	var font := UI.face(role)
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > width:
		while text.length() > 1 and font.get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > width:
			text = text.left(-1)
		text += "…"
	c.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, width, points, color)


static func stock(c: Control, amounts: PackedStringArray) -> void:
	var width := floorf(c.size.x / 3)
	var tight := width < 130
	for i in amounts.size():
		var x := i * width
		var d := 25 if tight else 34
		var text_x := x + d + (5 if tight else 10)
		c.draw_texture_rect(texture(NAMES[i]), Rect2(x, (c.size.y-d)/2, d, d), false)
		caption(c, Vector2(text_x,c.size.y/2-8), width-d-5, NAMES[i], "note", 14, UI.MUTED)
		caption(c, Vector2(text_x,c.size.y/2+15), width-d-5, amounts[i], "control", 20 if tight else 24, UI.TITLE)


# Не меняем общие стили темы, которыми пользуются и другие экраны.
static func curved(style: StyleBoxFlat, radius := 18) -> StyleBoxFlat:
	style.corner_radius_top_left = radius
	style.corner_radius_bottom_right = radius
	style.corner_detail = 12
	return style


static func frame_card(button: Button) -> void:
	finish(button, "plain", 16)
	for state in UI.STATES + ["focus"]:
		var style: StyleBoxFlat = button.get_theme_stylebox(state).duplicate()
		if state == "normal":
			style.bg_color = Color("10242e")
			style.border_color = UI.RULE
		button.add_theme_stylebox_override(state, curved(style))


static func card(c: Button, view: Dictionary) -> void:
	var small := c.size.x < 260 or c.size.y < 76
	var d := 52 if small else 68
	var center := Vector2(0.5*d+7, 0.5*c.size.y)
	var badge := curved(UI.box(Color("1d2b31"), Color("947b52")), 13)
	c.draw_style_box(badge, Rect2(center-Vector2.ONE*d/2, Vector2.ONE*d))
	if view.has("slot"):
		# Принадлежность, защита наборов и номер доступны в полной карточке.
		var sign := {"shape":view.get("shape", ""), "color":view.get("color",""), "wide":view.get("wide",false)}
		Art.new(c).icon(center, int(view.slot), sign, d * 0.43)
	var name := str(view.get("name", "")) + " " + str(view.get("rank",""))
	var quality: String = view.get("quality","")
	var owner: String = view.get("owner_label", str(view.get("details","")).get_slice("\n", 0))
	if view.get("owner_id") == "": owner = "На складе"
	var x := d + (15 if small else 19)
	var span := c.size.x - x - 10
	var y := 0.5*c.size.y
	caption(c,Vector2(x,y-8),span,name,"item",18 if small else 22,UI.TITLE)
	var number := ItemUI.number(view)
	var identity := (number + "  ·  " if not number.is_empty() else "") + quality + "  ·  " + owner
	caption(c,Vector2(x,y+15),span,identity,"note",14,UI.MUTED)


static func order(button: Button, view: Dictionary, action: String) -> void:
	# Ступень и действие приходят из того же предложения, что и цена.
	if not action.begins_with("Заточить до "): return
	var named := "Заточить «%s»" % view.name
	var step := action.trim_prefix("Заточить")
	var number := ItemUI.number(view)
	var by_id := "Заточить " + number + step if not number.is_empty() else action
	var font := button.get_theme_font("font")
	var points := button.get_theme_font_size("font_size")
	for text: String in [named + step, named, by_id, action]:
		if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x <= button.size.x - 20:
			button.text = text
			break
	button.tooltip_text = named + step + (" · " + number if not number.is_empty() else "")


static func finish(button: Button, kind: String, points: int, role := "text") -> void:
	UI.apply_button(button, kind)
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", UI.face(role))
	button.add_theme_font_size_override("font_size", points)


static func tab(button: Button, active: bool, small: bool) -> void:
	finish(button, "plain", 18 if small else 20, "item")
	var tone := Color("ffe4ac") if active else Color("bfd2d7")
	for state in UI.STATES:
		var plate := UI.box(Color("503721"), Color("dbb46f")) if active else UI.box(Color.TRANSPARENT, Color.TRANSPARENT)
		if state in ["hover", "hover_pressed"]:
			plate.bg_color = Color("694626") if active else Color("203640")
		button.add_theme_stylebox_override(state, plate)
		var key: String = "font_color" if state == "normal" else "font_" + state + "_color"
		button.add_theme_color_override(key, tone)
	button.add_theme_color_override("font_focus_color", tone)
