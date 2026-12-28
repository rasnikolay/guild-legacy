extends "res://verification/find_price.gd"


func _team_price() -> bool:
	var board = _map._party.teams
	var started: Dictionary = JSON.parse_string("""{"campaign_id":"4","revision":"21","runs":[
		{"id":"5","attempt_id":"5","assignment_id":"5","route_id":4,"difficulty":0,"goal_selected":true,"slots":["3","","","",""]},
		{"id":"4","attempt_id":"4","assignment_id":"4","route_id":0,"difficulty":0,"goal_selected":true,"slots":["1","2","","",""]}]}""")
	var report: Dictionary = JSON.parse_string(WIRE)
	report.run_id = "5"
	report.attempt_id = "5"
	report.find_id = "8"
	report.salvage_find.item_id = "8"
	report.salvage_find.remaining.gold = "6"
	report.focus.have.gold = 24
	started.focus = report.focus.duplicate(true)
	started.focus.have.gold = 12
	started.focus.missing.gold = 6
	_game.snapshot = {"campaign_id":"4","revision":"20","runs":[]}
	_map._party._snapshot = _game.snapshot.duplicate(true)
	_map._map_focus = started.focus.duplicate(true)
	board.focus = started.focus.duplicate(true)
	board.show()
	board._waiting = "confirm"
	board.goals_enabled = true
	board._route = {"id":0,"difficulty":0}
	board._roads.append(board._route)
	board._roads.append({"id":4,"difficulty":0})
	board._road.add_item("А")
	board._road.add_item("Б")
	board._road.select(1)
	board._second_road = 1
	board._road.show()
	board._teams = [{"slots":["1","2","","",""]},{"slots":["3","","","",""]}]
	board._selected[0] = 1
	board._selected[1] = 2
	_game._report_id = "5"
	var home := {"campaign_id":"4","revision":"27"}
	for change in ["slots","campaign","revision","attempt","missing",""]:
		var next := started.duplicate(true)
		_map._party._snapshot.revision = "20"
		match change:
			"slots": next.runs[1].slots.reverse()
			"campaign": next.campaign_id = "8"
			"revision": _map._party._snapshot.revision = "19"
			"attempt": next.runs[0].attempt_id = "6"
			"missing": next.runs.pop_back()
		_game._remember_find(next,false)
		if not change.is_empty() and not _game._issued_candidate(report,home).is_empty():
			return false
	var current: Dictionary = _game._issued_candidate(report,home)
	if current.get("item_id") != "8" or _game._find_origins["4"].attempt != "4":
		return false
	_game._report_id = "4"
	var hit := report.duplicate(true)
	hit.merge({"run_id":"4","attempt_id":"4","goal_met":true,"find_id":"7"},true)
	hit.erase("salvage_find")
	if not _game._issued_candidate(hit,home).is_empty():
		return false
	_game._report_id = "5"
	for field in ["focus","find_id","attempt_id","goal"]:
		var other := report.duplicate(true)
		if field == "focus":
			other.focus.cost.gold += 1
		elif field == "goal":
			other.focus.id = "other"
			other.salvage_find.focus_id = "other"
		else:
			other[field] = "7"
		if not _game._issued_candidate(other,home).is_empty():
			return false
	_game._find_origins.clear()
	return current == _game._issued_candidate(report,home) and _game.calls.is_empty()


func _run() -> void:
	var yard := preload("res://studio/home.gd").new()
	yard.name = "Home"
	_game.add_child(yard)
	_receipt.name = "Receipt"
	_map.name = "Map"
	_bag.name = "Bag"
	for node in [_receipt,_map,_bag]:
		_game.add_child(node)
	root.add_child(_game)
	var ok := _team_price()
	_game.free()
	if ok:
		print("GL_TEAM_FIND_PRICE_OK")
	else:
		push_error("Обе попытки должны сохранить адрес цели без подмены выдачи")
	quit(0 if ok else 1)
