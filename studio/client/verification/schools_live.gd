extends "res://verification/gear_live.gd"

# Как gear_live, с новой кампанией. GL_WIDTH=740 или 1280, GL_ZOOM=1 или 1.25.
var progress
var school
var book
var lesson


func _open_progress() -> bool:
	_click(yard._buttons.progress)
	if not await _page("progress"): return false
	return _check(lesson.visible and progress.can_refresh_live(), "вход из двора в развитие")


func _fresh(remaining: int) -> bool:
	var reads := 0
	var last := ""
	while game.snapshot.runs.size() > remaining or game.pending != "":
		if not _check(game.page == "progress" and game.pending in ["", "settle", "progress"]
				and game.last_error.is_empty(), "обновление без команд и переходов"): return false
		if game.pending == "progress" and last != game.pending:
			reads += 1
			if not _check(game.snapshot.runs.size() == remaining and not game._covering and progress._refreshing,
					"одно чтение только после возвращения"): return false
		last = game.pending
		await process_frame
	for i in 2: await process_frame
	return _check(reads == 1 and game.snapshot.runs.size() == remaining and not progress._refreshing
			and game.snapshot.revision == progress._account.revision and progress._account.hero_id == game.snapshot.hero_id
			and progress._account.gold == game.snapshot.gold and progress._account.metal == game.snapshot.metal,
			"после возврата нужен один актуальный снимок, чтений %d" % reads)


func _first_school() -> bool:
	if not await _depart(0,game.snapshot.founder_id) or not await _open_progress(): return false
	_click(lesson._schools)
	_key(KEY_ENTER)
	_key(KEY_DOWN)
	if not _check(school.visible and school.selected == "sweep" and not lesson._busy.is_empty()
			and not school._actions.training.available, "вылазка до первой победы"): return false
	if not await _fresh(0): return false
	if not _check(school.visible and school.selected == "sweep" and school._rows[1].has_focus()
			and school._actions.training.available and "5 золота" in school._balance.text
			and "2 металла" in school._balance.text, "первая победа должна обновить открытую школу"): return false
	_key(KEY_ESCAPE)
	if not _check(school._flags[0].has_focus() and not school.detailed, "Возврат к печати после расчёта"): return false
	_key(KEY_ESCAPE)
	if not _check(lesson._schools.has_focus() and lesson._busy.is_empty() and not lesson.heroes.disabled
			and not lesson._apply.disabled and "5 золота" in lesson._cash.text, "герой и цена после Esc"): return false
	return await _return_to(yard._buttons.progress)


func _two_groups() -> bool:
	var companion: String = game.snapshot.lands.candidates[0].id
	if not await _depart(0,companion) or not await _depart(1,game.snapshot.founder_id): return false
	if not await _open_progress(): return false
	_click(lesson._other)
	_click(progress.get_node("%Skills"))
	_click(school._circle.enter)
	_click(school._rows[0])
	_click(school._open)
	await process_frame
	if not _check(book.visible and book.selected == "training" and book._study.visible
			and not book.heroes.current.busy_reason.is_empty() and not book.heroes.get_item_text(1).is_empty(),
			"заняты оба героя, открыта карточка из листа героя"): return false
	book._detail.grab_focus()
	var bar_detail = book._detail.get_v_scroll_bar()
	bar_detail.value = 12
	var offset: float = bar_detail.value
	if not await _fresh(1): return false
	var roster: Array = progress._account.heroes
	return _check(game.snapshot.runs[0].slots.has(companion) and roster[1].id == companion
			and not roster[1].busy_reason.is_empty() and book.heroes.get_item_text(1).contains(roster[1].busy_reason)
			and book.heroes.current.id == game.snapshot.founder_id and book.heroes.current.busy_reason.is_empty()
			and not book.heroes.disabled and book._detail.has_focus() and is_equal_approx(bar_detail.value,offset)
			and book.selected == "training" and not book._preview.disabled and game.snapshot.gold in book._balance.text,
			"первый уже свободен, другой занят, ресурсы, фокус и прокрутка сохранены")


func _stale_payment() -> bool:
	_click(book._preview)
	if not await _page("progress"): return false
	if not _check(book._commit.visible and not book._commit.disabled and book._offer.gold == 5
			and book._offer.metal == 2, "реальная смета до возвращения"): return false
	var key: String = book._offer.key
	while not game.snapshot.runs.is_empty() and game.snapshot.runs[0].room < 3: await process_frame
	if not _check(game.snapshot.runs.size() == 1, "последний зал второго отряда"): return false
	# Физические такты идут, пока на один кадр задержана обработка ответа Rust.
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	_click(book._commit)
	if not _check(game.pending == "settle" and game._after_settle.get("op") == "confirm"
			and game._after_settle.key == key, "подтверждение в очереди до выплаты"): return false
	game.set_process(true)
	if not await _fresh(0): return false
	var gold := int(game.snapshot.gold)
	var metal := int(game.snapshot.metal)
	if not _check(book.visible and book.selected == "training" and book._offer.is_empty() and not book._commit.visible
			and book._preview.has_focus() and not book._preview.disabled and not book.heroes.disabled
			and game._after_settle.is_empty() and not progress._view.skills.training and "заново" in book._notice.text
			and str(gold) in book._balance.text and book._study._price.text.contains("5"),
			"возврат должен снять старое подтверждение и обновить цену"): return false
	book._commit.pressed.emit()
	if not _check(game.pending.is_empty(), "старое подтверждение не должно отправить команду"): return false
	_key(KEY_ENTER)
	if not await _page("progress"): return false
	if not _check(book._offer.key != key and book._offer.gold == 5 and book._offer.metal == 2,
			"повторная проверка должна дать новый ключ"): return false
	_click(book._commit)
	_click(book._commit)
	if not await _page("progress"): return false
	if not _check(progress._view.skills.training and int(game.snapshot.gold) == gold - 5
			and int(game.snapshot.metal) == metal - 2, "списание ровно один раз после новой проверки"): return false
	_key(KEY_ESCAPE)
	if not _check(school.visible and school._rows[0].has_focus(), "сохранён вход из школы"): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	if not _check(progress.get_node("%Skills").has_focus(), "возврат на лист героя"): return false
	_key(KEY_ESCAPE)
	return await _return_to(yard._buttons.progress)


func _wrong_person() -> bool:
	if not await _open_progress(): return false
	_click(lesson._schools)
	_key(KEY_RIGHT)
	_click(school._heroes[1])
	if not await _page("progress"): return false
	if not _check(school.visible and not school.detailed and school._active == 1 and school._flags[1].has_focus()
			and progress._view.hero_id == game.snapshot.heroes[1].id, "Смена героя на круге сохраняет школу"): return false
	_click(school._flags[0])
	_click(school._heroes[0])
	if not await _page("progress"): return false
	if not _check(school.visible and school.detailed and school._active == 0 and school._rows[0].has_focus()
			and progress._view.hero_id == game.snapshot.founder_id, "Медальон меняет героя на экране знамён"): return false
	_click(school._rows[1])
	_click(school._open)
	await process_frame
	var source: Dictionary = game.snapshot
	var view: Dictionary = progress._view
	var id: String = source.hero_id
	# Только копия ответа. В сохранение имена и подменённый ID не отправляем.
	var copy := source.duplicate(true)
	var namesake := "Александра Серебряная"
	for person in copy.heroes:
		person.name = namesake
	progress.begin_refresh()
	progress.refresh_live(copy, view)
	if not _check(book.heroes.current.id == id and book.heroes.text.begins_with("№" + id)
			and namesake in book.heroes.tooltip_text and book._detail.text.contains("№" + id)
			and book.heroes.get_item_text(1).begins_with("№" + copy.heroes[1].id),
			"имя и номер должны различать тёзок"): return false
	_click(book._preview)
	if not await _page("progress"): return false
	if not _check(not book._offer.is_empty() and book._commit.visible, "выбор до смены героя"): return false
	progress.begin_refresh()
	book._commit.pressed.emit()
	copy.hero_id = copy.heroes[1].id
	var changed := view.duplicate()
	changed.hero_id = copy.hero_id
	progress.refresh_live(copy,changed)
	book._commit.pressed.emit()
	if not _check(book._hero_id == id and book.heroes.current.id == id and not book._commit.visible
			and book._offer.is_empty() and book._refresh and game.pending.is_empty(),
			"отказ для другого ID без команд и старой оплаты"): return false
	_click(book._preview)
	if not await _page("progress"): return false
	if not _check(book.selected == "sweep" and not book._refresh and not book._commit.visible
			and book._hero_id == id and not book._actions.sweep.selected, "новое чтение без применения"): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	for direction in [KEY_DOWN,KEY_UP]:
		var expected: String = source.heroes[1 if direction == KEY_DOWN else 0].id
		lesson.heroes.grab_focus()
		_key(KEY_ENTER)
		await process_frame
		if not _check(lesson.heroes.get_popup().visible, "список героев должен открываться после возврата"): return false
		_key(direction)
		_key(KEY_ENTER)
		if not await _page("progress"): return false
		if not _check(lesson.visible and lesson.heroes.current.id == expected and game.snapshot.hero_id == expected
				and lesson._busy.is_empty() and not lesson.heroes.disabled, "смена героя после возврата"): return false
	return await _return_to(yard._buttons.progress)


func _exit_refresh(during: bool) -> bool:
	if not await _depart(0,game.snapshot.founder_id) or not await _open_progress(): return false
	while not game.snapshot.runs.is_empty() and game.snapshot.runs[0].room < 3: await process_frame
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	if during:
		game.set_process(true)
		while game.pending == "settle": await process_frame
		if not _check(game.pending == "progress" and progress._refreshing, "чтение после расчёта"): return false
	_key(KEY_ESCAPE)
	if not _check(game._leaving == "home", "Esc должен запомнить выход во двор"): return false
	game.set_process(true)
	while game.pending in ["settle","progress"]:
		if not during and not _check(game.pending == "settle", "выход до чтения не должен запрашивать экран"): return false
		await process_frame
	return await _page("home") and _check(yard._buttons.progress.has_focus() and not progress.visible
			and not progress._refreshing and game.snapshot.runs.is_empty(), "фокус двора после выхода при чтении")


func _practice() -> bool:
	var before: String = game.snapshot.revision
	_click(yard._buttons.trial)
	if not await _page("trial"): return false
	var trial = game.get_node("Trial")
	_click(trial._tabs[1])
	for i in trial._length: _key(KEY_RIGHT)
	if not _check(trial._length > 1 and trial._play.disabled, "пробный бой до конца"): return false
	return await _return_to(yard._buttons.trial) and _check(before == game.snapshot.revision, "проба без награды")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and home.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == home and OS.get_user_data_dir().begins_with(home + "/")
			and OS.get_cmdline_user_args().size() == 1 and OS.get_cmdline_user_args()[0].get_base_dir() == home,
			"только изолированный HOME и Dummy"): return
	deadline += 90000
	if not await _start(): return
	root.size = Vector2i(1280,720)
	yard = game.get_node("Home")
	screen = game._lands
	bar = yard._ledger.bar
	progress = game.get_node("Progress")
	lesson = progress._lesson
	school = progress._schools
	book = progress._skills
	if not await _copy(): return
	root.size = Vector2i(740 if OS.get_environment("GL_WIDTH") == "740" else 1280,720)
	root.content_scale_factor = 1.25 if OS.get_environment("GL_ZOOM") == "1.25" else 1.0
	await process_frame
	if not await _first_school() or not await _two_groups() or not await _stale_payment(): return
	if not await _wrong_person() or not await _exit_refresh(false) or not await _exit_refresh(true): return
	if not await _practice(): return
	print("GL_SCHOOLS_LIVE_OK ",root.size," @ ",root.content_scale_factor)
	quit()
