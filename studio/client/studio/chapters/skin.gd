extends RefCounted

const DARK := Color("07131d")
const PANEL := Color("10232e")
const INK := Color("f5f0e5")
const MUTED := Color("b6c6ca")
const TITLE := Color("fff0d1")
const GOLD := Color("efc987")
const BRONZE := Color("96794e")
const RULE := Color("3a5059")
const GOOD := Color("98e3cc")
const WARN := Color("ffb099")
static var face: SystemFont

static func box(fill: Color,stroke: Color,width := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color=fill
	s.border_color=stroke
	s.set_border_width_all(width)
	s.set_corner_radius_all(4)
	return s

static func title_font() -> Font:
	if not face:
		face=SystemFont.new()
		face.font_names=PackedStringArray(["Georgia","Times New Roman","DejaVu Serif"])
	return face

static func text(parent: Control, rect: Rect2, value: String, points := 16, color := INK, center := false, title := false, wrap := false) -> Label:
	var t := Label.new()
	parent.add_child(t)
	t.mouse_filter=Control.MOUSE_FILTER_IGNORE
	t.clip_text=true
	t.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	t.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	if center: t.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	if title: t.add_theme_font_override("font",title_font())
	t.add_theme_font_size_override("font_size",points)
	t.add_theme_color_override("font_color",color)
	t.add_theme_constant_override("line_spacing",2)
	if wrap: t.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	t.text=value
	t.position=rect.position
	t.size=rect.size
	return t

static func button(parent: Control,id: String,rect: Rect2,caption: String,callback: Callable,kind := "normal") -> Button:
	var b := Button.new()
	b.name=id
	parent.add_child(b)
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	b.clip_text=true
	b.add_theme_font_size_override("font_size",16)
	b.text=caption
	b.pressed.connect(callback)
	style(b,kind)
	b.position=rect.position
	b.size=rect.size
	return b

static func style(b: Button,kind: String) -> void:
	var primary := kind=="primary"
	var selected := kind=="selected"
	var basic := kind=="plain"
	var fill := GOLD if primary else Color("273436") if selected else Color.TRANSPARENT if basic else Color("152f3b")
	var edge := Color("ffe4a3") if selected or primary else Color.TRANSPARENT if basic else Color("57737c")
	var type := Color("281a0b") if primary else GOLD if selected or basic else INK
	b.add_theme_stylebox_override("normal",box(fill,edge))
	b.add_theme_stylebox_override("hover",box(fill.lightened(0.18) if not basic else Color("24404d"),GOLD))
	b.add_theme_stylebox_override("pressed",box(fill.darkened(0.2),GOLD))
	b.add_theme_stylebox_override("disabled",box(Color("14252d"),RULE))
	b.add_theme_stylebox_override("focus",box(Color.TRANSPARENT,Color("ffe2a3"),2))
	for state in ["font_color","font_hover_color","font_focus_color","font_pressed_color"]:
		b.add_theme_color_override(state,type)
	b.add_theme_color_override("font_disabled_color",Color("8ca2a7"))

static func line(parent: Control,r: Rect2,color := RULE) -> ColorRect:
	var rect := ColorRect.new()
	parent.add_child(rect)
	rect.color=color
	rect.mouse_filter=Control.MOUSE_FILTER_IGNORE
	rect.position=r.position
	rect.size=r.size
	return rect

# Для обычного имени хватает строки. Архивные профили допускают гораздо
# более длинный текст — оставляем перенос и доступ к остальным строкам.
static func person(parent: Control, rect: Rect2, full_name: String, id: int) -> void:
	var row := ScrollContainer.new()
	row.name="Person%d"%id
	parent.add_child(row)
	row.position=rect.position
	row.size=rect.size
	row.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	row.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	var label := text(row,Rect2(Vector2.ZERO,rect.size),full_name,18,TITLE,false,true,true)
	label.name="FullName"
	label.clip_text=false
	label.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
	label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	label.size_flags_vertical=Control.SIZE_SHRINK_CENTER
