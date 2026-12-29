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
			await _refresh_overview()
			await _interrupt()
			_rejected()
			_retry_on_map()
			await _batch_conflict()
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
	board.action.grab_focus()
	_key(KEY_ENTER)
	_check(is_instance_valid(board.confirmation), "Подтверждение")
	var old := board.confirmation
	next = next.duplicate(true)
	next.revision = "9007199254740995"
	next.key = "after-run"
	screen.sync_after_run(_home(next))
	old.action.pressed.emit()
	_check(screen._board.selected == 1 and not is_instance_valid(screen._board.confirmation)
		and requests.is_empty(), "После похода остаётся только свежий обзор")
	await _interruption_message()
	_key(KEY_TAB)
	var focus := view.gui_get_focus_owner()
	_check(focus == screen._board.choices[2], "Tab должен перевести фокус после прерывания")
	next = next.duplicate(true)
	next.key = "guard"
	next.plots[0].stock = "125"
	screen._refresh()
	_check(requests.pop_front() == {"op":"lands"}, "Плановая проверка караула")
	_receive(next)
	_check(view.gui_get_focus_owner() == focus and _visible_message(),
		"Доход не должен перехватывать фокус или стирать пояснение")
	screen._board.action.grab_focus()
	_key(KEY_ENTER)
	_check(is_instance_valid(screen._board.confirmation), "Новая проверка должна открыться с клавиатуры")
	_escape()
	next = next.duplicate(true)
	next.key = "after-cancel"
	screen.sync_after_run(_home(next))
	_check(not _visible_message() and requests.is_empty(), "Явная отмена не должна выглядеть как прерывание")

func _visible_message() -> bool:
	var label := screen._board._recheck
	return label.is_visible_in_tree() and label.text.contains("Заказ не сдан") \
		and label.text.contains("Проверьте") and label.get_visible_line_count() == label.get_line_count()

func _interruption_message() -> void:
	await _stage("Возврат к заказу")
	var board := screen._board
	_check(_visible_message() and board.choices[1].has_focus() and board.selected == 1,
		"Нужно объяснить сброс подтверждения и вернуть фокус к заказу")
	_check(board.scroll.get_v_scroll_bar().max_value <= board.scroll.size.y + 1,
		"Пояснение и все действия должны помещаться без прокрутки")

func _send_once(count := 1) -> Dictionary:
	screen._board.action.pressed.emit()
	var confirm := screen._board.confirmation.action
	confirm.pressed.emit()
	confirm.pressed.emit()
	var expected := {"action":"fulfill", "index":1}
	if count > 1: expected = {"action":"fulfill_batch", "index":1, "count":count}
	_check(requests.size() == 1 and requests[0].order == expected,
		"Двойное подтверждение должно породить один приказ")
	return requests.pop_front()

func _interrupt() -> void:
	var call := _send_once()
	_check(call.key == "after-cancel" and call.revision == "9007199254740995", "Только последний ключ")
	var next := Cases.offers()
	next.key = "again"
	screen.sync_after_run(_home(next))
	await _interruption_message()
	for i in 2:
		next = next.duplicate(true)
		next.key = "run-%d" % i
		next.revision = str(10 + i)
		screen.sync_after_run(_home(next))
	await _interruption_message()
	_check(requests.is_empty() and screen._data.key == "run-1", "Последующие залы не должны повторять приказ и чтение")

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

func _batch_conflict() -> void:
	var stock := Cases.batches()
	stock.key = "warehouse"
	screen.sync_after_run(_home(stock))
	_key(KEY_END)
	_check(_send_once(95).key == stock.key, "Один приказ на выбранное количество")
	stock = stock.duplicate(true)
	stock.key = "run"
	screen.sync_after_run(_home(stock))
	await _interruption_message()
	_check(requests.is_empty() and screen._board.quantity == 95, "После похода остаётся только выбор количества")
	_check(_send_once(95).key == "run", "Новая проверка использует свежий ключ")
	var smaller := Cases.batches(2)
	smaller.key = "short"
	_receive(smaller, false)
	await _interruption_message()
	_check(requests.is_empty() and screen._board.quantity == 1 and screen._board._maximum.visible,
		"Отказ без частичной сдачи возвращает к свежему запасу")
	_key(KEY_PLUS)
	_check(_send_once(2).key == "short", "После отказа новое количество подтверждается отдельно")
	var paid := Cases.batches(2)
	paid.key = "paid"
	paid.orders[1].completed = "2"
	_receive(paid)
	await _stage("Партия сдана")
	var message := screen._board._notice
	_check(message.is_visible_in_tree() and message.text.contains("Золото +18") and screen._board.quantity == 1,
		"Результат показывает всю выплату, следующий выбор начинается с одного")
	paid = paid.duplicate(true)
	paid.key = "later"
	var home := _home(paid)
	home.gold = "57"
	screen.sync_after_run(home)
	_check(message.is_visible_in_tree() and requests.is_empty(), "Фоновый доход не должен скрывать результат")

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
