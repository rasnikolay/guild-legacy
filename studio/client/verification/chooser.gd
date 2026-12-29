extends SceneTree

var _sent: Array[Dictionary] = []
var _capture := ""

func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, clue: String) -> bool:
	if not condition:
		push_error(clue)
		quit(1)
	return condition


func _canonical(path: String) -> String:
	var clean := path.simplify_path()
	# macOS возвращает /var или /tmp для временного HOME в /private.
	if OS.has_feature("macos") and (clean.begins_with("/var/") or clean.begins_with("/tmp/")):
		return "/private" + clean
	return clean


func _picture(tag: String) -> void:
	if _capture.is_empty(): return
	await process_frame
	await RenderingServer.frame_post_draw
	var path := _capture.path_join(tag+".png")
	if _check(not FileAccess.file_exists(path), "Кадр уже есть"):
		_check(root.get_texture().get_image().save_png(path) == OK, "Ошибка записи кадра")


func _run() -> void:
	var home := OS.get_environment("HOME").replace("\\","/").simplify_path()
	if not _check(home.is_absolute_path() and home.get_file().begins_with("gl-chooser-")
			and FileAccess.file_exists(home.path_join(".gl-test")), "Нужен изолированный каталог проверки диалога"): return
	var initial := _canonical(home.path_join("Documents"))
	if not _check(_canonical(OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)) == initial
			and DirAccess.dir_exists_absolute(initial), "Папка документов вне проверки"): return
	if DisplayServer.get_name() != "headless":
		_capture = home
	var saves = load("res://r02/saves/saves.tscn").instantiate()
	var picker: FileDialog = saves.get_node("File")
	picker.use_native_dialog = false
	root.add_child(saves)
	saves.requested.connect(func(command): _sent.append(command))
	saves.present({"rows":[{"key":"sample","valid":true,"current":true,"label":"Проверка",
		"detail":"Только для проверки выбора файла","number":"Запись 1"}],"message":"","preview":{}})
	await process_frame
	saves._import.pressed.emit()
	await process_frame
	await process_frame
	if not _check(picker.visible and _canonical(picker.current_dir) == initial
			and picker.display_mode == FileDialog.DISPLAY_LIST, "Не виден список из документов"): return
	if not _check(picker.tr("Path:")=="Папка" and picker.get_cancel_button().tr("Cancel")=="Отмена"
			and picker.get_ok_button().tr("Open")=="Выбрать" and saves.tr("Open")=="Open",
			"Перевод должен работать только в окне выбора"): return
	await _picture("open")
	picker.current_dir = initial.path_join("Перенос")
	picker.get_cancel_button().pressed.emit()
	await process_frame
	if not _check(_sent.is_empty() and not picker.visible and saves._import.has_focus(),
			"Отмена должна вернуть фокус без чтения копии"): return
	saves._export.pressed.emit()
	await process_frame
	await process_frame
	if not _check(picker.visible and picker.current_file == "guild.glstudio"
			and _canonical(picker.current_dir) == initial.path_join("Перенос")
			and picker.get_ok_button().tr("Save") == "Сохранить",
			"Сменился каталог или пропало имя файла при экспорте"): return
	await _picture("save")
	picker.get_cancel_button().pressed.emit()
	await process_frame
	if not _check(_sent.is_empty() and not picker.visible and saves._export.has_focus(),
			"Отмена не должна создавать файл"): return
	print("GL_CHOOSER_CHECK_OK")
	quit(0)
