extends "res://verification/route_decision.gd"


func _tasks() -> Dictionary:
	var view := _offer_view()
	view.party_home = {"campaign_id":"21","revision":"18","runs":[]}
	view.selected = 8
	for i in 2:
		var row: Dictionary = view.routes[i]
		row.merge({"id":8+i,"difficulty":0,"condition":"normal","grant_version":4+i,
			"title":"Путь %d" % i,"tasks":[{"route_id":9-i,"difficulty":0}],
			"danger":"Сторона %d" % i,"loot":[{"name":"Вещь %d" % i,"percent":100,
				"chance":"100 %","goal_key":"goal-%d" % i,"stat":"Бонус","detail":"Описание"}]},true)
		row.erase("risk")
	return view


func _pick_task(change: String) -> bool:
	_map.discard()
	_calls.clear()
	_reads.clear()
	_map.present(_tasks())
	_map._mark_goal(0)
	var original: Dictionary = _map._goal.duplicate(true)
	_map._show_places(0)
	var board = _map._places
	board.toggle_tasks()
	if not board.tasks.visible or not board.tasks._risk[0].text.contains("Сторона 0"):
		return false
	board.tasks.select(1)
	if _map._goal != original or not _calls.is_empty():
		return false
	if change == "cancel":
		board.cancel()
		return not board.tasks.visible and board.visible and board._selected == 0 and _map._goal == original
	board._accept()
	if _calls != [{"op":"map","refresh":true}]:
		return false
	var fresh := _tasks()
	fresh.routes[1].loot[0].goal_key = "fresh"
	match change:
		"campaign": fresh.party_home.campaign_id = "22"
		"version": fresh.routes[1].grant_version += 1
		"key": fresh.routes[1].loot[0].goal_key = ""
		"pair": fresh.routes[0].erase("tasks")
		"item": fresh.routes[1].loot[0].name = "Другая вещь"
	_map.present(fresh)
	if change == "campaign":
		return _map._goal.is_empty() and _map._back.has_focus() and _calls.size() == 1
	if _calls.size() != 1 or _map._goal.has("goal_key") or _map._goal.get("item",{}).has("goal_key"):
		return false
	if not change.is_empty():
		return _map.selection() == Vector2i(8,0) and _map._goal == original and _map._back.has_focus()
	if _map.selection() != Vector2i(9,0) or _map._goal_index(fresh.routes[1]) != 0:
		return false
	_map._confirm()
	return _calls.size() == 2 and _calls[1].op == "depart" and _calls[1].key == "fresh" and _calls[1].slots == TEAM


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.inspect_opening.connect(func(request): _reads.append(request))
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	var ok := true
	for change in ["cancel","campaign","version","key","pair","item",""]:
		if not _pick_task(change):
			push_error("Выбор и отдельная отправка · " + change)
			ok = false
			break
	_map.free()
	if ok:
		print("GL_TASK_CHOICE_OK")
	quit(0 if ok else 1)
