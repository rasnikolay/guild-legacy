extends SceneTree

# Внешняя проверка только в оконной изоляции I с тестовым HOME и Dummy.
var _game
var _config_path := ""
var _expected := Vector2i.ZERO


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, clue: String) -> bool:
	if not condition:
		push_error(clue)
		quit(1)
	return condition


func _geometry() -> String:
	return "mode=%d native=%d content=%s native_size=%s frame=%s screen=%s usable=%s unfocusable=%s" % [
		root.mode, DisplayServer.window_get_mode(), root.size, DisplayServer.window_get_size(),
		root.get_size_with_decorations(), DisplayServer.screen_get_size(root.current_screen),
		DisplayServer.screen_get_usable_rect(root.current_screen), root.unfocusable]


func _fits() -> bool:
	var frame := Rect2i(root.get_position_with_decorations(), root.get_size_with_decorations())
	return DisplayServer.screen_get_usable_rect(root.current_screen).encloses(frame)


func _settled(full: bool) -> bool:
	var expected_mode := Window.MODE_FULLSCREEN if full else Window.MODE_WINDOWED
	var deadline := Time.get_ticks_msec() + 8000
	var since := 0
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var screen := DisplayServer.screen_get_size(root.current_screen)
		var fits := _fits() and root.size == _expected
		if full:
			# Строка меню и область камеры могут уменьшить высоту содержимого.
			fits = root.size.x >= screen.x - 2 and root.size.y >= screen.y * 0.9 and root.size != _expected
		if root.mode != expected_mode or DisplayServer.window_get_mode() != expected_mode or root.size != DisplayServer.window_get_size() or not fits:
			since = 0
			continue
		if since == 0:
			since = Time.get_ticks_msec()
		if Time.get_ticks_msec() - since > 650:
			print("GL_WINDOW_STABLE ", _geometry())
			return true
	return _check(false, "Не подтверждён размер после перехода · " + _geometry())


func _key(code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event,true)


func _recorded(full: bool) -> bool:
	var prefs := ConfigFile.new()
	return _check(prefs.load(_config_path) == OK and prefs.get_value("window","fullscreen",not full) == full
		and prefs.get_value("window","size",Vector2i.ZERO) == _expected, "Не сохранены режим и исходный размер")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var home := OS.get_environment("HOME")
	if not _check(args.size() == 2 and args[1] == "check" and home.begins_with("/private/tmp/gl-20261228-ui/window_entry-")
			and home.ends_with("/sandbox") and home == home.simplify_path() and home == OS.get_environment("CFFIXED_USER_HOME")
			and args[0] == home.path_join("gl-studio-window_entry") and DisplayServer.get_name() != "headless"
			and AudioServer.get_driver_name() == "Dummy", "Нужна оконная песочница window_entry"): return
	var dir := DirAccess.open(args[0])
	var parent := DirAccess.open(home)
	if not _check(dir != null and parent != null and not parent.is_link(args[0]), "Нет тестовой папки"): return
	dir.include_hidden = true
	if not _check(dir.get_directories().is_empty() and dir.get_files() == PackedStringArray([".gl-test"])
			and not dir.is_link(".gl-test"), "Нужна только метка"): return
	_config_path = args[0].path_join("studio-settings.cfg")
	_game = preload("res://studio/main.tscn").instantiate()
	_game.studio_root = args[0].path_join("r02-studio-v4")
	_game.restore_window = true
	_game.muted = true
	root.add_child(_game)
	var limit := Time.get_ticks_msec() + 8000
	while not _game.pending.is_empty() and Time.get_ticks_msec() < limit:
		await process_frame
	await create_timer(0.7).timeout
	var area := DisplayServer.screen_get_usable_rect(root.current_screen)
	print("GL_WINDOW_FIRST ", _geometry())
	if not _check(_game.page == "home" and _game.pending.is_empty() and root.mode == Window.MODE_WINDOWED and _fits()
			and root.size.x >= mini(area.size.x, int(area.size.y * 16.0 / 9.0)) * 0.85, "Первое окно не вписано в экран"): return
	var revision: String = _game.snapshot.revision
	_expected = Vector2i(mini(1280,root.size.x),mini(720,root.size.y))
	root.size = _expected
	if not await _settled(false): return
	var button: Button = _game.get_node("Home")._settings
	button.grab_focus()
	_key(KEY_ENTER)
	await process_frame
	var toggle: Button = _game.get_node("Settings/Panel/Fullscreen")
	if not _check(toggle.is_visible_in_tree(), "Не открыты настройки"): return
	toggle.grab_focus()
	_key(KEY_ENTER)
	if not await _settled(true) or not _recorded(true): return
	toggle.grab_focus()
	_key(KEY_ENTER)
	if not await _settled(false) or not _recorded(false): return
	_key(KEY_ESCAPE)
	await process_frame
	if not _check(button.has_focus() and _game.snapshot.revision == revision, "Настройки должны вернуть фокус без изменения кампании"): return
	print("GL_WINDOW_ENTRY_OK")
	quit(0)
