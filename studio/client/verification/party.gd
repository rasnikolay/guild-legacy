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
	_check(_calls.is_empty(), "Просмотр не должен принимать героя")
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
	_check(panel.slots == ["3","","","","2"], "Свободные должны сохранить занятые ими места без героя в пути")
	panel._tabs[1].pressed.emit()
	panel._solo.pressed.emit()
	_check(panel.slots == ["","","","","2"], "Выбранный должен сохранить заднее место")
	_check(_calls.size() == calls_before, "Быстрая расстановка не должна принимать или отправлять героев")
	panel.invalidate()
	panel._all_free.pressed.emit()
	_check(panel.slots == ["","","","","2"], "Устаревший просмотр не должен менять расстановку")
	_preview()
	panel.queue_free()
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
