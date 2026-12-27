extends SceneTree
# Изолированная библиотека с флагами engine,prototypes. Без доступа к хранилищу.
const Scene := preload("res://workshop/bench.tscn")

var _bench
var _folder := ""
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, why: String) -> bool:
	if not condition and not _failed:
		_failed = true
		push_error("%s. %s" % [why, _bench.failure if _bench else ""])
		quit(1)
	return condition


func _wait() -> void:
	for frame in 3:
		await process_frame


func _click(button: Button) -> bool:
	if not _check(is_instance_valid(button) and button.is_visible_in_tree() and not button.disabled,
			"Кнопка недоступна на этапе %s" % _bench.current):
		return false
	var where := button.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = where
	root.push_input(move, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = where
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)
	await _wait()
	return _check(_bench.failure.is_empty(), "Отказ после нажатия кнопки на этапе %s" % _bench.current)


func _capture(label: String) -> void:
	if _folder.is_empty():
		return
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(_folder.path_join(label + ".png")) == OK, "Снимок не сохранён")


func _fresh(button: Button) -> bool:
	var ticket: String = _bench.ticket
	if not await _click(button):
		return false
	return _check(_bench.ticket != ticket, "Действие не обновило экран %s" % _bench.current)


func _squad(screen) -> bool:
	if not await _fresh(screen.room.buttons.invite): return false
	if not await _fresh(screen.room.buttons.reopen): return false
	if not _check(_bench.view.body.roster.size()==2, "После чтения копии нет второго участника"): return false
	if not await _fresh(screen.room.buttons.exchange): return false
	if not _check(screen.page == "exchange", "Не открылась передача"): return false
	return await _fresh(screen.room._back)


func _party(screen) -> bool:
	if not await _click(screen._members[1]): return false
	if not await _click(screen._places[1]): return false
	if not await _fresh(screen._apply): return false
	await _capture("party")
	return _check(_bench.view.slots[1] != null and screen._apply.disabled
			and _bench.status.text.contains("Ходов"), "Не сохранены участник и результат встречи")


func _route(screen) -> bool:
	for step in 4:
		if _bench.screen == null: break
		if not await _click(screen._cards[0]): return false
		if step == 0: await _capture("route")
		if not await _fresh(screen._confirm): return false
	return _check(_bench.screen == null and not _bench.note.text.is_empty(), "Маршрут не завершён")


func _signals(screen) -> bool:
	var first: String = _bench.status.text
	if not await _click(screen._next): return false
	if not await _click(screen._next): return false
	if not _check(screen._index == 2, "Отчёт не дошёл до исхода"): return false
	if not await _fresh(_bench.more): return false
	await _capture("signals")
	return _check(first != _bench.status.text and screen._index == 0, "Повторён прежний отчёт")


func _groups(screen) -> bool:
	if not await _fresh(screen._actions[1]): return false
	if not _check(not _bench.view.report.is_empty(), "Нет отчёта после вмешательства"): return false
	var report: Dictionary = _bench.view.report.duplicate(true)
	await _capture("groups")
	for step in 2:
		var enabled: Array = screen._actions.filter(func(button): return not button.disabled)
		if not _check(not enabled.is_empty(), "Невозможно вернуть управление"): return false
		if not await _fresh(enabled[0]): return false
	return _check(_bench.view.report == report, "Отчёт изменился за время остановки")


func _hours(screen) -> bool:
	if not await _fresh(screen._available[1]): return false
	var view: Dictionary = _bench.view
	if not _check(view.metrics[0].value == "8 ч" and view.metrics[1].value == "240"
			and view.metrics[2].value == "720" and view.metrics[3].value == "2 ч",
			"Отчёт за десять часов не применил лимит"): return false
	await _capture("hours")
	if not await _fresh(screen._available[3]): return false
	if not _check(view.metrics==_bench.view.metrics and view.summary==_bench.view.summary,
			"При просмотре повторилось начисление"): return false
	if not await _fresh(screen._available[1]): return false
	if not _check(_bench.view.state.begins_with("Часы отстают") and view.metrics==_bench.view.metrics
			and view.summary==_bench.view.summary,
			"Откат часов изменил итог либо не показал причину"): return false
	if not await _fresh(screen._available[2]): return false
	return _check(_bench.view.actions.size()==2, "Остановка не завершила фоновый поход")


func _policy(screen) -> bool:
	var original: String = _bench.view.current
	if not await _fresh(screen._plans[0]): return false
	if not _check(_bench.view.current == original and _bench.view.plans[0].selected,
			"Предпросмотр применён без подтверждения"): return false
	await _capture("policy")
	if not await _fresh(screen._actions[0]): return false
	var changed: String = _bench.view.current
	if not _check(changed != original, "Не принята новая тактика"): return false
	var report: String = _bench.view.report
	if not await _fresh(screen._actions[1]): return false
	if not _check(_bench.view.current == changed and report != _bench.view.report,
			"Нет отдельного отчёта о разовом приказе"): return false
	if not await _fresh(screen._actions[0]): return false
	return _check(_bench.view.current == original, "Прежний порядок не восстановлен")


func _stock(screen) -> bool:
	if not await _fresh(screen._next): return false
	if not await _fresh(screen._previous): return false
	var before: String = _bench.ticket
	if not await _click(screen._review): return false
	if not await _click(screen._cancel): return false
	if not _check(before == _bench.ticket and not screen._modal.visible, "Отмена отправила подтверждение"): return false
	if not await _click(screen._review): return false
	if not await _fresh(screen._confirm): return false
	await _capture("stock")
	var balances: PackedStringArray = _bench.status.text.split(" · ")
	if not _check(balances.size() == 4, "Нет счётчиков после разбора"): return false
	if not await _fresh(screen._undo): return false
	var restored: PackedStringArray = _bench.status.text.split(" · ")
	return _check(restored.size() == 4 and restored[0].begins_with("Возвращена")
			and restored[1].get_slice(" ", 1).to_int() == balances[1].get_slice(" ", 1).to_int() + 1
			and restored[2].get_slice(" ", 1).to_int() < balances[2].get_slice(" ", 1).to_int()
			and restored[3].get_slice(" ", 2).to_int() == balances[3].get_slice(" ", 2).to_int() - 1,
			"Возврат предмета не подтверждён")


func _series(screen) -> bool:
	var view: Dictionary = _bench.view
	if not _check(view.panels.size()==2 and view.panels[0].outcomes.size()==20
			and view.panels[1].outcomes.size()==20 and screen._actions[4].disabled,
			"Неверная выборка или преждевременно открыт повтор"): return false
	await _capture("series")
	if not await _fresh(screen._actions[3]): return false
	if not _check(_bench.view.caption!=view.caption and _bench.view.state==view.state,
			"Пробы повлияли на зачёт"): return false
	for _fight in 3:
		if not await _fresh(screen._actions[1]): return false
	if not _check(_bench.view.actions[0].title=="До 2 побед", "Не открыт допуск к повтору"): return false
	if not await _fresh(screen._actions[0]): return false
	if not await _fresh(screen._actions[0]): return false
	if not _check(_bench.view.summary.contains("место занято"), "Преждевременная остановка"): return false
	if not await _fresh(screen._actions[0]): return false
	return _check(not _bench.view.summary.contains("место занято"), "Не освобождено место отряда")


func _action(title: String) -> int:
	for index in _bench.view.actions.size():
		if _bench.view.actions[index].title == title: return index
	_check(false,"Нет ожидаемого действия " + title)
	return -1


func _estate(screen) -> bool:
	var initial: Dictionary = _bench.view
	if not _check(initial.plots.size()==12 and not initial.plots[4].occupied, "Нет свободного места"): return false
	var index := _action("Библиотека")
	if index<0 or not await _fresh(screen._buttons[index]): return false
	if not _check(_bench.view.plots[4].occupied and _bench.view.funds == initial.funds,
			"Примерка не показала изменение бесплатно"): return false
	index = _action("Отменить")
	if index<0 or not await _fresh(screen._buttons[index]): return false
	if not _check(not _bench.view.plots[4].occupied and _bench.view.funds == initial.funds,
			"Отмена оставила постройку или изменила остатки"): return false
	index = _action("Библиотека")
	if index<0 or not await _fresh(screen._buttons[index]): return false
	index = _action("Подтвердить")
	if index<0 or not await _fresh(screen._buttons[index]): return false
	if not _check(_bench.view.plots[4].occupied and _bench.view.funds!=initial.funds,
			"Подтверждённая покупка не появилась на плане"): return false
	await _capture("estate")
	var plan = screen._plan
	var spot: Vector2 = plan.Halls.box(3).get_center()
	var mouse := InputEventMouseButton.new()
	mouse.position = plan.get_global_transform_with_canvas()*spot
	mouse.button_index = MOUSE_BUTTON_WHEEL_UP
	for pressed in [true, false]:
		mouse.pressed = pressed
		root.push_input(mouse, true)
	await _wait()
	if not _check(plan._zoom>1.0 and plan._index_at(spot)==3, "Приближение сдвинуло цель"): return false
	if not await _click(screen._reset): return false
	if not _check(plan._zoom==1.0, "Нет сброса после прокрутки"): return false
	var ticket: String = _bench.ticket
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = plan.get_global_transform_with_canvas()*spot
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event,true)
	await _wait()
	if not _check(_bench.ticket!=ticket and _bench.view.plots[3].selected and plan._zoom>1.0,
			"Щелчок по комнате не открыл крупный план"): return false
	await _capture("room")
	if not await _click(screen._reset): return false
	return _check(is_equal_approx(plan._zoom,1.0) and plan._offset==Vector2.ZERO,
			"Камера не вернулась к обзору %s / %s" % [plan._zoom,plan._offset])


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_folder = args[0]
		if not _check(_folder.is_absolute_path() and _folder.get_file().begins_with("gl-workshop-")
				and FileAccess.file_exists(_folder.path_join(".gl-test")), "Требуется тестовая папка"):
			return
	_bench = Scene.instantiate()
	root.add_child(_bench)
	await _wait()
	if not _check(_bench.backend != null, "Не подключён стенд"): return
	await _capture("menu")
	var cases := {"squad": _squad, "party": _party, "route": _route, "signals": _signals, "groups": _groups,
			"hours": _hours, "stock": _stock, "policy": _policy, "series": _series, "estate": _estate}
	if not _check(cases.keys()==_bench.buttons.keys(), "Покрыты не все сценарии стенда"): return
	for code: String in cases:
		if not await _fresh(_bench.buttons[code]): return
		if not _check(_bench.current == code and _bench.screen != null, "Не открыт экран " + code): return
		if not await cases[code].call(_bench.screen): return
		if _bench.screen != null and not await _click(_bench._back): return
		if not _check(_bench.ticket.is_empty() and _bench.menu.visible
				and _bench.buttons[code].has_focus(), "Не восстановлен фокус " + code): return
		print("GL_WORKSHOP_CASE_OK ", code)
	if not _failed:
		print("GL_WORKSHOP_OK")
		quit(0)
