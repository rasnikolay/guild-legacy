extends SceneTree

# Внешний сценарий для двух процессов с одной тестовой папкой и одним PCK.
# Первый сохраняет обе настройки без отправки. Второй не меняет темп вручную.
var _game
var _map
var _deadline: int


func _initialize() -> void:
	_deadline = Time.get_ticks_msec() + 20000
	_run.call_deferred()


func _check(ok: bool, clue: String) -> bool:
	if not ok:
		push_error(clue)
		quit(1)
	return ok


func _isolated(folder: String, reopen: bool) -> bool:
	if not folder.begins_with("/") or folder != folder.simplify_path() or folder.get_file() != "gl-studio-tempo_entry":
		return false
	var studio := folder.path_join("r02-studio-v4")
	var parts: Array[String] = []
	var path := folder
	while path != path.get_base_dir():
		parts.push_front(path)
		path = path.get_base_dir()
	parts.append(folder.path_join(".gl-test"))
	parts.append(studio)
	for part in parts:
		var parent := DirAccess.open(part.get_base_dir())
		if parent == null or parent.is_link(part):
			return false
	var directory := DirAccess.open(folder)
	if directory == null or not directory.file_exists(".gl-test"):
		return false
	directory.include_hidden = true
	if directory.get_files() != PackedStringArray([".gl-test"]):
		return false
	if not reopen:
		return directory.get_directories().is_empty()
	var copy := DirAccess.open(studio)
	return directory.get_directories() == PackedStringArray(["r02-studio-v4"]) and copy != null \
			and not copy.is_link("studio-current.bin") and copy.file_exists("studio-current.bin")


func _page(expected: String) -> bool:
	for _frame in 1800:
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		await process_frame
		if _game.page == "blocked" or not _game.last_error.is_empty() or Time.get_ticks_msec() >= _deadline:
			break
		if _game.page == expected and _game.pending.is_empty():
			return true
	return _check(false, "Нет подтверждения экрана %s" % expected)


func _rates(fresh: int, cleared: int) -> bool:
	if not _check(_game.snapshot.has("runs") and _game.snapshot.runs.is_empty()
			and _game.snapshot.wins == "0", "Выбор темпа не должен отправлять отряд"):
		return false
	if not _check(_map.selection() == Vector2i(0, 0), "Нужен начальный маршрут"):
		return false
	var route: Dictionary = _map._routes[_map._selected]
	return _check(not route.cleared and int(route.start_speed) == fresh
			and int(_map._tempo.new_speed) == fresh and int(_map._tempo.cleared_speed) == cleared
			and _map._rates[0].get_selected_id() == fresh and _map._rates[1].get_selected_id() == cleared,
			"Выбор на карте и сохранённые стартовые темпы расходятся")


func _choose(which: int, speed: int) -> bool:
	var button: OptionButton = _map._rates[which]
	var index := button.get_item_index(speed)
	if not _check(button.is_visible_in_tree() and not button.disabled and index >= 0,
			"Недоступен выбор стартового темпа"):
		return false
	button.select(index)
	button.item_selected.emit(index)
	if not _check(_game.pending == "set_tempo", "Карта не отправила настройку"):
		return false
	return await _page("map")


func _applied() -> bool:
	if not _check(_map._depart.is_visible_in_tree() and not _map._depart.disabled,
			"Отправка недоступна после повторного входа"):
		return false
	_map._depart.pressed.emit()
	if not await _page("fight"):
		return false
	var fight = _game.get_node("Fight")
	# Между двумя сигналами physics_frame клиент сам вызывает ровно один pulse.
	# Не вызываем мост вручную и не меняем темп или паузу после отправки.
	await physics_frame
	if not _check(fight.accepts_pulse() and fight._speed == 2 and int(fight._view.run.speed) == 2
			and not fight._view.run.paused, "Бой не принял стартовый темп нового маршрута"):
		return false
	var before := int(fight._view.tick)
	await physics_frame
	return _check(_game.page == "fight" and int(fight._view.tick) == before + 2,
			"Один шаг клиента должен продвинуть бой на два шага")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(args.size() == 2 and args[1] in ["play", "reopen"], "Нужны папка и этап проверки"):
		return
	var reopen := args[1] == "reopen"
	if not _check(_isolated(args[0], reopen), "Нужна отдельная отмеченная папка нужного этапа"):
		return
	var packed := load("res://studio/main.tscn") as PackedScene
	if not _check(packed != null, "Не найдена основная сцена"):
		return
	_game = packed.instantiate()
	_game.muted = true
	_game.studio_root = args[0].path_join("r02-studio-v4")
	root.add_child(_game)
	if not await _page("home"):
		return
	_map = _game.get_node("Map")
	_game._navigate("begin")
	if not await _page("map"):
		return
	if reopen:
		if not _rates(2, 4) or not await _applied():
			return
	else:
		if not _rates(1, 2) or not await _choose(0, 2):
			return
		if not _rates(2, 2) or not await _choose(1, 4):
			return
		if not _rates(2, 4):
			return
	_game.queue_free()
	await process_frame
	await process_frame
	print("GL_TEMPO_ENTRY_REOPEN_OK" if reopen else "GL_TEMPO_ENTRY_PLAY_OK")
	quit(0)
