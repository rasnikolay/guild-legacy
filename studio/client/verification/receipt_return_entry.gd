extends "res://verification/squad_entry.gd"

var _bag
var _receipt
var _rules
var _slots: Array


func _win() -> bool:
	if not await _go("map"):
		return false
	for route in _map._routes:
		if int(route.id) != 4 or int(route.difficulty) != 0 or route.key.is_empty():
			continue
		_map.party_requested.emit({"op":"depart","key":route.key,"slots":_slots.duplicate()})
		if not await _wait("fight"):
			return false
		if _fight._speed != 4 and not await _speed(4):
			return false
		if not await _wait("receipt"):
			return false
		var row: Dictionary = _receipt._attempt
		return _check(row.won and row.slots == _slots and row.route_id == 4 and row.difficulty == 0
				and row.get("goal_selected") == false and row.get("journal_link") is Dictionary and row.journal_link.get("tasks") == true, "Нет выдачи выбранной группы без цели")
	return _check(false, "Нет открытой дороги")


func _enable_sort(first: String) -> bool:
	if not await _go("home") or not await _go("bag"):
		return false
	if not _check(_bag._rows.has(first) and _bag._rules_button.is_visible_in_tree(), "Нет первой вещи или правил"):
		return false
	_bag._rules_button.pressed.emit()
	_rules._enabled.button_pressed = true
	for i in [1, 2]:
		_rules._menus[i].select(1)
	_rules._trial.pressed.emit()
	if not await _wait("bag") or not _check(_rules._confirm.is_visible_in_tree(), "Нет пробы правила"):
		return false
	_rules._confirm.pressed.emit()
	if not await _wait("bag") or not _check(_rules._saved.automatic and _rules._saved.green == 1
			and _rules._saved.blue == 1 and _bag._rows.has(first), "Правило должно сохранить первую вещь"):
		return false
	_rules._back.pressed.emit()
	return await _go("home")


func _restore(first: String, second: Dictionary) -> bool:
	var id: String = second.find_id
	var button: Button = _receipt.get_node("%Bag")
	var revision: String = _game.snapshot.revision
	if not _check(not second.has_find and second.auto_available and second.return_info.id == id
			and _receipt.find_origin.is_empty() and button.is_visible_in_tree() and button.text == "Вернуть №" + id,
			"После разбора нужен возврат именно второй вещи"):
		return false
	button.pressed.emit()
	if not await _wait("bag"):
		return false
	var offer: Dictionary = _rules._offer
	if not _check(_rules.is_visible_in_tree() and _rules._record == id and offer.get("item_id") == id
			and offer.rows.size() == 1 and offer.rows[0].id == id and int(second.auto_metal) == offer.metal
			and _game.snapshot.revision == revision and _bag._rows.has(first) and not _bag._rows.has(id),
			"Проба должна сохранить первую вещь и указать цену возврата второй"):
		return false
	var count: int = _bag._rows.size()
	if not _check(_rules._confirm.is_visible_in_tree() and not _rules._confirm.disabled, "Нет подтверждения возврата"):
		return false
	_rules._confirm.pressed.emit()
	_rules._confirm.pressed.emit()
	if not await _wait("bag") or not _check(_bag._rows.size() == count + 1 and _bag._rows.has(first)
			and _bag._rows.has(id) and _bag._selected == id and _game.snapshot.metal == offer.metal_after
			and _rules._offer.is_empty(), "Возврат должен один раз восстановить выбранный экземпляр"):
		return false
	_rules._back.pressed.emit()
	_bag._back.pressed.emit()
	return await _wait("receipt")


func _same_issue(second: Dictionary, gold: String, wins: String, metal: String) -> bool:
	var row: Dictionary = _receipt._attempt
	return _check(row.run_id == second.run_id and row.attempt_id == second.attempt_id and row.slots == _slots
			and row.find_id == second.find_id and row.has_find and row.return_info.status == "returned"
			and not row.auto_available and row.journal_link == second.journal_link and row.goal_selected == false
			and _receipt.find_origin.get("item_id") == row.find_id and _receipt._return_id.is_empty()
			and _game.snapshot.gold == gold and _game.snapshot.wins == wins and _game.snapshot.metal == metal,
			"Возврат должен сохранить группу, попытку, выдачу и баланс")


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
	_receipt = _game.get_node("Receipt")
	_bag = _game.get_node("Bag")
	_rules = _bag._automatic
	if not await _wait("home") or not await _prepare():
		return
	_slots = [_owner, _team[0], _team[1], "", ""]
	# У №7 и №8 разная отделка. Оставляем №7 в сумке и сравниваем
	# №8 и №9 из одной шестёрки по names::labels.
	if not await _win() or not await _win():
		return
	var first: Dictionary = _receipt._attempt.duplicate(true)
	if not await _enable_sort(first.find_id):
		return
	var metal: String = _game.snapshot.metal
	if not await _win():
		return
	var second: Dictionary = _receipt._attempt.duplicate(true)
	if not _check(first.title == second.title and first.find_id == "8" and second.find_id == "9"
			and first.attempt_id != second.attempt_id, "Нужны разные одноимённые экземпляры"):
		return
	var gold: String = _game.snapshot.gold
	var wins: String = _game.snapshot.wins
	if not await _restore(first.find_id, second) or not _same_issue(second, gold, wins, metal):
		return
	var revision: String = _game.snapshot.revision
	if not _check(_receipt._gear.is_visible_in_tree() and not _receipt._gear.disabled, "Нет входа к возвращённой вещи"):
		return
	_receipt._gear.pressed.emit()
	if not await _wait("gear"):
		return
	var gear = _game.get_node("Gear")
	if not _check(gear._selected_id == second.find_id and gear._origin.get("item_id") == second.find_id,
			"Снаряжение должно открыть возвращённую вещь"):
		return
	gear._back.pressed.emit()
	if not await _wait("receipt") or not _same_issue(second, gold, wins, metal):
		return
	if not _check(_game.snapshot.revision == revision, "Просмотр не должен менять ревизию"):
		return
	_game.queue_free()
	await process_frame
	await process_frame
	print("GL_RECEIPT_RETURN_ENTRY_OK")
	quit(0)
