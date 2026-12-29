extends "res://verification/source_choice.gd"


func _priced(credited: bool) -> Dictionary:
	var view := _options()
	var need := 7 if credited else 13
	view.focus = {"id":"a","title":"Покупка","cost":{"gold":18,"metal":2},"have":{"gold":18-need,"metal":2},
		"missing":{"gold":need,"metal":0},"selected":false}
	view.opening_enabled = false
	if not credited:
		view.runs = [{"id":"8","title":"Соседи","room":3,"speed":2,"paused":false,"slots":["3","","","",""]}]
	for route in view.routes:
		route.payout.metal = 0
		route.payout.missing_after = {"gold":maxi(need-int(route.payout.gold),0),"metal":0}
		if credited:
			route.key += "-fresh"
			route.loot[0].goal_key += "-fresh"
	view.routes[2].payout.with_active = {"focus_id":"a","gold":7,"attempt_id":"11","assignment_id":"8"}
	return view


func _after_income() -> bool:
	var board = _map._places
	_map.present(_priced(false))
	_map._show_places(1)
	board._steps[0].grab_focus()
	board._cycle(1)
	var before: String = board._facts.get_parsed_text()
	if board._selected != 2 or not before.contains("Не хватит 7 золота") or not before.contains("Не хватит 4 золота") or before.contains("На покупку хватит"):
		return false
	var fresh := _priced(true)
	_map.refresh_live({"runs":[],"focus":fresh.focus})
	if _calls != [{"op":"map","refresh":true}] or board.visible:
		return false
	_map.present(fresh)
	if not board.visible or board._selected != 2 or not board._steps[0].has_focus() or _map._party.slots != TEAM:
		return false
	var text: String = board._facts.get_parsed_text()
	for expected in ["50% за победу","+6 золота · щит 32","Не хватит 1 золота","+9 золота · щит 40 · ОЗ врагов +25%"]:
		if not text.contains(expected):
			return false
	if text.count("На покупку хватит") != 2 or text.contains("Не хватит 7 золота"):
		return false
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	board.handle(event)
	return not board.visible and _calls.size() == 1 and _map.selection() == Vector2i(4,0) and _map._goal.is_empty()


func _missing_data() -> bool:
	var view := _priced(true)
	var current: Dictionary = view.routes[2]
	var plain := Sources.compare(view.routes,current,{})
	if plain.has("prices") or plain.rows.size() != 2:
		return false
	for invalid in [null,{"gold":0},{"gold":0.5,"metal":0},{"gold":1,"metal":0}]:
		view.routes[1].payout.missing_after = invalid
		var facts := Sources.compare(view.routes,current,{"focus":view.focus})
		if not facts.has("prices") or facts.prices.size() != 3 or not facts.prices[2].balance.is_empty():
			return false
	return true


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	if not _missing_data():
		push_error("Без подтверждённого остатка нельзя обещать достаток")
	elif not _after_income():
		push_error("Обновление должно сохранить осмотр и сравнить отдельные выплаты")
	else:
		print("GL_SOURCE_BALANCE_OK")
		quit()
		return
	quit(1)
