extends SceneTree

# Два запуска с одной папкой gl-studio-* (.gl-test и old.glsave из equipped-v3.json с опытом 375).
# После -- передать путь, play или reopen и необязательный frames для PNG.
const STUDIO := "r02-studio-v4"
const SOURCE := "old.glsave"
const CHECKPOINT := "level.sha256"
const ATTACK := "Атака +1"
const HEALTH := "Здоровье +5"
const NO_BONUS := "Без бонуса"

var _folder: String
var _frames := false
var _remaining := 16000
var _failed := false
var _game
var _home
var _menu
var _dialog: FileDialog
var _progress
var _fight
var _number: String
var _battle_point: Array = []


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
	_progress = _game.get_node("Progress")
	_fight = _game.get_node("Fight")
	root.add_child(_game)
	_dialog.current_dir = _folder
	if not await _page("init", "home"): return
	if not reopen and not await _play(): return
	# Дом сверяем до нового выбора, встречу — на паузе до первого нового шага.
	var entry: Dictionary = _game.snapshot.duplicate(true)
	if not await _final_state(reopen): return
	var digest := JSON.stringify([original, _number, entry if reopen else _game.snapshot, _battle_point]).sha256_text()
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
	print("GL_LEVEL_REOPEN_OK" if reopen else "GL_LEVEL_PLAY_OK")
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
	if not _check(DisplayServer.get_name() != "headless", "Для frames нужно окно игры"): return false
	await process_frame
	await RenderingServer.frame_post_draw
	var target := _folder.path_join("level-" + name + ".png")
	if not _check(_marked() and not _dialog.visible and not DirAccess.open(_folder).is_link(target)
			and not FileAccess.file_exists(target), "Нельзя записать кадр " + name): return false
	var image := root.get_texture().get_image()
	return _check(image != null and image.save_png(target) == OK, "Не записан кадр " + name)


func _catalogue() -> bool:
	if not await _go(_home._buttons.saves, "saves", "saves"): return false
	# Имена совпадают. Сверяем номер выбранной копии и после перезапуска.
	var rows: Array = _menu._data
	if not _check(rows.size() == 2 and _menu._index == 1 and rows[0].valid and rows[1].valid
			and not rows[0].current and rows[1].current and rows[0].number != rows[1].number
			and not rows[1].number.is_empty(), "Не выбрана отдельная копия"): return false
	if _number.is_empty():
		_number = rows[1].number
	if not _check(_number == rows[1].number, "Сменилась текущая запись"): return false
	return await _go(_menu._back, "home", "home")


func _import_copy() -> bool:
	if not await _go(_home._buttons.saves, "saves", "saves"): return false
	# Сравниваем два состояния каталога. У двора есть дополнительные сведения о герое.
	var demo: Dictionary = _game.snapshot.duplicate(true)
	if not _check(_menu._data.size() == 1 and _menu._data[0].current
			and not _dialog.use_native_dialog and not _dialog.visible, "Неверное начало переноса"): return false
	if not _press(_menu._import): return false
	await process_frame
	if not _check(_marked() and _dialog.visible and _dialog.file_mode == FileDialog.FILE_MODE_OPEN_FILE,
			"Не открылось окно выбора файла"): return false
	_dialog.file_selected.emit(_folder.path_join(SOURCE))
	_dialog.hide()
	if not await _page("preview", "saves"): return false
	if not _check(_menu._details.get_parsed_text().contains("Формат 3")
			and _game.snapshot == demo, "Неверный предпросмотр исходной копии"): return false
	if not await _go(_menu._confirm, "confirm_copy", "home"): return false
	var state: Dictionary = _game.snapshot
	if not _check(state.level == "4" and state.wins == "0" and not state.forge
			and state.attack == "5" and state.health == "30" and int(state.room) == 0
			and state.gold == "0" and state.metal == "0", "Не восстановлена исходная копия"): return false
	return await _catalogue()


func _levels(hero: String, experience: String, guild: String, fame: String) -> bool:
	if not _check(_game.snapshot.level == hero
			and _progress.get_node("%HeroLevel").text.ends_with("Уровень " + hero)
			and _progress.get_node("%Experience").text.ends_with(" " + experience),
			"Неверный уровень или опыт героя"): return false
	return _check(_progress.get_node("%GuildLevel").text.ends_with("Уровень " + guild)
			and _progress.get_node("%Fame").text.ends_with(" " + fame),
			"Неверный уровень или слава гильдии")


func _attributes() -> bool:
	if _home.reports.visible: _tap(KEY_ESCAPE)
	if _home._sheet.visible: _tap(KEY_ESCAPE)
	_tap(KEY_P)
	if not await _page("progress", "progress"): return false
	return _check(_progress.get_node("Page").is_visible_in_tree(), "P открывает характеристики")


func _locked() -> bool:
	var before: Dictionary = _game.snapshot.duplicate(true)
	if not await _attributes(): return false
	if not _levels("4", "375", "1", "0"): return false
	if not _check(_progress._options.is_empty() and _progress.get_node("%Inactive").visible
			and not _progress._buttons[0].visible and not _progress._buttons[1].visible
			and not _progress._apply.visible and _progress.get_node("%Current").text == NO_BONUS,
			"Выбор доступен до достижения уровня"): return false
	if not await _picture("before"): return false
	if not await _go(_progress._back, "home", "home"): return false
	return _check(_game.snapshot == before, "Просмотр развития изменил копию")


func _index(effect: String) -> int:
	for i in _progress._effects.size():
		if _progress._effects[i].text == effect: return i
	return -1


func _options(current: String) -> bool:
	if _game.snapshot.wins == "1" and not _levels("5", "400", "2", "1"): return false
	if not _check(_progress._options.size() == 2 and _progress._apply.visible and _progress._apply.disabled
			and _progress.get_node("%Current").text == current and _progress.get_node("%Next").text == "—",
			"Не показан текущий бонус или остался предварительный выбор"): return false
	for effect: String in [ATTACK, HEALTH]:
		var i := _index(effect)
		var active := effect == current
		if not _check(i >= 0 and _progress._buttons[i].is_visible_in_tree()
				and _progress._buttons[i].disabled == active
				and _progress._states[i].text == ("Действует" if active else "Сравнить"),
				"Не совпадают статус и доступность варианта"): return false
	return true


func _preview(current: String, effect: String) -> bool:
	var before: Dictionary = _game.snapshot.duplicate(true)
	if not _press(_progress._buttons[_index(effect)]): return false
	await process_frame
	return _check(_game.pending.is_empty() and _game.snapshot == before and not _progress._apply.disabled
			and _progress.get_node("%Current").text == current
			and _progress.get_node("%Next").text == effect,
			"Сравнение изменило действующий бонус или не показало новый")


func _later() -> bool:
	var before: Dictionary = _game.snapshot.duplicate(true)
	if not await _attributes(): return false
	if not _options(NO_BONUS): return false
	if not await _picture("available"): return false
	if not await _preview(NO_BONUS, HEALTH): return false
	for code in [KEY_I, KEY_M, KEY_P]:
		_tap(code)
		if not _check(_game.pending.is_empty() and _progress.get_node("Page").is_visible_in_tree()
				and _progress.get_node("%Next").text == HEALTH, "Быстрый переход потерял примерку"): return false
	if not _check(_progress._back.text == "Позже", "Нельзя отложить выбор"): return false
	if not await _go(_progress._back, "home", "home"): return false
	return _check(_game.snapshot == before, "Отложенный выбор изменил запись")


func _choose(current: String, effect: String) -> bool:
	var expected: Dictionary = _game.snapshot.duplicate(true)
	if not await _attributes(): return false
	var card: Dictionary = _game.snapshot.duplicate(true)
	if not _options(current): return false
	if not await _preview(current, effect): return false
	if not await _go(_progress._apply, "choose", "progress"): return false
	if not _options(effect): return false
	# Ровно одна запись. Меняются только показатели героя, без списания и сброса точки.
	for state in [expected,card]:
		state.revision = str(int(state.revision) + 1)
		state.lands.revision = state.revision
		state.attack = "6" if effect == ATTACK else "5"
		state.health = "30" if effect == ATTACK else "35"
		for hero in state.heroes:
			if hero.id == state.hero_id:
				hero.attack = state.attack
				hero.health = state.health
	if not _check(_game.snapshot == card, "Неверное изменение после подтверждения"): return false
	if not await _picture("chosen" if effect == ATTACK else "changed"): return false
	if not await _go(_progress._back, "home", "home"): return false
	return _check(_game.snapshot == expected and _home._values[0].text == expected.attack
			and _home._values[1].text == expected.health, "Во дворе не показан результат выбора")


func _enter_room(room: int, health: int) -> bool:
	var resume := room > 1
	if resume and not _home._sheet.visible and not _press(_home._menu): return false
	if not _press(_home.runs.buttons[0] if resume else _home._buttons.begin): return false
	var op := "observe" if resume else "begin"
	if _game.pending == "map":
		if not await _page("map", "map"): return false
		var routes = _game.get_node("Map")
		if routes.selection() != Vector2i.ZERO: routes._pick(0)
		if not _check(routes.selection() == Vector2i.ZERO, "Выбран первый путь без повышения сложности"): return false
		if not _press(routes._depart): return false
		op = "depart"
	# Проверяем здоровье до первого шага, затем измеряем потерю здоровья цели.
	if not resume: _tap(KEY_SPACE)
	if not await _page(op, "fight"): return false
	if not _check(int(_game.snapshot.room) == room and _fight._room == room and _fight._speed == 0
			and int(_fight._view.tick) in range(4) and _fight._view.hero_hp == health and _fight._view.hero_max == health,
			"Неверная точка входа или здоровье героя в бою"): return false
	_tap(KEY_4)
	return _check(_fight._speed == 4, "Не включена четвёртая скорость")


func _first_hit(health: int, damage: int) -> bool:
	if not await _enter_room(1, health): return false
	while _game.page == "fight" and _fight._room == 1:
		# В строю первым под удар может попасть любой противник.
		for target in _fight._view.targets:
			if target.hp < target.max_hp:
				return _check(target.max_hp - target.hp == damage * 2, "Неверный урон первого удара")
		await _wait_frame()
		if _failed: return false
	return _check(false, "Не получен первый удар")


func _advance(last_room: int) -> bool:
	var room := 1
	while _game.page == "fight":
		if not _check(_fight._speed == 4, "Скорость изменилась во время вылазки"): return false
		var next := int(_fight._room)
		if next != room:
			if not _check(next == room + 1, "Нарушена последовательность встреч"): return false
			room = next
			if room == last_room: return true
		await _wait_frame()
		if _failed: return false
	return _check(false, "Не достигнута нужная встреча")


func _win() -> bool:
	if not await _first_hit(30, 5): return false
	if not await _advance(3): return false
	while _game.page == "fight":
		if not _check(_fight._speed == 4, "Изменилась скорость перед завершением"): return false
		await _wait_frame()
		if _failed: return false
	var receipt = _game.get_node("Receipt")
	if not _check(_game.page == "receipt" and receipt.get_node("%Outcome").text == "Победа"
			and receipt.get_node("%Amounts/experience/Value").text == "+25 опыта"
			and receipt.get_node("%Amounts/fame/Value").text == "+1 славы",
			"Не подтверждены победа и оба начисления"): return false
	var battle: Control = receipt.get_node("%Battle")
	if not _check(battle.visible and battle.get_node("Summary").text.contains("мастерство +")
			and battle.get_node("Summary").text.contains("+25 опыта за вылазку")
			and not battle.get_node("Advice").text.is_empty(),
			"Итог должен показывать реальные применения и совет последнего зала"): return false
	var state: Dictionary = _game.snapshot
	if not _check(state.wins == "1" and state.forge and state.level == "5" and int(state.room) == 0
			and state.gold == "5" and state.metal == "2" and state.attack == "5" and state.health == "30",
			"Неверный итог вылазки до выбора"): return false
	await process_frame
	return await _go(receipt._back, "home", "home")


func _same_point(point: Dictionary, writes: int) -> bool:
	var actual: Dictionary = _game.snapshot.duplicate(true)
	var revision := int(actual.revision)
	var expected := int(point.revision) + writes
	actual.erase("revision")
	var fields := point.duplicate(true)
	fields.erase("revision")
	# Снимок боя не содержит полей, добавленных для подсказок во дворе.
	if not fields.has("campaign_id"):
		for key in ["campaign_id", "focus", "practice", "suggested"]:
			actual.erase(key)
	fields.lands.revision = str(expected)
	if not _check(actual == fields, "Изменились игровые поля точки продолжения"): return false
	return _check(revision == expected, "Ожидалась ревизия %d, получена %d" % [expected, revision])


func _escape(writes := 0) -> bool:
	var point: Dictionary = _game.snapshot.duplicate(true)
	# Во дворе бой продолжается. Сначала сохраняем паузу в самой встрече.
	_tap(KEY_SPACE)
	while not _game.pending.is_empty():
		await _wait_frame()
		if _failed: return false
	point.runs[0].paused = true
	point.runs[0].tick = _fight._view.tick
	point.runs[0].speed = 4.0
	_tap(KEY_ESCAPE)
	if not await _page("home", "home"): return false
	return _check(int(point.room) == 2, "Ожидался второй зал") and _same_point(point, writes)


func _play() -> bool:
	if not await _import_copy(): return false
	if not await _locked(): return false
	if not await _win(): return false
	if not await _later(): return false
	if not await _choose(NO_BONUS, ATTACK): return false
	if not await _first_hit(30, 6): return false
	if not await _advance(2): return false
	# Одна запись паузы и один снимок при выходе из наблюдения.
	if not await _escape(2): return false
	return await _busy_bonus(false)


func _busy_bonus(picture: bool) -> bool:
	var point: Dictionary = _game.snapshot.duplicate(true)
	if not await _attributes(): return false
	if not _check(_progress._options.size() == 2 and _progress._buttons[0].disabled
			and _progress._buttons[1].disabled and _progress._apply.disabled
			and _progress.get_node("%Current").text == ATTACK
			and _progress.get_node("%Hint").text.contains("в походе"),
			"Бонус участника закреплён до окончания вылазки"): return false
	if picture and not await _picture("reopen"): return false
	if not await _go(_progress._back, "home", "home"): return false
	return _same_point(point, 1)


func _final_state(reopen: bool) -> bool:
	var point: Dictionary = _game.snapshot.duplicate(true)
	if not _check(int(point.room) == 2 and point.wins == "1" and point.attack == "6"
			and point.health == "30" and point.gold == "5" and point.metal == "2",
			"Не восстановлены точка и выбранный бонус"): return false
	if not await _catalogue(): return false
	if not await _busy_bonus(reopen): return false
	if reopen:
		return await _resume_hit()
	# После просмотра каталога уже нет подсказок о предыдущей встрече.
	point = _game.snapshot.duplicate(true)
	if not await _enter_room(2, 30): return false
	# Сохраняем замах после первого пакета, до первого удара.
	var initial := int(_fight._view.tick)
	while _game.page == "fight" and _fight._view.tick == initial:
		await physics_frame
		if _failed: return false
	if not _check(_game.page == "fight" and _fight._view.tick == initial + 4
			and not _fight._view.windups.is_empty(), "Нет начатого замаха в точке выхода"): return false
	_capture_hit()
	# Возобновление, пауза после пакета и снимок при возврате во двор.
	if not await _escape(3): return false
	point.runs[0].tick = _battle_point[0]
	return _same_point(point, 3)


func _capture_hit() -> void:
	var view: Dictionary = _fight._view
	_battle_point = [view.tick, view.hero_hp, view.hero_max, view.targets, view.windups, view.heroes].duplicate(true)


func _resume_hit() -> bool:
	if not _home._sheet.visible and not _press(_home._menu): return false
	if not _press(_home.runs.buttons[0]): return false
	if not await _page("observe", "fight"): return false
	_capture_hit()
	if not _check(_fight._speed == 0 and _fight._resume == 4 and _fight._view.tick > 0
			and _fight._view.hero_max == 30 and _fight._view.heroes.size() == 1, "Продолжение должно сохранить шаг, темп и прежний бонус"): return false
	_tap(KEY_4)
	if not await _advance(3): return false
	if not _check(int(_fight._view.hero_max) == 30 and _game.snapshot.attack == "6",
			"До итога бонус участника должен сохраниться"): return false
	while _game.page == "fight":
		await _wait_frame()
		if _failed: return false
	if not _check(_game.page == "receipt" and _game.snapshot.wins == "2",
			"Вторая вылазка должна завершиться один раз"): return false
	if not await _go(_game.get_node("Receipt")._back, "home", "home"): return false
	return await _choose(ATTACK, HEALTH)
