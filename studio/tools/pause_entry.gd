extends SceneTree

# Внешний сценарий, остаётся за пределами проекта и ZIP.
var _game
var _fight
var _deadline: int


func _initialize() -> void:
	_deadline = Time.get_ticks_msec() + 19000
	_run.call_deferred()


func _check(ok: bool, clue: String) -> bool:
	if not ok:
		push_error(clue)
		quit(1)
	return ok


func _wait(page: String) -> bool:
	while Time.get_ticks_msec() < _deadline:
		await process_frame
		if _game.page == "blocked" or not _game.last_error.is_empty():
			break
		if _game.page == page and _game.pending.is_empty():
			return true
		if not _game.pending.is_empty():
			OS.delay_msec(2)
	return _check(false, "Экран не подтверждён: " + page)


func _point() -> Array:
	return [_fight._run_id, int(_fight._room), int(_fight._view.tick), int(_fight._view.hero_hp),
			int(_fight._speed), int(_fight._resume)]


func _play(note: String) -> void:
	_game._navigate("begin")
	if not await _wait("map"):
		return
	_game.get_node("Map")._depart.pressed.emit()
	if not await _wait("fight"):
		return
	_fight._hud.speed_requested.emit(4)
	if not await _wait("fight") or not _check(_fight._speed == 4, "Не принят темп"):
		return
	while int(_fight._view.tick) < 48 and Time.get_ticks_msec() < _deadline:
		await physics_frame
	_fight._hud.speed_requested.emit(0)
	if not _check(_game.pending == "set_run_tempo" and _fight._speed == 0
			and int(_fight._view.tick) >= 48, "Нет ожидающей записи паузы"):
		return
	var out := FileAccess.open(note, FileAccess.WRITE)
	if not _check(out != null, "Не записана контрольная точка"):
		return
	out.store_var(_point())
	out.close()
	# Обычное закрытие в момент принятого запроса. Ждём и запись, и отсоединение моста.
	_game._quit()
	while not _game._closing and Time.get_ticks_msec() < _deadline:
		OS.delay_msec(2)
		await process_frame
	if _check(_game._closing and _game._bridge == null and _game.pending.is_empty()
			and _game.last_error.is_empty(), "Выход не дождался сохранения"):
		print("GL_PAUSE_ENTRY_PLAY_OK")


func _reopen(note: String) -> void:
	var source := FileAccess.open(note, FileAccess.READ)
	if not _check(source != null and _game.snapshot.runs.size() == 1, "Не найден поход"):
		return
	var expected: Variant = source.get_var(false)
	source.close()
	_game.get_node("Home").runs.buttons[0].pressed.emit()
	if not await _wait("fight"):
		return
	for i in 4:
		await physics_frame
	if not _check(_point() == expected and _fight._speed == 0 and _fight._resume == 4,
			"После открытия изменился зал, шаг, здоровье или темп"):
		return
	_fight._hud.speed_requested.emit(4)
	if not await _wait("receipt"):
		return
	var first: Dictionary = _game.get_node("Receipt")._attempt.duplicate(true)
	var home: Dictionary = _game.snapshot.duplicate(true)
	if not _check(home.wins == "1" and home.gold == "5" and home.metal == "2"
			and first.members.size() == 1 and str(first.members[0].xp) == "25"
			and not str(first.find_id).is_empty(), "Состав первой выдачи изменился"):
		return
	_game._navigate("home")
	if not await _wait("home"):
		return
	_game._read_report(expected[0])
	if not await _wait("receipt"):
		return
	var again: Dictionary = _game.get_node("Receipt")._attempt
	if not _check(again.find_id == first.find_id and again.members[0].xp == first.members[0].xp
			and _game.snapshot.wins == home.wins and _game.snapshot.gold == home.gold
			and _game.snapshot.metal == home.metal and _game.snapshot.revision == home.revision,
			"Повторный просмотр изменил выдачу"):
		return
	_game.queue_free()
	await process_frame
	await process_frame
	print("GL_PAUSE_ENTRY_REOPEN_OK")
	quit(0)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var home := OS.get_environment("HOME")
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 2
			and home.begins_with("/private/tmp/gl-20261228-080050/pause_entry-")
			and home == home.simplify_path() and home == OS.get_environment("CFFIXED_USER_HOME")
			and args[0] == home.path_join("gl-studio-pause_entry")
			and args[1] in ["play", "reopen"] and FileAccess.file_exists(args[0].path_join(".gl-test")),
			"Нужен изолированный каталог"):
		return
	var note := home.path_join("point.dat")
	var folder := args[0].path_join("r02-studio-v4")
	var sandbox := DirAccess.open(home)
	var case_dir := DirAccess.open(args[0])
	if not _check(sandbox != null and case_dir != null and not sandbox.is_link(args[0])
			and not case_dir.is_link(folder) and not sandbox.is_link(note)
			and not case_dir.is_link(args[0].path_join(".gl-test")), "Недопустимая ссылка"):
		return
	var reopen := args[1] == "reopen"
	if not _check(FileAccess.file_exists(note) == reopen and DirAccess.dir_exists_absolute(folder) == reopen,
			"Несогласованный этап"):
		return
	var scene := load("res://studio/main.tscn") as PackedScene
	_game = scene.instantiate()
	_game.studio_root = folder
	_game.muted = true
	root.add_child(_game)
	if not await _wait("home"):
		return
	_fight = _game.get_node("Fight")
	if reopen:
		await _reopen(note)
	else:
		await _play(note)
