extends "res://verification/desktop_entry.gd"


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/") and AudioServer.get_driver_name() == "Dummy",
			"нужны изолированный HOME и Dummy"): return
	if not await _start(): return
	var door: Button = game.get_node("Home")._entrances.school
	_click(door)
	if not await _page("progress"): return
	var progress = game.get_node("Progress")
	var lesson = progress._lesson
	var book = progress._battle_set
	var original := ["power_strike", "", "", "", ""]
	var moved := ["", "", "", "", "power_strike"]
	if not _check(lesson._battle.is_visible_in_tree() and not lesson._battle.disabled,
			"из школы должен открываться боевой набор"): return
	_click(lesson._battle)
	await process_frame
	if not _check(book.visible and book._slots[0].has_focus() and book._draft == original, "стартовый набор"): return
	_click(book._clear)
	_key(KEY_ESCAPE)
	if not _check(lesson._battle.has_focus() and not book.visible, "возврат к уроку с отменой"): return
	_click(lesson._other)
	await process_frame
	if not _check(progress._battle_button.is_visible_in_tree(), "вход из карточки героя"): return
	_click(progress._battle_button)
	await process_frame
	if not _check(book._draft == original, "черновик не должен сохраняться после отмены"): return
	_click(book._clear)
	_click(book._slots[4])
	await process_frame
	if not _check(book._book.cards.size() == 1, "доступный приём должен вернуться в книгу"): return
	_click(book._book.cards[0])
	_click(book._replace)
	if not _check(book._draft == moved and not book._confirm.disabled, "перенос приёма в пятое место"): return
	_click(book._confirm)
	if not await _page("saves"): return
	var saves = game.get_node("Saves")
	if not _check(saves._confirm.is_visible_in_tree() and not saves._preview.is_empty(),
			"для исходной кампании сначала нужен предпросмотр отдельной копии"): return
	_click(saves._confirm)
	if not await _page("home"): return
	_click(door)
	if not await _page("progress"): return
	_click(lesson._other)
	await process_frame
	_click(progress._battle_button)
	await process_frame
	if not _check(book.visible and book._draft == original, "в копию не должен попасть неподтверждённый выбор"): return
	_click(book._clear)
	_click(book._slots[4])
	await process_frame
	_click(book._book.cards[0])
	_click(book._replace)
	_click(book._confirm)
	if not await _page("progress"): return
	if not _check(not book.visible and progress._battle_button.has_focus(), "сохранение и возврат к герою"): return
	_key(KEY_ENTER)
	await process_frame
	if not _check(book.visible and book._draft == moved, "открытие сохранённого набора по Enter"): return
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	if lesson.visible: _key(KEY_ESCAPE)
	if not await _page("home"): return
	_click(door)
	if not await _page("progress"): return
	_click(lesson._battle)
	await process_frame
	if not _check(book.visible and book._draft == moved, "после возвращения из двора приём остаётся в пятом месте"): return
	_click(book._slots[4])
	_click(book._clear)
	_click(book._confirm)
	if not await _page("progress"): return
	if not _check(not book.visible and lesson._battle.has_focus(), "сохранение и возврат к уроку"): return
	_key(KEY_ENTER)
	await process_frame
	if not _check(book.visible and book._draft.count("") == 5, "пустой набор сохраняется при повторном входе"): return
	print("GL_BATTLE_SET_ENTRY_OK")
	quit(0)
