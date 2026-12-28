extends SceneTree

const Comparison := preload("res://r02/map/comparison.gd")
const Party := preload("res://r02/map/party.gd")
var _calls: Array[Dictionary] = []
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, clue: String) -> void:
	if not condition:
		push_error(clue)
		_failed = true


func _hero(id: String) -> Dictionary:
	return {"id":id, "name":"Участник " + id, "level":"1", "experience":"0", "reason":"",
		"items":["Клинок " + id], "sets":[{"name":"Первый", "key":"first" + id,
		"reason":"", "save_key":"save" + id, "save_reason":""}], "exchanges":[]}


func _run() -> void:
	var panel := Party.new()
	root.add_child(panel)
	panel.requested.connect(func(request: Dictionary): _calls.append(request))
	var view := {"company":{"limit":3, "slots":["1", "", "", "", ""], "heroes":[_hero("1")],
		"recruits":[{"id":"2", "name":"Второй", "key":"join", "reason":""}]}}
	panel.configure(view, -1, false)
	panel.open()
	panel._home.pressed.emit()
	_check(panel.members().is_empty(), "Основатель может остаться дома")
	panel._tabs[1].pressed.emit()
	_check(_calls.is_empty() and not panel._gear.visible and not panel._cards[1]._badge.visible
		and panel._join.is_visible_in_tree(), "Кандидат должен ждать приёма без роли и снаряжения")
	panel._join.pressed.emit()
	_check(_calls == [{"op":"company", "key":"join"}], "Требуется явный приём")
	view.company.recruits.clear()
	view.company.heroes.append(_hero("2"))
	view.company.heroes[1].exchanges = [{"item_id":"9", "title":"Клинок 1", "owner":"Первый",
		"reason":"", "key":"preview", "preview":true}]
	panel.configure(view, -1, true)
	_check(panel.members().is_empty(), "Приём не должен назначать героя")
	panel._places[4].pressed.emit()
	panel._tabs[0].pressed.emit()
	panel._places[0].pressed.emit()
	panel._places[4].pressed.emit()
	_check(panel.slots == ["2","","","","1"], "Перестановка должна сохранить пустые места")
	panel._tabs[1].pressed.emit()
	panel._gear.pressed.emit()
	_check(panel._save[0].is_visible_in_tree() and not panel._places[0].is_visible_in_tree(),
		"Снаряжение должно открываться отдельно от выбора места")
	panel._save[0].pressed.emit()
	_check(_calls.size() == 1, "Запись должна ждать подтверждения")
	panel._confirm.pressed.emit()
	panel._confirm.pressed.emit()
	_check(_calls.size() == 2 and _calls.back() == {"op":"company", "key":"save2"},
		"Для записи нужен один запрос с ключом сохранения")
	panel.configure(view, -1, true)
	panel._review.pressed.emit()
	_check(_calls.back() == {"op":"company_preview", "key":"preview"}, "Перед обменом нужно сравнение")
	view.company_offer = {"key":"change", "before":["А","Б"], "after":["Б","А"]}
	panel.configure(view, -1, true)
	panel.leave()
	_check(_calls.back() == {"op":"map", "refresh":true}, "Отмена должна обновить карту без обмена")
	view.erase("company_offer")
	panel.configure(view, -1, true)
	_check(panel.slots == ["2","","","","1"], "Отмена не должна сбрасывать строй")
	view.routes = [{"run":{"slots":["", "2", "", "", ""]}}]
	panel.configure(view, 0, true)
	panel._assign(0)
	_check(panel.slots == ["", "2", "", "", ""] and panel._home.disabled,
		"Состав действующего похода должен оставаться закреплённым")
	panel._send({"op":"company", "key":"old"}, "Не должно появиться")
	panel.discard()
	view.company.slots = ["1","","","",""]
	panel.configure(view, -1, false)
	panel.open()
	_check(panel.members() == ["1"] and panel._result.is_empty() and not panel._pending,
		"После отказа записи и смены кампании прежний строй и сообщение должны исчезнуть")
	_check(not panel._all_free.visible, "Без сведений о наборах быстрый выбор должен быть скрыт")
	var calls_before := _calls.size()
	view.company.heroes.append(_hero("3"))
	for person in view.company.heroes:
		person.active_set_name = "Первый"
	view.company.heroes[0].reason = "В пути"
	view.company.slots = ["", "", "", "", "2"]
	panel.configure(view, -1, false)
	panel._all_free.pressed.emit()
	_check(panel._all_free.has_focus(), "После заполнения фокус должен остаться на кнопке группы")
	_check(panel.slots == ["3","","","","2"], "Свободные должны сохранить занятые ими места без героя в пути")
	panel._tabs[1].pressed.emit()
	panel._solo.pressed.emit()
	_check(panel._solo.has_focus(), "После выбора одного героя фокус должен остаться на действии")
	_check(panel.slots == ["","","","","2"], "Выбранный должен сохранить заднее место")
	_check(_calls.size() == calls_before, "Быстрая расстановка не должна принимать или отправлять героев")
	_check(not panel.prepare_group(["1","","2","",""]) and panel.slots == ["","","","","2"],
		"Занятого героя нельзя включить даже в предложенный состав")
	_check(panel.prepare_group(["3","","2","",""]) and panel.slots == ["3","","2","",""] and _calls.size() == calls_before,
		"Явный выбор группы должен подготовить только её места без отправки")
	var prepared := panel.slots.duplicate()
	panel.invalidate()
	panel._all_free.pressed.emit()
	_check(panel.slots == prepared, "Устаревший просмотр не должен менять расстановку")
	_preview()
	_sweep()
	_review_attempt()
	_tracking()
	_volley()
	_trial_teams()
	_split_party()
	_change_second_route()
	await _quick_map()
	await _chapter_routes()
	_watch_from_report()
	panel.queue_free()
	if not _failed:
		print("GL_UI_PARTY_OK")
	quit(1 if _failed else 0)

func _preview() -> void:
	var preview := {"max_hp":30, "group":12, "shielded":8, "opening":{"targets":2, "shield":0}}
	var row := {"reason":"", "preview":preview}
	_check(not Comparison.summary(row).contains("Шаг 76"), "Без точного расчёта не должно быть обещания приёма")
	preview.exchange = {"attack":"sweep", "hp_after_volley":24, "damage":[12,6], "hp_after_pair":27, "blocked":1}
	_check(Comparison.summary(row).contains("27/30"), "Итог обмена должен брать здоровье из расчёта")
	preview.early_win = true
	preview.opening.targets = 0
	_check(not Comparison.summary(row).contains("Шаг 76"), "При победе залпом следующий удар не должен появляться")
	row.reason = "Герой занят"
	_check(Comparison.summary(row) == row.reason, "Причина недоступности должна заменять числа")


func _review_attempt() -> void:
	var facts := preload("res://r02/receipt/decisions.gd")
	var hero := {"hero_id":"2", "name":"Второй", "damage_taken":3, "blocked":2, "interrupted":0, "hero_hp":27}
	var other := {"hero_id":"1", "damage_taken":9, "blocked":0, "interrupted":0, "hero_hp":21}
	var end := {"route_id":2, "difficulty":1, "grant_version":6, "attempt_id":"52", "steps":"240",
		"won":true, "slots":["2","","1","",""], "members":[hero,other], "battle":{"room":3, "rules_version":8}}
	var old := end.duplicate(true)
	old.attempt_id = "40"
	old.members.reverse()
	old.members[1].damage_taken = 5
	old.slots = ["1","","2","",""]
	end.previous = old
	end.retry_attempt_id = "40"
	end.comparable = true
	end.battle.moment = {"hero_id":"2", "attack":"counter", "threat":"flank", "tick":76, "damage":3, "blocked":2, "hp":27}
	_check(facts.moment(end).get("hero") == "2" and facts.comparison(end, 0).contains("Потери здоровья 5 → 3"),
		"После перестановки контакт и потери должны относиться к тому же герою")
	end.retry_attempt_id = "41"
	_check(not facts.comparison(end, 0).contains("5 → 3"), "Соседняя попытка не должна подменять исходную")
	end.comparable = false
	end.compare_reason = "Другие правила"
	_check(facts.comparison(end, 0).contains(end.compare_reason), "Причина отказа должна заменять сравнение")
	end.battle.moment.tick = 240
	_check(facts.moment(end).is_empty(), "Шаг за пределами вылазки нельзя показывать")


func _volley() -> void:
	var nav := preload("res://r02/map/navigator.gd")
	var detail := preload("res://r02/map/volley.gd")
	var base := {"id":2, "difficulty":0, "condition":"normal"}
	var hard := {"id":2, "difficulty":1, "condition":"retinue"}
	var routes := [base, {"id":3}, hard]
	_check(nav.page(routes, 2) == [0,2] and nav.sequence(routes) == [0,2,1], "Сложности должны быть рядом")
	var people := ["3","1","2"]
	_check(not nav.matches_team(hard, ["1","2","3"], people), "Перестановка должна менять прогноз")
	_check(nav.matches_team(base, ["1","2","3"], people) and people == ["3","1","2"], "Старый прогноз не должен менять места")
	var expected := [2,3,0,1,2]
	var hits := []
	var rows := []
	for i in 5:
		rows.append({"id":i+1, "hp":expected[i], "shield":0})
		hits.append({"tick":16, "actor_id":0, "action_id":5, "victim_id":i+1,
			"damage":16, "hp":expected[i], "shield_loss":0, "shield":0})
	var text := detail.contacts(hits, [{"actor_id":0, "name":"А"}])
	_check(text.count("Шаг 16") == 1 and text.count("Цель №") == 5, "Один удар должен сохранить пять попаданий")
	_check(detail.forecast(rows).contains("№3    ·    здоровье 0"), "Павшая цель должна остаться под прежним номером")
	var panel := Comparison.new()
	root.add_child(panel)
	var slots := ["3","","1","","2"]
	base.title = "Путь"
	base.key = "key"
	panel.open(base, slots, _hero("1"), 2, "", false)
	var row := {"name":"Первый", "preset":0, "reason":"", "items":[], "skills":"",
		"preview":{"max_hp":30, "group":8, "shielded":8, "opening":{"targets":4, "shield":0, "remaining":rows}}}
	panel.receive({"hero_id":"1", "room":2, "route_id":2, "difficulty":0, "sets":[row,row]})
	panel._inspect.pressed.emit()
	_check(panel._volley.visible and not panel._back.visible, "Подробности должны закрыть управление сравнением")
	panel.leave()
	_check(panel.visible and panel._inspect.has_focus() and panel._request.slots == slots and panel._request.room == 2,
		"Назад должен восстановить строй, зал и кнопку")
	panel.queue_free()



func _quick_map() -> void:
	var screen = preload("res://r02/map/map.tscn").instantiate()
	root.add_child(screen)
	var sent := []
	screen.party_requested.connect(func(request): sent.append(request))
	screen.depart_requested.connect(func(key): sent.append(key))
	var run := {"id":"81", "slots":["1","2","","",""], "title":"Путь", "room":1, "paused":false, "speed":2}
	var route := {"id":0, "scene_id":0, "difficulty":0, "location_id":0, "location":"Двор",
		"title":"Путь", "active":false, "key":"start", "unlocked":true, "cleared":true,
		"wins":"1", "best":"", "detail":"", "loot":[], "start_speed":2}
	var view := {"company":{"limit":3, "slots":run.slots.duplicate(), "heroes":[_hero("1"),_hero("2"),_hero("3")],
		"recruits":[]}, "runs":[run], "routes":[route], "repeat_enabled":true, "preset_enabled":true,
		"tempo":{"key":"tempo", "new_speed":1, "cleared_speed":2}}
	screen.present(view)
	await process_frame
	var company: Button = screen.get_node("%Company")
	var quick: Button = screen._single
	var tempo: Control = screen.get_node("Page/Tempo")
	_check(quick.is_visible_in_tree() and quick.text.contains("Участник 3") and quick.text.contains(Party.PLACES[0]),
		"Пустой строй должен предложить единственного свободного и место")
	_check(company.get_node(company.focus_next) == quick and screen._depart.disabled,
		"Быстрый выбор должен идти после отряда до разрешения старта")
	_check(company.get_rect().end.x < quick.position.x and quick.get_rect().end.x < tempo.position.x
		and tempo.get_rect().end.x <= 1280, "Кнопки подготовки должны помещаться в строку")
	quick.grab_focus()
	var key := InputEventKey.new()
	key.keycode = KEY_ENTER
	key.pressed = true
	screen._input(key)
	_check(screen._party.slots == ["3","","","",""] and company.has_focus() and not quick.visible
		and not screen._depart.disabled and screen._depart.text.contains("×2") and sent.is_empty(),
		"Enter должен изменить только черновик и вернуть фокус к отряду")
	company.pressed.emit()
	screen._party._places[4].pressed.emit()
	screen._party.leave()
	_check(screen._party.slots == ["","","","","3"] and sent.is_empty(), "До отправки место можно изменить")
	screen._mode(0)
	_check(sent == [{"op":"depart", "key":"start", "slots":["","","","","3"], "background":true}],
		"Только явный выбор фона должен передать изменённые места без темпа других групп")
	sent.clear()
	var training := view.duplicate(true)
	training.runs = []
	training.company.slots = ["1","","","",""]
	training.training_hero = "2"
	screen.present(training)
	screen._confirm()
	screen._mode(0)
	_check(company.has_focus() and screen.get_node("%Message").text.contains("Участник 2")
		and screen._depart.disabled and screen._party.members() == ["1"] and sent.is_empty(),
		"Для обучения другого героя нужен явный выбор без отправки прежнего строя")
	company.pressed.emit()
	screen._party._tabs[1].pressed.emit()
	screen._party._places[1].pressed.emit()
	screen._party.leave()
	_check(not screen._depart.disabled and screen._party.members() == ["1","2"] and sent.is_empty(),
		"Добавление ученика должно разрешить отдельную отправку")
	screen._mode(0)
	_check(sent == [{"op":"depart", "key":"start", "slots":["1","2","","",""], "background":true}],
		"После выбора должен отправиться только строй с учеником")
	sent.clear()
	screen.present(view)
	quick.grab_focus()
	screen.refresh_live({"runs":[]})
	quick.pressed.emit()
	_check(not quick.visible and company.has_focus() and screen._party.members().is_empty() and sent.is_empty(),
		"Смена состава должна снять прежнее предложение без назначения")
	view.retry_slots = ["","","","",""]
	screen.present(view)
	_check(not quick.visible, "Восстановленный строй нельзя подменять быстрым выбором")
	view.erase("retry_slots")
	view.company.slots = ["","","","",""]
	view.runs = []
	screen.present(view)
	_check(not quick.visible, "При нескольких свободных героях нужен явный выбор")
	view.company.set_preview_enabled = true
	view.retry_slots = ["1","","2","",""]
	screen.present(view)
	_check(screen.adjust_party("2", Vector2i(0, 0)) and screen._party._tabs[1].has_focus(),
		"Из итога должен открыться выбранный участник")
	view.erase("retry_slots")
	screen._party._places[0].pressed.emit()
	screen._party._gear.pressed.emit()
	screen._party._sets[0].pressed.emit()
	_check(sent == [{"op":"company_preview", "key":"first2"}], "Смена набора должна сначала открыть проверку")
	view.company_offer = {"save":false, "key":"review", "before":["А"], "after":["Б"]}
	screen.present(view)
	screen._party.leave()
	_check(sent.back() == {"op":"map", "refresh":true}, "Отмена должна сохранить цель")
	view.erase("company_offer")
	screen.present(view)
	screen._party.leave()
	_check(screen._party._gear.has_focus(), "Из снаряжения нужно вернуться к выбранному герою")
	screen._party.leave()
	_check(screen._party.slots == ["2","","1","",""] and screen._depart.has_focus() and sent.size() == 2,
		"Отмена должна сохранить места и вернуть фокус без отправки")
	screen._retry_route = Vector2i(0, 0)
	_check(screen._retry_message({"id":0, "difficulty":1}).contains("без связи"), "При смене сложности нужна причина потери связи")
	screen._personal_enabled = true
	screen._company.heroes[0].path = {"id":"rally","hero_id":"1","busy_reason":"","level":4,"uses":10,"milestones":[
		{"id":"warden","level":5,"uses":12,"reason":""},{"id":"rally","level":7,"uses":24,"reason":""}]}
	var entry := {"hero_ids":["1","2"],"personal_warnings":[
		{"hero_id":"2","id":"warden","warning":"Другой герой"},{"hero_id":"1","id":"warden","warning":"Прикрытие исключено"}]}
	screen._routes[screen._selected].openings = [entry]
	var goals: Array = screen._personal_goals()
	_check(goals.size() == 2 and goals[0].warning.ends_with("Прикрытие исключено") and goals[1].warning.is_empty()
		and goals[0].reason.is_empty(), "Прогноз относится к одному герою и рубежу и не блокирует старт")
	entry.hero_ids = ["1"]
	_check(screen._personal_goals()[0].warning.is_empty(), "Чужой состав не должен давать предупреждение")
	screen.queue_free()


func _tracking() -> void:
	var record := preload("res://r02/map/contribution.gd").new()
	var group := {"route_id":2, "difficulty":1, "slots":["1","","2","",""], "group_key":"old"}
	record.choose({"id":"training","group":0}, group)
	_check(record.matches(Vector2i(2, 1), ["2","","","","1"]), "Перестановка мест должна сохранить учёт")
	_check(not record.matches(Vector2i(2, 0), group.slots) and not record.matches(Vector2i(2, 1), ["3","","2","",""]),
		"Смена варианта или участника должна снять учёт")
	var view := {"focus":{"id":"training","distribution":{"groups":[group]}}}
	_check(not record.refresh(view), "Нужен явный флаг карты")
	view.contribution_enabled = true
	group.group_key = "fresh"
	_check(record.refresh(view) and record.key == "fresh", "После обновления нужен новый ключ")


func _sweep() -> void:
	var preview := {"max_hp":30, "group":12, "shielded":8, "opening":{"targets":2, "shield":0},
		"sweep":{"hero_id":"2", "tick":76, "hits":[{"victim_id":1,"damage":12,"hp":8},{"victim_id":2,"damage":5,"hp":0}]}}
	var request := {"room":1,"hero_id":"2","slots":["","2","","1",""]}
	var row := {"preview":preview}
	var text := Comparison.summary(row, request, Vector2i(1, 0))
	_check(text.contains("Вторая цель №2 · потеря здоровья 5 · останется 0"), "Второй удар должен брать потерю из расчёта")
	request.slots = ["1","","2","",""]
	_check(not Comparison.summary(row, request, Vector2i(1, 0)).contains("Размах"), "После смены первого героя нужен только залп")
	request.slots = ["2","","1","",""]
	preview.opening.targets = 1
	_check(not Comparison.summary(row, request, Vector2i(1, 0)).contains("Размах"), "При одной цели нельзя обещать второй удар")


func _trial_teams() -> void:
	var panel := Party.new()
	root.add_child(panel)
	var calls := []
	panel.requested.connect(func(command): calls.append(command))
	var a := ["1","","2","",""]
	var b := ["","3","","",""]
	var view := {"company":{"limit":3, "slots":a,"heroes":[_hero("1"),_hero("2"),_hero("3")],"recruits":[]}}
	for hero in view.company.heroes:
		hero.active_set_name = ""
	var route := {"id":1, "difficulty":0, "title":"Путь", "key":"route", "start_speed":4}
	panel.configure(view, -1, false)
	panel.open()
	_check(not panel._trial.visible, "Без разрешения примерка должна быть скрыта")
	panel.allow_trial(route, "")
	panel._trial.pressed.emit()
	panel._tabs[2].pressed.emit()
	_check(panel._solo.is_visible_in_tree() and not panel._solo.disabled, "Выбор одиночки должен быть доступен")
	panel._solo.pressed.emit()
	panel._places[1].pressed.emit()
	_check(panel.slots == b, "Перед сравнением в Б должен остаться один герой на втором переднем месте")
	panel._trial.pressed.emit()
	_check(calls == [{"op":"opening","key":"route","slots":a}], "Первый прогноз должен включать пустые места А")
	var board := panel.teams
	var first := {"route_id":1,"difficulty":0,"slots":a,"hero_ids":["1","2"],
		"opening":[{"room":1,"targets":1,"remaining":[{"id":2,"hp":1,"shield":0}]}]}
	var second := {"route_id":1,"difficulty":0,"slots":b,"hero_ids":["3"],
		"opening":[{"room":1,"targets":2,"remaining":[{"id":1,"hp":16,"shield":0},{"id":2,"hp":19,"shield":0}]}]}
	board.receive("opening", first)
	_check(calls.back().slots == b, "Второй прогноз должен сохранить второе переднее место")
	board.receive("opening", second)
	_check(calls.back() == {"op":"teams_preview","key":"route","slots":[a,b]}, "Проверка двух составов не должна отправлять")
	var review := {"route_id":1,"difficulty":0,"allowed":false,"reason":"Второй занят",
		"teams":[{"slots":a,"reason":""},{"slots":b,"reason":"Второй занят"}]}
	board.receive("teams_preview", review)
	board._start.pressed.emit()
	_check(calls.size() == 3 and board._start.disabled and board._back.has_focus(), "Отказ второго исключает обе отправки")
	panel.leave()
	_check(panel.slots == a and calls.back() == {"op":"map","refresh":true}, "Отмена должна вернуть А и обновить карту")
	panel.configure(view, -1, true)
	board.open(route, [a,b], panel._people, "")
	var moved := first.duplicate(true)
	moved.slots = ["","1","2","",""]
	board.receive("opening", moved)
	_check(board._start.disabled and board._stale, "Те же герои на других местах не подтверждают прогноз")
	board.open(route, [a,b], panel._people, "")
	board.receive("opening", first)
	board.receive("opening", second)
	review.merge({"allowed":true,"key":"fresh","reason":""}, true)
	review.teams[1].reason = ""
	review.teams[1].if_won = {"gold":5,"focus":null,"have_after":{"gold":10,"metal":2},
		"members":[{"hero_id":"3","xp_before":"10","xp":"25","xp_after":"35"}]}
	board.receive("teams_preview", review)
	_check(board._outcome.text.contains("10 + 25 → 35") and board._start.text.ends_with("×2"),
		"Опыт должен относиться только к выбранному варианту, фон всегда ×2")
	var n := calls.size()
	board._start.pressed.emit()
	board._start.pressed.emit()
	_check(calls.size() == n + 1 and calls.back() == {"op":"confirm","key":"fresh"}, "Подтверждение должно быть однократным")
	panel.queue_free()


func _split_party() -> void:
	var panel := Party.new()
	root.add_child(panel)
	var calls := []
	panel.requested.connect(func(command): calls.append(command))
	var original := ["2", "", "3", "", "1"]
	var pair := ["2", "", "3", "", ""]
	var single := ["", "", "", "", "1"]
	var view := {"company":{"limit":3, "slots":original, "heroes":[_hero("1"), _hero("2"), _hero("3")], "recruits":[]},
		"party_home":{"heroes":[{"id":"2"}, {"id":"1","role":{"id":"guard","title":"Страж","effect":"Защита"}}]}}
	view.company.heroes[0].name = "А"
	view.company.heroes[1].name = "А"
	var route := {"id":1, "difficulty":0, "title":"Путь", "key":"route", "cleared":true, "unlocked":true}
	panel.configure(view, -1, false)
	panel.allow_trial(route, "Есть цель")
	panel.open("1")
	_check(panel._places[4].text.contains("№1 А") and panel._places[0].text.contains("№2 А")
		and panel._hint.text == "Защита" and not panel._cards[1]._badge.visible,
		"У тёзок место и нынешняя роль должны определяться по номеру")
	panel._split.pressed.emit()
	_check(calls.is_empty() and not panel._split.visible, "Запрет общей отправки должен исключить быстрое разделение")
	panel.allow_trial(route, "")
	panel._split.pressed.emit()
	var board := panel.teams
	_check(calls == [{"op":"opening","key":"route","slots":pair}], "Сначала проверяется пара без перестановки")
	board.receive("opening", {"route_id":1, "difficulty":0, "slots":pair, "hero_ids":["2","3"]})
	board.receive("opening", {"route_id":1, "difficulty":0, "slots":single, "hero_ids":["1"]})
	_check(calls.size() == 3 and calls.back() == {"op":"teams_preview","key":"route","slots":[pair, single]},
		"Проверка должна сохранить заднее место одиночки")
	board.receive("teams_preview", {"route_id":1,"difficulty":0,"allowed":true,"key":"ready",
		"teams":[{"slots":pair,"reason":""},{"slots":single,"reason":""}]})
	_check(not board._start.disabled, "После проверки нужна отдельная кнопка отправки")
	panel.leave()
	_check(panel.slots == original and calls.size() == 4 and calls.back() == {"op":"map","refresh":true},
		"Отмена до подтверждения должна вернуть тройку без отправки")
	panel.configure(view, -1, true)
	_check(panel.slots == original and panel._tabs[0].has_focus(), "Обновление карты должно сохранить героя и места")
	panel.queue_free()


func _change_second_route() -> void:
	var panel := Party.new()
	root.add_child(panel)
	var calls := []
	panel.requested.connect(func(command): calls.append(command))
	var road := {"id":1, "difficulty":0, "title":"А", "key":"a", "cleared":true, "unlocked":true}
	var other := {"id":3, "difficulty":0, "title":"Б", "key":"b", "cleared":true, "unlocked":true}
	var slots := ["2", "", "1", "", "3"]
	var a := ["2", "", "", "", "3"]
	var b := ["", "", "1", "", ""]
	panel.configure({"company":{"limit":3, "slots":slots, "heroes":[_hero("1"), _hero("2"), _hero("3")], "recruits":[]}}, -1, false)
	panel.allow_trial(road, "", [road, other])
	panel.open("1")
	panel._split.pressed.emit()
	var board := panel.teams
	board.receive("opening", {"route_id":1, "difficulty":0, "slots":a, "hero_ids":["2","3"]})
	board.receive("opening", {"route_id":1, "difficulty":0, "slots":b, "hero_ids":["1"]})
	var review := {"route_id":1, "difficulty":0, "allowed":true, "key":"old",
		"teams":[{"route_id":1,"difficulty":0,"slots":a,"reason":""},{"route_id":1,"difficulty":0,"slots":b,"reason":""}]}
	board.receive("teams_preview", review)
	_check(not calls.back().has("second_key") and not board._start.disabled and board._road.item_count == 2,
		"Сравнение должно начинаться на исходной дороге без автоматического выбора второй")
	board._road.select(1)
	board._road.item_selected.emit(1)
	board._start.pressed.emit()
	_check(calls.back() == {"op":"opening","key":"b","slots":b} and board._start.disabled,
		"После смены дороги старое подтверждение должно стать недоступно")
	board.receive("opening", {"route_id":3, "difficulty":0, "slots":b, "hero_ids":["1"]})
	_check(calls.back() == {"op":"teams_preview","key":"a","second_key":"b","slots":[a,b]},
		"Обе дороги должны быть проверены с прежними местами")
	review.teams[1].route_id = 3
	review.key = "fresh"
	board.receive("teams_preview", review)
	board._start.pressed.emit()
	_check(calls.size() == 6 and calls.back() == {"op":"confirm","key":"fresh"},
		"Отправка должна использовать только новый общий ключ")
	panel.queue_free()


func _chapter_routes() -> void:
	var screen = preload("res://r02/map/map.tscn").instantiate()
	root.add_child(screen)
	var sent := []
	screen.party_requested.connect(func(request): sent.append(request))
	var chapter := {"stage":"promises", "title":"Выбор", "left_done":false, "right_done":false,
		"routes":[{"route_id":2, "difficulty":0}, {"route_id":7, "difficulty":0}]}
	var view := {"company":{"limit":3, "slots":["","","1","",""], "heroes":[_hero("1"),_hero("2")],
		"recruits":[]}, "runs":[], "routes":[], "chapter":chapter, "repeat_enabled":true}
	for id in [2, 7]:
		view.routes.append({"id":id, "scene_id":0, "difficulty":0, "location_id":0, "location":"Двор",
			"title":"Путь", "active":false, "key":"start", "unlocked":true, "cleared":false,
			"wins":"", "best":"", "detail":"", "loot":[], "start_speed":1})
	screen.present(view)
	await process_frame
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_RIGHT
	screen._input(key)
	screen._input(key)
	_check(screen._selected == 1 and screen._cards[1].has_focus(), "Выбор должен остановиться у правой дороги")
	key.keycode = KEY_DOWN
	screen._input(key)
	_check(screen._free.has_focus(), "Стрелка вниз должна перейти к свободным героям")
	key.keycode = KEY_ENTER
	screen._input(key)
	_check(screen._party.slots == ["2","","1","",""] and screen._depart.has_focus() and sent.is_empty(),
		"Примерка должна сохранить место героя и ждать отдельной отправки")
	screen._more.pressed.emit()
	key.keycode = KEY_ESCAPE
	screen._input(key)
	_check(screen._more.has_focus() and not screen._forecast.visible, "Esc должен вернуться к прогнозу")
	for done in [0, 1]:
		chapter.stage = "eyes"
		chapter.left_done = done == 0
		chapter.right_done = done == 1
		chapter.routes = [{"route_id":7 if done == 0 else 2, "difficulty":0}]
		screen.present(view)
		_check(screen._selected == 1 - done and not screen._cards[done].visible
			and screen._cards[1 - done].position.x == (856 if done == 0 else 40),
			"Пройденная сторона должна уступить место подсказке")
	screen.refresh_live({"runs":[{"id":"8", "slots":["2","","","",""], "title":"Путь", "room":1, "paused":false, "speed":2}]})
	screen._free.pressed.emit()
	_check(not screen._free.visible and screen._party.members() == ["1"] and sent.is_empty(),
		"Смена занятости должна отменить прежнюю подсказку без замены")
	view.routes[0].unlocked = false
	screen.present(view)
	_check(not screen._chapter.visible, "Закрытая дорога не должна открывать поручение")
	chapter.stage = "complete"
	chapter.routes = []
	screen.present(view)
	_check(not screen._chapter.visible and screen._nav.visible, "После прохождения должна открыться полная карта")
	screen.queue_free()


func _watch_from_report() -> void:
	var screen = preload("res://r02/map/map.tscn").instantiate()
	root.add_child(screen)
	var sent := []
	screen.party_requested.connect(func(request): sent.append(request))
	screen.close_requested.connect(func(): sent.append("exit"))
	var slots := ["","4","","7",""]
	var route := {"id":1, "difficulty":0, "title":"Путь", "condition":"normal", "key":"start",
		"location_id":0, "scene_id":0, "location":"Двор", "active":false, "unlocked":true, "cleared":true,
		"wins":"1", "best":"", "detail":"", "loot":[], "start_speed":2}
	screen.present({"routes":[route], "selected":1, "runs":[], "retry_slots":slots,
		"company":{"limit":3, "slots":slots, "heroes":[_hero("4"), _hero("7")], "recruits":[]},
		"compare_enabled":true, "sweep_watch_enabled":true})
	screen.compare("4", 1, true, Vector2i(1, 0))
	var view := {"hero_id":"4", "route_id":1, "difficulty":0, "room":1, "sets":[]}
	for preset in [0, 1]:
		view.sets.append({"name":"Набор", "preset":preset, "skills":"", "items":[],
			"preview":{"group":8, "max_hp":30, "shielded":8, "opening":{"targets":2, "room":1, "shield":0},
				"sweep":{"hero_id":"4", "tick":76, "hits":[{"victim_id":1, "damage":6, "hp":0},
					{"victim_id":2, "damage":6, "hp":3}]}}})
	screen.receive_comparison(view)
	screen._comparison._watch[0].pressed.emit()
	view.watched_preset = 0
	screen.receive_comparison(view)
	screen._comparison._back.pressed.emit()
	_check(sent.size() == 2 and sent.back().get("watch_preset") == 0 and screen._depart.has_focus()
		and screen._party.slots == slots, "После выбора сверки нужно вернуться к тем же местам без выхода во двор")
	screen._depart.pressed.emit()
	_check(sent.size() == 3 and sent.back().op == "depart" and sent.back().slots == slots,
		"Только явный старт должен отправить исходный отряд")
	screen.queue_free()
