extends SceneTree

const Bag := preload("res://r02/bag/bag.gd")

var _bag := Bag.new()
var _calls: Array[Dictionary] = []
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, clue: String) -> void:
	if not condition:
		push_error(clue)
		_failed = true


func _run() -> void:
	root.add_child(_bag)
	_bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bag.requested.connect(func(request: Dictionary): _calls.append(request))
	var item := {"id":"9007199254740993", "title":"Образец", "metal":3, "returned":false, "reason":""}
	var view := {"rules":{"automatic":false, "gray":0, "green":0, "blue":0},
		"history":[item], "rows":[], "offer":null, "code":"ready", "message":"", "metal":"7"}
	_bag.begin(false, false)
	_bag.present(view)
	_bag._rules_button.pressed.emit()
	var screen := _bag._automatic
	_check(not screen._enabled.button_pressed, "Правила должны начинаться выключенными")
	screen._enabled.button_pressed = true
	screen._menus[0].select(1)
	screen._menus[1].select(2)
	screen._trial.pressed.emit()
	_check(_calls == [{"op":"sort_preview", "automatic":true, "gray":1, "green":2, "blue":0}],
		"Проба должна передать три независимых правила без списания")
	var rows := [{"id":"8", "title":"Образец", "reason":"Закреплено", "keep":true, "value":""},
		{"id":"9", "title":"Образец", "reason":"По правилу", "keep":false, "value":"+3"}]
	view.sort_offer = {"rows":rows, "count":1, "metal":3, "key":"trial", "message":"Проба"}
	_bag.present(view)
	_check(screen._list.get_child_count() == 2 and screen._heading.text.contains("+3"),
		"Проба должна показать обе причины и сумму")
	_check(screen._back.has_focus(), "Сразу после пробы фокус должен оставаться на отмене")
	screen.leave()
	_check(_calls.back() == {"op":"bag"}, "Отмена не должна сохранять настройки")
	view.erase("sort_offer")
	_bag.present(view)
	_check(screen._menus[1].selected == 2, "Отмена должна сохранить черновик")
	screen._trial.pressed.emit()
	view.sort_offer = {"rows":rows, "count":1, "metal":3, "key":"fresh", "message":"Проба"}
	_bag.present(view)
	screen._confirm.pressed.emit()
	screen._confirm.pressed.emit()
	_check(_calls.size() == 4 and _calls.back() == {"op":"sort_confirm", "key":"fresh"},
		"Двойное подтверждение должно отправить только свежий ключ один раз")
	view.erase("sort_offer")
	view.rules = {"automatic":true, "gray":1, "green":2, "blue":0}
	_bag.present(view)
	screen._restore(item.id)
	_check(_calls.back() == {"op":"sort_return", "id":item.id}, "Возврат должен сохранить строковый номер")
	view.sort_offer = {"rows":[{"id":item.id, "title":item.title, "reason":"Возврат", "keep":true, "value":"−3"}],
		"item_id":item.id, "metal_after":"4", "focus_after":{"id":"a","title":"Цель","missing_gold":0,"missing_metal":2},
		"count":1, "metal":3, "key":"restore", "message":"Вернуть?"}
	_bag.present(view)
	_check(screen._heading.text.contains("останется 4") and screen._hint.text.contains("2 металла"), "Проба должна показать остаток и нехватку")
	_check(screen._confirm.text.contains("3") and _calls.size() == 5, "Цена должна быть видна до возврата")
	screen._confirm.pressed.emit()
	screen._confirm.pressed.emit()
	_check(_calls.size() == 6 and _calls.back() == {"op":"sort_confirm", "key":"restore"}, "Возврат должен использовать свой ключ")
	view.erase("sort_offer")
	item.returned = true
	item.reason = "Уже возвращено"
	view.metal = "4"
	view.focus_id = item.id
	_bag.present(view)
	_check(screen._notice.text.contains(item.id) and screen._notice.text.contains("4") and not screen._hint.text.contains("Цель"), "Возврат должен показывать свежий остаток без прежней цели")
	var button: Button = screen._list.get_child(0).get_child(2)
	_check(button.disabled and screen._balance.text.contains("4"), "Повторный возврат должен быть заблокирован")
	screen.leave()
	_check(_bag._stage.visible and not screen.visible, "Экран должен вернуться в сумку")
	_check_receipt_rule()
	_bag.queue_free()
	if not _failed:
		print("GL_UI_AUTOMATIC_OK")
	quit(1 if _failed else 0)

func _check_receipt_rule() -> void:
	var receipt = preload("res://r02/receipt/receipt.tscn").instantiate()
	root.add_child(receipt)
	var calls := []
	receipt.keep_requested.connect(func(id: String, quality: String): calls.append([id, quality]))
	var item := {"id":"9007199254740993", "title":"Образец", "metal":1, "returned":false, "reason":"",
		"quality_key":"gray", "status":"missing", "by_quality":true, "missing_metal":1, "deadline":"До следующей отправки."}
	var result := {"room":3, "steps":"100", "seconds":"2", "won":true, "find_id":item.id, "return_info":item, "auto_metal":"1"}
	receipt.present(result)
	var note: Label = receipt.get_node("%Recovery")
	_check(note.text.contains("Не хватает металла · 1") and note.text.contains(item.deadline) and not receipt._keep.visible,
		"При нехватке нужны сумма и срок без перехода к правилу")
	item.returned = true
	item.reason = "Возвращено"
	item.status = "returned"
	item.deadline = ""
	result.auto_metal = ""
	result.find_id = "9007199254740992"
	receipt.present(result)
	_check(not receipt._keep.visible, "Чужая квитанция не должна предлагать правило")
	result.find_id = item.id
	receipt.present(result)
	receipt._keep.pressed.emit()
	receipt._keep.pressed.emit()
	_check(calls == [[item.id, "gray"]], "Из итога нужен точный строковый номер и цвет одной квитанции")
	receipt.queue_free()
	var view := {"rules":{"automatic":false, "gray":1, "green":2, "blue":1},
		"history":[item], "rows":[], "offer":null, "code":"ready", "message":"", "metal":"0"}
	_bag.open_recent([item.id])
	_bag.request_report(item.id, "gray")
	_bag.present(view)
	var screen := _bag._automatic
	_check(_calls.back() == {"op":"sort_preview", "automatic":false, "gray":0, "green":2, "blue":1},
		"Меняется только одна редкость без включения автоматики")
	view.sort_offer = {"rows":[], "count":0, "metal":0, "key":"test", "message":"Проба"}
	_bag.present(view)
	screen.leave()
	_check(_calls.back() == {"op":"bag"}, "Esc не должен отменять возврат или записывать правила")
	view.erase("sort_offer")
	_bag.present(view)
	_check(screen._menus[0].selected == 1 and screen._history[0].returned, "После отмены остаются сохранённые правила и возврат")
	screen._menus[1].select(0)
	screen._list.get_child(0).get_child(2).pressed.emit()
	_check(_calls.back().green == 2, "Проба из строки не должна сохранять черновик другой редкости")
	view.history = []
	view.sort_offer = {"rows":[], "count":0, "metal":0, "key":"stale", "message":"Проба"}
	_bag.present(view)
	_check(not screen._confirm.visible, "Без исходной квитанции нельзя подтверждать пробу")
