extends "res://verification/resource_strip_roster.gd"

# Третий герой проходит зал, первые двое сравнивают свои вещи.
var board
var party


func _preview_exchange() -> bool:
	_click(board.get_node("%Company"))
	if not await _page("map"): return false
	_click(party._gear)
	await process_frame
	_click(party._review)
	if not await _page("map"): return false
	return _check(party._offer.has("transfer") and party._confirm.is_visible_in_tree()
			and not party._confirm.disabled, "доступно подтверждение обмена двух свободных героев")


func _interrupt() -> bool:
	# Ответ задержан только на клиенте до нажатия «Подтвердить обмен».
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	_click(party._confirm)
	if not _check(game.pending == "settle" and game._after_settle.get("op") == "confirm"
			and board.confirming_exchange(game._after_settle.key) and not board.confirming_exchange("other"),
			"в очереди именно подтверждение открытого обмена"): return false
	game.set_process(true)
	while game.pending == "settle": await process_frame
	if not _check(game.pending.is_empty() and game._after_settle.is_empty() and game.last_error.is_empty(),
			"после расчёта не отправлять старый ключ"): return false
	return _check(party._offer.is_empty() and not party._pending and party._loadout.is_visible_in_tree()
			and party._reason.is_visible_in_tree() and "Обмен отменён" in party._reason.text
			and not party._confirm.is_visible_in_tree(),
			"сообщение об отмене видно в самом обмене до выхода по Esc")


func _repeat_exchange(original: Dictionary) -> bool:
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	while not game.snapshot.runs.is_empty(): await process_frame
	if not await _preview_exchange(): return false
	var item: String = original.transfer.item_id
	var recipient: String = original.transfer.recipient.hero_id
	var fresh: Dictionary = party._offer
	if not _check(fresh.key != original.key and fresh.transfer.item_id == item
			and fresh.transfer.replaced_id == original.transfer.replaced_id
			and fresh.transfer.donor.hero_id == original.transfer.donor.hero_id
			and fresh.transfer.recipient.hero_id == recipient,
			"после отказа оба номера и владельцы прежние, сравнение новое"): return false
	var before := int(game.snapshot.revision)
	_click(party._confirm)
	if not await _page("map"): return false
	var donor: String = original.transfer.donor.hero_id
	var incoming: Array = party._people[party._ids.find(donor)].exchanges
	return _check(int(game.snapshot.revision) == before + 1 and party._offer.is_empty()
			and incoming.any(func(row): return row.item_id == item and row.owner_id == recipient),
			"только новое подтверждение должно один раз передать выбранную вещь")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and home.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == home and OS.get_user_data_dir().begins_with(home + "/"),
			"только изолированный HOME и Dummy"): return
	deadline += 60000
	if not await _start(): return
	root.size = Vector2i(1280,720)
	var yard = game.get_node("Home")
	screen = game._lands
	bar = yard._ledger.bar
	if not await _copy() or not await _assign() or not await _replace() or not await _recall(): return
	board = game.get_node("Map")
	party = board._party
	var third: String = game.snapshot.lands.candidates[1].id
	_click(yard._buttons.begin)
	if not await _page("map"): return
	game._send({"op":"depart", "key":board._routes[0].key, "slots":[third,"","","",""], "background":true})
	if not await _page("home"): return
	_click(yard._buttons.begin)
	if not await _page("map") or not await _preview_exchange(): return
	var original: Dictionary = party._offer.duplicate(true)
	if not await _interrupt() or not await _repeat_exchange(original): return
	print("GL_TRANSFER_SETTLE_OK")
	quit()
