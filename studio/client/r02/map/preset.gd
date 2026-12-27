extends ColorRect

signal requested(command: Dictionary)
signal closed()

const Navigator := preload("res://r02/map/navigator.gd")
const PLACES := ["Передний 1", "Передний 2", "Задний 1", "Задний 2", "Задний 3"]
const CHOICES := ["current", "first", "second"]

var _title := Label.new()
var _body := RichTextLabel.new()
var _notice := Label.new()
var _menus: Array[OptionButton] = []
var _names: Array[Label] = []
var _goal := OptionButton.new()
var _background := CheckBox.new()
var _save: Button
var _current: Button
var _apply: Button
var _back: Button
var _edit: Button
var _pending := false
var _review := {}
var _route := {}
var _slots := []
var _target := {}
var _replacing := false
var _people := []
var _editing := false
var _goal_keys := []


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	color = Color("#101e26")
	_place(_title, Rect2(40, 20, 916, 54))
	_title.add_theme_font_size_override("font_size", 25)
	_title.add_theme_color_override("font_color", Color("#ffda99"))
	_title.clip_text = true
	_back = _button("К карте   Esc", Rect2(988, 22, 252, 50), leave)
	for i in 3:
		var name_label := Label.new()
		name_label.clip_text = true
		_place(name_label, Rect2(40 + i * 404, 88, 392, 34))
		_names.append(name_label)
		var menu := _option(Rect2(40 + i * 404, 128, 392, 48))
		menu.item_selected.connect(_describe)
		_menus.append(menu)
	_goal = _option(Rect2(40, 194, 1200, 48))
	_goal.item_selected.connect(_describe)
	_place(_body, Rect2(40, 260, 1200, 250))
	_body.add_theme_font_size_override("normal_font_size", 18)
	_body.focus_mode = FOCUS_ALL
	_place(_notice, Rect2(40, 525, 1200, 78))
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.add_theme_color_override("font_color", Color("#ffda99"))
	_place(_background, Rect2(40, 628, 236, 54))
	_background.text = "В фон ×2"
	_save = _button("Запомнить связку", Rect2(804, 624, 436, 58), _remember)
	_edit = _button("Изменить…", Rect2(288, 624, 232, 58), _edit_saved)
	_current = _button("Идти в текущем", Rect2(536, 624, 302, 58), _depart.bind(true))
	_apply = _button("Применить и отправить", Rect2(854, 624, 386, 58), _depart.bind(false))


func _place(node: Control, rect: Rect2) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size
	node.add_theme_font_size_override("font_size", 18)


func _button(caption: String, rect: Rect2, callback: Callable) -> Button:
	var button := Button.new()
	_place(button, rect)
	button.text = caption
	button.pressed.connect(callback)
	return button


func _option(rect: Rect2) -> OptionButton:
	var menu := OptionButton.new()
	menu.fit_to_longest_item = false
	menu.clip_text = true
	_place(menu, rect)
	return menu


func open(route: Dictionary, company: Dictionary, slots: Array, goal_key: String, target: Dictionary, review: Dictionary, message: String, replacing: bool) -> void:
	_replacing = replacing
	_review = review
	_route = route
	_slots = slots.duplicate()
	_target = target
	_people = []
	_pending = false
	_background.button_pressed = false
	for id in _slots:
		for hero in company.heroes:
			if id == hero.id:
				_people.append(hero)
	_goal.clear()
	_goal_keys = []
	if review.get("goal_missing", false) or (review.get("has_goal", false) and goal_key.is_empty()):
		_add_goal("Прежняя цель недоступна · выберите замену или снимите цель", "")
	_add_goal("Без цели · снять защиту для новой отправки", route.key)
	for item in route.loot:
		if item.goal_key.is_empty():
			continue
		_add_goal("Цель · %s · %s · %s" % [item.name, item.stat, item.chance], item.goal_key)
	if not goal_key.is_empty() and goal_key in _goal_keys:
		_goal.select(_goal_keys.find(goal_key))
	for i in _menus.size():
		var menu := _menus[i]
		menu.clear()
		if i >= _people.size():
			_names[i].text = ""
			continue
		var hero: Dictionary = _people[i]
		_names[i].text = PLACES[_slots.find(hero.id)] + " · " + hero.name
		_names[i].tooltip_text = _names[i].text
		menu.add_item("Текущее снаряжение")
		for j in hero.sets.size():
			menu.add_item("%d · %s" % [j + 1, hero.sets[j].name])
		for choice in review.get("choices", []):
			if choice.hero_id == hero.id and choice.choice in CHOICES:
				menu.select(CHOICES.find(choice.choice))
	show()
	if review.is_empty():
		_edit_saved()
	else:
		_mode(false)
		var lines := PackedStringArray(["Наблюдать ×%d или отправить в фон ×2" % int(route.start_speed)])
		if review.has_goal and review.percent != null:
			lines.append("Шанс за победу · %s%%" % review.percent)
		if not target.is_empty():
			lines.append("Цель набора %d · герой №%s" % [int(target.preset) + 1, target.hero_id])
		for member in review.members:
			lines.append("%s · %s · %s" % [PLACES[_slots.find(member.hero_id)], member.name, member.set_name])
			lines.append("Сейчас · " + member.before)
			if member.changed:
				lines.append("Станет · " + member.after)
			elif not member.after.is_empty():
				lines.append("Без изменений")
			lines.append("")
		lines.append("Одна вылазка. Повтор и продолжение при закрытии выбираются отдельно на карте.")
		if not review.repeat_reason.is_empty():
			lines.append("Повтор · " + review.repeat_reason)
		_body.text = "\n".join(lines)
		_body.scroll_to_line(0)
		_apply.disabled = review.apply_key.is_empty()
		_current.disabled = review.current_key.is_empty()
		_notice.text = message if not message.is_empty() else "Сверьте состав перед отправкой. Настройки повторов не переносятся."
		for reason in [review.reason, review.current_reason]:
			if not reason.is_empty() and not _notice.text.contains(reason):
				_notice.text += "  " + reason
		if review.goal_missing:
			_notice.text += "  В «Изменить» выберите другую цель или «Без цели»."
		_notice.tooltip_text = _notice.text
		_back.grab_focus()


func _add_goal(caption: String, key: String) -> void:
	_goal.add_item(caption)
	_goal_keys.append(key)


func _mode(editing: bool) -> void:
	_editing = editing
	_title.text = "%s · %s · %s" % ["Запомнить" if editing else "Связка", _route.title, Navigator.condition(_route)]
	_title.tooltip_text = _title.text
	_back.disabled = false
	_edit.visible = not editing
	_edit.disabled = false
	_current.visible = not editing
	_apply.visible = not editing
	_background.visible = not editing
	_background.disabled = false
	_save.visible = editing
	for i in _menus.size():
		_names[i].visible = editing and i < _people.size()
		_menus[i].visible = _names[i].visible
		_menus[i].disabled = false
	_goal.disabled = not editing
	_goal.position.y = 194 if editing else 90
	_body.position.y = 260 if editing else 158
	_body.size.y = 250 if editing else 352


func _edit_saved() -> void:
	_mode(true)
	_describe(0)
	_save.text = "Заменить сохранённую связку" if _replacing else "Запомнить связку"
	_goal.grab_focus()


func _describe(_index: int) -> void:
	var lines := PackedStringArray()
	for i in _people.size():
		var hero: Dictionary = _people[i]
		var selected := _menus[i].selected
		var gear: Dictionary = hero if selected == 0 else hero.sets[selected - 1]
		lines.append("%s · %s" % [hero.name, " · ".join(gear.items)])
		for field in ["skills", "specialization", "reason"]:
			if not str(gear.get(field, "")).is_empty():
				lines.append(gear[field])
		lines.append("")
	_body.text = "\n".join(lines)
	_body.scroll_to_line(0)
	_save.disabled = _people.is_empty() or _goal.selected < 0 or _goal_keys[_goal.selected].is_empty()
	_notice.text = "Запоминаются места, выбранные наборы и цель. Темп, повтор и разрешение на перерыв выбираются при отправке."
	if not _target.is_empty() and _goal_keys[_goal.selected] != _route.key:
		_notice.text += "  Цель для героя №%s, набор %d." % [_target.hero_id, int(_target.preset) + 1]
	_notice.tooltip_text = _notice.text


func _remember() -> void:
	if _pending or _save.disabled:
		return
	var choices := []
	for i in _people.size():
		choices.append({"hero_id":_people[i].id, "choice":CHOICES[_menus[i].selected]})
	var key: String = _goal_keys[_goal.selected]
	var data := {"key":key, "slots":_slots.duplicate(), "choices":choices}
	if not _target.is_empty() and key != _route.key:
		data.target = {"hero_id":_target.hero_id, "preset":int(_target.preset), "stop":_target.stop}
	_send({"op":"preset_save", "input":data})


func _depart(current: bool) -> void:
	if _pending or _editing:
		return
	var key: String = _review.current_key if current else _review.apply_key
	if not key.is_empty():
		_send({"op":"preset_depart", "key":key, "background":_background.button_pressed})


func _send(command: Dictionary) -> void:
	_pending = true
	for button in [_save, _edit, _current, _apply, _back, _goal, _background] + _menus:
		button.disabled = true
	requested.emit(command)


func show_error(message: String) -> void:
	_pending = false
	_mode(_editing)
	if _editing:
		_describe(0)
	else:
		_apply.disabled = true
		_current.disabled = true
	_notice.text = message
	_notice.tooltip_text = message
	_back.grab_focus()


func leave() -> void:
	if _pending or _goal.get_popup().visible:
		return
	for menu in _menus:
		if menu.get_popup().visible:
			return
	hide()
	closed.emit()
