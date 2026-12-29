extends "res://verification/lands_live.gd"

# Тестовый архив Rust копируется только в изолированный HOME.
# Пустой и импортированный слоты создаются через обычные команды приложения.
const Board := preload("res://studio/lands/guild_orders.gd")
var folder := ""

func _run() -> void:
	var home := OS.get_environment("HOME")
	folder = OS.get_user_data_dir().path_join("orders-%d" % Time.get_ticks_usec())
	if DisplayServer.get_name() != "headless" or not home.begins_with("/private/tmp/gl-") \
			or OS.get_environment("CFFIXED_USER_HOME") != home or not folder.begins_with(home + "/") \
			or DirAccess.dir_exists_absolute(folder) or DirAccess.make_dir_absolute(folder) != OK:
		push_error("Нужен новый изолированный профиль.")
		quit(1)
		return
	create_timer(35).timeout.connect(func(): quit(1))
	bridge = ClassDB.instantiate(&"GuildStudio")
	var init := {"op":"init", "root":folder.path_join("r02-studio-v4")}
	if _request(init).is_empty():
		quit(1)
		return
	screen = Lands.new()
	root.add_child(screen)
	screen.requested.connect(func(command): pending.append(command))
	screen.open()
	if not _pump():
		quit(1)
		return
	if OS.get_cmdline_user_args().has("legacy"):
		if _check(not screen._jobs.visible, "Без orders вход должен быть скрыт"):
			print("GL_LAND_ORDERS_LEGACY_OK")
		quit(1 if failed else 0)
		return
	var archive := home.path_join("orders.glstudio")
	if not _check(FileAccess.file_exists(archive) and not DirAccess.open(home).is_link(archive), "Требуется учебный orders.glstudio") \
			or not _empty_slot() or not _import_slot(archive) or not _test_surrender():
		quit(1)
		return
	bridge = ClassDB.instantiate(&"GuildStudio")
	var again := _request(init)
	if not again.is_empty():
		_check(again.home.lands.orders == screen._data.orders, "Перезапуск должен сохранить заказы")
	if not failed: print("GL_LAND_ORDERS_LIVE_OK")
	quit(1 if failed else 0)

func _empty_slot() -> bool:
	if not _check(screen._jobs.visible, "Доступность заказов"): return false
	screen._jobs.pressed.emit()
	if not _check(screen._board.action.disabled, "Без улучшений сдача недоступна"): return false
	screen._board.close()
	screen._back.pressed.emit()
	return _pump()

func _import_slot(path: String) -> bool:
	if _request({"op":"saves"}).is_empty(): return false
	var preview := _request({"op":"preview", "path":path})
	if preview.is_empty(): return false
	var imported := _request({"op":"confirm_copy", "key":preview.view.preview.key})
	if not _check(imported.get("page") == "home", "Перенос должен завершиться во дворе"): return false
	screen.open()
	return _pump()

func _reject(command: Dictionary) -> Dictionary:
	if not _check(bridge.submit(JSON.stringify(command)), "Отправка прежнего приказа"): return {}
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		var raw: String = bridge.poll()
		if raw.is_empty():
			OS.delay_msec(1)
			continue
		var answer: Variant = JSON.parse_string(raw)
		if _check(answer is Dictionary and answer.get("ok") == false and answer.get("page") == "home",
				"Устаревший приказ должен быть отклонён"): return answer
		return {}
	_check(false, "Срок ответа устаревшего приказа")
	return {}

func _confirm(index: int) -> Dictionary:
	screen._board.choices[index].pressed.emit()
	if not _check(not screen._board.action.disabled, "Для проверки нужен доступный заказ"): return {}
	screen._board.action.pressed.emit()
	var button := screen._board.confirmation.action
	button.pressed.emit()
	button.pressed.emit()
	if not _check(pending.size() == 1 and pending[0].order == {"action":"fulfill", "index":index},
			"Подтверждение должно отправить один приказ"): return {}
	return pending.pop_front()

func _stale() -> bool:
	var original := screen._wallet
	var view := _request({"op":"lands"})
	var call := _confirm(1)
	if call.is_empty() or view.is_empty(): return false
	var denied := _reject(call)
	if denied.is_empty(): return false
	screen.receive(denied)
	if not _check(screen._retry.has_focus() and screen._wallet == original and screen._data.revision == view.home.lands.revision,
			"При смене ключа нет выплаты"): return false
	screen._retry.pressed.emit()
	return _pump() and _check(screen._board.selected == 1 and pending.is_empty(), "Повтор должен вернуть только обзор")

func _deliver(index: int) -> bool:
	var previous := screen._data
	var order: Dictionary = previous.orders[index]
	var wallet := screen._wallet
	var request := _confirm(index)
	if request.is_empty(): return false
	var response := _request(request)
	if response.is_empty(): return false
	screen.receive(response)
	if not _check(screen._board.choices[index].has_focus() and screen._board._notice.visible,
			"Успех должен вернуть фокус к заказу"): return false
	for key in ["gold", "metal"]:
		_check(screen._wallet[key] == Board.balance(wallet[key], order[key]), "Изменение казны")
	for plot in previous.plots:
		var i := int(plot.index)
		if plot.rate == "0":
			_check(screen._data.plots[i].stock == Board.balance(plot.stock, order.cost[i], true), "Остаток без притока")
	_check(screen._data.orders[index].completed == Board.balance(order.completed, "1"), "Одна сдача")
	var duplicate := _reject(request)
	if duplicate.is_empty(): return false
	return _check(duplicate.home.lands.revision == screen._data.revision and duplicate.home.gold == screen._wallet.gold
		and duplicate.home.metal == screen._wallet.metal, "Повтор не должен менять казну и ревизию")

func _test_surrender() -> bool:
	# Отзываем караулы учебного профиля для точной сверки остатков.
	for plot in screen._data.plots:
		if plot.guard != "":
			screen._select(int(plot.index))
			screen._recall.pressed.emit()
			screen._dialog.action.pressed.emit()
			if not _pump(): return false
	screen._jobs.pressed.emit()
	if not _stale() or not _deliver(1): return false
	# Отказ на дубль также выдаёт свежий ключ.
	screen._refresh()
	if not _pump() or not _deliver(0): return false
	var wallet := screen._wallet
	var orders: Array = screen._data.orders
	screen._board.close()
	screen._refresh()
	if not _pump(): return false
	screen._back.pressed.emit()
	if not _pump(): return false
	var saves := _request({"op":"saves"})
	if saves.is_empty(): return false
	var path := folder.path_join("completed.glstudio")
	for entry in saves.view.rows:
		if entry.current:
			if _request({"op":"export", "key":entry.key, "path":path}).is_empty(): return false
			if not _import_slot(path): return false
			return _check(screen._wallet == wallet and screen._data.orders == orders, "Перенос должен сохранить сдачи и казну")
	return _check(false, "Нет активного слота")
