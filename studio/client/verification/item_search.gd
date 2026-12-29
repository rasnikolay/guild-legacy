extends "res://verification/route_decision.gd"


func _inspect() -> bool:
	var home := {"campaign_id":"3","revision":"18","hero_id":"1"}
	var view := _offer_view()
	view.party_home = home
	var route: Dictionary = view.routes[0]
	route.grant_version = 2
	for i in 2:
		route.loot.append({"slot":0,"quality":"Обычная","stat":"Сила","name":"Образец",
			"chance":"50 %","percent":50,"detail":"Строка %d" % i,"goal_key":"fresh%d" % i})
	var search := {"item_id":"12","rank":"+0","owner_id":"","issued_trait":"group","effective_trait":"group",
		"wanted_trait":"shield","route_id":route.id,"difficulty":0,"grant_version":2,"index":1,
		"percent":50,"base":9,"title":route.title,"condition":route.condition}
	search.merge(home)
	var trip := {"route":route.id,"difficulty":0,"hero_id":"1","item_id":"12","mode":1,"reforge_search":search.duplicate(true)}
	_map.present(view)
	var sheet = _map._sheet
	if not _map.inspect_search(trip,search,home) or not sheet._rows[1].has_focus() or not _map._goal.is_empty():
		return false
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc,true)
	if sheet.visible or not _map._goal.is_empty() or not _calls.is_empty():
		return false
	var item := {"id":"12","can_forge":true}
	if not Trip.can_return(trip,item,home) or Trip.can_return(trip,item,{"campaign_id":"4","hero_id":"1"}):
		return false
	for field in ["item_id","owner_id","effective_trait","revision","campaign_id","index","grant_version"]:
		var other := search.duplicate(true)
		other[field] = 0 if field in ["index","grant_version"] else "other"
		if _map.inspect_search(trip,other,home) or sheet.visible:
			return false
	var row: Dictionary = _map._routes[0].loot[1]
	row.goal_key = ""
	if _map.inspect_search(trip,search,home):
		return false
	row.goal_key = "new"
	if not _map.inspect_search(trip,search,home):
		return false
	var changed := home.duplicate()
	changed.revision = "19"
	_map.refresh_live(changed)
	if sheet.visible or not _map._goal.is_empty() or not _calls.is_empty():
		return false
	_map.present(view)
	if not _map.inspect_search(trip,search,home):
		return false
	sheet.get_node("%ChooseGoal").pressed.emit()
	if _map._goal_index(_map._routes[0]) != 1 or _map.inspect_search(trip,search,home):
		return false
	return _calls.is_empty() and _map._goal_index(_map._routes[0]) == 1


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	_map.depart_requested.connect(func(key): _calls.append(key))
	await process_frame
	var ok := _inspect()
	_map.queue_free()
	await process_frame
	if ok:
		print("GL_ITEM_SEARCH_OK")
	else:
		push_error("Осмотр должен сохранить исходную вещь и ждать явного выбора по свежей строке")
	quit(0 if ok else 1)
