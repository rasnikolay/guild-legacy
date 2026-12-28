extends SceneTree

const Bag := preload("res://r02/bag/bag.gd")

var _bag := Bag.new()
var _calls: Array[Dictionary] = []
var _failed := false


func _initialize() -> void:
	_check_bag.call_deferred()


func _row(id: int) -> Dictionary:
	return {
		"id":str(id), "key":"row-%d" % id, "name":"Клинок", "rank":"+0",
		"quality":"Серый", "color":"#c6cfd3", "slot":0, "new":id == 13,
		"owner":"", "reason":"Закреплено" if id == 1 else "", "can_salvage":id != 1,
		"pinned":id == 1, "can_forge":true, "metal":0 if id == 1 else 2,
		"stat":"Атака +1", "effect":"", "comparison":[], "note":"", "shape":"a",
	}


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)


func _check_bag() -> void:
	root.add_child(_bag)
	_bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bag.requested.connect(func(request: Dictionary): _calls.append(request))
	var rows := []
	for id in range(1, 14):
		rows.append(_row(id))
	var view := {"rows":rows, "metal":"7", "revision":"1", "message":"", "code":"ready", "offer":null}
	_bag.begin(false, false)
	_bag.present(view)
	await process_frame
	_bag._mode.pressed.emit()
	_bag._all.pressed.emit()
	_expect(_bag._chosen.size() == 12 and not _bag._chosen.has("1"), "Выбор должен пропустить защиту на второй странице")
	_bag._inspect("12")
	_expect(_bag._chosen.size() == 12, "Осмотр не должен менять отметки")
	_unmark_first()
	_bag._next.pressed.emit()
	_unmark_first()
	_bag._fresh.select(1)
	_bag._fresh.item_selected.emit(1)
	_expect(_bag._total.text.contains("Скрыто фильтром   10"), "Счётчик должен учитывать обе страницы")
	_bag._review.pressed.emit()
	var ids: Array = _calls[0].ids
	_expect(ids.size() == 10 and not ids.has("13") and not ids.has("5"), "Расчёт должен включать только оставшиеся экземпляры")
	rows.append(_row(14))
	view.offer = {"key":"first", "ids":ids, "count":10, "metal":20}
	view.code = "preview"
	_bag.present(view)
	_expect(_bag._filtered.size() == 10 and not _bag._chosen.has("14"), "Новая вещь не должна попасть в партию")
	_bag._back.pressed.emit()
	_expect(_calls.back().op == "bag", "Отмена должна только запросить сумку")
	view.offer = null
	view.code = "ready"
	_bag.present(view)
	_expect(_bag._fresh.selected == 1 and _bag._chosen.size() == 10, "Отмена должна вернуть фильтр и выбор")
	_bag._review.pressed.emit()
	view.offer = {"key":"second", "ids":ids, "count":10, "metal":19}
	view.code = "changed"
	_bag.present(view)
	_expect(_calls.size() == 3 and _bag._total.text.contains("+19"), "Новый расчёт должен ждать подтверждения")
	_bag._review.pressed.emit()
	_bag._review.pressed.emit()
	_expect(_calls.size() == 4 and _calls.back() == {"op":"confirm", "key":"second"}, "Двойное нажатие должно отправить новый ключ один раз")
	_check_pin()
	_check_series()
	_bag.queue_free()
	quit(1 if _failed else 0)


func _unmark_first() -> void:
	var mark: CheckBox = _bag._list.get_child(0).get_child(1)
	mark.button_pressed = false


func _check_pin() -> void:
	var blade := _row(2)
	blade.effective_trait = "shield"
	blade.can_pin = true
	var second := _row(12)
	second.effective_trait = "group"
	_expect(Bag.search_matches(second, "№12") and not Bag.search_matches(second, "№2"), "Номер должен совпадать целиком")
	_expect(Bag.search_matches(blade, "щит") and not Bag.search_matches(second, "щит"), "Поиск должен учитывать действующее свойство")
	var view := {"rows":[blade, second], "metal":"0", "message":"", "code":"ready", "pin_enabled":true}
	_bag.begin(false, false)
	_bag.present(view)
	_bag._mode.pressed.emit()
	_bag._all.pressed.emit()
	_bag._search.text = "№2"
	_bag._filter(0)
	_bag._pin.pressed.emit()
	_expect(_calls.back() == {"op":"pin", "key":"row-2", "pinned":true}, "Закрепление должно использовать ключ показанной вещи")
	blade.pinned = true
	blade.can_salvage = false
	view.focus_id = "2"
	_bag.present(view)
	_expect(_bag._chosen.keys() == ["12"] and _bag._message.text.contains("снята"), "Нужно снять только защищённую отметку")
	_expect(_bag._search.text == "№2" and _bag._pin.has_focus(), "Ответ должен сохранить поиск и фокус закрепления")
	blade.busy_reason = "Занято"
	_bag.present(view)
	_expect(_bag._pin.disabled, "Занятую вещь нельзя открепить")


func _check_series() -> void:
	var rows := []
	for id in range(1, 13):
		rows.append(_row(id))
	var view := {"rows":rows, "metal":"0", "message":"", "code":"ready", "surplus_enabled":true, "scope_key":"page",
		"groups":[{"assignment_id":"81","title":"А","recent_ids":["1","2","3","4"],"total":"4"},
			{"assignment_id":"82","title":"Б","recent_ids":["4","5","6","7","8"],"total":"5"},
			{"assignment_id":"83","title":"В","recent_ids":["9","10","11","9007199254740993"],"total":"4"}],
		"rules":{"automatic":false, "gray":0, "green":0, "blue":0},
		"history":[{"id":"9007199254740993", "title":"Образец", "metal":1, "returned":false, "reason":""}]}
	_bag.begin(false, false)
	_bag.present(view)
	_bag._chosen["12"] = true
	_bag._search.text = "№12"
	_bag._filter(0)
	_bag._fresh.select(3)
	_bag._fresh.item_selected.emit(3)
	_expect(_bag._chosen.is_empty() and _bag._filtered.size() == 11, "Объединение должно отделить отметки, дубли и квитанции")
	_expect(_bag._total.text.contains("квитанций 1") and _bag._fresh.get_item_text(4).contains("4 из 4"), "Нужны честные границы выдач")
	_bag._filtered_surplus.pressed.emit()
	var request: Dictionary = _calls.back()
	_expect(request.scope_key == "page" and request.keep == 1 and request.ids.size() == 11 and "12" not in request.ids,
		"Фильтр должен передать все страницы без исходной отметки")
	var ids := ["3","4","5","6","7","8","9"]
	view.offer = {"key":"review", "keep":1, "filtered":true, "scope_count":11, "free_count":8,
		"excluded_count":3, "reserved_count":1, "removed_count":0, "ids":ids, "count":7, "metal":7}
	view.code = "preview"
	rows.append(_row(13))
	_bag.present(view)
	var skip: CheckBox = _bag._list.get_child(0).get_child(1)
	skip.button_pressed = true
	_bag._review.pressed.emit()
	_expect(_calls.back() == {"op":"surplus_preview", "scope_key":"review", "keep":1, "ids":ids.slice(1)},
		"Сокращение должно передать только оставшиеся номера с ключом проверки")
	view.offer.ids = ids.slice(1)
	view.offer.key = "narrow"
	view.offer.count = 6
	view.offer.metal = 6
	view.offer.removed_count = 1
	_bag.present(view)
	var before := _calls.size()
	_bag._review.pressed.emit()
	_bag._review.pressed.emit()
	_expect(_calls.size() == before + 1 and _calls.back() == {"op":"confirm", "key":"narrow"}, "После пересчёта подтверждается только новый ключ один раз")
	view.offer = null
	view.code = "applied"
	view.rows = rows.filter(func(row): return row.id not in ids.slice(1))
	_bag.present(view)
	_expect(_bag._filtered.size() == 5, "Новая выдача не должна добавляться в открытую выборку")
	_bag._leave()
	_expect(_bag._chosen.keys() == ["12"] and _bag._search.text == "№12", "Esc должен восстановить независимый черновик")
