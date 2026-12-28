extends "res://verification/route_decision.gd"


func _marks() -> bool:
	var view := _offer_view()
	view.routes[0].danger = "Разные цели"
	_map.present(view)
	_map._show_places(0)
	var panel = _map._places
	if _reads.size() != 1 or not panel.terrain._shield_kind.is_empty():
		return false
	_map.inspected_opening(_reads[0],_answer(0,0))
	var text: String = panel._facts.get_parsed_text()
	if not text.contains("Разные цели") or text.contains("Обычное здоровье") or not text.contains("После вашего залпа 0") or panel.terrain._shield_kind != "shield_open":
		return false
	panel._cycle(2)
	if _reads.size() != 2 or not panel.terrain._shield_kind.is_empty():
		return false
	_map.inspected_opening(_reads[1],_answer(1,8))
	return panel.terrain._shield_kind == "shield" and panel._facts.get_parsed_text().contains("После вашего залпа 0 → 8")


func _invalid() -> bool:
	var panel = _map._places
	var route: Dictionary = panel._routes[1]
	for value in [0.5,-1,41,null,"0"]:
		route.openings[0].opening[2].shield = value
		panel._show_facts(route)
		if not panel.terrain._shield_kind.is_empty() or panel._facts.get_parsed_text().contains("После вашего залпа"):
			return false
	route.openings[0].opening[2].shield = 0
	route.risk.final_shield = 0
	panel._show_facts(route)
	return panel.terrain._shield_kind.is_empty() and not panel._facts.get_parsed_text().contains("После вашего залпа")


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.inspect_opening.connect(func(request): _reads.append(request))
	await process_frame
	if not _marks():
		push_error("Знак места должен совпадать с проверенным остатком")
	elif not _invalid():
		push_error("Недостоверный остаток не должен давать знак или прогноз")
	else:
		print("GL_ROUTE_SHIELD_OK")
		quit()
		return
	quit(1)
