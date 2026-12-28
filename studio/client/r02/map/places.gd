extends ColorRect

signal picked(index: int)
signal dismissed()
signal edit_requested(pair: Vector2i)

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
var _objective := Label.new()
var _facts := RichTextLabel.new()
var _caption := Label.new()
var _hint := Label.new()
const Briefing := preload("res://studio/briefing.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
var edit := Button.new()
var _portraits: Array[Portrait] = []
var _names: Array[Label] = []
var _history: Array[HBoxContainer] = []
var _empty := Label.new()
var _outcomes: Array[Label] = []
var _participants: Array[Dictionary] = []
var _per_level := 0

const GOLD := Color("ffdb8d")
const GREEN := Color("a8e7cb")
const COPPER := Color("ffc29a")


func _draw() -> void:
	# Общая рама листа и полей, координаты те же, что у кнопок на карте.
	draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(1280,0),Vector2(1280,720),Vector2(0,720)]),
		PackedColorArray([Color("223942"),Color("10222f"),Color("08151f"),Color("122832")]))
	draw_rect(Rect2(28,74,816,424),Color("0a1822"))
	draw_rect(Rect2(28,74,816,424),Color("8b8767"),false,1)
	draw_rect(Rect2(856,195,384,303),Color("07141edc"))
	for x in [28,844]:
		for y in [74,498]:
			var at := Vector2(x,y)
			var dx := 1 if x == 28 else -1
			var dy := 1 if y == 74 else -1
			draw_polyline(PackedVector2Array([at+Vector2(32*dx,0),at,at+Vector2(0,32*dy)]),GOLD,2,true)
			draw_circle(at+Vector2(6*dx,6*dy),2,GOLD)
	var divider := 618 if _outcomes.any(func(line): return line.visible) else 598
	draw_line(Vector2(40,divider),Vector2(1240,divider),Color("657672"))
	draw_line(Vector2(40,divider),Vector2(212,divider),GOLD,2)



func _ready() -> void:
	color = Color("0b1c25")
	size = Vector2(1280,720)
	_put(terrain, Rect2(40,86,792,400))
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
	_put(_objective, Rect2(856, 82, 384, 56))
	Interface.label(_objective, "body")
	_objective.add_theme_color_override("font_color", GOLD)
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_objective.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_objective.clip_text = true
	_objective.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_objective.mouse_filter = MOUSE_FILTER_PASS
	_objective.hide()
	_put(_facts, Rect2(870,205,356,282))
	_facts.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_facts.tooltip_text = "Page Up / Page Down · прокрутить сведения"
	_facts.add_theme_font_size_override("normal_font_size",18)
	_facts.add_theme_constant_override("line_separation",4)
	for i in 3:
		var picture := Portrait.new(true)
		picture.position = Vector2(40+264*i,508)
		picture.scale = Vector2.ONE * 0.275
		add_child(picture)
		_portraits.append(picture)
		var title := Label.new()
		_put(title, Rect2(144+264*i,508,156,80))
		Interface.label(title,"body")
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.mouse_filter = MOUSE_FILTER_PASS
		_names.append(title)
		var strip := HBoxContainer.new()
		_put(strip, Rect2(title.position.x, 562, 156, 26))
		var caption := Label.new()
		Interface.label(caption, "note")
		caption.text = "Применял"
		caption.mouse_filter = MOUSE_FILTER_IGNORE
		strip.add_child(caption)
		for move in ["sweep", "brace_hit"]:
			var icon := TextureRect.new()
			icon.name = move
			icon.custom_minimum_size = Vector2(26, 26)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.texture = Marks.texture(move)
			icon.mouse_filter = MOUSE_FILTER_IGNORE
			strip.add_child(icon)
		strip.hide()
		_history.append(strip)
		var outcome := Label.new()
		_put(outcome, Rect2(40 + 264*i, 590, 256, 26))
		Interface.label(outcome, "note")
		outcome.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		outcome.clip_text = true
		outcome.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		outcome.mouse_filter = MOUSE_FILTER_PASS
		outcome.hide()
		_outcomes.append(outcome)
	_put(_empty, Rect2(40,508,792,80))
	Interface.label(_empty,"body")
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(edit,Rect2(856,522,384,52))
	Interface.button(edit,"secondary")
	edit.text = "Изменить строй"
	edit.pressed.connect(_edit)
	_put(choose,Rect2(856,622,384,58))
	Interface.button(choose,"primary")
	choose.text = "Выбрать путь"
	choose.pressed.connect(_accept)
	_put(_hint,Rect2(40,622,792,58))
	Interface.label(_hint,"body")
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hide()


func _put(node: Control, area: Rect2) -> void:
	add_child(node)
	node.position = area.position
	node.size = area.size


func open(routes: Array, current: int, edges: Array, members: Array, home: Dictionary = {}, editable := false) -> void:
	clear()
	_indices = Navigator.options(routes,current,0)
	if _indices.is_empty():
		return
	_routes = routes
	_edges = edges
	_selected = current if current in _indices else _indices[0]
	edit.visible = editable
	_empty.visible = members.is_empty()
	_empty.text = "В строю пока нет героев. Выберите отряд перед отправкой." if editable else "Состав пока неизвестен"
	var story := Briefing.yard_story(home.get("briefing"))
	_per_level = _positive_number(home.get("xp_per_level"))
	for i in _portraits.size():
		var id: String = members[i] if i < members.size() else ""
		_portraits[i].present(home,id)
		var label := _names[i]
		label.visible = not id.is_empty()
		label.position.x = 40 + 264*i + (104 if _portraits[i].visible else 0)
		label.text = "№" + id
		_participants.append({})
		for person in home.get("heroes",[]):
			if person.id == id:
				label.text = Portrait.display_name(person,home.heroes)
				if _portraits[i].visible and members.count(id) == 1:
					_participants[i] = person
				if person.get("role") is Dictionary:
					label.text += "\n" + person.role.title
				break
		var strip := _history[i]
		strip.hide()
		label.size.y = 80
		label.tooltip_text = label.text
		if _portraits[i].visible:
			var moves := Briefing.used_moves(story, id)
			if not moves.is_empty():
				label.size.y = 54
				for move in ["sweep", "brace_hit"]:
					strip.get_node(move).visible = moves.has(move)
				label.tooltip_text += "\nУже применял, включая резерв · " + ", ".join(moves.values())
				strip.tooltip_text = label.tooltip_text
				strip.accessibility_name = label.tooltip_text
				strip.show()
	_hint.text = "Выбор пути сохранит строй. Отправка — отдельным действием."
	if _history.any(func(strip): return strip.visible):
		_hint.text += "\nЗнаки показывают применённые ранее приёмы, включая резерв."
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


func _line(text: String, tint: Color) -> void:
	if text.is_empty():
		return
	_facts.push_color(tint)
	_facts.add_text(text + "\n")
	_facts.pop()


# JSON передаёт целые значения также в виде float. Неполные сведения пропускаем.
static func _positive_number(value: Variant) -> int:
	if value is int and value > 0:
		return value
	if value is float and value > 0 and value <= 9007199254740991 and floorf(value) == value:
		return int(value)
	return 0


func _show_outcomes(route: Dictionary) -> void:
	var payout: Variant = route.get("payout")
	var xp := _positive_number(payout.get("xp")) if payout is Dictionary else 0
	for i in _outcomes.size():
		var line := _outcomes[i]
		line.hide()
		line.text = ""
		line.tooltip_text = ""
		line.accessibility_name = ""
		if xp == 0:
			continue
		var hero := _participants[i]
		if hero.has("xp_capacity") and xp > _positive_number(hero.xp_capacity):
			continue
		var needed := _positive_number(hero.get("xp_to_next"))
		if needed == 0 or needed > _per_level:
			continue
		if not hero.get("level") is String or not hero.level.is_valid_int():
			continue
		var level := int(hero.level)
		if level < 1:
			continue
		var detail: String
		var compact: String
		if xp < needed:
			compact = "Победа · до уровня %d опыта" % (needed - xp)
			line.text = "При победе · до ур. %d — %d опыта" % [level + 1, needed - xp]
			line.add_theme_color_override("font_color", Interface.IVORY)
			detail = "До следующего уровня останется %d опыта." % (needed - xp)
		else:
			@warning_ignore("integer_division")
			var reached := level + 1 + (xp - needed) / _per_level
			compact = "При победе · +%d ур." % (reached - level)
			line.text = "При победе · ур. %d → %d" % [level, reached]
			line.add_theme_color_override("font_color", GREEN)
			detail = "Уровень %d → %d." % [level, reached]
		var font := line.get_theme_font("font")
		if font.get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, line.get_theme_font_size("font_size")).x > line.size.x:
			line.text = compact
		line.tooltip_text = "№%s %s · при победе +%d опыта. %s" % [hero.id, hero.name, xp, detail]
		line.accessibility_name = line.tooltip_text
		line.show()
	queue_redraw()


func _show_facts(route: Dictionary) -> void:
	_facts.clear()
	var pay: Variant = route.get("payout")
	if pay is Dictionary:
		if pay.get("gold") != null:
			_line("За победу · %d золота" % pay.gold, GOLD)
		if _positive_number(pay.get("xp")) > 0:
			_line("Каждому герою · %d опыта" % pay.xp, Interface.IVORY)
		if int(pay.get("metal",0)) > 0:
			_line("Гильдии за первую победу · %d металла" % pay.metal, GOLD)
		if pay.get("missing_after") is Dictionary:
			var left: Dictionary = pay.missing_after
			if left.gold or left.metal:
				_line("До цели после победы · %d золота, %d металла" % [left.gold,left.metal], GREEN)
			else:
				_line("На цель хватит после победы", GREEN)
	else:
		_line(route.get("reward",""), GOLD)
	if not _objective.visible:
		_line(route.get("goal",""), Interface.IVORY)
	_line(route.get("danger",""), Interface.IVORY)
	var record := "Побед · " + str(route.get("wins","0"))
	if not str(route.get("best","")).is_empty():
		record += "     Рекорд · " + route.best
	_line(record, Interface.MUTED)
	if route.key.is_empty():
		_line("Отправка недоступна", COPPER)
	elif not str(route.get("repeat_reason","")).is_empty():
		_line("Повтор · " + route.repeat_reason, COPPER)
	_facts.scroll_to_line(0)


func _update() -> void:
	var route: Dictionary = _routes[_selected]
	_heading.text = "Все пути   /   " + route.location
	_heading.tooltip_text = _heading.text
	terrain.present(_places,_place(),_edges,route)
	for i in _pins.size():
		_pins[i].position = terrain.point(i) - Vector2(40,40)
	for i in 2:
		var button := _steps[i]
		button.disabled = Navigator.options(_routes,_selected,i+1).size() < 2
		var title: String = route.title if i == 0 else Navigator.condition(route)
		button.text = title if button.disabled else "‹    %s    ›" % title
		button.tooltip_text = title
		button.add_theme_color_override("font_disabled_color", Interface.IVORY if i == 0 else Interface.MUTED)
	_objective.text = route.get("goal", "")
	_objective.tooltip_text = _objective.text
	_objective.visible = _places.size() == 1 and _steps[0].disabled and not _objective.text.is_empty()
	_steps[0].visible = not _objective.visible
	_show_facts(route)
	_show_outcomes(route)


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


func _edit() -> void:
	if not edit.is_visible_in_tree() or edit.disabled:
		return
	var pair := Navigator.pair(_routes[_selected])
	clear()
	edit_requested.emit(pair)


func _accept() -> void:
	var index := _selected
	clear()
	picked.emit(index)


func cancel() -> void:
	clear()
	dismissed.emit()


func clear() -> void:
	hide()
	_participants.clear()
	_per_level = 0
	for line in _outcomes:
		line.hide()
		line.text = ""
		line.tooltip_text = ""
		line.accessibility_name = ""
	_objective.hide()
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
			if edit.visible:
				order.append(edit)
			order.append_array([choose,back])
			order[posmod(order.find(owner) + (-1 if event.shift_pressed else 1),order.size())].grab_focus()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if event.echo:
				return
			if owner == back:
				cancel()
			elif owner == edit:
				_edit()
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
				elif event.keycode == KEY_DOWN:
					(edit if edit.visible else choose).grab_focus()
			elif owner == edit and event.keycode == KEY_DOWN:
				choose.grab_focus()
			elif owner == choose and event.keycode == KEY_UP and edit.visible:
				edit.grab_focus()
			else:
				_current_pin().grab_focus()
