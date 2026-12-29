extends "res://verification/route_decision.gd"


func _chance() -> bool:
	var view := _offer_view()
	view.routes[0].loot = [{"name":"Вещь","percent":35,"goal_key":"first","chance":"35 %"}]
	view.routes[1].loot = [{"name":"Вещь","percent":60,"chance":"60 %","goal_key":"other"},
		{"name":"Вещь","percent":50,"chance":"50 %","normal_percent":35,"goal_key":"same"},
		{"name":"Другая","percent":5,"chance":"5 %","normal_percent":10,"goal_key":"down"}]
	view.routes[1].repeat_reason = "Нужна победа"
	_map.present(view)
	_map._mark_goal(0)
	_map._show_places(0)
	var panel = _map._places
	var before: String = panel._facts.get_parsed_text()
	if not before.contains("Цель · Вещь · 35%"):
		return false
	panel._cycle(2)
	var after: String = panel._facts.get_parsed_text()
	if not after.contains("35 → 50%") or not after.contains("10 → 5%") or after.contains("60%"):
		return false
	if not after.contains("Нужна победа") or not after.contains("защита вещи не переносится"):
		return false
	panel._cycle(2)
	if panel._facts.get_parsed_text() != before:
		return false
	panel.cancel()
	return _map._goal_index(view.routes[0]) == 0 and _map._goal_index(view.routes[1]) < 0


func _run() -> void:
	root.add_child(_map)
	_map.show()
	await process_frame
	if not _chance():
		push_error("При осмотре шанс должен относиться к той же вещи без переноса защиты")
		quit(1)
		return
	print("GL_ROUTE_CHANCE_OK")
	quit()
