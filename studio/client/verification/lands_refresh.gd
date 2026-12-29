extends "res://verification/lands.gd"

# Ответ на чтение выдаём после ввода, не полагаясь на скорость диска.
const PLOT := 2

func _run() -> void:
	create_timer(15).timeout.connect(func(): quit(1))
	view.handle_input_locally = true
	view.size_2d_override_stretch = true
	root.add_child(view)
	for small in [false, true]:
		view.size = Vector2i(740 if small else 1280, 720)
		view.size_2d_override = Vector2i(Vector2(view.size) / (1.25 if small else 1.0))
		sample = str(view.size)
		await _open()
		await _replace(Vector2(608, 675) if small else Vector2(1192, 684))
		_other_plot()
		_return_to_yard(small)
		screen.free()
		await _open(false)
		_cancel_selection()
		_return_to_yard(small)
		screen.free()
	await _open()
	_failed_read()
	_changed_guard()
	_invalidated_order()
	_payment()
	_changed_profile()
	_reset_route()
	screen.free()
	if not failed: print("GL_LANDS_REFRESH_OK")
	quit(1 if failed else 0)

func _open(detail := true) -> void:
	screen = Lands.new()
	view.add_child(screen)
	screen.requested.connect(func(request): requests.append(request))
	screen.open(PLOT if detail else -1)
	_check(requests.pop_front() == {"op":"lands"}, "Чтение при входе")
	var data := fixture()
	data.plots[PLOT].merge({"guard":"3", "guard_name":"Лев", "rate":"14", "owned":true}, true)
	_answer(data)
	_check(requests.pop_front().order.action == "settle", "Вход")
	_answer(data)
	for frame in 6: await process_frame
	if not detail:
		screen._map.marks[PLOT].grab_focus()
		_key(KEY_ENTER)
		_check(screen._index == PLOT and screen._map.detail < 0, "Выбор на обзоре земель")

func _answer(data: Dictionary, campaign := "one", ok := true) -> void:
	screen.receive({"page":"home", "ok":ok, "error":"Повторите чтение.",
		"home":{"campaign_id":campaign, "lands":data}})

func _begin_read() -> Dictionary:
	screen._refresh()
	_check(requests.pop_front() == {"op":"lands"} and screen._pending == "refresh", "Нужно фоновое чтение")
	var next := screen._data.duplicate(true)
	next.key += "x"
	return next

func _tap(pixel: Vector2) -> void:
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = pixel
		click.global_position = pixel
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		view.push_input(click)

func _replace(pixel: Vector2) -> void:
	var next := _begin_read()
	next.candidates[0].name = "Мария"
	_tap(pixel)
	_check(screen._guard.has_focus() and requests.is_empty(), "Щелчок по замене не должен отправлять приказ")
	_answer(next)
	await process_frame
	var dialog := screen._dialog
	_check(is_instance_valid(dialog), "Первый щелчок должен открыть гарнизон после чтения")
	if is_instance_valid(dialog):
		_check(dialog._choices[0].title.text == "Мария" and dialog.action.disabled,
			"Гарнизон должен открыться с новым составом без выбора")
		_escape()

func _other_plot() -> void:
	var next := _begin_read()
	screen._guard.pressed.emit()
	screen._map.marks[PLOT].grab_focus()
	_key(KEY_LEFT)
	_answer(next)
	_check(screen._index == 1 and screen._map.detail == 1 and screen._map.marks[1].has_focus()
			and not is_instance_valid(screen._dialog) and requests.is_empty(),
		"Переход к другой земле должен отменить ожидающее окно")

func _cancel_selection() -> void:
	var next := _begin_read()
	screen._improve.pressed.emit()
	_escape()
	_answer(next)
	_check(screen._index == -1 and not is_instance_valid(screen._dialog) and requests.is_empty(),
		"Esc должен отменить выбор и отложенное окно")

func _return_to_yard(small: bool) -> void:
	var next := _begin_read()
	if screen._map.detail >= 0:
		screen._improve.pressed.emit()
	if small: _tap(Vector2(98, 40))
	else: _escape()
	_answer(next)
	_check(requests == [{"op":"land", "key":next.key, "revision":next.revision, "order":{"action":"settle"}}],
		"Один ввод должен запросить выход со свежим ключом")
	requests.clear()
	_answer(next)
	_check(not screen.visible and not is_instance_valid(screen._dialog), "Выход должен отменить отложенное окно и закрыть экран после расчёта")

func _failed_read() -> void:
	var next := _begin_read()
	screen._guard.pressed.emit()
	_answer(next, "one", false)
	_check(screen._retry.has_focus() and not is_instance_valid(screen._dialog), "При отказе нужен явный повтор")
	screen._retry.pressed.emit()
	_check(requests.pop_front() == {"op":"lands"}, "Повтор должен только прочитать данные")
	_answer(next)
	_check(not is_instance_valid(screen._dialog) and requests.is_empty(), "Отказ должен отменить отложенное окно")

func _changed_guard() -> void:
	var next := _begin_read()
	screen._recall.pressed.emit()
	next.plots[PLOT].guard = "4"
	_answer(next)
	_check(not is_instance_valid(screen._dialog) and requests.is_empty(), "Новый караул нельзя отозвать старым выбором")

func _invalidated_order() -> void:
	screen._guard.pressed.emit()
	var dialog := screen._dialog
	dialog._choices[0].pressed.emit()
	var next := screen._data.duplicate(true)
	next.key = "updated"
	next.candidates[0].free = false
	_answer(next)
	dialog.action.pressed.emit()
	_check(not is_instance_valid(screen._dialog) and requests.is_empty(),
		"Старое подтверждение не должно назначить занятого героя по новому ключу")

func _payment() -> void:
	var next := _begin_read()
	screen._improve.pressed.emit()
	next.revision = "9007199254740994"
	next.plots[PLOT].can_upgrade = true
	_answer(next)
	var dialog := screen._dialog
	_check(is_instance_valid(dialog) and requests.is_empty(), "Чтение должно показать смету без оплаты")
	if not is_instance_valid(dialog): return
	dialog.action.pressed.emit()
	dialog.action.pressed.emit()
	_check(requests == [{"op":"land", "key":next.key, "revision":next.revision,
		"order":{"action":"upgrade", "index":PLOT}}], "Подтверждение должно оплатить свежую смету один раз")
	requests.clear()
	_answer(next)

func _changed_profile() -> void:
	var next := _begin_read()
	screen._back.pressed.emit()
	_answer(next, "two")
	_check(requests.is_empty() and not is_instance_valid(screen._dialog) and screen._index == -1,
		"При смене кампании не должно остаться старого выбора и записи")

func _reset_route() -> void:
	screen._map.marks[1].pressed.emit()
	var next := _begin_read()
	screen._guard.pressed.emit()
	screen.reset()
	_answer(next)
	_check(not screen.visible and not is_instance_valid(screen._dialog) and requests.is_empty(),
		"Ответ не должен вернуть закрытый экран")
