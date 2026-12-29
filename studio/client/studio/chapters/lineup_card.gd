extends Button

# Одна личность во всех трёх представлениях. Если у героя ещё нет
# своего портрета, его обозначает герб, а не лицо другого участника.
const UI := preload("res://studio/design/ui.gd")
const Portraits := preload("res://actors/portraits/portraits.gd")
const Company := preload("res://r02/insignia/company.gd")
const Art := preload("res://r02/progress/personal_art.gd")
enum Kind { PLACE, HERO, SOLO }

var kind: Kind
var identity := 0
var heading := UI.label("","control")
var detail := UI.label("","text",UI.MUTED)
var reason := UI.label("","text",UI.WARN)
var _body := VBoxContainer.new()
var _mark := ""
var _active := false
var _face: Texture2D
var _frame := UI.box(Color.TRANSPARENT,Color.TRANSPARENT,0)


func _init(type: Kind) -> void:
	kind = type
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for state in UI.STATES: add_theme_stylebox_override(state,StyleBoxEmpty.new())
	var ring := UI.ring()
	for style in [ring,_frame]:
		style.corner_radius_top_left = 16
		style.corner_radius_bottom_right = 16
		style.corner_detail = 10
	add_theme_stylebox_override("focus",ring)
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_body.mouse_filter = MOUSE_FILTER_IGNORE
	_body.alignment = BoxContainer.ALIGNMENT_CENTER
	_body.add_theme_constant_override("separation",1)
	add_child(_body)
	for label in [heading,detail,reason]:
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.custom_minimum_size.y = 0
		_body.add_child(label)
		if kind == Kind.HERO:
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		else:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.clip_text = true
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if kind == Kind.HERO:
		size_flags_horizontal = SIZE_EXPAND_FILL
		custom_minimum_size.y = 70
		_body.minimum_size_changed.connect(_measure)
	elif kind == Kind.SOLO:
		focus_mode = FOCUS_NONE
		mouse_filter = MOUSE_FILTER_IGNORE
		heading.add_theme_font_override("font",UI.face("title"))
		heading.add_theme_color_override("font_color",UI.TITLE)
	resized.connect(_arrange)


func _measure() -> void:
	custom_minimum_size.y = maxf(70,_body.get_combined_minimum_size().y+16)
	# При появлении полосы прокрутки переносы меняются, даже если
	# внешняя карточка в итоге остаётся той же высоты.
	_arrange()


func present(person: Dictionary, description: String, mark := "", active := false, miniature := false) -> void:
	identity = int(person.get("id",0))
	_face = Portraits.get_portrait(identity)
	_mark = mark
	_active = active
	heading.text = person.get("name","")
	detail.text = "%s · ур. %d"%[person.get("role",""),person.get("level",1)]
	reason.text = person.get("busy","")
	if reason.text.is_empty() and not person.get("warning","").is_empty():
		reason.text = "На задании"
	heading.visible = identity != 0 and not miniature
	detail.visible = identity != 0 and kind != Kind.PLACE
	reason.visible = detail.visible and not reason.text.is_empty()
	accessibility_name = description
	tooltip_text = description if kind != Kind.SOLO else ""
	_arrange()
	queue_redraw()


func _arrange() -> void:
	if not is_inside_tree() or size.x < 1: return
	if kind == Kind.HERO:
		_body.position = Vector2(68,6)
		_body.size = Vector2(maxf(1,size.x-108),maxf(1,size.y-12))
		return
	var small := kind == Kind.PLACE
	var width := maxf(1,size.x-10)
	var font := heading.get_theme_font("font")
	var px := 16 if small else 30
	while px > 14 and font.get_string_size(heading.text,HORIZONTAL_ALIGNMENT_CENTER,-1,px).x > width:
		px -= 1
	var height := 92.0 if reason.visible else 68.0
	if small:
		var wrap := heading.visible and font.get_string_size(heading.text,HORIZONTAL_ALIGNMENT_CENTER,-1,px).x > width
		heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
		heading.clip_text = not wrap
		heading.max_lines_visible = 2
		height = 44.0 if wrap else 29.0 if heading.visible else 0.0
	heading.add_theme_font_size_override("font_size",px)
	detail.add_theme_font_size_override("font_size",16 if small else 18)
	_body.position = Vector2(5,size.y-height-5)
	_body.size = Vector2(width,height)


func _portrait(center: Vector2, radius: float) -> void:
	var tone := UI.GOLD if reason.text.is_empty() else UI.WARN
	if kind != Kind.HERO:
		Art.glow(self,center,radius*1.35,Color("3c867f99"))
	if kind == Kind.SOLO:
		draw_arc(center,radius*0.94,0,TAU,96,Color(tone,0.5),1.2,true)
		for step in 24:
			var dir := Vector2.from_angle(TAU*step/24)
			draw_line(center+dir*radius*0.96,center+dir*radius*(1.025 if step%6==0 else 0.99),tone,1.5,true)
	if _face:
		draw_texture_rect(_face,Rect2(center-Vector2.ONE*radius,Vector2.ONE*radius*2.0),false)
		if kind == Kind.SOLO:
			var shade := Color("0b2029")
			var top := center.y+radius*0.40
			var bottom := center.y+radius
			draw_polygon(PackedVector2Array([Vector2(0,top),Vector2(size.x,top),
					Vector2(size.x,bottom),Vector2(0,bottom)]),
					PackedColorArray([Color(shade,0),Color(shade,0),shade,shade]))
	else:
		Company.portrait(self,center,Company.crest(str(identity)),radius*0.87)


func _draw() -> void:
	if kind == Kind.SOLO:
		var radius := minf(110.0,_body.position.y/2.1)
		_portrait(Vector2(size.x/2,_body.position.y/2),radius)
		return
	var tile := kind == Kind.PLACE
	var hot := is_hovered() and not disabled
	_frame.bg_color = Color("1e4147") if hot else Color("123039") if identity else Color("071920")
	if _active: _frame.bg_color = Color("3e3a27") if tile else Color("173a3e")
	_frame.border_color = UI.GOLD if _active or (tile and identity) else UI.RULE
	_frame.set_border_width_all((2 if _active or not heading.visible else 1) if tile and (identity or _active) else 0)
	draw_style_box(_frame,Rect2(Vector2.ZERO,size))
	if identity:
		if tile:
			var top := _body.position.y
			_portrait(Vector2(size.x/2,top/2+2),minf(size.x*0.41,top*0.47))
		else:
			_portrait(Vector2(33,size.y/2),26)
	var mark_at := size/2 if tile else Vector2(size.x-22,size.y/2)
	var color := UI.GOLD if _active else UI.MUTED
	if _mark == "+" or _mark == "−":
		draw_line(mark_at-Vector2(7,0),mark_at+Vector2(7,0),color,2,true)
		if _mark == "+": draw_line(mark_at-Vector2(0,7),mark_at+Vector2(0,7),color,2,true)
	elif not _mark.is_empty():
		draw_string(UI.face("control"),mark_at+Vector2(-13,6),_mark,HORIZONTAL_ALIGNMENT_CENTER,26,18,color)
