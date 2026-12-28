extends SceneTree

# Внешний сценарий для PCK. Только свежая кампания в проверенной песочнице.
var _game
var _deadline: int
var _starts: Array[Dictionary] = []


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
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		elif _game.page == page:
			for frame in 14:
				await process_frame
			return _check(_game.page == page and _game.pending.is_empty() and _game.last_error.is_empty(),
				"Переход не завершён: " + page)
	return _check(false, "Не открыт экран " + page)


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


func _tap(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = pressed
		root.push_input(event, true)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var home := OS.get_environment("HOME")
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 2 and args[1] == "check"
			and home.begins_with("/private/tmp/gl-20261228-080050/focus_entry-") and home.ends_with("/sandbox")
			and home == home.simplify_path() and home == OS.get_environment("CFFIXED_USER_HOME")
			and args[0] == home.path_join("gl-studio-focus_entry"), "Нужна изолированная проверка"):
		return
	var work := DirAccess.open(home)
	var campaign := DirAccess.open(args[0])
	if not _check(work != null and campaign != null and not work.is_link(args[0]), "Недоступен тестовый каталог"):
		return
	campaign.include_hidden = true
	if not _check(campaign.get_directories().is_empty() and campaign.get_files() == PackedStringArray([".gl-test"])
			and not campaign.is_link(args[0].path_join(".gl-test")), "В каталоге нужна только метка проверки"):
		return
	var scene := load("res://studio/main.tscn") as PackedScene
	if not _check(scene != null, "Не загружена обычная сцена"): return
	_game = scene.instantiate()
	_game.studio_root = args[0].path_join("r02-studio-v4")
	_game.muted = true
	root.add_child(_game)
	if not await _wait("home"): return
	if not _check(_game.snapshot.wins == "0", "Нужна новая кампания"): return
	var yard = _game.get_node("Home")
	var screen = _game.get_node("Map")
	screen.party_requested.connect(func(request: Dictionary):
		if request.op == "depart":
			_starts.append(request.duplicate(true))
	)
	if not _click(yard._buttons.begin) or not await _wait("map"): return
	var slots: Array = screen._party.slots.duplicate()
	var modes: MenuButton = screen._modes
	if not _check(modes.is_visible_in_tree() and not modes.disabled and not modes.get_popup().is_item_disabled(0),
			"Нужно доступное меню отправки"): return
	# Активируем штатные пункты меню без открытия системного окна.
	modes.get_popup().id_pressed.emit(1)
	await process_frame
	if not _check(screen._repeat._back.has_focus(), "Условия должны открыться на отмене"): return
	_tap(KEY_ESCAPE)
	await process_frame
	if not _check(not screen._repeat.visible and modes.has_focus(), "Esc должен вернуть фокус к режимам"): return
	var party: Button = screen.get_node("%Company")
	if not _click(party): return
	await process_frame
	if not _check(screen._party._tabs[0].has_focus(), "В отряде должен быть выбран основатель"): return
	_tap(KEY_ESCAPE)
	await process_frame
	if not _check(not screen._party.visible and party.has_focus() and screen._party.slots == slots
			and _starts.is_empty() and _game.snapshot.runs.is_empty(), "Отмена должна сохранить отряд без отправки"): return
	modes.get_popup().id_pressed.emit(0)
	if not await _wait("home"): return
	if not _check(_starts.size() == 1 and _starts[0].slots == slots and _starts[0].get("background", false)
			and not _starts[0].get("repeat", false) and not _starts[0].get("away", false)
			and _game.snapshot.runs.size() == 1, "Нужна единственная фоновая отправка без повтора"): return
	var run: Dictionary = _game.snapshot.runs[0]
	if not _check(run.slots == slots and int(run.speed) == 2 and not run.paused and yard._buttons.begin.has_focus(),
			"Во дворе нужны тот же строй, фон ×2 и фокус на маршруте"): return
	print("GL_FOCUS_ENTRY_CHECK_OK")
	quit(0)
