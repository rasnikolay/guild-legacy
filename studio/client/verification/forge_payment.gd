extends "res://verification/forge_live.gd"


# Вход через кузницу двора и снаряжение. Проверяем всю новую оплату,
# в том числе возврат к надетой вещи после закрытия заказа.
func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and home.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == home and OS.get_user_data_dir().begins_with(home + "/"),
			"только изолированный HOME и Dummy"): return
	deadline += 90000
	if not await _start(): return
	root.size = Vector2i(1710,1040)
	yard = game.get_node("Home")
	gear = game.get_node("Gear")
	forge = game.get_node("Forge")
	screen = game._lands
	bar = yard._ledger.bar
	if not await _copy() or not await _depart(0,game.snapshot.founder_id): return
	while not game.snapshot.runs.is_empty(): await process_frame
	if not await _depart(0,game.snapshot.lands.candidates[0].id): return
	_click(yard._entrances.smith)
	if not await _page("gear"): return
	_click(gear._forge)
	if not await _page("forge"): return
	item_id = forge._view.id
	var rank: String = forge._view.rank
	var key: String = forge._offer.token
	var caption: String = forge._view.return_caption
	_click(forge._review)
	if not await _last_settle(): return
	_click(forge._confirm)
	if not _check(game._after_settle.get("op") == "confirm", "старый заказ в очереди за расчётом"): return
	game.set_process(true)
	if not await _one_read(0): return
	if not _check(game._after_settle.is_empty() and forge._view.rank == rank and forge._view.return_caption == caption
			and forge._offer.token != key and not forge._confirm.visible and forge._review.has_focus(),
			"та же ступень с новой ценой и без старого подтверждения"): return
	_click(forge._review)
	await process_frame
	# Повторное чтение обязательно и при ответе без сдвига ревизии.
	var unchanged: String = game.snapshot.revision
	game._send({"op":"settle"})
	_click(forge._confirm)
	if not _check(game._after_settle.get("op") == "confirm", "подтверждение за пустым расчётом"): return
	if not await _one_read(0): return
	if not _check(game.snapshot.revision == unchanged and forge._view.rank == rank
			and game._after_settle.is_empty() and not forge._confirm.visible, "пустой расчёт без оплаты"): return
	_click(forge._review)
	await process_frame
	var rows: Array = forge._offer.resources
	var revision := int(game.snapshot.revision)
	if not _check(rows[0][1] == game.snapshot.gold and rows[1][1] == game.snapshot.metal
			and forge._confirm.is_visible_in_tree() and not forge._confirm.disabled,
			"после повторной проверки доступна новая цена"): return
	_click(forge._confirm)
	_click(forge._confirm)
	if not await _page("forge"): return
	if not _check(forge._view.id == item_id and forge._view.rank != rank
			and game.snapshot.gold == rows[0][3] and game.snapshot.metal == rows[1][3]
			and int(game.snapshot.revision) == revision + 1, "одна заточка с ровно одним списанием"): return
	_key(KEY_ESCAPE)
	if not await _page("gear"): return
	if not _check(gear.selected_item_id() == item_id, "вернуться к тому же экземпляру"): return
	print("GL_FORGE_PAYMENT_OK")
	quit()
