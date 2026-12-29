extends SceneTree

# Свежая папка gl-studio-… с единственной меткой .gl-test. Только headless.
var game
var deadline := 0

class Errors extends Logger:
	var failed := false

	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify, error_type, _script_backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			failed = true

var errors := Errors.new()


# Только в проверках доводим показ до настоящего сигнала конца боя.
func _finish_first(page: Control) -> bool:
	if not _check(page._watching and page.receipt.first and page.receipt.wins==1, "ожидается показ одной победы"):
		return false
	page.field.frame=page.receipt.last.ticks+25
	page.field._simulate()
	await process_frame
	return _check(not page._first_playback and not page.labels.get_node("Done").disabled,"завершение показа боя")


func _initialize() -> void:
	OS.add_logger(errors)
	deadline = Time.get_ticks_msec() + 30000
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if errors.failed or Time.get_ticks_msec() > deadline:
		quit(1)
	return false


func _finalize() -> void:
	OS.remove_logger(errors)


func _check(ok: bool, clue: String) -> bool:
	if not ok:
		push_error("Двор · " + clue)
		quit(1)
	return ok


func _page(expected: String) -> bool:
	for i in 600:
		await process_frame
		if not game.last_error.is_empty():
			break
		if game.pending == "" and game.page == expected:
			await process_frame
			return true
		OS.delay_msec(2)
	return _check(false, "ожидали " + expected + ", получен " + game.page)


func _key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = down
		root.push_input(key, true)


func _click(button: Button) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = button.get_global_rect().get_center()
		event.pressed = down
		root.push_input(event, true)


func _wait_for_camera() -> bool:
	# Приближение и обратный путь от склада занимают время, а не заданное число кадров.
	var home = game.get_node("Home")
	var end := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < end:
		if home._zoom == home._target_zoom and home._panorama.travel == home.Panorama.Travel.IDLE:
			return _check(game.get_node("Outdoors").transform == home._panorama.view
					and home._entrances._camera == home._panorama.view, "камера и входы должны совпасть")
		await process_frame
	return _check(false, "камера не завершила движение")


func _return_to(button: Button) -> bool:
	_key(KEY_ESCAPE)
	if not await _page("home"):
		return false
	if button == game.get_node("Home")._entrances.store and not await _wait_for_camera():
		return false
	return _check(button.has_focus(), "Esc должен вернуть фокус к исходному входу")


func _through_gate(gate: Button) -> bool:
	if not await _page("chapters"): return false
	if not _check(game.get_node("Chapters").world.is_visible_in_tree(), "ворота должны открыть карту глав"): return false
	return await _return_to(gate)


func _forge(home: Control) -> bool:
	# Получаем доступ обычной вылазкой в изолированном профиле.
	_click(home._buttons.begin)
	if not await _page("map"): return false
	_click(game.get_node("Map")._depart)
	if not await _page("fight"): return false
	_key(KEY_4)
	if not _check(game.get_node("Fight")._speed == 4, "выбрана скорость ×4"): return false
	# Бой идёт в физическом времени. 600 кадров при 60 Гц дают прежний предел в 10 секунд.
	var finish := Time.get_ticks_msec() + 10000
	while game.page == "fight" and game.last_error.is_empty() and Time.get_ticks_msec() < finish:
		await process_frame
	if not _check(game.page != "fight", "вылазка не завершилась за 10 секунд"): return false
	if not await _page("receipt"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	var smith: Button = home._entrances.smith
	if not _check(smith.is_visible_in_tree(), "должен появиться вход в кузницу"): return false
	var before: Dictionary = game.snapshot.duplicate(true)
	_click(smith)
	if not await _page("gear"): return false
	var gear = game.get_node("Gear")
	_click(gear._slots[0])
	_click(gear._forge)
	if not await _page("forge"): return false
	_key(KEY_ESCAPE)
	if not await _page("gear") or not await _return_to(smith): return false
	return _check(game.snapshot == before, "просмотр кузницы не должен менять кампанию")


func _start() -> bool:
	var args := OS.get_cmdline_user_args()
	if not _check(args.size() == 1 and DisplayServer.get_name() == "headless", "режим проверки"):
		return false
	var dir := args[0].simplify_path()
	var folder := DirAccess.open(dir)
	if not _check(dir.is_absolute_path() and dir.get_file().begins_with("gl-studio-") and folder != null, "папка проверки"):
		return false
	folder.include_hidden = true
	if not _check(folder.get_directories().is_empty() and folder.get_files() == PackedStringArray([".gl-test"])
			and not folder.is_link(".gl-test"), "только новая тестовая папка"):
		return false
	game = load("res://studio/main.tscn").instantiate()
	game.studio_root = dir.path_join("r02-studio-v4")
	game.muted = true
	root.add_child(game)
	return await _page("home")


func _run() -> void:
	if not await _start(): return
	var home = game.get_node("Home")
	var yard = game.get_node("Outdoors")
	var doors = home._entrances
	var hero: String = game.snapshot.hero_id
	var initial: Vector2 = yard.transform.get_scale()
	_key(KEY_PLUS)
	_click(home._weather)
	if not await _wait_for_camera(): return
	var camera: Transform2D = yard.transform
	if not _check(home._zoom == 1.1 and camera.get_scale().is_equal_approx(initial * 1.1)
			and yard.weather == 1, "подготовка камеры"): return

	_key(KEY_A)
	var shifted: Transform2D = yard.transform
	if not _check(shifted.origin.x > camera.origin.x, "осмотр двора"): return
	camera = shifted
	_click(doors.store)
	if not _check(not home.shortcut_available(), "команды двора блокируются при входе"): return
	_key(KEY_ESCAPE)
	if not _check(home.shortcut_available() and yard.transform == camera and doors.store.has_focus(),
			"отмена входа должна вернуть позицию и фокус"): return
	_key(KEY_F3)
	if not _check(doors.gate.has_focus(), "F3 должен выделить вход в главы"): return
	_key(KEY_ENTER)
	if not await _through_gate(doors.gate): return
	_click(doors.store)
	if not await _page("bag") or not await _return_to(doors.store): return
	if not _check(game.snapshot.hero_id == hero and home.heroes.current.id == hero
			and yard.transform == camera and yard.weather == 1 and yard.location == 0,
			"после возврата должны сохраниться герой и вид двора"): return

	# Обратная последовательность ввода в узком окне. Главы временно меняют холст.
	root.size = Vector2i(740, 720)
	await process_frame
	var canvas := root.content_scale_size
	camera = yard.transform
	if not _check(home.size.y > 1200 and home._panorama.frame == home.size, "высота двора без полей"): return
	_click(doors.gate)
	if not await _through_gate(doors.gate): return
	if not _check(root.content_scale_size == canvas and yard.transform == camera,
			"главы должны вернуть холст и камеру двора"): return
	_key(KEY_LEFT)
	_key(KEY_ENTER)
	if not await _page("bag") or not await _return_to(doors.store): return
	root.size = Vector2i(1280, 720)
	await process_frame
	for op in ["gear", "progress", "trial"]:
		_click(home._buttons[op])
		if not await _page(op) or not await _return_to(home._buttons[op]): return
	if not await _forge(home): return
	print("GL_DESKTOP_ENTRY_OK")
	quit(0)
