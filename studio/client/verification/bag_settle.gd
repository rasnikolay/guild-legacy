extends "res://verification/gear_live.gd"

var bag


func _open_bag() -> bool:
	_click(yard._buttons.bag)
	return await _page("bag")


func _fresh_bag(remaining: int) -> bool:
	var reads := 0
	var last := ""
	while game.snapshot.runs.size() > remaining or game.pending != "":
		if not _check(game.pending in ["", "settle", "bag"], "не повторять действие после расчёта"): return false
		if game.pending == "bag" and game.pending != last:
			reads += 1
			if not _check(game.snapshot.runs.size() == remaining and not game._covering and bag._pending,
					"обновление на месте только после возврата"): return false
		last = game.pending
		await process_frame
	for i in 3: await process_frame
	return _check(reads == 1 and game.page == "bag" and game.last_error.is_empty() and not bag._pending
			and game.snapshot.runs.size() == remaining and bag._account.get("revision") == game.snapshot.revision
			and bag._gold == game.snapshot.gold and bag._metal == game.snapshot.metal,
			"одно чтение с актуальными суммами и ключами")


func _inspect_busy() -> bool:
	if not await _depart(0,game.snapshot.founder_id) or not await _open_bag(): return false
	var id := ""
	for line in bag._list.get_children():
		var inspect: Button = line.get_node("Inspect")
		if bag._rows[inspect.get_meta("item")].owner_id == game.snapshot.founder_id:
			id = inspect.get_meta("item")
			inspect.grab_focus()
			break
	if not _check(not id.is_empty() and bag._selected == id and not bag._rows[id].busy_reason.is_empty()
			and bag._forge.disabled, "выбрана вещь занятого героя"): return false
	var old: String = bag._rows[id].key
	var count: int = bag._rows.size()
	if not await _fresh_bag(0): return false
	var focus := root.gui_get_focus_owner()
	if not _check(bag._selected == id and is_instance_valid(focus) and focus.get_meta("item","") == id
			and bag._rows[id].key != old and bag._rows[id].busy_reason.is_empty() and not bag._forge.disabled
			and bag.heroes.current.busy_reason.is_empty() and bag._rows.size() > count,
			"новая добыча, прежний номер, фокус строки и доступная кузница"): return false
	_key(KEY_ESCAPE)
	return await _page("home")


func _queued_salvage() -> bool:
	if not await _depart(0,game.snapshot.lands.candidates[0].id) or not await _open_bag(): return false
	while not game.snapshot.runs.is_empty() and game.snapshot.runs[0].room < 3: await process_frame
	var id := ""
	for line in bag._list.get_children():
		var item: String = line.get_node("Inspect").get_meta("item")
		if bag._rows[item].can_salvage:
			id = item
			_click(line.get_node("Inspect"))
			if not _check(line.get_child(1).is_visible_in_tree() and bag._selected == id,
					"Действие разбора появляется у выбранной вещи"): return false
			_click(line.get_child(1))
			break
	if not await _page("bag"): return false
	if not _check(not id.is_empty() and bag._offer.get("ids") == [id] and not bag._review.disabled,
			"разбор одной вещи до возврата"): return false
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	_click(bag._review)
	if not _check(game.pending == "settle" and game._after_settle.get("op") == "confirm",
			"подтверждение разбора во время расчёта"): return false
	game.set_process(true)
	if not await _fresh_bag(0): return false
	if not _check(bag._rows.has(id) and bag._offer.is_empty() and not bag._review.visible
			and "отменено" in bag._message.text and game._after_settle.is_empty(),
			"старое подтверждение отменено, вещь осталась на складе"): return false
	_key(KEY_ESCAPE)
	return await _page("home")


func _two_groups() -> bool:
	var companion: String = game.snapshot.lands.candidates[0].id
	if not await _depart(0,companion) or not await _depart(1,game.snapshot.founder_id): return false
	if not await _open_bag() or not await _fresh_bag(1): return false
	var other: Array = bag._rows.values().filter(func(row): return row.owner_id == companion)
	if not _check(bag.heroes.current.busy_reason.is_empty() and not other.is_empty()
			and not other[0].busy_reason.is_empty() and not other[0].can_forge,
			"после первой группы вещь спутника ещё занята"): return false
	while not game.snapshot.runs.is_empty(): await process_frame
	if not _check(game.pending == "bag", "чтение после второй группы"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	return _check(yard._buttons.bag.has_focus(), "выход во время чтения должен вернуть фокус складу")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and home.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == home and OS.get_user_data_dir().begins_with(home + "/"),
			"только изолированный HOME и Dummy"): return
	deadline += 90000
	if not await _start(): return
	root.size = Vector2i(1280,720)
	yard = game.get_node("Home")
	bag = game.get_node("Bag")
	screen = game._lands
	bar = yard._ledger.bar
	if not await _copy() or not await _inspect_busy(): return
	if not await _queued_salvage() or not await _two_groups(): return
	print("GL_BAG_SETTLE_OK")
	quit()
