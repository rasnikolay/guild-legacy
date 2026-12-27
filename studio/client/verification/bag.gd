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
	_bag.queue_free()
	quit(1 if _failed else 0)


func _unmark_first() -> void:
	var mark: CheckBox = _bag._list.get_child(0).get_child(1)
	mark.button_pressed = false
