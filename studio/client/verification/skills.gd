extends SceneTree

const Progress := preload("res://r02/progress/progress.tscn")
const Skills := preload("res://r02/progress/skills.gd")

var _calls: Array[Dictionary] = []
var _trips: Array[Dictionary] = []
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> void:
	if not ok:
		push_error(clue)
		_failed = true


func _run() -> void:
	var page = Progress.instantiate()
	root.add_child(page)
	page.skill_requested.connect(func(request: Dictionary): _calls.append(request))
	page.travel.connect(func(destination: String, goal: Dictionary): _trips.append({destination:goal}))
	var actions := []
	for id in Skills.ORDER:
		actions.append({"id":id, "category":Skills.CATEGORIES[actions.size() >> 2], "title":id, "key":"", "selected":false, "reason":"Нужна победа",
			"condition":"Условие", "effect":"Результат", "source":"Карта",
			"gold":5, "metal":2, "missing_gold":5, "missing_metal":2})
	var view := {"skills":{"actions":actions, "training":false, "secondary":"",
		"mastery":{"basic":"1", "power_strike":"3", "sweep":"0", "brace_hit":"0"}}}
	view.loadouts = [{"name":"А","skills":"Первый","items":["Меч"]},
		{"name":"Б","skills":"Второй","items":["Щит"]}]
	page.present(view, {"gold":"0", "metal":"0"})
	page.get_node("%Skills").pressed.emit()
	var skills: Skills = page._skills
	_check(skills.visible and skills._preview.disabled and skills._notice.text == "Нужна победа",
		"Тренировка должна показать причину запрета")
	_check(skills._comparisons[0].text.contains("Первый") and skills._comparisons[1].text.contains("Щит"),
		"Сравнение должно показать вещи и приёмы обоих наборов")
	for i in 4:
		skills._tabs[i].pressed.emit()
		for j in 4:
			skills._choices[j].pressed.emit()
			_check(skills.selected == Skills.ORDER[i * 4 + j], "Карточка должна открыть действие своей категории")
	skills._arrows[1].pressed.emit()
	_check(skills.selected == "training" and skills._detail.text.contains("Не хватает"),
		"После последней категории должна открыться первая с заметной нехваткой")
	skills._map.pressed.emit()
	_check(_trips.size() == 1 and _trips[0].map.id == "training" and not _trips[0].map.has("key"),
		"На карту должна перейти только цель без ключа")
	var balance := {"gold":"5", "metal":"2"}
	actions[0].merge({"missing_gold":0, "missing_metal":0, "key":"preview", "reason":""}, true)
	page.present(view, balance, "training")
	skills._preview.pressed.emit()
	_check(_calls == [{"op":"skill_preview", "key":"preview"}], "Сначала нужен просмотр цены")
	view.skill_offer = {"key":"old", "title":"Тренировка", "effect":"Результат", "gold":5, "metal":2}
	page.present(view, balance, "training")
	skills.leave()
	_check(_calls.back() == {"op":"progress"}, "Отмена должна обновить ключи без списания")
	view.erase("skill_offer")
	actions[0].key = "next"
	page.present(view, balance, "training")
	skills._preview.pressed.emit()
	view.skill_offer = {"key":"new", "title":"Тренировка", "effect":"Результат", "gold":5, "metal":2}
	page.present(view, balance, "training")
	skills._commit.pressed.emit()
	skills._commit.pressed.emit()
	_check(_calls.size() == 4 and _calls.back() == {"op":"confirm", "key":"new"},
		"Двойное нажатие должно подтвердить свежий ключ один раз")
	page.show_error("Снимок устарел")
	_check(not skills._commit.visible and skills._notice.text == "Снимок устарел",
		"При ошибке нельзя повторно подтвердить предложение")
	skills.leave()
	_check(page.get_node("Page").visible, "Возврат должен открыть личный бонус")
	_return_step(page, view.duplicate(true), balance)
	_options(page, view, balance)
	_distribution(page, view, balance)
	page.queue_free()
	quit(1 if _failed else 0)

func _options(page, view: Dictionary, account: Dictionary) -> void:
	view.erase("skill_offer")
	for category in ["reserve", "reaction"]:
		var row: Dictionary = view.skills.actions[0].duplicate()
		row.merge({"id":category + "_none", "category":category, "key":"fresh"}, true)
		view.skills.actions.append(row)
	var panel: Skills = page._skills
	for flags in 4:
		view.options_enabled = flags != 0
		view.reserves_enabled = bool(flags & 1)
		view.reactions_enabled = bool(flags & 2)
		page.present(view, account, "reserve_none")
		_check(panel._tabs[5].visible == view.reserves_enabled, "Вкладка резерва должна учитывать собственный флаг")
		_check(panel._tabs[6].visible == view.reactions_enabled, "Вкладка реакции должна учитывать собственный флаг")
	panel._preview.pressed.emit()
	page.show_error("Выбор устарел")
	panel._preview.pressed.emit()
	_check(_calls.back() == {"op":"progress"}, "После отказа нужно перечитать карточку без повторной оплаты")


func _distribution(page, view: Dictionary, account: Dictionary) -> void:
	var panel: Skills = page._skills
	var group := {"group_key":"a", "names":["А"], "slots":["1","","","",""], "route_id":2, "difficulty":1,
		"title":"Путь", "gold":7, "repeat_reason":""}
	var other := group.duplicate(true)
	other.merge({"names":["Б"], "slots":["2","","","",""], "route_id":3}, true)
	view.focus_enabled = true
	view.contribution_enabled = true
	view.focus = {"id":"training", "title":"Цель", "missing":{"gold":14,"metal":1}, "cost":{"gold":19,"metal":3},
		"distribution":{"groups":[group,other],"text":"Условный итог","missing_after":{"gold":0,"metal":1},"reason":""}}
	page.present(view, account, "training")
	_check(panel._detail.text.contains("Условный итог") and panel._detail.text.contains("металл 1"),
		"Две победы не должны обещать металл от разбора")
	var count := _trips.size()
	panel._groups_on_map[0].pressed.emit()
	panel._groups_on_map[1].pressed.emit()
	_check(_trips.size() == count + 1 and _trips.back().map.source_route == 2 and _trips.back().map.source_difficulty == 1,
		"Один выбор должен открыть только указанный вариант карты")
	_check(not _trips.back().map.distribution.groups[0].has("group_key"), "Ключ прогноза нельзя передавать на карту")
	group.group_key = ""
	view.focus.contribution = {"expected_gold":"14","gold":"0","metal":"0","complete":false,
		"reason":"Часть итогов недоступна", "groups":[{"status":"unknown","assignment_id":"81","series":false},{"status":"unstarted"}]}
	page.present(view, account, "training")
	_check(panel._groups_on_map[0].disabled and not panel._groups_on_map[1].disabled and panel._detail.text.contains("нет подтверждённых данных"),
		"Пропущенные выплаты нельзя подменять прогнозом или новой отправкой")


func _return_step(page, view: Dictionary, account: Dictionary) -> void:
	view.erase("skill_offer")
	view.hero_id = "2"
	view.hero_name = "Б"
	var zero := {"gold":0,"metal":0}
	var step := {"hero_id":"2","id":"assault","reached":true,"status":"ready","kind":"skill","action_id":"assault","title":"Натиск"}
	view.path = {"hero_id":"2","id":"assault","return_step":step,"next":{"kind":"skill","id":"assault","reason":""},
		"nodes":[],"parts":[],"milestones":[],"effect":"Выбор","busy_reason":"","level":5,"uses":12,
		"study_cost":zero,"gear_cost":zero,"cost":zero,"have":account,"missing":zero}
	for row in view.skills.actions:
		if row.id == "assault":
			row.merge({"available":true,"key":"fresh","reason":""}, true)
	var n := _calls.size()
	page.present(view, account, "personal")
	page.resume_path("2","assault","assault")
	_check(page._skills.visible and page._skills.selected == "assault" and _calls.size() == n, "Свежий выбор должен открыться без списания")
	page._skills.leave()
	_check(page._path.visible, "Отмена должна вернуть личный путь")
	step.status = "busy"
	page.present(view, account, "personal")
	page.resume_path("2","assault","assault")
	_check(page._path.visible and page._path._go.disabled and page._path._source.disabled, "Занятость должна оставить только просмотр")
