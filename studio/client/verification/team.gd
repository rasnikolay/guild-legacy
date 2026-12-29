extends SceneTree

# godot --headless --path client --script res://verification/team.gd
# Для двух PNG нужен рендерер и один аргумент после -- (папка gl-team-* с .gl-test).
const Lineup := preload("res://r03/lineup/lineup.tscn")
const LineupDemo := preload("res://r03/lineup/demo.gd")
const PathScreen := preload("res://r04/path/path.tscn")
const PathDemo := preload("res://r04/path/demo.gd")
const SIZE := Vector2i(1280, 720)

# Ошибка в обработчике ввода может не прервать саму проверку.
class Errors extends Logger:
	var failed := false

	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify,
			error_type, _script_backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			failed = true


var _errors := Errors.new()
var _viewport := SubViewport.new()
var _folder := ""
var _failed := false
var _closes := 0


func _initialize() -> void:
	OS.add_logger(_errors)
	create_timer(15.0, true, false, true).timeout.connect(_timeout)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _run() -> void:
	_viewport.size = SIZE
	_viewport.handle_input_locally = true
	root.add_child(_viewport)
	_viewport.notify_mouse_entered()
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_folder = args[0].replace("\\", "/")
		if args.size() != 1 or not _valid_folder(_folder):
			_expect(false, "Для снимков нужна абсолютная тестовая папка gl-team-* с .gl-test")
			quit(1)
			return
		_folder = _folder.simplify_path()
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS

	for check in [_lineup, _path]:
		_closes = 0
		var completed: Variant = await check.call()
		_expect(completed == true, "Не завершена проверка %s" % check.get_method())
		if _failed or _errors.failed:
			quit(1)
			return
	print("GL_STUDIO_TEAM_OK")
	quit(0)


func _valid_folder(path: String) -> bool:
	if not path.is_absolute_path() or "://" in path or path.begins_with("//") or ".." in path.split("/"):
		return false
	if OS.get_name() != "Windows" and not path.begins_with("/"):
		return false
	path = path.simplify_path()
	if not path.get_file().begins_with("gl-team-"):
		return false
	var folder := DirAccess.open(path)
	var marker := path.path_join(".gl-test")
	if folder == null or folder.is_link(path) or folder.is_link(marker) or not folder.file_exists(marker):
		return false
	for name in ["lineup.png", "path.png"]:
		var target := path.path_join(name)
		if folder.is_link(target) or folder.dir_exists(target):
			return false
	return true


func _capture(name: String, delay := 0.0) -> void:
	if _folder.is_empty():
		return
	if delay > 0.0:
		await create_timer(delay).timeout
	await process_frame
	await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	_expect(image != null and image.get_size() == SIZE and _valid_folder(_folder)
			and image.save_png(_folder.path_join(name)) == OK, "Не записан снимок " + name)
	await process_frame


func _layout(panel: Control, expected_buttons: int) -> void:
	var bounds := Rect2(Vector2.ZERO, Vector2(SIZE))
	var occupied: Array[Rect2] = []
	var buttons := 0
	for child in panel.get_children():
		if not child is Control or child is Panel or not child.is_visible_in_tree():
			continue
		if child is Button:
			buttons += 1
		var box: Rect2 = child.get_global_rect()
		_expect(box.has_area() and bounds.encloses(box), "%s выходит за границы экрана" % child.name)
		for other in occupied:
			_expect(not box.intersects(other), "%s перекрывает соседний элемент" % child.name)
		occupied.append(box)
	_expect(buttons == expected_buttons, "%s должен показывать %d кнопок" % [panel.name, expected_buttons])


func _lineup() -> bool:
	var screen = Lineup.instantiate()
	var requests := []
	screen.apply_requested.connect(func(keys: Array): requests.append(keys.duplicate()))
	screen.close_requested.connect(func(): _closes += 1)
	_viewport.add_child(screen)
	var demo := LineupDemo.view()
	screen.present(demo)
	await process_frame
	await process_frame
	_layout(screen.get_node("Board"), 11)
	var places: Array = screen._places
	var members: Array = screen._members
	if places.size() != 5 or members.size() != 2:
		return false
	for i in 5:
		var box: Rect2 = places[i].get_global_rect()
		_expect(places[i].accessibility_name.begins_with(["F1", "F2", "B1", "B2", "B3"][i]),
				"Порядок мест должен совпадать с порядком отправки")
		if i == 2:
			_expect(box.position.y >= places[0].get_global_rect().end.y, "Задний ряд должен быть ниже переднего")
		elif i > 0:
			var previous: Rect2 = places[i - 1].get_global_rect()
			_expect(box.position.y == previous.position.y and box.position.x >= previous.end.x,
					"Места одного ряда должны идти слева направо")

	var apply: Button = screen._apply
	_expect(members[0].has_focus() and apply.disabled, "Исходный строй нельзя отправить повторно")
	_key(KEY_TAB)
	_key(KEY_ENTER)
	_expect(places[4].has_focus() and not screen._home.disabled, "Выбор второго участника должен открыть B3")
	_key(KEY_ESCAPE)
	_expect(_closes == 0 and members[1].has_focus() and screen._home.disabled,
			"Esc при выборе должен снять его без выхода")

	_click(places[0])
	_click(places[4])
	_expect(places[0].accessibility_name.contains(demo.available[1].role)
			and places[4].accessibility_name.contains(demo.available[0].role) and not apply.disabled,
			"После обмена F1 и B3 должны поменяться обе роли")
	await _capture("lineup.png")
	_click(places[0])
	_click(screen._home)
	_expect(requests.is_empty() and not apply.disabled, "Предпросмотр не должен отправлять строй")
	var expected := [null, null, null, null, demo.slots[0]]
	_click(apply)
	_click(apply)
	_expect(requests == [expected] and apply.disabled and _closes == 0,
			"Двойное подтверждение должно отправить пять мест с одним участником на B3 один раз")
	screen.show_error("Отказ А")
	_expect(screen.get_node("Board/Notice/Text").text == "Отказ А" and not apply.disabled
			and members[0].has_focus(), "Отказ должен вернуть редактирование и показать причину")
	# От первого участника через второго и единственное занятое место к подтверждению.
	for i in 3:
		_key(KEY_TAB)
	_expect(apply.has_focus(), "Tab должен пропустить свободные места и недоступные действия")
	_key(KEY_ENTER)
	_expect(requests == [expected, expected], "После ошибки должен повториться тот же строй")
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	_expect(_closes == 1 and requests.size() == 2, "До ответа Esc должен закрыть экран однократно")

	screen.present(LineupDemo.view())
	_expect(members[0].has_focus() and apply.disabled and screen._reset.disabled
			and places[0].accessibility_name.contains(demo.available[0].role)
			and places[4].accessibility_name.contains(demo.available[1].role),
			"Новый показ должен восстановить исходные места без старого предпросмотра")
	screen.free()
	return true


func _cards(screen, demo: Dictionary) -> void:
	var options: Array = demo.options
	_layout(screen.get_node("Stage"), options.size() + 2)
	_expect(screen._cards.size() == options.size() and screen._confirm.disabled
			and screen._cards[0].has_focus(), "Новое предложение должно открыться без подтверждения")
	var bottom := 0.0
	for i in options.size():
		var card: Button = screen._cards[i]
		var box := card.get_global_rect()
		_expect(box.position.y >= bottom and card.accessibility_name.begins_with(options[i].title)
				and not card.get_node("Mark").visible, "Карточки должны идти сверху вниз в порядке предложения")
		bottom = box.end.y


func _path() -> bool:
	var screen = PathScreen.instantiate()
	var requests: Array[String] = []
	screen.choice_requested.connect(func(token: String): requests.append(token))
	screen.close_requested.connect(func(): _closes += 1)
	_viewport.add_child(screen)
	var demo := PathDemo.view()
	screen.present(demo)
	await process_frame
	await process_frame
	_cards(screen, demo)
	var confirm: Button = screen._confirm
	var second: Dictionary = demo.options[1]
	_click(screen._cards[1])
	_expect(requests.is_empty() and confirm.has_focus() and screen._cards[1].get_node("Mark").visible
			and screen._detail.text.contains(second.consequence), "Щелчок должен показать последствия до отправки")
	_key(KEY_ENTER)
	_expect(requests == [second.token] and confirm.disabled, "Enter должен отправить второй вариант")
	screen.present(PathDemo.view())
	_key(KEY_1)
	_click(confirm)
	_expect(requests == [second.token] and confirm.disabled and screen._cards[0].disabled
			and screen._cards[1].disabled, "Повторный показ не должен разрешить второй ответ")
	screen.show_error("Отказ Б")
	_expect(screen._notice.text == "Отказ Б" and screen._cards[1].has_focus()
			and screen._cards[1].get_node("Mark").visible and not confirm.disabled,
			"После ошибки должны сохраниться выбор и возможность повтора")
	_click(confirm)
	_expect(requests == [second.token, second.token], "Повтор должен отправить тот же ключ")

	var effects := PathDemo.effects()
	screen.present(effects)
	await process_frame
	await process_frame
	_cards(screen, effects)
	var third: Dictionary = effects.options[2]
	_key(KEY_3)
	_expect(confirm.has_focus() and screen._cards[2].get_node("Mark").visible
			and screen._detail.text.contains(third.consequence) and screen._detail.text.contains(third.duration)
			and requests.size() == 2, "Цифра 3 должна показать последствия и срок до подтверждения")
	# Даём light.gd дорисовать линии до третьей карточки.
	await _capture("path.png", 0.75)
	_key(KEY_ENTER)
	_expect(requests == [second.token, second.token, third.token] and _closes == 0,
			"Подтверждение должно отправить ключ нового предложения")
	_key(KEY_ESCAPE)
	_expect(_closes == 1 and requests.size() == 3, "Esc должен запросить выход без повторной отправки")
	screen.hide()
	_key(KEY_ESCAPE)
	_expect(_closes == 1, "Скрытый экран не должен реагировать на Esc")
	screen.free()
	return true


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		_viewport.push_input(event, true)


func _click(button: Button) -> void:
	_expect(button.is_visible_in_tree(), "Кнопка для щелчка должна быть видна")
	var point := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	_viewport.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		_viewport.push_input(event, true)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)


func _timeout() -> void:
	_expect(false, "Проверка экранов подготовки не завершилась за 15 секунд")
	quit(1)
