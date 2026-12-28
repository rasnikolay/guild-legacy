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
	# studio_window проверяет сам HOME. Предки вне песочницы недоступны.
	var home := OS.get_environment("HOME")
	if home.is_empty() or home != home.simplify_path() or home != OS.get_environment("CFFIXED_USER_HOME"):
		return false
	if not home.begins_with("/private/tmp/") or home.get_file() != "sandbox" \
			or not home.get_base_dir().get_file().begins_with("tempo_entry-") \
			or folder != home.path_join("gl-studio-tempo_entry"):
		return false
	var sandbox := DirAccess.open(home)
	if sandbox == null or sandbox.is_link(folder):
		return false
	var studio := folder.path_join("r02-studio-v4")
	var directory := DirAccess.open(folder)
	if directory == null or directory.is_link(folder.path_join(".gl-test")) or directory.is_link(studio) \
			or not directory.file_exists(".gl-test"):
		return false
	directory.include_hidden = true
	if directory.get_files() != PackedStringArray([".gl-test"]):
		return false
	if not reopen:
		return directory.get_directories().is_empty()
	var copy := DirAccess.open(studio)
	return directory.get_directories() == PackedStringArray(["r02-studio-v4"]) and copy != null \
			and not copy.is_link(studio.path_join("studio-current.bin")) and copy.file_exists("studio-current.bin")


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


func _rates(fresh: int, cleared: int, won := false) -> bool:
	if not _check(_game.snapshot.has("runs") and _game.snapshot.runs.is_empty()
			and _game.snapshot.wins == ("1" if won else "0"), "Изменились победы или есть активный поход"):
		return false
	if not _check(_map.selection() == Vector2i(0, 0), "Нужен начальный маршрут"):
		return false
	var route: Dictionary = _map._routes[_map._selected]
	return _check(route.cleared == won and int(route.start_speed) == (cleared if won else fresh)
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


func _applied(speed: int) -> bool:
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
	if not _check(fight.accepts_pulse() and fight._speed == speed and int(fight._view.run.speed) == speed
			and not fight._view.run.paused and int(fight._view.route_id) == 0 and fight._room == 1,
			"Бой не принял стартовый темп ×%d начального маршрута" % speed):
		return false
	var before := int(fight._view.tick)
	await physics_frame
	return _check(_game.page == "fight" and int(fight._view.tick) == before + speed,
			"За один физический кадр ожидалось шагов боя: %d" % speed)


func _cleared_entry() -> bool:
	# Дожидаемся обычного итога на ×2. Второй поход нужен только до первого шага клиента.
	if not await _page("receipt"):
		return false
	if not _check(_game.snapshot.wins == "1" and _game.snapshot.runs.is_empty(),
			"Первая полная победа не подтверждена"):
		return false
	var retry: Button = _game.get_node("Receipt").get_node("%Retry")
	if not _check(retry.is_visible_in_tree() and not retry.disabled, "Нет возврата на карту из итога"):
		return false
	retry.pressed.emit()
	if not await _page("map") or not _rates(2, 4, true):
		return false
	return await _applied(4)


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
		if not _rates(2, 4) or not await _applied(2):
			return
		if not await _cleared_entry():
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
