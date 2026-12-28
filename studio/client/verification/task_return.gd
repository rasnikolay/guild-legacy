extends "res://verification/task_choice.gd"


func _edited(change: String) -> bool:
	_map.discard()
	_calls.clear()
	var view := _tasks()
	for row in view.routes:
		row.loot[0].color = "#94ddff"
		row.loot[0].percent = 50
		row.loot[0].chance = "50 %"
		var second: Dictionary = row.loot[0].duplicate(true)
		second.name += " · второй"
		second.goal_key += "-second"
		row.loot.append(second)
	_map.present(view)
	if not _map.inspect_source({"tasks":true,"route_id":8,"difficulty":0,"grant_version":4,"index":1,"color":"#94ddff"}):
		return false
	var panel = _map._places
	panel.tasks.picks[1].pressed.emit()
	if panel.tasks.side != 1 or panel.tasks.items != [1,1]:
		return false
	panel.edit.pressed.emit()
	var party = _map._party
	if not party.visible or panel.visible:
		return false
	party._tabs[0].pressed.emit()
	party._places[1].pressed.emit()
	match change:
		"removed": _map._routes[0].loot.pop_back()
		"item": _map._routes[1].loot[1].name = "Иная"
		"campaign": party._snapshot.campaign_id = "22"
		"": _map._routes[1].loot[1].goal_key = "fresh"
	party.leave()
	if not _calls.is_empty() or not _map._goal.is_empty() or party.slots != ["2","1","","",""]:
		return false
	if not change.is_empty():
		return not panel.visible and _map._back.has_focus()
	if not panel.tasks.visible or panel.tasks.side != 1 or panel.tasks.items != [1,1] or panel.tasks.indices != [0,1]:
		return false
	if not panel.edit.has_focus() or not _map._reading_source or not panel.tasks._paging[1].text.contains("2 из 2"):
		return false
	panel.choose.pressed.emit()
	return _calls == [{"op":"map","refresh":true}] and _map._intent.side == 1 and _map._intent.items[1].index == 1


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	var ok := true
	for change in ["removed","item","campaign",""]:
		if not _edited(change):
			push_error("Возврат к сравнению должен сохранить обе вещи и сторону либо закрыть просмотр · " + change)
			ok = false
			break
	_map.free()
	if ok:
		print("GL_TASK_RETURN_OK")
	quit(0 if ok else 1)
