extends Control

signal requested(request: Dictionary)
signal closed()
signal compare(hero_id: String)
signal cycles_requested()
signal formation_drawn()

var _intents := []
var _threat_slot := -1
var _plain_caption := ""
var cycles_key := ""
var teams := preload("res://r02/map/teams.gd").new()
var _trial: Button
var _split: Button
var _trial_route := {}
var _alternatives: Array = []
var _trial_reason := ""
var _first := []
var _cycles: Button
var _heading: Label
var _history := false
var _opening := ""
var _compare: Button
var compare_enabled := false
var quick_return := false

const Sweep := preload("res://r02/insignia/sweep_preview.gd")
const Amount := preload("res://r02/insignia/goal_strip.gd")
const Card := preload("res://r02/map/party_card.gd")
const Interface := preload("res://r02/insignia/interface.gd")
const Navigation := preload("res://studio/navigation.gd")
const PLACES := ["Передний 1", "Передний 2", "Задний 1", "Задний 2", "Задний 3"]
const GOLD := Color("#ffda99")

var slots: Array = []
var retry_problem := ""
var _accept_team: Button
var _all_free: Button
var _solo: Button
var _stale := false
var _people: Array = []
var _occupied := []
var _ids: Array = []
var _chosen := ""
var _locked := false
var _limit := 3
var _pending := false
var _offer := {}
var _save_key := ""
var _set_preview := false
var _incoming := ""
var _result := ""
var _on_success := ""
var _body := Control.new()
var _tabs: Array[Button] = []
var _cards: Array[Card] = []
var _snapshot := {}
var _loadout := Control.new()
var _formation := Control.new()
var _gear: Button
var _places: Array[Button] = []
var _home: Button
var _join: Button
var _back: Button
var _hint: Label
var _status: Label
var _details := RichTextLabel.new()
var _sets: Array[Button] = []
var _save: Array[Button] = []
var _exchange := OptionButton.new()
var _review: Button
var _reason: Label
var _confirm: Button
var _diff := RichTextLabel.new()
var _pairs := preload("res://r02/insignia/exchange_pairs.gd").new()
var _exchange_origin := {}
var swap_address: Callable
var can_request: Callable
var _swap_buttons: Array[Button] = []
var _swap := Control.new()
var _swap_art := preload("res://r02/insignia/party_swap.gd").new()
var _columns: Array[RichTextLabel] = []
var _move: Button
var _stay: Button
var _draft := {}
var _proposed := []
var _side := 0


func _ready() -> void:
	Interface.apply(self)
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	var background := ColorRect.new()
	background.color = Color("#101f29")
	_place(self, background, Rect2(0, 0, 1280, 720))
	_place(self, _body, Rect2(0, 0, 1280, 720))
	for layer: Control in [_formation, _loadout]:
		layer.mouse_filter = MOUSE_FILTER_IGNORE
		_place(_body, layer, Rect2(0, 0, 1280, 720))
	_loadout.hide()
	Interface.label(_label(self, "Отряд", Rect2(40, 16, 154, 54), 32), "title")
	_all_free = _button(_body, "Все свободные", Rect2(202, 20, 224, 48), _assemble.bind(false))
	_solo = _button(_body, "Только выбранный", Rect2(438, 20, 236, 48), _assemble.bind(true))
	_back = _button(self, "К карте   Esc", Rect2(996, 20, 244, 48), leave)
	_status = _label(_body, "", Rect2(692, 20, 288, 48), 17)
	for i in 3:
		var tab := _button(_body, "", Rect2(40 + i * 404, 86, 392, 160), _select.bind(i))
		tab.toggle_mode = true
		var card := Card.new()
		_place(tab, card, Rect2(0, 0, 392, 160))
		_cards.append(card)
		_tabs.append(tab)
	_hint = _label(_formation, "", Rect2(40, 426, 1200, 68), 18)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for i in 5:
		var x := 242 + i * 404 if i < 2 else 40 + (i - 2) * 404
		var position_button := _button(_formation, "", Rect2(x, 266 if i < 2 else 346, 392, 68), _assign.bind(i))
		position_button.toggle_mode = true
		_places.append(position_button)
		var intent := preload("res://r02/insignia/party_intent.gd").new()
		position_button.add_child(intent)
		_intents.append(intent)
	_formation.visibility_changed.connect(_formation_visibility)
	_home = _button(_formation, "Оставить дома", Rect2(40, 506, 392, 54), _assign.bind(-1))
	_join = _button(_formation, "Принять бесплатно", Rect2(444, 506, 392, 54), _recruit)
	Interface.button(_join, "primary")
	_accept_team = _button(_formation, "Оставить свободных", Rect2(40, 578, 392, 54), _accept_free)
	_trial = _button(_formation, "Запомнить А", Rect2(40, 578, 392, 54), _try_team)
	_split = _button(_formation, "", Rect2(444, 506, 392, 54), _split_team)
	Interface.button(_split, "primary")
	_gear = _button(_formation, "Снаряжение и обмен", Rect2(848, 506, 392, 54), _show_loadout)
	_split.tooltip_text = "Пара и одиночка на одном пути. Сначала проверка обоих отрядов. Esc вернёт тройку."
	_panel(_loadout, _details, Rect2(40, 280, 520, 396))
	_heading = _label(_loadout, "Наборы вещей и умений", Rect2(582, 264, 658, 42), 21)
	_cycles = _button(_formation, "Полные циклы", Rect2(444, 578, 392, 54), cycles_requested.emit)
	_compare = _button(_formation, "Сравнить по залам", Rect2(848, 578, 392, 54), func(): compare.emit(_chosen))
	for i in 2:
		_sets.append(_button(_loadout, "", Rect2(582, 326 + 62 * i, 416, 52), _apply.bind(i)))
		_sets[i].mouse_entered.connect(_show_set.bind(i))
		_sets[i].focus_entered.connect(_show_set.bind(i))
		_save.append(_button(_loadout, "Записать сюда", Rect2(1012, 326 + 62 * i, 228, 52), _capture.bind(i)))
	_place(_loadout, _exchange, Rect2(582, 462, 416, 52))
	_exchange.fit_to_longest_item = false
	_exchange.clip_text = true
	_exchange.item_selected.connect(_inspect)
	_exchange.focus_entered.connect(_show_exchange)
	_exchange.mouse_entered.connect(_show_exchange)
	_review = _button(_loadout, "Сравнить обмен", Rect2(1012, 462, 228, 52), _preview)
	_reason = _label(_loadout, "", Rect2(582, 528, 658, 164), 17)
	_place(self,_pairs,Rect2(86,100,1108,150))
	_panel(self, _diff, Rect2(86, 116, 1108, 448))
	_confirm = _button(self, "", Rect2(712, 600, 482, 62), _accept)
	_place(_body,_swap,Rect2(0,250,1280,470))
	_swap.hide()
	_place(_swap,_swap_art,Rect2(40,50,1200,120))
	for i in 2:
		var x := 40 + i * 606
		_swap_buttons.append(_button(_formation,"",Rect2(x,646,594,54),_preview_swap.bind(i)))
		_label(_swap,["Сейчас · зал 1","После перестановки · зал 1"][i],Rect2(x,10,594,36),21)
		var column := RichTextLabel.new()
		_panel(_swap,column,Rect2(x,178,594,180))
		_columns.append(column)
	_move = _button(_swap,"Поменять места",Rect2(646,382,594,58),_apply_swap)
	_stay = _button(_swap,"Оставить как есть   Esc",Rect2(40,382,594,58),leave)
	teams.hide()
	add_child(teams)
	teams.requested.connect(requested.emit)
	teams.chosen.connect(_finish_trial)


func _place(parent: Control, node: Control, box: Rect2) -> void:
	parent.add_child(node)
	node.position = box.position
	node.size = box.size


func _panel(parent: Control, node: RichTextLabel, box: Rect2) -> void:
	node.focus_mode = FOCUS_ALL
	node.add_theme_font_size_override("normal_font_size", 19)
	_place(parent, node, box)


func _label(parent: Control, caption: String, box: Rect2, points: int) -> Label:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", GOLD)
	_place(parent, label, box)
	return label


func _button(parent: Control, caption: String, box: Rect2, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(callback)
	Interface.button(button, "secondary")
	_place(parent, button, box)
	return button


func allow_trial(route: Dictionary, reason: String, alternatives: Array = []) -> void:
	_trial_route = route
	_trial_reason = reason
	_alternatives = alternatives if reason.is_empty() and not teams.preview_only else []
	if visible and _body.visible and _chosen in _ids:
		_trial.visible = _person().has("items") and not route.is_empty() and not _locked and retry_problem.is_empty() and slots.size() == 5
		_split.visible = _can_split()
		_navigation()


func _can_split() -> bool:
	if not _first.is_empty() or not _trial_reason.is_empty() or teams.preview_only or _trial_route.get("key", "").is_empty():
		return false
	if _trial_route.get("cleared") != true or _trial_route.get("unlocked") != true:
		return false
	var ids := members()
	return ids.size() == 3 and _chosen in ids and free_draft() == slots and ids.all(func(id): return ids.count(id) == 1)


func _split_team() -> void:
	if not _split.is_visible_in_tree() or not _can_split():
		return
	var pair := slots.duplicate()
	var single := slots.duplicate()
	for i in slots.size():
		if slots[i] == _chosen:
			pair[i] = ""
		else:
			single[i] = ""
	_body.hide()
	_back.hide()
	teams.open(_trial_route, [pair, single], _people, "", slots, _alternatives)


func _try_team() -> void:
	if _trial.disabled or not _trial.is_visible_in_tree() or _stale or _pending:
		return
	if _first.is_empty():
		_first = slots.duplicate()
		_render()
		return
	_body.hide()
	_back.hide()
	teams.open(_trial_route, [_first, slots], _people, _trial_reason, [], _alternatives)


func _finish_trial(selected: Array, refresh: bool) -> void:
	_first = []
	slots = selected.duplicate()
	_back.show()
	_body.show()
	if refresh:
		_send({"op":"map", "refresh":true}, "Строй оставлен в редакторе. Отправка отдельно.")
	else:
		_render()


func discard() -> void:
	_exchange_origin = {}
	_exchange_layout({})
	_clear_swap()
	_clear_threat()
	quick_return = false
	_snapshot = {}
	_loadout.hide()
	_first = []
	_trial_route = {}
	_alternatives = []
	teams.reset()
	_back.show()
	_history = false
	cycles_key = ""
	_opening = ""
	retry_problem = ""
	hide()
	process_mode = PROCESS_MODE_INHERIT
	_pending = false
	_locked = false
	_result = ""
	_on_success = ""
	_offer = {}
	_save_key = ""
	_chosen = ""
	_incoming = ""
	_people = []
	_occupied.clear()
	_ids.clear()
	slots = []


func configure(view: Dictionary, active: int, keep: bool) -> void:
	_clear_swap()
	_snapshot = view.party_home if view.get("party_home") is Dictionary else {}
	if not keep:
		_loadout.hide()
	_first = []
	teams.reset()
	_back.show()
	_result = _on_success if keep and _pending else ""
	_on_success = ""
	_stale = false
	var company: Dictionary = view.company
	_set_preview = company.get("set_preview_enabled", false)
	_pending = false
	process_mode = PROCESS_MODE_INHERIT
	_save_key = ""
	_offer = view.company_offer if view.get("company_offer") is Dictionary else {}
	if _offer.is_empty() or _offer.has("save"):
		_exchange_origin = {}
	_locked = active >= 0
	_limit = int(company.limit)
	_people = company.heroes + company.recruits
	_ids.clear()
	for person in _people:
		_ids.append(person.id)
	if not keep or _chosen not in _ids:
		_chosen = _people[0].id
		_incoming = ""
		_result = ""
	var initial: Array = company.get("slots", [])
	if _locked:
		var run: Variant = view.routes[active].get("run")
		if run is Dictionary and run.get("slots") is Array:
			initial = run.slots
	if not keep:
		retry_problem = ""
	if view.has("retry_slots"):
		initial = view.retry_slots
	if not keep or _locked or slots.size() != 5:
		slots = initial.duplicate()
	# Последний строй мог сохраниться до назначения караула. Меняем только
	# черновик нового выхода, сохраняя исходные места для проверки повтора.
	_occupied.clear()
	for run in view.get("runs", []):
		_occupied.append_array(run.slots)
	for hero in company.heroes:
		if hero.get("on_guard", false):
			_occupied.append(hero.id)
	if not _locked:
		for i in slots.size():
			if slots[i] in _occupied:
				slots[i] = ""
	if view.has("retry_slots"):
		var missing := PackedStringArray()
		for i in slots.size():
			var id: String = initial[i]
			if id.is_empty():
				continue
			var index := _ids.find(id)
			if slots[i].is_empty() or index < 0 or not _people[index].has("items") or not _people[index].reason.is_empty():
				missing.append("№" + id)
				slots[i] = ""
		if not missing.is_empty():
			retry_problem = "Заняты или отсутствуют: %s. Измените строй или подтвердите оставшийся состав." % ", ".join(missing)
	if visible:
		_render(false)


func member_names() -> Array:
	var result := []
	for id in members():
		if id in _ids:
			result.append("%s №%s" % [_people[_ids.find(id)].name, id])
	return result


func members() -> Array:
	var result := []
	for id in slots:
		if id != "":
			result.append(id)
	return result


func open(hero_id := "") -> void:
	_loadout.hide()
	if hero_id in _ids and _people[_ids.find(hero_id)].has("items"):
		_chosen = hero_id
		_incoming = ""
	show()
	_render()


func resume_comparison(hero_id := "", preset := -1) -> void:
	show()
	if hero_id == _chosen and preset in [0,1] and not _stale and not _gear.disabled and _sets[preset].visible:
		_show_loadout()
		if _sets[preset].disabled:
			_show_set(preset)
		else:
			_sets[preset].grab_focus()
		return
	if _compare.disabled:
		_back.grab_focus()
	else:
		_compare.grab_focus()


func _person() -> Dictionary:
	return _people[_ids.find(_chosen)]


func _show_loadout() -> void:
	if not _gear.is_visible_in_tree() or _gear.disabled:
		return
	_loadout.show()
	_render()
	_details.grab_focus()


func _navigation() -> void:
	Navigation.link([[_all_free, _solo, _back], _tabs, _places.slice(0, 2), _places.slice(2),
		[_home, _join, _split, _gear], [_trial, _accept_team, _cycles, _compare], _swap_buttons,
		[_details, _sets[0], _save[0]], [_sets[1], _save[1]], [_exchange, _review]])


func _map_caption() -> String:
	return "К карте · Esc к итогу" if quick_return else "К карте   Esc"


func _formation_visibility() -> void:
	if not _formation.is_visible_in_tree():
		_clear_threat()


func _clear_threat() -> void:
	if _threat_slot < 0:
		return
	var button := _places[_threat_slot]
	_intents[_threat_slot].present(0)
	button.text = _plain_caption
	button.tooltip_text = button.text
	button.add_theme_font_size_override("font_size",18)
	_threat_slot = -1


func show_threat(first: Dictionary) -> void:
	_clear_threat()
	if (_stale or _locked or not _formation.is_visible_in_tree() or first.get("room") != 1
			or first.get("hits") != 2 or first.get("back") != 0 or first.get("heavy") != 0
			or first.get("front",0) <= 0 or first.get("raw_damage") != first.front):
		return
	var index := slots.find(members().front()) if not members().is_empty() else -1
	if index < 0 or slots[index] not in _ids:
		return
	_threat_slot = index
	var button := _places[index]
	_plain_caption = button.text
	var line := "Зал 1 · 2 удара · %d до защиты" % first.raw_damage
	var title := _plain_caption.replace("\n"," · ")
	button.add_theme_font_size_override("font_size",16)
	if button.get_theme_font("font").get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x > 268:
		title = "%s · №%s" % [PLACES[index],slots[index]]
	button.text = title + "\n" + line
	button.tooltip_text = _plain_caption + "\nПрогноз · зал 1 · два замаха, суммарный урон до защиты %d" % first.raw_damage
	_intents[index].present(first.raw_damage)


func _render(notify := true) -> void:
	_clear_threat()
	var reviewing := not _offer.is_empty() or not _save_key.is_empty()
	_body.visible = not reviewing
	_confirm.visible = reviewing
	_confirm.disabled = false
	_exchange_layout({})
	_diff.visible = reviewing
	_back.text = "Отмена   Esc" if reviewing else _map_caption()
	if reviewing:
		_confirm.text = "Подтвердить обмен" if _save_key.is_empty() else "Заменить набор"
		if not _offer.is_empty():
			if _offer.has("save"):
				_confirm.text = "Заменить набор" if _offer.save else "Надеть набор"
			if _offer.has("transfer") and not _matches_exchange():
				_confirm.disabled = true
				_diff.text = "Состав или вещь изменились. Отмените и снова проверьте обмен."
			else:
				_exchange_layout(_offer)
				_diff.text = _describe_offer(_offer)
		_diff.scroll_to_line(0)
		Navigation.link([[_back], [_diff], [_confirm]])
		_back.grab_focus()
		return
	var current := _person()
	var enrolled := current.has("items")
	if not enrolled:
		_loadout.hide()
	_formation.visible = not _loadout.visible
	if _loadout.visible:
		_back.text = "К строю   Esc"
	var can_move := not _locked and slots.size() == 5 and _available(current)
	var party := members()
	_status.text = "В пути · состав закреплён" if _locked else "В отряде   %d из %d" % [party.size(), _limit]
	for i in _tabs.size():
		var tab := _tabs[i]
		tab.visible = i < _people.size()
		if not tab.visible:
			continue
		var hero: Dictionary = _people[i]
		var at := slots.find(hero.id)
		var where: String = PLACES[at] if at >= 0 else "Дома"
		if not hero.has("items"):
			where = "Пригласить"
		elif hero.get("on_guard", false):
			where = "В карауле"
		elif hero.id in _occupied and at < 0:
			where = "В пути"
		elif not hero.reason.is_empty() and at < 0:
			where = "Занят"
		tab.tooltip_text = _cards[i].present(hero, where, _ids, _snapshot)
		if hero.get("on_guard", false) and not hero.get("guard_land", "").is_empty():
			tab.tooltip_text += " · " + hero.guard_land
		tab.accessibility_name = tab.tooltip_text
		tab.set_pressed_no_signal(_chosen == hero.id)
	for i in _places.size():
		var button := _places[i]
		var id: String = slots[i] if slots.size() == 5 else ""
		var occupant: String = "№%s %s" % [id, _people[_ids.find(id)].name] if id in _ids else "Свободно"
		button.text = "%s\n%s" % [PLACES[i], occupant]
		button.tooltip_text = button.text
		button.set_pressed_no_signal(_chosen == id)
		button.disabled = not can_move or (id.is_empty() and _chosen not in party and party.size() >= _limit)
	_all_free.visible = enrolled and _formation.visible and _people.any(func(person): return person.has("active_set_name"))
	_solo.visible = _all_free.visible
	_all_free.disabled = _stale or _locked or slots.size() != 5 or _free_ids().is_empty()
	_solo.disabled = _stale or not can_move
	_all_free.tooltip_text = "Сохранить места и заполнить свободные. Без приглашений и отправки."
	_solo.tooltip_text = "Оставить в строю только выбранного свободного героя."
	_cycles.visible = enrolled and not cycles_key.is_empty()
	_cycles.disabled = _stale or _locked or party.is_empty() or slots.size() != 5 or not retry_problem.is_empty()
	_cycles.tooltip_text = "Сопоставить результаты этого строя за одно время с учётом пауз"
	_compare.visible = compare_enabled and enrolled
	_compare.disabled = _stale or not can_move or _chosen not in party or not retry_problem.is_empty()
	_compare.tooltip_text = "Сначала поставьте свободного героя в строй." if _compare.disabled else "Примерка без смены снаряжения"
	_home.visible = enrolled
	_gear.visible = enrolled
	_gear.disabled = _stale or not _first.is_empty()
	_home.disabled = not can_move or _chosen not in party
	_join.visible = not enrolled
	_join.disabled = enrolled or current.key.is_empty()
	var benefit := _cards[_ids.find(_chosen)].benefit
	_hint.text = benefit if not benefit.is_empty() else "Выберите место. На занятом месте герои поменяются."
	if not _result.is_empty() and not _loadout.visible:
		_hint.text = _result
	if not enrolled:
		_hint.text = "Примите героя в гильдию, затем выберите место. Без назначения герой останется дома."
	elif _locked:
		_hint.text = "Завершите поход, чтобы менять строй. Свободных героев можно готовить дома."
	elif slots.size() != 5:
		_hint.text = "Эта версия карты не поддерживает изменение строя."
	elif party.is_empty():
		_hint.text = "Для отправки выберите хотя бы одного героя и укажите место."
	if not current.reason.is_empty():
		_hint.text = current.reason
	_accept_team.visible = enrolled and not retry_problem.is_empty() and not party.is_empty()
	if not retry_problem.is_empty():
		_hint.text = retry_problem
	if _stale:
		_hint.text = "Состав изменился. Вернитесь на карту и снова откройте отряд."
	_details.text = "№%s %s" % [current.id, current.name]
	if enrolled:
		_details.text += "  ·  Уровень %s  ·  Опыт %s\n\nНадето\n%s" % [
			current.level, current.experience, "\n".join(current.items)]
	_details.scroll_to_line(0)
	_render_gear(current)
	_trial.visible = enrolled and not _trial_route.is_empty() and not _locked and retry_problem.is_empty() and slots.size() == 5
	_trial.disabled = _stale or party.is_empty() or _pending
	_split.text = "Отдельно с №%s · 2+1" % _chosen
	_split.visible = _can_split()
	_trial.text = "Запомнить А" if _first.is_empty() else "Сравнить А и Б"
	_trial.tooltip_text = "Запомните первый строй, затем измените места. Esc вернёт А."
	if not _first.is_empty():
		_back.text = "Вернуть А   Esc"
		if not _stale:
			_hint.text = "Строй А запомнен. Расставьте героев для Б. Для сравнения можно использовать тех же героев."
		for action in [_join, _cycles, _compare, _review, _exchange] + _sets + _save:
			action.disabled = true
	_swap_choices()
	_hint.tooltip_text = _hint.text
	_hint.max_lines_visible = 2
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_navigation()
	_tabs[_ids.find(_chosen)].grab_focus()
	if notify and _formation.is_visible_in_tree():
		formation_drawn.emit()


func _render_gear(hero: Dictionary) -> void:
	var sets: Array = hero.get("sets", [])
	var reasons := PackedStringArray()
	for i in _sets.size():
		_sets[i].visible = i < sets.size()
		_save[i].visible = i < sets.size() and sets[i].has("save_key")
		if i >= sets.size():
			continue
		var row: Dictionary = sets[i]
		_sets[i].text = "Надеть  ·  " + row.name
		_sets[i].disabled = row.key.is_empty()
		_sets[i].tooltip_text = _describe_set(row)
		_details.text += "\n\n" + _sets[i].tooltip_text
		_save[i].disabled = str(row.get("save_key", "")).is_empty()
		_save[i].tooltip_text = row.get("save_reason", "")
		if not row.reason.is_empty():
			reasons.append("%d. %s" % [i + 1, row.reason])
		if not _save[i].tooltip_text.is_empty() and _save[i].tooltip_text != row.reason:
			reasons.append("Запись %d. %s" % [i + 1, _save[i].tooltip_text])
	if not reasons.is_empty():
		_details.text += "\n\n" + "\n".join(reasons)
	_exchange.clear()
	var items: Array = hero.get("exchanges", [])
	_exchange.visible = hero.has("items")
	_review.visible = _exchange.visible
	for i in items.size():
		var item: Dictionary = items[i]
		_exchange.add_item("%s  ·  %s" % [_owner_name(item), item.title])
		if item.item_id == _incoming:
			_exchange.select(i)
	_exchange.disabled = items.is_empty()
	if items.is_empty():
		_exchange.add_item("Нет вещей для обмена")
	_inspect(_exchange.selected)
	if not _result.is_empty():
		_reason.text = _result


const Specialties := preload("res://r02/forge/specialties.gd")


func _describe_set(row: Dictionary) -> String:
	var info := PackedStringArray([row.name])
	if row.has("items"):
		info.append("  ·  ".join(row.items))
	if row.get("pair") in ["guard", "tempo"]:
		info.append("Связка · " + Specialties.caption(row.pair))
	for line: String in [row.get("skills", ""), row.reason]:
		if not line.is_empty():
			info.append(line)
	return "\n".join(info)


func _show_set(index: int) -> void:
	if not _pending and not _chosen.is_empty() and _sets[index].visible:
		_reason.text = _sets[index].tooltip_text


func _show_exchange() -> void:
	if not _pending and not _chosen.is_empty():
		_inspect(_exchange.selected)


func _inspect(index: int) -> void:
	var items: Array = _person().get("exchanges", [])
	_review.disabled = index < 0 or index >= items.size() or items[index].key.is_empty()
	_reason.text = ""
	if index >= 0 and index < items.size():
		var item: Dictionary = items[index]
		_incoming = item.item_id
		_reason.text = "%s → №%s %s  ·  %s\n%s" % [_owner_name(item), _chosen, _person().name, item.title, item.reason]
	_exchange.tooltip_text = _reason.text


func _select(index: int) -> void:
	_chosen = _ids[index]
	_incoming = ""
	_result = ""
	_render()


func invalidate() -> void:
	_stale = true
	if _offer.has("transfer"):
		_exchange_layout({})
		_confirm.disabled = true
		_diff.text = "Условия изменились. Проверьте обмен заново."
	if _swap.visible:
		_cancel_swap()
	for button in _swap_buttons:
		button.disabled = true
	_clear_threat()
	_split.hide()
	_gear.disabled = true
	_trial.disabled = true
	if teams.visible:
		teams.invalidate()
	_cycles.disabled = true
	if _history:
		_diff.text = "Данные изменились. Вернитесь на карту и снова откройте отряд."
	_all_free.disabled = true
	_solo.disabled = true
	_compare.disabled = true
	_hint.text = "Состав изменился. Вернитесь на карту и снова откройте отряд."


func _available(person: Dictionary) -> bool:
	return person.has("items") and person.reason.is_empty() and person.id not in _occupied


func _free_ids() -> Array:
	var result := []
	for person in _people:
		if _available(person):
			result.append(person.id)
	return result


func free_draft() -> Array:
	if _pending or _stale or _locked or slots.size() != 5 or not retry_problem.is_empty():
		return []
	var ids := _free_ids()
	if ids.is_empty() or ids.size() > _limit or members().any(func(id): return id not in ids):
		return []
	return _places_for(ids)


func only_free() -> Dictionary:
	if _pending or _stale or _locked or _limit < 1 or slots.size() != 5 or not members().is_empty() or not retry_problem.is_empty():
		return {}
	var ids := _free_ids()
	return _people[_ids.find(ids[0])] if ids.size() == 1 else {}


func prepare_group(proposed: Array) -> bool:
	if _pending or _stale or _locked or proposed.size() != 5 or slots.size() != 5 or not retry_problem.is_empty():
		return false
	var free := _free_ids()
	var seen := []
	for id in proposed:
		if id == "":
			continue
		if id not in free or id in seen:
			return false
		seen.append(id)
	if seen.is_empty() or seen.size() > _limit:
		return false
	slots = proposed.duplicate()
	_result = "Проверьте места. Отправка отдельно."
	return true


func place_only(id: String) -> bool:
	if id.is_empty() or only_free().get("id") != id:
		return false
	_choose_places([id])
	_chosen = id
	_incoming = ""
	return true


func _assemble(solo: bool) -> void:
	if _pending or _stale or _locked or slots.size() != 5 or not _body.visible or not _all_free.visible:
		return
	var ids := _free_ids()
	if ids.is_empty() or (solo and _chosen not in ids):
		return
	if solo:
		ids = [_chosen]
	if ids.size() > _limit:
		return
	_choose_places(ids)
	_render()
	if solo:
		_solo.grab_focus()
	else:
		_all_free.grab_focus()


func _places_for(ids: Array) -> Array:
	var draft := slots.duplicate()
	for i in draft.size():
		if draft[i] not in ids:
			draft[i] = ""
	for id in ids:
		if id not in draft:
			draft[draft.find("")] = id
	return draft


func _choose_places(ids: Array) -> void:
	slots = _places_for(ids)
	retry_problem = ""
	_result = "Строй подготовлен. Проверьте места перед отправкой."


func _accept_free() -> void:
	retry_problem = ""
	_render()


func _swap_choices() -> void:
	var others := members()
	others.erase(_chosen)
	var allowed: bool = (_first.is_empty() and not _compare.disabled and compare_enabled
		and swap_address.is_valid() and not swap_address.call().is_empty())
	for i in _swap_buttons.size():
		var button := _swap_buttons[i]
		button.visible = allowed and i < others.size()
		button.disabled = not button.visible
		if button.visible:
			button.text = "Сравнить места · №%s и №%s" % [_chosen,others[i]]


func _clear_swap() -> void:
	_swap.hide()
	_swap_art.present([],[],[],[])
	_draft = {}
	_proposed = []
	_side = 0
	for column in _columns:
		column.text = ""
	for tab in _tabs:
		tab.disabled = false


func _cancel_swap(message := "") -> void:
	var partner: String = _proposed[slots.find(_chosen)] if _chosen in slots and slots.size() == _proposed.size() else ""
	_clear_swap()
	_result = message
	_render()
	var others := members()
	others.erase(_chosen)
	var index := others.find(partner)
	if index >= 0 and index < _swap_buttons.size() and not _swap_buttons[index].disabled:
		_swap_buttons[index].grab_focus()
	else:
		_back.grab_focus()


func _ready_to_send() -> bool:
	if _pending:
		return false
	if can_request.is_valid() and not can_request.call():
		_result = "Завершается прежняя проверка. Повторите выбор."
		_render()
		return false
	return true


func _preview_swap(index: int) -> void:
	if _swap.visible or not _swap_buttons[index].is_visible_in_tree() or _swap_buttons[index].disabled or not _ready_to_send():
		return
	var others := members()
	others.erase(_chosen)
	_draft = swap_address.call()
	if _draft.is_empty() or index >= others.size() or _chosen not in slots:
		return
	_proposed = slots.duplicate()
	_proposed[slots.find(_chosen)] = others[index]
	_proposed[slots.find(others[index])] = _chosen
	if not _swap_art.present(slots,_proposed,_people,PLACES):
		_clear_swap()
		return
	_formation.hide()
	_swap.show()
	_all_free.hide()
	_solo.hide()
	for tab in _tabs:
		tab.disabled = true
	_back.text = "К строю   Esc"
	_move.disabled = true
	for column in _columns:
		column.text = "Проверяем строй…"
	Navigation.link([[_back],_columns,[_stay,_move]])
	_stay.grab_focus()
	_read_swap()


func _read_swap() -> void:
	requested.emit({"op":"compare_sets","key":_draft.key,"hero_id":_draft.hero_id,
		"room":1,"slots":(_draft.slots if _side == 0 else _proposed).duplicate()})


func _same_swap() -> bool:
	return (is_visible_in_tree() and not _stale and not _pending and not _draft.is_empty()
		and swap_address.call() == _draft and _swap_art.present(slots,_proposed,_people,PLACES))


func receive_swap(view: Dictionary) -> bool:
	if not _swap.visible:
		return false
	var expected: Array = _draft.slots if _side == 0 else _proposed
	var valid: bool = _side < 2 and _same_swap() and view.get("slots") == expected
	for field in ["campaign_id","revision","route_id","difficulty","grant_version","hero_id","room"]:
		if view.get(field) != _draft[field]:
			valid = false
	if view.get("goal_index",-1) != _draft.goal_index or view.has("watched_preset"):
		valid = false
	var text := _swap_text(view,expected) if valid else ""
	if text.is_empty():
		_cancel_swap("Не удалось сверить прогноз. Проверьте строй и цель заново.")
		return true
	_columns[_side].text = text
	_side += 1
	if _side == 1:
		_read_swap()
	else:
		_move.disabled = false
		Navigation.link([[_back],_columns,[_stay,_move]])
	return true


func _swap_text(view: Dictionary, expected: Array) -> String:
	if not view.get("current") is Dictionary:
		return ""
	var current: Dictionary = view.current
	var targets := Amount._amount(current.get("opening"),"targets")
	if targets < 0 or current.opening.get("room",1) != 1 or Amount._amount(current.opening,"shield") < 0:
		return ""
	var lines := PackedStringArray(["№%s · после залпа целей · %d" % [_chosen,targets]])
	var route := Vector2i(int(view.route_id),int(view.difficulty))
	if Sweep.available(current,{"hero_id":_chosen,"room":1,"slots":expected},route):
		lines.append_array(Sweep.lines(current.sweep))
	elif targets == 2:
		lines[0] = "После залпа — 2 цели, для №%s здесь нет прогноза Размаха" % _chosen
	if Amount._amount(current,"max_hp") > 0 and Amount._amount(current,"group") >= 0:
		lines.append("Здоровье %d · удар по группе %d" % [current.max_hp,current.group])
	return "\n".join(lines)


func _apply_swap() -> void:
	if not _swap.visible or _move.disabled or _side != 2:
		return
	if not _same_swap():
		_cancel_swap("Условия изменились. Проверьте строй заново.")
		return
	var index := _proposed.find(_chosen)
	_clear_swap()
	_assign(index)


func _assign(index: int) -> void:
	if _locked or slots.size() != 5 or not _available(_person()):
		return
	var old := slots.find(_chosen)
	if old == index:
		_render()
		return
	if old >= 0:
		slots[old] = "" if index < 0 else slots[index]
	if index >= 0:
		if old < 0 and slots[index] == "" and members().size() >= _limit:
			return
		slots[index] = _chosen
	retry_problem = ""
	_result = ""
	_render()


func _recruit() -> void:
	_send({"op":"company", "key":_person().key}, "Герой принят. Выберите место в строю.")


static func _owner_name(item: Dictionary) -> String:
	var id := Amount._credited(item,"owner_id")
	return item.owner if id.is_empty() else "№%s %s" % [id,item.owner]


func _exchange_layout(offer: Dictionary) -> void:
	var shown := _pairs.present(offer,_people)
	_diff.position.y = 260 if shown else 116
	_diff.size.y = 304 if shown else 448


func _matches_exchange() -> bool:
	if (_stale or _exchange_origin.is_empty() or not _offer.get("transfer") is Dictionary
			or not _offer.get("impact") is Dictionary or _offer.has("save")
			or not _pairs._matches(_offer.transfer,_offer.impact)):
		return false
	var t: Dictionary = _offer.transfer
	var from_id := Amount._credited(t.get("donor"),"hero_id")
	var to_id := Amount._credited(t.get("recipient"),"hero_id")
	if (from_id.is_empty() or from_id == to_id or to_id != _offer.impact.get("hero_id")
			or to_id != _chosen or from_id != _exchange_origin.owner or to_id != _exchange_origin.hero
			or t.item_id != _exchange_origin.item or not _offer.get("key") is String or _offer.key.is_empty()):
		return false
	for field in ["campaign_id","revision"]:
		if not _snapshot.get(field) is String or _snapshot[field].is_empty() or _snapshot[field] != _exchange_origin[field]:
			return false
	for id in [from_id,to_id]:
		if _ids.count(id) != 1 or _people[_ids.find(id)].get("reason") != "" or not _people[_ids.find(id)].has("items"):
			return false
	for item in _person().get("exchanges",[]):
		if item.item_id == t.item_id and item.get("owner_id") == from_id and item.reason == "" and not item.key.is_empty():
			return true
	return false


static func _exchange_stats(side: Dictionary) -> String:
	var changes := PackedStringArray()
	for field in ["hp","group"]:
		var before := Amount._amount(side,field + "_before")
		var after := Amount._amount(side,field + "_after")
		if before < 0 or after < 0 or before == after:
			continue
		var label := "Здоровье в начале" if field == "hp" else "Обычный удар по одной из двух целей без щита, до поглощения"
		changes.append("%s %d → %d" % [label,before,after])
	return "" if changes.is_empty() else "№%s · " % side.hero_id + " · ".join(changes)


static func _describe_offer(offer: Dictionary) -> String:
	var lines := PackedStringArray()
	var impact: Dictionary = offer.get("impact", {})
	if offer.has("save") and not impact.is_empty():
		var action := "Записать в набор" if offer.save else "Надеть набор"
		lines.append("%s · %s %d «%s»" % [impact.hero_name, action, 1 if impact.preset == "first" else 2, impact.name])
	var ids := []
	if offer.get("transfer") is Dictionary:
		for side in [offer.transfer.donor,offer.transfer.recipient]:
			ids.append(side.hero_id)
	for key in ["before","after"]:
		var rows := PackedStringArray()
		for i in offer[key].size():
			rows.append(("№%s · " % ids[i] if i < ids.size() else "") + offer[key][i])
		lines.append(("Сейчас" if key == "before" else "После подтверждения") + "\n" + "\n".join(rows))
	if not ids.is_empty():
		for side in [offer.transfer.donor,offer.transfer.recipient]:
			var difference := _exchange_stats(side)
			if not difference.is_empty():
				lines.append(difference)
	for item in impact.get("items", []):
		var before := ", ".join(item.sets_before) if not item.sets_before.is_empty() else "нет"
		var after := ", ".join(item.sets_after) if not item.sets_after.is_empty() else "нет"
		var source := 0 if ids.is_empty() or item.id == offer.transfer.item_id else 1
		var left: String = item.owner_before
		var right: String = item.owner_after
		if not ids.is_empty():
			left = "№%s %s" % [ids[source],left]
			right = "№%s %s" % [ids[1-source],right]
		lines.append("№%s · %s · %s → %s\nВ наборах · %s → %s" % [
			item.id, item.title, left, right, before, after])
	return "\n\n".join(lines)


func _apply(index: int) -> void:
	if _set_preview:
		_send({"op":"company_preview", "key":_person().sets[index].key}, "")
		return
	_send({"op":"company", "key":_person().sets[index].key}, "Набор применён.")


func _capture(index: int) -> void:
	var hero := _person()
	var row: Dictionary = hero.sets[index]
	if _set_preview:
		_send({"op":"company_preview", "key":row.get("save_key", "")}, "")
		return
	_save_key = row.get("save_key", "")
	if _save_key.is_empty():
		return
	_diff.text = "%s  ·  Заменить набор «%s»?\n\nВ него войдут текущие умения и вещи героя. Имя сохранится.\n\n%s" % [
		hero.name, row.name, "\n".join(hero.items)]
	_render()


func _preview() -> void:
	if not _pending and not _review.disabled and not _stale:
		var item: Dictionary = _person().exchanges[_exchange.selected]
		_exchange_origin = {"hero":_chosen,"owner":item.get("owner_id"),"item":item.item_id,
			"campaign_id":_snapshot.get("campaign_id"),"revision":_snapshot.get("revision")}
		_send({"op":"company_preview", "key":item.key}, "")


func _accept() -> void:
	if _confirm.disabled or (_offer.has("transfer") and not _matches_exchange()):
		return
	if not _offer.is_empty():
		var message := "Вещи переданы."
		if _offer.has("save"):
			message = "Набор сохранён." if _offer.save else "Набор применён."
		_send({"op":"confirm", "key":_offer.key}, message)
	elif not _save_key.is_empty():
		_send({"op":"company", "key":_save_key}, "Набор сохранён.")


func _send(request: Dictionary, result: String) -> void:
	if not _ready_to_send() or str(request.get("key", "map")).is_empty():
		return
	_on_success = result
	_exchange_layout({})
	_pending = true
	process_mode = PROCESS_MODE_DISABLED
	requested.emit(request)


func open_cycles(opening: String) -> void:
	if not _ready_to_send():
		return
	_pending = true
	_history = true
	_opening = opening
	_body.hide()
	_back.text = "К отряду   Esc"
	_diff.text = "Сверяем завершённые циклы…"
	_diff.show()
	_back.grab_focus()
	requested.emit({"op":"compare_cycles", "key":cycles_key, "slots":slots.duplicate()})


func receive_cycles(view: Dictionary) -> void:
	if _history:
		_pending = false
	if _history and not _stale:
		_diff.text = preload("res://r02/map/cycle_history.gd").describe(view, _opening)
		_diff.scroll_to_line(0)


func show_error(message: String) -> void:
	if _swap.visible:
		_cancel_swap(message)
		return
	if teams.visible:
		teams.failed(message)
		return
	if _history:
		receive_cycles({"reason":message})
		return
	process_mode = PROCESS_MODE_INHERIT
	_pending = false
	_offer = {}
	_save_key = ""
	_result = message
	_on_success = ""
	_render()


func leave() -> void:
	if _swap.visible:
		_cancel_swap()
		return
	if teams.visible:
		if teams.choosing_option():
			return
		teams.cancel()
		return
	if not _first.is_empty() and not _exchange.get_popup().visible:
		_finish_trial(_first, _stale)
		return
	if _pending or _exchange.get_popup().visible:
		return
	if _history:
		_history = false
		_diff.hide()
		_body.show()
		_back.text = _map_caption()
		(_back if _cycles.disabled else _cycles).grab_focus()
		return
	if not _offer.is_empty():
		_send({"op":"map", "refresh":true}, "")
	elif not _save_key.is_empty():
		_save_key = ""
		_render()
	elif _loadout.visible:
		_loadout.hide()
		_render()
		if not _gear.disabled:
			_gear.grab_focus()
	else:
		hide()
		closed.emit()
