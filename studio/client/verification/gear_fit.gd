extends "res://verification/loot_route.gd"

var gear


func _preset(save: bool) -> bool:
	if not _tap(gear._open_sets): return false
	var sets = gear._sets
	if not _tap(sets._save if save else sets._apply) or not await _page("gear"): return false
	if not _tap(sets._confirm) or not await _page("gear"): return false
	_key(KEY_ESCAPE)
	return _check(not sets.visible and sets._rows[0].matches_current,"набор должен совпадать с надетым")


func _run() -> void:
	if not await _start(): return
	if not _tap(game.get_node("Home")._buttons.gear) or not await _page("gear"): return
	gear = game.get_node("Gear")
	await _resize(740,1.25)
	if gear._worn(0).id != "1":
		var index: int = gear._index_of(gear._catalog.rows,"1")
		if not _check(index >= 0,"исходный клинок должен быть в сумке"): return
		if not _tap(gear._rows[index]) or not _tap(gear._equip) or not await _page("gear"): return
	var before: String = gear._worn(0).id
	if not await _preset(true): return
	if not _tap(gear._goal): return
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	if not _tap(gear._fit) or not await _page("gear"): return
	if not _check(not gear._offer.rows.is_empty(),"нужна замена"): return
	var receiver: String = gear._offer.rows[0].hero_name
	if not _tap(gear._choice.buttons.back()) or not await _page("gear"): return
	var after: String = gear._worn(0).id
	gear._hover(0)
	if not _check(before == "1" and after == "2" and receiver in gear._board.result and not gear._undo.disabled,
			"наведение сохраняет итог и отмену"): return
	if not _tap(gear._more): return
	var description: String = gear._choice.list.get_child(0).text
	if not _check(receiver in description and "№"+before in description and "№"+after in description,
			"подтверждённая замена с получателем"): return
	_key(KEY_ESCAPE)
	if not await _preset(false): return
	if not _check(gear._worn(0).id == before and gear._undo.disabled,"вернулся прежний состав"): return
	if not _tap(gear._more): return
	if not _check(gear._board.result.is_empty() and gear._choice.heading.text != "Подбор применён"
			and gear._choice.list.get_child(0).text != description,"после применения набора устаревшего итога быть не должно"): return
	print("GEAR_FIT_OK")
	quit(0)
