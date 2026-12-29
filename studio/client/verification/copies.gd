extends SceneTree

# После -- передать одну и ту же папку gl-studio-* с .gl-test и old.glsave
# (equipped-v3.json) сначала с play, затем с reopen. Для PNG добавить frames.
const GUILD := "Берег"
const FOUNDER := "Ива"
const STUDIO := "r02-studio-v4"
const SOURCE := "old.glsave"
const TARGET := "new.glstudio"

var _game
var _menu
var _dialog: FileDialog
var _folder: String
var _frames := false
var _deadline: int
var _remaining := 6000
var _failed := false


func _initialize() -> void:
	_deadline = Time.get_ticks_msec() + 40000
	process_frame.connect(_watch)
	_run.call_deferred()


func _watch() -> void:
	_remaining -= 1
	_check(Time.get_ticks_msec() < _deadline and _remaining > 0, "Истёк лимит проверки переноса")


func _check(condition: bool, clue: String) -> bool:
	if not condition and not _failed:
		_failed = true
		push_error(clue)
		quit(1)
	return not _failed


func _marked() -> bool:
	if not _folder.is_absolute_path() or "://" in _folder:
		return false
	if OS.get_name() != "Windows" and not _folder.begins_with("/"):
		return false
	if not _folder.get_file().begins_with("gl-studio-"):
		return false
	var directory := DirAccess.open(_folder)
	if directory == null or directory.is_link(_folder):
		return false
	for name in [".gl-test", STUDIO, SOURCE, TARGET]:
		if directory.is_link(name):
			return false
	return directory.file_exists(".gl-test") and directory.file_exists(SOURCE)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check((args.size() == 2 or (args.size() == 3 and args[2] == "frames"))
			and args[1] in ["play", "reopen"], "Нужны папка, play или reopen и необязательный frames"):
		return
	_folder = args[0].replace("\\", "/")
	if not _check(".." not in _folder.split("/") and not _folder.begins_with("//"),
			"Нужен прямой путь к тестовой папке"): return
	_folder = _folder.simplify_path()
	_frames = args.size() == 3
	if not _check(_marked(), "Нужна тестовая папка gl-studio-* с .gl-test и old.glsave"):
		return
	var reopen := args[1] == "reopen"
	var studio := _folder.path_join(STUDIO)
	if not _check(DirAccess.dir_exists_absolute(studio) == reopen
			and FileAccess.file_exists(_folder.path_join(TARGET)) == reopen,
			"Для play нужна новая папка, для reopen — результат play"):
		return
	var original := FileAccess.get_sha256(_folder.path_join(SOURCE))
	if not _check(not original.is_empty(), "Исходный файл не прочитан"):
		return
	var scene := load("res://studio/main.tscn") as PackedScene
	if not _check(scene != null, "Не загружена сцена студии"): return
	_game = scene.instantiate()
	_game.studio_root = studio
	_game.muted = true
	_menu = _game.get_node("Saves")
	_dialog = _menu.get_node("File")
	_dialog.use_native_dialog = false
	root.add_child(_game)
	_dialog.current_dir = _folder
	if not await _page("init", "home"): return
	if reopen:
		if not await _reopen(): return
	else:
		if not await _play(): return
	_game.queue_free()
	await process_frame
	await process_frame
	if not _check(_marked() and FileAccess.get_sha256(_folder.path_join(SOURCE)) == original,
			"Исходное сохранение изменилось"): return
	print("GL_COPIES_REOPEN_OK" if reopen else "GL_COPIES_PLAY_OK")
	quit(0)


func _page(operation: String, expected: String, occupied := false) -> bool:
	if not _check(_game.pending == operation, "Не отправлена команда " + operation): return false
	while not _game.pending.is_empty() or _game.get_node("Shade").visible:
		OS.delay_msec(2)
		await process_frame
		if _failed: return false
	await process_frame
	if not _check(_game.page == expected, "Не открыт экран " + expected): return false
	if occupied:
		return _check(_game.last_error.contains("имя уже занято")
				and _menu._notice.get_parsed_text() == _game.last_error,
				"Нет сообщения об отказе перезаписать файл")
	return _check(_game.last_error.is_empty(), "Ошибка команды " + operation)


func _press(button: Button) -> bool:
	if not _check(_marked(), "Нет метки тестовой папки"): return false
	if not _check(button != null and button.is_visible_in_tree() and not button.disabled,
			"Недоступна кнопка меню"): return false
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
	return true


func _picture(name: String) -> bool:
	if not _frames: return true
	await process_frame
	await RenderingServer.frame_post_draw
	var target := _folder.path_join(name + ".png")
	if not _check(_marked() and not FileAccess.file_exists(target) and not DirAccess.open(_folder).is_link(target)
			and not _dialog.visible and _game.page == "saves", "Нельзя записать кадр меню"):
		return false
	var image := root.get_texture().get_image()
	return _check(image != null and image.save_png(target) == OK, "Не записан кадр " + name)


func _choose(name: String, saving := false, occupied := false) -> bool:
	if not _check(not _dialog.use_native_dialog and not _dialog.visible, "Нельзя начать выбор файла"): return false
	if not _press(_menu._export if saving else _menu._import): return false
	await process_frame
	var mode := FileDialog.FILE_MODE_SAVE_FILE if saving else FileDialog.FILE_MODE_OPEN_FILE
	if not _check(_marked() and _dialog.visible and _dialog.file_mode == mode,
			"Не открылось окно выбора файла"): return false
	_dialog.file_selected.emit(_folder.path_join(name))
	_dialog.hide()
	return await _page("export" if saving else "preview", "saves", occupied)


func _catalogue(labels: Array, current: int) -> bool:
	if not _press(_game.get_node("Home")._buttons.saves): return false
	if not await _page("saves", "saves"): return false
	if not _check(_menu._data.size() == labels.size() and _menu._index == current
			and _menu._preview.is_empty(), "Неверное число кампаний или выбор"): return false
	# У демонстрации и перенесённой копии одинаковые имена. Список упорядочен по номерам.
	var numbers := []
	for i in labels.size():
		var row: Dictionary = _menu._data[i]
		if not _check(row.valid and row.label == labels[i] and row.current == (i == current)
				and not row.number.is_empty() and row.number not in numbers,
				"Неверная запись в списке кампаний"): return false
		numbers.append(row.number)
	return true


func _created() -> bool:
	return _check(_game.snapshot.guild == GUILD and _game.snapshot.founder == FOUNDER
			and _game.snapshot.revision == "1", "Не открыта созданная кампания")


func _preview(name: String, version: String) -> bool:
	if not await _choose(name): return false
	var text: String = _menu._details.get_parsed_text()
	return _check(_menu._confirm.visible and not _menu._confirm.disabled
			and text.contains("Маяк") and text.contains("Рен") and text.contains(version)
			and _game.snapshot.guild == GUILD, "Неверный предпросмотр или смена кампании до согласия")


func _play() -> bool:
	var demo: Dictionary = _game.snapshot.duplicate(true)
	if not _check(demo.guild == "Маяк" and demo.revision == "2" and demo.attack == "5",
			"Студия не открыла демонстрацию"): return false
	if not await _catalogue(["Маяк"], 0): return false
	if not _press(_menu._new): return false
	await process_frame
	if not _check(_menu._form.is_visible_in_tree(), "Не открыта форма новой кампании"): return false
	_menu._guild.text = GUILD
	_menu._founder.text = FOUNDER
	if not await _picture("copies-form"): return false
	if not _press(_menu._create) or not await _page("create", "home"): return false
	if not _created() or not await _catalogue(["Маяк", GUILD], 1): return false

	if not await _preview(SOURCE, "Формат 3"): return false
	if not await _picture("copies-preview"): return false
	if not _press(_menu._back) or not await _page("cancel_copy", "saves"): return false
	if not _check(_menu._preview.is_empty() and not _menu._confirm.visible
			and _menu._index == 1, "Просмотр не отменён"): return false
	# Перечитываем список с диска, чтобы заметить лишнюю запись после отмены.
	if not _press(_menu._back) or not await _page("home", "home"): return false
	if not _created() or not await _catalogue(["Маяк", GUILD], 1): return false
	if not await _preview(SOURCE, "Формат 3"): return false
	if not _press(_menu._confirm) or not await _page("confirm_copy", "home"): return false
	if not _check(_game.snapshot == demo, "Данные перенесённой копии изменились"): return false
	if not await _catalogue(["Маяк", GUILD, "Маяк"], 2): return false

	if not await _choose(TARGET, true): return false
	var path := _folder.path_join(TARGET)
	var exported := FileAccess.get_sha256(path)
	if not _check(FileAccess.file_exists(path) and not exported.is_empty()
			and _menu._notice.get_parsed_text().contains(".glstudio"),
			"Экспорт не подтверждён"): return false
	if not await _picture("copies-export"): return false
	# Выбираем другую строку без открытия, чтобы замена файла отличалась по содержимому.
	if not _press(_menu._buttons[1]): return false
	if not _check(_menu._index == 1 and _menu._details.get_parsed_text().contains(GUILD)
			and _game.snapshot == demo, "Выбор строки не соответствует кампании"): return false
	if not await _choose(TARGET, true, true): return false
	if not _check(FileAccess.get_sha256(path) == exported, "Экспорт заменил файл"): return false
	if not await _picture("copies-occupied"): return false
	if not _press(_menu._open) or not await _page("open", "home"): return false
	return _created()


func _reopen() -> bool:
	if not _created() or not await _catalogue(["Маяк", GUILD, "Маяк"], 1): return false
	# Проверяем экспорт тем же читателем, которым игрок переносит кампанию.
	if not await _preview(TARGET, "R02"): return false
	if not _press(_menu._back) or not await _page("cancel_copy", "saves"): return false
	return _created()
