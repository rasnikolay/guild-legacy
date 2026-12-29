extends "res://verification/desktop_click.gd"

# Обычный прогон завершает игру из двора с идущей вылазкой.
# GL_SETTINGS_FROM_LIST=1 проверяет тот же выход мышью из списка кампаний.
var _requests := []


func _fits(button: Button) -> bool:
	var frame := (root.get_final_transform() * root.get_visible_rect()).intersection(Rect2(Vector2.ZERO, root.size))
	var rect := root.get_final_transform() * button.get_global_rect().grow(4)
	var target := root.get_final_transform() * button.get_global_rect()
	return _check(button.is_visible_in_tree() and not button.disabled and frame.encloses(rect)
			and target.size.y >= 40 and button.size.x >= button.get_combined_minimum_size().x,
			"кнопка и рамка фокуса должны быть видны целиком " + button.text + str(rect))


func _actions(menu: Control) -> bool:
	if not _check(menu._back.has_focus() and menu._campaigns.text == "Сменить кампанию"
			and menu._exit.text == "Выйти из игры", "вход должен выделить Назад и показать обе команды"): return false
	for button: Button in [menu._campaigns, menu._exit]:
		if not _fits(button): return false
	return _check(not menu._campaigns.get_global_rect().intersects(menu._exit.get_global_rect())
			and menu._panel.get_global_rect().encloses(menu._status.get_global_rect())
			and not menu._status.get_global_rect().intersects(menu._exit.get_global_rect())
			and not menu._status.get_global_rect().intersects(menu._campaigns.get_global_rect()),
			"сообщение и обе команды целиком в окне без перекрытий")


func _last_button() -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_TAB
		event.shift_pressed = true
		event.pressed = down
		root.push_input(event)


func _repeat_accept(code: Key) -> void:
	for down in [true, true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		event.echo = down
		root.push_input(event)


func _escape(origin: Control) -> bool:
	var menu = game._settings
	if not _fits(origin._settings): return false
	# При 125 % левая часть входа из списка совпадает с кнопкой выхода.
	var point: Vector2 = root.get_final_transform() * (origin._settings.get_global_transform() * Vector2(23, 15))
	_tap(point)
	if not _actions(menu): return false
	if not _second(point) or not _check(landed.is_empty() and menu._back.has_focus()
			and _requests.is_empty(), "продолжение щелчка по настройкам не должно нажать выход"): return false
	_last_button()
	if not _check(menu._exit.has_focus(), "Shift+Tab должен привести к выходу"): return false
	for code in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		_repeat_accept(code)
		if not _check(menu._exit.has_focus() and _requests.is_empty() and not game._closing
				and not game._quit_after_save, "автоповтор не должен завершать игру"): return false
	_key(KEY_ESCAPE)
	return _check(not menu.visible and origin._settings.has_focus() and game.pending == "",
			"Esc должен вернуть фокус к входу без команды")


func _campaigns(home: Control, saves: Control) -> bool:
	var menu = game._settings
	var current: String = game.snapshot.campaign_id
	_requests.clear()
	if not _escape(home): return false
	_key(KEY_ENTER)
	if not _actions(menu): return false
	_last_button()
	_key(KEY_LEFT)
	if not _check(menu._campaigns.has_focus(), "стрелка должна выбрать смену кампании"): return false
	var point := _pixel(menu._campaigns)
	var mouse := is_equal_approx(root.content_scale_factor, 1.0)
	if mouse: _tap(point)
	else: _key(KEY_ENTER)
	if not _check(_requests == ["saves"] and game.pending == "saves" and not menu.visible,
			"из двора нужен один штатный запрос списка"): return false
	if not await _page("saves"): return false
	var entry: Button = saves._settings
	var scale: float = root.get_final_transform().get_scale().y * entry.get_global_transform().get_scale().y
	var font := entry.get_theme_font_size("font_size") * scale
	var minimum := 15.0 if root.content_scale_factor > 1.0 else 12.0
	if not _check(font >= minimum, "подпись входа должна учитывать масштаб окна"): return false
	if mouse and not _no_import(saves, point): return false
	if not _check(saves._buttons.size() >= 2, "для проверки выбора нужны две кампании"): return false
	var other: Button = saves._buttons[1 if saves._index == 0 else 0]
	_tap(_pixel(other))
	if not _check(other.has_focus(), "отметить другую строку списка"): return false
	_requests.clear()
	if not _escape(saves): return false
	_key(KEY_ENTER)
	if not _actions(menu): return false
	point = _pixel(menu._campaigns)
	_tap(point)
	if not _no_import(saves, point): return false
	if not _check(not menu.visible and game.page == "saves" and game.pending == "" and _requests.is_empty()
			and saves._settings.has_focus() and saves._buttons[saves._index] == other,
			"из списка вернуться к той же строке без повторного входа"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	return _check(game.snapshot.campaign_id == current, "просмотр списка не должен менять кампанию")


func _no_import(saves: Control, point: Vector2) -> bool:
	# В узком окне кнопка теперь ниже видимой части списка кампаний.
	var frame := root.get_final_transform() * root.get_visible_rect()
	if frame.has_point(point):
		if not _second(point): return false
	else:
		landed.clear()
		_tap(point,true)
	return _check(landed.is_empty() and not saves._file.visible and saves._pending == "",
			"продолжение щелчка по смене кампании не должно открыть импорт")


func _exit_with_run(home: Control) -> void:
	_tap(_pixel(home._buttons.begin))
	if not await _page("map"): return
	_tap(_pixel(game.get_node("Map")._depart))
	if not await _page("fight"): return
	_key(KEY_ESCAPE)
	if not await _page("home"): return
	await physics_frame
	await physics_frame
	if not _check(game._live_dirty and game.snapshot.runs.size() == 1, "нужен несохранённый ход вылазки"): return
	var before: Dictionary = game.snapshot.runs[0].duplicate(true)
	var revision := int(game.snapshot.revision)
	_requests.clear()
	_tap(_pixel(home._settings))
	game._settings._levels.music.value = 31
	_last_button()
	_key(KEY_ENTER)
	if not _check(game.pending == "home" and game._quit_after_save and not game._closing,
			"выход должен ждать сохранения"): return
	if not await _page("home"): return
	var prefs := ConfigFile.new()
	if not _check(prefs.load(game._preferences._path) == OK and prefs.get_value("audio", "music") == 31,
			"при выходе должна сохраниться последняя громкость"): return
	if not _check(game._exit_saved and not game._live_dirty and int(game.snapshot.revision) == revision + 1
			and game.snapshot.runs.size() == 1 and game.snapshot.runs[0].id == before.id
			and int(game.snapshot.runs[0].tick) > int(before.tick), "сохранить ход той же вылазки один раз"): return
	_expect_quit()


func _expect_quit() -> void:
	if not _check(_requests == ["quit"] and game._closing and not game._settings.visible and game._bridge == null,
			"выход по одной команде без повторного действия"): return
	# Сам сценарий не вызывает quit(0). Должен завершиться штатный выход.
	print("GL_SETTINGS_ENTRY_OK")


func _run() -> void:
	if not await _start(): return
	var home = game.get_node("Home")
	var saves = game.get_node("Saves")
	_tap(_pixel(home._buttons.saves))
	if not await _page("saves"): return
	game._send({"op":"create", "guild":"Дом", "founder":"Основатель"})
	if not await _page("home"): return
	home.requested.connect(func(op): _requests.append(op))
	saves.requested.connect(func(command): _requests.append(command.op))
	game._settings.quit_requested.connect(func(): _requests.append("quit"))
	for width in [740, 1280]:
		root.size = Vector2i(width, 720)
		for zoom in [1.0, 1.25]:
			root.content_scale_factor = zoom
			for i in 3: await process_frame
			if not await _campaigns(home, saves): return
			print("GL_SETTINGS_SIZE ", width, " ", zoom)
	if OS.get_environment("GL_SETTINGS_FROM_LIST") == "1":
		root.size = Vector2i(740, 720)
		for i in 3: await process_frame
		_tap(_pixel(home._buttons.saves))
		if not await _page("saves"): return
		_requests.clear()
		_tap(_pixel(saves._settings))
		_tap(_pixel(game._settings._exit))
		_expect_quit()
	else:
		root.content_scale_factor = 1.0
		for i in 3: await process_frame
		await _exit_with_run(home)
