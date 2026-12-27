extends SceneTree

const Equipment := preload("res://features/equipment/equipment.tscn")
const EQUIPPED := {"id": "current", "name": "Клинок А", "damage": 10, "wide": false}

var _viewport := SubViewport.new()
var _screen
var _rows: VBoxContainer
var _scroll: ScrollContainer
var _equip: Button
var _cancel: Button
var _requests: Array[String] = []
var _closes := 0
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_viewport.size = Vector2i(1280, 720)
	_viewport.handle_input_locally = true
	root.add_child(_viewport)
	_viewport.notify_mouse_entered()
	for check in [_keyboard, _mouse, _exchange, _pending, _refresh, _outside, _pages, _empty]:
		_requests.clear()
		_closes = 0
		_screen = Equipment.instantiate()
		_viewport.add_child(_screen)
		_rows = _screen.get_node("%Rows")
		_scroll = _screen.get_node("%Storage")
		_equip = _screen.get_node("%Equip")
		_cancel = _screen.get_node("%Cancel")
		_screen.equip_requested.connect(func(id: String): _requests.append(id))
		_screen.close_requested.connect(func(): _closes += 1)
		_screen.present(EQUIPPED, _items())
		await _settle()
		await check.call()
		_screen.free()
	if not _failed:
		print("GL_EQUIPMENT_INPUT_OK")
	quit(1 if _failed else 0)


func _items(prefix := "item") -> Array:
	var items := []
	for i in 8:
		items.append({
			"id": "%s/%d" % [prefix, i], "name": "Клинок %d" % i,
			"damage": 8 + i, "wide": true, "delta": i - 2,
		})
	return items


func _keyboard() -> void:
	_expect(_selected(0), "При открытии должна быть выбрана первая строка")
	_key(KEY_DOWN)
	_expect(_selected(1) and _screen.get_node("%Change").text == "-1",
			"Стрелка вниз должна обновить сравнение")
	_key(KEY_UP)
	_expect(_selected(0), "Стрелка вверх должна вернуть первую строку")
	_key(KEY_TAB)
	_expect(_equip.has_focus(), "Tab со строки должен перейти на «Надеть»")
	_key(KEY_TAB)
	_expect(_cancel.has_focus(), "Tab с «Надеть» должен перейти на «Отмена»")
	_key(KEY_ENTER)
	_expect(_closes == 1 and _requests.is_empty(), "Отмена должна закрывать экран без замены")


func _mouse() -> void:
	# Прокручиваем весь список колёсиком, не меняя фокус клавиатурой.
	var before := -1
	while _scroll.scroll_vertical > before:
		before = _scroll.scroll_vertical
		_click(_scroll, MOUSE_BUTTON_WHEEL_DOWN)
	await _settle()
	_expect(_scroll.scroll_vertical > 0 and _selected(0), "Колесо не должно менять выбор")
	_click(_rows.get_child(7))
	_expect(_selected(7) and _requests.is_empty(), "Щелчок по строке должен только выбрать её")
	_click(_equip)
	_expect(_requests == ["item/7"], "Кнопка должна отправить ключ последней строки один раз")


func _exchange() -> void:
	await _select_seventh()
	var offset := _scroll.scroll_vertical
	_key(KEY_ENTER)
	_expect(_requests == ["item/6"], "Enter должен передать ключ седьмой строки один раз")
	var items := _items()
	var equipped: Dictionary = items[6]
	equipped.erase("delta")
	items[6] = EQUIPPED.duplicate()
	for item in items:
		item.delta = item.damage - equipped.damage
	_screen.present(equipped, items)
	await _settle()
	_expect(_selected(6) and _scroll.scroll_vertical == offset,
			"После обмена должны сохраниться строка и прокрутка")
	_expect(_screen.get_node("%EquippedName").text == equipped.name
			and _screen.get_node("%Change").text == "-4", "Сравнение должно учитывать обмен")
	_key(KEY_ENTER)
	_expect(_requests == ["item/6", "current"], "Повторный Enter должен вернуть прежний клинок")


func _pending() -> void:
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_click(_rows.get_child(0))
	_key(KEY_ENTER)
	_key(KEY_ESCAPE)
	_expect(_requests == ["item/1"] and _closes == 0 and _rows.get_child(1).button_pressed
			and _screen.get_node("%EquippedName").text == EQUIPPED.name,
			"До ответа должны быть заблокированы выбор, повторная замена и выход")
	_screen.show_error("Отказ")
	_expect(_selected(1) and not _equip.disabled and not _cancel.disabled,
			"После отказа должны вернуться фокус и доступ к кнопкам")
	_key(KEY_ESCAPE)
	_expect(_closes == 1 and _requests == ["item/1"], "Esc после отказа должен закрыть экран")


func _refresh() -> void:
	await _select_seventh()
	var offset := _scroll.scroll_vertical
	_key(KEY_ENTER)
	# Как в home.gd после отказа и перечитывания списка с новыми ключами.
	_screen.present(EQUIPPED, _items("fresh"))
	_screen.show_error("Отказ")
	await _settle()
	_expect(_selected(6) and _scroll.scroll_vertical == offset
			and _screen.get_node("%Message").text == "Отказ",
			"При обновлении ключей должны сохраниться позиция и сообщение об отказе")
	_key(KEY_ENTER)
	_expect(_requests == ["item/6", "fresh/6"], "Повтор должен использовать новый ключ")


func _outside() -> void:
	var other := Button.new()
	_viewport.add_child(other)
	other.grab_focus()
	_key(KEY_ENTER)
	_key(KEY_ESCAPE)
	_expect(_requests.is_empty() and _closes == 0,
			"При фокусе вне склада Enter и Esc не должны управлять складом")
	other.free()


func _pages() -> void:
	_key(KEY_DOWN)
	_screen.hide()
	_key(KEY_ENTER)
	_key(KEY_ESCAPE)
	_expect(_requests.is_empty() and _closes == 0, "Скрытая страница не должна принимать ввод")
	_screen.show()
	_screen.present(EQUIPPED, _items())
	_expect(_selected(1), "При возврате фокус должен вернуться на выбранную строку")
	_key(KEY_ESCAPE)
	_expect(_closes == 1 and _requests.is_empty(), "Esc должен закрыть страницу без замены")


func _empty() -> void:
	_screen.present(EQUIPPED, [])
	_expect(_cancel.has_focus() and _equip.disabled, "На пустом складе доступен только возврат")
	_key(KEY_ENTER)
	_expect(_closes == 1 and _requests.is_empty(), "Enter на пустом складе должен вернуть назад")


func _select_seventh() -> void:
	for step in 6:
		_key(KEY_DOWN)
		await _settle()
	_expect(_selected(6) and _scroll.scroll_vertical > 0, "Стрелки должны прокрутить склад до выбора")


func _selected(index: int) -> bool:
	var row: Button = _rows.get_child(index)
	return row.has_focus() and row.button_pressed and not row.disabled


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		_viewport.push_input(event, true)


func _click(control: Control, button := MOUSE_BUTTON_LEFT) -> void:
	var point := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	_viewport.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = button
		event.pressed = down
		_viewport.push_input(event, true)


func _settle() -> void:
	# Контейнеры применяют размеры и прокрутку отложенно.
	await process_frame
	await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failed = true
