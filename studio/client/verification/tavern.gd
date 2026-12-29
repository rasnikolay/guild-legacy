extends SceneTree

# Изолированный Control с той же очередью команд, что у двора.
const Tavern := preload("res://studio/tavern/tavern.gd")
const Room := preload("res://studio/design/room.gd")
var bridge: Object
var screen: Tavern
var queue: Array[Dictionary] = []
var failed := false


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
	screen = Tavern.new()
	root.add_child(screen)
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
	await _namesakes(initial.home)
	if not _guardrails(initial.home):
		quit(1)
		return
	var joined := _hire()
	if not joined.is_empty(): await _member_story(joined)
	if joined.is_empty() or not await _duties(joined):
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


func _pinch(point: Vector2, factor: float) -> void:
	var gesture := InputEventMagnifyGesture.new()
	gesture.position = root.get_final_transform() * point
	gesture.factor = factor
	root.push_input(gesture)


func _layout() -> void:
	var hall := screen._hall
	var panel := screen._roster
	for setting in [[1280,1.0], [740,1.0], [1280,1.25], [740,1.25]]:
		root.size = Vector2i(setting[0],720)
		root.content_scale_factor = setting[1]
		await _frames()
		var size := Vector2i(Vector2(root.size) / root.content_scale_factor)
		_check(root.get_final_transform().get_scale().is_equal_approx(Vector2.ONE * setting[1]),
				"Фактическое преобразование должно учитывать масштаб окна")
		var issues := Room.check(screen.size, screen._header.get_rect(), hall.get_rect(), panel.get_rect())
		_check(screen.size == Vector2(size) and issues.is_empty(), "Композиция %s %s" % [size, issues])
		_check(hall.hostess.visible and hall.table.visible, "Видимость меток %s" % size)
		_check(panel._scroll.get_h_scroll_bar().max_value <= panel._scroll.size.x + 1, "Ширина списка %s" % size)
		_readable(panel)
		_check(panel.get_global_rect().encloses(panel.hire.get_global_rect()), "Видимость найма %s" % size)
		var buttons: Array[Button] = []
		for button: Button in screen.find_children("*","Button",true,false):
			if not button.is_visible_in_tree(): continue
			var rect := button.get_global_rect()
			_check(screen.get_rect().grow(1).encloses(rect), "Действие за краем %s %s" % [size, button.text])
			for other in buttons:
				_check(not rect.intersects(other.get_global_rect()), "Пересечение кнопок %s %s %s" % [size, button.text, other.text])
			buttons.append(button)
		_check(hall.find_children("*", "Button", true, false).size() == 4,
				"В зале остаются две услуги, дверь и осмотр")
		var before := hall._picture
		_pinch(panel.get_global_rect().get_center(), 1.2)
		_check(hall._picture == before, "Жест над списком не должен приближать таверну")
		hall.inspect.pressed.emit()
		await _frames()
		_check(hall.size.x == size.x and not panel.visible and not hall.hostess.visible and not hall.table.visible \
				and hall.inspect.has_focus() and screen._back.is_visible_in_tree(), "Осмотр должен открыть панораму %s" % size)
		var extent := hall._picture.size
		for i in 5: _pinch(hall.get_global_rect().get_center(), 1.01)
		_check(is_equal_approx(hall._picture.size.x / extent.x, pow(1.01, 5)), "Мелкие движения меняют масштаб плавно")
		for code in [KEY_HOME, KEY_PLUS, KEY_MINUS]:
			var key := InputEventKey.new()
			key.pressed = true
			key.keycode = code
			root.push_input(key)
			var zoom := 1.25 if code == KEY_PLUS else 1.0
			_check(is_equal_approx(hall._picture.size.x / extent.x, zoom), "Масштаб с клавиатуры")
		var escape := InputEventKey.new()
		escape.pressed = true
		escape.keycode = KEY_ESCAPE
		screen._input(escape)
		_check(panel.visible and hall.inspect.has_focus(), "Esc должен вернуть панель и фокус")
		panel.hire.pressed.emit()
		await _frames()
		if _check(is_instance_valid(screen._dialog), "Окно проверки найма"):
			_check(screen.get_rect().encloses(screen._dialog.sheet.get_rect()), "Границы диалога %s" % size)
			before = hall._picture
			_pinch(hall.get_global_rect().position + Vector2(32,32), 1.2)
			_check(hall._picture == before and queue.is_empty(), "Под диалогом найма жесты не действуют")
			screen._dialog.cancel.pressed.emit()
			_check(panel.hire.has_focus() and queue.is_empty(), "Отмена должна вернуть фокус без записи")


func _readable(panel: Control) -> void:
	var transform := root.get_final_transform()
	var area: Rect2 = transform * panel.get_global_rect()
	_check(Rect2(Vector2.ZERO, root.size).grow(1).encloses(area), "Панель должна помещаться в окно")
	for node in [panel._name, panel._status, panel._bio, panel._detail, panel._facts, panel.hire, panel.choices]:
		if not node.is_visible_in_tree(): continue
		var rect: Rect2 = transform * node.get_global_rect()
		_check(area.grow(1).encloses(rect) and rect.size.x > 40, "Панель должна вмещать сведения о спутнике")
		if node is Label:
			_check(node.get_theme_font_size("font_size") * transform.get_scale().y >= 14, "Размер текста в окне")
			_check(node.get_visible_line_count() >= node.get_line_count(), "Строки должны быть видны полностью")


# Учебные строки меняются только в копии ответа. Запрос найма не отправляем.
func _namesakes(home: Dictionary) -> void:
	var panel := screen._roster
	var sample := home.duplicate(true)
	var rows: Array = sample.lands.recruits
	var long_name := "Одинаковое имя для проверки ширины подписи у портрета"
	for row in rows: row.name = long_name
	rows[0].bio = "Работал на переправе и знал все отмели у старой пристани."
	rows[1].bio = "Учил соседей ориентироваться по звёздам и плести сети."
	screen.refresh_live(sample)
	for i in rows.size():
		var choice: Button = panel.choices.get_child(i)
		choice.pressed.emit()
		await _frames()
		var caption := "№%s · %s" % [rows[i].id, long_name]
		_check(choice.title.text == caption and choice.tooltip_text == caption and panel._name.text == caption,
				"У тёзок перед длинным именем должен быть номер")
		_check(panel._bio.visible and panel._bio.text == rows[i].bio and panel._portrait.texture == panel._face(rows[i].id),
				"Биография и лицо должны принадлежать выбранному гостю")
		_readable(panel)
		panel.hire.pressed.emit()
		await _frames()
		var summary: String = screen._dialog.body.get_child(0).text
		_check(summary.contains(caption) and summary.contains("бесплатно") and panel.hire.text.contains("бесплатно"),
				"До подтверждения должны быть видны имя, номер и отсутствие платы")
		screen._dialog.cancel.pressed.emit()
	var old := sample.duplicate(true)
	old.lands.recruits[1].erase("bio")
	old.lands.recruits[1].reason = "Приглашение временно недоступно."
	screen.refresh_live(old)
	_check(not panel._bio.visible and panel._bio.text.is_empty(), "Старый ответ не должен оставлять чужую историю")
	_check(panel.hire.disabled and panel._detail.text == old.lands.recruits[1].reason, "Причина отказа должна прийти из ответа")
	screen.refresh_live(home)
	_check(queue.is_empty(), "Осмотр карточек не должен менять кампанию")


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
	var person: Dictionary = joined.home.lands.candidates[0]
	_check(person.id == id and panel._bio.text == data.recruits[1].get("bio", "") and panel._bio.text == person.get("bio", ""),
			"После найма должна сохраниться личная история")
	for hero in joined.home.heroes:
		if hero.id != id: continue
		_check(panel._facts.text.contains(hero.weapon) and panel._facts.text.contains(hero.attack) \
				and panel._facts.text.contains(hero.health), "Характеристики должны принадлежать принятому герою")
		if hero.role is Dictionary:
			_check(panel._facts.text.contains(hero.role.effect), "Карточка должна пояснять действие роли")
	return joined.home


func _member_story(home: Dictionary) -> void:
	var sample := home.duplicate(true)
	var member: Dictionary = sample.lands.candidates[0]
	member.bio = "Осенью переправлял через реку жителей соседней деревни."
	member.name = "Имя для проверки совпадения между разными вкладками"
	sample.lands.recruits[0].name = member.name
	screen.refresh_live(sample)
	await _frames()
	var panel := screen._roster
	_check(panel._name.text.begins_with("№" + member.id) and panel._bio.text == member.bio,
			"После найма тёзки на разных вкладках должны различаться")
	_readable(panel)
	screen.refresh_live(home)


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
		return await _duties(screen._home, true)
	screen.refresh_live(assigned.home)
	var panel := screen._roster
	await _frames()
	_readable(panel)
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
		await _frames()
		_readable(panel)
		return _check(panel._status.text.contains(yard.home.runs[0].title) and panel._detail.text.contains("после возвращения"),
				"Вылазка должна указать занятого спутника и путь")
	return _check(false, "Нет открытого пути")
