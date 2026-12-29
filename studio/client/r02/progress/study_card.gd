extends Control

# Из школы открываем нужную страницу книги. Кнопки и расчёт остаются у Skills.
const UI := preload("res://studio/design/ui.gd")
var catalog := UI.button("Все умения")
var _price := UI.label("", "item", UI.GOLD)
var _caption := UI.label("", "item", UI.GOLD)
var _normal := {}
var _hidden := []
var _zoom := 1.0
var _left := 0.0
var _split := 0.0


func setup(book, hidden: Array) -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size = Vector2(1280,720)
	_hidden = hidden
	for node in book.get_children():
		if node == self or not node is Control:
			continue
		var field := "normal_font_size" if node is RichTextLabel else "font_size"
		_normal[node] = [node.get_rect(), field, node.get_theme_font_size(field), node.visible]
	for node in [catalog, _price, _caption]:
		add_child(node)
	_caption.clip_text = true
	_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_caption.mouse_filter = MOUSE_FILTER_PASS
	_price.mouse_filter = MOUSE_FILTER_IGNORE


func set_active(on: bool) -> void:
	if visible and not on:
		for node: Control in _normal:
			var prior: Array = _normal[node]
			node.add_theme_font_size_override(prior[1], prior[2])
			node.position = prior[0].position
			node.size = prior[0].size
			node.visible = prior[3]
	visible = on


func present(book, cost: String) -> void:
	for node in _hidden:
		node.hide()
	var action: Dictionary = book._actions[book.selected]
	book._balance.text = "%s золота · %s металла" % [book._account.gold,book._account.metal]
	_caption.text = action.title
	_caption.tooltip_text = action.title
	_price.text = cost
	if action.selected:
		_price.text = "Открыто для гильдии" if action.category == "guild" else "Уже выбрано у героя"
	catalog.disabled = book._pending or not book._offer.is_empty() or book._refresh
	book._map.visible = book._offer.is_empty()
	book._mastery.tooltip_text = book._mastery.text


func _place(node: Control, x: float, y: float, w: float, h: float, font := 16) -> void:
	if font > 0:
		var points := roundi(font * _zoom)
		var rich := node is RichTextLabel
		if node is Button or node in [_price,_caption]:
			var face := node.get_theme_font("font")
			var room := w - 16
			if node is OptionButton:
				room -= node.get_theme_icon("arrow","OptionButton").get_width() + node.get_theme_constant("arrow_margin")
			while points > 16 and face.get_string_size(node.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > room:
				points -= 1
		node.add_theme_font_size_override("normal_font_size" if rich else "font_size", points)
	node.position = Vector2(_left + x,y)
	node.size = Vector2(w,h)


func arrange(book, width: float, zoom: float) -> void:
	# Система координат и центр книги сохраняются и при живом изменении окна.
	_zoom = zoom
	_left = (1280-width)/2
	var col := clampf(width * 0.4, 318, 454)
	var x := 44 + col
	var right := width - x - 20
	_split = _left+x-12
	_place(catalog,20,12,156,50)
	_place(book.heroes,188,12,width-522,50)
	_place(book._balance,width-324,12,244,50)
	_place(book._back,width-70,12,50,50)
	_place(book._badge,20,85,48,48,0)
	_place(book._role,80,78,col-60,32,18)
	_place(book._membership,80,112,col-60,30)
	for i in book._choices.size():
		_place(book._choices[i],20,148+i*58,col,50,17)
	_place(book._mastery,20,440,col,118 if not book._drill_link.visible else 62)
	_place(book._drill_link,20,510,col,48)
	_place(book._map,20,570,col,50)
	_place(_caption,x,82,right,42,22)
	_place(_price,x,126,right,36,18)
	var detail_height := 256
	if book._groups_on_map[0].visible:
		# Слева от подписи отряда есть ещё значки участников.
		var stacked := right < 598
		detail_height -= 120 if stacked else 60
		for i in 2:
			if stacked:
				_place(book._groups_on_map[i],x,322+i*60,right,50)
			else:
				var piece := (right - 10)/2
				_place(book._groups_on_map[i],x + i*(piece+10),382,piece,50)
	_place(book._detail,x,176,right,detail_height,17)
	_place(book._notice,x,444,right,98 if book._follow.visible else 172)
	_place(book._follow,x,552,right,68,0)
	_place(book._pin,20,646,col,54)
	_place(book._commit,x,646,right,54,18)
	if book._commit.visible:
		_place(book._preview,20,646,col,54,18)
	else:
		_place(book._preview,x,646,right,54,18)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),UI.DARK)
	draw_rect(Rect2(0,74,_split,558),UI.PANEL)
	draw_rect(Rect2(_split,74,size.x-_split,558),UI.FIELD)
	draw_line(Vector2(_split,74),Vector2(_split,632),UI.RULE)
	for y in [74,632]:
		draw_line(Vector2(0,y),Vector2(size.x,y),UI.BRONZE)
