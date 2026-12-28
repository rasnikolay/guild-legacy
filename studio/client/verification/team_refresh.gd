extends "res://verification/task_choice.gd"


func _board(revision: String, room: int) -> Dictionary:
	var view := _tasks()
	view.merge({"teams_enabled":true,"teams_goals_enabled":true,"teams_routes_enabled":true})
	view.party_home.revision = revision
	view.runs = [{"id":"8","title":"Соседи","room":room,"speed":2,"paused":false,"cycle":1,"slots":["3","","","",""]}]
	view.party_home.runs = view.runs
	for row in view.routes:
		row.key += revision
		row.loot[0].goal_key += revision
	return view


func _refresh_entry() -> bool:
	var original := _board("18",1)
	var next := _board("19",2)
	_map.present(original)
	var party = _map._party
	var draft := ["","2","1","",""]
	if not party.prepare_group(draft):
		return false
	_map.refresh_live(next.party_home)
	_map.get_node("%Company").pressed.emit()
	if party.visible or _calls != [{"op":"map","refresh":true}]:
		return false
	_map.present(next)
	if not party.visible or party.slots != draft or not party.teams.goals_enabled:
		return false
	return (party._trial_route.key == next.routes[0].key and party._trial_route.loot[0].goal_key == next.routes[0].loot[0].goal_key
		and _calls.size() == 1 and not party.teams.visible)


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	var ok := _refresh_entry()
	_map.free()
	if ok:
		print("GL_TEAM_REFRESH_OK")
	else:
		push_error("При переходе соседа в другой зал редактор должен обновить ключи и сохранить места без запуска")
	quit(0 if ok else 1)
