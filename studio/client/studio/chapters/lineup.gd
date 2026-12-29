extends Control

# Черновик существует только до отправки или выхода. Внешняя страница
# управляет фоном, обрабатывает Esc через back() и выполняет команду.
signal closed
signal submitted(slots: Array, confirmed: bool)

const UI := preload("res://studio/design/ui.gd")
const Card := preload("lineup_card.gd")
const Nav := preload("res://studio/navigation.gd")
const FRONT := 2
const COUNT := 5

var sheet := Panel.new()
var start := UI.button("Начать бой","primary")
var cancel := UI.button("Назад","plain")
var _heading := UI.label("","title")
var _stage := UI.label("","text",UI.GOLD)
var _context := UI.label("","text",UI.MUTED)
var _formation := UI.label("","item")
var _members := UI.label("","item")
var _front := UI.label("Передний ряд","text",UI.GOLD)
var _rear := UI.label("Задний ряд","text",UI.GOLD)
var _hint := UI.label("","text",UI.MUTED)
var _solo := Card.new(Card.Kind.SOLO)
var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _review := ScrollContainer.new()
var _warning := UI.label("")
var _places: Array[Button] = []
var _cards := {}
var _heroes := {}
var _draft: Array[int] = []
var _limit := 1
var _founder := 0
var _first := false
var _farm := false
var _selected := -1
var _confirming := false
var _single := false
var _saved_scroll := 0
var _start_press := Rect2()


func _init() -> void:
	hide()
	mouse_filter = MOUSE_FILTER_STOP


func _ready() -> void:
	theme = UI.theme_for()
	add_child(sheet)
	sheet.name = "Sheet"
	var frame := UI.box(Color("0b2029"),UI.BRONZE)
	frame.corner_radius_top_left = 36
	frame.corner_radius_bottom_right = 36
	frame.corner_detail = 14
	frame.shadow_color = Color("00000080")
	frame.shadow_size = 12
	sheet.add_theme_stylebox_override("panel",frame)
	sheet.draw.connect(_decoration)
	for label in [_heading,_stage,_context,_formation,_members,_front,_rear,_hint]:
		sheet.add_child(label)
		label.mouse_filter = MOUSE_FILTER_IGNORE
	_stage.add_theme_font_size_override("font_size",18)
	_stage.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_front.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rear.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sheet.add_child(_solo)
	for i in COUNT:
		var place := Card.new(Card.Kind.PLACE)
		place.name = "Slot%d"%i
		place.pressed.connect(_pick_place.bind(i))
		sheet.add_child(place)
		_places.append(place)
	for scroll in [_scroll,_review]:
		sheet.add_child(scroll)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.get_v_scroll_bar().focus_mode = FOCUS_NONE
		scroll.add_theme_constant_override("scrollbar_h_separation",8)
	_scroll.name = "Roster"
	_scroll.follow_focus = true
	_scroll.add_child(_list)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation",7)
	_review.name = "Consequences"
	_review.add_child(_warning)
	_warning.name = "Warning"
	_warning.size_flags_horizontal = SIZE_EXPAND_FILL
	_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warning.add_theme_font_size_override("font_size",18)
	_warning.add_theme_constant_override("line_spacing",5)
	_warning.mouse_filter = MOUSE_FILTER_IGNORE
	for button in [cancel,start]:
		sheet.add_child(button)
		button.add_theme_font_size_override("font_size",18)
	cancel.name = "Back"
	start.name = "Start"
	cancel.pressed.connect(back)
	start.pressed.connect(_submit)
	resized.connect(_arrange)


func open(data: Dictionary) -> void:
	_selected = -1
	_confirming = false
	_saved_scroll = 0
	_limit = clampi(int(data.limit),1,COUNT)
	_founder = int(data.founder)
	_first = data.first
	_farm = data.farm
	_stage.text = data.title
	_heroes.clear()
	_cards.clear()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	var names := {}
	for member: Dictionary in data.heroes:
		names[member.name] = int(names.get(member.name,0))+1
	for member: Dictionary in data.heroes:
		var id := int(member.id)
		if id <= 0 or _heroes.has(id): continue
		var person := member.duplicate()
		person.warning = str(member.get("warning","")).strip_edges()
		person.busy = str(member.get("busy","")).strip_edges()
		if names[member.name] > 1: person.name = "№%d · %s"%[id,member.name]
		_heroes[id] = person
		var card := Card.new(Card.Kind.HERO)
		_list.add_child(card)
		card.name = "Hero%d"%id
		card.pressed.connect(_pick_hero.bind(id))
		_cards[id] = card
	_draft.clear()
	for i in COUNT:
		var id := int(data.slots[i]) if i < data.slots.size() else 0
		_draft.append(id if _heroes.has(id) and id not in _draft else 0)
	_single = _heroes.size() == 1 and _count() == 1
	if _single:
		var person: Dictionary = _heroes.values()[0]
		_solo.present(person,_describe(person))
	_scroll.scroll_vertical = 0
	_review.scroll_vertical = 0
	show()
	_refresh()
	if not start.disabled: start.grab_focus()
	else: cancel.grab_focus()


func dismiss() -> void:
	_start_press = Rect2()
	hide()
	_selected = -1
	_confirming = false


func back() -> void:
	if not visible: return
	if _confirming:
		_confirming = false
		_refresh()
		_scroll.scroll_vertical = _saved_scroll
		start.grab_focus()
	else:
		dismiss()
		closed.emit()


func _count() -> int:
	return COUNT-_draft.count(0)


func _blocked(person: Dictionary) -> bool:
	return not person.busy.is_empty() and person.warning.is_empty()


func _problem() -> String:
	if _first and (_founder <= 0 or _founder not in _draft): return "На новом этапе нужен основатель."
	if _count() == 0: return "Добавьте хотя бы одного героя."
	if _count() > _limit: return "Сократите отряд до %d."%_limit
	for id in _draft:
		if id and _blocked(_heroes[id]): return "Герой недоступен. Проверьте состав."
	return ""


func _consequences() -> String:
	var groups := {}
	for id in _draft:
		if id == 0: continue
		var person: Dictionary = _heroes[id]
		var warning: String = person.warning
		if warning.is_empty(): continue
		if not groups.has(warning): groups[warning] = []
		var task: String = person.busy
		groups[warning].append(person.name if task.is_empty() else "%s · %s"%[person.name,task])
	var blocks := PackedStringArray()
	for warning: String in groups:
		blocks.append("\n".join(groups[warning])+"\n"+warning)
	return "\n\n".join(blocks)


func _submit() -> void:
	if not visible or start.disabled or not _problem().is_empty(): return
	if not _confirming:
		var text := _consequences()
		if not text.is_empty():
			_saved_scroll = _scroll.scroll_vertical
			_warning.text = text
			_warning.accessibility_name = text
			_confirming = true
			_review.scroll_vertical = 0
			_refresh()
			cancel.grab_focus()
			return
	var confirmed := _confirming
	var result := _draft.duplicate()
	dismiss()
	submitted.emit(result,confirmed)


func _pick_place(index: int) -> void:
	if not visible or _confirming: return
	if _single:
		_draft.fill(0)
		_draft[index] = _solo.identity
	elif _selected == index:
		_selected = -1
	elif _selected < 0 or (_draft[_selected] == 0 and _draft[index] == 0):
		_selected = index
	else:
		var id := _draft[index]
		_draft[index] = _draft[_selected]
		_draft[_selected] = id
		_selected = -1
	_refresh()
	_places[index].grab_focus()


# Подпись и действие всегда соответствуют одной версии черновика.
func _action(id: int) -> String:
	var current := _draft.find(id)
	if current >= 0:
		if _selected >= 0 and _selected != current: return "Переставить"
		if _first and id == _founder: return ""
		return "Снять"
	if _blocked(_heroes[id]): return ""
	if _selected >= 0 and _draft[_selected] != 0:
		if _first and _draft[_selected] == _founder: return ""
		return "Заменить"
	return "Добавить" if _count() < _limit else ""


func _pick_hero(id: int) -> void:
	if not visible or _confirming or _single: return
	var current := _draft.find(id)
	match _action(id):
		"Снять": _draft[current] = 0
		"Переставить":
			_draft[current] = _draft[_selected]
			_draft[_selected] = id
		"Заменить": _draft[_selected] = id
		"Добавить": _draft[_selected if _selected >= 0 else _draft.find(0)] = id
		_: return
	_selected = -1
	_refresh()
	var card: Button = _cards[id]
	if not card.disabled: card.grab_focus()
	elif id in _draft: _places[_draft.find(id)].grab_focus()
	else: cancel.grab_focus()


func _describe(person: Dictionary) -> String:
	var text := "%s, %s, уровень %d"%[person.name,person.role,person.level]
	if not person.busy.is_empty(): text += ", "+person.busy
	return text


func _refresh() -> void:
	_start_press = Rect2()
	var multi := not _single and not _confirming
	for node in [_formation,_members,_scroll]: node.visible = multi
	for node in [_front,_rear]+_places: node.visible = not _confirming
	_solo.visible = _single and not _confirming
	_review.visible = _confirming
	_heading.text = "Подготовка к фарму" if _farm else "Подготовка к бою"
	_context.text = "Один бой в минуту до отзыва отряда." if _farm else (
			"На новом этапе нужен основатель." if _first and multi and _founder in _draft else "")
	start.text = "Начать фарм" if _farm else "Начать бой"
	cancel.text = "Назад"
	var problem := _problem()
	start.disabled = not problem.is_empty()
	_hint.text = problem
	_hint.add_theme_color_override("font_color",UI.WARN if start.disabled else UI.MUTED)
	if _confirming:
		_heading.text = "Изменятся текущие задания"
		_context.text = ""
		start.text = "Подтвердить и начать"
		cancel.text = "К составу"
	else:
		_fill_team()
		if multi and problem.is_empty():
			if _first and _limit == 1: _hint.text = "Выберите два места для перестановки."
			elif _selected >= 0: _hint.text = "Выберите другое место или героя."
			elif _count() == _limit: _hint.text = "Для замены выберите место в строю."
			else: _hint.text = "Выберите героя или два места для перестановки."
	_context.visible = not _context.text.is_empty()
	_hint.visible = not _hint.text.is_empty()
	start.accessibility_name = start.text + " · " + _stage.text
	start.accessibility_description = problem if start.disabled else _context.text
	cancel.accessibility_name = cancel.text
	_arrange()
	Nav.link([[_places[0],_places[1]],[_places[2],_places[3],_places[4]],[cancel,start]])


func _fill_team() -> void:
	_formation.text = "В строю · %d из %d"%[_count(),_limit]
	_members.text = "Герои · %d"%_heroes.size()
	for i in COUNT:
		var id := _draft[i]
		var label := ("Передний ряд, место %d"%(i+1)) if i < FRONT else "Задний ряд, место %d"%(i-1)
		label += ", " + (_describe(_heroes[id]) if id else "свободно")
		if _single: label += ", текущее место" if id else ", переместить сюда"
		elif _selected == i: label += ", выбрано"
		_places[i].present(_heroes.get(id,{}),label,"" if id else "+",_selected == i,_single)
	if _single: return
	for id: int in _cards:
		var button: Button = _cards[id]
		var person: Dictionary = _heroes[id]
		var action := _action(id)
		var description := _describe(person)
		if id in _draft: description += ", в строю"
		if not action.is_empty(): description += ", "+action.to_lower()
		elif _first and id == _founder: description += ", основатель обязателен"
		var mark: String = {"Добавить":"+","Снять":"−","Переставить":"↔","Заменить":"↔"}.get(action,"✓" if id in _draft else "")
		button.disabled = action.is_empty()
		button.mouse_default_cursor_shape = CURSOR_ARROW if button.disabled else CURSOR_POINTING_HAND
		button.present(person,description,mark,id in _draft)


func _arrange() -> void:
	if not visible or size.x < 1 or size.y < 1: return
	var compact := _single and not _confirming
	var w := floorf(minf(740 if _confirming else 706 if compact else 1024,size.x-32))
	var top := _header(w)
	var h := floorf(minf(top+434 if compact else 650,size.y-32))
	if _confirming:
		# Измеряем с переносами до размещения кнопок. Длинный текст
		# остаётся внутри прокрутки, действия всегда на одном экране.
		_warning.size.x = w-52
		h = minf(h,clampf(top+_warning.get_minimum_size().y+132,top+190,550))
	sheet.size = Vector2(w,h)
	sheet.position = ((size-sheet.size)/2).round()
	_box(cancel,26,h-76,150,52)
	_box(start,w-26-minf(310,w-214),h-76,minf(310,w-214),52)
	_box(_hint,26,h-121,w-52,36)
	if _confirming:
		_box(_review,26,top+14,w-52,h-top-114)
	elif compact:
		var field := floorf((w-74)*0.51)
		_box(_solo,26,top,w-field-74,h-top-124)
		_rows(w-26-field,top,field,h-top-124)
	else:
		var left := floorf((w-74)*0.53)
		var right := left+50
		_box(_formation,26,top,left,32)
		_box(_members,right,top,w-right-26,32)
		_box(_scroll,right,top+41,w-right-26,h-top-168)
		_rows(26,top+35,left,h-top-160)
	sheet.queue_redraw()


func _header(width: float) -> float:
	var span := width-52
	_box(_heading,26,18,span,42)
	var font := _stage.get_theme_font("font")
	var length := ceilf(font.get_string_size(_stage.text,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x)+2
	var inline := _context.visible and length+22+_context.get_minimum_size().x <= span
	_stage.size.x = length if inline else span
	var height := maxf(26,_stage.get_minimum_size().y)
	_box(_stage,26,60,_stage.size.x,height)
	if inline:
		_box(_context,26+length+22,60,span-length-22,height)
	elif _context.visible:
		_box(_context,26,60+height,span,24)
		height += 24
	return 60+height+10


func _rows(x: float, y: float, span: float, available: float) -> void:
	var height := floorf((available-70)/2)
	var width := floorf((span-20)/3)
	_box(_front,x,y,span,26)
	_box(_rear,x,y+39+height,span,26)
	for i in COUNT:
		var col := i+0.5 if i<FRONT else float(i-FRONT)
		var row := y+31 if i<FRONT else y+70+height
		_box(_places[i],roundf(x+col*(width+10)),row,width,height)


static func _box(node: Control, x: float, y: float, width: float, height: float) -> void:
	node.position = Vector2(x,y)
	node.size = Vector2(width,height)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("01090edb"))


func _decoration() -> void:
	var edge := sheet.size.x-26
	var y := sheet.size.y-88
	for x in [26.0,edge]:
		sheet.draw_circle(Vector2(x,y),2,UI.BRONZE,true,-1,true)
	sheet.draw_line(Vector2(28,y),Vector2(edge-2,y),Color("96794e66"),1,true)


func _keys() -> Array[Button]:
	var order: Array[Button] = []
	for b in _places + _cards.values() + [cancel,start]:
		if b.is_visible_in_tree() and not b.disabled: order.append(b)
	return order


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_start_press = Rect2()


func _start_mouse(event: InputEventMouseButton) -> bool:
	if event.button_index != MOUSE_BUTTON_LEFT: return false
	var rect := start.get_global_rect()
	if event.pressed:
		_start_press = Rect2()
		if event.double_click: return true
		if event.canceled or start.disabled or not rect.has_point(event.position): return false
		_start_press = rect
		start.grab_focus()
	elif _start_press.has_area():
		# Даже без промежуточного движения мыши проверяем точку отпускания.
		var valid := _start_press == rect and rect.has_point(event.position) and not event.canceled
		_start_press = Rect2()
		if valid and start.has_focus() and not start.disabled: start.pressed.emit()
	else:
		return false
	return true


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree(): return
	if event is InputEventMouseButton and _start_mouse(event):
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed or event.keycode == KEY_ESCAPE: return
	var key: Key = event.keycode
	if key not in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE,KEY_TAB,KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_HOME,KEY_END,KEY_PAGEUP,KEY_PAGEDOWN]: return
	get_viewport().set_input_as_handled()
	var owner := get_viewport().gui_get_focus_owner()
	var order := _keys()
	if key in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
		if not event.echo and owner in order: owner.pressed.emit()
		return
	if key == KEY_TAB:
		order[posmod(order.find(owner)+(-1 if event.shift_pressed else 1),order.size())].grab_focus()
		return
	if _confirming and key in [KEY_UP,KEY_DOWN,KEY_HOME,KEY_END,KEY_PAGEUP,KEY_PAGEDOWN]:
		var step := 44 if key in [KEY_UP,KEY_DOWN] else int(_review.size.y*0.85)
		if key == KEY_HOME: _review.scroll_vertical = 0
		elif key == KEY_END: _review.scroll_vertical = int(_review.get_v_scroll_bar().max_value)
		else: _review.scroll_vertical += -step if key in [KEY_UP,KEY_PAGEUP] else step
		return
	if _scroll.visible and key in [KEY_HOME,KEY_END,KEY_PAGEUP,KEY_PAGEDOWN]:
		var roster := _cards.values()
		var edge: Button = null if roster.is_empty() else roster[0 if key == KEY_HOME else -1]
		if key in [KEY_HOME,KEY_END] and edge and not edge.disabled:
			edge.grab_focus()
			return
		# При заполненном составе список может целиком состоять из
		# недоступных действий. Причины всё равно можно прочитать.
		cancel.grab_focus()
		if key == KEY_HOME: _scroll.scroll_vertical = 0
		elif key == KEY_END: _scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)
		else: _scroll.scroll_vertical += int(_scroll.size.y*0.85)*(-1 if key == KEY_PAGEUP else 1)
		return
	var people := order.filter(func(b): return b in _cards.values())
	if not people.is_empty():
		var index := people.find(owner)
		if key == KEY_RIGHT and _places.find(owner) in [1,4]: index = 0
		elif index >= 0:
			match key:
				KEY_LEFT:
					_places[_selected if _selected >= 0 else 1].grab_focus()
					return
				KEY_UP: index -= 1
				KEY_DOWN: index += 1
			if index < 0 or index >= people.size():
				cancel.grab_focus()
				return
		if index >= 0:
			people[index].grab_focus()
			return
	Nav.move(owner,key)
