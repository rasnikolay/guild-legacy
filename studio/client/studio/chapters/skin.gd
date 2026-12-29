extends RefCounted

const UI := preload("res://studio/design/ui.gd")
const DARK := UI.DARK
const PANEL := UI.PANEL
const INK := UI.INK
const MUTED := UI.MUTED
const TITLE := UI.TITLE
const GOLD := UI.GOLD
const BRONZE := UI.BRONZE
const RULE := UI.RULE
const GOOD := UI.GOOD
const WARN := UI.WARN
static var face: SystemFont

static func box(fill: Color,stroke: Color,width := 1) -> StyleBoxFlat:
	return UI.box(fill,stroke,width)

static func title_font() -> Font:
	if not face: face = UI.face("title")
	return face

static func text(parent: Control, rect: Rect2, value: String, points := UI.TYPE.text.x, color := INK, center := false, title := false, wrap := false) -> Label:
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
	b.add_theme_font_size_override("font_size",UI.TYPE.control.x)
	b.text=caption
	b.pressed.connect(callback)
	style(b,kind)
	b.position=rect.position
	b.size=rect.size
	return b

static func style(b: Button,kind: String) -> void:
	UI.apply_button(b,kind)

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
