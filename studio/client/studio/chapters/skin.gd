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

static func _bare(b: Button,lower := 0,right := 0) -> void:
	var empty := StyleBoxEmpty.new()
	empty.content_margin_bottom=lower
	empty.content_margin_right=right
	for state in ["normal","disabled","focus","hover","pressed","hover_pressed"]:
		b.add_theme_stylebox_override(state,empty)

static func section(b: Button,index: int,done: bool,active: bool,available: bool) -> void:
	path_access(b,available)
	_bare(b,8,0 if available else 15)
	b.add_theme_font_size_override("font_size",14 if b.size.x<76 else 16)
	b.add_theme_color_override("font_color",GOLD if active else GOOD if done else TITLE)
	b.add_theme_color_override("font_disabled_color",Color("a7b3bb"))
	for state in ["hover","pressed","hover_pressed","focus"]:
		b.add_theme_color_override("font_"+state+"_color",UI.FOCUS)
	b.accessibility_name=b.text+(" · закрыто" if not available else " · пройдено" if done else "")
	if active: b.accessibility_name+=" · выбран"
	b.draw.connect(_section_mark.bind(b,index,done,active))

static func _section_mark(b: Button,index: int,done: bool,active: bool) -> void:
	var p := Vector2(b.size.x*0.5,b.size.y-12)
	var hot := not b.disabled and (b.has_focus() or b.is_hovered())
	if index>0:
		b.draw_line(Vector2(0,p.y),p,RULE if b.disabled else GOOD.darkened(0.35),1)
	if index<3:
		b.draw_line(p,Vector2(b.size.x,p.y),GOOD.darkened(0.35) if done else RULE,1)
	b.draw_circle(p,8,DARK,true,-1,true)
	if done:
		b.draw_polyline(PackedVector2Array([p+Vector2(-4,0),p+Vector2(-1,3),p+Vector2(4,-3)]),GOOD,2,true)
		if active: b.draw_circle(p,7,GOLD,false,1.3,true)
	elif active:
		b.draw_colored_polygon(PackedVector2Array([p+Vector2.UP*5,p+Vector2.RIGHT*5,
				p+Vector2.DOWN*5,p+Vector2.LEFT*5]),GOLD)
	else:
		b.draw_circle(p,3,Color("667883") if b.disabled else GOLD,true,-1,true)
	if b.disabled:
		var width := b.get_theme_font("font").get_string_size(b.text,HORIZONTAL_ALIGNMENT_LEFT,-1,b.get_theme_font_size("font_size")).x
		lock_icon(b,Vector2(roundf(p.x+width*0.5+3),20))
	if hot:
		for side in [-1,1]:
			b.draw_line(p+Vector2(9*side,0),p+Vector2(22*side,0),UI.FOCUS,2,true)

static func target(b: Button) -> void:
	_bare(b)
	b.accessibility_name="К цели"
	b.tooltip_text="К цели"
	b.draw.connect(_bullseye.bind(b))

static func _bullseye(b: Button) -> void:
	var p := b.size*0.5
	var color := UI.FOCUS if b.has_focus() or b.is_hovered() else GOLD
	b.draw_circle(p,14,color,false,2,true)
	b.draw_circle(p,8,color,false,1.8,true)
	b.draw_circle(p,3.5,color,true,-1,true)
	var tip := p+Vector2(16,-16)
	b.draw_line(p+Vector2(2,-2),tip,DARK,5,true)
	b.draw_line(p,tip,color,2,true)
	b.draw_colored_polygon(PackedVector2Array([tip+Vector2(1,-1),tip+Vector2(-5,0),
			tip+Vector2(-9,4),tip+Vector2(-4,4),tip+Vector2(-4,9),tip+Vector2(0,5)]),color)
	if b.has_focus(): b.draw_line(p+Vector2(-10,19),p+Vector2(10,19),UI.FOCUS,2,true)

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
