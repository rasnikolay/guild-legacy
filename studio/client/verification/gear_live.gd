extends "res://verification/lands_entry.gd"

# Настоящие ответы Rust. Участок, первый маршрут и два одновременных
# отряда получаем в новой кампании, без редактирования сохранения.
var gear
var yard


func _depart(route: int, id: String) -> bool:
	_click(yard._buttons.begin)
	if not await _page("map"): return false
	var key: String = game.get_node("Map")._routes[route].key
	if not _check(not key.is_empty(), "нужен доступный маршрут"): return false
	game._send({"op":"depart", "key":key, "slots":[id,"","","",""], "background":true})
	return await _page("home")


func _gear(hero: int, slot: int) -> bool:
	_click(yard._buttons.gear)
	if not await _page("gear"): return false
	_click(gear._party[hero])
	if not await _page("gear"): return false
	_click(gear._slots[slot])
	await process_frame
	return _check(gear._slot == slot and gear._slots[slot].has_focus() and not gear._busy.is_empty()
			and not gear._worn(slot).busy_reason.is_empty() and gear._fit.disabled, "занятый герой и его вещь")


func _await_return(remaining: int) -> bool:
	var reads := 0
	var last := ""
	while game.snapshot.runs.size() > remaining or game.pending != "":
		if game.pending != last and game.pending == "gear":
			reads += 1
			if not _check(game.snapshot.runs.size() == remaining and not game._covering,
					"не перечитывать между залами и не закрывать экран"): return false
		last = game.pending
		await process_frame
	return _check(reads == 1 and game.last_error.is_empty() and game.snapshot.runs.size() == remaining
			and gear.heroes.portrait_data.revision == game.snapshot.revision,
			"ожидалось одно чтение, получено %d · походов %d из %d · экран %s · двор %s" % [
				reads,game.snapshot.runs.size(),remaining,gear.heroes.portrait_data.revision,game.snapshot.revision])


func _guard() -> bool:
	if not await _depart(0, game.snapshot.founder_id) or not await _gear(1,0): return false
	var id: String = gear.selected_item_id()
	var reason: String = gear._busy
	_click(gear._filter)
	_key(KEY_END)
	for i in 3: await process_frame
	var top: int = gear._choice.scroll.scroll_vertical
	if not await _await_return(0): return false
	for i in 3: await process_frame
	if not _check(top > 0 and gear._choice.visible and gear._choice.scroll.scroll_vertical == top
			and gear._choice.buttons.back().has_focus(), "прокрутка и фокус открытого фильтра"): return false
	_key(KEY_ESCAPE)
	if not _check(gear._busy == reason and gear._worn(0).busy_reason == reason and gear._fit.disabled
			and gear.selected_item_id() == id and gear._filter.has_focus(),
			"возврат основателя не освобождает караул"): return false
	_key(KEY_ESCAPE)
	if not await _page("home") or not await _enter(bar.cells.wheat, PLOT): return false
	_click(screen._recall)
	await process_frame
	_click(screen._dialog.action)
	if not await _page("home"): return false
	_click(screen._back)
	return await _returned()


func _two_runs() -> bool:
	var id: String = game.snapshot.lands.candidates[0].id
	if not await _depart(0,id) or not await _depart(1,game.snapshot.founder_id): return false
	if not _check(game.snapshot.runs.size() == 2, "два отряда на разных маршрутах"): return false
	if not await _gear(0,0): return false
	var item: String = gear.selected_item_id()
	if not await _await_return(1): return false
	var roster: Array = gear.heroes.portrait_data.heroes
	return _check(game.snapshot.runs[0].slots.has(id) and roster[1].id == id and not roster[1].busy_reason.is_empty()
			and gear._sets.hero_id == game.snapshot.founder_id and gear._busy.is_empty() and not gear._fit.disabled
			and gear.selected_item_id() == item and gear._worn(0).busy_reason.is_empty() and gear._slots[0].has_focus(),
			"первая группа уже свободна, спутник ещё в походе")


func _confirm_during_return() -> bool:
	while not game.snapshot.runs.is_empty() and game.snapshot.runs[0].room < 3: await process_frame
	if not _check(game.snapshot.runs.size() == 1, "последний зал спутника"): return false
	_click(gear._open_sets)
	await process_frame
	var sets = gear._sets
	var before: String = sets._rows[0].name
	sets._name.text = "Проверка"
	_click(sets._save)
	if not await _page("gear"): return false
	_key(KEY_ESCAPE)
	if not await _page("gear"): return false
	if not _check(sets._offer.is_empty() and sets._rows[0].name == before, "отмена не меняет набор"): return false
	_click(sets._save)
	if not await _page("gear"): return false
	if not _check(sets._confirm.visible and not sets._confirm.disabled, "предложение сохранить набор"): return false
	# Остановлена только доставка ответа. Физические такты и Rust продолжаются.
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	_click(sets._confirm)
	if not _check(game.pending == "settle" and game._after_settle.get("op") == "confirm",
			"подтверждение в очереди до расчёта"): return false
	game.set_process(true)
	if not await _await_return(0): return false
	if not _check(sets.visible and sets._offer.is_empty() and not sets._confirm.visible and sets._rows[0].name == before
			and sets._tabs[0].has_focus() and game._after_settle.is_empty(), "не исполнять прежнее подтверждение"): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	return await _page("home")


func _queued_exit() -> bool:
	if not await _depart(0,game.snapshot.founder_id) or not await _gear(0,0): return false
	while not game.snapshot.runs.is_empty() and game.snapshot.runs[0].room < 3: await process_frame
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	_key(KEY_ESCAPE)
	if not _check(game.pending == "settle" and game._leaving == "home", "выход во время расчёта"): return false
	game.set_process(true)
	while game.pending == "settle": await process_frame
	if not _check(game.snapshot.runs.is_empty() and game.pending == "home",
			"уйти сразу без промежуточного чтения снаряжения"): return false
	return await _page("home")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and home.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == home and OS.get_user_data_dir().begins_with(home + "/"),
			"только изолированный HOME и Dummy"): return
	deadline += 90000
	if not await _start(): return
	root.size = Vector2i(1280,720)
	yard = game.get_node("Home")
	gear = game.get_node("Gear")
	screen = game._lands
	bar = yard._ledger.bar
	if not await _copy() or not await _assign() or not await _guard(): return
	if not await _two_runs() or not await _confirm_during_return() or not await _queued_exit(): return
	print("GL_GEAR_LIVE_OK")
	quit()
