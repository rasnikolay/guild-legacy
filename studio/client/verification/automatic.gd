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
		"count":1, "metal":3, "key":"restore", "message":"Вернуть?"}
	_bag.present(view)
	_check(screen._confirm.text.contains("3") and _calls.size() == 5, "Цена должна быть видна до возврата")
	screen._confirm.pressed.emit()
	screen._confirm.pressed.emit()
	_check(_calls.size() == 6 and _calls.back() == {"op":"sort_confirm", "key":"restore"}, "Возврат должен использовать свой ключ")
	view.erase("sort_offer")
	item.returned = true
	item.reason = "Уже возвращено"
	view.metal = "4"
	_bag.present(view)
	var button: Button = screen._list.get_child(0).get_child(2)
	_check(button.disabled and screen._balance.text.contains("4"), "Повторный возврат должен быть заблокирован")
	screen.leave()
	_check(_bag._stage.visible and not screen.visible, "Экран должен вернуться в сумку")
	_bag.queue_free()
	if not _failed:
		print("GL_UI_AUTOMATIC_OK")
	quit(1 if _failed else 0)
