extends SceneTree

# Настройки только в памяти. Запрос режима окна записываем без его применения.
const Settings := preload("res://studio/settings.gd")
var menu := Settings.new()
var origin := Button.new()
var config := ConfigFile.new()
var changes := []
var modes := []
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> void:
	if not ok:
		failed = true
		push_error(clue)


func _key(code: Key, repeats := 0, echo_only := false) -> void:
	for i in repeats + 2:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = i <= repeats
		event.echo = event.pressed and (i > 0 or echo_only)
		root.push_input(event, true)


func _read() -> void:
	config.set_value("window", "size", Vector2i(1280, 720))
	config.set_value("window", "fullscreen", true)
	config.set_value("audio", "music", 31)
	config.set_value("audio", "effects_muted", true)
	var defaults := config.encode_to_text()
	for raw in [1, 1.0, "true", true, false, null]:
		config = ConfigFile.new()
		config.parse(defaults)
		if raw != null:
			config.set_value("window", "reduced_motion", raw)
		var before := config.encode_to_text()
		menu.setup(config, null, false)
		_check(menu._motion.button_pressed == (raw is bool and raw),
				"При чтении только логическое значение true должно включить режим")
		_check(config.encode_to_text() == before and changes.is_empty() and modes.is_empty(),
				"Чтение настроек не должно отправлять команды или исправлять конфигурацию")


func _open(fullscreen := true) -> void:
	origin.grab_focus()
	menu.open(fullscreen)
	_check(menu._back.has_focus() and not menu._motion.is_visible_in_tree(),
			"При открытии фокус должен быть на кнопке возврата, а переключатель скрыт")
	_key(KEY_TAB)
	_key(KEY_RIGHT)
	_check(menu._help.visible and not menu._motion.is_visible_in_tree(),
			"В справке не должно быть переключателя движения")
	_key(KEY_RIGHT)
	_key(KEY_TAB)
	_check(menu._screen.has_focus(), "Первой командой экрана должен оставаться режим окна")
	_key(KEY_RIGHT)
	_check(menu._motion.has_focus(), "Стрелка вправо должна выбирать движение")


func _keyboard() -> void:
	var aspect := root.content_scale_aspect
	_open()
	var expected := ConfigFile.new()
	expected.parse(config.encode_to_text())
	var before := [root.mode, root.size, menu._screen.icon, menu._screen.text, menu._resolution.text,
			menu.muted, menu._levels.music.value, menu._switches.effects.button_pressed]
	for code in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		for enabled in [true, false]:
			changes.clear()
			_key(code, 2)
			expected.set_value("window", "reduced_motion", enabled)
			_check(changes == [enabled] and config.encode_to_text() == expected.encode_to_text(),
					"Одно нажатие с эхом должно изменить только настройку движения и дать один сигнал")
			_key(code, 1, true)
			_check(changes == [enabled] and menu._motion.button_pressed == enabled and menu._motion.has_focus(),
					"Автоповтор без первого нажатия не должен менять выбор или забирать фокус")
			var state := "Включено" if enabled else "Выключено"
			_check(state in menu._motion.accessibility_name and "Меньше движения" in menu._motion.text
					and "Двор и меню" in menu._motion.accessibility_description,
					"Переключатель должен сообщать состояние и область действия")
	_check(modes.is_empty() and menu._screen.button_pressed and before == [root.mode, root.size,
			menu._screen.icon, menu._screen.text, menu._resolution.text, menu.muted,
			menu._levels.music.value, menu._switches.effects.button_pressed],
			"Переключение движения должно сохранять режим окна и состояние звука")
	_key(KEY_LEFT)
	_key(KEY_TAB)
	_check(menu._motion.has_focus(), "Tab должен переводить фокус от режима окна к движению")
	_key(KEY_TAB)
	_check(menu._campaigns.has_focus(), "После движения Tab должен переходить к смене кампании")
	_key(KEY_ESCAPE)
	_check(not menu.visible and origin.has_focus() and root.content_scale_aspect == aspect,
			"Esc должен закрыть настройки и вернуть фокус и прежние пропорции")


func _bounds(node: Control) -> Rect2:
	return root.get_final_transform() * node.get_global_rect()


func _click() -> void:
	var enabled := not menu._motion.button_pressed
	var caption := menu._motion.text
	changes.clear()
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = _bounds(menu._motion).get_center()
		event.global_position = event.position
		event.pressed = down
		root.push_input(event)
	_check(changes == [enabled] and modes.is_empty() and menu._motion.text != caption,
			"Щелчок должен менять подпись движения без запроса смены режима окна")


func _restore() -> void:
	_open()
	_click()
	_key(KEY_ESCAPE)
	var stored := config.encode_to_text()
	config = ConfigFile.new()
	changes.clear()
	menu.setup(config, null, false)
	_check(config.parse(stored) == OK, "Сохранённая настройка должна читаться из текста")
	menu.setup(config, null, false)
	_open()
	_check(menu._motion.button_pressed and changes.is_empty() and modes.is_empty(),
			"Повторный вход должен восстановить выбор без сигнала")
	_key(KEY_ESCAPE)


func _layout() -> void:
	var frame := Rect2(Vector2.ZERO, root.size)
	var content := _bounds(menu._content)
	for button: Button in [menu._screen, menu._motion]:
		var box := _bounds(button)
		var focus := box.grow(3)
		_check(button.is_visible_in_tree() and frame.encloses(focus) and content.encloses(focus)
				and button.size.x >= button.get_combined_minimum_size().x
				and (root.size.y < 720 or box.size.y >= 40),
				"Обе кнопки и их рамки фокуса должны помещаться в окне %s × %s" % [root.size, root.content_scale_factor])
		_check(not focus.intersects(_bounds(menu._resolution))
				and (not menu._status.visible or not focus.intersects(_bounds(menu._status))),
				"Команды не должны закрывать разрешение и сообщение о сохранении")
	_check(_bounds(menu._screen).end.x + 6 <= _bounds(menu._motion).position.x,
			"Между командами должен оставаться зазор для фокуса")


func _sizes() -> void:
	for dimensions in [Vector2i(640, 360), Vector2i(740, 720), Vector2i(1280, 720), Vector2i(1710, 1040)]:
		root.size = dimensions
		for zoom in [1.0, 1.25]:
			root.content_scale_factor = zoom
			await process_frame
			await process_frame
			for fullscreen in [false, true]:
				_open(fullscreen)
				await process_frame
				for saved in [true, false]:
					menu.saved(saved)
					_layout()
					_click()
					_layout()
				_key(KEY_ESCAPE)
				_check(origin.has_focus(), "Esc на переключателе должен вернуть фокус к входу")


func _run() -> void:
	root.add_child(origin)
	root.add_child(menu)
	menu.changed.connect(func(): changes.append(config.get_value("window", "reduced_motion")))
	menu.fullscreen_requested.connect(func(enabled): modes.append(enabled))
	_read()
	_keyboard()
	_restore()
	await _sizes()
	menu.free()
	origin.free()
	if not failed:
		print("GL_SETTINGS_MOTION_OK")
	quit(int(failed))
