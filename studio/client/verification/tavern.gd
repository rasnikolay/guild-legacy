extends SceneTree

# Изолированный Control с той же очередью команд, что у двора.
const Tavern := preload("res://studio/tavern/tavern.gd")
const Room := preload("res://studio/design/room.gd")
var bridge: Object
var screen: Tavern
var queue: Array[Dictionary] = []
var failed := false
var viewport := SubViewport.new()


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, clue: String) -> bool:
	if not condition:
		failed = true
		push_error(clue)
	return condition


func _request(command: Dictionary, expected := true) -> Dictionary:
	if not _check(bridge.submit(JSON.stringify(command)), "Команда " + command.op): return {}
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		var raw: String = bridge.poll()
		if raw.is_empty():
			OS.delay_msec(1)
			continue
		var answer: Variant = JSON.parse_string(raw)
		if _check(answer is Dictionary and answer.get("ok") == expected, "Ответ " + command.op):
			return answer
		return {}
	_check(false, "Срок ответа " + command.op)
	return {}


func _run() -> void:
	var home := OS.get_environment("HOME")
	var saves := OS.get_user_data_dir().path_join("tavern-%d" % Time.get_ticks_usec())
	if DisplayServer.get_name() != "headless" or AudioServer.get_driver_name() != "Dummy" \
			or not home.begins_with("/private/tmp/gl-") or OS.get_environment("CFFIXED_USER_HOME") != home \
			or not saves.begins_with(home + "/") or saves != saves.simplify_path() \
			or DirAccess.dir_exists_absolute(saves) or DirAccess.make_dir_absolute(saves) != OK:
		push_error("Нужен изолированный HOME и новый каталог.")
		quit(1)
		return
	create_timer(25).timeout.connect(func(): quit(1))
	bridge = ClassDB.instantiate(&"GuildStudio")
	var init := {"op":"init", "root":saves.path_join("r02-studio-v4")}
	var start := _request(init)
	if start.is_empty():
		quit(1)
		return
	viewport.size = Vector2i(1280,720)
	root.add_child(viewport)
	screen = Tavern.new()
	viewport.add_child(screen)
	screen.requested.connect(func(command): queue.append(command))
	screen.open({"storage_hold":true})
	screen.open({"away_pending":true})
	_check(not screen.visible and queue.is_empty(), "До разбора состояния кампании вход должен быть закрыт")
	screen.open(start.home)
	if not _check(queue == [{"op":"lands"}], "Вход должен только прочитать список"):
		quit(1)
		return
	var initial := _request(queue.pop_front())
	if initial.is_empty() or not screen.receive(initial):
		quit(1)
		return
	await _layout()
	if not _guardrails(initial.home):
		quit(1)
		return
	var joined := _hire()
	if joined.is_empty() or not _duties(joined):
		quit(1)
		return
	bridge = ClassDB.instantiate(&"GuildStudio")
	var again := _request(init)
	_check(again.get("home",{}).get("lands",{}).get("candidates",[]).size() == 1, "Повторный вход должен сохранить найм")
	screen.reset()
	var original := root.content_scale_size
	var actual := Tavern.new()
	root.add_child(actual)
	actual.open(again.home)
	actual.reset()
	_check(original == root.content_scale_size, "Выход должен восстановить холст двора")
	if not failed: print("GL_TAVERN_OK")
	quit(1 if failed else 0)


func _frames() -> void:
	for i in 5: await process_frame


func _layout() -> void:
	var hall := screen._hall
	var panel := screen._roster
	for size in [Vector2i(1280,720), Vector2i(740,720), Vector2i(1024,576), Vector2i(592,576)]:
		viewport.size = size
		await _frames()
		var issues := Room.check(screen.size, screen._header.get_rect(), hall.get_rect(), panel.get_rect())
		_check(screen.size == Vector2(size) and issues.is_empty(), "Композиция %s %s" % [size, issues])
		_check(hall.hostess.visible and hall.table.visible, "Видимость меток %s" % size)
		_check(panel._scroll.get_h_scroll_bar().max_value <= panel._scroll.size.x + 1, "Ширина списка %s" % size)
		_check(panel.get_global_rect().encloses(panel.hire.get_global_rect()), "Видимость найма %s" % size)
		var buttons: Array[Button] = []
		for button: Button in screen.find_children("*","Button",true,false):
			if not button.is_visible_in_tree(): continue
			var rect := button.get_global_rect()
			_check(screen.get_rect().grow(1).encloses(rect), "Действие за краем %s %s" % [size, button.text])
			for other in buttons:
				_check(not rect.intersects(other.get_global_rect()), "Пересечение кнопок %s %s %s" % [size, button.text, other.text])
			buttons.append(button)
		hall.inspect.pressed.emit()
		await _frames()
		_check(hall.size.x == size.x and not panel.visible and not hall.hostess.visible and not hall.table.visible \
				and hall.inspect.has_focus() and screen._back.is_visible_in_tree(), "Осмотр должен открыть панораму %s" % size)
		var extent := hall._picture.size
		hall.closer.pressed.emit()
		_check(hall._picture.size.x > extent.x, "Приближение должно менять панораму")
		var escape := InputEventKey.new()
		escape.pressed = true
		escape.keycode = KEY_ESCAPE
		screen._input(escape)
		_check(panel.visible and hall.inspect.has_focus(), "Esc должен вернуть панель и фокус")
		panel.hire.pressed.emit()
		await _frames()
		if _check(is_instance_valid(screen._dialog), "Окно проверки найма"):
			_check(screen.get_rect().encloses(screen._dialog.sheet.get_rect()), "Границы диалога %s" % size)
			screen._dialog.cancel.pressed.emit()
			_check(panel.hire.has_focus() and queue.is_empty(), "Отмена должна вернуть фокус без записи")


func _guardrails(home: Dictionary) -> bool:
	var panel := screen._roster
	screen._hall.table.pressed.emit()
	_check(not screen._guest and not panel.hire.visible, "Пустой состав должен скрыть найм")
	screen._hall.hostess.pressed.emit()
	panel.hire.pressed.emit()
	var stale := screen._dialog
	var fresh := _request({"op":"lands"})
	if fresh.is_empty(): return false
	screen.refresh_live(fresh.home)
	stale.action.pressed.emit()
	_check(queue.is_empty() and not is_instance_valid(screen._dialog), "Новый ключ должен снять подтверждение")
	panel.hire.pressed.emit()
	screen._dialog.action.pressed.emit()
	var moved: Dictionary = fresh.home.duplicate(true)
	moved.revision = str(int(moved.revision) + 1)
	moved.lands.revision = moved.revision
	if screen.refresh_live(moved): queue.clear()
	_check(queue.is_empty() and screen._pending.is_empty(), "Смена ревизии должна отменить отложенный приказ")
	panel.hire.pressed.emit()
	screen._dialog.action.pressed.emit()
	queue.clear()
	_check(not screen.receive({"page":"saves","view":{"preview":{}}}) and not screen.visible and queue.is_empty(),
			"Подтверждение новой версии принадлежит списку кампаний")
	screen.open(home)
	queue.clear()
	var other: Dictionary = fresh.home.duplicate(true)
	other.campaign_id += "-other"
	_check(not screen.receive({"ok":true,"home":other}) and not screen.visible and screen._id.is_empty(),
			"Смена кампании должна убрать прежний выбор")
	screen.open(home)
	if not screen.receive(_request(queue.pop_front())): return false
	panel.hire.pressed.emit()
	screen._dialog.action.pressed.emit()
	if _request({"op":"lands"}).is_empty(): return false
	var refused := _request(queue.pop_front(), false)
	if refused.is_empty(): return false
	screen.receive(refused)
	panel.hire.pressed.emit()
	_check(panel.retry.has_focus() and not is_instance_valid(screen._dialog) and queue.is_empty(), "Отказ должен исключить повтор")
	panel.retry.pressed.emit()
	return screen.receive(_request(queue.pop_front())) and screen._home.lands.candidates.is_empty()


func _hire() -> Dictionary:
	var panel := screen._roster
	var data: Dictionary = screen._home.lands
	panel.choices.get_child(1).pressed.emit()
	var id: String = data.recruits[1].id
	panel.hire.pressed.emit()
	var confirm := screen._dialog.action
	confirm.pressed.emit()
	confirm.pressed.emit()
	if not _check(queue == [{"op":"land","key":data.key,"revision":data.revision,"order":{"action":"join","id":id}}],
			"Повторный ввод должен отправить ровно одно приглашение выбранному гостю"): return {}
	var joined := _request(queue.pop_front())
	if joined.is_empty() or not screen.receive(joined): return {}
	_check(not screen._guest and screen._id == id and not panel.hire.visible and panel._detail.text.contains("Можно взять в бой"),
			"Новый спутник должен быть доступен для боя")
	_check(panel._name.text == data.recruits[1].name and panel.choices.get_child(0).has_focus(), "Карточка и фокус принятого спутника")
	return joined.home


func _duties(home: Dictionary, copied := false) -> bool:
	var id := screen._id
	var data: Dictionary = home.lands
	var assigned := _request({"op":"land","key":data.key,"revision":data.revision,"order":{"action":"assign","index":2,"id":id}})
	if assigned.is_empty(): return false
	if assigned.page == "saves":
		if not _check(not copied and not screen.receive(assigned) and not screen.visible and queue.is_empty(),
				"Перенос должен закрыть таверну без повтора"): return false
		if _request({"op":"confirm_copy","key":assigned.view.preview.key}).is_empty(): return false
		var current := _request({"op":"home"})
		screen.open(current.home)
		if not screen.receive(_request(queue.pop_front())): return false
		screen._roster.members.pressed.emit()
		return _duties(screen._home, true)
	screen.refresh_live(assigned.home)
	var panel := screen._roster
	_check(panel._status.text.contains(assigned.home.lands.plots[2].name) and panel._detail.text.contains("отзовите"),
			"Караул должен указать свой участок и способ освобождения")
	data = assigned.home.lands
	var recalled := _request({"op":"land","key":data.key,"revision":data.revision,"order":{"action":"recall","index":2}})
	if recalled.is_empty(): return false
	screen.refresh_live(recalled.home)
	_check(panel._detail.text.contains("Можно взять в бой"), "Отзыв должен освободить спутника")
	screen._back.pressed.emit()
	if not _check(not screen.visible and queue.is_empty(), "Выход не должен менять кампанию"): return false
	var atlas := _request({"op":"map"})
	if atlas.is_empty(): return false
	for route in atlas.view.routes:
		if route.get("key","").is_empty(): continue
		var started := _request({"op":"depart","key":route.key,"slots":[id,"","","",""]})
		if started.is_empty(): return false
		var yard := _request({"op":"home"})
		if yard.is_empty(): return false
		screen.open(yard.home)
		if not screen.receive(_request(queue.pop_front())): return false
		panel.members.pressed.emit()
		return _check(panel._status.text.contains(yard.home.runs[0].title) and panel._detail.text.contains("после возвращения"),
				"Вылазка должна указать занятого спутника и путь")
	return _check(false, "Нет открытого пути")
