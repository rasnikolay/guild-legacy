extends "res://verification/split_entry.gd"

# Обычная карта, ни одной команды отправки в обход проверки двух отрядов.
var _sent := []
var _assignments := {}


func _open_board() -> bool:
	var party = _map._party
	party._tabs[party._ids.find(_owner)].pressed.emit()
	if not _check(party.slots == _original and party._split.is_visible_in_tree(),"Нужен исходный строй тройки"):
		return false
	party._split.pressed.emit()
	if not await _wait("map"):
		return false
	var board = party.teams
	var second := _route_index(board._roads,7)
	if not _check(second > 0 and board._road.is_visible_in_tree() and not board._road.disabled,"Второй путь недоступен"):
		return false
	board._road.select(second)
	board._road.item_selected.emit(second)
	if not await _wait("map"):
		return false
	var command: Dictionary = _sent.back()
	return _check(command.op == "teams_preview" and not command.has("goal_key") and not command.has("second_goal_key")
		and board._path(1).id == 7 and not board._start.disabled,"Без выбора обе цели пропускаются")


func _pick_goal(side: int, index: int) -> bool:
	var board = _map._party.teams
	var button: OptionButton = board._goals[side]
	if not _check(button.is_visible_in_tree() and not button.disabled and button.item_count > index+1,"Нет доступного выбора вещи"):
		return false
	var before: String = board._token
	button.select(index+1)
	button.item_selected.emit(index+1)
	if not _check(board._token.is_empty() and board._start.disabled,"При смене цели старое подтверждение осталось доступно"):
		return false
	if not await _wait("map"):
		return false
	var command: Dictionary = _sent.back()
	if not _check(command.op == "teams_preview" and not board._start.disabled and not board._token.is_empty()
			and board._token != before and command.key == board._path(0).key and command.second_key == board._path(1).key,
			"Нужна новая общая проверка"):
		return false
	for i in 2:
		var field := "goal_key" if i == 0 else "second_goal_key"
		var selected: int = board._goals[i].selected
		if selected == 0:
			if not _check(not command.has(field),"Передан пустой ключ"):
				return false
		elif not _check(command.get(field) == board._path(i).loot[selected-1].goal_key,"Ключ другой стороны"):
			return false
	return _check(button.selected == index+1 and _game.snapshot.runs.is_empty(),"Цель сброшена или отряд ушёл до подтверждения")


func _switch_second() -> bool:
	var board = _map._party.teams
	var token: String = board._token
	var first: String = _sent.back().goal_key
	var original: int = board._road.selected
	for index in [_route_index(board._roads,1),original]:
		if not _check(index > 0 and index != board._road.selected,"Нужна другая пройденная дорога"):
			return false
		board._road.select(index)
		board._road.item_selected.emit(index)
		if not _check(board._token.is_empty() and board._start.disabled,"Смена дороги оставила подтверждение"):
			return false
		board._start.pressed.emit()
		if not await _wait("map"):
			return false
		var review: Dictionary = _sent.back()
		if not _check(review.op == "teams_preview" and review.get("goal_key") == first
				and not review.has("second_goal_key") and review.second_key == board._roads[index].key
				and board._goals[1].selected == 0 and board._goals[0].selected == 1
				and board._token != token and not board._start.disabled and _game.snapshot.runs.is_empty()
				and not _sent.any(func(row): return row.op == "confirm"),"Изменение Б должно снять только его цель и обновить общее подтверждение"):
			return false
	return true


func _launch_pair() -> bool:
	var party = _map._party
	var board = party.teams
	var revision: String = _game.snapshot.revision
	if not await _open_board() or not await _pick_goal(0,0) or not await _pick_goal(1,0):
		return false
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	root.push_input(event,true)
	if not await _wait("map") or not _check(not board.visible and party.visible
			and _sent.back() == {"op":"map","refresh":true},"Esc должен закрыть сравнение через обновление карты"):
		return false
	if not _check(party.slots == _original and _game.snapshot.revision == revision
			and _game.snapshot.runs.is_empty(),"Esc должен сохранить все пять мест"):
		return false
	if not await _open_board() or not await _pick_goal(0,0) or not await _pick_goal(1,0):
		return false
	if not await _switch_second() or not await _pick_goal(1,1):
		return false
	if not _check(board._goals[0].selected == 1 and _game.snapshot.revision == revision,"Смена Б затронула А или кампанию"):
		return false
	var preview: Dictionary = _sent.back()
	var token: String = board._token
	board._start.pressed.emit()
	if not await _wait("home") or not _check(_sent.count({"op":"confirm","key":token}) == 1
			and _game.snapshot.runs.size() == 2,"Одна общая отправка должна создать ровно два похода"):
		return false
	for row in _game.snapshot.runs:
		var side: int = preview.slots.find(row.slots)
		if not _check(side >= 0 and row.route_id == [2,7][side] and row.difficulty == 0 and row.speed == 2
				and row.goal_selected and row.goal_name is String and not row.goal_name.is_empty()
				and not row.get("repeat",false) and not row.get("away",false),"Поход не совпал с выбором"):
			return false
		_assignments[row.id] = row.duplicate(true)
	return _check(_assignments.size() == 2,"Нужны два номера назначений")


func _check_reports() -> bool:
	while not _game.snapshot.runs.is_empty() and Time.get_ticks_msec() < _deadline:
		await process_frame
		if not _game.pending.is_empty():
			OS.delay_msec(2)
	if not _check(_game.snapshot.runs.is_empty(),"Оба итога не получены"):
		return false
	var revision: String = _game.snapshot.revision
	var ids := _assignments.keys()
	var issues := {}
	for id in [ids[0],ids[1],ids[0]]:
		_game._read_report(id)
		if not await _wait("receipt"):
			return false
		var report: Dictionary = _game.get_node("Receipt")._attempt
		var row: Dictionary = _assignments[id]
		if not _check(report.run_id == id and report.slots == row.slots and report.route_id == row.route_id
				and report.goal_selected and report.goal_name == row.goal_name and report.won == (report.find_id != "")
				and (report.won or not report.goal_met),"Итог не относится к выбранному отряду"):
			return false
		if issues.has(id):
			if not _check(issues[id] == report.find_id,"Повторный просмотр изменил номер выдачи"):
				return false
		elif not _check(not report.won or report.find_id not in issues.values(),"Два итога показывают одну выдачу"):
			return false
		issues[id] = report.find_id
		if not await _go("home") or not _check(_game.snapshot.revision == revision,"Чтение итога изменило кампанию"):
			return false
	return true


func _arrange() -> bool:
	if not await _go("map"):
		return false
	var index := _route_index(_map._routes, 2)
	if not _check(index >= 0, "Нет первого пути"):
		return false
	# После завершения главы карта сама открывает панораму поверх карточек.
	if _map._places.visible:
		_map._places.choose.pressed.emit()
		if not await _wait("map") or not _check(not _map._places.visible,"Панорама должна вернуть выбор пути"):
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
	party.requested.connect(func(request): _sent.append(request.duplicate(true)))
	return await _launch_pair()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 2 and args[1] == "check"
			and _isolated(args[0]), "Нужна новая изолированная папка с меткой"):
		return
	_deadline = Time.get_ticks_msec() + 90000
	_game = load("res://studio/main.tscn").instantiate()
	_game.muted = true
	_game.studio_root = args[0].path_join("r02-studio-v4")
	root.add_child(_game)
	_map = _game.get_node("Map")
	_fight = _game.get_node("Fight")
	if not await _wait("home") or not await _prepare():
		return
	_original = [_owner, _team[0], "", "", _team[1]]
	if not await _clear_road(1) or not await _clear_road(2) or not await _clear_road(7):
		return
	if not await _arrange() or not await _check_reports():
		return
	_game.queue_free()
	await process_frame
	await process_frame
	print("GL_TEAM_GOAL_ENTRY_OK")
	quit(0)
