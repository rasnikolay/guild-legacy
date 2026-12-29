extends "res://verification/lands.gd"

# Условные ответы выдаются вручную, в том числе между нажатием и обновлением.
var returns: Array[int] = []

func _run() -> void:
	create_timer(15).timeout.connect(func(): quit(1))
	view.handle_input_locally = true
	view.size_2d_override_stretch = true
	root.add_child(view)
	for width in [1280, 740]:
		view.size = Vector2i(width, 720)
		view.size_2d_override = Vector2i(Vector2(view.size) / (1.25 if width == 740 else 1.0))
		sample = str(view.size)
		screen = Lands.new()
		view.add_child(screen)
		screen.requested.connect(func(request): requests.append(request))
		screen.world_plot_selected.connect(func(index): returns.append(index))
		screen.closed.connect(func(): returns.append(-1))
		_open()
		await _browse()
		_cancel()
		await _assign()
		await _replace()
		await _recall()
		await _changed_guard()
		_leave()
		_other_origins()
		screen.free()
	if not failed: print("GL_PLOT_DETAIL_OK")
	quit(1 if failed else 0)

func _open(world := true, construction := false) -> void:
	screen.open(0, construction)
	if world: screen.return_to_world()
	_check(requests.pop_front() == {"op":"lands"}, "При входе нужно чтение")
	_reply(fixture())
	_check(requests.pop_front().order == {"action":"settle"}, "Расчёт при входе")
	_reply(fixture())

func _detail(index: int, state: String) -> void:
	for frame in 4: await process_frame
	var map := screen._map
	var mark := map.marks[index]
	var plot: Dictionary = screen._data.plots[index]
	_check(screen._index == index and map.detail == index and mark.has_focus()
		and map.marks.filter(func(button): return button.visible) == [mark],
		"На карте должна остаться только выбранная метка с фокусом")
	_check(screen._title.text == plot.resource_name and mark.tooltip_text.contains(plot.name)
		and mark.tooltip_text.contains(plot.resource_name) and screen._guard.tooltip_text.contains(plot.name)
		and screen._improve.tooltip_text.contains(plot.name), "Подсказки должны соответствовать участку")
	_check(mark.find_children("*", "Label", true, false).any(func(label): return label.text.contains(state))
		and mark.accessibility_name.contains(state), "Метка должна показать " + state)
	_check(not screen._stock._rates[index].visible, "Верхняя строка должна показывать только запас")
	if plot.guard == "":
		_check(not mark.accessibility_name.contains("· 0/мин") and screen._status.text == "При охране +%s/мин" % plot.base_rate,
			"Без караула должна быть видна ожидаемая добыча")
	else:
		var stock := screen._stock.get_child(index)
		_check(stock.tooltip_text.contains("+%s/мин" % plot.rate) and stock.accessibility_name == stock.tooltip_text,
			"В подсказке запаса должен оставаться текущий доход")
		if plot.upgraded_rate != plot.base_rate:
			_check(screen._status.text == "После улучшения +%s/мин" % plot.upgraded_rate,
				"Внизу должна быть ожидаемая добыча после улучшения")
		else:
			_check(screen._status.text.contains("отзыве"), "После улучшения должно быть видно последствие отзыва")
	_check(map.get_global_rect().encloses(mark.get_global_rect()), "Метка должна помещаться на карте")
	for node in screen.find_children("*", "Control", true, false):
		if node.is_visible_in_tree() and (node is Label or node is Button):
			_check(screen.get_global_rect().grow(1).encloses(node.get_global_rect()), "За краем окна · " + node.text)

func _browse() -> void:
	await _detail(0, "Наша · без охраны")
	_key(KEY_END)
	await _detail(5, "Свободна")
	_key(KEY_LEFT)
	await _detail(4, "Свободна")
	_key(KEY_ENTER)
	_key(KEY_UP)
	_check(screen._map.marks[4].has_focus(), "Из действий нужно вернуться и к крайней метке")
	_key(KEY_HOME)
	_key(KEY_RIGHT)
	screen._refresh()
	_check(requests.pop_front() == {"op":"lands"}, "Стрелки не должны отправлять приказы")
	screen._guard.pressed.emit()
	_key(KEY_RIGHT)
	_reply(fixture())
	await _detail(2, "Свободна")
	_check(not is_instance_valid(screen._dialog) and requests.is_empty(), "Смена участка должна отменить отложенный переход")

func _cancel() -> void:
	_key(KEY_ENTER)
	_check(screen._guard.has_focus(), "Метка должна вести к назначению")
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	_escape()
	_check(screen._guard.has_focus() and screen._map.detail == 2 and requests.is_empty(),
		"Отмена должна вернуть фокус без назначения")
	_key(KEY_UP)
	_check(screen._map.marks[2].has_focus(), "Из действий стрелка вверх должна вернуть фокус метке")

func _assign() -> void:
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	screen._dialog.action.grab_focus()
	_key(KEY_ENTER)
	_check(requests.pop_front().order == {"action":"assign", "index":2, "id":"2"}, "Назначение на выбранный участок")
	var next := fixture()
	next.plots[2].merge({"guard":"2", "guard_name":"Арина", "owned":true, "rate":"17"}, true)
	next.candidates[0].free = false
	next.candidates.append({"name":"Лев", "id":"3", "free":true, "in_line":false, "reason":""})
	next.recruits.clear()
	_reply(next)
	await _detail(2, "Арина · +17/мин")
	_check(screen._recall.visible and screen._recall.tooltip_text.contains("Арина")
		and screen._guard.text == "Заменить", "После назначения должны быть доступны отзыв и замена")

func _replace() -> void:
	for node in [screen._map.marks[2], screen._guard]:
		for down in [true, false]:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = node.get_global_rect().get_center()
			click.pressed = down
			view.push_input(click, true)
	_key(KEY_ENTER)
	screen._dialog.action.grab_focus()
	_key(KEY_ENTER)
	_check(requests.pop_front().order == {"action":"assign", "index":2, "id":"3"}, "Замена должна назначить другого защитника")
	var next := screen._data.duplicate(true)
	next.plots[2].merge({"guard":"3", "guard_name":"Лев"}, true)
	_reply(next)
	await _detail(2, "Арина → Лев · +17/мин")

func _recall() -> void:
	_key(KEY_ENTER)
	_key(KEY_LEFT)
	_check(screen._recall.has_focus(), "В строке действий стрелки должны перемещать фокус")
	_key(KEY_ENTER)
	_escape()
	_check(screen._recall.has_focus() and requests.is_empty(), "Отмена отзыва должна оставить караул")
	_key(KEY_ENTER)
	screen._dialog.action.grab_focus()
	_key(KEY_ENTER)
	_check(requests.pop_front().order == {"action":"recall", "index":2}, "Отзыв с выбранного участка")
	var next := fixture()
	next.plots[2].owned = true
	_reply(next)
	await _detail(2, "Караул снят · Лев")
	_check(not screen._recall.visible and screen._guard.text == "Назначить", "Повторный отзыв должен исчезнуть")
	_key(KEY_LEFT)
	_key(KEY_RIGHT)
	await _detail(2, "Наша · без охраны")

func _changed_guard() -> void:
	var next := screen._data.duplicate(true)
	next.plots[2].merge({"guard":"2", "guard_name":"Арина", "rate":"21", "base_rate":"21"}, true)
	screen.sync_after_run({"lands":next.merged({"key":"updated"}, true)})
	await _detail(2, "Арина · +21/мин")
	screen._recall.grab_focus()
	_key(KEY_ENTER)
	screen.sync_after_run({"lands":fixture().merged({"key":"later"}, true)})
	_check(not is_instance_valid(screen._dialog) and requests.is_empty(), "Старый отзыв не должен примениться после обновления")
	await _detail(2, "Свободна")

func _leave() -> void:
	screen._refresh()
	_check(requests.pop_front() == {"op":"lands"}, "Фоновое чтение перед выходом")
	_escape()
	var next := fixture()
	next.key = "fresh"
	_reply(next)
	_check(requests.pop_front() == {"op":"land", "key":"fresh", "revision":next.revision,
		"order":{"action":"settle"}} and returns.is_empty(), "Esc должен дождаться расчёта по свежему ключу")
	_reply(next)
	_check(returns == [2, -1] and not screen.visible, "Перед закрытием карта должна получить последний участок")
	returns.clear()

func _other_origins() -> void:
	for construction in [false, true]:
		_open(false, construction)
		_check(screen._back.text.ends_with("К стройке" if construction else "Во двор"), "Прежний адрес возврата")
		_escape()
		_check(requests.pop_front().order == {"action":"settle"}, "Расчёт при выходе")
		_reply(fixture())
		_check(returns == [-1], "Вход по ресурсу или из стройки не должен менять общую карту")
		returns.clear()
	_open()
	_key(KEY_END)
	screen.reset()
	_check(returns.is_empty() and not screen.visible and requests.is_empty(), "Сброс не должен переносить выбор на карту")
