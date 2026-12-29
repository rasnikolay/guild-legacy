extends RefCounted

# Только оформление. Индексы, выбор, прокрутка и клавиатура остаются у PopupMenu.
const UI := preload("res://studio/design/ui.gd")
const Art := preload("res://r02/gear/art.gd")
const EDGE := Color("b3935f")
const INK := Color("0a1c24")
const GOLD := Color("ffd58c")
const HEIGHT := 40
const SHADOW := 10
const SYMBOL := 32
const CHECK := 22
const LIMIT := 8 * HEIGHT + 12 + 2 * SHADOW
const RARITIES := [Color("c6cfd3"), Color("9ce3b9"), Color("96caff")]
enum Kind { PLAIN, SLOTS, QUALITY }

static var _spacer: Texture2D
static var _blank: Texture2D


class Chevron extends Node2D:
	const OPEN_TIME := 0.14
	var arrow_angle := 0.0
	var reduced_motion := false:
		set(value):
			reduced_motion = value
			if value and is_processing(): _turn(OPEN_TIME)
	var _elapsed := 0.0
	var _field: Button
	var _popup: PopupMenu

	func _init(button: Button, popup: PopupMenu) -> void:
		name = "BagChevron"
		_field = button
		_popup = popup
		_field.resized.connect(queue_redraw)
		_popup.visibility_changed.connect(_refresh)
		visibility_changed.connect(_refresh)

	func _ready() -> void:
		# У изначально скрытых правил и ссылок нет первого visibility_changed.
		_refresh()

	func _refresh() -> void:
		if _popup.visible and is_visible_in_tree():
			_turn(OPEN_TIME if reduced_motion else 0.0)
		else:
			set_process(false)
			arrow_angle = 0.0
			queue_redraw()

	func _turn(elapsed: float) -> void:
		_elapsed = minf(elapsed, OPEN_TIME)
		arrow_angle = PI * sin(PI * 0.5 * _elapsed / OPEN_TIME)
		set_process(_elapsed < OPEN_TIME)
		queue_redraw()

	func _process(delta: float) -> void:
		_turn(_elapsed + delta)

	func _draw() -> void:
		draw_set_transform(Vector2(_field.size.x - 18, _field.size.y / 2), arrow_angle)
		draw_polyline(PackedVector2Array([Vector2(-5.5,-2.5),Vector2(0,2.5),Vector2(5.5,-2.5)]), GOLD, 1.9, true)


static func set_reduced_motion(bag: Control, reduced: bool) -> void:
	for arrow: Chevron in bag.find_children("BagChevron", "Node2D", true, false):
		arrow.reduced_motion = reduced


static func _icons() -> void:
	if _spacer != null: return
	# Сохраняем место под значок в OptionButton и рядом с портретом героя.
	# Единственная видимая стрелка рисуется поверх поля, без участия во вводе.
	_spacer = ImageTexture.create_from_image(Image.create(12,8,false,Image.FORMAT_RGBA8))
	_blank = ImageTexture.create_from_image(Image.create(1,1,false,Image.FORMAT_RGBA8))


static func attach(button: Button, popup: PopupMenu, kind := Kind.PLAIN) -> void:
	_icons()
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.add_theme_font_override("font", UI.face("control"))
	popup.add_theme_constant_override("h_separation",1)
	var focus := UI.curved_box(Color.TRANSPARENT,UI.FOCUS,12,2)
	focus.set_expand_margin_all(2)
	button.add_theme_stylebox_override("focus",focus)
	for state in UI.STATES + ["hover_pressed"]:
		var active: bool = state in ["hover","pressed","hover_pressed"]
		var box := UI.curved_box(Color("1d3c45") if active else Color("122e38"),
				EDGE if active else Color("516b74"),12)
		box.content_margin_left = 10
		box.content_margin_right = 14 if button is OptionButton else 36
		button.add_theme_stylebox_override(state,box)
		button.add_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color",
				UI.MUTED if state == "disabled" else GOLD if active else UI.TITLE)
	if button is OptionButton:
		button.add_theme_constant_override("arrow_margin",12)
		button.add_theme_constant_override("h_separation",4)
		button.add_theme_constant_override("modulate_arrow",0)
		button.add_theme_icon_override("arrow",_spacer)
		# В 4.8 знаки следуют за прокручиваемым полотном. Без него
		# оставляем встроенные отметки, все пункты продолжают работать.
		var items := popup.find_children("*","PopupMenuItems",true,false)
		if items.size() == 1:
			var marks := Marks.new(button,kind)
			items[0].add_child(marks.highlight)
			items[0].add_child(marks)
			marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			# При рисовании Godot резервирует место по самой широкой отметке
			# среди всех состояний, включая неактивные и неопределённое.
			for key in ["checked","unchecked","indeterminate","radio_checked","radio_unchecked"]:
				popup.add_theme_icon_override(key,_blank)
				popup.add_theme_icon_override(key + "_disabled",_blank)
			# Встроенное место под пустую отметку уже входит в отступ текста.
			var start := SYMBOL if kind != Kind.PLAIN else 10
			var blank := _blank.get_width() + popup.get_theme_constant("h_separation")
			popup.add_theme_constant_override("item_start_padding",start - blank)
			popup.add_theme_constant_override("item_end_padding",CHECK)
			popup.visibility_changed.connect(marks.queue_redraw)
	else:
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_child(Chevron.new(button, popup))
	popup.prefer_native_menu = false
	# Нужный размер задаёт _opened. Автоподгонка вернула бы место под
	# скрытую полосу прокрутки даже в списке из нескольких строк.
	popup.wrap_controls = false
	var plate := UI.curved_box(INK,EDGE,14)
	plate.set_content_margin_all(6)
	plate.shadow_size = SHADOW
	plate.shadow_offset = Vector2(0,4)
	plate.shadow_color = Color("00000080")
	popup.add_theme_stylebox_override("panel",plate)
	popup.add_theme_stylebox_override("hover",UI.curved_box(Color("c79c5428"),Color.TRANSPARENT,10,0))
	popup.add_theme_color_override("font_color",UI.TITLE)
	popup.add_theme_color_override("font_hover_color",Color("ffe2aa"))
	popup.add_theme_font_override("font",UI.face("control"))
	resize(popup,17)
	popup.about_to_popup.connect(_prepare.bind(button,popup))
	popup.visibility_changed.connect(_opened.bind(button,popup,button.get_theme_stylebox("normal")))


static func resize(popup: PopupMenu, points: int) -> void:
	popup.add_theme_font_size_override("font_size",points)
	popup.add_theme_constant_override("v_separation",ceili(HEIGHT - popup.get_theme_font("font").get_height(points)))


static func _prepare(button: Button, popup: PopupMenu) -> void:
	var area := button.get_viewport_rect().size
	var scale := button.get_global_transform().get_scale().x
	popup.max_size = Vector2i(floori(area.x),ceili(minf(area.y,LIMIT * scale)))


static func _opened(button: Button, popup: PopupMenu, idle: StyleBox) -> void:
	button.add_theme_stylebox_override("normal",button.get_theme_stylebox("pressed") if popup.visible else idle)
	button.add_theme_color_override("font_color",GOLD if popup.visible else UI.TITLE)
	if not popup.visible: return
	var area := button.get_viewport_rect().size
	var box := button.get_global_rect()
	var scale := popup.content_scale_factor
	var wanted := popup.get_contents_minimum_size() * scale
	# В Godot 4.8 минимум PopupMenu включает обе тени и полосу прокрутки
	# даже у короткого списка. Высота известна до раскладки строк.
	if wanted.y <= popup.max_size.y:
		var bars := popup.find_children("*","VScrollBar",true,false)
		if bars.size() == 1:
			wanted.x -= bars[0].get_minimum_size().x * scale
	wanted.x = maxf(wanted.x,box.size.x + 2 * SHADOW * scale)
	popup.size = Vector2i(wanted.ceil()).min(popup.max_size)
	# Внешние поля окна заняты тенью. Сама рамка начинается на 6 пикселей ниже поля.
	var x := roundi(box.position.x - SHADOW * scale)
	var y := roundi(box.end.y)
	if y + popup.size.y > area.y:
		y = roundi(box.position.y) - popup.size.y + roundi(8 * scale)
	popup.position = Vector2i(clampi(x,0,floori(area.x)-popup.size.x),
			clampi(y,0,floori(area.y)-popup.size.y))


class Marks extends Control:
	var field: OptionButton
	var kind: Kind
	var highlight := Panel.new()

	func _init(button: OptionButton, role: Kind) -> void:
		field = button
		kind = role
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
		highlight.add_theme_stylebox_override("panel",UI.curved_box(Color("54442e"),Color.TRANSPARENT,10,0))
		highlight.show_behind_parent = true

	func _draw() -> void:
		var selected := field.selected
		highlight.visible = selected >= 0
		highlight.position = Vector2(0,selected * HEIGHT)
		highlight.size = Vector2(size.x,HEIGHT)
		if selected >= 0:
			var check := Vector2(size.x-CHECK/2.0,(selected+0.5)*HEIGHT)
			draw_polyline(PackedVector2Array([check+Vector2(-5,0),check+Vector2(-2,3),check+Vector2(5,-4)]),GOLD,1.8,true)
		if kind == Kind.PLAIN: return
		var point := Vector2(SYMBOL/2.0,HEIGHT/2.0)
		for i in 4:
			draw_rect(Rect2(point + Vector2(10 * (i % 2) - 8,10 * floori(i/2.0) - 8),Vector2(6,6)),UI.MUTED,false,1.5,true)
		draw_line(Vector2(8,HEIGHT),Vector2(size.x-8,HEIGHT),Color("b3935f55"),1)
		var art := Art.new(self)
		for i in range(1,field.item_count):
			point.y += HEIGHT
			if kind == Kind.SLOTS:
				art.showpiece(point,i-1,{"color":"#e6b777"},12)
			else:
				_gem(point,RARITIES[i-1])

	func _gem(point: Vector2, color: Color) -> void:
		var top := point+Vector2.UP*7
		var bottom := point+Vector2.DOWN*7
		var left := point+Vector2.LEFT*8
		var right := point+Vector2.RIGHT*8
		draw_circle(point,10,Color(color,0.12),true,-1,true)
		draw_colored_polygon(PackedVector2Array([top,right,bottom,left]),color.darkened(0.55))
		draw_colored_polygon(PackedVector2Array([top,right,left]),color.darkened(0.25))
		draw_polyline(PackedVector2Array([top,right,bottom,left,top]),color,1.3,true)
		draw_line(left,right,color.lightened(0.15),1,true)
