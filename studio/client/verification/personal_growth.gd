extends SceneTree

# Отдельный HOME. После -- передаётся новая
# папка $HOME/gl-studio-* с меткой .gl-test. Данные выдаёт настоящий GuildStudio.
var _bridge: Object
var _screen = preload("res://r02/progress/progress.tscn").instantiate()
var _requests: Array[String] = []
var _closed := 0
var _selection: Array[Dictionary] = []
var _failed := false
var _complete := false
var _frames := ""


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> bool:
	if not ok:
		_failed = true
		push_error("Личное развитие · " + clue)
	return ok


func _allowed(folder: String) -> bool:
	var home := OS.get_environment("HOME")
	if not home.is_absolute_path() or folder.get_base_dir() != home:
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
	var point := root.get_final_transform() * button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, false)


func _click(button: Button, repeated := false) -> void:
	_hover(button)
	var point := root.get_final_transform() * button.get_global_rect().get_center()
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.double_click = repeated and down
		event.pressed = down
		root.push_input(event, false)


func _present(reply: Dictionary) -> void:
	_screen.heroes.present(reply.home)
	_screen.present(reply.view, reply.home)


func _geometry() -> void:
	var bounds := root.get_visible_rect().grow(0.5)
	var transform := root.get_final_transform()
	var side := 24 if root.size.x <= 760 else 32
	var safe := Rect2(side, 16, root.size.x - 2*side, root.size.y - 48).grow(0.1)
	var buttons: Array[Rect2] = []
	var lines := {}
	for control in _screen.get_node("Page").find_children("*", "Control", true, false):
		if not control.is_visible_in_tree() or not (control is Button or control is Label):
			continue
		var rect: Rect2 = control.get_global_rect()
		if control is Button:
			_check(bounds.encloses(rect), "Границы кнопки " + control.name)
			var physical := transform * rect
			_check(safe.encloses(physical) and physical.size.y >= 39.9, "Поля кнопки " + control.name)
			if control == _screen._apply:
				_check(physical.size.y >= 47.9, "Высота основного действия")
			for other in buttons:
				_check(not other.grow(7.9).intersects(physical), "Отступ кнопки " + control.name)
			buttons.append(physical)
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


func _picture(title: String) -> void:
	if _frames.is_empty():
		return
	if _screen._transition != null and _screen._transition.is_running():
		await _screen._transition.finished
	await process_frame
	RenderingServer.force_draw(false)
	var target := _frames.path_join(title + ".png")
	var dir := DirAccess.open(_frames)
	if not _check(dir != null and not dir.is_link(_frames) and not dir.is_link(target)
			and not FileAccess.file_exists(target), "Нужен новый путь для кадра"):
		return
	var image := root.get_texture().get_image()
	_check(image != null and image.save_png(target) == OK, "Снимок " + title)


func _settle() -> void:
	for frame in 4:
		await process_frame


func _training_geometry() -> void:
	var visible := root.get_visible_rect().grow(0.5)
	var boxes := {}
	var controls := {}
	var lesson = _screen._lesson
	for node in lesson.get_children():
		if not node.is_visible_in_tree() or not (node is Label or node is Button):
			continue
		var rect: Rect2 = node.get_global_rect()
		_check(visible.encloses(rect), "Границы тренировки " + node.name)
		if node is Label:
			if node.text.is_empty():
				continue
			_check(node.get_visible_line_count() >= node.get_line_count(), "Высота подписи " + node.name)
		var neighbors := boxes if node is Label else controls
		for other in neighbors:
			_check(not rect.grow(-0.2).intersects(neighbors[other]), "Пересечение %s и %s" % [other, node.name])
		neighbors[node.name] = rect
	for node in [lesson._cash, lesson._role_line, lesson._note, lesson._cost, lesson._mission]:
		if not node.visible or node.text.is_empty():
			continue
		for button in controls:
			_check(not controls[button].intersects(node.get_global_rect()), "Перекрыта подпись " + node.name)


func _resize(reply: Dictionary, zoom: float) -> void:
	root.size = Vector2i(1280, 720)
	root.content_scale_factor = zoom
	await _settle()
	_present(reply)
	await _settle()
	var lesson = _screen._lesson
	var tag := str(roundi(100 * zoom))
	_training_geometry()
	await _picture("training-wide-" + tag)
	_click(lesson._other)
	await _settle()
	var row: Button = _screen._buttons[0]
	_click(row)
	var original := row.get_global_rect()
	await _picture("hero-" + tag)
	for width in [740, 1280]:
		root.size = Vector2i(width, 720)
		await _settle()
		print("growth: resize ", width, " @ ", zoom, " canvas ", root.content_scale_size,
			" row ", row.size, " draft ", row.button_pressed)
		_check(root.content_scale_size == root.size, "Обзор должен занимать всю ширину после изменения окна")
		_check(_screen._apply.has_focus() and row.button_pressed and _requests.is_empty(),
			"При смене ширины остаются фокус и черновик")
		_geometry()
		await _picture("resize-%s-%d" % [tag, width])
	_check(row.get_global_rect().is_equal_approx(original), "Восстановление исходной сетки")
	_tap(KEY_ESCAPE)
	_tap(KEY_ESCAPE)
	await _settle()
	_check(lesson._other.has_focus(), "Возврат к герою после изменения ширины")
	root.size = Vector2i(740, 720)
	await _settle()
	var transform := root.get_final_transform()
	var cost: float = lesson._cost.get_theme_font_size("font_size") * (transform * lesson._cost.get_global_transform()).get_scale().x
	var note: float = lesson._note.get_theme_font_size("font_size") * (transform * lesson._note.get_global_transform()).get_scale().x
	var hero: Vector2 = (transform * lesson._other.get_global_rect()).size
	print("growth: training @ ", zoom, " price %.2f note %.2f " % [cost, note], "hero ", hero, " canvas ", root.content_scale_size)
	_check(cost >= 16 * zoom - 0.6 and note >= 14 * zoom - 0.6, "Цена и пояснение должны учитывать масштаб")
	_check(hero.y >= 40 and hero.x >= 96, "Кнопка героя должна быть заметной")
	_check(root.content_scale_size == root.size, "Тренировка должна использовать всю высоту")
	_training_geometry()
	await _picture("lesson-" + tag)
	if zoom == 1.0:
		root.content_scale_factor = 1.25
		await _settle()
		_training_geometry()
		_check(lesson._other.has_focus() and lesson._cost.get_theme_font_size("font_size") > cost
			and lesson._note.get_theme_font_size("font_size") > note, "Живой переход со 100 % на 125 %")
	_screen.hide()
	await _settle()
	_check(root.content_scale_size == Vector2i(1280, 720), "После выхода возвращается исходный холст")
	_screen.show()


func _balance_limits() -> void:
	var lesson = _screen._lesson
	_check(lesson._remaining("10000000000000000000", 5) == "9999999999999999995",
		"При вычитании из большой суммы сохраняются все разряды")
	_check(lesson._remaining("20", 20) == "0", "При точной оплате остаётся ноль")
	_check(lesson._remaining("19", 20).is_empty(), "При нехватке нет прогноза остатка")


func _limits(reply: Dictionary) -> bool:
	# Только для вёрстки. Изменённые значения остаются в копии ответа.
	var large := reply.duplicate(true)
	var amount := "18446744073709551615"
	large.home.gold = amount
	large.home.metal = amount
	large.view.hero_name = "Ш".repeat(512)
	large.view.guild_name = "Я Я ".repeat(170) + "ЮЮ"
	large.view.hero_level = "184467440737095517"
	large.view.experience = amount
	for hero in large.home.heroes:
		if hero.id == large.home.hero_id:
			hero.name = large.view.hero_name
			hero.level = large.view.hero_level
	var lesson = _screen._lesson
	for width in [740, 1280]:
		for zoom in [1.0, 1.25]:
			root.size = Vector2i(width, 720)
			root.content_scale_factor = zoom
			_present(large)
			await _settle()
			_training_geometry()
			_check(lesson._cash.text.count(amount) == 2 and lesson._cost.text.contains("18446744073709551610")
				and lesson._cost.text.contains("18446744073709551613"), "Полные запасы и остаток после 5/2")
			_click(lesson._other)
			await _settle()
			for pair in [["HeroName", large.view.hero_name], ["GuildName", large.view.guild_name],
					["Experience", amount], ["HeroLevel", large.view.hero_level], ["Treasury", amount]]:
				var label: Label = _screen.get_node("%" + pair[0])
				var rect := root.get_final_transform() * label.get_global_rect()
				_check(label.is_visible_in_tree() and rect.has_area() and Rect2(Vector2.ZERO, Vector2(root.size)).encloses(rect)
					and label.text.contains(pair[1]) and label.clip_text and label.tooltip_text == label.text
					and label.mouse_filter != Control.MOUSE_FILTER_IGNORE, "Полная подпись " + pair[0])
			_tap(KEY_ESCAPE)
			_check(lesson._other.has_focus() and _requests.is_empty() and _selection.is_empty(), "Возврат без команды")
	_present(reply)
	return _check(not lesson._cash.text.contains(amount) and not lesson._cost.text.contains("18446744073709551610"),
		"После обновления показывается текущая казна")


func _round(reply: Dictionary, width: int, zoom: float, index: int) -> Dictionary:
	root.size = Vector2i(width, 720)
	root.content_scale_factor = zoom
	await process_frame
	_present(reply)
	await _settle()
	var previous := root.content_scale_size
	_check(previous == root.size, "До перехода должна быть открыта тренировка на весь холст")
	var lesson = _screen._lesson
	if not _check(lesson.visible, "Вход через тренировку"):
		return {}
	_training_geometry()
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
	if _screen._lesson.schools_enabled:
		_screen.begin_refresh()
		_click(apply)
		_check(_requests.is_empty() and apply.disabled, "Пока нет ответа, прежнее вложение заблокировано")
		_screen.refresh_live(reply.home, reply.view)
		_check(row.button_pressed and apply.has_focus() and not apply.disabled
				and _screen.get_node("%Next").text == option.effect and _requests.is_empty(),
				"Обновление должно оставить черновик этого героя без применения")
		_click(_screen.get_node("%Skills"))
		_screen.begin_refresh()
		_screen.refresh_live(reply.home, reply.view)
		_tap(KEY_ESCAPE)
		_check(_screen.get_node("%Skills").has_focus() and row.button_pressed and not apply.disabled
				and _screen.get_node("%Next").text == option.effect and _requests.is_empty(),
				"Черновик за школой должен сохраниться после возврата")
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
	_check(_screen.get_node("%Attack").text == changed.home.attack
		and _screen.get_node("%Health").text == changed.home.health, "Итоги из снимка")
	_click(other)
	_geometry()
	if width == 740 and zoom == 1.25:
		await _picture("replacement")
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
	_check(lesson._mission.text.contains("Открыть первые умения")
		and lesson._apply.text == "Проверить стоимость" and lesson._cost.text.contains("5 золота")
		and lesson._cost.text.contains("2 металла") and lesson._note.text.contains("один раз для гильдии")
		and lesson._note.text.contains("Опыт") and lesson._note.text.contains("владение")
		and lesson._note.text.contains("без наград"), "Назначение и цена до проверки стоимости")
	_click(lesson._apply)
	_click(lesson._apply)
	if not _check(_selection.size() == 1 and _selection[0].op == "skill_preview", "Сначала проверка цены"):
		return
	var preview := _request("skill_preview", _selection.pop_front())
	if preview.is_empty():
		return
	_present(preview)
	await process_frame
	_training_geometry()
	await _picture("lesson-offer")
	var offer: Dictionary = preview.view.skill_offer
	_check(lesson._cancel.has_focus() and lesson._apply.text == "Открыть первые умения"
		and lesson._cost.text.contains("%d золота" % offer.gold)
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
	root.size = Vector2i(740, 720)
	await _settle()
	_training_geometry()
	await _picture("lesson-paid")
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
	if args.size() == 2 and args[1] == "frames" and DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() == "Dummy":
		root.unfocusable = true
		root.position = Vector2i(24000, 24000)
		_frames = args[0]
	elif not _check(args.size() == 1 and DisplayServer.get_name() == "headless", "Нужен headless или режим frames"):
		return
	if not _check(_allowed(args[0]), "Ожидается отдельная тестовая папка с меткой"):
		return
	if not _check(ClassDB.class_exists(&"GuildStudio"), "Нужна библиотека GuildStudio"):
		return
	_bridge = ClassDB.instantiate(&"GuildStudio")
	if _request("init", {"root": args[0].path_join("r02-studio-v4")}).is_empty():
		return
	root.size = Vector2i(1280, 720)
	root.add_child(_screen)
	_screen.choose_requested.connect(func(key: String): _requests.append(key))
	_screen.close_requested.connect(func(): _closed += 1)
	_screen.skill_requested.connect(func(command): _selection.append(command))
	if not _frames.is_empty():
		root.notify_mouse_entered()
	var first := _request("progress")
	if first.is_empty():
		return
	_present(first)
	await process_frame
	_training_geometry()
	_screen._lesson._other.grab_focus()
	_tap(KEY_ENTER)
	_geometry()
	_check(_screen.get_node("%Inactive").is_visible_in_tree() and not _screen._apply.visible
		and _screen.get_node("%Hint").text == first.view.hint, "Условие открытия из снимка")
	await _picture("locked")
	_tap(KEY_ESCAPE)
	for i in 16:
		if _request("home").is_empty() or not _victory():
			return
	var reply := _request("progress")
	if not _check(not reply.is_empty() and reply.view.hero_level == "5" and reply.view.experience == "400"
			and reply.view.options.size() == 2, "Открытие выбора"):
		return
	for zoom in [1.0, 1.25]:
		await _resize(reply, zoom)
	_balance_limits()
	if not await _limits(reply):
		return
	for width in [740, 1280]:
		for zoom in [1.0, 1.25]:
			reply = await _round(reply, width, zoom, 0 if zoom == 1.0 else 1)
			if reply.is_empty():
				return
	var refreshed := _request("progress")
	if refreshed.is_empty():
		return
	await _training(refreshed)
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
