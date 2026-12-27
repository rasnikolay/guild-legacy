extends SceneTree

# Два запуска с одной новой папкой gl-studio-*, в которой есть только .gl-test.
# После -- передать абсолютный путь без ссылок, play или reopen и необязательный frames.
const STUDIO := "r02-studio-v4"
const CURRENT := "studio-current.bin"
const BACKUP := "studio-backup.bin"
const ARCHIVE := "studio-before-atlas.glstudio"
const DETACHED := "rescue-detached.bin"
const LOCK := "studio-write.lock"
const SELECTED := "studio-selected"
const COPY := "slot-1"
const CHECKPOINT := "rescue.sha256"

var _folder: String
var _studio: String
var _root_files := [".gl-test"]
var _frames := false
var _failed := false
var _deadline: int
var _game
var _menu
var _original: String
var _changed: String


func _initialize() -> void:
	_deadline = Time.get_ticks_msec() + 40000
	process_frame.connect(_watch)
	_run.call_deferred()


func _watch() -> void:
	_check(Time.get_ticks_msec() < _deadline, "Истёк лимит проверки восстановления")


func _check(condition: bool, clue: String) -> bool:
	if not condition and not _failed:
		_failed = true
		push_error(clue)
		quit(1)
	return not _failed


func _marked() -> bool:
	# Проверяем каждый компонент от корня до метки, включая ссылки на каталоги.
	var path := _folder
	var parts: Array[String] = []
	while path != path.get_base_dir():
		parts.push_front(path)
		path = path.get_base_dir()
	parts.append(_folder.path_join(".gl-test"))
	parts.append(_studio)
	for part in parts:
		var parent := DirAccess.open(part.get_base_dir())
		if parent == null or parent.is_link(part):
			return false
	return FileAccess.file_exists(_folder.path_join(".gl-test"))


func _only(path: String, files: Array, folders: Array = []) -> bool:
	var directory := DirAccess.open(path)
	if directory == null: return false
	directory.include_hidden = true
	if directory.list_dir_begin() != OK: return false
	var count := 0
	var entry := directory.get_next()
	while not entry.is_empty():
		var full := path.path_join(entry)
		if directory.is_link(full): return false
		if directory.current_is_dir():
			if entry not in folders: return false
		elif entry not in files or not FileAccess.file_exists(full):
			return false
		count += 1
		entry = directory.get_next()
	return count == files.size() + folders.size()


func _fresh() -> bool:
	return _check(_marked() and _only(_folder, _root_files)
			and DirAccess.make_dir_absolute(_studio) == OK and _only(_studio, []),
			"Для play нужна новая папка только с меткой .gl-test")


func _digest(name: String) -> String:
	return FileAccess.get_sha256(_studio.path_join(name))


func _detach() -> bool:
	# Только в play и после освобождения сцены и моста. В reopen ничего не переименовываем.
	if not _check(_marked() and _only(_folder, _root_files, [STUDIO])
			and _only(_studio, [CURRENT, BACKUP, LOCK, ARCHIVE]) and _digest(ARCHIVE) == _original
			and not DirAccess.open(_studio).is_link(_studio.path_join(DETACHED))
			and _digest(CURRENT) == _changed and _digest(BACKUP) == _original,
			"Перед проверкой изменилась тестовая запись"): return false
	if not _check(DirAccess.rename_absolute(_studio.path_join(CURRENT),
			_studio.path_join(DETACHED)) == OK, "Не удалось отложить основную запись"): return false
	if not _check(_marked() and _only(_folder, _root_files, [STUDIO])
			and not DirAccess.open(_folder).is_link(_folder.path_join(CHECKPOINT))
			and _only(_studio, [DETACHED, BACKUP, LOCK, ARCHIVE]) and _digest(ARCHIVE) == _original
			and _digest(DETACHED) == _changed and _digest(BACKUP) == _original,
			"Не подтверждена сохранность обоих файлов"): return false
	var file := FileAccess.open(_folder.path_join(CHECKPOINT), FileAccess.WRITE)
	if not _check(file != null, "Не удалось создать метку завершения play"): return false
	file.store_string(_original + _changed)
	file.close()
	_root_files.append(CHECKPOINT)
	return _source()


func _source(restored := false) -> bool:
	var files := [DETACHED, BACKUP, LOCK, ARCHIVE]
	if restored:
		files.append_array([SELECTED, "studio-selection.lock"])
	if not _check(_marked() and _only(_folder, _root_files, [STUDIO])
			and _only(_studio, files, [COPY] if restored else []),
			"Нужен изолированный результат play без посторонних записей и ссылок"): return false
	if _original.is_empty():
		_original = _digest(BACKUP)
		_changed = _digest(DETACHED)
	if not _check(_original.length() == 64 and _changed.length() == 64 and _original != _changed
			and FileAccess.get_file_as_string(_folder.path_join(CHECKPOINT)) == _original + _changed
			and _digest(BACKUP) == _original and _digest(DETACHED) == _changed
			and _digest(ARCHIVE) == _original,
			"Изменились резерв или отложенная запись"): return false
	if not restored: return true
	return _check(_only(_studio.path_join(COPY), [CURRENT, LOCK])
			and FileAccess.get_file_as_string(_studio.path_join(SELECTED)) == COPY
			and _digest(COPY.path_join(CURRENT)) == _original,
			"Не выбрана единственная отдельная копия исходного резерва")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check((args.size() == 2 or (args.size() == 3 and args[2] == "frames"))
			and args[1] in ["play", "reopen"], "Нужны папка, play или reopen и необязательный frames"):
		return
	_folder = args[0].replace("\\", "/")
	if not _check(_folder.is_absolute_path() and "://" not in _folder and "//" not in _folder
			and (OS.get_name() == "Windows" or _folder.begins_with("/"))
			and ".." not in _folder.split("/") and _folder == _folder.simplify_path()
			and _folder.get_file().begins_with("gl-studio-"),
			"Нужен прямой путь к временной папке gl-studio-*"): return
	_studio = _folder.path_join(STUDIO)
	_frames = args.size() == 3
	if args[1] == "play":
		if not _fresh() or not await _play(): return
		if not await _picture("gear"): return
		if not await _close() or not _detach(): return
		print("GL_RESCUE_PLAY_OK")
	else:
		_root_files.append(CHECKPOINT)
		if _marked() and "rescue-gear.png" in DirAccess.get_files_at(_folder):
			_root_files.append("rescue-gear.png")
		if not _source() or not await _reopen(): return
		if not await _close() or not _source(true): return
		print("GL_RESCUE_REOPEN_OK")
	quit(0)


func _start(expected: String) -> bool:
	var scene := load("res://studio/main.tscn") as PackedScene
	if not _check(scene != null, "Не загружена студия"): return false
	_game = scene.instantiate()
	_game.studio_root = _studio
	_game.muted = true
	_menu = _game.get_node("Saves")
	root.add_child(_game)
	return await _page("init", expected)


func _close() -> bool:
	_game.queue_free()
	await process_frame
	await process_frame
	return _check(not is_instance_valid(_game), "Студия не закрылась")


func _page(operation: String, expected: String) -> bool:
	if not _check(_game.pending == operation, "Не отправлена команда " + operation): return false
	while not _game.pending.is_empty() or _game.get_node("Shade").visible:
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		await process_frame
		if _failed: return false
	await process_frame
	return _check(_game.page == expected and _game.last_error.is_empty(),
			"Не открыт экран " + expected + " после команды " + operation)


func _go(button: Button, operation: String, expected: String) -> bool:
	if not _check(_marked() and button != null and button.is_visible_in_tree() and not button.disabled,
			"Недоступна команда " + operation): return false
	var point := button.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = point
	root.push_input(move, true)
	for state in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = state
		root.push_input(event, true)
	return await _page(operation, expected)


func _picture(name: String) -> bool:
	if not _frames: return true
	await RenderingServer.frame_post_draw
	var path := _folder.path_join("rescue-" + name + ".png")
	if not _check(_marked() and not DirAccess.open(_folder).is_link(path)
			and not FileAccess.file_exists(path) and not DirAccess.dir_exists_absolute(path),
			"Нужен свободный путь для кадра"): return false
	var image := root.get_texture().get_image()
	if not _check(image != null and image.save_png(path) == OK, "Кадр не записан"): return false
	_root_files.append(path.get_file())
	return true


func _demo() -> bool:
	return _check(_game.snapshot.guild == "Маяк" and _game.snapshot.founder == "Рен"
			and _game.snapshot.revision == "2" and _game.snapshot.attack == "5",
			"Ожидалось исходное состояние демонстрации")


func _play() -> bool:
	if not await _start("home") or not _demo(): return false
	if not _check(_only(_studio, [CURRENT, LOCK]), "В демонстрации есть прежние данные"): return false
	_original = _digest(CURRENT)
	if not await _go(_game.get_node("Home")._buttons.gear, "gear", "gear"): return false
	var gear = _game.get_node("Gear")
	if not await _go(gear._equip, "equip", "gear"): return false
	if not _check(_game.snapshot.revision == "3" and _game.snapshot.attack == "3"
			and _only(_studio, [CURRENT, BACKUP, LOCK, ARCHIVE]) and _digest(ARCHIVE) == _original,
			"Смена оружия не создала резерв и совместимую копию"): return false
	_changed = _digest(CURRENT)
	return _check(_original.length() == 64 and _changed.length() == 64
			and _changed != _original and _digest(BACKUP) == _original,
			"Резерв не совпал с записью до смены оружия")


func _unavailable() -> bool:
	return _source() and _check(_game.snapshot.is_empty() and _menu._data.size() == 1
			and _menu._index == 0 and not _menu._data[0].valid and not _menu._data[0].current
			and _menu._preview.is_empty() and not _menu._confirm.visible
			and _menu._open.disabled and _menu._export.disabled and not _menu._backup.disabled
			and _menu._details.get_parsed_text().contains("Проверьте резерв"),
			"Для недоступной записи ожидался выбор резерва без открытия и экспорта")


func _preview() -> bool:
	if not await _go(_menu._backup, "backup", "saves"): return false
	var details: String = _menu._details.get_parsed_text()
	return _source() and _check(_game.snapshot.is_empty() and _menu._index == 0
			and _menu._confirm.visible and not _menu._confirm.disabled
			and _menu._title.text == "Копия из резерва" and details.contains("Маяк")
			and details.contains("Рен") and details.contains("Запись №2")
			and details.contains("отдельная кампания"), "Не показана отдельная копия резерва")


func _reopen() -> bool:
	if not await _start("saves") or not _unavailable(): return false
	if not _check(_menu._notice.get_parsed_text().contains("резерв"),
			"Нет объяснения при запуске с недоступной записью"): return false
	if not await _picture("menu") or not await _preview(): return false
	if not await _picture("preview"): return false
	if not await _go(_menu._back, "cancel_copy", "saves") or not _unavailable(): return false
	if not await _preview() or not await _go(_menu._confirm, "confirm_copy", "home"): return false
	if not _demo() or not _source(true): return false
	# Новый мост читает выбор с диска, без состояния от подтверждения.
	if not await _close() or not _source(true) or not await _start("home"): return false
	if not _demo() or not await _go(_game.get_node("Home")._buttons.saves, "saves", "saves"):
		return false
	if not _check(_menu._data.size() == 2 and _menu._index == 1
			and not _menu._data[0].valid and not _menu._data[0].current
			and _menu._data[1].valid and _menu._data[1].current and _menu._data[1].label == "Маяк"
			and _menu._data[1].number != _menu._data[0].number and not _menu._open.disabled,
			"После повторного входа не выбрана восстановленная кампания"): return false
	return await _picture("selected")
