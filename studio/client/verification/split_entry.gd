extends "res://verification/squad_entry.gd"

# Тот же изолированный вход, но обе группы отправляются одной кнопкой.
# Пустоты в заднем ряду должны сохраниться и после обновления карты.
var _original: Array
var _times := []


func _route_index(routes: Array, id: int) -> int:
	for i in routes.size():
		if routes[i].id == id and routes[i].difficulty == 0 and not routes[i].key.is_empty():
			return i
	return -1


func _clear_road(id: int) -> bool:
	if not await _go("map"):
		return false
	var index := _route_index(_map._routes, id)
	if not _check(index >= 0, "Нет открытого пути для подготовки"):
		return false
	_map.party_requested.emit({"op":"depart", "key":_map._routes[index].key, "slots":_original})
	if not await _wait("fight") or not await _speed(4) or not await _wait("receipt"):
		return false
	var result: Dictionary = _game.get_node("Receipt")._attempt
	if not _check(result.won and result.route_id == id and result.slots == _original, "Тройка не освоила выбранный путь"):
		return false
	return await _go("home")


func _preview_split() -> bool:
	if not await _go("map"):
		return false
	var index := _route_index(_map._routes, 1)
	if not _check(index >= 0, "Нет первого пути"):
		return false
	_map._choose_path(index)
	_map.get_node("%Company").pressed.emit()
	var party = _map._party
	if not _check(party.is_visible_in_tree() and party.free_draft().size() == 5, "Не открылся свободный строй"):
		return false
	for i in _original.size():
		if _original[i] == "":
			continue
		party._tabs[party._ids.find(_original[i])].pressed.emit()
		party._places[i].pressed.emit()
	if not _check(party.slots == _original and party._split.is_visible_in_tree(), "Недоступно разделение тройки"):
		return false
	party._split.pressed.emit()
	if not await _wait("map"):
		return false
	var board = party.teams
	var second := _route_index(board._roads, 7)
	if not _check(second > 0 and board._road.is_visible_in_tree() and not board._road.disabled
			and not board._status.text.contains("Прошлый выход"), "Прежний результат на другом пути"):
		return false
	board._road.select(second)
	board._road.item_selected.emit(second)
	if not await _wait("map"):
		return false
	return _check(not board._start.disabled and board._back.text == "Вернуть тройку   Esc"
		and board._path(1).id == 7, "Не подтверждены оба пути и возврат")


func _dispatch_split() -> bool:
	if not await _preview_split():
		return false
	_map._party.teams._start.pressed.emit()
	if not await _wait("home") or not _check(_game.snapshot.runs.size() == 2, "Ожидались два назначения"):
		return false
	for row in _game.snapshot.runs:
		if row.slots == [_owner, _team[0], "", "", ""] and row.route_id == 1:
			_pair = row.id
		if row.slots == ["", "", "", "", _team[1]] and row.route_id == 7:
			_solo = row.id
	if not _check(not _pair.is_empty() and not _solo.is_empty(), "Сменились места или дороги"):
		return false
	while not _game.snapshot.runs.is_empty() and Time.get_ticks_msec() < _deadline:
		await process_frame
		if not _game.pending.is_empty():
			OS.delay_msec(2)
	return _check(_game.snapshot.runs.is_empty(), "Окно не завершено")


func _review_split() -> bool:
	for id in [_pair, _solo]:
		_game._read_report(id)
		if not await _wait("receipt"):
			return false
		var report: Dictionary = _game.get_node("Receipt")._attempt
		if not _check(report.run_id == id and report.won == (id == _pair)
				and report.get("timing") is Dictionary and report.timing.get("activity") is Dictionary,
				"Не подтверждены раздельные исходы и закрытое окно для №" + id):
			return false
		if id == _solo and not _check(report.room == 1 and report.members.size() == 1
				and report.members[0].hero_id == _team[1] and int(report.members[0].xp) == 0,
				"Не совпали герой, зал или опыт одиночки"):
			return false
		_times.append(preload("res://r02/receipt/income.gd")._clock(int(report.timing.active_units)))
		if not await _go("home"):
			return false
	return true


func _restore_party() -> bool:
	var revision: String = _game.snapshot.revision
	if not await _preview_split():
		return false
	var party = _map._party
	var board = party.teams
	var line: String = board._status.text.get_slice("\n", 0)
	if not _check(line.begins_with("Прошлый выход · А победил · в бою " + _times[0])
			and line.ends_with("Б №%s один выбыл в зале 1, опыт +0 · в бою %s" % [_team[1], _times[1]]),
			"Подготовка не показала оба итога и их время"):
		return false
	board._options[1].pressed.emit()
	if not _check(board._outcome.is_visible_in_tree() and board._outcome.text.begins_with("Если победит только Б")
			and board._status.text.begins_with(line), "Условный прогноз подменил прошлый выход"):
		return false
	var calls := []
	party.requested.connect(func(request): calls.append(request))
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc, true)
	if not await _wait("map"):
		return false
	return _check(calls == [{"op":"map", "refresh":true}] and not board.visible
		and party.is_visible_in_tree() and party.slots == _original and party.free_draft() == _original
		and _game.snapshot.runs.is_empty() and _game.snapshot.revision == revision,
		"Esc должен вернуть все пять мест без отправки и повторной выдачи")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 2 and args[1] == "check"
			and _isolated(args[0]), "Нужна новая изолированная папка с меткой"):
		return
	_game = load("res://studio/main.tscn").instantiate()
	_game.muted = true
	_game.studio_root = args[0].path_join("r02-studio-v4")
	root.add_child(_game)
	_map = _game.get_node("Map")
	_fight = _game.get_node("Fight")
	if not await _wait("home") or not await _prepare():
		return
	_original = [_owner, _team[0], "", "", _team[1]]
	if not await _clear_road(1) or not await _clear_road(7) or not await _dispatch_split():
		return
	if not await _review_split() or not await _restore_party():
		return
	_game.queue_free()
	await process_frame
	await process_frame
	print("GL_SPLIT_ENTRY_OK")
	quit(0)
