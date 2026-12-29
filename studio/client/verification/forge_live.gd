extends "res://verification/gear_live.gd"

# Те же изолированные HOME и gl-studio-… с .gl-test, что у gear_live.
# Цена, вещи и два похода получены из новой тестовой кампании.
var forge
var bag
var item_id := ""


func _from_bag() -> bool:
	_click(yard._buttons.bag)
	if not await _page("bag"): return false
	for line in bag._list.get_children():
		var inspect: Button = line.get_node("Inspect")
		var id: String = inspect.get_meta("item")
		if bag._rows[id].can_forge and bag._rows[id].owner_id.is_empty() and (item_id.is_empty() or item_id == id):
			item_id = id
			inspect.grab_focus()
			break
	if not _check(not item_id.is_empty() and bag._selected == item_id and not bag._forge.disabled,
			"для проверки нужна свободная вещь в сумке"): return false
	_click(bag._forge)
	if not await _page("forge"): return false
	return _check(forge._view.id == item_id and forge._view.return_caption == "В сумку", "вход из сумки")


func _in_bag() -> bool:
	if not await _page("bag"): return false
	var focus := root.gui_get_focus_owner()
	return _check(bag._selected == item_id and focus != null and focus.get_meta("item", "") == item_id
			and not forge.visible and game._refreshing_page.is_empty(), "вернуться к экземпляру в сумке")


func _one_read(remaining: int) -> bool:
	var reads := 0
	var last := ""
	var revision := ""
	while game.snapshot.runs.size() > remaining or game.pending != "":
		if not _check(game.pending in ["", "settle", "cancel_reforge"], "лишняя команда " + game.pending): return false
		if game.pending == "cancel_reforge" and last != game.pending:
			reads += 1
			revision = game.snapshot.revision
			if not _check(game.snapshot.runs.size() == remaining and forge._confirm.disabled
					and forge._review.disabled and forge._offer.is_empty() and not forge._back.disabled,
					"один запрос при возврате, без доступа к старому заказу"): return false
		last = game.pending
		await process_frame
	var view: Dictionary = forge._view
	return _check(reads == 1 and game.last_error.is_empty() and game.snapshot.runs.size() == remaining
			and view.id == item_id and view.hero_id == game.snapshot.hero_id
			and view.workshop_context.revision == revision
			and view.workshop_stock.gold == game.snapshot.gold and view.workshop_stock.metal == game.snapshot.metal
			and view.sharpen.resources[0][1] == game.snapshot.gold and view.sharpen.resources[1][1] == game.snapshot.metal,
			"новая смета той же вещи, чтений %d, отрядов осталось %d" % [reads, game.snapshot.runs.size()])


func _first_return() -> bool:
	var companion: String = game.snapshot.lands.candidates[0].id
	if not await _depart(0, companion) or not await _depart(1, game.snapshot.founder_id): return false
	if not await _from_bag(): return false
	_click(forge._salvage)
	if not _check(game.snapshot.runs.size() == 2 and forge._salvage.has_focus(), "два отряда и вкладка разбора"): return false
	if not await _one_read(1): return false
	var roster: Array = game.snapshot.heroes
	return _check(game.snapshot.runs[0].slots.has(companion)
			and roster.any(func(hero): return hero.id == companion and not hero.busy_reason.is_empty())
			and forge._salvage.has_focus() and forge.current_mode() == "salvage"
			and forge._offer == forge._view.salvage, "вкладка и фокус сохранены, второй отряд по-прежнему занят")


func _last_settle() -> bool:
	while not game.snapshot.runs.is_empty() and game.snapshot.runs[0].room < 3: await process_frame
	if not _check(game.snapshot.runs.size() == 1, "последний зал"): return false
	# Останавливаем только доставку ответа, оставляя физические такты и Rust.
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	return _check(game.pending == "settle", "ожидается расчёт похода")


func _old_confirm() -> bool:
	var gold: String = game.snapshot.gold
	var metal: String = game.snapshot.metal
	_click(forge._sharpen)
	_click(forge._review)
	var token: String = forge._offer.token
	var same_rank: String = forge._view.rank
	if not _check(not forge._confirm.disabled and not token.is_empty(), "доступный заказ"): return false
	if not await _last_settle(): return false
	_click(forge._confirm)
	if not _check(game._after_settle.get("op") == "confirm", "старое подтверждение в очереди"): return false
	game.set_process(true)
	if not await _one_read(0): return false
	if not _check(game._after_settle.is_empty() and int(game.snapshot.gold) > int(gold) and game.snapshot.metal == metal
			and forge._view.rank == same_rank and forge._offer.token != token
			and forge._review.has_focus() and forge._confirm.disabled and not forge._confirm.visible,
			"снять прежнее подтверждение и вернуть фокус к проверке новой цены"): return false
	_key(KEY_ESCAPE)
	return await _in_bag()


func _leave_early(during_read: bool) -> bool:
	_key(KEY_ESCAPE)
	if not await _page("home") or not await _depart(0, game.snapshot.founder_id) or not await _from_bag(): return false
	if not await _last_settle(): return false
	if during_read:
		game.set_process(true)
		while game.pending == "settle": await process_frame
		if not _check(game.pending == "cancel_reforge", "чтение в полёте"): return false
	_key(KEY_ESCAPE)
	if not _check(game._leaving == "bag", "выход в сумку до ответа"): return false
	game.set_process(true)
	var previous := "cancel_reforge" if during_read else "settle"
	while game.pending == previous: await process_frame
	if not _check(game.pending == "bag" and game.snapshot.runs.is_empty(), "сразу в сумку без лишнего чтения"): return false
	return await _in_bag()


func _workshop_tab() -> bool:
	_click(bag._forge)
	if not await _page("forge"): return false
	_click(forge._alloy)
	var panel = forge._workshop
	_click(panel._tabs[1])
	# Небольшое окно текста, чтобы проверка не зависела от длины описания.
	panel._body.size.y = 90
	panel._body.grab_focus()
	await process_frame
	var scroll: VScrollBar = panel._body.get_v_scroll_bar()
	scroll.value = 25
	if not _check(panel._mode == 1 and scroll.value == 25, "вкладка мастерской с прокруткой"): return false
	# То же чтение без нового похода. Только cancel_reforge должен обратиться к Rust.
	forge.begin_refresh()
	game._refreshing_page = "forge"
	game._send({"op":"cancel_reforge"})
	if not await _page("forge"): return false
	if not _check(panel.visible and panel._mode == 1 and panel._body.has_focus() and scroll.value == 25
			and panel._view.id == item_id and panel._offer.is_empty(), "вернуть мастерскую, фокус и прокрутку"): return false
	_key(KEY_ESCAPE)
	return _check(not panel.visible and forge._alloy.has_focus(), "вернуться к заказу")


func _wrong_item() -> bool:
	var wrong: Dictionary = forge._view.duplicate()
	wrong.id = "0"
	wrong.item_id = wrong.id
	forge.begin_refresh()
	forge.refresh_live(game.snapshot, wrong)
	if not _check(forge._view.id == item_id and forge._review.disabled and forge._back.has_focus(),
			"не подменять выбранную вещь при ответе с другим ID"): return false
	_key(KEY_ESCAPE)
	return await _in_bag()


func _refused() -> bool:
	_click(bag._forge)
	if not await _page("forge"): return false
	_click(forge._review)
	var commands := []
	forge.confirm_requested.connect(func(key): commands.append(key))
	forge.skill_requested.connect(func(order): commands.append(order))
	forge.begin_refresh()
	forge.show_error("Не удалось обновить заказ.")
	forge._confirm.pressed.emit()
	_click(forge._salvage)
	_click(forge._sharpen)
	return _check(commands.is_empty() and game.pending.is_empty() and forge._review.disabled
			and forge._confirm.disabled and forge._offer.is_empty(), "после отказа старые ключи недоступны на обеих вкладках")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and home.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == home and OS.get_user_data_dir().begins_with(home + "/"),
			"только изолированный HOME и Dummy"): return
	deadline += 120000
	if not await _start(): return
	root.size = Vector2i(1280,720)
	yard = game.get_node("Home")
	gear = game.get_node("Gear")
	screen = game._lands
	bar = yard._ledger.bar
	forge = game.get_node("Forge")
	bag = game.get_node("Bag")
	if not await _copy() or not await _forge(yard): return
	if not await _first_return() or not await _old_confirm(): return
	if not await _leave_early(false) or not await _leave_early(true): return
	if not await _workshop_tab() or not await _wrong_item() or not await _refused(): return
	print("GL_FORGE_LIVE_OK")
	quit()
