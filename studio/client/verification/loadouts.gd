extends SceneTree

const Loadouts := preload("res://r02/gear/loadouts.gd")

var _screen := Loadouts.new()
var _calls: Array[Dictionary] = []
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, clue: String) -> void:
	if not condition:
		push_error(clue)
		_failed = true


func _run() -> void:
	root.add_child(_screen)
	_screen.requested.connect(func(request: Dictionary): _calls.append(request))
	var first := {"name":"Первый", "save_key":"save-a", "apply_key":"apply-a",
		"reason":"", "save_reason":"", "items":["Клинок №1", "—", "—", "—"], "skills":"Приём A"}
	var second := {"name":"Второй", "save_key":"save-b", "apply_key":"",
		"reason":"Пустой набор", "save_reason":"", "items":["—", "—", "—", "—"]}
	var view := {"loadouts":[first, second]}
	_screen.open(view.loadouts)
	_screen._tabs[1].pressed.emit()
	_check(_screen._apply.disabled and _screen._reason.text.contains(second.reason),
		"Пустой набор должен показать причину запрета")
	_screen._name.text = " Первый "
	_screen._name.text_changed.emit(_screen._name.text)
	_check(_screen._save.disabled, "Совпадающее имя не должно допускать сохранение")
	_screen._name.text = " Новый "
	_screen._name.text_changed.emit(_screen._name.text)
	_screen._save.pressed.emit()
	_check(_calls == [{"op":"loadout_preview", "key":"save-b", "name":"Новый"}],
		"Сохранение должно сначала запросить сравнение")
	view.loadout_offer = {"name":"Новый", "key":"old", "save":true, "before":second.items,
		"after":first.items, "before_skills":"", "after_skills":"Приём A"}
	view.loadout_offer.impact = {"items":[{"id":"9007199254740993", "title":"Клинок",
		"owner_before":"Герой", "owner_after":"Герой", "sets_before":["Первый"], "sets_after":["Первый", "Новый"]}]}
	_screen.present(view)
	_check(_screen._current.get_parsed_text().contains("№9007199254740993") and _screen._next.get_parsed_text().contains("Первый, Новый"),
		"Один экземпляр должен сохранить номер и обе ссылки после записи")
	_check(_screen._next.get_parsed_text().contains("Приём A"), "Сравнение должно включать приёмы")
	_screen.leave()
	_check(_calls.back() == {"op":"gear"}, "Отмена не должна применять набор")
	view.erase("loadout_offer")
	_screen.present(view)
	_screen._tabs[0].pressed.emit()
	_screen._apply.pressed.emit()
	_check(_calls.back() == {"op":"loadout_preview", "key":"apply-a"}, "Смена не должна передавать имя")
	view.loadout_offer = {"name":"Первый", "key":"fresh", "save":false,
		"before":second.items, "after":first.items}
	_screen.present(view)
	_screen._confirm.pressed.emit()
	_screen._confirm.pressed.emit()
	_check(_calls.size() == 4 and _calls.back() == {"op":"confirm", "key":"fresh"},
		"Подтверждение должно использовать новый ключ один раз")
	_screen.show_error("Условия изменились")
	_check(_screen._current.get_parsed_text().contains(first.name) and _screen._next.get_parsed_text().contains(second.name)
		and not _screen._confirm.visible and _screen._apply.has_focus(), "После отказа нужны оба набора и обновление")
	_screen._apply.pressed.emit()
	_check(_calls.back() == {"op":"gear"}, "Обновление не должно повторять оплату или применение")
	_screen.queue_free()
	quit(1 if _failed else 0)
