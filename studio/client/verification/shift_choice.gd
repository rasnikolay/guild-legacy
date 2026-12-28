extends "res://verification/task_choice.gd"


func _note_view() -> Dictionary:
	var view := _tasks()
	var links := []
	var rows := []
	for i in 2:
		var route: Dictionary = view.routes[i]
		route.loot[0].color = "#94ddff"
		var second: Dictionary = route.loot[0].duplicate()
		second.goal_key += "-second"
		second.detail = "Другая вещь"
		route.loot.append(second)
		var id := str(10+i)
		var attempt := str(20+i)
		links.append({"route_id":route.id,"difficulty":0,"grant_version":route.grant_version,
			"index":1-i,"tasks":true,"label":"Образец","color":"#94ddff","run_id":id,"attempt_id":attempt})
		rows.push_front({"id":id,"assignment_id":id,"attempt_id":attempt,"slots":TEAM,"won":true})
	rows[1].shift = {"campaign_id":"21","revision":"18","text":"Сравнить задачи","compare":links}
	view.party_home.reports = rows
	return JSON.parse_string(JSON.stringify(view))


func _delayed_shift(change: String) -> bool:
	_map.discard()
	_calls.clear()
	var view := _note_view()
	_map.present(view)
	var shift: Dictionary = view.party_home.reports[1].shift
	if not _map.inspect_shift(shift):
		return false
	var panel = _map._places
	if not panel.tasks.visible or panel.tasks.items != [1,0] or not _map._goal.is_empty():
		return false
	panel.tasks.select(1)
	panel.choose.pressed.emit()
	if _calls != [{"op":"map","refresh":true}]:
		return false
	var fresh := _note_view()
	var home: Dictionary = fresh.party_home
	fresh.routes[1].loot[0].goal_key = "fresh"
	match change:
		"campaign": home.campaign_id = "22"
		"revision": home.revision = "19"
		"attempt": home.reports[0].attempt_id = "90"
		"record": home.reports[1].erase("shift")
		"version": fresh.routes[0].grant_version += 1
		"item": fresh.routes[1].loot.reverse()
		"key": fresh.routes[0].loot[1].goal_key = ""
		"company": fresh.company.slots.reverse()
		"slots": _map._party.slots = ["2","1","","",""]
	_map.present(fresh)
	if _calls.size() != 1 or panel.visible:
		return false
	if not change.is_empty():
		return _map._goal.is_empty() and _map._back.has_focus()
	return _map.selection() == Vector2i(9,0) and _map._goal_index(fresh.routes[1]) == 0


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	var ok := true
	for change in ["campaign","revision","attempt","record","version","item","key","company","slots",""]:
		if not _delayed_shift(change):
			push_error("Повторная сверка двух итогов · "+change)
			ok = false
			break
	_map.free()
	if ok:
		print("GL_SHIFT_CHOICE_OK")
	quit(0 if ok else 1)
