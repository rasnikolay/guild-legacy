extends RefCounted

## У выбора снаряжения те же индексы и обработка ввода в Choice, что
## у остальных списков. Здесь только кнопка, оформление строк и привязка.
const Art := preload("art.gd")
const ItemUI := preload("item_ui.gd")
const UI := preload("res://studio/design/ui.gd")
const INSET := 6
const DIVIDER := 8
const ROWS := 8


class Opener extends ItemUI.Action:
	const RIGHT := 27
	var arrow_angle := 0.0:
		set(value):
			arrow_angle = value
			queue_redraw()
	var expanded := false:
		set(value):
			expanded = value
			_style()

	func reserve_arrow() -> void:
		for state: String in UI.STATES:
			var plate := get_theme_stylebox(state).duplicate() as StyleBox
			plate.content_margin_right = RIGHT
			if not expand_icon: plate.content_margin_left = RIGHT
			add_theme_stylebox_override(state,plate)

	func _style() -> void:
		queue_redraw()

	func _draw() -> void:
		draw_set_transform(Vector2(size.x - 16,size.y / 2),arrow_angle)
		draw_polyline(PackedVector2Array([Vector2(-5.5,-2.5),Vector2(0,2.5),Vector2(5.5,-2.5)]),
				UI.MUTED if disabled else UI.GOLD,1.9,true)
		draw_set_transform(Vector2.ZERO)


class Field extends Opener:
	const SHORT := {
		"Закреплённые":"Закрепл.", "Вторая рука":"2-я рука", "Наплечники":"Наплечн.",
		"Все редкости":"Все редк.", "Сначала новые":"Новые", "По редкости":"Редкость",
	}
	var kind: String
	var _active := false

	func _init(category: String) -> void:
		kind = category
		alignment = HORIZONTAL_ALIGNMENT_LEFT
		clip_text = true
		_style()

	func present(label: String, active: bool) -> void:
		if _active != active:
			_active = active
			_style()
		# На отдельной вкладке узкого окна самой кнопке бывает
		# отведено больше места, чем между двумя карточками.
		var room := size.x - get_theme_stylebox("normal").get_minimum_size().x
		var width := get_theme_font("font").get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x
		text = SHORT.get(label,label) if width > room else label

	func _style() -> void:
		var marked := expanded or _active
		for state: String in UI.STATES:
			var hot := state in ["hover","pressed","hover_pressed"]
			var fill := Color("1b3942") if marked or hot else Color("132f39")
			var edge := UI.BRONZE if marked or hot else Color("52707a")
			var box := UI.curved_box(fill,edge,10)
			box.content_margin_left = 9
			box.content_margin_right = RIGHT
			add_theme_stylebox_override(state,box)
		add_theme_stylebox_override("focus",UI.ring())
		add_theme_color_override("font_color",UI.FOCUS if marked else UI.TITLE)
		add_theme_color_override("font_focus_color",UI.FOCUS)
		add_theme_color_override("font_disabled_color",UI.MUTED)
		queue_redraw()


class Option extends Button:
	# В первой колонке знак до 24 px, в последней — галочка 10 px.
	const SYMBOL := 32
	const CHECK := 22
	var kind: String
	var index: int
	var selected: bool

	func _init(category: String, number: int, label: String, current: bool) -> void:
		kind = category
		index = number
		selected = current
		text = label
		alignment = HORIZONTAL_ALIGNMENT_LEFT
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		accessibility_name = label + (" · выбрано" if current else "")
		set_meta("name",label)
		var tone := UI.FOCUS if selected else UI.TITLE
		for state: String in UI.STATES:
			var fill := Color("57442c") if selected else Color.TRANSPARENT
			if state != "normal": fill = Color("695235") if selected else Color("21404a")
			var box := UI.curved_box(fill,Color.TRANSPARENT,10,0)
			box.content_margin_left = SYMBOL
			box.content_margin_right = CHECK
			add_theme_stylebox_override(state,box)
		var focus := UI.curved_box(Color.TRANSPARENT,UI.BRONZE if selected else UI.FOCUS,10)
		add_theme_stylebox_override("focus",focus)
		for state in ["font_color","font_focus_color","font_hover_color","font_pressed_color"]:
			add_theme_color_override(state,tone)

	func _draw() -> void:
		var center := Vector2(SYMBOL / 2.0,size.y / 2)
		if selected:
			var mark := Vector2(size.x - CHECK / 2.0,center.y)
			draw_polyline(PackedVector2Array([mark + Vector2(-5,0),mark + Vector2(-2,3),
					mark + Vector2(5,-4)]),UI.GOLD,1.6,true)
		if kind == "sort":
			_order(center)
		elif index == 0:
			_grid(center)
		elif kind == "quality":
			_gem(center, Color(Art.TIERS.find_key(index)))
		elif index == 1:
			_icon(center,"pin")
		else:
			Art.new(self).showpiece(center,index - 2,{"slot":index - 2},12)

	func _grid(at: Vector2) -> void:
		for corner in [Vector2(-8,-8),Vector2(2,-8),Vector2(-8,2),Vector2(2,2)]:
			draw_rect(Rect2(at + corner,Vector2(6,6)),Art.SOFT,false,1.5,true)

	func _gem(at: Vector2, tone: Color) -> void:
		var top := at + Vector2.UP * 7
		var bottom := at + Vector2.DOWN * 7
		var left := at + Vector2.LEFT * 8
		var right := at + Vector2.RIGHT * 8
		draw_colored_polygon(PackedVector2Array([left,top,right]),tone.darkened(0.25))
		draw_colored_polygon(PackedVector2Array([left,bottom,right]),tone.darkened(0.57))
		draw_polyline(PackedVector2Array([left,top,right,bottom,left]),tone,1.3,true)
		draw_line(left,right,tone,1.0,true)

	func _icon(at: Vector2, key: String) -> void:
		draw_texture_rect(Art.material(key),Rect2(at - Vector2(10,10),Vector2(20,20)),false)

	func _order(at: Vector2) -> void:
		match index:
			0:
				for direction: Vector2 in [Vector2.UP,Vector2.LEFT,Vector2.DOWN,Vector2.RIGHT]:
					var side := direction.orthogonal() * 2.3
					draw_colored_polygon(PackedVector2Array([at + side,at + direction * 9,at - side]),UI.GOLD)
			1: _grid(at)
			2: _icon(at,"sharpen")
			3: draw_string(get_theme_font("font"),at + Vector2(-12,5),"Ая",HORIZONTAL_ALIGNMENT_CENTER,24,15,Art.SOFT)
			4: _gem(at,UI.GOLD)


static func separator() -> HSeparator:
	var line := HSeparator.new()
	var rule := StyleBoxLine.new()
	rule.color = UI.RULE
	rule.grow_begin = -8
	rule.grow_end = -8
	line.add_theme_stylebox_override("separator",rule)
	line.add_theme_constant_override("separation",DIVIDER)
	return line


static func arrange(anchor: Field, sheet: Panel, scroll: ScrollContainer, buttons: Array[Button]) -> void:
	var board := anchor.get_parent()
	var points := roundi((17 if board.narrow else 15) * board.text_scale)
	var content := 0.0
	for button in buttons:
		button.add_theme_font_size_override("font_size",points)
		button.custom_minimum_size.y = anchor.size.y
		content = maxf(content,button.get_combined_minimum_size().x)
	if buttons.size() > ROWS:
		content += scroll.get_v_scroll_bar().get_combined_minimum_size().x
	var width := maxf(anchor.size.x,content + 2 * INSET)
	var height := anchor.size.y * mini(ROWS,buttons.size()) + DIVIDER
	scroll.position = Vector2.ONE * INSET
	scroll.size = Vector2(width - 2 * INSET,height)
	sheet.size = Vector2(width,height + 2 * INSET)
	var x := anchor.get_rect().end.x - width if anchor.kind == "quality" else anchor.position.x
	sheet.position = Vector2(x,anchor.get_rect().end.y + INSET)
