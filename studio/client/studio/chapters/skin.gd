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
const LOCKED := Color("bdc5cc")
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

static func path_access(b: Button,available: bool) -> void:
	b.disabled=not available
	b.focus_mode=Control.FOCUS_ALL if available else Control.FOCUS_NONE
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND if available else Control.CURSOR_ARROW

static func lock_icon(b: Button,p: Vector2) -> void:
	b.draw_arc(p+Vector2(0,-2),3.3,PI,TAU,12,LOCKED,1.8,true)
	b.draw_rect(Rect2(p-Vector2(5,1.5),Vector2(10,7)),LOCKED)
	b.draw_circle(p+Vector2(0,1.5),1.3,DARK,true,-1,true)

static func lock_section(b: Button) -> void:
	path_access(b,false)
	b.accessibility_name=b.text+" · закрыто"
	b.add_theme_font_size_override("font_size",14 if b.size.x<76 else 16)
	b.add_theme_color_override("font_disabled_color",LOCKED)
	var plate := box(Color("1d2b34"),Color("50616c"))
	plate.content_margin_right=19
	b.add_theme_stylebox_override("disabled",plate)
	b.draw.connect(lock_icon.bind(b,Vector2(b.size.x-11,b.size.y*0.5)))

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
