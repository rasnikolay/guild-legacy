extends SceneTree

const Reports := preload("res://studio/reports.gd")
var _requests: Array[String] = []


func _initialize() -> void:
	_verify.call_deferred()


func _verify() -> void:
	var reports := Reports.new()
	root.add_child(reports)
	reports.selected.connect(func(id: String): _requests.append(id))
	var rows := [{"id":"9007199254740993", "title":"Путь", "steps":"42", "won":true},
		{"id":"9007199254740994", "title":"Путь", "steps":"42", "won":false}]
	reports.update_rows(rows)
	reports.toggle()
	reports._list.get_child(1).pressed.emit()
	if _requests != ["9007199254740994"]:
		push_error("Выбранная строка должна сохранить точный ID даже для одинаковых путей")
		quit(1)
		return
	reports.mark(_requests[0])
	reports.update_rows(rows)
	reports.open()
	if not reports._list.get_child(1).has_focus() or reports._list.get_child(1).text.contains("Новое"):
		push_error("Возврат должен выделить уже прочитанный итог")
		quit(1)
		return
	reports.reset()
	if not reports.update_rows(rows).contains("2 новых"):
		push_error("Отметки чтения не должны переноситься в другую кампанию")
		quit(1)
		return
	var picked: Array[Dictionary] = []
	reports.find_requested.connect(func(data: Dictionary): picked.append(data))
	rows[1].merge({"assignment_id":rows[1].id, "attempt_id":"11", "cycles":"1", "slots":["2","","","",""],
		"income":{"cycles":"1", "wins":"1", "recent_ids":["9007199254740995"]}})
	rows[1].won = true
	reports.update_rows(rows)
	reports.open()
	var primary: Button = reports._list.get_child(1).get_child(0)
	var find: Button = primary.get_node(primary.focus_neighbor_right)
	var first: Button = reports._list.get_child(0)
	if first.get_node(first.focus_neighbor_bottom) != primary:
		push_error("Стрелка вниз должна вести к отчёту")
		quit(1)
		return
	find.pressed.emit()
	find.pressed.emit()
	rows[1].income.recent_ids.append("43")
	if picked.size() != 1 or picked[0].item != "9007199254740995" or picked[0].ids.size() != 1 or not reports._read.is_empty():
		push_error("Переход должен сохранить исходный номер без отметки чтения")
		quit(1)
		return
	reports.open()
	primary = reports._list.get_child(1).get_child(0)
	if not primary.has_focus():
		push_error("Из сумки фокус должен вернуться к той же строке")
		quit(1)
		return
	primary.pressed.emit()
	if _requests.size() != 2 or _requests.back() != rows[1].id:
		push_error("Основная кнопка должна по-прежнему открывать отчёт")
		quit(1)
		return
	var route: Dictionary = rows[1]
	route.income = {"cycles":"4","wins":"4","gold":"21","metal":"7","auto_metal":"3","recent_ids":["41"]}
	var before := Reports.before_break({"runs":[route]})
	route.income.merge({"cycles":"6","wins":"6","gold":"33","metal":"9","auto_metal":"5"}, true)
	reports.finish_break(before, {"reports":[route]})
	if not reports._breaks.has(route.id) or not reports._breaks[route.id].text.ends_with("золото +12 · металл +2"):
		push_error("За перерыв нужна разность дохода без повторного прибавления авторазбора")
		quit(1)
		return
	var delta: String = reports._breaks[route.id].text
	route.income.merge({"cycles":"7","wins":"7","gold":"39","metal":"11"}, true)
	if not reports.update_rows([route]).contains("За перерыв") or reports._breaks.get(route.id, {}).get("text") != delta:
		push_error("Новый цикл не должен менять непрочитанную сводку перерыва")
		quit(1)
		return
	reports.mark(route.id)
	if not reports._breaks.is_empty():
		push_error("Прочитанная сводка не должна остаться в счётчике")
		quit(1)
		return
	reports.finish_break(before, {"reports":[route]})
	if reports.update_rows([rows[0]]).contains("За перерыв") or not reports._breaks.is_empty():
		push_error("Вытесненная строка не должна оставаться в счётчике")
		quit(1)
		return
	route.slots.reverse()
	reports.finish_break(before, {"reports":[route]})
	if not reports._breaks.is_empty():
		push_error("Другому строю нельзя приписать результат серии")
		quit(1)
		return
	quit(0)
