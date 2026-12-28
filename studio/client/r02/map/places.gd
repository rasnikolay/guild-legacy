extends ColorRect

signal picked(index: int)
signal dismissed()

const Interface := preload("res://r02/insignia/interface.gd")
const Navigator := preload("res://r02/map/navigator.gd")
var terrain := preload("res://r02/insignia/terrain.gd").new()
var back := Button.new()
var choose := Button.new()
var _steps: Array[Button] = []
var _pins: Array[Button] = []
var _routes: Array
var _edges: Array
var _places: Array
var _indices: Array[int]
var _selected := 0
var _heading := Label.new()
var _facts := RichTextLabel.new()
var _caption := Label.new()
var _seats: Array[Label] = []


func _ready() -> void:
	color = Color("0b1c25")
	size = Vector2(1280,720)
	_put(terrain, Rect2(40,86,792,340))
	_put(back, Rect2(40,24,48,44))
	back.tooltip_text = "К выбору похода · Esc"
	Interface.button(back,"back")
	back.pressed.connect(cancel)
	_put(_heading,Rect2(112,20,772,52))
	Interface.label(_heading,"title")
	_heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_heading.clip_text = true
	_heading.mouse_filter = MOUSE_FILTER_PASS
	_put(_caption,Rect2(884,20,356,52))
	Interface.label(_caption,"note")
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_caption.text = "Стрелки · выбор      Tab · разделы"
	for level in [1,2]:
		var button := Button.new()
		_put(button, Rect2(856,86 + 56*(level-1),384,48))
		Interface.button(button,"secondary")
		button.clip_text = true
		button.pressed.connect(_cycle.bind(level))
		_steps.append(button)
	_put(_facts, Rect2(858,202,382,224))
	_facts.add_theme_font_size_override("normal_font_size",18)
	_facts.add_theme_constant_override("line_separation",4)
	for i in 5:
		var seat := Label.new()
		_put(seat, Rect2(40 + 242*i,447,232,70))
		Interface.label(seat,"body")
		seat.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		seat.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		seat.clip_text = true
		seat.mouse_filter = MOUSE_FILTER_PASS
		var plate := StyleBoxFlat.new()
		plate.bg_color = Color("19323d")
		seat.add_theme_stylebox_override("normal",plate)
		_seats.append(seat)
	_put(choose,Rect2(856,572,384,58))
	Interface.button(choose,"primary")
	choose.text = "Выбрать путь"
	choose.pressed.connect(_accept)
	var hint := Label.new()
	_put(hint,Rect2(40,572,792,58))
	Interface.label(hint,"body")
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.text = "Состав сохранится. Для начала похода понадобится отдельная команда."
	hide()


func _put(node: Control, area: Rect2) -> void:
	add_child(node)
	node.position = area.position
	node.size = area.size


func open(routes: Array, current: int, edges: Array, seats: Array) -> void:
	clear()
	_indices = Navigator.options(routes,current,0)
	if _indices.is_empty():
		return
	_routes = routes
	_edges = edges
	_selected = current if current in _indices else _indices[0]
	for i in seats.size():
		_seats[i].text = seats[i].text
		_seats[i].tooltip_text = seats[i].text
	for i in _indices.size():
		var row: Dictionary = routes[_indices[i]]
		_places.append(row)
		var pin := Button.new()
		terrain.add_child(pin)
		pin.size = Vector2(80,80)
		pin.flat = true
		for style in ["normal","hover","pressed"]:
			pin.add_theme_stylebox_override(style,StyleBoxEmpty.new())
		var ring := StyleBoxFlat.new()
		ring.draw_center = false
		ring.border_color = Color("fff3b1")
		ring.set_border_width_all(3)
		ring.set_corner_radius_all(40)
		pin.add_theme_stylebox_override("focus",ring)
		pin.tooltip_text = row.location
		pin.accessibility_name = row.location
		pin.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		pin.pressed.connect(_pick.bind(i))
		_pins.append(pin)
	show()
	_update()
	_current_pin().grab_focus()


func _place() -> int:
	for i in _places.size():
		if _places[i].location_id == _routes[_selected].location_id:
			return i
	return 0


func _current_pin() -> Button:
	return _pins[_place()]


static func facts(route: Dictionary) -> String:
	var lines := PackedStringArray()
	var pay: Variant = route.get("payout")
	if pay is Dictionary:
		lines.append("За победу · %d золота, по %d опыта" % [pay.gold,pay.xp])
		if pay.get("missing_after") is Dictionary:
			var left: Dictionary = pay.missing_after
			lines.append("До цели останется · %d золота, %d металла" % [left.gold,left.metal] if left.gold or left.metal else "На цель хватит после победы")
	elif not str(route.get("reward","")).is_empty():
		lines.append(route.reward)
	if not str(route.get("danger","")).is_empty():
		lines.append(route.danger)
	var record := "Побед · " + str(route.get("wins","0"))
	if not str(route.get("best","")).is_empty():
		record += "     Рекорд · " + route.best
	lines.append(record)
	if route.key.is_empty():
		lines.append("Отправка недоступна")
	elif not str(route.get("repeat_reason","")).is_empty():
		lines.append("Повтор · " + route.repeat_reason)
	return "\n".join(lines)


func _update() -> void:
	var route: Dictionary = _routes[_selected]
	_heading.text = "Все пути   /   " + route.location
	_heading.tooltip_text = _heading.text
	terrain.present(_places,_place(),_edges)
	for i in _pins.size():
		_pins[i].position = terrain.point(i) - Vector2(40,40)
	for i in 2:
		var button := _steps[i]
		button.disabled = Navigator.options(_routes,_selected,i+1).size() < 2
		var title: String = route.title if i == 0 else Navigator.condition(route)
		button.text = title if button.disabled else "‹    %s    ›" % title
		button.tooltip_text = title
	_facts.clear()
	_facts.add_text(facts(route))
	_facts.scroll_to_line(0)


func _pick(index: int) -> void:
	if index == _place():
		_next(0)
	else:
		_selected = _indices[index]
		_update()
		_current_pin().grab_focus()


func _cycle(level: int, step := 1) -> void:
	var options := Navigator.options(_routes,_selected,level)
	_selected = options[posmod(options.find(_selected) + step,options.size())]
	_update()


func _next(level: int) -> void:
	for i in range(level,2):
		if not _steps[i].disabled:
			_steps[i].grab_focus()
			return
	_accept()


func _accept() -> void:
	var index := _selected
	clear()
	picked.emit(index)


func cancel() -> void:
	clear()
	dismissed.emit()


func clear() -> void:
	hide()
	terrain.present([],-1,[])
	for pin in _pins:
		terrain.remove_child(pin)
		pin.queue_free()
	_pins.clear()
	_places = []
	_routes = []
	_edges = []


func handle(event: InputEventKey) -> void:
	if not event.pressed:
		return
	var owner := get_viewport().gui_get_focus_owner()
	var step := -1 if event.keycode in [KEY_LEFT,KEY_UP,KEY_PAGEUP] else 1
	match event.keycode:
		KEY_ESCAPE:
			if not event.echo:
				cancel()
		KEY_TAB:
			var order := [_current_pin()]
			for button in _steps:
				if not button.disabled:
					order.append(button)
			order.append_array([choose,back])
			order[posmod(order.find(owner) + (-1 if event.shift_pressed else 1),order.size())].grab_focus()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if event.echo:
				return
			if owner == back:
				cancel()
			elif owner == choose:
				_accept()
			else:
				_next(_steps.find(owner) + 1)
		KEY_PAGEUP, KEY_PAGEDOWN:
			_facts.get_v_scroll_bar().value += step * 180
		KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT:
			if owner in _steps:
				_cycle(_steps.find(owner)+1,step)
			elif owner in _pins:
				var origin := terrain.point(_place())
				var best := INF
				var next := -1
				for i in _pins.size():
					var delta := terrain.point(i) - origin
					var along := delta.x if event.keycode in [KEY_LEFT,KEY_RIGHT] else delta.y
					if along * step > 0 and delta.length_squared() < best:
						next = i
						best = delta.length_squared()
				if next >= 0:
					_pick(next)
			else:
				_current_pin().grab_focus()
