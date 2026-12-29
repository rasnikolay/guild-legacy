extends SceneTree

const Battle := preload("res://features/battle/battle.tscn")

var _viewport := SubViewport.new()
var _scene
var _toolbar: HBoxContainer
var _failed := false
var _changes: Array[int] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_viewport.size = Vector2i(1280, 720)
	_viewport.handle_input_locally = true
	root.add_child(_viewport)
	_viewport.notify_mouse_entered()
	for check in [_buttons, _keyboard, _paused, _rapid, _complete]:
		_scene = Battle.instantiate()
		_viewport.add_child(_scene)
		_toolbar = _scene.get_node("Interface/HUD/Top/Tempo")
		_scene.get_node("Interface/Mute").button_pressed = true
		var encounter = ClassDB.instantiate(&"GuildBattle")
		var targets := [{"id": 1, "hp": 1, "damage": 1}]
		if not encounter.configure(10, 3, targets):
			push_error("Не удалось создать контрольный бой")
			quit(1)
			return
		_scene.start({"encounter": 1, "hero_hp": 10, "targets": targets,
				"equipped": {"wide": false}, "battle": encounter})
		_scene.set_physics_process(false)
		_changes.clear()
		_scene._hud.speed_requested.connect(func(speed: int): _changes.append(speed))
		await _settle()
		await check.call()
		_scene.free()
	if not _failed:
		print("GL_TEMPO_OK")
	quit(1 if _failed else 0)


func _buttons() -> void:
	var area := _toolbar.get_global_rect()
	_expect(area.size == Vector2(192, 44), "Панель должна оставаться компактной")
	for child: Button in _toolbar.get_children():
		var rect := child.get_global_rect()
		_expect(area.encloses(rect) and rect.size.x >= 44 and rect.size.y >= 44,
				"У каждой кнопки должна быть доступная область нажатия")
		_expect(not child.accessibility_name.is_empty(), "У каждой кнопки должно быть имя")
	_click(_toolbar.get_node("Double"))
	_click(_toolbar.get_node("Fast"))
	_click(_toolbar.get_node("Fast"))
	_click(_toolbar.get_node("Normal"))
	_expect(_changes == [2, 4, 1] and _scene._speed == 1, "Скорость должна меняться однократно")


func _keyboard() -> void:
	for code in [KEY_1, KEY_2, KEY_4, KEY_KP_1, KEY_KP_2, KEY_KP_4]:
		_key(code)
		var rate: int = {KEY_1: 1, KEY_2: 2, KEY_4: 4, KEY_KP_1: 1, KEY_KP_2: 2, KEY_KP_4: 4}[code]
		_expect(_scene._speed == rate, "Цифра должна менять темп")
		_key(KEY_SPACE)
		_expect(_scene._speed == 0, "Пробел должен ставить на паузу")
		_key(KEY_SPACE)
		_expect(_scene._speed == rate, "Пробел должен восстанавливать выбранную скорость")
	var normal: Button = _toolbar.get_node("Normal")
	normal.grab_focus()
	_key(KEY_TAB)
	_expect(_toolbar.get_node("Double").has_focus(), "Tab должен переводить фокус на ×2")
	_key(KEY_ENTER)
	_expect(_scene._speed == 2, "Enter должен выбирать скорость в фокусе")


func _paused() -> void:
	_key(KEY_4)
	var pause: Button = _toolbar.get_node("Pause")
	_click(pause)
	var tick: int = _scene._tick
	_scene._physics_process(1.0 / 60)
	_expect(_scene._tick == tick and pause.tooltip_text.contains("×4"),
			"Пауза должна остановить бой и оставить скорость возобновления")
	_expect(_scene._hud._message.text.contains("продолжить"), "Подсказка должна учитывать паузу")
	_click(_scene.get_node("Interface/HUD/Bottom/Action"))
	var message: String = _scene._hud._message.text
	_click(pause)
	_expect(_scene._speed == 4, "Продолжение должно вернуть ×4")
	_click(pause)
	_click(_toolbar.get_node("Double"))
	_expect(_scene._speed == 2, "Выбор ×2 на паузе должен сразу продолжить бой")
	_expect(message.contains("в очереди") and _scene._hud._message.text == message,
			"Переключение не должно вытеснить сообщение о приказе")


func _rapid() -> void:
	for rate in [4, 1, 2, 0, 4, 1, 2]:
		_scene._hud.speed_requested.emit(rate)
		await process_frame
		_expect(_scene._speed == rate, "Анимация не должна задерживать управление")
	await create_timer(0.23).timeout
	_expect(is_equal_approx(_toolbar.get("_offset"), 1.0), "Метка должна остановиться на ×2")


func _complete() -> void:
	_key(KEY_4)
	for i in 200:
		_scene._physics_process(1.0 / 60)
		if _scene._state.finished:
			break
	_expect(_scene._state.finished, "Контрольная встреча должна завершиться")
	_click(_toolbar.get_node("Pause"))
	_key(KEY_2)
	_expect(_scene._speed == 4 and _changes.is_empty(), "После исхода скорость не должна меняться")
	for button: Button in _toolbar.get_children():
		_expect(button.disabled, "После исхода кнопка должна быть недоступна")


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		_viewport.push_input(event, true)


func _click(control: Control, button := MOUSE_BUTTON_LEFT) -> void:
	var point := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	_viewport.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = button
		event.pressed = down
		_viewport.push_input(event, true)


func _settle() -> void:
	# Контейнеры применяют размеры и прокрутку отложенно.
	await process_frame
	await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failed = true
