extends SceneTree

# Два запуска с одной временной папкой gl-studio-* и меткой .gl-test.
# После -- передать путь, play или reopen и необязательный frames для PNG.
const STUDIO := "r02-studio-v4"
const CHECKPOINT := "salvage.sha256"

var _folder: String
var _frames := false
var _failed := false
var _remaining := 16000
var _game
var _home
var _gear
var _forge
var _receipt
var _requests: Array[String] = []


func _initialize() -> void:
	if Engine.max_fps == 0 or Engine.max_fps > 240:
		Engine.max_fps = 240
	process_frame.connect(_watch)
	_run.call_deferred()


func _watch() -> void:
	_remaining -= 1
	_check(_remaining > 0, "Истёк лимит кадров проверки разбора")


func _check(condition: bool, clue: String) -> bool:
	if not condition and not _failed:
		_failed = true
		push_error(clue)
		quit(1)
	return not _failed


func _marked() -> bool:
	if not _folder.is_absolute_path() or not _folder.get_file().begins_with("gl-studio-"):
		return false
	if OS.get_name() != "Windows" and not _folder.begins_with("/"):
		return false
	var directory := DirAccess.open(_folder)
	if directory == null or directory.is_link(_folder):
		return false
	for name in [".gl-test", STUDIO, CHECKPOINT]:
		if directory.is_link(_folder.path_join(name)):
			return false
	return directory.file_exists(".gl-test")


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
	if not _check(_marked(), "Нужна отдельная папка gl-studio-* с .gl-test"): return
	var reopen := args[1] == "reopen"
	var studio := _folder.path_join(STUDIO)
	var checkpoint := _folder.path_join(CHECKPOINT)
	if not _check(DirAccess.dir_exists_absolute(studio) == reopen and (reopen or not FileAccess.file_exists(studio))
			and FileAccess.file_exists(checkpoint) == reopen and not DirAccess.dir_exists_absolute(checkpoint),
			"Для play нужна новая папка, для reopen — результат play"): return
	var scene := load("res://studio/main.tscn") as PackedScene
	if not _check(scene != null, "Не загружена сцена студии"): return
	_game = scene.instantiate()
	_game.studio_root = studio
	_game.muted = true
	_home = _game.get_node("Home")
	_gear = _game.get_node("Gear")
	_forge = _game.get_node("Forge")
	_receipt = _game.get_node("Receipt")
	_forge.confirm_requested.connect(func(token: String): _requests.append(token))
	root.add_child(_game)
	if not await _page("init", "home"): return
	var expected := ""
	var reports: Array = []
	if reopen:
		expected = FileAccess.get_file_as_string(checkpoint)
	else:
		if not await _play(): return
		# В Gear уже новый склад, а в Receipt ещё исходная запись о выдаче.
		expected = _digest()
		reports = _game.snapshot.reports.duplicate(true)
		if not await _go(_gear._back, "home", "home"): return
	if not await _final_state(reopen): return
	if not reopen and not _check(_game.snapshot.reports == reports,"Просмотр изменил запись о выдаче"): return
	if not _check(_digest() == expected, "После входа изменились итог, вещи или состояние гильдии"): return
	_game.queue_free()
	await process_frame
	await process_frame
	if not _check(_marked(), "Изменилась тестовая папка"): return
	if not reopen:
		if not _check(not FileAccess.file_exists(checkpoint), "Контрольная сумма уже записана"): return
		var file := FileAccess.open(checkpoint, FileAccess.WRITE)
		if not _check(file != null, "Не создан файл контрольной суммы"): return
		file.store_string(expected)
		file.close()
		if not _check(FileAccess.get_file_as_string(checkpoint) == expected,
				"Не записана контрольная сумма"): return
	print("GL_SALVAGE_REOPEN_OK" if reopen else "GL_SALVAGE_PLAY_OK")
	quit(0)


func _page(operation: String, expected: String, stale := false) -> bool:
	if not _check(_game.pending == operation, "Не отправлена команда " + operation): return false
	while not _game.pending.is_empty() or _game.get_node("Shade").visible:
		if not _game.pending.is_empty():
			OS.delay_msec(2)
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
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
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
	var target := _folder.path_join("salvage-" + name + ".png")
	if not _check(_marked() and not DirAccess.open(_folder).is_link(target)
			and not FileAccess.file_exists(target), "Нельзя записать кадр " + name): return false
	var image := root.get_texture().get_image()
	return _check(image != null and image.save_png(target) == OK, "Не записан кадр " + name)


func _inventory() -> Array:
	# Ключи команд меняются при входе, а право открыть кузницу — при первой победе.
	var slots: Array = _gear._data.duplicate(true)
	for slot in slots:
		for card in [slot.worn] + slot.items:
			card.erase("key")
			card.erase("can_forge")
	return slots


func _record() -> Array:
	return [_receipt.get_node("%ItemName").text, _receipt.get_node("%Quality").text,
			_receipt.get_node("%Description").text, _receipt.get_node("%Stats").tooltip_text,
			_receipt.get_node("%Amounts/gold/Value").text, _receipt.get_node("%Amounts/metal/Value").text,
			_receipt.get_node("%Amounts/experience/Value").text, _receipt.get_node("%Amounts/fame/Value").text]


func _digest() -> String:
	# observation::attach добавляет последний наблюдаемый зал только
	# в текущем сеансе. Внутри него полную запись сравниваем в _run.
	var state: Dictionary = _game.snapshot.duplicate(true)
	for report: Dictionary in state.reports:
		report.erase("last_room")
	return JSON.stringify([state, _inventory(), _record()]).sha256_text()


func _win() -> bool:
	if not await _go(_home._buttons.begin, "map", "map"): return false
	if not await _go(_game.get_node("Map")._depart, "depart", "fight"): return false
	var fight = _game.get_node("Fight")
	if not _press(fight._hud._tempo._rates[2]): return false
	if not _check(fight._speed == 4, "Не включена четвёртая скорость"): return false
	var room := 0
	while _game.page == "fight":
		if not _check(_game.last_error.is_empty(), "Ошибка во время вылазки"): return false
		var current := int(fight._room)
		if current != room:
			if not _check(current == room + 1, "Нарушена последовательность встреч"): return false
			room = current
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		await process_frame
		if _failed: return false
	await process_frame
	var state: Dictionary = _game.snapshot
	return _check(room == 3 and _game.page == "receipt" and _game.last_error.is_empty()
			and state.wins == "1" and state.gold == "5" and state.metal == "2"
			and _receipt.get_node("%Outcome").text == "Победа" and _receipt.get_node("%ItemName").is_visible_in_tree(),
			"Не подтверждена первая победа с наградой")


func _open_salvage(id: String) -> bool:
	if not await _go(_gear._forge, "forge", "forge"): return false
	if not _press(_forge._salvage): return false
	return _check(_forge._view.id == id and _forge._mode == "salvage"
			and _forge._salvage.button_pressed, "Не открыт разбор выбранной вещи")


func _blocked(id: String, reason: String) -> bool:
	if not await _open_salvage(id): return false
	if not _check(_forge._offer.get("allowed") == false and not _forge._offer.has("token")
			and _forge._message.text.contains(reason) and _forge._review.disabled,
			"Нет запрета или причины отказа в разборе"): return false
	var count := _requests.size()
	_click(_forge._review)
	return _check(not _forge._confirm.visible and _requests.size() == count
			and _game.pending.is_empty(), "Запрещённый разбор открыл подтверждение")


func _review(item: Dictionary) -> bool:
	if not await _open_salvage(item.id): return false
	var offer: Dictionary = _forge._offer
	if not _check(offer.allowed and not offer.get("token", "").is_empty()
			and offer.resources == [["Металл", "2", "1", "3"]]
			and offer.consequence.contains(item.name) and offer.summary.contains(item.name),
			"Нет точного прогноза разбора полученной вещи"): return false
	if not _press(_forge._review): return false
	await process_frame
	return _check(_forge._confirm.is_visible_in_tree() and not _forge._confirm.disabled
			and _forge._message.text == offer.summary and _forge._back.has_focus()
			and _requests.is_empty() and _game.pending.is_empty(), "Неверный шаг подтверждения разбора")


func _cancel(item: Dictionary) -> bool:
	var before: Dictionary = _game.snapshot.duplicate(true)
	var cards := _inventory()
	if not await _review(item): return false
	if not await _picture("review"): return false
	for state in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.pressed = state
		root.push_input(event, true)
	await process_frame
	if not _check(_game.page == "forge" and _game.pending.is_empty() and _requests.is_empty()
			and not _forge._confirm.visible and _forge._review.has_focus() and not _forge._review.disabled,
			"Esc должен отменить только подтверждение"): return false
	if not await _go(_forge._back, "gear", "gear"): return false
	return _check(_game.snapshot == before and _inventory() == cards
			and _gear._stock and _gear._chosen().id == item.id, "Отмена изменила запись или выбор")


func _confirm(item: Dictionary, original: Array) -> bool:
	if not await _review(item): return false
	var token: String = _forge._offer.token
	var expected: Dictionary = _game.snapshot.duplicate(true)
	expected.revision = str(int(expected.revision) + 1)
	expected.lands.revision = expected.revision
	expected.metal = "3"
	if not _check(expected.reports.size() == 1 and expected.reports[0].find_id == item.id,
			"Ссылка отчёта должна вести к выдаче"): return false
	# Запись о награде остаётся, ссылка на разобранный экземпляр исчезает.
	expected.reports[0].find_id = ""
	if not _press(_forge._confirm): return false
	_click(_forge._confirm)
	if not _check(_forge._confirm.disabled and _requests == [token], "Повторная отправка разбора"): return false
	if not await _page("confirm", "gear"): return false
	if not _check(_game.snapshot == expected and _inventory() == original
			and _gear._notice.text.contains("Вещь разобрана"), "Неверная выплата или состав вещей"): return false
	if not await _picture("result"): return false
	if not _press(_gear._slots[0]): return false
	if not _check(not _gear._stock and _gear._chosen().id == original[0].worn.id,
			"Не выбрана исходная надетая вещь"): return false
	# Для надетой вещи из набора кузница сначала показывает его защиту.
	var reason := "снимите" if original[0].worn.get("protected_by",[]).is_empty() else "Нужна набору"
	if not await _blocked(original[0].worn.id,reason): return false
	# Повторяем принятый ключ на экране другой вещи, минуя защиту кнопки.
	_forge.confirm_requested.emit(token)
	if not await _page("confirm", "forge", true): return false
	if not await _go(_forge._back, "gear", "gear"): return false
	return _check(_game.snapshot == expected and _inventory() == original,
			"Повтор изменил баланс, снаряжение или склад")


func _from_yard(id: String) -> bool:
	# Из сравнения находки доступны только действия без разбора.
	if not await _go(_gear._back, "home", "receipt"): return false
	if not await _go(_receipt._back, "home", "home"): return false
	if not await _go(_home._buttons.gear, "gear", "gear"): return false
	for row in _gear._rows:
		if row.is_visible_in_tree() and row._item.get("id") == id and int(row._item.get("slot",-1)) == 0:
			return _press(row) and _check(_gear._chosen().id == id and _gear._chosen().pinned,
					"Не сохранилось закрепление при входе из двора")
	return _check(false,"Награда не найдена в сумке")


func _play() -> bool:
	var start: Dictionary = _game.snapshot
	if not _check(start.wins == "0" and start.attack == "5" and start.gold == "0"
			and start.metal == "0" and not start.last, "Неверное начало демо"): return false
	if not await _go(_home._buttons.gear, "gear", "gear"): return false
	var original := _inventory()
	if not _check(original.size() == 16 and _gear._worn(0).stat == "Атака +5"
			and not _gear._worn(0).id.is_empty(), "Нет исходного снаряжения"): return false
	if not await _go(_gear._back, "home", "home"): return false
	if not await _win(): return false
	var award: String = _receipt.get_node("%ItemName").text
	if not await _go(_receipt._gear, "gear", "gear"): return false
	if not _press(_gear._review._full): return false
	var item: Dictionary = _gear._chosen().duplicate(true)
	if not _check(_gear._stock and _gear._slot == 0 and item.source == "Награда за вылазку"
			and item.name == award and not item.pinned and item.id != original[0].worn.id
			and _gear._index_of(original[0].items, item.id) == -1, "Не выбрана новая награда"): return false
	var cards := _inventory()
	var earned: Dictionary = _game.snapshot.duplicate(true)
	if not await _go(_gear._pin, "pin", "gear"): return false
	if not _check(_gear._stock and _gear._chosen().id == item.id and _gear._chosen().pinned
			and _gear._pin.text == "Открепить", "Не закреплена выбранная вещь"): return false
	if not await _from_yard(item.id): return false
	if not await _blocked(item.id, "открепите"): return false
	if not await _picture("pinned"): return false
	if not await _go(_forge._back, "gear", "gear"): return false
	if not _check(_gear._chosen().id == item.id and _gear._chosen().pinned,
			"После возврата потеряно закрепление"): return false
	if not await _go(_gear._pin, "pin", "gear"): return false
	earned.revision = str(int(earned.revision) + 2)
	earned.lands.revision = earned.revision
	if not _check(_game.snapshot == earned and _inventory() == cards and _gear._chosen().id == item.id,
			"Открепление не вернуло исходное состояние вещей"): return false
	if not await _cancel(item): return false
	return await _confirm(item, original)


func _final_state(reopen: bool) -> bool:
	var paid: Dictionary = _game.snapshot.duplicate(true)
	if not _check(paid.wins == "1" and paid.attack == "5" and paid.gold == "5" and paid.metal == "3"
			and _home._values[0].text == "5" and _home._values[2].text == "5" and _home._values[3].text == "3",
			"Итоговые показатели гильдии не совпали"): return false
	if not _home._sheet.visible and not _press(_home._menu): return false
	if not await _go(_home._buttons.journal, "journal", "journal"): return false
	var journal = _game.get_node("Journal")
	var found := false
	for entry in journal._entries:
		if entry.title == "Клинок" and not entry.sources.is_empty():
			found = true
	if not _check(found, "В справочнике потерян источник награды"): return false
	if not await _go(journal._close, "home", "home"): return false
	if not _press(_home._buttons.receipt): return false
	if _home.reports.visible:
		await process_frame
		if not _press(_home.reports._actions[0]): return false
	if not await _page("report", "receipt"): return false
	if not _check(paid.reports.size() == 1 and _receipt._attempt.run_id == paid.reports[0].id
			and _receipt._attempt.attempt_id == paid.reports[0].attempt_id,"Нет исходного отчёта"): return false
	if not _check(_receipt.get_node("%ItemName").is_visible_in_tree()
			and _receipt.get_node("%Message").text.contains("уже разобрана")
			and _receipt.get_node("%Amounts/metal/Value").text == "+2 металла",
			"Итог не отличает выданную награду от текущего склада"): return false
	if not _check(not _receipt._gear.visible, "Не должно быть перехода к разобранной вещи"): return false
	if not await _go(_receipt._back, "home", "home"): return false
	if not _check(_game.snapshot == paid,"Изменение кампании при чтении итога"): return false
	if _home._sheet.visible and not _press(_home._close): return false
	if not await _go(_home._buttons.gear, "gear", "gear"): return false
	if not _check(_game.snapshot.revision == paid.revision and _gear._worn(0).stat == "Атака +5"
			and _gear._items(0).size() == 2 and _gear._data.size() == 16, "Повторный вход изменил итог или состав вещей"): return false
	return await _picture("reopen" if reopen else "play")
