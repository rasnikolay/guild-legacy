extends "res://verification/desktop_entry.gd"

# Все переходы проходят в одной новой учебной кампании. Настройку меняет
# только кнопка в меню, сохранённый результат читаем отдельным ConfigFile.
var _campaign := ""
var _path := ""
var _changes := []
var _failures := PackedStringArray()


func _result(label: String, ok: bool) -> void:
	if not ok:
		_failures.append(label)
	print("GL_MOTION_", label, "_OK" if ok else "_FAIL")


func _snapshot() -> bool:
	return not game.snapshot.has("reduced_motion") and game.snapshot.get("campaign_id") == _campaign


func _yard(reduced: bool, stage: String) -> void:
	var outdoors = game.get_node("Outdoors")
	_result(stage + "_SKY", outdoors.sky.reduced == reduced)
	_result(stage + "_RESIDENTS", outdoors.get_node("Residents").reduced_motion == reduced)
	_result(stage + "_ENTRANCES", game.get_node("Home")._entrances.reduced_motion == reduced)
	_result(stage + "_SNAPSHOT", _snapshot())


func _stored(reduced: bool) -> bool:
	var saved := ConfigFile.new()
	var folder := DirAccess.open(_path.get_base_dir())
	if folder == null or folder.is_link(_path.get_file()) or game._preferences._path != _path:
		return false
	if saved.load(_path) != OK or not saved.has_section_key("window", "reduced_motion"):
		return false
	var value: Variant = saved.get_value("window", "reduced_motion", null)
	return value is bool and value == reduced


func _toggle(reduced: bool, stage: String) -> bool:
	var home = game.get_node("Home")
	var menu = game._settings
	var before: Dictionary = game.snapshot.duplicate(true)
	_changes.clear()
	_click(home._settings)
	if not _check(menu.is_visible_in_tree() and menu._back.has_focus(), "должны открыться настройки"):
		return false
	_click(menu._display)
	_key(KEY_TAB)
	_key(KEY_RIGHT)
	if not _check(menu._motion.has_focus(), "на вкладке «Экран» должен быть доступен переключатель"):
		return false
	_result(stage + "_BEFORE", menu._motion.button_pressed != reduced and _changes.is_empty())
	_key(KEY_ENTER)
	_result(stage + "_CHANGED", _changes == [reduced] and menu.reduced_motion == reduced)
	_yard(reduced, stage + "_EDIT")
	_result(stage + "_UNCHANGED", game.snapshot == before)
	_key(KEY_ESCAPE)
	if not _check(not menu.visible and home._settings.has_focus() and game.pending.is_empty(),
			"Esc должен вернуть фокус во двор без запроса кампании"):
		return false
	_result(stage + "_STORED", _stored(reduced))
	_result(stage + "_CLOSE_SNAPSHOT", game.snapshot == before)
	_yard(reduced, stage)
	return true


func _opening(panel: Control, reduced: bool) -> bool:
	# Проверяем первый кадр до следующего process_frame.
	return panel.is_visible_in_tree() and panel.reduced_motion == reduced and (
			(not panel.is_processing() and panel.modulate.a == 1.0) if reduced
			else (panel.is_processing() and panel.modulate.a < 1.0))


func _gear(reduced: bool, stage: String) -> bool:
	var entry: Button = game.get_node("Home")._buttons.gear
	_click(entry)
	if not await _page("gear"): return false
	var gear = game.get_node("Gear")
	_result(stage + "_GEAR", gear._reduced_motion == reduced)
	_result(stage + "_GEAR_SNAPSHOT", _snapshot())
	_click(gear._fit_menu)
	_result(stage + "_FITTING", _opening(gear._fitting, reduced))
	if not _check(gear._goal.has_focus(), "подбор должен открыться с фокусом на цели"):
		return false
	_key(KEY_ENTER)
	_result(stage + "_CHOICE", _opening(gear._choice, reduced))
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	if not _check(gear._fit_menu.has_focus(), "закрытие обоих списков должно вернуть фокус к подбору"):
		return false
	return await _return_to(entry)


func _bag(reduced: bool, stage: String) -> bool:
	var entry: Button = game.get_node("Home")._buttons.bag
	_click(entry)
	if not await _page("bag"): return false
	_result(stage + "_BAG", game.get_node("Bag")._reduced_motion == reduced)
	_result(stage + "_BAG_SNAPSHOT", _snapshot())
	if not await _return_to(entry): return false
	return await _wait_for_camera()


func _progress(reduced: bool, stage: String) -> bool:
	var school: Button = game.get_node("Home")._entrances.school
	_click(school)
	_result(stage + "_SHADE", game._covering != reduced and game.get_node("Shade").visible != reduced)
	if not await _page("progress"): return false
	var progress = game.get_node("Progress")
	var lesson = progress._lesson
	var belt = progress._battle_set
	var circle = progress._circle
	_click(lesson._battle)
	_result(stage + "_BOOK", belt.is_visible_in_tree() and belt._slots[0].has_focus()
			and belt._slots[0].reduced_motion == reduced and (belt.modulate == Color.WHITE) == reduced)
	_click(belt._slots[4])
	_result(stage + "_SLOT", belt._slots[4].has_focus() and belt._place == 4
			and belt._slots[4].is_processing() != reduced)
	_key(KEY_ESCAPE)
	_result(stage + "_RETURN", not belt.visible and belt.modulate == Color.WHITE and lesson._battle.has_focus())
	_click(lesson._circle)
	if not await _page("progress"): return false
	if not _check(circle.is_visible_in_tree(), "должен открыться круг"): return false
	circle._select(53)
	_result(stage + "_CIRCLE", circle._orbit.is_processing() != reduced
			and (circle._card.modulate == Color.WHITE) == reduced)
	_click(circle._summary)
	_result(stage + "_SUMMARY", circle._screen.visible and (circle._screen.modulate == Color.WHITE) == reduced)
	_key(KEY_ESCAPE)
	for i in 50: await process_frame
	_result(stage + "_REST", circle._screen.modulate == Color.WHITE and circle._card.modulate == Color.WHITE
			and not circle._orbit.is_processing() and progress._reveal.target == null)
	_key(KEY_ESCAPE)
	_result(stage + "_CLOSE", not circle.visible and lesson._circle.has_focus())
	_result(stage + "_FIGHT", game.get_node("Fight")._reduced_motion == reduced)
	if not await _return_to(school): return false
	return await _wait_for_camera()


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/") and AudioServer.get_driver_name() == "Dummy",
			"нужен изолированный HOME и Dummy"): return
	if not await _start(): return
	_campaign = game.snapshot.campaign_id
	_path = OS.get_cmdline_user_args()[0].simplify_path().path_join("studio-settings.cfg")
	if not _check(not _campaign.is_empty() and game._preferences._path == _path and not FileAccess.file_exists(_path),
			"нужна новая кампания без сохранённых настроек"): return
	game._settings.changed.connect(func():
		_changes.append(game._preferences.config.get_value("window", "reduced_motion", null)))
	_yard(false, "DEFAULT")
	for reduced in [true, false]:
		var stage := "ON" if reduced else "OFF"
		if not _toggle(reduced, stage): return
		if not await _gear(reduced, stage): return
		_yard(reduced, stage + "_FROM_GEAR")
		if not await _bag(reduced, stage): return
		_yard(reduced, stage + "_FROM_BAG")
		if not await _progress(reduced, stage): return
		_yard(reduced, stage + "_FROM_PROGRESS")
	if not _check(_failures.is_empty(), "передача настройки движения · " + ", ".join(_failures)): return
	print("GL_MOTION_ENTRY_OK")
	quit(0)
