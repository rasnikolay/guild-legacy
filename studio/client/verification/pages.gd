extends SceneTree

const Gear := preload("res://r02/gear/gear.tscn")
const Forge := preload("res://r02/forge/forge.tscn")
const Progress := preload("res://r02/progress/progress.tscn")

var _viewport := SubViewport.new()
var _page
var _requests: Array[String] = []
var _closes := 0
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(12.0).timeout.connect(_timeout)
	_viewport.size = Vector2i(1280, 720)
	_viewport.handle_input_locally = true
	root.add_child(_viewport)
	_viewport.notify_mouse_entered()
	for check in [_gear, _find_retry, _follow_up, _forge, _progress]:
		_requests.clear()
		_closes = 0
		var completed: Variant = await check.call()
		_expect(completed == true, "Проверка должна завершиться полностью")
		_page.free()
	if not _failed:
		print("GL_STUDIO_PAGES_OK")
	quit(1 if _failed else 0)


func _open(scene: PackedScene) -> void:
	_page = scene.instantiate()
	_page.close_requested.connect(func(): _closes += 1)
	_viewport.add_child(_page)


func _gear() -> bool:
	_open(Gear)
	_page.equip_requested.connect(func(key: String): _requests.append("equip/" + key))
	_page.forge_requested.connect(func(key: String): _requests.append("forge/" + key))
	_page.pin_requested.connect(func(key: String, pinned: bool):
		_requests.append(("pin/" if pinned else "unpin/") + key))
	var a := _item("А", "k7", false)
	var b := _item("Б", "k8", true)
	_page.present(_slots(_item("В", "k9", false), [a, b]))
	await _settle()
	var equip := _action("Надеть")
	var notice: Label = _page.get_node("Board/Notice/Text")
	_click(equip)
	_expect(equip.disabled and notice.text == "Запрет А" and _requests.is_empty(),
			"Запрет на первой строке должен исключить замену при непустом ключе")
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_expect(equip.has_focus() and not equip.disabled and _requests.is_empty(),
			"Первый Enter на второй строке должен только выбрать действие")
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	_click(equip)
	_expect(equip.disabled and _requests == ["equip/k8"],
			"До ответа должна уйти ровно одна замена второй вещи")
	_page.show_error("Отказ А")
	_expect(notice.text == "Отказ А" and equip.has_focus() and not equip.disabled,
			"Отказ должен вернуть фокус на замену и показать причину")

	# Тот же экземпляр перемещён в начало списка, обновлены все ключи.
	_page.present(_slots(_item("В", "k3", false), [_item("Б", "k2", true), _item("А", "k1", false)]))
	await _settle()
	_key(KEY_ENTER)
	_expect(_requests == ["equip/k8", "equip/k2"],
			"Повтор после перестановки должен использовать новый ключ выбранной вещи")
	_page.present(_slots(_item("Б", "k4", false), [_item("А", "k5", false), _item("В", "k6", true)]))
	await _settle()
	_expect(_focused_item("Б") and equip.disabled, "После замены фокус должен перейти на надетое")
	_key(KEY_RIGHT)
	_expect(_focused_item("В"), "Вправо после замены должно выбрать прежнюю вещь")
	_click(_action("В кузницу"))
	_expect(_requests == ["equip/k8", "equip/k2", "forge/k6"],
			"Вход в кузницу должен передать ключ прежней вещи")
	_page.hide()
	_key(KEY_ESCAPE)
	_page.show()
	_page.present(_slots({}, [_item("В", "k0", true)]))
	await _settle()
	_expect(_action("В кузницу").has_focus() and _closes == 0,
			"Возврат должен восстановить фокус на кнопке входа")
	_click(_action("Закрепить"))
	_pending_exit(["equip/k8", "equip/k2", "forge/k6", "pin/k0"])

	_page.present(_slots({}, [_item("Г", "", true)]))
	_click(equip)
	_expect(equip.disabled and _action("Закрепить").disabled and _action("В кузницу").disabled
			and _requests.size() == 4, "Пустой ключ должен отключить даже разрешённые действия")
	_page.present(_slots({}, []))
	await _settle()
	_expect(equip.disabled and _action("Закрепить").disabled and _action("В кузницу").disabled
			and notice.text.is_empty(), "Пустое место не должно сохранять команды и текст вещи")
	return true


func _find_retry() -> bool:
	_open(Gear)
	const Trip := preload("res://r02/gear/find_trip.gd")
	var receipt := {"find_retry_enabled":true,"attempt_id":"9007199254740993","run_id":"8","won":true,
		"slots":["","2","","1",""],"find_id":"42","route_id":2,"difficulty":1}
	var origin: Dictionary = Trip.capture(receipt, "2")
	var retry := origin.duplicate(true)
	var old := _item("41", "old", true)
	var found := _item("42", "fresh", true)
	var view := _slots(old, [found])
	var worn := {"id":"41","owner_id":"2","title":"Старая","owner_name":"А","basic":12,"hp":30,
		"sets":["А · 1 · Первый","А · 2 · Второй"],"sharpen":{"allowed":true,"gold":4,"metal":2,
			"balance_after":{"gold":"3","metal":"0"},"basic":13,"hp":30}}
	var item := {"id":"42","owner_id":"","title":"Новая +0 №42 · свойство","owner_name":"Склад","basic":12,"hp":30,
		"sets":[],"sharpen":{"allowed":true,"gold":3,"metal":2,"balance_after":{"gold":"4","metal":"0"},"basic":13,"hp":30}}
	view.merge({"focus_id":"42","find_retry":retry,"hero_id":"2",
		"find_compare":{"hero_id":"2","focus_id":"42","worn_id":"41","items":[worn,item]}})
	_page.equip_requested.connect(func(key: String): _requests.append(key))
	_page.retry_requested.connect(func(): _requests.append("retry"))
	_page.present(view, origin)
	await _settle()
	var text: String = _page.get_node("Board/Details/Text").text
	_expect(text.contains("Первый") and text.contains("Второй") and _page._summary.text.contains("Останется · 4 золота")
			and _page._equip.has_focus() and _requests.is_empty(), "Находка и обе ссылки должны быть видны до явной смены")
	_expect(_page._summary.visible and _page._summary.text.contains("Надето №41") and _page._summary.text.contains("Если надеть №42")
			and _page._summary.text.contains("Заточить и надеть №42") and _page._summary.text.contains("останется на складе"),
			"Сводка должна различать надетое, примерку и отдельную заточку")
	_expect(text.contains("Выбрано · Новая +0 №42 · свойство") and text.find("Новая") < text.find("Старая"),
			"Выбранная находка должна идти первой с одним номером в заголовке")
	_page._equip.pressed.emit()
	_page._equip.pressed.emit()
	_expect(_requests == ["fresh"], "Надевание должно отправить свежий ключ один раз")
	view.slots[0] = {"worn":found,"items":[old]}
	item.owner_id = "2"
	item.owner_name = "А"
	view.find_compare.worn_id = "42"
	view.find_compare.items = [item]
	_page.present(view, origin)
	_expect(_page._summary.text.contains("Надето №42") and not _page._summary.text.contains("Если надеть"),
			"После надевания прежняя примерка должна исчезнуть")
	_expect(_page._retry.has_focus(), "После надевания нужен фокус на повторе без отправки")
	_page._retry.pressed.emit()
	_page._retry.pressed.emit()
	_expect(_requests == ["fresh","retry"], "Проверка повтора должна запрашиваться один раз")
	view.focus_id = "41"
	_page.present(view, origin)
	_expect(not _page._retry.visible and _page._equip.disabled and _page._forge.disabled, "Номер карточки должен совпадать с находкой")
	view.focus_id = "42"
	retry.reason = "Герой занят"
	_page.present(view, origin)
	_page._retry.pressed.emit()
	_expect(not _page._retry.visible and _page._notice.text == retry.reason and _requests.size() == 2,
		"При занятости остаётся возврат без повторной команды")
	for field in ["attempt_id","run_id","hero_id","item_id","route_id","difficulty","slots"]:
		var other := origin.duplicate(true)
		other[field] = ["2","","","1",""] if field == "slots" else "другая"
		view.find_retry = other
		_expect(not Trip.gear_problem(origin, view).is_empty(), "Подмена недопустима · " + field)
	for field in ["route_id", "difficulty"]:
		var changed := origin.duplicate(true)
		changed[field] += 1
		view.find_retry = changed
		_expect(not Trip.gear_problem(origin, view).is_empty(), "Подмена числа недопустима · " + field)
	_page._back.pressed.emit()
	_expect(_closes == 1, "Отмена должна вернуть итог без отката")
	return true


func _follow_up() -> bool:
	const Follow := preload("res://r02/progress/follow_up.gd")
	_open(Gear)
	var sent: Array[Dictionary] = []
	_page.loadout_requested.connect(func(command: Dictionary): sent.append(command))
	var before := ["№2", "№3", "", ""]
	var after := ["№2", "№4", "", ""]
	var save := {"name":"Б", "preset":1, "available":true, "same_items":false, "before":before,
		"after":after, "before_skills":"А", "after_skills":"Б"}
	var set_row := {"name":"Б", "skills":"А", "items":before, "save_key":"fresh", "save_reason":"", "apply_key":"", "reason":""}
	var other := set_row.duplicate(true)
	other.name = "А"
	var view := _slots(_item("2", "worn", true), [])
	view.hero_id = "1"
	view.loadouts = [other, set_row]
	var offer := {"key":"review", "name":"Б", "save":true, "before":before, "after":after, "before_skills":"А",
		"after_skills":"Б", "impact":{"hero_id":"1", "preset":"second", "name":"Б", "items":[]}}
	_page.present(view)
	await _settle()
	_page.review_save(view, "2", save)
	_expect(sent.is_empty(), "Смена героя должна исключить запрос записи набора")
	_page.review_save(view, "1", save)
	_expect(sent == [{"op":"loadout_preview","key":"fresh","name":"Б"}], "Проверка должна использовать новое предложение и прежнее имя")
	view.loadout_offer = offer
	_page.present(view)
	_expect(_page._sets._confirm.visible and _page._sets._back.has_focus(), "Полный просмотр должен открываться с фокусом на отмене")
	_page._sets.leave()
	_expect(sent.size() == 2 and sent.back() == {"op":"gear"}, "Отмена не должна записывать набор")
	view.erase("loadout_offer")
	_page.present(view)
	_page.review_save(view, "1", save)
	view.loadout_offer = offer.duplicate(true)
	view.loadout_offer.after[1] = "№5"
	_page.present(view)
	_page._sets._commit()
	_expect(sent.size() == 3 and not _page._sets._confirm.visible, "Смена вещи требует обновления и новой проверки")
	view.loadout_offer = offer.duplicate(true)
	view.loadout_offer.impact.preset = "first"
	_expect(not Follow.matches(view, "1", save), "Защита должна относиться к выбранному набору")
	return true


func _item(id: String, key: String, allowed: bool) -> Dictionary:
	return {
		"id": id, "key": key, "name": "Вещь " + id, "rank": "+0", "quality": "А",
		"color": "#9ce3b9", "source": "Проба", "stat": "10", "detail": "", "effect": "",
		"condition": "", "note": "" if allowed else "Запрет " + id, "metric": "", "comparison": [],
		"can_equip": allowed, "can_pin": true, "can_forge": true, "pinned": false,
	}


func _slots(worn: Dictionary, items: Array) -> Dictionary:
	var slots := [{"worn": worn, "items": items}]
	for i in 3:
		slots.append({"worn": {}, "items": []})
	return {"slots": slots, "reduced_motion": true}


func _focused_item(id: String) -> bool:
	var focus := _viewport.gui_get_focus_owner()
	return focus is Button and focus.tooltip_text.begins_with("Вещь " + id)


func _action(title: String) -> Button:
	# Кнопки на доске создаются динамически, без имён узлов.
	for child in _page.get_node("Board").get_children():
		if child is Button and child.text == title:
			return child
	_expect(false, "На доске должна быть кнопка «%s»" % title)
	return null


func _forge() -> bool:
	_open(Forge)
	_page.confirm_requested.connect(func(token: String): _requests.append(token))
	var review: Button = _page.get_node("Review")
	var confirm: Button = _page.get_node("Confirm")
	var back: Button = _page.get_node("Back")
	var message: Label = _page.get_node("Message")
	var view := {
		"name": "Вещь А", "quality": "А", "details": "Проба", "property": "",
		"sharpen": _offer("t7"), "salvage": _offer("t8"),
	}
	view.sharpen.allowed = false
	view.sharpen.reason = "Запрет Б"
	_page.present(view)
	await _settle()
	_expect(review.disabled and back.has_focus() and message.text == "Запрет Б",
			"Готовый запрет должен блокировать даже заполненное предложение")
	_click(review)
	_expect(not confirm.visible and _requests.is_empty(), "Запрет не должен открывать подтверждение")
	_click(_page.get_node("Sharpen"))
	_key(KEY_TAB)
	_key(KEY_ENTER)
	_expect(_page.get_node("Salvage").button_pressed and not review.disabled,
			"Tab и Enter должны открыть разрешённый режим")
	_key(KEY_TAB)
	_expect(review.has_focus(), "После выбора режима Tab должен вести к проверке")
	_key(KEY_ENTER)
	_expect(back.has_focus() and confirm.visible and not confirm.disabled and _requests.is_empty(),
			"Перед отправкой должен открыться отдельный шаг с фокусом на отмене")
	_key(KEY_ESCAPE)
	_expect(review.has_focus() and not confirm.visible and _closes == 0 and _requests.is_empty(),
			"Esc при просмотре итога должен отменить только подтверждение")
	_key(KEY_ENTER)
	_key(KEY_TAB)
	_key(KEY_ENTER)
	_click(confirm)
	_expect(confirm.disabled and _requests == ["t8"], "Подтверждение должно отправить второй ключ один раз")
	_page.show_error("Отказ Б")
	_click(review)
	_expect(message.text == "Отказ Б" and review.disabled and not confirm.visible,
			"После отказа использованный ключ не должен допускать повтор")
	view.id = "9007199254740993"
	view.sharpen = _offer("t9")
	view.sharpen.summary = "№9007199254740993 · Вещь А +0 → +1\nОстанется на складе · остаток · 4 золота, 0 металла"
	view.salvage = {"allowed": false, "reason": "Недоступно"}
	_page.present(view)
	await _settle()
	_click(review)
	_key(KEY_ESCAPE)
	_expect(review.has_focus() and not confirm.visible and _requests == ["t8"] and message.text == view.sharpen.summary,
			"Отмена заточки должна сохранить сводку без оплаты")
	_click(review)
	_click(confirm)
	_pending_exit(["t8", "t9"])
	return true


func _offer(token: String) -> Dictionary:
	return {
		"allowed": true, "token": token, "summary": "Итог для А", "confirm": "Применить",
		"consequence": "Изменение А", "resources": [["Ресурс", "2", "1", "1"]],
		"limit": "Предел 3", "context": "Проба", "stats": [["Ступень", "1", "2"]],
	}


func _progress() -> bool:
	_open(Progress)
	_page.choose_requested.connect(func(key: String): _requests.append(key))
	var first: Button = _page.get_node("%Option0")
	var second: Button = _page.get_node("%Option1")
	var apply: Button = _page.get_node("%Apply")
	var next: Label = _page.get_node("%Next")
	var view := {
		"hero_name": "А", "guild_name": "Б", "hero_level": 2, "guild_level": 3,
		"experience": "17", "fame": "41", "hint": "Проба", "unlocks": ["А", "", "Б"],
		"current": "", "options": [
			{"key": "p7", "effect": "Первый", "enabled": true},
			{"key": "p8", "effect": "Второй", "enabled": true},
		],
	}
	_page.present(view)
	await _settle()
	_expect(first.has_focus() and apply.disabled and _page.get_node("%Unlocks").text == "А\nБ",
			"До выбора должны быть видны только непустые строки и недоступно подтверждение")
	_key(KEY_RIGHT)
	_expect(second.has_focus(), "Стрелка должна перевести фокус на второй вариант")
	_key(KEY_ENTER)
	_expect(second.button_pressed and next.text == "Второй" and apply.has_focus() and _requests.is_empty(),
			"Enter должен показать сравнение и перевести фокус на подтверждение")
	# Не дожидаемся конца анимации сравнения.
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	_click(apply)
	_expect(_requests == ["p8"] and apply.disabled and _closes == 0,
			"Быстрый повтор не должен дублировать выбор или закрывать окно")
	_page.show_error("Отказ В")
	_expect(_page.get_node("%Message").text == "Отказ В" and next.text == "Второй"
			and second.button_pressed and apply.has_focus(), "Отказ должен сохранить сравнение для повтора")
	_key(KEY_ENTER)
	_expect(_requests == ["p8", "p8"], "После отказа повтор должен отправить тот же выбор")

	view.current = "Второй"
	view.options[1].enabled = false
	view.options[1].active = true
	view.options[0].enabled = false
	_page.present(view)
	await _settle()
	_click(first)
	_expect(first.disabled and second.disabled and apply.disabled and not second.button_pressed
			and _page.get_node("%Current").text == "Второй" and _requests == ["p8", "p8"],
			"При запрете снимок должен сбросить сравнение и исключить новую команду")
	view.options[0] = {"key": "p9", "effect": "Первый", "enabled": true}
	_page.present(view)
	_click(first)
	_click(apply)
	_pending_exit(["p8", "p8", "p9"])

	view.options = []
	view.current = ""
	view.hint = ""
	view.unlocks = ["", " "]
	_page.present(view)
	await _settle()
	_expect(_page.get_node("%Inactive").visible and _page.get_node("%Back").has_focus()
			and not apply.visible and _page.get_node("%Unlocks").text.is_empty(),
			"Без вариантов должен остаться выход без старых строк")
	_key(KEY_ENTER)
	_expect(_closes == 2 and _requests == ["p8", "p8", "p9"],
			"После повторного открытия Enter должен закрыть пустое окно без команды")
	return true


func _pending_exit(expected: Array) -> void:
	_expect(_requests == expected and _closes == 0, "До Esc должна уйти только ожидаемая команда")
	_key(KEY_ESCAPE)
	_expect(_closes == 1, "Первый Esc должен сразу запросить выход во время ожидания")
	_key(KEY_ESCAPE)
	_expect(_closes == 1 and _requests == expected,
			"Быстрый Esc при ожидании должен вызвать один выход без повтора команды")


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		_viewport.push_input(event, true)


func _click(button: Button) -> void:
	_expect(button.is_visible_in_tree(), "Кнопка для щелчка должна быть видна")
	var point := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	_viewport.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		_viewport.push_input(event, true)


func _settle() -> void:
	await process_frame
	await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error("%s · %s" % [_page.name, message])


func _timeout() -> void:
	_failed = true
	push_error("Проверка экранов не завершилась за 12 секунд")
	quit(1)
