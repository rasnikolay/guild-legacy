extends "res://verification/pages.gd"

const SLOT := 1
const TOTAL := 103
const LIMIT := 48
const MAX_FRAMES := 90

var _frames := 0
var _errors := InputErrors.new()


# Ошибка обработчика ввода может не прервать вызывающий сценарий.
class InputErrors extends Logger:
	var failed := false

	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify,
			error_type, _script_backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			failed = true


func _initialize() -> void:
	OS.add_logger(_errors)
	process_frame.connect(_count_frame)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _count_frame() -> void:
	_frames += 1
	if _frames >= MAX_FRAMES:
		_failed = true
		push_error("Проверка склада превысила лимит кадров")
		quit(1)


func _run() -> void:
	_viewport.size = Vector2i(1280, 720)
	_viewport.handle_input_locally = true
	root.add_child(_viewport)
	_viewport.notify_mouse_entered()
	for check in [_arrows, _page_keys, _ends, _buttons, _selection, _empty, _retry]:
		_requests.clear()
		_closes = 0
		_open(Gear)
		_page.page_requested.connect(func(slot: int, index: int):
			_requests.append("%d/%d" % [slot, index]))
		_page.equip_requested.connect(func(key: String): _requests.append("equip/" + key))
		_page.present(_part(0))
		await _settle()
		_key(KEY_DOWN)
		_key(KEY_RIGHT)
		_expect(_focused_item(_id(0)) and _requests.is_empty(),
				"Вправо со второго места должно выбрать первую вещь без запроса")
		var completed: Variant = await check.call()
		_expect(completed == true and _closes == 0,
				"Сценарий %s должен завершиться без выхода" % check.get_method())
		_page.free()
	if _failed or _errors.failed:
		quit(1)
	else:
		print("GL_PAGING_OK")
		quit(0)


func _id(index: int) -> String:
	# Соседние u128 нельзя различить после преобразования в float.
	return "340282366920938463463374607431768211%03d" % index


func _part(start: int) -> Dictionary:
	var view := _slots({}, [])
	var items := []
	for index in range(start, mini(start + LIMIT, TOTAL)):
		items.append(_item(_id(index), "k%d" % index, true))
	view.slots[SLOT] = {"worn": {}, "items": items, "start": start, "total": TOTAL}
	return view


func _answer(start: int, index: int) -> void:
	var sent := _requests.size()
	var view := _part(start)
	view.page_slot = SLOT
	view.page_index = index
	_page.present(view)
	await _settle()
	_expect(_requests.size() == sent, "Получение части не должно вызывать новый запрос")
	_expect(_focused_item(_id(index)), "Ответ должен выбрать позицию %d" % index)


func _send_key(code: Key, pressed: bool, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	event.echo = echo
	_viewport.push_input(event, true)


func _arrows() -> bool:
	_send_key(KEY_DOWN, true)
	for i in 46:
		_send_key(KEY_DOWN, true, true)
	_expect(_focused_item(_id(47)) and _requests.is_empty(),
			"Удержание стрелки до конца первой части не должно отправлять запрос")
	_send_key(KEY_DOWN, true, true)
	await process_frame
	_send_key(KEY_DOWN, true, true)
	_expect(_requests == ["1/48"], "На границе должен уйти один запрос следующей вещи")
	await _answer(48, 48)
	_send_key(KEY_DOWN, true, true)
	_send_key(KEY_DOWN, false)
	_expect(_focused_item(_id(49)) and _requests == ["1/48"],
			"После ответа удерживаемая стрелка должна продолжить движение со строки 48")
	_key(KEY_UP)
	_key(KEY_UP)
	_expect(_requests == ["1/48", "1/47"], "Вверх с начала части должно запросить позицию 47")
	await _answer(0, 47)
	return true


func _page_keys() -> bool:
	_send_key(KEY_PAGEDOWN, true)
	_send_key(KEY_PAGEDOWN, true, true)
	_expect(_requests == ["1/48"], "PgDn должен запросить начало следующей части один раз")
	await _answer(48, 48)
	_send_key(KEY_PAGEDOWN, true, true)
	_send_key(KEY_PAGEDOWN, false)
	_expect(_requests == ["1/48"] and _focused_item(_id(48)),
			"Автоповтор PgDn после ответа не должен пропустить часть")
	_key(KEY_PAGEUP)
	_expect(_requests == ["1/48", "1/47"], "PgUp должен запросить конец предыдущей части")
	await _answer(0, 47)
	return true


func _ends() -> bool:
	_key(KEY_END)
	_expect(_requests == ["1/102"], "End должен запросить последнюю из 103 вещей")
	await _answer(96, 102)
	_key(KEY_DOWN)
	_expect(_focused_item(_id(102)) and _requests.size() == 1,
			"Стрелка вниз на последней вещи не должна выходить за конец склада")
	_key(KEY_HOME)
	_expect(_requests == ["1/102", "1/0"], "Home должен запросить начало склада")
	await _answer(0, 0)
	return true


func _buttons() -> bool:
	var prev := _action("«")
	var next := _action("»")
	_expect(prev.visible and prev.disabled and not next.disabled,
			"В начале должна быть доступна только следующая часть")
	_click(next)
	_click(next)
	_expect(prev.disabled and next.disabled and _requests == ["1/48"],
			"Двойной щелчок должен запросить одну часть и заблокировать перелистывание")
	await _answer(48, 48)
	_expect(not prev.disabled and not next.disabled, "В середине должны быть доступны обе кнопки")
	_click(next)
	_expect(_requests == ["1/48", "1/96"], "Второй переход должен запросить неполную часть")
	await _answer(96, 96)
	_expect(not prev.disabled and next.disabled, "В конце должна быть доступна только предыдущая часть")
	_click(prev)
	_click(prev)
	_expect(_requests == ["1/48", "1/96", "1/95"], "Возврат должен один раз запросить позицию 95")
	await _answer(48, 95)
	return true


func _selection() -> bool:
	_key(KEY_PAGEDOWN)
	var view := _part(48)
	view.page_slot = SLOT
	view.page_index = 48
	view.focus_id = _id(73)
	_page.present(view)
	await _settle()
	_expect(_focused_item(_id(73)) and _requests == ["1/48"],
			"Явный строковый ID должен иметь приоритет над индексом ответа")
	var updated := _part(48)
	updated.slots[SLOT].items[73 - 48].key = "fresh"
	updated.slots[SLOT].items.reverse()
	_page.present(updated)
	await _settle()
	_expect(_focused_item(_id(73)), "После перестановки выбор должен следовать за тем же ID")
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	_expect(_requests == ["1/48", "equip/fresh"], "Замена должна использовать новый ключ выбранной вещи")
	return true


func _empty() -> bool:
	_key(KEY_PAGEDOWN)
	var view := _slots({}, [])
	view.slots[SLOT] = {"worn": {}, "items": [], "start": 0, "total": 0}
	view.page_slot = SLOT
	view.page_index = 0
	_page.present(view)
	await _settle()
	var focus := _viewport.gui_get_focus_owner()
	_expect(focus is Button and focus.tooltip_text == "Нагрудник" and not _action("«").visible
			and not _action("»").visible and _action("Надеть").disabled
			and _action("Закрепить").disabled and _action("В кузницу").disabled,
			"Пустой ответ должен вернуть фокус на место и убрать действия с вещами")
	for child in _page.get_node("Board").get_children():
		if child is Button and child.tooltip_text.begins_with("Вещь "):
			_expect(not child.visible, "На пустом складе не должны оставаться старые строки")
	_key(KEY_RIGHT)
	_key(KEY_PAGEDOWN)
	_expect(_requests == ["1/48"], "Пустой результат не должен вызывать новые запросы")
	return true


func _retry() -> bool:
	_key(KEY_PAGEDOWN)
	_page.show_error("Отказ")
	await _settle()
	var notice: Label = _page.get_node("Board/Notice/Text")
	_expect(notice.text == "Отказ" and _focused_item(_id(0)) and not _action("»").disabled
			and _requests == ["1/48"], "Ошибка должна вернуть управление без повторного запроса")
	_key(KEY_PAGEDOWN)
	_expect(_requests == ["1/48", "1/48"], "После ошибки должен пройти явный повтор")
	await _answer(48, 48)
	_expect(notice.text.is_empty(), "Успешный ответ должен убрать текст ошибки")
	return true
