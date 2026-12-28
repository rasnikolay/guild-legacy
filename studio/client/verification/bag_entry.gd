extends SceneTree

# Внешний сценарий для PCK. Запускать только внутри проверенной песочницы.
var _game
var _deadline := 0


func _initialize() -> void:
	_deadline = Time.get_ticks_msec() + 20000
	_run.call_deferred()


func _require(ok: bool, clue: String) -> bool:
	if not ok:
		push_error(clue)
		quit(1)
	return ok


func _page(expected: String) -> bool:
	for frame in 1800:
		if Time.get_ticks_msec() >= _deadline or _game.page == "blocked" or not _game.last_error.is_empty():
			break
		if _game.page == expected and _game.pending.is_empty():
			for step in 12:
				await process_frame
			return _require(_game.page == expected and _game.pending.is_empty() and _game.last_error.is_empty(),
				"Экран должен остаться доступным после перехода")
		OS.delay_msec(2)
		await process_frame
	return _require(false, "Не открылся экран " + expected)


func _click(button: Button) -> bool:
	if not _require(button.is_visible_in_tree() and not button.disabled, "Кнопка двора должна быть доступна"):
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


func _pictures(screen, shown: bool) -> bool:
	var count := 0
	for card in screen._cards:
		var loaded: bool = card.get_node("Picture").texture != null
		if loaded != (shown and card.is_visible_in_tree()):
			return false
		if loaded:
			count += 1
	return (screen._nav._picture.texture != null) == (shown and screen._nav.visible) and (not shown or count in [1, 2, 3])


# Отдельные снимки проверяют только сопоставление. Данные кампании не меняются.
func _sources() -> bool:
	const Series := preload("res://r02/bag/series.gd")
	var row := {"id":"7", "assignment_id":"7", "attempt_id":"8", "title":"А",
		"slots":["2", "", "", "", ""], "income":{"cycles":"1", "wins":"1", "recent_ids":["41"]}}
	var saved := Series.report(row)
	row.income = {"cycles":"2", "wins":"2", "recent_ids":["41","43"]}
	row.attempt_id = "9"
	var home := {"runs":[row]}
	var group := {"assignment_id":"7", "attempt_id":"9", "slots":row.slots.duplicate(),
		"recent_ids":["41","43"], "cycles":"2", "total":"2", "title":"А"}
	var groups := [{"assignment_id":"6", "recent_ids":["42"], "title":"Б", "total":"1"}, group]
	var current := Series.resolve(saved, home, groups)
	if not _require(current.get("ids") == ["41","43"] and saved.ids == ["41"] and saved.item == "41",
			"Новые номера должны оставаться отдельно от прежней выборки"): return false
	group.slots = ["", "2", "", "", ""]
	return _require(Series.resolve(saved, home, groups).is_empty(), "После перестановки нельзя использовать прежний источник")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _require(args.size() == 1 and DisplayServer.get_name() == "headless", "Нужна изолированная проверка"):
		return
	var folder := args[0].simplify_path()
	if not _require(folder.begins_with("/private/tmp/gl-20261228-080050/") and folder.get_file() == "gl-studio-bag"
			and folder.get_base_dir() == OS.get_environment("HOME"), "Нужна отдельная папка проверки"):
		return
	var campaign := DirAccess.open(folder)
	if not _require(campaign != null, "Не найдена папка проверки"):
		return
	campaign.include_hidden = true
	if not _require(campaign.get_directories().is_empty() and campaign.get_files() == PackedStringArray([".gl-test"])
			and not campaign.is_link(".gl-test"), "Нужна новая тестовая папка с единственным маркером"):
		return
	var packed: PackedScene = load("res://studio/main.tscn")
	if not _require(packed != null, "Не загружена обычная сцена"):
		return
	_game = packed.instantiate()
	_game.muted = true
	_game.studio_root = folder.path_join("r02-studio-v4")
	root.add_child(_game)
	if not await _page("home"): return
	var home = _game.get_node("Home")
	var bag = _game.get_node("Bag")
	if not _click(home._buttons.bag): return
	if not await _page("bag"): return
	var focus := root.gui_get_focus_owner()
	if not _require(bag.is_visible_in_tree() and bag._stage.visible and not bag._batch and bag._offer.is_empty()
			and focus != null and bag.is_ancestor_of(focus), "Один клик должен открыть обычную сумку с фокусом"):
		return
	_tap(KEY_ESCAPE)
	if not await _page("home"): return
	if not _require(home._buttons.bag.has_focus(), "Esc должен вернуть фокус к сумке"): return
	var screen = _game.get_node("Map")
	if not _click(home._buttons.begin): return
	if not await _page("map"): return
	var selected: Vector2i = screen.selection()
	if not _require(_pictures(screen,true), "Картины нужны только видимым строкам"): return
	if not _click(screen._all_paths): return
	await process_frame
	if not _require(screen._places.visible and screen._places._pins.size() == 1, "На старте доступно одно место"): return
	_tap(KEY_RIGHT)
	_tap(KEY_ESCAPE)
	if not _require(not screen._places.visible and screen._all_paths.has_focus()
			and screen.selection() == selected and _pictures(screen,true), "Осмотр должен сохранить выбор и фокус"): return
	_tap(KEY_ESCAPE)
	if not await _page("home"): return
	if not _require(_pictures(screen, false), "После выхода осталась ссылка на картину"): return
	if not _click(home._buttons.begin): return
	if not await _page("map"): return
	if not _require(screen.selection() == selected and _pictures(screen, true),
			"Должны восстановиться выбор и картины"): return
	_tap(KEY_ESCAPE)
	if not await _page("home"): return
	if not _sources(): return
	print("GL_BAG_ENTRY_OK")
	quit(0)
