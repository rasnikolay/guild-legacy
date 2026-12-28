extends SceneTree

# Один процесс, одна новая кампания. Только ключи и команды обычных экранов.
# Мост, расчёт времени, выдачу и сохранение вызывает сама основная сцена.
var _game
var _map
var _fight
var _deadline: int
var _owner: String
var _learner: String
var _progress
var _home


func _initialize() -> void:
	_deadline = Time.get_ticks_msec() + 120000
	_run.call_deferred()


func _check(ok: bool, clue: String) -> bool:
	if not ok:
		push_error(clue)
		quit(1)
	return ok


func _isolated(folder: String) -> bool:
	var home := OS.get_environment("HOME")
	if not home.begins_with("/private/tmp/gl-20261228-080050/training_entry-") or home.get_file() != "sandbox" \
			or home != home.simplify_path() or home != OS.get_environment("CFFIXED_USER_HOME") \
			or folder != home.path_join("gl-studio-training_entry"):
		return false
	var sandbox := DirAccess.open(home)
	if sandbox == null or sandbox.is_link(folder):
		return false
	var directory := DirAccess.open(folder)
	if directory == null or directory.is_link(folder.path_join(".gl-test")):
		return false
	directory.include_hidden = true
	return directory.get_files() == PackedStringArray([".gl-test"]) and directory.get_directories().is_empty()


func _wait(page: String) -> bool:
	while Time.get_ticks_msec() < _deadline:
		await process_frame
		if _game.page == "blocked" or not _game.last_error.is_empty():
			break
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		elif _game.page == page:
			return true
	return _check(false, "Не подтверждён экран " + page)


func _go(page: String) -> bool:
	_game._navigate(page)
	return await _wait(page)


func _speed(rate: int) -> bool:
	_fight._hud.speed_requested.emit(rate)
	if not _check(_game.pending == "set_run_tempo", "Нет записи личного темпа"):
		return false
	if not await _wait("fight"):
		return false
	return _check(_fight._speed == rate, "Не принят личный темп")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 2 and args[1] == "check"
			and _isolated(args[0]), "Нужна новая изолированная папка с меткой"):
		return
	var scene := load("res://studio/main.tscn") as PackedScene
	_game = scene.instantiate()
	_game.muted = true
	_game.studio_root = args[0].path_join("r02-studio-v4")
	root.add_child(_game)
	_map = _game.get_node("Map")
	_fight = _game.get_node("Fight")
	_progress = _game.get_node("Progress")
	_home = _game.get_node("Home")
	if not await _wait("home") or not await _prepare() or not await _training():
		return
	print("GL_TRAINING_ENTRY_CHECK_OK")
	quit(0)


func _press(button: Button) -> bool:
	if not _check(button.is_visible_in_tree() and not button.disabled, "Нет действия " + str(button.name)):
		return false
	button.pressed.emit()
	return true


func _action(tab: int, index: int, id: String) -> bool:
	var skills = _progress._skills
	if not _press(skills._tabs[tab]) or not _press(skills._choices[index]):
		return false
	if not _check(skills.selected == id, "Неверная карточка " + id):
		return false
	if skills._actions[id].selected:
		return true
	if not _press(skills._preview) or not await _wait("progress"):
		return false
	if not _press(skills._commit) or not await _wait("progress"):
		return false
	return _check(skills._actions[id].selected, "Не подтверждено действие " + id)


func _prepare() -> bool:
	if not _check(_game.snapshot.wins == "0" and _game.snapshot.runs.is_empty(), "Нужна новая кампания"):
		return false
	_owner = _game.snapshot.hero_id
	# Цену двух исследований покрываем обычными победами и ручным разбором.
	for i in 13:
		if not _press(_home._buttons.begin) or not await _wait("map"):
			return false
		if _map.selection() != Vector2i(0, 0):
			if _map._all_paths.visible:
				if not _press(_map._all_paths) or not _check(_map._places.visible, "Не открыт выбор мест"):
					return false
				for key in [KEY_LEFT, KEY_ENTER]:
					for down in [true, false]:
						var event := InputEventKey.new()
						event.keycode = key
						event.pressed = down
						root.push_input(event,true)
			elif not _press(_map._nav._arrows[0]):
				return false
		if not _check(_map.selection() == Vector2i(0, 0) and _map._party.members() == [_owner], "Нужен первый путь соло"):
			return false
		if not _press(_map._depart) or not await _wait("fight"):
			return false
		if _fight._speed != 4 and not await _speed(4):
			return false
		if not await _wait("receipt") or not _check(int(_game.snapshot.wins) == i + 1, "Не подтверждена победа"):
			return false
		if i == 0:
			if not _press(_game.get_node("Receipt")._gear) or not await _wait("gear"):
				return false
			if not _press(_game.get_node("Gear")._equip) or not await _wait("gear"):
				return false
		if not await _go("home"):
			return false
	if not _press(_home._buttons.bag) or not await _wait("bag"):
		return false
	var bag = _game.get_node("Bag")
	if not _press(bag._mode) or not _press(bag._all) or not _press(bag._review) or not await _wait("bag"):
		return false
	if not _check(int(bag._offer.get("metal", 0)) >= 6, "Недостаточно свободных находок"):
		return false
	if not _press(bag._review) or not await _wait("bag") or not await _go("home"):
		return false
	if not _press(_home._buttons.progress) or not await _wait("progress") or not _press(_progress._lesson._all):
		return false
	if not await _action(0, 0, "training") or not await _action(0, 1, "guild_drill"):
		return false
	_progress._skills.leave()
	if not await _go("home") or not _press(_home._buttons.begin) or not await _wait("map"):
		return false
	var party = _map._party
	if not _press(_map.get_node("%Company")) or not _press(party._tabs[1]):
		return false
	if not _press(party._join) or not await _wait("map"):
		return false
	if not _check(_map._company.heroes.size() == 2, "Не принят второй герой"):
		return false
	_learner = _map._company.heroes[1].id
	party.leave()
	return await _go("home")


func _training() -> bool:
	if not _press(_home._buttons.progress) or not await _wait("progress"):
		return false
	var picker = _progress._lesson.heroes
	if not _check(picker.is_visible_in_tree() and picker.get_item_metadata(1) == _learner, "Недоступен выбор ученика"):
		return false
	picker.item_selected.emit(1)
	if not await _wait("progress") or not _check(_progress._view.hero_id == _learner, "Не выбран ученик"):
		return false
	if not _press(_progress._lesson._all) or not await _action(1, 0, "sweep"):
		return false
	_progress._skills.leave()
	if not _press(_progress._lesson._other) or not _press(_progress._milestones):
		return false
	var path = _progress._path
	for i in path._paths.size():
		if path._paths[i].id == "assault":
			path.selector.select(i)
			path.selector.item_selected.emit(i)
			break
	if not _check(path._step.path_id == "assault" and path._step.kind == "train", "Нет шага обучения"):
		return false
	if not _press(path._go) or not await _wait("map"):
		return false
	var party = _map._party
	var edit: Button = _map.get_node("%Company")
	if not _check(party.members() == [_owner] and _map._depart.disabled and _map._modes.disabled
			and edit.has_focus() and _map.get_node("%Message").text.contains(_progress._view.hero_name)
			and _game.snapshot.runs.is_empty(), "Карта должна сохранить соло и потребовать ученика"):
		return false
	if not _press(_map._back) or not await _wait("progress"):
		return false
	if not _check(path.is_visible_in_tree() and path._step.path_id == "assault" and _progress._view.hero_id == _learner,
			"Отмена должна вернуть рубеж того же героя"):
		return false
	if not _press(path._go) or not await _wait("map") or not _press(edit):
		return false
	if not _press(party._tabs[1]) or not _press(party._places[1]):
		return false
	party.leave()
	if not _check(party.members() == [_owner, _learner] and _game.snapshot.runs.is_empty(), "Нужен явный выбор пары"):
		return false
	if not _press(_map._depart) or not await _wait("fight"):
		return false
	var run: Dictionary = _fight._view.run
	return _check(run.slots == [_owner, _learner, "", "", ""] and _game._route_nodes.get(run.id, {}).get("hero_id") == _learner,
		"Поход должен сохранить ученика и места пары")
