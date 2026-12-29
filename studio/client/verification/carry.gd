extends SceneTree

# Два запуска с одной папкой gl-studio-* (.gl-test и old.glsave из adapter/tests/fixtures/v2.json).
# После -- передать путь, play или reopen и необязательный frames для PNG.
const STUDIO := "r02-studio-v4"
const SOURCE := "old.glsave"
const CHECKPOINT := "carry.sha256"
const OLD_ID := "18446744073709551615"
const NEW_ID := "18446744073709551616"
const ORIGINAL := "9223372036854775807"

# После первого удара меняем темп. Сохранение скорости занимает ревизию
# между входами в первый и второй залы.
const ROOMS := ["9223372036854775808", "9223372036854775810", "9223372036854775811"]
const WON := "9223372036854775812"
const PINNED := "9223372036854775813"
const EQUIPPED := "9223372036854775814"
const RETURNED := "9223372036854775815"

var _folder: String
var _frames := false
var _remaining := 16000
var _failed := false
var _game
var _home
var _menu
var _dialog: FileDialog
var _gear
var _number: String


func _initialize() -> void:
	# Без фиксированной частоты пустые кадры не должны исчерпать лимит до шага физики.
	if Engine.max_fps == 0 or Engine.max_fps > 240:
		Engine.max_fps = 240
	process_frame.connect(_watch)
	_run.call_deferred()


func _watch() -> void:
	_remaining -= 1
	if not _check(_remaining > 0, "Истёк лимит кадров проверки"): return
	if is_instance_valid(_game):
		_check(_game.last_error.is_empty() and _game.page != "blocked",
				"Ошибка игры на экране " + _game.page)


func _check(condition: bool, clue: String) -> bool:
	if not condition and not _failed:
		_failed = true
		push_error(clue)
		quit(1)
	return not _failed


func _marked() -> bool:
	if not _folder.is_absolute_path() or "://" in _folder or _folder.begins_with("//"):
		return false
	if OS.get_name() != "Windows" and not _folder.begins_with("/"):
		return false
	if not _folder.get_file().begins_with("gl-studio-"):
		return false
	var directory := DirAccess.open(_folder)
	if directory == null or directory.is_link(_folder):
		return false
	for name in [".gl-test", STUDIO, SOURCE, CHECKPOINT]:
		if directory.is_link(_folder.path_join(name)):
			return false
	return directory.file_exists(".gl-test") and directory.file_exists(SOURCE)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check((args.size() == 2 or (args.size() == 3 and args[2] == "frames"))
			and args[1] in ["play", "reopen"], "Нужны папка, play или reopen и необязательный frames"):
		return
	var path := args[0].replace("\\", "/")
	if not _check(".." not in path.split("/") and not path.begins_with("//") and "://" not in path,
			"Нужен прямой путь к тестовой папке"): return
	_folder = path.simplify_path()
	_frames = args.size() == 3
	if not _check(_marked(), "Нужна папка gl-studio-* с .gl-test и old.glsave"): return
	var reopen := args[1] == "reopen"
	var studio := _folder.path_join(STUDIO)
	var checkpoint := _folder.path_join(CHECKPOINT)
	if not _check(DirAccess.dir_exists_absolute(studio) == reopen and (reopen or not FileAccess.file_exists(studio))
			and FileAccess.file_exists(checkpoint) == reopen and not DirAccess.dir_exists_absolute(checkpoint),
			"Для play нужна новая папка, для reopen — результат play"): return
	var original := FileAccess.get_sha256(_folder.path_join(SOURCE))
	if not _check(not original.is_empty(), "Исходная копия не прочитана"): return
	var scene := load("res://studio/main.tscn") as PackedScene
	if not _check(scene != null, "Не загружена сцена студии"): return
	_game = scene.instantiate()
	_game.studio_root = studio
	_game.muted = true
	_home = _game.get_node("Home")
	_menu = _game.get_node("Saves")
	_dialog = _menu.get_node("File")
	_dialog.use_native_dialog = false
	_gear = _game.get_node("Gear")
	root.add_child(_game)
	_dialog.current_dir = _folder
	if not await _page("init", "home"): return
	if not reopen and not await _play(): return
	if not await _final_state(reopen): return
	# Ключи команд действуют только на текущем экране.
	var cards: Array = [_gear._worn()] + _gear._items()
	cards = cards.duplicate(true)
	for card in cards:
		card.erase("key")
	var digest := JSON.stringify([original, _number, _game.snapshot, cards]).sha256_text()
	_game.queue_free()
	await process_frame
	await process_frame
	if not _check(_marked() and FileAccess.get_sha256(_folder.path_join(SOURCE)) == original,
			"Изменилась исходная копия"): return
	if not reopen:
		if not _check(not FileAccess.file_exists(checkpoint), "Контрольная сумма уже записана"): return
		var file := FileAccess.open(checkpoint, FileAccess.WRITE)
		if not _check(file != null, "Не создан файл контрольной суммы"): return
		file.store_string(digest)
		var written := file.get_error() == OK
		file.close()
		if not _check(written, "Ошибка записи контрольной суммы"): return
	if not _check(FileAccess.get_file_as_string(checkpoint) == digest,
			"Состояние не совпало с результатом play"): return
	print("GL_CARRY_REOPEN_OK" if reopen else "GL_CARRY_PLAY_OK")
	quit(0)


func _wait_frame() -> void:
	if not _game.pending.is_empty():
		OS.delay_msec(2)
	await process_frame


func _page(operation: String, expected: String) -> bool:
	if not _check(_game.pending == operation, "Не отправлена команда " + operation): return false
	while not _game.pending.is_empty() or _game.get_node("Shade").visible:
		await _wait_frame()
		if _failed: return false
	await process_frame
	return _check(_game.page == expected and _game.last_error.is_empty(), "Не открыт экран " + expected)


func _tap(key: Key) -> void:
	for state in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = state
		root.push_input(event, true)


func _press(button: Button) -> bool:
	if not _check(_marked(), "Нет метки тестовой папки"): return false
	if not _check(button != null and button.is_visible_in_tree() and not button.disabled,
			"Недоступна кнопка на экране " + _game.page): return false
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


func _go(button: Button, operation: String, expected: String) -> bool:
	if not _press(button): return false
	return await _page(operation, expected)


func _picture(name: String) -> bool:
	if not _frames: return true
	if not _check(DisplayServer.get_name() != "headless", "Для frames нужно окно игры"): return false
	await process_frame
	await RenderingServer.frame_post_draw
	var target := _folder.path_join("carry-" + name + ".png")
	if not _check(_marked() and not _dialog.visible and not DirAccess.open(_folder).is_link(target)
			and not FileAccess.file_exists(target), "Нельзя записать кадр " + name): return false
	var image := root.get_texture().get_image()
	return _check(image != null and image.save_png(target) == OK, "Не записан кадр " + name)


func _catalogue() -> bool:
	if not await _go(_home._buttons.saves, "saves", "saves"): return false
	var rows: Array = _menu._data
	if not _check(rows.size() == 2 and _menu._index == 1 and rows[0].valid and rows[1].valid
			and not rows[0].current and rows[1].current and rows[0].number != rows[1].number
			and not rows[1].number.is_empty() and rows[1].label == _game.snapshot.guild
			and rows[1].detail.ends_with("№" + _game.snapshot.revision), "Не выбрана отдельная копия"): return false
	if _number.is_empty():
		_number = rows[1].number
	if not _check(_number == rows[1].number, "Сменилась текущая запись"): return false
	return await _go(_menu._back, "home", "home")


func _import_copy() -> bool:
	var initial_revision: String = _game.snapshot.revision
	if not await _go(_home._buttons.saves, "saves", "saves"): return false
	if not _check(_menu._data.size() == 1 and _menu._data[0].current
			and not _dialog.use_native_dialog and not _dialog.visible, "Неверное начало переноса"): return false
	var catalogue: Dictionary = _game.snapshot.duplicate(true)
	if not _check(catalogue.revision == initial_revision, "Переход в каталог изменил запись"): return false
	if not _press(_menu._import): return false
	await process_frame
	if not _check(_marked() and _dialog.visible and _dialog.file_mode == FileDialog.FILE_MODE_OPEN_FILE,
			"Не открылось окно выбора файла"): return false
	_dialog.file_selected.emit(_folder.path_join(SOURCE))
	_dialog.hide()
	if not await _page("preview", "saves"): return false
	var preview: String = _menu._details.get_parsed_text()
	if not _check(preview.contains("Формат 2") and preview.contains("№" + ORIGINAL)
			and _game.snapshot == catalogue, "Неверный предпросмотр исходной копии"): return false
	if not await _picture("preview"): return false
	if not await _go(_menu._confirm, "confirm_copy", "home"): return false
	var state: Dictionary = _game.snapshot
	if not _check(state.revision == ORIGINAL and state.wins == "0" and state.room == 0
			and state.attack == "9" and _home._values[0].text == "9",
			"Не восстановлена исходная запись"): return false
	if not await _catalogue(): return false
	if not await _go(_home._buttons.gear, "gear", "gear"): return false
	if not _check(_gear._data.size() == 16 and _original_worn() and _gear._items().size() == 8,
			"Не восстановлено исходное снаряжение"): return false
	return await _go(_gear._back, "home", "home")


func _original_worn() -> bool:
	var item: Dictionary = _gear._worn(0)
	return item.get("id") == OLD_ID and item.rank == "+0" and item.stat == "Атака +9" and not item.pinned


func _win() -> bool:
	if not await _go(_home._buttons.begin, "map", "map"): return false
	if not await _go(_game.get_node("Map")._depart, "depart", "fight"): return false
	var fight = _game.get_node("Fight")
	var hit := false
	for i in ROOMS.size():
		if not _check(_game.page == "fight" and _game.snapshot.room == i + 1
				and _game.snapshot.revision == ROOMS[i],
				"Неверная запись при входе в зал " + str(i + 1)): return false
		while _game.page == "fight" and _game.snapshot.room == i + 1:
			if i == 0 and not hit:
				# Первый усиленный удар на новом маршруте направлен во вторую цель.
				var hurt: Array = fight._view.targets.filter(func(t): return t.hp < t.max_hp)
				if not hurt.is_empty():
					if not _check(hurt.size() == 1 and hurt[0].id == 2 and hurt[0].max_hp - hurt[0].hp == 18, "Изменился урон первого автоудара"): return false
					hit = true
					_tap(KEY_4)
			await _wait_frame()
			if _failed: return false
	while _game.page == "fight" and _game.snapshot.room == 0:
		await _wait_frame()
		if _failed: return false
	var receipt = _game.get_node("Receipt")
	if not _check(hit and _game.page == "receipt"
			and receipt.get_node("%Outcome").text == "Победа" and _game.snapshot.wins == "1"
			and _game.snapshot.revision == WON, "Не подтверждена победа или её запись"): return false
	await process_frame
	if not await _go(receipt._gear, "gear", "gear"): return false
	return _press(_gear._review._full)


func _select_blade(id: String) -> bool:
	# Фильтр и порядок выдачи различаются. Сверяем номер и тип вещи,
	# а выбор делаем щелчком по её видимой ячейке.
	for row in _gear._rows:
		if row.is_visible_in_tree() and row._item.get("id") == id and int(row._item.get("slot",-1)) == 0:
			return _press(row)
	return _check(false,"Клинок с указанным номером не найден в сумке")


func _play() -> bool:
	if not await _import_copy(): return false
	if not await _win(): return false
	if not _check(_gear._data.size() == 16 and _original_worn() and _gear._items(0).size() == 9 and _gear._stock
			and _gear._chosen().id == NEW_ID and not _gear._chosen().pinned,
			"После победы не выбрана новая вещь"): return false
	if not _press(_gear._slots[0]): return false
	if not _check(not _gear._stock and _gear._chosen().id == OLD_ID, "Не выбран исходный предмет"): return false
	if not _select_blade(NEW_ID): return false
	if not _check(_gear._stock and _gear._chosen().id == NEW_ID, "Выбрана другая вещь"): return false
	if not await _go(_gear._pin, "pin", "gear"): return false
	if not _check(_game.snapshot.revision == PINNED and _gear._chosen().id == NEW_ID
			and _gear._chosen().pinned, "Не подтверждено закрепление"): return false
	if not await _go(_gear._equip, "equip", "gear"): return false
	if not _check(_game.snapshot.revision == EQUIPPED and _gear._worn().id == NEW_ID
			and _gear._worn().pinned and _game.snapshot.attack == "8",
			"Не подтверждена замена"): return false
	if not _select_blade(OLD_ID): return false
	if not _check(_gear._stock and _gear._chosen().id == OLD_ID,
			"Исходная вещь не выбрана на складе"): return false
	if not await _picture("swap"): return false
	if not await _go(_gear._equip, "equip", "gear"): return false
	if not _check(_original_worn() and _game.snapshot.revision == RETURNED,
			"Не подтверждён возврат исходной вещи"): return false
	if not await _go(_gear._back, "home", "receipt"): return false
	return await _go(_game.get_node("Receipt")._back, "home", "home")


func _final_state(reopen: bool) -> bool:
	var state: Dictionary = _game.snapshot
	if not _check(state.revision == RETURNED and state.wins == "1" and state.room == 0
			and state.attack == "9" and _home._values[0].text == "9",
			"Неверные итоговые показатели"): return false
	if not await _catalogue(): return false
	if not await _go(_home._buttons.gear, "gear", "gear"): return false
	if not _select_blade(NEW_ID): return false
	if not _check(_gear._data.size() == 16 and _original_worn() and _gear._items(0).size() == 9 and _gear._stock
			and _gear._chosen().id == NEW_ID and _gear._chosen().pinned,
			"Не сохранены обе вещи и закрепление"): return false
	return await _picture("reopen" if reopen else "play")
