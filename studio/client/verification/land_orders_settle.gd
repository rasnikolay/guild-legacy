extends "res://verification/lands_entry.gd"

# Нужен тот же учебный архив, что для land_orders_live.gd.
# Папка с единственной меткой .gl-test проверяется в desktop_entry.gd.
var commands: Array[Dictionary] = []
var ticks := 0
var count := 1

func _run() -> void:
	var home := OS.get_environment("HOME")
	var archive := home.path_join("orders.glstudio")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/") and FileAccess.file_exists(archive)
			and not DirAccess.open(home).is_link(archive), "нужна копия архива в изолированном HOME"): return
	deadline += 45000
	if not await _start(): return
	root.size = Vector2i(740, 720)
	screen = game._lands
	bar = game.get_node("Home")._ledger.bar
	if not await _prepare_orders(archive): return
	if screen._data.orders[1].has("max_count"):
		count = int(screen._data.orders[1].max_count)
		if not _check(count > 1, "для проверки нужен запас на партию"): return
		_key(KEY_END)
	root.content_scale_factor = 1.25
	screen.requested.connect(func(request): commands.append(request))
	screen._timer.timeout.connect(func(): ticks += 1)
	var before: String = screen._data.plots[PLOT].stock
	if not await _interrupted(false): return
	if not await _next_room(): return
	if not await _interrupted(true): return
	if not _check(int(screen._data.plots[PLOT].stock) > int(before), "караул должен пополнить запас"): return
	if not await _submit_again(): return
	print("GL_LAND_ORDERS_SETTLE_OK")
	quit()

func _activate(button: Button) -> void:
	button.grab_focus()
	_key(KEY_ENTER)

func _prepare_orders(archive: String) -> bool:
	game._send({"op":"saves"})
	if not await _page("saves"): return false
	game._send({"op":"preview", "path":archive})
	if not await _page("saves"): return false
	_activate(game.get_node("Saves")._confirm)
	if not await _page("home"): return false
	_activate(bar.lands)
	if not await _page("home"): return false
	_activate(screen._map.marks[PLOT])
	_activate(screen._guard)
	if not _check(is_instance_valid(screen._dialog), "выбор защитника"): return false
	_activate(screen._dialog._choices[0])
	_activate(screen._dialog.action)
	if not await _page("home"): return false
	if not _check(screen._data.plots[PLOT].rate != "0", "учебный караул должен работать"): return false
	_activate(screen._back)
	if not await _returned(): return false
	game._send({"op":"map"})
	if not await _page("map"): return false
	var route: Dictionary = game.get_node("Map")._routes[0]
	game._send({"op":"depart", "key":route.key, "slots":[game.snapshot.founder_id, "", "", "", ""],
		"background":true, "repeat":true, "away":false, "revision":game.snapshot.revision})
	if not await _page("home"): return false
	_activate(bar.lands)
	if not await _page("home"): return false
	_activate(screen._jobs)
	if not _check(is_instance_valid(screen._board), "открытие заказов"): return false
	_activate(screen._board.choices[1])
	return _check(not game.snapshot.runs.is_empty() and not screen._board.action.disabled, "заказ на фоне похода")

func _review_order() -> bool:
	_activate(screen._board.action)
	if not _check(is_instance_valid(screen._board.confirmation), "проверка заказа"): return false
	_key(KEY_TAB)
	return _check(screen._board.confirmation.action.has_focus(), "переход к сдаче с клавиатуры")

func _interrupted(queued: bool) -> bool:
	var previous: Dictionary = screen._data
	commands.clear()
	if not _review_order(): return false
	# Даём Rust завершить зал, приостанавливаем только получение ответа клиентом.
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	if not _check(game.pending == "settle" and commands.is_empty(), "ожидание расчёта без чтения"): return false
	if queued:
		_key(KEY_ENTER)
		var expected := {"action":"fulfill", "index":1}
		if count > 1: expected = {"action":"fulfill_batch", "index":1, "count":count}
		if not _check(game._after_settle.get("order") == expected,
				"сдача должна ожидать ответа в очереди"): return false
		commands.clear()
	game.set_process(true)
	if not await _page("home"): return false
	return _check(commands.is_empty() and game._after_settle.is_empty(), "нет повторной отправки и чтения") \
		and await _explained(previous)

func _next_room() -> bool:
	var previous: Dictionary = screen._data
	ticks = 0
	while screen._data.revision == previous.revision and game.last_error.is_empty(): await process_frame
	if not await _page("home"): return false
	return _check(commands.size() <= ticks and commands.all(func(req): return req == {"op":"lands"}),
		"допустимы только плановые чтения караула") and await _explained(previous)

func _layout(width: int, factor: float) -> bool:
	root.size = Vector2i(width, 720)
	# В headless смена размера окна сама не посылает сигнал для смены холста.
	root.size_changed.emit()
	root.content_scale_factor = factor
	for i in 5: await process_frame
	var board := screen._board
	if not _check(screen.size.is_equal_approx(Vector2(root.size) / factor), "размер холста карты"): return false
	if not _check(is_instance_valid(board) and not is_instance_valid(board.confirmation)
			and board.selected == 1 and board.quantity == count and board.choices[1].has_focus(),
			"выбор, количество и фокус после расчёта"): return false
	var hint := board._recheck
	return _check(hint.is_visible_in_tree() and hint.text.contains("Зал завершён") and hint.text.contains("Заказ не сдан")
			and hint.text.contains("Проверьте") and board.scroll.get_global_rect().encloses(hint.get_global_rect())
			and board.scroll.get_global_rect().encloses(board.action.get_global_rect()), "видимые пояснение и действие")

func _explained(previous: Dictionary) -> bool:
	for width in [740, 1280]:
		for factor in [1.0, 1.25]:
			if not await _layout(width, factor): return false
	var stock: String = game.snapshot.lands.plots[PLOT].stock
	var cost: String = game.snapshot.lands.orders[1].cost[PLOT]
	var rest := "Останется " + Lands.Stock.amount(str(int(stock) - int(cost) * count))
	var labels := screen._board._details.find_children("*", "Label", true, false)
	if not _check(labels.any(func(label): return label.is_visible_in_tree() and label.text == rest),
			"остаток по текущему запасу караула"): return false
	print("GL_LAND_ORDERS_ACK ", previous.revision, " -> ", screen._data.revision, " x", count)
	return _check(previous.revision != screen._data.revision and screen._data.key == game.snapshot.lands.key
		and screen._data.orders[1].completed == previous.orders[1].completed
		and screen._data.plots[0].stock == previous.plots[0].stock, "свежий снимок без списания")

func _submit_again() -> bool:
	var previous: Dictionary = screen._data
	commands.clear()
	if not _review_order(): return false
	_key(KEY_ENTER)
	if not await _page("home"): return false
	return _check(commands.size() == 1 and commands[0].key == previous.key and commands[0].revision == previous.revision
		and int(screen._data.orders[1].completed) == int(previous.orders[1].completed) + count
		and screen._board._notice.is_visible_in_tree() and not screen._board._recheck.visible,
		"только новое подтверждение должно сдать заказ ровно один раз")
