extends "res://verification/lands_entry.gd"

# Фоновый поход единственного защитника. После стройки не остаётся
# ни караула, ни таймера, который мог бы случайно обновить гарнизон.
var commands: Array[Dictionary] = []


func _recall() -> bool:
	if not await _enter(bar.cells.wheat, PLOT): return false
	while screen._data.plots[PLOT].remaining_secs > 0:
		await process_frame
	_click(screen._recall)
	await process_frame
	_click(screen._dialog.action)
	if not await _page("home"): return false
	if not _check(screen._timer.is_stopped() and screen._data.candidates[0].free, "отзыв последнего защитника"): return false
	_click(screen._back)
	return await _returned()


func _depart(with_guard := true) -> bool:
	var id: String = game.snapshot.lands.candidates[0].id
	_click(game.get_node("Home")._buttons.begin)
	if not await _page("map"): return false
	var route: Dictionary = game.get_node("Map")._routes[0]
	game._send({"op":"depart", "key":route.key, "slots":[game.snapshot.founder_id, id if with_guard else "", "", "", ""], "background":true})
	if not await _page("home") or not await _enter(bar.cells.wheat, PLOT): return false
	return _check(not game.snapshot.runs.is_empty() and not screen._data.candidates[0].free,
			"спутник должен быть занят")


func _queued_payment() -> bool:
	while not screen._data.plots[PLOT].can_upgrade: await process_frame
	_click(screen._back)
	if not await _returned() or not await _depart(false): return false
	_click(screen._improve)
	await process_frame
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	if not _check(game.pending == "settle", "завершение зала при открытой смете"): return false
	_click(screen._dialog.action)
	if not _check(game._after_settle.get("order", {}).get("action") == "upgrade", "подтверждение в очереди"): return false
	game.set_process(true)
	if not await _page("home"): return false
	if not _check(is_instance_valid(screen._dialog) and screen._dialog.cancel.has_focus()
			and screen._data.plots[PLOT].can_upgrade, "после расчёта показать свежую смету без оплаты"): return false
	_key(KEY_ESCAPE)
	while not game.snapshot.runs.is_empty(): await process_frame
	return true


func _finish_run() -> bool:
	while not game.snapshot.runs.is_empty() and game.last_error.is_empty():
		await process_frame
	return _check(game.last_error.is_empty() and game.snapshot.lands.candidates[0].free
			and screen._data.revision == game.snapshot.lands.revision and screen._data.candidates[0].free,
			"после похода гарнизон должен сразу получить свободного спутника и свежую ревизию")


func _idle_map() -> bool:
	if not await _depart(): return false
	commands.clear()
	screen._guard.grab_focus()
	if not await _finish_run(): return false
	if not _check(commands.is_empty() and screen._guard.has_focus(), "сохранить фокус без дополнительных чтений"): return false
	_key(KEY_ENTER)
	if not _check(not screen._dialog._choices[0].disabled, "спутник должен быть доступен при первом открытии"): return false
	_key(KEY_ESCAPE)
	_click(screen._back)
	return await _returned()


func _open_roster() -> bool:
	if not await _depart(): return false
	commands.clear()
	_click(screen._guard)
	var old := screen._dialog
	if not _check(old._choices[0].disabled and old._choices.size() > 1, "занятый спутник и свободное место для найма"): return false
	old._choices[1].grab_focus()
	if not await _finish_run(): return false
	var dialog := screen._dialog
	if not _check(is_instance_valid(dialog) and not dialog._choices[0].disabled and dialog._choices[1].has_focus()
			and dialog.action.disabled and commands.is_empty(), "обновить открытый гарнизон без приказа и потери фокуса"): return false
	_key(KEY_ESCAPE)
	_click(screen._back)
	return await _returned()


func _queued_exit() -> bool:
	if not await _depart(): return false
	# Обработка ответа приостановлена, физические такты и настоящий Rust продолжают работать.
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	if not _check(game.pending == "settle", "завершение зала без чтения карты"): return false
	commands.clear()
	_click(screen._back)
	if not _check(game._after_settle.get("op") == "land", "выход в очереди до подтверждения зала"): return false
	game.set_process(true)
	if not await _returned(): return false
	return _check(commands.size() == 2 and commands[0].revision != commands[1].revision
			and commands[1].order == {"action":"settle"}, "выход должен заменить старый расчёт свежим за одно нажатие")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/"), "только изолированный HOME"): return
	deadline += 90000
	if not await _start(): return
	root.size = Vector2i(1280,720)
	screen = game._lands
	bar = game.get_node("Home")._ledger.bar
	screen.requested.connect(func(request): commands.append(request))
	if not await _copy() or not await _assign() or not await _enter(bar.cells.wheat, PLOT): return
	if not await _queued_payment() or not await _upgrade() or not await _recall(): return
	if not await _idle_map() or not await _open_roster() or not await _queued_exit(): return
	print("GL_LANDS_SETTLE_OK")
	quit()
