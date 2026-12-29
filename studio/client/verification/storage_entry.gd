extends SceneTree

# Внешний сценарий для PCK. Оба прохода используют одну синтетическую кампанию.
var _game
var _deadline: int
var _commands := []


func _initialize() -> void:
	_deadline = Time.get_ticks_msec() + 90000
	_run.call_deferred()


func _check(ok: bool, clue: String) -> bool:
	if not ok:
		push_error(clue)
		quit(1)
	return ok


func _wait(page: String, refused := false) -> bool:
	while Time.get_ticks_msec() < _deadline:
		await process_frame
		if _game.page == "blocked":
			break
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		elif _game.page == page:
			for frame in 15:
				await process_frame
			return _check(_game.page == page and _game.pending.is_empty() and _game.last_error.is_empty() != refused,
				"Не подтверждён переход · " + page)
	return _check(false, "Недоступен экран · " + page)


func _click(button: Button) -> bool:
	if not _check(button.is_visible_in_tree() and not button.disabled, "Недоступно действие " + str(button.name)):
		return false
	var move := InputEventMouseMotion.new()
	move.position = button.get_global_rect().get_center()
	root.push_input(move, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = move.position
		event.pressed = pressed
		root.push_input(event, true)
	return true


func _held(metal: int) -> bool:
	var state: Dictionary = _game.snapshot
	return _check(state.get("storage_hold") == true and not state.get("away_pending", false)
		and state.gold == "5" and state.metal == str(metal) and state.runs.size() == 1
		and state.runs[0].id == "2" and int(state.runs[0].tick) == 196 and int(state.runs[0].room) == 3
		and int(state.runs[0].speed) == 1 and not state.runs[0].paused
		and not state.reports.any(func(row): return row.id == "2"), "Ожидалась остановка до единственной выплаты")


func _release(home, count: int) -> void:
	if not _held(2) or not _check(home._buttons.bag.has_focus(), "Первой должна быть доступна сумка"): return
	if not _click(home._buttons.begin) or not await _wait("home", true) or not _held(2): return
	if not _click(home._buttons.bag) or not await _wait("bag") or not _held(2): return
	var bag = _game.get_node("Bag")
	bag.requested.connect(func(request): _commands.append(request.duplicate(true)))
	bag._slot.select(3)
	bag._slot.item_selected.emit(3)
	await process_frame
	if not _click(bag._mode) or not _click(bag._all): return
	if not _check(bag._chosen.size() == count and _commands.is_empty(), "Нужно выбрать только свободные перчатки"): return
	for id in bag._chosen:
		var row: Dictionary = bag._rows[id]
		if not _check(int(row.slot) == 2 and row.can_salvage and not row.pinned and int(row.metal) == 1
				and row.rank == "+0" and row.color == "#c6cfd3", "Строка не подходит для проверки"): return
	if not _click(bag._review) or not await _wait("bag") or not _held(2): return
	if not _check(_commands.size() == 1 and _commands[0].op == "salvage_preview"
			and _commands[0].ids.size() == count and int(bag._offer.get("count", 0)) == count
			and int(bag._offer.metal) == count and bag._back.has_focus(), "Не подтверждена проверка цены без оплаты"): return
	var token: String = bag._offer.key
	if not _click(bag._review) or not await _wait("bag") or not _held(2 + count): return
	if not _check(_commands.size() == 2 and _commands.back() == {"op":"confirm", "key":token}
			and bag._offer.is_empty() and _commands[0].ids.all(func(id): return not bag._rows.has(id)),
			"Должен быть один разбор именно просмотренной партии"): return
	if not _click(bag._back) or not await _wait("home") or not _held(2 + count): return
	print("GL_STORAGE_RELEASE_OK")
	quit(0)


func _reopen(home, count: int) -> void:
	if not _held(2 + count): return
	var wins := int(_game.snapshot.wins)
	if not _click(home._buttons.begin): return
	while Time.get_ticks_msec() < _deadline:
		await process_frame
		if _game.page != "home" or not _game.last_error.is_empty():
			break
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		elif _game.snapshot.runs.is_empty():
			for frame in 30:
				await process_frame
			var state: Dictionary = _game.snapshot
			var reports: Array = state.reports.filter(func(row): return row.id == "2")
			if not _check(state.storage_hold == false and state.runs.is_empty() and _game.pending.is_empty()
				and state.gold == "10" and int(state.wins) == wins + 1 and reports.size() == 1 and reports[0].won,
				"Ожидались одна победа и одна выплата"): return
			print("GL_STORAGE_REOPEN_OK")
			quit(0)
			return
	_check(false, "После явного продолжения нет подтверждённого итога")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var home := OS.get_environment("HOME")
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 3 and args[1] in ["release", "reopen"]
			and args[2] == "128" and home.begins_with("/private/tmp/gl-20261228-080050/storage_entry-")
			and home.ends_with("/sandbox") and home == home.simplify_path() and home == OS.get_environment("CFFIXED_USER_HOME")
			and args[0] == home.path_join("gl-studio-storage_entry"), "Нужна проверенная изоляция"): return
	var work := DirAccess.open(home)
	var campaign := DirAccess.open(args[0])
	if not _check(work != null and campaign != null and not work.is_link(args[0]), "Недоступна тестовая папка"): return
	var folder := args[0].path_join("r02-studio-v4")
	if not _check(campaign.file_exists(".gl-test") and not campaign.is_link(args[0].path_join(".gl-test"))
			and not campaign.is_link(folder), "Нужны метка и тестовая основа"): return
	var profile := DirAccess.open(folder)
	if not _check(profile != null and profile.file_exists("studio-current.bin"), "Нужна тестовая запись"): return
	profile.include_hidden = true
	for file in profile.get_files():
		if not _check(not profile.is_link(folder.path_join(file)), "Ссылки не разрешены"): return
	for directory in profile.get_directories():
		if not _check(not profile.is_link(folder.path_join(directory)), "Ссылки не разрешены"): return
	var scene := load("res://studio/main.tscn") as PackedScene
	if not _check(scene != null, "Не загружена обычная сцена"): return
	_game = scene.instantiate()
	_game.studio_root = folder
	_game.muted = true
	root.add_child(_game)
	if not await _wait("home"): return
	if args[1] == "release":
		await _release(_game.get_node("Home"), int(args[2]))
	else:
		await _reopen(_game.get_node("Home"), int(args[2]))
