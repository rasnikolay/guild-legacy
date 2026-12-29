extends SceneTree

const Reports := preload("res://studio/reports.gd")
var _requests: Array[String] = []


func _initialize() -> void:
	if "single" in OS.get_cmdline_user_args():
		_single.call_deferred()
	elif "reorder" in OS.get_cmdline_user_args():
		_reorder.call_deferred()
	else:
		_verify.call_deferred()


func _single() -> void:
	var reports := Reports.new()
	root.add_child(reports)
	reports.selected.connect(func(id: String): _requests.append(id))
	var read := {"id":"7","assignment_id":"7","attempt_id":"17","title":"Путь","won":true,
		"slots":["2","","","",""],"steps":"80"}
	var other := {"id":"8","assignment_id":"8","attempt_id":"18","title":"Путь","won":true,
		"slots":["3","","","",""],"steps":"80"}
	reports.update_rows([read, other])
	reports.toggle()
	reports._actions[0].pressed.emit()
	reports.mark("7")
	reports.update_rows([read])
	if reports.should_reopen():
		push_error("Для прежнего единственного итога достаточно возврата во двор")
		quit(1)
		return
	reports.update_rows([other])
	if not reports.should_reopen():
		push_error("Если остался другой итог, нужно объяснить смену выбора")
		quit(1)
		return
	reports.open()
	var notice := root.gui_get_focus_owner() as Label
	if notice == null or not notice.text.contains("№7") or reports._actions[0].has_focus():
		push_error("Фокус должен остаться на пояснении о прежней группе")
		quit(1)
		return
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape, true)
	if reports.visible or reports._read.has("8") or _requests != ["7"]:
		push_error("Esc должен вернуть во двор без чтения соседнего итога")
		quit(1)
		return
	reports.toggle()
	reports._actions[0].grab_focus()
	reports._actions[0].pressed.emit()
	if _requests != ["7", "8"]:
		push_error("Другой итог должен открываться по явному выбору")
		quit(1)
		return
	print("GL_REPORT_SINGLE_OK")
	quit(0)


func _reorder() -> void:
	var reports := Reports.new()
	root.add_child(reports)
	reports.selected.connect(func(id: String): _requests.append(id))
	var picked: Array[Dictionary] = []
	reports.find_requested.connect(func(data: Dictionary): picked.append(data))
	var neighbor := {"id":"7","assignment_id":"7","attempt_id":"17","title":"Путь","room":2,
		"slots":["2","","","",""],"income":{"cycles":"1","wins":"1","recent_ids":[]}}
	var current := {"id":"8","assignment_id":"8","attempt_id":"18","title":"Путь","room":1,
		"slots":["3","","","",""],"income":{"cycles":"2","wins":"2","recent_ids":["23"]}}
	reports.update_rows([], [current, neighbor])
	reports.open()
	var old: Button = reports._actions[0]
	var item: Button = reports._actions[1]
	item.grab_focus()
	var done := neighbor.duplicate(true)
	done.merge({"won":false, "steps":"90", "cycles":"2"})
	done.income.cycles = "2"
	reports.update_rows([done], [current])
	old.pressed.emit()
	item.pressed.emit()
	var fresh: Button = reports._actions[2]
	if (not fresh.has_focus() or not fresh.text.contains("№23") or not reports._actions[0].text.contains("Поражение")
			or not _requests.is_empty() or not picked.is_empty() or not reports._read.is_empty()):
		push_error("При завершении соседней группы выбор должен остаться на находке той же попытки")
		quit(1)
		return
	fresh.pressed.emit()
	if picked.size() != 1 or picked[0].assignment_id != "8" or picked[0].attempt_id != "18":
		push_error("Ссылка должна вести к выдаче выбранной попытки")
		quit(1)
		return
	reports.open()
	var primary: Button = reports._actions[1]
	if not primary.has_focus() or not primary.text.contains("побед 2"):
		push_error("Возврат из сумки должен выделить тот же отряд")
		quit(1)
		return
	var next := current.duplicate(true)
	next.attempt_id = "19"
	next.income.merge({"cycles":"3","wins":"3","recent_ids":["23","24"]}, true)
	reports.update_rows([done], [next])
	primary.pressed.emit()
	var notice := root.gui_get_focus_owner() as Label
	if notice == null or not notice.text.contains("Выберите строку заново"):
		push_error("Смена попытки должна объяснить потерю выбора")
		quit(1)
		return
	for pressed in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_ENTER
		key.pressed = pressed
		root.push_input(key, true)
	if not reports.visible or not _requests.is_empty() or not reports._read.is_empty() or picked.size() != 1:
		push_error("Enter не должен подменять исчезнувшую попытку соседним итогом")
		quit(1)
		return
	reports._actions[1].grab_focus()
	reports._actions[1].pressed.emit()
	if _requests != ["8"] or not reports._read.is_empty():
		push_error("После явного выбора должен открыться только нужный отряд")
		quit(1)
		return
	reports.mark("8")
	if reports._read.has("7") or not reports._read.has("8"):
		push_error("Чтение выбранного итога не должно затрагивать соседний")
		quit(1)
		return
	reports.reset()
	reports.update_rows([done], [next])
	reports.open()
	if not reports._actions[0].has_focus() or not reports._actions[1].text.contains("Новое"):
		push_error("В новую кампанию не должны переноситься выбор и отметки чтения")
		quit(1)
		return
	print("GL_REPORT_REORDER_OK")
	quit(0)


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
