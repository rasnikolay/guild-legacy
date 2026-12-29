extends "res://verification/desktop_entry.gd"

const Keys := preload("res://studio/shortcuts.gd")

func _letter(letter: String, physical: Key = KEY_NONE) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.unicode = letter.unicode_at(0)
		key.keycode = key.unicode as Key
		key.physical_keycode = physical
		key.pressed = down
		root.push_input(key, true)


func _blocked() -> bool:
	var original: String = game.page
	for code in [KEY_I, KEY_M, KEY_P]:
		_key(code)
		if not _check(game.page == original and game.pending == "", "переход при открытом окне"): return false
	return true


func _editing() -> bool:
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_I
	for option in ["ctrl_pressed", "meta_pressed", "alt_pressed", "shift_pressed", "echo"]:
		key.set(option, true)
		if not _check(Keys.route(key, root).is_empty(), "отдельная клавиша ввода " + option): return false
		key.set(option, false)
	var text := LineEdit.new()
	root.add_child(text)
	text.grab_focus()
	var safe := Keys.route(key, root).is_empty()
	root.remove_child(text)
	text.free()
	return _check(safe, "буква в поле ввода")


func _dialogs(home) -> bool:
	_click(home._settings)
	var settings = game._settings
	if not _check(settings.is_visible_in_tree(), "открытие настроек") or not _blocked(): return false
	_key(KEY_TAB)
	_key(KEY_ENTER)
	await process_frame
	if not _check(settings._help.is_visible_in_tree(), "справка об управлении") or not _blocked(): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	await process_frame
	_click(home._menu)
	if not _check(home._sheet.visible, "меню двора") or not _blocked(): return false
	_key(KEY_ESCAPE)
	_key(KEY_F2)
	if not _check(home._briefing.visible, "карточка героя") or not _blocked(): return false
	_key(KEY_ESCAPE)
	return _check(home.shortcut_available(), "снова во дворе")


func _enter(key: Key, expected: String) -> bool:
	_key(key)
	return await _page(expected)


func _back_to_map() -> bool:
	var road = game.get_node("Chapters")
	var before: Dictionary = game.snapshot.duplicate(true)
	if not await _enter(KEY_M, "chapters"): return false
	for lands in [false, true]:
		if lands: _click(road.world.get_node("Lands"))
		for code in [KEY_P, KEY_I]:
			if not await _enter(code, "progress" if code == KEY_P else "bag"): return false
			if not await _enter(KEY_ESCAPE, "chapters"): return false
			if not _check(road.world.is_visible_in_tree() and not road.board.visible and road.world.showing_lands == lands,
					"Esc возвращает на исходный слой карты после " + OS.get_keycode_string(code)): return false
	if not await _enter(KEY_ESCAPE, "home") or not await _wait_for_camera(): return false
	return _check(game.snapshot == before, "возврат на карту не меняет кампанию")


func _routes() -> bool:
	var home = game.get_node("Home")
	var road = game.get_node("Chapters")
	var progress = game.get_node("Progress")
	var original: Dictionary = game.snapshot.duplicate(true)
	_letter("ш", KEY_I)
	if not await _page("bag"): return false
	_letter("ь")
	if not await _page("chapters"): return false
	if not _check(road.world.visible and not road.world.showing_lands and not road.board.visible, "из сумки к карте"): return false
	_click(road.world.get_node("Lands"))
	_key(KEY_M)
	if not _check(road.world.visible and not road.world.showing_lands and game.pending == "", "M выбирает слой глав"): return false
	_click(road.world.get_node("Go"))
	if not _check(road.board.visible, "вход к этапу"): return false
	_key(KEY_M)
	if not _check(road.world.visible, "с этапа к карте"): return false
	_letter("з")
	if not await _page("progress"): return false
	if not _check(progress.get_node("Page").is_visible_in_tree(), "характеристики героя"): return false
	if not await _enter(KEY_I, "bag"): return false
	if not await _enter(KEY_P, "progress"): return false
	if not await _enter(KEY_M, "chapters"): return false
	if not _check(road.world.visible and not road.board.visible, "из развития к карте"): return false
	if not await _enter(KEY_I, "bag") or not await _enter(KEY_M, "chapters"): return false
	if not await _enter(KEY_ESCAPE, "home") or not await _wait_for_camera(): return false
	if not _check(game.snapshot == original and home.shortcut_available(), "быстрые переходы без записи"): return false
	if not await _enter(KEY_P, "progress"): return false
	_click(progress.get_node("%Skills"))
	if not _check(progress._schools.is_visible_in_tree() and not progress._schools.detailed, "круг героя"): return false
	if not await _enter(KEY_M, "chapters"): return false
	if not _check(road.world.visible, "с круга на карту"): return false
	return await _enter(KEY_ESCAPE, "home")


func _run() -> void:
	if not await _start() or not _editing(): return
	if not await _dialogs(game.get_node("Home")) or not await _back_to_map() or not await _routes(): return
	print("GL_SHORTCUTS_OK")
	quit(0)
