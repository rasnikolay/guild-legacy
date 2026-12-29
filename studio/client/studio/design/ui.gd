extends RefCounted

# Роли docs/design/sketches/ui/guild.css. Размеры в логических пикселях.
const DARK := Color("07131d")
const PANEL := Color("10232e")
const FIELD := Color("081822")
const INK := Color("f5f0e5")
const MUTED := Color("b6c6ca")
const TITLE := Color("fff0d1")
const GOLD := Color("efc987")
const BRONZE := Color("96794e")
const RULE := Color("3a5059")
const GOOD := Color("98e3cc")
const WARN := Color("ffb099")
const FOCUS := Color("ffe2a3")
const SCRIM := Color("01080fc2")
const ON_GOLD := Color("281a0b")
const STEP := 4
const TIGHT := 8
const GAP := 12
const INSET := 16
const BLOCK := 24
const PAD := 32
const RADIUS := 4
const HIT := 40
const ACTION := 48
const INPUT := 52
const FORM := 480
const CHOICE := 624
const LIST := 752
const TYPE := {
	"page": Vector2i(32,40), "title": Vector2i(28,36), "item": Vector2i(22,28),
	"text": Vector2i(16,24), "control": Vector2i(16,24), "number": Vector2i(16,24),
	"amount": Vector2i(22,28), "tab": Vector2i(20,28), "key": Vector2i(14,20), "note": Vector2i(14,20)
}
const SMALL := {"page": Vector2i(28,36), "title": Vector2i(24,32), "item": Vector2i(20,28)}
const STATES := ["normal", "hover", "pressed", "hover_pressed", "disabled"]
# Фон, кромка, надпись.
const BUTTONS := {
	"normal": [Color("152b36"), BRONZE, TITLE],
	"primary": [GOLD, Color("f6cf8e"), ON_GOLD],
	"selected": [Color("273436"), GOLD, GOLD],
	"plain": [Color.TRANSPARENT, Color.TRANSPARENT, GOLD],
	"danger": [Color("271f22"), Color("a16856"), WARN],
	"tab": [Color.TRANSPARENT, Color.TRANSPARENT, MUTED],
	"active": [Color("422f1e"), BRONZE, FOCUS],
	"disabled": [Color("263842"), Color("48606a"), MUTED]
}
# Пропорции ранее свёрстанных экранов и литая оправа герба.
const LEGACY := {"title": 26, "text": 17, "note": 15, "primary": 21}
const FILLS := ["152f38", "28505b", "0b1c25", "16343d", "202b30"]
const BRASS := ["edbd6c", "ffda89", "d3a354", "e4b265", "303c41"]
static var _themes := {}
static var _faces := {}

static func padding(width: float) -> int:
	return INSET if width <= 520 else BLOCK if width <= 760 else PAD

static func menu_icon(index: int) -> AtlasTexture:
	var icon := AtlasTexture.new()
	icon.atlas = preload("menu_icons.svg")
	icon.region = Rect2(index*48,0,48,48)
	icon.filter_clip = true
	return icon


static func face(role: String) -> SystemFont:
	var family := "display" if role in ["page","title","item","tab"] else (
		"bold" if role in ["control","key"] else "digits" if role in ["number","amount"] else "body")
	if not _faces.has(family):
		var font := SystemFont.new()
		if family == "display":
			font.font_names = PackedStringArray(["Georgia","Times New Roman","DejaVu Serif"])
		elif family == "digits":
			font.font_names = PackedStringArray(["Menlo","Consolas","DejaVu Sans Mono","monospace"])
		else:
			font.font_names = PackedStringArray(["Segoe UI","Arial","Liberation Sans","DejaVu Sans"])
			font.font_weight = 700 if family == "bold" else 400
		_faces[family] = font
	return _faces[family]

static func box(fill: Color, stroke: Color, width := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = stroke
	s.set_border_width_all(width)
	s.set_corner_radius_all(RADIUS)
	return s

static func curved_box(fill: Color, stroke: Color, radius: int, width := 1) -> StyleBoxFlat:
	var style := box(fill, stroke, width)
	style.corner_radius_top_left = radius
	style.corner_radius_bottom_right = radius
	style.corner_detail = 12
	return style


static func style_tooltip(theme: Theme) -> void:
	var plate := curved_box(Color("0b2029fc"), BRONZE, 17)
	plate.content_margin_left = 16
	plate.content_margin_right = 16
	plate.content_margin_top = 10
	plate.content_margin_bottom = 10
	theme.set_stylebox("panel", "TooltipPanel", plate)
	theme.set_font("font", "TooltipLabel", face("text"))
	theme.set_font_size("font_size", "TooltipLabel", TYPE.text.x)
	theme.set_color("font_color", "TooltipLabel", INK)


static func frame_panel(panel: Panel, radius := 30) -> void:
	var frame := curved_box(PANEL, BRONZE, radius)
	frame.shadow_color = Color("00000080")
	frame.shadow_size = 18
	frame.shadow_offset = Vector2(0, 7)
	panel.add_theme_stylebox_override("panel", frame)
	# Освещаем саму форму, чтобы прямоугольная подложка не выступала за скругления.
	var light := ShaderMaterial.new()
	light.shader = preload("panel_light.gdshader")
	panel.material = light


static func ring(primary := false) -> StyleBoxFlat:
	var s := box(Color.TRANSPARENT, FOCUS, 3 if primary else 2)
	s.draw_center = false
	s.set_expand_margin_all(4 if primary else 3)
	s.shadow_color = DARK
	s.shadow_size = 2
	return s

static func theme_for(compact := false) -> Theme:
	if _themes.has(compact):
		return _themes[compact]
	var theme := Theme.new()
	theme.default_font = face("text")
	theme.default_font_size = TYPE.text.x
	style_tooltip(theme)
	for role: String in TYPE:
		var variant := "Guild" + role.capitalize()
		var metrics: Vector2i = SMALL.get(role, TYPE[role]) if compact else TYPE[role]
		theme.set_type_variation(variant, "Label")
		theme.set_font("font", variant, face(role))
		theme.set_font_size("font_size", variant, metrics.x)
		theme.set_constant("line_spacing", variant, metrics.y - ceili(face(role).get_height(metrics.x)))
		theme.set_constant("height", variant, metrics.y)
	theme.set_color("font_color", "Label", INK)
	theme.set_font("font", "Button", face("control"))
	theme.set_font_size("font_size", "Button", TYPE.control.x)
	for kind: String in BUTTONS:
		if kind != "disabled":
			_button_theme(theme, kind)
	theme.set_stylebox("normal", "LineEdit", box(FIELD, Color("6a8189")))
	theme.set_stylebox("focus", "LineEdit", ring())
	theme.set_color("font_color", "LineEdit", INK)
	theme.set_color("caret_color", "LineEdit", GOLD)
	theme.set_color("selection_color", "LineEdit", Color("8c6837"))
	theme.set_font_size("font_size", "LineEdit", 18)
	var track := box(FIELD, RULE)
	track.content_margin_left = TIGHT
	theme.set_stylebox("scroll", "VScrollBar", track)
	var thumb := box(BRONZE, FIELD)
	thumb.content_margin_left = TIGHT
	for state in ["grabber","grabber_highlight","grabber_pressed"]:
		theme.set_stylebox(state, "VScrollBar", thumb)
	_themes[compact] = theme
	return theme

static func button_variant(kind: String) -> String:
	if kind == "tab": return "GuildTabButton"
	if not BUTTONS.has(kind) or kind == "disabled": return "GuildNormal"
	return "Guild" + kind.capitalize()

static func _button_theme(theme: Theme, kind: String) -> void:
	var variant := button_variant(kind)
	theme.set_type_variation(variant, "Button")
	for state: String in STATES:
		var colors: Array = BUTTONS.disabled if state == "disabled" else BUTTONS[kind]
		var fill: Color = colors[0]
		var edge: Color = colors[1]
		if state == "hover":
			fill = Color("24404d") if kind in ["plain","tab"] else fill.lightened(0.10)
			edge = GOLD
		elif state in ["pressed","hover_pressed"]:
			fill = fill.darkened(0.16)
			edge = GOLD
		if kind == "primary" and state != "disabled":
			var brass := StyleBoxTexture.new()
			brass.texture = preload("brass.svg")
			for side in [SIDE_LEFT,SIDE_RIGHT,SIDE_TOP,SIDE_BOTTOM]:
				brass.set_texture_margin(side, RADIUS)
				brass.set_content_margin(side, 1)
			var light := 1.08 if state == "hover" else 1.0 if state == "normal" else 0.88
			brass.modulate_color = Color(light,light,light)
			theme.set_stylebox(state, variant, brass)
		else:
			theme.set_stylebox(state, variant, box(fill, edge))
		var key := "font_color" if state == "normal" else "font_" + state + "_color"
		theme.set_color(key, variant, colors[2])
	theme.set_stylebox("focus", variant, ring())
	theme.set_color("font_focus_color", variant, BUTTONS[kind][2])

static func label(value: String, role := "text", tone := INK) -> Label:
	var node := Label.new()
	node.theme = theme_for()
	node.theme_type_variation = "Guild" + role.capitalize()
	node.text = value
	node.custom_minimum_size.y = TYPE[role].y
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if tone == INK:
		if role in ["page","title","item"]: tone = TITLE
		if role == "note": tone = MUTED
	node.add_theme_color_override("font_color", tone)
	return node

static func button(caption: String, kind := "normal") -> Button:
	var node := Button.new()
	node.theme = theme_for()
	node.theme_type_variation = button_variant(kind)
	node.text = caption
	node.focus_mode = Control.FOCUS_ALL
	node.custom_minimum_size = Vector2(HIT, ACTION)
	node.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return node

static func tab(caption: String, selected := false) -> Button:
	var node := button(caption, "active" if selected else "tab")
	node.add_theme_font_override("font", face("tab"))
	node.add_theme_font_size_override("font_size", TYPE.tab.x)
	node.custom_minimum_size.y = HIT
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	select_tab(node,selected)
	return node

static func select_tab(node: Button, selected: bool) -> void:
	node.theme_type_variation = button_variant("active" if selected else "tab")
	node.accessibility_description = "Выбрано" if selected else ""

static func row(gap := GAP) -> HBoxContainer:
	var node := HBoxContainer.new()
	node.add_theme_constant_override("separation", gap)
	return node

static func column(gap := INSET) -> VBoxContainer:
	var node := VBoxContainer.new()
	node.add_theme_constant_override("separation", gap)
	return node

static func rule(vertical := false) -> ColorRect:
	var node := ColorRect.new()
	node.color = RULE
	node.custom_minimum_size = Vector2(1,0) if vertical else Vector2(0,1)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node

static func paragraph(value: String, role := "text", tone := INK) -> Label:
	var t := label(value, role, tone)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return t

static func inset(node: Control, amount := INSET) -> MarginContainer:
	var pad := MarginContainer.new()
	for side in ["top","bottom","left","right"]:
		pad.add_theme_constant_override("margin_" + side, amount)
	pad.add_child(node)
	return pad

static func apply_button(node: Button, kind: String) -> void:
	# Фиксированные прямоугольники глав сохраняют шрифт и геометрию сцены.
	var skin := theme_for()
	var variant := button_variant(kind)
	for state in STATES + ["focus"]:
		node.add_theme_stylebox_override(state, skin.get_stylebox(state, variant))
	for key in skin.get_color_list(variant):
		node.add_theme_color_override(key, skin.get_color(key, variant))
