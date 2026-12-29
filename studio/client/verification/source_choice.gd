extends "res://verification/route_decision.gd"

const Sources := preload("res://r02/map/loot_sources.gd")


func _options() -> Dictionary:
	var view := _offer_view()
	var third: Dictionary = view.routes[0].duplicate(true)
	third.merge({"id":10,"key":"other","title":"Другой путь","payout":{"gold":6,"xp":30}},true)
	view.routes.append(third)
	for route in view.routes:
		var links := []
		for other in view.routes:
			if route.key != other.key:
				links.append({"route_id":other.id,"difficulty":other.difficulty,"index":0})
		var chance := 35 if route.key == "r0" else 50
		route.loot = [{"name":"Вещь","percent":chance,"chance":"%d %%" % chance,
			"goal_key":"goal-"+route.key,"alternatives":links}]
	return view


func _offer() -> bool:
	var view := _options()
	_map.present(view)
	_map._mark_goal(0)
	_map._show_places(0)
	var panel = _map._places
	var text: String = panel._facts.get_parsed_text()
	if not text.contains("35% за победу") or not text.contains("6 золота") or not text.contains("щит 40"):
		return false
	panel._cycle(1)
	if panel._routes[panel._selected].id != 10 or not panel._facts.get_parsed_text().contains("50% за победу"):
		return false
	panel._accept()
	return _map.selection() == Vector2i(10,0) and _map._goal_index(view.routes[2]) < 0 and not _map._order_button.visible and _calls.is_empty()


func _priority() -> bool:
	var routes: Array = _options().routes
	for route in routes:
		var second: Dictionary = route.loot[0].duplicate(true)
		route.loot[0].percent = 100 - second.percent
		second.goal_key += "-second"
		for link in second.alternatives:
			link.index = 1
		route.loot.append(second)
	var origin := {"protected_pair":Vector2i(4,0),"protected_index":0}
	for row in routes:
		if Sources.compare(routes,row,{}).get("index") != 1 or Sources.compare(routes,row,origin).get("index") != 0:
			return false
	return true


func _exclude() -> bool:
	for reason in ["unlocked","key","location_id","link","order"]:
		var view := _options()
		var row: Dictionary = view.routes[2]
		var context := {}
		match reason:
			"unlocked": row.unlocked = false
			"key": row.key = ""
			"location_id": row.location_id += 1
			"link": view.routes[0].loot[0].alternatives[1].index = 2
			"order": context.ordered_pair = Vector2i(4,0)
		if not Sources.compare(view.routes,view.routes[0],context).is_empty():
			return false
	return true


func _targets() -> bool:
	var screen = preload("res://r02/progress/targets.gd").new()
	root.add_child(screen)
	var sources := []
	var rows := []
	for route in _options().routes:
		var item: Dictionary = route.loot[0]
		var row := {"route_id":route.id,"difficulty":route.difficulty,"title":route.title,"key":item.goal_key,
			"condition":route.condition,"index":0,"version":1,"percent":item.percent,"risk":route.risk,
			"gold":route.payout.gold,"xp":route.payout.xp,"success_tenths":[350]}
		sources.append(row)
		var choice := row.duplicate()
		choice.merge({"slot":2,"preset":0,"name":item.name,"owner":"","previous":"","before":"",
			"reason":"","repeat_reason":"","sharpen":null,"sources":sources})
		rows.append(choice)
	var invalid: Dictionary = sources[1].duplicate()
	invalid.index = 1
	sources.append(invalid)
	var commands := []
	screen.travel.connect(func(destination,goal): commands.append([destination,goal.key]))
	screen.present({"hero_name":"Рен","loadouts":[{"name":"А","targets":rows}]},{"gold":"7","metal":"2"},{"slot":2})
	var valid: bool = screen._routes.item_count == 3 and screen._detail.text.contains("щит 40") and screen._detail.text.contains("6 золота")
	if valid:
		screen._change_source(2)
		valid = commands.is_empty() and screen._row.key == "goal-other"
		screen._source.pressed.emit()
		valid = valid and commands == [["set_target","goal-other"]]
	screen.free()
	return valid


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	_map.depart_requested.connect(func(key): _calls.append(key))
	await process_frame
	if not _priority():
		push_error("Приоритет выбранной вещи выше разницы шансов")
	elif not _exclude():
		push_error("Нет подтверждённой альтернативы для вещи")
	elif not _targets():
		push_error("Выбранный источник должен использовать свой ключ и цену")
	elif not _offer():
		push_error("Осмотр не должен переносить заказ, защиту и отправку")
	else:
		print("GL_SOURCE_CHOICE_OK")
		quit()
		return
	quit(1)
