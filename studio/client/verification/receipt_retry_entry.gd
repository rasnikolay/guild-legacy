extends "res://verification/squad_entry.gd"

var _receipt
var _sets_page


func _choose_move(id: String) -> bool:
	if not await _go("progress"):
		return false
	var progress = _game.get_node("Progress")
	for action in progress._view.skills.actions:
		if action.id == id and not action.key.is_empty():
			_game._send({"op":"skill_preview", "key":action.key})
			break
	if not _check(_game.pending == "skill_preview", "Нет выбора приёма " + id) or not await _wait("progress"):
		return false
	_game._send({"op":"confirm", "key":progress._view.skill_offer.key})
	return await _wait("progress") and await _go("home")


func _confirm_set(save: bool) -> bool:
	var button: Button = _sets_page._save if save else _sets_page._apply
	if not _check(button.is_visible_in_tree() and not button.disabled and _sets_page.hero_id == _owner,
			"Нет доступного действия с набором героя"):
		return false
	button.pressed.emit()
	if not await _wait("gear") or not _check(_sets_page._confirm.is_visible_in_tree()
			and not _sets_page._confirm.disabled and _sets_page._offer.save == save,
			"Нет подтверждения выбранного действия"):
		return false
	_sets_page._confirm.pressed.emit()
	return await _wait("gear") and _check(_sets_page._offer.is_empty() and _sets_page._rows[0].matches_current,
			"Первый набор не совпадает с текущей подготовкой")


func _select_member(id: String) -> bool:
	for i in _receipt._attempt.members.size():
		if _receipt._attempt.members[i].hero_id == id and _receipt._tabs[i].is_visible_in_tree():
			_receipt._tabs[i].pressed.emit()
			return _check(_receipt._person == i and _receipt._compare.is_visible_in_tree(), "Не открыт личный итог")
	return _check(false, "Нет участника в итоге")


func _visit_sets(id: String, apply: bool) -> bool:
	if not _select_member(id):
		return false
	var attempt: String = _receipt._attempt.attempt_id
	var wins: String = _game.snapshot.wins
	var gold: String = _game.snapshot.gold
	_receipt._compare.pressed.emit()
	if not await _wait("gear") or not _check(_sets_page.is_visible_in_tree() and _sets_page.hero_id == id,
			"Открыты наборы другого героя"):
		return false
	if apply:
		_sets_page._tabs[0].pressed.emit()
		if not _check(not _sets_page._rows[0].matches_current, "Нужны разные варианты") or not await _confirm_set(false):
			return false
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc, true)
	if not await _wait("receipt"):
		return false
	return _check(_receipt._attempt.attempt_id == attempt and _receipt._compare.has_focus()
			and _receipt._attempt.members[_receipt._person].hero_id == id
			and _game.snapshot.wins == wins and _game.snapshot.gold == gold,
			"Esc не вернул исходный личный итог без выдачи")


func _repeat_route(slots: Array) -> bool:
	var first: Dictionary = _receipt._attempt
	var old: Dictionary = first.members[_receipt._person]
	if not _check(old.hero_id == _owner and old.facts.secondary == "sweep" and _receipt._retry.is_visible_in_tree(),
			"Смена набора подменила решение в первом бою"):
		return false
	_receipt._retry.pressed.emit()
	if not await _wait("map") or not _check(_map.selection() == Vector2i(6, 0) and _map._party.slots == slots
			and _game.snapshot.runs.is_empty() and _map._depart.is_visible_in_tree() and not _map._depart.disabled,
			"Повтор должен вернуть прежнюю подготовку без отправки"):
		return false
	_map._depart.pressed.emit()
	if not await _wait("fight") or not await _speed(4) or not await _wait("receipt"):
		return false
	if not _select_member(_owner):
		return false
	var next: Dictionary = _receipt._attempt
	var member: Dictionary = next.members[_receipt._person]
	var change := "Основной приём · Размах → Защитный удар"
	if not _check(next.comparable and next.retry_attempt_id == first.attempt_id
			and next.previous.attempt_id == first.attempt_id and next.attempt_id != first.attempt_id
			and member.facts.secondary == "brace_hit" and _receipt._results.is_visible_in_tree()
			and _receipt._results.text.contains(change + " · полезных применений %d → %d" % [old.useful.sweep, member.useful.brace_hit]),
			"Не показаны решения и счётчики героя из двух попыток"):
		return false
	return _select_member(_team[0]) and _check(not _receipt._results.text.contains(change),
			"Сравнение перенесено на второго героя")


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
	var gear = _game.get_node("Gear")
	_sets_page = gear._sets
	if not await _wait("home") or not await _prepare() or not await _choose_move("brace_hit") or not await _go("gear"):
		return
	gear._open_sets.pressed.emit()
	if not await _confirm_set(true):
		return
	_sets_page._back.pressed.emit()
	if not await _go("home") or not await _choose_move("sweep"):
		return
	var slots := [_owner, _team[0], "", "", ""]
	if not await _depart(slots) or not await _speed(4) or not await _wait("receipt"):
		return
	if not await _visit_sets(_team[0], false) or not await _visit_sets(_owner, true) or not await _repeat_route(slots):
		return
	_game.queue_free()
	await process_frame
	await process_frame
	print("GL_RECEIPT_RETRY_ENTRY_OK")
	quit(0)
