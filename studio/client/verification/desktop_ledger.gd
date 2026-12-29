extends "res://verification/desktop_click.gd"

const Ledger := preload("res://studio/desktop/ledger.gd")


func _rates() -> bool:
	var receipt := {"assignment_id":"81", "title":"Маршрут", "speed":4,
		"income":{"gold":"31","metal":"7","auto_metal":"4","cycles":"5","alloy":"0"}}
	var data := {"gold":"45","metal":"9","runs":[receipt], "reports":[receipt.duplicate(true)],
		"yard":{"flows":{"gold":[],"metal":[]}}}
	var view := Ledger.new(data)
	if not _check(view.series == PackedStringArray(["Маршрут №81 · завершено вылазок 5\nЗолото +31   ·   Металл +7 (из них за разбор 4)"])
			and view.rate_text("gold") == "Нет постоянного потока" and view.stocks.gold == "45",
			"итог серии должен учитываться один раз без начисления, темпа боя и повторного разбора"): return false
	var source := {"id":"a", "title":"Приход", "per_minute":"8"}
	data.yard.flows.gold = [source, source]
	data.yard.flows.erase("metal")
	view = Ledger.new(data)
	return _check(view.rates.gold.is_empty() and view.rates.metal.is_empty(),
			"повтор источника или неполный снимок не должен давать ложный темп")


func _sample() -> Dictionary:
	var data: Dictionary = game.snapshot.duplicate(true)
	data.gold = "9007199254740993"
	data.metal = "0"
	data.alloy = "18446744073709551615"
	data.yard.workshop = true
	data.yard.flows = {
		"gold":[{"id":"a","title":"Приход","per_minute":"+8"},{"id":"b","title":"Расход","per_minute":"-6"}],
		"metal":[{"id":"c","title":"Расход","per_minute":"-7"}],
		"alloy":[{"id":"d","title":"Выпуск","per_minute":"0","reason":"Простой"}]}
	data.yard.line = [data.founder_id, "22"]
	for id in ["22", "23", "23"]:
		var person: Dictionary = data.heroes[0].duplicate(true)
		person.id = id
		person.name = "Спутник"
		person.busy_reason = "В походе" if id == "23" else ""
		data.heroes.append(person)
		data.yard.heroes.append({"hero_id":id, "free":id == "22"})
	data.hero_id = "23"
	return data


func _bounds(panel: Control) -> bool:
	var canvas := root.get_final_transform()
	var visible := (canvas * root.get_visible_rect()).intersection(Rect2(Vector2.ZERO, root.size))
	for target: Button in [panel.strip, panel.back]:
		if not _check(visible.encloses(canvas * target.get_global_rect().grow(4))
				and (canvas * target.get_global_rect()).size.y >= 40, "рамка и размер цели щелчка"): return false
	if not _check(visible.encloses(canvas * panel._panel.get_global_rect())
			and panel.body.get_content_width() <= panel.body.size.x + 1, "расшифровка должна помещаться"): return false
	for label: Label in [panel._free, panel._busy, panel._titles.gold, panel._common]:
		if not _check(label.get_theme_font_size("font_size") * canvas.get_scale().y >= 14,
				"подписи и счётчики должны сохранять не менее 14 пикселей"): return false
	for label: Label in panel.strip.get_children():
		if not label.visible:
			continue
		var font := label.get_theme_font("font")
		var points := label.get_theme_font_size("font_size")
		var extent := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points)
		if not _check(panel.strip.get_global_rect().encloses(label.get_global_rect())
				and extent.x <= label.size.x + 1 and extent.y <= label.size.y + 1,
				"%s · надпись %s в ячейке %s" % [label.text, extent, label.size]): return false
		for other: Label in panel.strip.get_children():
			if other.visible and label != other and not _check(not label.get_rect().intersects(other.get_rect()),
					"пересекаются %s и %s" % [label.text, other.text]): return false
	return true


func _scroll(panel: Control, data: Dictionary) -> bool:
	data.yard.flows.metal[0].per_minute = "-9007199254740993"
	data.yard.flows.gold[0].per_minute = "1876543210987654321"
	data.runs = [{"title":"Маршрут", "slots":["23"], "paused":true, "assignment_id":"81",
		"income":{"gold":"31","metal":"7","auto_metal":"4","cycles":"5","alloy":"0"}}]
	for i in 12:
		data.yard.flows.alloy.append({"id":str(i), "title":"Источник %s" % i,"per_minute":"0"})
	panel.present(data)
	await process_frame
	var text: String = panel.body.get_parsed_text()
	if not _check(text.contains("-9 007 199 254 740 993/мин") and text.contains("+1 876 543 210 987 654 315/мин")
			and text.contains("Поход на паузе · Маршрут")
			and text.contains("Уже зачислено за серии") and text.contains("Металл +7 (из них за разбор 4)"),
			"детали источников, похода и паузы"): return false
	if not _bounds(panel): return false
	_key(KEY_PAGEDOWN)
	var offset: float = panel.body.get_v_scroll_bar().value
	data.runs[0].income.gold = "32"
	panel.present(data)
	await process_frame
	return _check(offset > 0 and is_equal_approx(panel.body.get_v_scroll_bar().value, offset)
			and panel.body.has_focus() and panel.body.get_parsed_text().contains("Золото +32"),
			"после обновления серии нужно оставить позицию и фокус чтения")


func _counts(panel: Control) -> bool:
	var data := _sample()
	for n in 18:
		var id := str(100 + n)
		var person: Dictionary = data.heroes[0].duplicate(true)
		person.id = id
		data.heroes.append(person)
		data.yard.heroes.append({"hero_id":id, "free":n < 9})
	panel.present(data)
	await process_frame
	if not _check(panel._free.text == "Свободно 10" and panel._busy.text == "Занято 10",
			"для двухзначных счётчиков нужны полные числа"): return false
	if not _bounds(panel): return false
	for key in data.yard.flows:
		data.yard.flows[key] = []
	panel.present(data)
	await process_frame
	return _bounds(panel)


func _move_mouse(pixel: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pixel
	motion.global_position = pixel
	root.push_input(motion)


func _hint_click(home: Control) -> bool:
	var panel = home._ledger
	var point: Vector2 = home.heroes.get_global_rect().intersection(panel._hint.get_global_rect()).get_center()
	if not _check(home.heroes.get_global_rect().has_point(point) and panel._hint.get_global_rect().has_point(point),
			"для проверки подсказка должна перекрывать выбор героя"): return false
	var pixel := root.get_final_transform() * point
	_move_mouse(pixel)
	if not _check(panel._hint.visible, "перемещение на подсказку не должно открывать кнопку под ней"): return false
	landed.clear()
	home.heroes.gui_input.connect(_observe)
	_tap(pixel)
	_tap(pixel, true)
	home.heroes.gui_input.disconnect(_observe)
	if not _check(landed.is_empty() and not home.heroes.get_popup().visible and panel.strip.has_focus(),
			"одиночный и двойной щелчок по подсказке не должны попасть к герою"): return false
	home.heroes.grab_focus()
	if not _check(not panel._hint.visible, "при смене фокуса подсказка должна освободить выбор героя"): return false
	_tap(pixel)
	if not _check(home.heroes.get_popup().visible, "по открытой кнопке должен работать отдельный щелчок"): return false
	home.heroes.get_popup().hide()
	panel.strip.grab_focus()
	return true


func _focus_stocks(home: Control) -> bool:
	home.heroes.grab_focus()
	_key(KEY_UP)
	_key(KEY_UP)
	return _check(home._ledger.strip.has_focus(), "от выбора героя стрелками к запасам")


func _escape_hint(home: Control) -> bool:
	var panel = home._ledger
	_move_mouse(Vector2(4,4))
	if not _focus_stocks(home): return false
	await create_timer(0.21).timeout
	_key(KEY_ESCAPE)
	home.refresh_live(_sample(), true)
	await create_timer(0.82).timeout
	if not _check(not panel._hint.visible and panel.strip.has_focus(),
			"Esc во время ожидания должен отменить показ даже после обновления"): return false

	# Считаем полные кадры до появления, включая режим с фиксированным шагом.
	await process_frame
	if not _focus_stocks(home): return false
	var elapsed := 0.0
	while not panel._hint.visible and elapsed < 1.0:
		await process_frame
		if not panel._hint.visible:
			elapsed += home.get_process_delta_time()
	if not _check(panel._hint.is_visible_in_tree() and elapsed >= 0.7 - 0.000001,
			"при новом фокусе подсказка должна появиться не раньше 0,7 с, прошло %s" % elapsed): return false
	_key(KEY_ESCAPE)
	if not _check(not panel._hint.visible and panel.strip.has_focus(),
			"Esc должен скрыть открытую подсказку, оставив фокус на запасах"): return false
	home.refresh_live(_sample(), true)
	await create_timer(0.82).timeout
	if not _check(not panel._hint.visible, "обновление не должно снова показать подсказку"): return false

	_key(KEY_ENTER)
	if not _check(panel.visible and panel.back.has_focus(), "Enter после отмены должен сразу открыть подробности"): return false
	_key(KEY_ESCAPE)
	home.refresh_live(_sample(), true)
	await create_timer(0.77).timeout
	return _check(not panel.visible and panel.strip.has_focus() and not panel._hint.visible,
			"возврат из подробностей не должен заново открывать подсказку")


func _delayed_hint(home: Control) -> bool:
	var panel = home._ledger
	if not _check(not panel._hint.visible, "фокус не должен сразу закрывать двор подсказкой"): return false
	_key(KEY_ENTER)
	if not _check(panel.visible and panel.back.has_focus(), "Enter должен сразу открыть подробности"): return false
	await create_timer(0.8).timeout
	if not _check(not panel._hint.visible, "ожидание должно прерваться при открытии подробностей"): return false
	_key(KEY_ESCAPE)
	if not _focus_stocks(home): return false
	await create_timer(0.35).timeout
	home.heroes.grab_focus()
	panel.strip.grab_focus()
	await create_timer(0.4).timeout
	if not _check(not panel._hint.visible, "повторный фокус не должен наследовать срок прежнего"): return false
	# Обновление суммы во время ожидания не должно откладывать показ той же плашки.
	var fresh := _sample()
	fresh.gold = "23"
	home.refresh_live(fresh, true)
	await create_timer(0.2).timeout
	if not _check(not panel._hint.visible, "на 0,6 с подсказка ещё не должна появиться"): return false
	await create_timer(0.2).timeout
	return _check(panel._hint.is_visible_in_tree() and panel._hint.text.contains("Золото  23"),
			"после 0,7 с фокуса подсказка должна показать свежий запас")


func _mixed_hint(panel: Control) -> bool:
	_move_mouse(_pixel(panel.strip))
	if not _check(panel.strip.has_focus() and root.gui_get_hovered_control() == panel.strip,
			"для проверки на плашке нужны и фокус, и мышь"): return false
	await create_timer(0.8).timeout
	var count := int(panel._hint.is_visible_in_tree())
	for window in root.get_embedded_subwindows():
		if not window.visible: continue
		for node in window.find_children("*", "Label", true, false):
			if node.text == panel.strip.tooltip_text: count += 1
	if not _check(count == 1, "при фокусе и наведении ожидается одна подсказка, получено %s" % count): return false
	_move_mouse(Vector2(1,1))
	await create_timer(0.8).timeout
	return _check(not panel._hint.visible, "после ухода мыши не должна всплыть вторая подсказка")


func _native_hint(strip: Button) -> bool:
	for window in root.get_embedded_subwindows():
		if window is PopupPanel and window.visible and window.get_parent() == strip:
			return true
	return false


func _stationary_pointer(home: Control, key: Key, early: bool) -> bool:
	var panel = home._ledger
	_move_mouse(Vector2(4,4))
	if not _focus_stocks(home): return false
	_move_mouse(_pixel(panel.strip))
	await create_timer(0.13 if early else 0.8).timeout
	if not _check(panel.strip.has_focus() and root.gui_get_hovered_control() == panel.strip
			and _native_hint(panel.strip) != early, "штатная подсказка ожидается или уже открыта"): return false
	_key(key)
	if key == KEY_ENTER:
		if not _check(panel.visible and panel.back.has_focus(), "Enter сразу открывает подробности"): return false
	elif not _check(not panel.visible and panel.strip.get_node(panel.strip.focus_next).has_focus(),
			"Tab должен передать фокус следующей кнопке"): return false
	if not _check(not _native_hint(panel.strip), "подсказка должна исчезнуть в момент смены фокуса"): return false
	await create_timer(0.79).timeout
	if not _check(not _native_hint(panel.strip) and not panel._hint.visible,
			"без движения мыши прежняя подсказка не должна появиться после " + OS.get_keycode_string(key)): return false
	if key == KEY_ENTER:
		_key(KEY_ESCAPE)
		if not _check(not panel.visible and panel.strip.has_focus() and not _native_hint(panel.strip),
				"Esc возвращает фокус без прежней подсказки"): return false
		await create_timer(0.79).timeout
		if not _check(not _native_hint(panel.strip) and not panel._hint.visible,
				"после возврата без движения мыши подсказка не должна появиться заново"): return false
	_move_mouse(Vector2(4,4))
	return true


func _explain(home: Control) -> bool:
	var panel = home._ledger
	var before: Dictionary = game.snapshot.duplicate(true)
	var camera: Transform2D = home._panorama.view
	home._menu.grab_focus()
	_key(KEY_ENTER)
	if not _check(home._sheet.visible and not home.shortcut_available(), "войти в дела гильдии"): return false
	if not _focus_stocks(home): return false
	_key(KEY_ENTER)
	await process_frame
	if not _check(panel.visible and panel.back.has_focus() and not home._entrances.visible
			and panel._common.visible and panel._free.text == "Свободно 0" and panel._busy.text == "Занято 0"
			and not panel.amounts.alloy.visible, "основатель отдельно, до открытия только два запаса"): return false
	if not _bounds(panel): return false
	_key(KEY_TAB)
	if not _check(panel.body.has_focus(), "Tab должен выделить расшифровку"): return false
	_key(KEY_W)
	_key(KEY_F3)
	_tap(_pixel(home._entrances.gate), false, MOUSE_BUTTON_WHEEL_UP)
	var data := _sample()
	home.refresh_live(data, true)
	await process_frame
	var text: String = panel.body.get_parsed_text()
	if not _check(panel.body.has_focus() and panel.amounts.gold.text.begins_with("≈")
			and panel.amounts.metal.text == "0" and text.contains("9 007 199 254 740 993")
			and text.contains("18 446 744 073 709 551 615") and text.contains("Приход  +8/мин")
			and text.contains("Расход  -6/мин") and text.contains("0/мин · Простой")
			and panel._rates.gold.text == "+2/мин" and panel._rates.metal.text == "-7/мин",
			"обновление без потери фокуса, разрядов и знака потока"): return false
	if not _check(text.count("Спутник №23") == 1 and text.contains("Спутник №22 · В строю · Свободен")
			and text.contains("Спутник №23 · Резерв · В походе")
			and panel._free.text == "Свободно 1" and panel._busy.text == "Занято 1",
			"строй и резерв не определяют занятость, имя не определяет человека"): return false
	if not _bounds(panel) or not await _scroll(panel, data) or not await _counts(panel): return false
	home.refresh_live(_sample(), true)
	_key(KEY_ESCAPE)
	if not _check(panel.strip.has_focus() and not panel.visible and not home._entrances.visible,
			"Esc должен вернуть фокус к плашке"): return false
	if root.content_scale_factor == 1.0:
		for key in [KEY_ENTER, KEY_TAB]:
			for early in [true, false]:
				if not await _stationary_pointer(home, key, early): return false
		if not await _escape_hint(home): return false
	if not await _delayed_hint(home): return false
	for source in ["Приход  +8/мин", "Расход  -6/мин", "0/мин · Простой"]:
		if not _check(panel.strip.tooltip_text.contains(source) and panel._hint.is_visible_in_tree()
				and panel._hint.text.contains(source), "при наведении и фокусе должны быть видны источники"): return false
	await process_frame
	if not _hint_click(home): return false
	if root.size.x == 1280 and root.content_scale_factor == 1.0 and not await _mixed_hint(panel): return false
	_tap(_pixel(panel.strip))
	if not _check(panel.visible and panel.back.has_focus() and not panel._hint.visible,
			"щелчок должен сразу открыть детали вместо ожидающей подсказки"): return false
	home.refresh_live(game.snapshot, true)
	await process_frame
	if not _check(panel.back.has_focus() and not panel.body.get_parsed_text().contains("№23")
			and not panel.amounts.alloy.visible and panel._common.visible, "очистка предыдущего снимка"): return false
	var close := _pixel(panel.back)
	_tap(close)
	if not _second(close): return false
	print("GL_LEDGER_SIZE ", root.size, " ", root.content_scale_factor, " ", (root.get_final_transform() * panel.strip.get_global_rect()).size)
	if not _check(panel.strip.has_focus(), "вернуться к запасам"): return false
	_key(KEY_ESCAPE)
	return _check(landed.is_empty() and not panel.visible and home._menu.has_focus() and game.pending == ""
			and game.page == "home" and game.snapshot == before and home._panorama.view == camera
			and home._target_zoom == home._zoom, "просмотр и повторное нажатие должны оставить двор без изменений")


func _edge(at: Vector2, down: bool, device := 0, canceled := false) -> void:
	var event := InputEventMouseButton.new()
	event.device = device
	event.position = at
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.canceled = canceled
	root.push_input(event)


func _background(home: Control) -> bool:
	var panel = home._ledger
	var outside := Vector2(202,150)
	var inside := Vector2(620,340)
	_tap(_pixel(home._stocks))
	_edge(inside, true)
	_edge(outside, false)
	_edge(outside, true)
	_edge(inside, false)
	_edge(outside, true)
	_edge(outside, false, 1)
	_edge(outside, true)
	_edge(outside, false, 0, true)
	_edge(outside, true)
	_tap(outside, false, MOUSE_BUTTON_WHEEL_UP)
	_edge(outside, false)
	_edge(outside, true)
	var motion := InputEventMouseMotion.new()
	motion.position = inside
	root.push_input(motion)
	_edge(outside, false)
	if not _check(panel.visible, "смешанный, отменённый или прерванный жест не закрывает окно"): return false
	_tap(outside)
	if not _check(not panel.visible and home._stocks.has_focus() and not home.heroes.get_popup().visible,
			"щелчок по фону закрывает только верхнее окно"): return false
	if not _second(outside): return false
	return _check(landed.is_empty() and not home.heroes.get_popup().visible, "продолжение жеста не проходит к герою")


func _earned(home: Control, page: Control) -> bool:
	var before: String = game.snapshot.gold
	_tap(_pixel(home._entrances.gate))
	if not await _page("chapters"): return false
	if not _check(page.world.is_visible_in_tree(), "вход через карту глав"): return false
	_click(page.world.get_node("Go"))
	_tap(_pixel(page.labels.get_node("Action")))
	_tap(_pixel(page.lineup.start))
	if not await _page("chapters"): return false
	if not _check(page.cleared == 1 and page._watching, "ожидали запись первого боя"): return false
	if not await _finish_first(page): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	if not await _return_to(home._entrances.gate): return false
	var paid: String = game.snapshot.gold
	if not _check(paid != before and home._ledger.amounts.gold.text == paid
			and home._ledger._common.visible, "после победы должен обновиться запас, без потока"): return false
	if not await _store(home): return false
	_tap(_pixel(home._stocks))
	var text: String = home._ledger.body.get_parsed_text()
	_key(KEY_ESCAPE)
	return _check(text.contains("Золото  " + paid) and game.snapshot.gold == paid
			and not text.contains("/мин"), "после склада сумма должна сохраниться без нового начисления")


func _join(home: Control) -> bool:
	root.content_scale_factor = 1.0
	for i in 3: await process_frame
	_tap(_pixel(home._entrances.road))
	if not await _page("map"): return false
	var atlas = game.get_node("Map")
	var party = atlas._party
	_tap(_pixel(atlas.get_node("%Company")))
	_tap(_pixel(party._tabs[1]))
	_tap(_pixel(party._join))
	if not await _page("map"): return false
	if party.visible: _key(KEY_ESCAPE)
	if not await _return_to(home._entrances.road): return false
	_tap(_pixel(home._stocks))
	var text: String = home._ledger.body.get_parsed_text()
	_key(KEY_ESCAPE)
	return _check(game.snapshot.heroes.size() == 2 and text.contains("Свободно 1 · Занято 0")
			and text.contains("Резерв · Свободен") and text.contains("В строю · Свободен"),
			"после приёма спутник должен быть свободен в резерве главы")


func _run() -> void:
	# Дополнительные восемь проверок с неподвижной мышью ждут в сумме 13,2 с.
	deadline += 15000
	if not _rates() or not await _start(): return
	root.size = Vector2i(1280,720)
	var home = game.get_node("Home")
	var page = game.get_node("Chapters")
	if not await _prepare(home, page): return
	if not _background(home): return
	_key(KEY_PLUS)
	if not await _wait_for_camera(): return
	_key(KEY_A)
	for width in [740, 1280]:
		root.size = Vector2i(width,720)
		for factor in [1.0, 1.1, 1.25]:
			root.content_scale_factor = factor
			for i in 3: await process_frame
			if not await _explain(home): return
	if not await _earned(home, page) or not await _join(home): return
	print("GL_DESKTOP_LEDGER_OK")
	quit(0)
