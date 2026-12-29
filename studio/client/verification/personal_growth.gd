extends SceneTree

# Только headless с отдельным HOME. Единственный аргумент после -- это новая
# папка $HOME/gl-studio-* с меткой .gl-test. Данные выдаёт настоящий GuildStudio.
var _bridge: Object
var _screen = preload("res://r02/progress/progress.tscn").instantiate()
var _requests: Array[String] = []
var _closed := 0
var _selection: Array[Dictionary] = []
var _failed := false
var _complete := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> bool:
	if not ok:
		_failed = true
		push_error("Личное развитие · " + clue)
	return ok


func _allowed(folder: String) -> bool:
	var home := OS.get_environment("HOME")
	if DisplayServer.get_name() != "headless" or not home.is_absolute_path() or folder.get_base_dir() != home:
		return false
	if not folder.get_file().begins_with("gl-studio-") or folder != folder.simplify_path():
		return false
	var dir := DirAccess.open(folder)
	if dir == null or dir.is_link(folder) or dir.is_link(".gl-test") or not dir.file_exists(".gl-test"):
		return false
	var marker := FileAccess.open(folder.path_join(".gl-test"), FileAccess.READ)
	if not marker or marker.get_length() != 0:
		return false
	dir.include_hidden = true
	return dir.get_files() == PackedStringArray([".gl-test"]) and dir.get_directories().is_empty()


func _request(op: String, data := {}) -> Dictionary:
	data.op = op
	if not _check(_bridge.submit(JSON.stringify(data)), "Отправка " + op):
		return {}
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		var raw: String = _bridge.poll()
		if raw.is_empty():
			OS.delay_msec(1)
			continue
		var answer: Variant = JSON.parse_string(raw)
		if _check(answer is Dictionary and answer.get("ok") == true, "Ответ " + op):
			return answer
		return {}
	_check(false, "Срок ответа " + op)
	return {}


func _victory() -> bool:
	var room := _request("begin")
	for i in 3:
		if not _check(room.get("page") == "fight", "Вход в зал"):
			return false
		var finished := false
		for tick in 1800:
			var frame: Dictionary = JSON.parse_string(_bridge.pulse(4))
			if frame.get("settle") and _request("settle").is_empty():
				return false
			if frame.get("finished"):
				finished = true
				break
		if not _check(finished, "Завершение зала"):
			return false
		room = _request("finish", {"key": room.key})
	return _check(room.get("page") == "receipt" and room.view.won, "Итог победы")


func _tap(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = down
		root.push_input(event, true)


func _hover(button: Button) -> void:
	var point := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)


func _click(button: Button, repeated := false) -> void:
	_hover(button)
	var point := button.get_global_rect().get_center()
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.double_click = repeated and down
		event.pressed = down
		root.push_input(event, true)


func _present(reply: Dictionary) -> void:
	_screen.heroes.present(reply.home)
	_screen.present(reply.view, reply.home)


func _geometry() -> void:
	var bounds := root.get_visible_rect().grow(0.5)
	var buttons: Array[Rect2] = []
	var lines := {}
	for control in _screen.get_node("Page").find_children("*", "Control", true, false):
		if not control.is_visible_in_tree() or not (control is Button or control is Label):
			continue
		var rect: Rect2 = control.get_global_rect()
		if control is Button:
			_check(bounds.encloses(rect), "Границы кнопки " + control.name)
			for other in buttons:
				_check(not other.intersects(rect), "Наложение кнопки " + control.name)
			buttons.append(rect)
		elif control.text != "" and control.owner == _screen:
			for previous in lines:
				_check(not lines[previous].intersects(rect.grow(-0.2)), "Наложение %s и %s" % [previous, control.name])
			lines[control.name] = rect
			_check(bounds.encloses(rect), "Границы строки " + control.name)
			_check(control.get_line_count() <= control.get_visible_line_count(), "Высота строки " + control.name)
			if control.autowrap_mode == TextServer.AUTOWRAP_OFF:
				var font: Font = control.get_theme_font("font")
				var px: int = control.get_theme_font_size("font_size")
				var needed := font.get_multiline_string_size(control.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
				_check(needed.x <= control.size.x + 1, "Ширина строки " + control.name)


func _round(reply: Dictionary, width: int, zoom: float, index: int) -> Dictionary:
	root.size = Vector2i(width, 720)
	root.content_scale_factor = zoom
	await process_frame
	var previous := root.content_scale_size
	_present(reply)
	await process_frame
	var lesson = _screen._lesson
	if not _check(lesson.visible, "Вход через тренировку"):
		return {}
	_click(lesson._other)
	await process_frame
	if not _check(_screen.get_node("Page").visible, "Переход из тренировки"):
		return {}
	var row: Button = _screen._buttons[index]
	var other: Button = _screen._buttons[1 - index]
	var apply: Button = _screen.get_node("%Apply")
	var cancel: Button = _screen.get_node("%Cancel")
	var option: Dictionary = reply.view.options[index]
	_check(row.has_focus() and apply.disabled, "Начальный фокус и пустой черновик")
	var hero: Dictionary = _screen.heroes.current
	_check(_screen.get_node("%HeroLevel").text.ends_with(hero.level)
		and _screen.get_node("%Experience").text.ends_with(reply.view.experience)
		and _screen.get_node("%Remaining").text.ends_with("%d" % hero.xp_to_next),
		"Уровень, накопленный и оставшийся опыт одного героя")
	var forecast: Label = _screen.get_node("%Forecast")
	_check(forecast.is_visible_in_tree() and forecast.text == option.effect, "Предложение при фокусе")
	_geometry()
	if not other.disabled:
		_hover(other)
		_check(forecast.text == reply.view.options[1 - index].effect and apply.disabled, "Просмотр без выбора")
	_click(row)
	_hover(other)
	_check(not forecast.visible and _screen.get_node("%Next").text == option.effect and apply.has_focus(), "Примерка")
	_geometry()
	_tap(KEY_ESCAPE)
	_check(row.has_focus() and apply.disabled and _requests.is_empty(), "Esc должен отменить только черновик")
	_tap(KEY_ENTER)
	_tap(KEY_TAB)
	_check(cancel.has_focus(), "Tab должен открыть отмену")
	_click(cancel)
	_check(row.has_focus() and not row.button_pressed and _requests.is_empty(), "Отмена мышью")
	_tap(KEY_ENTER)
	if index == 0:
		_click(apply)
	else:
		_tap(KEY_ENTER)
	_tap(KEY_ENTER)
	_click(apply)
	_click(other)
	if not _check(_requests == [option.key] and apply.disabled, "Повтор не должен выдать второй запрос"):
		return {}
	var changed := _request("choose", {"key": _requests.pop_front()})
	if changed.is_empty():
		return {}
	_check(changed.home.gold == reply.home.gold and changed.home.metal == reply.home.metal, "Казна после выбора")
	_check(changed.view.experience == reply.view.experience and changed.view.current == option.effect, "Эффект и опыт")
	_present(changed)
	await process_frame
	_check(not lesson.visible and row.disabled and other.has_focus(), "Ответ должен оставить обзор героя")
	_check(changed.home.attack == ("6" if index == 0 else "5")
		and changed.home.health == ("30" if index == 0 else "35"), "Ранее выбранный бонус должен сниматься")
	_check(_screen.get_node("%Current").text == option.effect and apply.disabled, "Подтверждённый бонус")
	_check(_screen.get_node("%Attack").text.ends_with(" " + changed.home.attack)
		and _screen.get_node("%Health").text.ends_with(" " + changed.home.health), "Итоги из снимка")
	_click(other)
	_geometry()
	if index == 0:
		_tap(KEY_ESCAPE)
		_tap(KEY_ESCAPE)
	else:
		_click(_screen._back)
	await process_frame
	_check(lesson.visible and lesson._other.has_focus() and root.content_scale_size == previous, "Возврат и масштаб")
	_tap(KEY_ESCAPE)
	_check(_closed == 1, "Единственный выход из тренировки")
	_closed = 0
	print("growth: ", width, " @ ", zoom, " ", changed.home.attack, "/", changed.home.health)
	return changed


func _training(reply: Dictionary) -> void:
	_present(reply)
	await process_frame
	var lesson = _screen._lesson
	_click(lesson._other)
	_tap(KEY_ESCAPE)
	await process_frame
	_click(lesson._apply)
	_click(lesson._apply)
	if not _check(_selection.size() == 1 and _selection[0].op == "skill_preview", "Сначала проверка цены"):
		return
	var preview := _request("skill_preview", _selection.pop_front())
	if preview.is_empty():
		return
	_present(preview)
	await process_frame
	var offer: Dictionary = preview.view.skill_offer
	_check(lesson._cancel.has_focus() and lesson._cost.text.contains("%d золота" % offer.gold)
		and lesson._cost.text.contains("%d металла" % offer.metal)
		and preview.home.gold == reply.home.gold and preview.home.metal == reply.home.metal,
		"Цена до списания и безопасный фокус")
	_click(lesson._apply, true)
	if not _check(_selection.is_empty(), "Вторая половина двойного щелчка не должна оплатить тренировку"):
		return
	_click(lesson._apply)
	_click(lesson._apply)
	_tap(KEY_ENTER)
	if not _check(_selection == [{"op":"confirm", "key":offer.key}], "Только одно подтверждение тренировки"):
		return
	var paid := _request("confirm", _selection.pop_front())
	if paid.is_empty():
		return
	_present(paid)
	_check(paid.view.skills.training and int(paid.home.gold) == int(reply.home.gold) - int(offer.gold)
		and int(paid.home.metal) == int(reply.home.metal) - int(offer.metal), "Тренировка оплачена один раз")
	print("growth: training ", offer.gold, "/", offer.metal)


func _pick(direction: Key) -> void:
	_screen.heroes.grab_focus()
	_tap(KEY_ENTER)
	await process_frame
	_check(_screen.heroes.get_popup().visible, "Enter должен открыть список героев")
	_tap(direction)
	_tap(KEY_ENTER)
	await process_frame


func _roster() -> void:
	if _request("home").is_empty():
		return
	var atlas := _request("map")
	if atlas.is_empty():
		return
	var recruit: Dictionary = atlas.view.company.recruits[0]
	var joined := _request("company", {"key": recruit.key})
	if joined.is_empty():
		return
	var founder: String = joined.home.hero_id
	if _request("home").is_empty():
		return
	var progress := _request("progress")
	if progress.is_empty():
		return
	_present(progress)
	await process_frame
	_click(_screen._lesson._other)
	await process_frame
	_tap(KEY_ENTER)
	_check(not _screen._apply.disabled, "Черновик первого героя")
	await _pick(KEY_DOWN)
	if not _check(_selection == [{"op":"select_hero", "id":recruit.id, "page":"progress"}], "Команда смены героя"):
		return
	_click(_screen._apply)
	_check(_requests.is_empty(), "Старый выбор при смене героя заблокирован")
	var next := _request("select_hero", _selection.pop_front())
	if next.is_empty():
		return
	_present(next)
	await process_frame
	_check(_screen.get_node("Page").visible and _screen.heroes.current.id == recruit.id
		and _screen.get_node("%HeroName").text == next.view.hero_name
		and _screen.get_node("%Experience").text.ends_with(" " + next.view.experience)
		and _screen.get_node("%Inactive").visible and not _screen._apply.visible, "Опыт и ограничения нового героя")
	await _pick(KEY_UP)
	if not _check(_selection.size() == 1 and _selection[0].id == founder, "Обратная смена героя"):
		return
	progress = _request("select_hero", _selection.pop_front())
	if progress.is_empty():
		return
	_present(progress)
	await process_frame
	_tap(KEY_ENTER)
	_screen.invalidate_path()
	_click(_screen._apply)
	_check(_requests.is_empty() and _screen._apply.disabled, "Смена состава должна закрыть старое подтверждение")
	_screen.hide()
	if _request("home").is_empty():
		return
	atlas = _request("map")
	if atlas.is_empty() or _request("depart", {"key": atlas.view.routes[0].key,
			"slots": [founder, "", "", "", ""], "background": true}).is_empty():
		return
	var busy := _request("progress")
	if busy.is_empty():
		return
	_screen.show()
	_present(busy)
	await process_frame
	_click(_screen._lesson._other)
	await process_frame
	_check(not busy.view.busy_reason.is_empty() and _screen.get_node("Page").visible
		and _screen.get_node("%Hint").text == busy.view.hint, "Условия для занятого героя")
	for button in _screen._buttons:
		_check(button.disabled, "Запрет смены бонуса занятому герою")
		_click(button)
	_click(_screen._apply)
	_check(_requests.is_empty(), "У занятого героя нет команды выбора")
	_check(not _screen.get_node("%Forecast").visible, "Не обещать недоступный выбор")
	_geometry()
	_complete = true


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(args.size() == 1 and _allowed(args[0]), "Ожидается отдельная тестовая папка с меткой"):
		return
	if not _check(ClassDB.class_exists(&"GuildStudio"), "Нужна библиотека GuildStudio"):
		return
	_bridge = ClassDB.instantiate(&"GuildStudio")
	if _request("init", {"root": args[0].path_join("r02-studio-v4")}).is_empty():
		return
	root.add_child(_screen)
	_screen.choose_requested.connect(func(key: String): _requests.append(key))
	_screen.close_requested.connect(func(): _closed += 1)
	_screen.skill_requested.connect(func(command): _selection.append(command))
	root.notify_mouse_entered()
	var first := _request("progress")
	if first.is_empty():
		return
	_present(first)
	await process_frame
	_screen._lesson._other.grab_focus()
	_tap(KEY_ENTER)
	_geometry()
	_check(_screen.get_node("%Inactive").is_visible_in_tree() and not _screen._apply.visible
		and _screen.get_node("%Hint").text == first.view.hint, "Условие открытия из снимка")
	_tap(KEY_ESCAPE)
	for i in 16:
		if _request("home").is_empty() or not _victory():
			return
	var reply := _request("progress")
	if not _check(not reply.is_empty() and reply.view.hero_level == "5" and reply.view.experience == "400"
			and reply.view.options.size() == 2, "Открытие выбора"):
		return
	for width in [740, 1280]:
		for zoom in [1.0, 1.25]:
			reply = await _round(reply, width, zoom, 0 if zoom == 1.0 else 1)
			if reply.is_empty():
				return
	await _training(reply)
	if not _failed:
		await _roster()


func _run() -> void:
	create_timer(50).timeout.connect(func(): quit(1))
	await _exercise()
	_check(_complete, "Сценарий должен завершиться полностью")
	_screen.free()
	_bridge = null
	if not _failed:
		print("GL_PERSONAL_GROWTH_OK")
	quit(1 if _failed else 0)
