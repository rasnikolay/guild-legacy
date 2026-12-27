extends SceneTree

# godot --headless --path client --script res://verification/team_gate.gd
# Для PNG нужен рендерер и после -- новая папка gl-team_gate-* с файлом .gl-test.
const Gate := preload("res://r03/gate/gate.tscn")
const SIZE := Vector2i(1280, 720)
const MAX_FRAMES := 1200
const TOTAL := 200

var _viewport := SubViewport.new()
var _gate
var _requests: Array[Dictionary] = []
var _errors := InputErrors.new()
var _failed := false
var _frames := 0
var _folder := ""


# Ошибка в обработчике ввода может не прервать сам сценарий.
class InputErrors extends Logger:
	var failed := false

	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify,
			error_type, _script_backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			failed = true


func _initialize() -> void:
	OS.add_logger(_errors)
	process_frame.connect(_count_frame)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _count_frame() -> void:
	_frames += 1
	if _frames >= MAX_FRAMES:
		_expect(false, "Проверка меню не завершилась за %d кадров" % MAX_FRAMES)
		quit(1)


func _run() -> void:
	_viewport.size = SIZE
	_viewport.handle_input_locally = true
	root.add_child(_viewport)
	_viewport.notify_mouse_entered()
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_folder = args[0].replace("\\", "/")
		if args.size() != 1 or not _new_folder(_folder):
			_expect(false, "Для снимков нужна новая абсолютная папка gl-team_gate-* только с .gl-test")
			quit(1)
			return
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS

	for check in [_empty, _navigation, _missing_key, _backup, _confirm, _expired]:
		_requests.clear()
		_gate = Gate.instantiate()
		_gate.requested.connect(func(command: Dictionary): _requests.append(command.duplicate()))
		_viewport.add_child(_gate)
		var completed: Variant = await check.call()
		_expect(completed == true, "Не завершена проверка %s" % check.get_method())
		_gate.free()
		if _failed or _errors.failed:
			quit(1)
			return
	print("GL_TEAM_GATE_OK")
	quit(0)


func _expect(condition: bool, message: String) -> void:
	if not condition and not _failed:
		_failed = true
		push_error("Меню копий · " + message)


func _settle() -> void:
	await process_frame
	await process_frame


func _key(code: Key, shift := false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.shift_pressed = shift
		event.pressed = down
		_viewport.push_input(event, true)


func _mouse(point: Vector2, index: MouseButton, twice := false) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	_viewport.push_input(motion, true)
	for click in (2 if twice else 1):
		for down in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = index
			event.position = point
			event.global_position = point
			event.factor = 1.0
			event.double_click = click == 1 and down
			event.pressed = down
			_viewport.push_input(event, true)


func _click(button: Button, twice := false) -> void:
	var box := button.get_global_rect()
	_expect(button.is_visible_in_tree() and Rect2(Vector2.ZERO, Vector2(SIZE)).encloses(box),
			"Кнопка «%s» должна быть на экране" % button.text)
	if not _failed:
		_mouse(box.get_center(), MOUSE_BUTTON_LEFT, twice)


func _focused(button: Button) -> bool:
	return button.is_visible_in_tree() and not button.disabled and _viewport.gui_get_focus_owner() == button


func _layout(panel: Control, children: Array) -> void:
	var bounds := panel.get_global_rect()
	_expect(Rect2(Vector2.ZERO, Vector2(SIZE)).encloses(bounds), "%s выходит за границы экрана" % panel.name)
	var occupied: Array[Control] = []
	for child: Control in children:
		if not child.is_visible_in_tree():
			continue
		var box := child.get_global_rect()
		_expect(box.has_area() and bounds.encloses(box), "%s выходит за границы %s" % [child.name, panel.name])
		for other in occupied:
			if child is Label and other is Label and panel in [_gate._empty, _gate._header]:
				continue # У центрированных подписей могут пересекаться вертикальные поля.
			_expect(not box.intersects(other.get_global_rect()), "%s перекрывает %s" % [child.name, other.name])
		occupied.append(child)


func _page(panel: Control) -> void:
	var header: Control = _gate.get_node("Board/Header")
	_expect(panel.is_visible_in_tree(), "Не видна область %s" % panel.name)
	_layout(_gate.get_node("Board"), [header, _gate._empty, _gate._list, _gate._review, _gate._notice])
	_layout(header, header.get_children())
	if panel != _gate._list:
		_layout(panel, panel.get_children())


func _empty() -> bool:
	_gate.present({"rows": []})
	await _settle()
	_page(_gate._empty)
	_key(KEY_ESCAPE)
	_expect(_focused(_gate._demo) and not _gate._import.disabled and _requests.is_empty(),
			"В пустом меню Esc должен оставить фокус на создании отряда без запроса")
	await _capture("empty.png")
	_click(_gate._demo, true)
	_expect(_requests == [{"op": "demo"}] and _gate._demo.disabled and _gate._import.disabled,
			"Двойной щелчок должен запросить один учебный отряд и заблокировать меню")
	return true


func _row(i: int) -> Dictionary:
	return {"key": "key-%d" % (700 + i), "number": "№ %05d" % (900 - i),
			"label": "Общий заголовок", "detail": "Запись для проверки", "valid": true}


func _visible_row(index: int, entry: Dictionary) -> void:
	var card: Control = _gate._rows.get_child(index)
	_layout(_gate._list, [card, _gate._list.get_v_scroll_bar()])
	_layout(card, card.get_children())
	var texts := PackedStringArray()
	for child in card.get_children():
		if child is Label and child.is_visible_in_tree():
			texts.append(child.text)
			var width: float = child.get_theme_font(&"font").get_string_size(child.text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, child.get_theme_font_size(&"font_size")).x
			if width > child.size.x:
				_expect(child.clip_text and child.text in card.tooltip_text,
						"Сокращённая подпись должна быть доступна целиком в подсказке строки")
	_expect(entry.number in texts and entry.label in texts,
			"Строка %d должна показать исходные название и номер %s" % [index + 1, entry.number])
	_expect(entry.detail in "\n".join(texts), "Строка %d должна сохранить полное описание" % [index + 1])


func _navigation() -> bool:
	var rows := []
	for i in TOTAL:
		rows.append(_row(i))
	var last: Dictionary = rows.back()
	last.label = "Ш".repeat(512)
	last.detail = "Длинное описание ".repeat(40)
	_gate.present({"rows": rows})
	await _settle()
	_page(_gate._list)
	var list: ScrollContainer = _gate._list
	var actions: Array = _gate._buttons
	_expect(actions.size() == TOTAL and _focused(actions[0].open), "Список должен начать с первой из 200 записей")
	if _failed:
		return false
	_visible_row(0, rows[0])
	_key(KEY_DOWN)
	_key(KEY_RIGHT)
	_expect(_focused(actions[1].backup), "Вниз и вправо должны выбрать резерв второй строки")
	_key(KEY_UP)
	_key(KEY_LEFT)
	_expect(_focused(actions[0].open), "Вверх и влево должны вернуть открытие первой строки")
	_mouse(list.get_global_rect().get_center(), MOUSE_BUTTON_WHEEL_DOWN)
	await _settle()
	_expect(list.scroll_vertical > 0, "Колесо должно сдвинуть список вниз")
	_key(KEY_PAGEDOWN)
	await _settle()
	_expect(_focused(actions[4].open), "PgDn должен переместить выбор на четыре строки")
	_key(KEY_HOME)
	await _settle()
	_expect(list.scroll_vertical == 0 and _focused(actions[0].open), "Home должен вернуть начало списка")
	_key(KEY_END)
	await _settle()
	_expect(list.scroll_vertical > 0 and _focused(actions.back().open) and _requests.is_empty(),
			"End должен показать последнюю запись без отправки команды")
	_visible_row(TOTAL - 1, last)
	await _capture("list.png")
	_click(actions.back().open, true)
	_key(KEY_ESCAPE)
	_click(_gate._demo)
	_expect(_requests == [{"op": "open", "key": last.key}] and actions.back().backup.disabled
			and actions[0].open.disabled and _gate._demo.disabled and _gate._import.disabled,
			"До ответа должен уйти только один запрос открытия по ключу последнего номера")
	_gate.show_error("Открытие отклонено")
	await _settle()
	_expect(_focused(actions.back().open) and _gate._notice.get_parsed_text() == "Открытие отклонено",
			"Отказ должен вернуть фокус последней кнопке открытия и показать причину")
	return true


func _missing_key() -> bool:
	var row := _row(0)
	row.key = ""
	_gate.present({"rows": [row]})
	await _settle()
	var actions: Dictionary = _gate._buttons[0]
	_click(actions.backup)
	_expect(actions.open.disabled and actions.backup.disabled and actions["export"].disabled
			and _requests.is_empty(), "Строка без ключа не должна разрешать даже проверку резерва")
	return true


func _preview(key: String) -> Dictionary:
	return {"key": key, "label": "[b]Копия[/b]", "detail": "Описание записи\n".repeat(20),
			"note": "Конец примечания"}


func _backup() -> bool:
	var broken := _row(1)
	broken.valid = false
	var rows := [_row(0), broken]
	_gate.present({"rows": rows})
	await _settle()
	_visible_row(1, broken)
	var actions: Dictionary = _gate._buttons[1]
	_click(actions.open)
	_expect(actions.open.disabled and actions["export"].disabled and not actions.backup.disabled
			and _requests.is_empty(), "У недоступной записи должен работать только резерв")
	_click(actions.backup)
	var request := {"op": "backup", "key": broken.key}
	_expect(_requests == [request] and actions.backup.disabled, "Резерв должен запросить ключ второй записи")
	_gate.show_error("Резерв недоступен")
	await _settle()
	_expect(_focused(actions.backup) and actions.open.disabled and _gate._notice.get_parsed_text() == "Резерв недоступен",
			"После отказа должен быть доступен повтор проверки резерва той же строки")
	if _failed:
		return false
	_key(KEY_ENTER)
	_expect(_requests == [request, request], "Повтор через Enter должен сохранить ключ резерва")
	_gate.present({"rows": rows, "preview": _preview("review-A")})
	await _settle()
	_expect(_focused(_gate._cancel) and _gate._demo.disabled and _gate._import.disabled,
			"Просмотр должен начинаться на отмене и блокировать действия списка")
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	_click(_gate._confirm)
	_expect(_requests == [request, request, {"op": "cancel_copy"}] and _gate._confirm.disabled,
			"Повторный Esc и щелчок до ответа должны оставить единственную отмену")
	# Нужная запись теперь не первая и не на прежнем месте.
	_gate.present({"rows": [_row(2), rows[0], broken]})
	await _settle()
	_visible_row(2, broken)
	_expect(_focused(_gate._buttons[2].backup) and _requests.size() == 3,
			"После отмены фокус должен следовать за ключом резерва при перестановке")
	if _failed:
		return false
	_key(KEY_ENTER)
	_expect(_requests == [request, request, {"op": "cancel_copy"}, request],
			"После перестановки Enter должен запросить резерв того же номера")
	return true


func _confirm() -> bool:
	var preview := _preview("review-B")
	var message := "Подробности проверки\n".repeat(12) + "Конец сообщения"
	_gate.present({"rows": [_row(0)], "preview": preview, "message": message})
	await _settle()
	_page(_gate._review)
	var details: RichTextLabel = _gate._details
	var notice: RichTextLabel = _gate._notice
	var text := details.get_parsed_text()
	_expect(preview.label in text and preview.detail in text and preview.note in text
			and notice.get_parsed_text() == message, "Просмотр должен сохранить полный текст без обработки разметки")
	await _capture("preview.png")
	_key(KEY_PAGEDOWN)
	await _settle()
	var offset := details.get_v_scroll_bar().value
	_expect(offset > 0 and notice.get_v_scroll_bar().value == 0, "PgDn должен прокрутить только просмотр")
	_key(KEY_PAGEDOWN, true)
	await _settle()
	_expect(notice.get_v_scroll_bar().value > 0 and details.get_v_scroll_bar().value == offset
			and _focused(_gate._cancel) and _requests.is_empty(), "Shift+PgDn должен прокрутить только сообщение")
	_click(_gate._confirm, true)
	_key(KEY_ESCAPE)
	var request := {"op": "confirm_copy", "key": preview.key}
	_expect(_requests == [request] and _gate._confirm.disabled and _gate._cancel.disabled,
			"Двойной щелчок должен подтвердить один раз по ключу просмотра и заблокировать отмену")
	_gate.show_error("Создание отклонено")
	await _settle()
	_expect(_focused(_gate._cancel) and details.get_parsed_text() == text and not _gate._confirm.disabled
			and notice.get_parsed_text() == "Создание отклонено", "Отказ должен сохранить просмотр с фокусом на отмене")
	_key(KEY_TAB)
	_expect(_focused(_gate._confirm), "Tab должен снова выбрать подтверждение")
	if _failed:
		return false
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	_expect(_requests == [request, request], "После ошибки два Enter должны дать ровно один повтор")
	return true


func _expired() -> bool:
	_gate.present({"preview": _preview("")})
	await _settle()
	_click(_gate._confirm)
	_expect(_gate._confirm.disabled and _requests.is_empty(), "Просмотр без ключа нельзя подтвердить")
	_key(KEY_ESCAPE)
	_expect(_requests == [{"op": "cancel_copy"}], "Esc должен позволять отменить устаревший просмотр")
	return true


func _new_folder(path: String) -> bool:
	if not path.is_absolute_path() or "://" in path or path.begins_with("//") or ".." in path.split("/"):
		return false
	if OS.get_name() != "Windows" and not path.begins_with("/"):
		return false
	if not path.get_file().begins_with("gl-team_gate-") or path.get_file() == "gl-team_gate-":
		return false
	var folder := DirAccess.open(path)
	if folder == null or folder.is_link(path) or folder.is_link(".gl-test"):
		return false
	folder.include_hidden = true
	return folder.get_files() == PackedStringArray([".gl-test"]) and folder.get_directories().is_empty()


func _capture(name: String) -> void:
	if _folder.is_empty() or _failed:
		return
	await create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	var path := _folder.path_join(name)
	var folder := DirAccess.open(_folder)
	_expect(image != null and image.get_size() == SIZE and folder != null and not folder.is_link(_folder)
			and folder.file_exists(".gl-test") and not folder.is_link(".gl-test") and not folder.is_link(name)
			and not folder.file_exists(name) and not folder.dir_exists(name) and image.save_png(path) == OK,
			"Не удалось сохранить новый снимок " + name)
