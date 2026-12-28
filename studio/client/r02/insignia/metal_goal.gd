extends Control

# Вставка в панель свойств. Цель остаётся исходной вещью, даже когда
# в списке выделена одна из вещей, предложенных к разбору.
const Art := preload("res://r02/gear/art.gd")
const Interface := preload("res://r02/insignia/interface.gd")
const Wearer := preload("res://r02/insignia/wearer.gd")
var _wearer := Wearer.new()
var _title := Label.new()
var _owner := Label.new()
var _stock := Label.new()
var _forecast := Label.new()
var _item := {}
var _cost := 0
var _have := 0


func _init() -> void:
	size = Vector2(378,146)
	clip_contents = true
	mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_wearer)
	_caption(_title, Rect2(216,4,162,28), Art.GOLD)
	_caption(_owner, Rect2(216,32,162,30), Interface.IVORY)
	_caption(_stock, Rect2(148,68,230,30), Interface.IVORY)
	_caption(_forecast, Rect2(148,110,230,30), Art.GOLD)
	hide()


func _caption(label: Label, box: Rect2, tint: Color) -> void:
	Interface.label(label,"body")
	label.add_theme_color_override("font_color",tint)
	label.position = box.position
	label.size = box.size
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(label)


func present(item: Dictionary, account: Dictionary, have: int, cost: int, preview: int = -1) -> void:
	hide()
	_item = {}
	_have = 0
	_cost = 0
	_wearer.present({},"")
	accessibility_name = ""
	for label: Label in [_title,_owner,_stock,_forecast]:
		label.text = ""
	var id: Variant = item.get("id")
	var slot: Variant = item.get("slot")
	if not id is String or not id.is_valid_int() or int(id) <= 0 or have < 0 or cost <= 0:
		return
	if not (slot is int or slot is float) or not (slot >= 0 and slot <= 3) or slot != int(slot):
		return
	var owner: Variant = item.get("owner_id")
	if owner is String and owner.is_valid_int() and int(owner) > 0:
		_wearer.present(account,owner)
		_owner.text = "Герой №" + owner
	elif owner == "":
		_owner.text = "На складе"
	for label: Label in [_title,_owner]:
		label.position.x = 216 if _wearer.visible else 148
		label.size.x = size.x - label.position.x
	_item = item.duplicate(true)
	_have = have
	_cost = cost
	_title.text = "Заточка №" + id
	_stock.text = "Металл  %d / %d" % [have,cost]
	_forecast.text = "Прогноз разбора  +%d" % preview if preview >= 0 else ""
	accessibility_name = " · ".join([_title.text,str(item.get("name","")),_owner.text,
			_wearer.accessibility_name,_stock.text,_forecast.text])
	show()
	queue_redraw()


func _draw() -> void:
	if _item.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO,size),Color("10202b"))
	var art := Art.new(self)
	if _wearer.visible:
		art.icon(Vector2(179,34),int(_item.slot),_item,28)
	else:
		art.icon(Vector2(68,73),int(_item.slot),_item,53)
	draw_set_transform(Vector2.ZERO)
	draw_line(Vector2(142,10),Vector2(142,136),Art.BRASS,1.5,true)
	draw_line(Vector2(148,104),Vector2(372,104),Art.SLATE,1.5,true)
	# Заполняет гнёзда только казна. Прогноз живёт под разделителем.
	var width := _stock.get_theme_font("font").get_string_size(_stock.text,
			HORIZONTAL_ALIGNMENT_LEFT,-1,_stock.get_theme_font_size("font_size")).x
	var available := 372.0 - _stock.position.x - width - 8.0
	if available < 20.0:
		return
	var pitch := minf(30.0,available / _cost)
	if pitch < 16.0:
		draw_texture_rect(Art.material("metal"),Rect2(352,73,20,20),false)
		return
	for i in _cost:
		var center := Vector2(372 - pitch * (_cost - i - 0.5),83)
		var radius := pitch * 0.44
		var socket := PackedVector2Array()
		for j in 6:
			socket.append(center + Vector2.from_angle(j * TAU / 6 - PI / 2) * radius)
		draw_colored_polygon(socket,Art.INK)
		socket.append(socket[0])
		draw_polyline(socket,Art.STEEL,1.5,true)
		if i < _have:
			draw_texture_rect(Art.material("metal"),Rect2(center - Vector2.ONE * radius,
					Vector2.ONE * radius * 2),false)
