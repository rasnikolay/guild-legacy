extends SceneTree

# Два запуска с одной папкой gl-studio-* (.gl-test и old.glsave из equipped-v3.json).
# После -- передать путь, play или reopen и необязательный frames для PNG
# либо upgrade для прогона на двух разных сборках без сравнения оформления.
const STUDIO := "r02-studio-v4"
const SOURCE := "old.glsave"
const CHECKPOINT := "return.sha256"

var _folder: String
var _frames := false
var _remaining := 16000
var _failed := false
var _game
var _home
var _menu
var _dialog: FileDialog
var _gear
var _forge
var _requests: Array[String] = []
var _number: String


func _initialize() -> void:
	# Без фиксированной частоты пустые кадры не должны исчерпать лимит до шага физики.
	if Engine.max_fps == 0 or Engine.max_fps > 240:
		Engine.max_fps = 240
	process_frame.connect(_watch)
	_run.call_deferred()


func _watch() -> void:
	_remaining -= 1
	_check(_remaining > 0, "Истёк лимит кадров проверки")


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
	if not _check((args.size() == 2 or (args.size() == 3 and args[2] in ["frames", "upgrade"]))
			and args[1] in ["play", "reopen"], "Нужны папка, play или reopen и необязательный режим"):
		return
	var path := args[0].replace("\\", "/")
	if not _check(".." not in path.split("/") and not path.begins_with("//") and "://" not in path,
			"Нужен прямой путь к тестовой папке"): return
	_folder = path.simplify_path()
	_frames = args.size() == 3 and args[2] == "frames"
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
	_forge = _game.get_node("Forge")
	_forge.confirm_requested.connect(func(token: String): _requests.append(token))
	root.add_child(_game)
	_dialog.current_dir = _folder
	if not await _page("init", "home"): return
	if not reopen and not await _play(): return
	if not await _final_state(reopen): return
	var digest := _digest(original, args.size() == 3 and args[2] == "upgrade")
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
		file.close()
	if not _check(FileAccess.get_file_as_string(checkpoint) == digest,
			"Состояние не совпало с результатом play"): return
	print("GL_RETURN_BLADE_REOPEN_OK" if reopen else "GL_RETURN_BLADE_PLAY_OK")
	quit(0)


func _page(operation: String, expected: String, stale := false) -> bool:
	if not _check(_game.pending == operation, "Не отправлена команда " + operation): return false
	while not _game.pending.is_empty() or _game.get_node("Shade").visible:
		if not _game.pending.is_empty():
			OS.delay_msec(1)
		await process_frame
		if _failed: return false
	await process_frame
	if not _check(_game.page == expected, "Не открыт экран " + expected): return false
	if stale:
		return _check(_game.last_error.begins_with("Экран изменился")
				and _forge._message.text == _game.last_error, "Повтор не отклонён как устаревший")
	return _check(_game.last_error.is_empty(), "Ошибка команды " + operation)


func _click(button: Button) -> void:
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


func _press(button: Button) -> bool:
	if not _check(_marked(), "Нет метки тестовой папки"): return false
	if not _check(button != null and button.is_visible_in_tree() and not button.disabled,
			"Недоступна кнопка на экране " + _game.page): return false
	_click(button)
	return true


func _go(button: Button, operation: String, expected: String) -> bool:
	if not _press(button): return false
	return await _page(operation, expected)


func _picture(name: String) -> bool:
	if not _frames: return true
	await process_frame
	await RenderingServer.frame_post_draw
	var target := _folder.path_join("return-" + name + ".png")
	if not _check(_marked() and not _dialog.visible and not DirAccess.open(_folder).is_link(target)
			and not FileAccess.file_exists(target), "Нельзя записать кадр " + name): return false
	var image := root.get_texture().get_image()
	return _check(image != null and image.save_png(target) == OK, "Не записан кадр " + name)


func _catalogue() -> bool:
	if not await _go(_home._buttons.saves, "saves", "saves"): return false
	# Обе записи созданы из одного примера. Название и начальные параметры совпадают.
	var rows: Array = _menu._data
	if not _check(rows.size() == 2 and _menu._index == 1 and rows[0].valid and rows[1].valid
			and not rows[0].current and rows[1].current and rows[0].number != rows[1].number
			and not rows[1].number.is_empty(), "Не выбрана отдельная копия"): return false
	if _number.is_empty():
		_number = rows[1].number
	if not _check(_number == rows[1].number, "Сменилась текущая запись"): return false
	return await _go(_menu._back, "home", "home")


func _import_copy() -> bool:
	var demo: Dictionary = _game.snapshot.duplicate(true)
	if not await _go(_home._buttons.saves, "saves", "saves"): return false
	if not _check(_menu._data.size() == 1 and _menu._data[0].current
			and not _dialog.use_native_dialog and not _dialog.visible, "Неверное начало переноса"): return false
	var catalogue: Dictionary = _game.snapshot.duplicate(true)
	if not _press(_menu._import): return false
	await process_frame
	if not _check(_marked() and _dialog.visible and _dialog.file_mode == FileDialog.FILE_MODE_OPEN_FILE,
			"Не открылось окно выбора файла"): return false
	_dialog.file_selected.emit(_folder.path_join(SOURCE))
	_dialog.hide()
	if not await _page("preview", "saves"): return false
	if not _check(_menu._details.get_parsed_text().contains("Формат 3")
			and _game.snapshot == catalogue, "Неверный предпросмотр исходной копии"): return false
	if not await _picture("preview"): return false
	if not await _go(_menu._confirm, "confirm_copy", "home"): return false
	if not _check(_game.snapshot == demo and demo.wins == "0" and demo.attack == "5"
			and demo.gold == "0" and demo.metal == "0", "Не восстановлено начальное состояние"): return false
	return await _catalogue()


func _control_pair() -> bool:
	var trial = _game.get_node("Trial")
	var before: Dictionary = _game.snapshot.duplicate(true)
	if not await _go(_home._buttons.trial, "trial", "trial"): return false
	if not _press(trial._tabs[1]): return false
	if not _check(trial._view.mode == "control" and trial._condition == 1
			and trial._before._hit.hp_loss > trial._after._hit.hp_loss,
			"Неверный результат первого сравнения"): return false
	if not _press(trial._tabs[2]): return false
	if not _press(trial._step): return false
	if not _check(trial._condition == 2 and trial._before._hit.shield_left > 0
			and trial._after._hit.shield_left == 0, "Неверный результат второго сравнения"): return false
	if not await _picture("control"): return false
	if not await _go(trial._back, "home", "home"): return false
	return _check(_game.snapshot == before, "Сравнение изменило запись")


func _win(attack: int, wins: int) -> bool:
	# Первая фаза может исполняться старой версией без карты.
	if _game.has_node("Map"):
		if not await _go(_home._buttons.begin, "map", "map"): return false
		# Учебные выдачи обеих побед относятся к первому пути, хотя карта
		# после первой победы предлагает следующий.
		var board = _game.get_node("Map")
		if board.selection() != Vector2i.ZERO:
			if board._all_paths.visible:
				if not _press(board._all_paths): return false
				for key in [KEY_LEFT,KEY_ENTER]:
					for down in [true,false]:
						var event := InputEventKey.new()
						event.keycode = key
						event.pressed = down
						root.push_input(event,true)
			elif not _press(board._nav._arrows[0]): return false
		while _game.pending == "opening":
			OS.delay_msec(1)
			await process_frame
			if _failed: return false
		if not _check(board.selection() == Vector2i.ZERO,"Выбран другой маршрут"): return false
		if not await _go(board._depart, "depart", "fight"): return false
		attack = mini(18, attack * 2)
	elif not await _go(_home._buttons.begin, "begin", "fight"): return false
	var fight = _game.get_node("Fight")
	for state in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_4
		event.pressed = state
		root.push_input(event, true)
	if not _check(fight._speed == 4, "Не включена четвёртая скорость"): return false
	var hit := false
	var room := 0
	while _game.page == "fight":
		if not _check(_game.last_error.is_empty(), "Ошибка во время вылазки"): return false
		var current := int(fight._room) if _game.has_node("Map") else int(_game.snapshot.room)
		if current != room:
			if not _check(current == room + 1, "Нарушена последовательность встреч"): return false
			room = current
		if room == 1 and not hit:
			var hurt: Array = fight._view.targets.filter(func(t): return t.hp < t.max_hp)
			if not hurt.is_empty():
				if _game.has_node("Map") and not _check(hurt.size() == 1 and hurt[0].id == 2,
						"Мощный удар должен задеть только вторую цель"): return false
				if not _check(hurt[0].max_hp - hurt[0].hp == attack, "Не применена сила удара"): return false
				hit = true
		if not _game.pending.is_empty():
			OS.delay_msec(1)
		await process_frame
		if _failed: return false
	if not _check(hit and room == 3 and _game.page == "receipt" and _game.last_error.is_empty()
			and _game.snapshot.wins == str(wins), "Не подтверждён полный результат"): return false
	await process_frame
	if not await _go(_game.get_node("Receipt")._gear, "gear", "gear"): return false
	return _press(_gear._review._full)


func _confirm(expected: String) -> bool:
	var token: String = _forge._offer.get("token", "")
	if not _check(not token.is_empty(), "Нет ключа подтверждения"): return false
	var revision := int(_game.snapshot.revision)
	_requests.clear()
	if not _press(_forge._review): return false
	await process_frame
	if not _check(_requests.is_empty() and _game.pending.is_empty(), "Запрос до подтверждения"): return false
	if not _press(_forge._confirm): return false
	_click(_forge._confirm)
	if not _check(_forge._confirm.disabled and _requests == [token], "Повторное подтверждение"): return false
	if not await _page("confirm", expected): return false
	return _check(int(_game.snapshot.revision) == revision + 1, "Ожидалась ровно одна запись")


func _salvage(ids: Array) -> bool:
	# Только свободные клинки до вылазки. Награда остаётся в сумке.
	for i in ids.size():
		var id: String = ids[i]
		if not _select_blade(id): return false
		var spare: Dictionary = _gear._chosen()
		if not _check(_gear._stock and _gear._slot == 0 and spare.id == id,
				"Не выбрана свободная вещь"): return false
		if not await _go(_gear._forge, "forge", "forge"): return false
		if not _press(_forge._salvage): return false
		if not _check(_forge._view.id == spare.id and _forge._mode == "salvage"
				and _forge._offer.allowed, "Недоступен разбор выбранной вещи"): return false
		if not await _confirm("gear"): return false
		if not _check(_gear._index_of(_gear._items(), spare.id) == -1 and _game.snapshot.gold == "5"
				and _game.snapshot.metal == str(3 + i), "Неверный результат разбора"): return false
	return true


func _sharpen(old: Dictionary) -> bool:
	if not _press(_gear._slots[0]): return false
	if not _check(_gear._chosen().id == old.id and _game.snapshot.attack == "5",
			"Сменилась исходная вещь"): return false
	if not await _go(_gear._forge, "forge", "forge"): return false
	var offer: Dictionary = _forge._offer
	if not _check(_forge._view.id == old.id and not _forge._view.salvage.allowed
			and _forge._mode == "sharpen" and offer.allowed and offer.limit.contains("+3")
			and offer.resources == [["Золото", "5", "3", "2"], ["Металл", "4", "2", "2"]]
			and offer.stats[0].slice(1) == ["+0", "+1"] and offer.stats[2].slice(1) == ["5", "6"],
			"Неверный прогноз до подтверждения"): return false
	if not await _picture("offer"): return false
	if not await _confirm("forge"): return false
	var paid: Dictionary = _game.snapshot.duplicate(true)
	if not _check(_forge._view.confirmed_token == offer.token and paid.attack == "6"
			and paid.gold == "2" and paid.metal == "2", "Неверное списание или прибавка"): return false
	# Повтор уже принятого сигнала после ответа проверяет защиту за пределами кнопки.
	_forge.confirm_requested.emit(offer.token)
	if not await _page("confirm", "forge", true): return false
	if not _check(_game.snapshot == paid, "Повтор изменил состояние"): return false
	if not await _go(_forge._back, "gear", "gear"): return false
	return _check(_game.snapshot == paid and _preserved(_gear._worn(), old),
			"После возврата не подтверждён результат операции")


func _preserved(item: Dictionary, old: Dictionary) -> bool:
	for field in ["id", "name", "source", "quality", "effect", "condition", "pinned"]:
		if not item.has(field) or item[field] != old[field]: return false
	return item.rank == "+1" and item.stat == "Атака +6"


func _swap_back(old: Dictionary) -> bool:
	var other: Dictionary = _gear._chosen()
	if not _check(_gear._stock and _gear._slot == 0 and other.id != old.id and other.quality == "Синий"
			and not other.effect.is_empty() and not other.condition.is_empty()
			and _preserved(_gear._worn(), old), "Не выбрана вторая награда"): return false
	if not _check(other.comparison.size() == 3 and other.comparison[0].after == "8"
			and other.comparison[1].after == "8" and other.comparison[2].after == "12",
			"Не показано условие прибавки перед заменой"): return false
	if not await _go(_gear._equip, "equip", "gear"): return false
	if not _check(_gear._worn().id == other.id and _game.snapshot.attack == "8"
			and _game.snapshot.gold == "7" and _game.snapshot.metal == "2",
			"Не подтверждена замена"): return false
	if not _check(_gear._index_of(_gear._items(0), old.id) >= 0, "Исходная вещь не найдена"): return false
	if not _select_blade(old.id): return false
	if not _check(_gear._stock and _preserved(_gear._chosen(), old),
			"Свойства изменились на складе"): return false
	if not await _picture("swap"): return false
	if not await _go(_gear._equip, "equip", "gear"): return false
	if not _check(_preserved(_gear._worn(), old) and _gear._index_of(_gear._items(), other.id) >= 0
			and _game.snapshot.attack == "6" and _game.snapshot.gold == "7" and _game.snapshot.metal == "2",
			"Возврат изменил свойства или остаток"): return false
	return await _return_from_find()


func _return_from_find() -> bool:
	if not await _go(_gear._back, "home", "receipt"): return false
	return await _go(_game.get_node("Receipt")._back, "home", "home")


func _select_blade(id: String) -> bool:
	# Фильтр и порядок выдачи различаются. Сверяем номер и тип вещи,
	# а выбор делаем щелчком по её видимой ячейке.
	for row in _gear._rows:
		if row.is_visible_in_tree() and row._item.get("id") == id and int(row._item.get("slot",-1)) == 0:
			return _press(row)
	return _check(false,"Клинок с указанным номером не найден в сумке")


func _play() -> bool:
	if not await _import_copy(): return false
	if not await _control_pair(): return false
	if not await _go(_home._buttons.gear, "gear", "gear"): return false
	if not _check(_gear._data.size() == 16,"После переноса должны быть доступны 16 мест"): return false
	var old: Dictionary = _gear._worn(0).duplicate(true)
	var spare_ids: Array = _gear._items(0).map(func(item): return item.id)
	if not _check(spare_ids.size() == 2 and spare_ids[0] != spare_ids[1],"Нет двух свободных клинков"): return false
	if not _check(not old.id.is_empty() and old.source == "Из прежнего сохранения"
			and old.rank == "+0" and old.stat == "Атака +5", "Неверный перенос исходной вещи"): return false
	if not await _go(_gear._back, "home", "home"): return false
	if not await _win(5, 1): return false
	if not _check(_game.snapshot.gold == "5" and _game.snapshot.metal == "2",
			"Не начислены исходные ресурсы"): return false
	if not await _salvage(spare_ids): return false
	if not await _sharpen(old): return false
	if not await _return_from_find(): return false
	if not await _win(6, 2): return false
	return await _swap_back(old)


func _final_state(reopen: bool) -> bool:
	if not _check(_game.snapshot.wins == "2" and _home._values[0].text == "6"
			and _home._values[2].text == "7" and _home._values[3].text == "2",
			"Неверные итоговые показатели на главном экране"): return false
	if not await _catalogue(): return false
	if not await _go(_home._buttons.gear, "gear", "gear"): return false
	if not _press(_gear._slots[0]): return false
	if not _check(_gear._data.size() == 16 and not _gear._stock and _gear._chosen().rank == "+1"
			and _gear._chosen().stat == "Атака +6", "Не восстановлена прибавка"): return false
	return await _picture("reopen" if reopen else "play")


func _digest(original: String, upgrade: bool) -> String:
	# Между процессами меняются ключи команд. Сверяем номер, исходник, показатели
	# и все поля показанных карточек, оставляя в тестовой папке только их общую сумму.
	var cards: Array = [_gear._worn()] + _gear._items()
	cards = cards.duplicate(true)
	var state: Dictionary = _game.snapshot.duplicate(true)
	if upgrade:
		# В режиме обновления check_preview.py отдельно сравнивает все файлы кампании.
		state.equipment.erase("shapes")
		state.erase("weapon")
		# В Preview 1–3 был только первый маршрут.
		state.route_id = int(state.get("route_id", 0))
	for card in cards:
		card.erase("key")
		if upgrade:
			for field in ["shape", "short", "name"]:
				card.erase(field)
	return JSON.stringify([original, _number, state, cards]).sha256_text()
