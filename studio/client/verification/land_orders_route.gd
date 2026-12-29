extends "res://verification/lands.gd"

const Cases := preload("res://verification/land_orders.gd")

func _run() -> void:
	create_timer(15).timeout.connect(func(): quit(1))
	view.handle_input_locally = true
	view.size_2d_override_stretch = true
	root.add_child(view)
	for width in [740, 1280]:
		for factor: float in [1.0, 1.25]:
			view.size = Vector2i(width, 720)
			view.size_2d_override = Vector2i(Vector2(view.size) / factor)
			sample = "%d × 720, %d%%" % [width, roundi(factor*100)]
			screen = Lands.new()
			view.add_child(screen)
			screen.requested.connect(func(request): requests.append(request))
			await _start()
			_refresh_overview()
			_interrupt()
			_rejected()
			_retry_on_map()
			_finish()
			screen.free()
	if not failed: print("GL_LAND_ORDERS_ROUTE_OK")
	quit(1 if failed else 0)

func _home(data: Dictionary, profile := "A") -> Dictionary:
	return {"campaign_id":profile, "lands":data, "gold":"45", "metal":"7"}

func _receive(data: Dictionary, ok := true) -> void:
	screen.receive({"page":"home", "ok":ok, "home":_home(data), "error":"Проверьте условия."})

func _start() -> void:
	screen.open(1)
	_check(requests.pop_front() == {"op":"lands"}, "Только чтение")
	_receive(fixture())
	_check(requests.pop_front().order.action == "settle", "Вход")
	_receive(fixture())
	_check(not screen._jobs.visible, "Без заказов входа нет")
	screen._refresh()
	requests.clear()
	_receive(Cases.offers())
	await _stage("Вход в заказы")
	screen._refresh()
	_check(requests.pop_front() == {"op":"lands"}, "Обзор не должен создавать запись")
	screen._jobs.grab_focus()
	_key(KEY_ENTER)
	_receive(Cases.offers())
	_check(is_instance_valid(screen._board) and requests.is_empty(), "Вход во время чтения")

func _refresh_overview() -> void:
	var board := screen._board
	board.choices[1].grab_focus()
	_key(KEY_ENTER)
	screen._refresh()
	_check(requests.pop_front() == {"op":"lands"}, "Обновление запаса")
	var next := Cases.offers()
	next.key = "fresh"
	next.plots[0].stock = "120"
	_receive(next)
	_check(screen._board == board and board.selected == 1 and board.choices[1].has_focus(), "Выбор и фокус должны сохраниться")
	board.action.pressed.emit()
	_check(is_instance_valid(board.confirmation), "Подтверждение")
	var old := board.confirmation
	next = next.duplicate(true)
	next.revision = "9007199254740995"
	next.key = "after-run"
	screen.sync_after_run(_home(next))
	old.action.pressed.emit()
	_check(screen._board.selected == 1 and not is_instance_valid(screen._board.confirmation)
		and requests.is_empty(), "После похода остаётся только свежий обзор")

func _send_once() -> Dictionary:
	screen._board.action.pressed.emit()
	var confirm := screen._board.confirmation.action
	confirm.pressed.emit()
	confirm.pressed.emit()
	_check(requests.size() == 1 and requests[0].order == {"action":"fulfill", "index":1},
		"Двойное подтверждение должно породить один приказ")
	return requests.pop_front()

func _interrupt() -> void:
	var call := _send_once()
	_check(call.key == "after-run" and call.revision == "9007199254740995", "Только последний ключ")
	var next := Cases.offers()
	next.key = "again"
	screen.sync_after_run(_home(next))
	_check(screen._board.selected == 1 and requests.is_empty() and not screen._board._notice.visible,
		"Окончание похода отменяет приказ без награды")

func _rejected() -> void:
	_send_once()
	_receive(Cases.offers(), false)
	_check(screen._retry.has_focus() and not is_instance_valid(screen._board), "Отказ и фокус обновления")
	screen._retry.pressed.emit()
	_check(requests.pop_front() == {"op":"lands"}, "При отказе только чтение")
	_receive(Cases.offers())
	_check(screen._board.selected == 1 and not screen._board._notice.visible and requests.is_empty(),
		"Отказ не должен повторять сдачу")

func _retry_on_map() -> void:
	_escape()
	screen._refresh()
	_check(requests.pop_front() == {"op":"lands"}, "Чтение с карты")
	_receive(Cases.offers(), false)
	screen._retry.pressed.emit()
	_check(requests.pop_front() == {"op":"lands"}, "Повтор чтения с карты")
	_receive(Cases.offers())
	_check(not is_instance_valid(screen._board) and requests.is_empty(),
		"Повтор чтения с карты не должен открывать закрытые заказы")
	screen._jobs.pressed.emit()

func _finish() -> void:
	_send_once()
	var paid := Cases.offers()
	paid.orders[1].completed = "1"
	_receive(paid)
	_check(screen._board.choices[1].has_focus() and screen._board._notice.visible, "Результат и фокус")
	_escape()
	_check(screen._jobs.has_focus() and screen._index == 1, "Esc возвращает к кнопке и выбранной земле")
	screen._jobs.pressed.emit()
	screen._board.action.pressed.emit()
	var old := screen._board.confirmation
	screen.sync_after_run(_home(paid, "B"))
	old.action.pressed.emit()
	_check(not is_instance_valid(screen._board) and screen._job == -1 and requests.is_empty(),
		"Смена кампании сбрасывает заказ и подтверждение")
