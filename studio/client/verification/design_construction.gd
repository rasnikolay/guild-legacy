extends SceneTree

const Screen := preload("res://studio/construction/construction.gd")
const Preview := preload("res://studio/construction/preview.gd")
const Room := preload("res://studio/design/room.gd")
const SIZES := [Vector2i(740,720), Vector2i(1280,720), Vector2i(1710,1040)]
var sample := preload("res://studio/construction/preview.tscn").instantiate() as Preview
var screen := preload("res://studio/construction/construction.tscn").instantiate() as Screen
var room := screen.room
var sent := []
var lands := []
var failed := false
var errors := preload("res://verification/desktop_entry.gd").Errors.new()


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not failed:
		failed = true
		push_error("Строительство · " + clue)


func _run() -> void:
	create_timer(25).timeout.connect(func(): quit(1))
	root.add_child(sample)
	sample.reset()
	root.add_child(screen)
	screen.requested.connect(func(request): sent.append(request))
	screen.land_requested.connect(func(plot,work): lands.append([plot,work]))
	var canvas := root.content_scale_size
	await _sizes()
	await _guard_route()
	await _confirmation()
	await _assistance()
	await _expiry()
	await _late_help()
	await _interruption()
	await _leaving()
	await _retry()
	if OS.get_cmdline_user_args().has("recorded"): await _recorded()
	screen.reset()
	_expect(root.content_scale_size == canvas and screen._timer.is_stopped(),
		"Выход должен восстановить холст и отключить обновления")
	if not failed and not errors.failed: print("DESIGN_CONSTRUCTION_OK")
	quit(1 if failed or errors.failed else 0)


func _settle() -> void:
	for i in 5: await process_frame


func _key(code: Key, repeats := 0) -> void:
	for i in repeats + 2:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = i <= repeats
		event.echo = i > 0 and event.pressed
		root.push_input(event,true)


func _click(button: Button, double := false) -> void:
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = button.get_global_rect().get_center()
		event.global_position = event.position
		event.pressed = down
		event.double_click = double and down
		root.push_input(event,true)


func _next() -> Dictionary:
	sample._generation += 1
	# Числа после JSON.parse_string имеют тип float, как в клиенте.
	return JSON.parse_string(JSON.stringify(sample.snapshot()))


func _reply() -> void:
	_expect(screen.receive({"ok":true,"page":"home","home":_next()}), "Ответ должен остаться на стройке")


func _start(index: int) -> void:
	screen.reset()
	sent.clear()
	screen.open(index)
	_expect(sent == [{"op":"lands"}], "Вход должен запросить один свежий снимок")
	_reply()
	sent.clear()


func _sizes() -> void:
	for dims: Vector2i in SIZES:
		root.size = dims
		for scale: float in [1.0,1.25]:
			root.content_scale_factor = scale
			for i in 2:
				sample.guarded = [i == 0,i == 0]
				_start(i)
				await _settle()
				var issues := Room.check(room.size,room.header.get_rect(),room.panorama.get_rect(),room.service.get_rect())
				_expect(issues.is_empty()," · ".join(issues))
				var panel := room.service.get_global_rect()
				for element: Control in [room.tabs[0],room.tabs[1],room.guard,room.heading,room.rate,room.action]:
					_expect(element.is_visible_in_tree() and panel.encloses(element.get_global_rect()),
						"Действие и прогноз должны помещаться в панель %s %s %s" % [dims,scale,element.name])
				_expect(room.action.size.y == 48 and room.hint.get_theme_font_size("font_size") == 14,
					"Сохраните высоту действия и роль пояснения")
				_expect(room.tabs[i].has_focus() and room.action.text.ends_with("%d с" % sample.DURATION[i]),
					"Фокус и срок должны относиться к выбранной постройке")
				if i == 0:
					_expect("+18 → +24/мин" in room.rate.text, "Нужны действующая ставка и прогноз")
				else:
					_expect("нет караула" in room.rate.text and "+4/мин" in room.rate.text,
						"Без караула нужно объяснить простой и потенциальный эффект")


func _guard_route() -> void:
	sample.amounts = [13,0]
	_start(1)
	await _settle()
	_expect(room.action.disabled and "Не хватает 5" in room._balances[0].text
			and "Не хватает 12" in room._balances[1].text, "Смета должна показать обе недостающие суммы")
	_click(room.guard)
	_expect(lands == [[1,1]] and not screen.visible and sent.is_empty(), "В караул передаются участок и адрес возврата")
	sample.amounts = [21,12]
	sample.guarded = [true,true]
	_start(lands[0][1])
	_expect(room.heading.text == "Камнерезная мастерская" and "+12 → +16/мин" in room.rate.text,
		"После назначения нужно открыть прежнюю работу с новой ставкой")


func _confirmation() -> void:
	_start(0)
	await _settle()
	_click(room.action)
	await _settle()
	_expect(screen.confirmation.cancel.has_focus() and sent.is_empty(), "Первый щелчок только показывает смету")
	_key(KEY_ENTER)
	await _settle()
	_expect(sent.is_empty() and room.action.has_focus(), "Enter на отмене не должен покупать стройку")
	_key(KEY_SPACE)
	await _settle()
	var shown := screen._data
	screen.confirmation.action.grab_focus()
	_key(KEY_ENTER, 8)
	_key(KEY_ENTER)
	_expect(sent == [{"op":"land","key":shown.key,"revision":shown.revision,"order":{"action":"build","index":0}}],
		"Одно подтверждение должно списать материалы только по просмотренной смете")
	sample.amounts = [3,0]
	sample.remaining[0] = 30
	_reply()
	await _settle()
	_expect(room.site.seconds.text == "30 с" and room.action.has_focus() and room.site.is_processing(),
		"После оплаты нужны обратный отсчёт и доступное ускорение")


func _assistance() -> void:
	sent.clear()
	_key(KEY_SPACE,12)
	_key(KEY_ENTER,8)
	_click(room.site.seconds)
	_click(room.action)
	_expect(sent.size() == 1, "Следующий приказ должен дождаться ответа")
	for i in 4:
		_expect(sent.size() == i+1 and sent.back().order == {"action":"assist","index":0}
			and sent.back().key == screen._data.key, "Каждое отдельное нажатие требует нового ключа")
		sample.remaining[0] -= 1
		_reply()
	_expect(sent.size() == 4 and room.site.seconds.text == "26 с", "Удержание не должно создавать помощь")
	sample.remaining[0] = 1
	screen._read()
	_reply()
	sent.clear()
	_click(room.action)
	_click(room.action,true)
	sample.remaining[0] = 0
	sample.built[0] = true
	_reply()
	_key(KEY_SPACE)
	_expect(sent.size() == 1 and sent[0].order.action == "assist" and not room.site.seconds.visible
		and not room.action.visible and not room.site.is_processing(), "Последняя секунда не должна покупать следующую стройку")
	_expect(room.rate.text == "Брёвна · +24/мин", "После завершения нужна реальная ставка")


func _expiry() -> void:
	sample.built[0] = false
	sample.remaining[1] = 1
	_start(1)
	_expect(screen._timer.wait_time == 1 and not screen._timer.is_stopped(), "Во время работы нужно читать время")
	sample.remaining[1] = 0
	sample.built[1] = true
	screen._timer.timeout.emit()
	_reply()
	_expect(sent.size() == 2 and sent[0].op == "lands" and sent[1].order == {"action":"settle"},
		"По истечении времени требуется сверка без повторной оплаты")
	_reply()
	await _settle()
	_expect(room.site.marker.text == "Построено" and not room.action.visible, "Постройка должна завершиться сама")
	sample.built[1] = false


func _late_help() -> void:
	sample.remaining[1] = 2
	_start(1)
	await _settle()
	_click(room.action)
	_click(room.action)
	sample.remaining[1] = 0
	sample.built[1] = true
	screen.receive({"ok":false,"home":_next(),"error":"Уже построено."})
	_expect(sent.size() == 1 and not room.retry.visible and room.site.marker.text == "Построено",
		"Если срок истёк в пути, нужно снять лишние нажатия и показать готовый объект")
	sample.built[1] = false


func _interruption() -> void:
	sample.amounts = [21,12]
	_start(1)
	await _settle()
	_click(room.action)
	await _settle()
	screen.sync_after_run(_next())
	_expect(screen.confirmation == null and sent.is_empty() and room.tabs[1].has_focus(),
		"Смена ревизии должна отменить прежнюю смету")
	_click(room.action)
	await _settle()
	_click(screen.confirmation.action)
	_expect(screen.sync_after_run(_next()) and sent.size() == 1 and screen._pending.is_empty(),
		"После похода нужно снять устаревший приказ из очереди")


func _leaving() -> void:
	_start(0)
	await _settle()
	_click(room.action)
	screen.reset()
	_expect(screen.confirmation == null and screen._timer.is_stopped(), "Сброс сметы должен остановить чтение")
	_start(0)
	screen._read()
	_key(KEY_ESCAPE)
	_expect(screen.visible, "Выход должен дождаться ответа")
	_reply()
	_expect(not screen.visible and sent == [{"op":"lands"}], "На выходе не должно быть дополнительной оплаты")


func _retry() -> void:
	screen.reset()
	screen.open(0)
	screen.receive({"ok":true,"home":{"lands":{"plots":[]}}})
	await _settle()
	_expect(room.retry.has_focus() and not room.action.is_visible_in_tree(),
		"Старый снимок без works не должен открывать оплату")
	sent.clear()
	_click(room.retry)
	_expect(sent == [{"op":"lands"}], "Повтор должен только перечитать данные")
	_reply()
	screen.receive({"ok":false,"page":"saves"})
	_expect(not screen.visible and screen._data.is_empty(), "Смена профиля должна сбросить смету")


# Пять снимков lands из учебной кампании. Здесь нет соединения с адаптером.
func _recorded() -> void:
	var home := OS.get_environment("HOME")
	if not home.begins_with("/private/tmp/gl-") or not OS.get_user_data_dir().begins_with(home + "/"):
		_expect(false,"Для записанных ответов нужен отдельный временный профиль")
		return
	var frames: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://construction.json"))
	if not frames is Array or frames.size() != 5:
		_expect(false,"Нужны пять ответов учебной кампании")
		return
	for dims in SIZES:
		root.size = dims
		for scale: float in [1.0,1.25]:
			root.content_scale_factor = scale
			sent.clear()
			screen.open()
			for i in frames.size():
				screen.receive({"ok":true,"home":{"campaign_id":"recorded","lands":frames[i]}})
				await _settle()
				var panel := room.service.get_global_rect()
				_expect(not room.retry.visible and panel.encloses(room.guard.get_global_rect()),
					"Нужно принять снимок %d" % i)
				if i != 3:
					_expect(panel.encloses(room.action.get_global_rect()),"Действие за краем панели · %s %s" % [dims,scale])
				match i:
					0: await _buy()
					1, 2:
						_expect(room.site.seconds.text == ("%d с" % (31-i)), "Секунды должны совпасть со снимком")
						if i == 1: _click(room.action)
						else: screen._read()
					3:
						_expect(not room.action.visible and sent.back().order == {"action":"settle"},
							"Истекший срок должен закрыть помощь")
						screen.receive({"ok":true,"home":{"campaign_id":"recorded","lands":frames[3]}})
						_click(room.tabs[1])
						await _settle()
						await _buy()
					4:
						_expect(room.site.seconds.text == "35 с" and room.site._works[0].built and not room.site._works[1].built,
							"Нужны одна готовая площадка и одна стройка")
			screen.reset()
	print("DESIGN_CONSTRUCTION_RECORDED 6 × 5")


func _buy() -> void:
	_click(room.action)
	await _settle()
	_click(screen.confirmation.action)
	_expect(sent.back().order == {"action":"build","index":screen._index}, "Нужно купить выбранный объект")
