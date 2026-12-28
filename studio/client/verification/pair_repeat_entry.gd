extends "res://verification/repeat_paths.gd"

const DUO := ["1","2","","",""]


func _trial(change: String) -> bool:
	_map.discard()
	_calls.clear()
	var view := _view()
	view.party_home = {"campaign_id":"21","revision":"18","runs":[]}
	var route: Dictionary = view.routes[0]
	route.grant_version = 4
	route.openings[0].personal_warnings[0].slot = "secondary"
	route.loot = [{"name":"Вещь","chance":"50 %","percent":50,"goal_key":"selected","stat":"Бонус","detail":"Описание"}]
	_map.present(JSON.parse_string(JSON.stringify(view)))
	_map._mark_goal(0)
	var original: Dictionary = _map._goal.duplicate(true)
	_map._mode(1)
	var panel = _map._repeat
	panel.personal.select(1)
	panel.personal.item_selected.emit(1)
	if panel.paths.item_count != 2 or not panel.paths.visible:
		return false
	_choose()
	if _calls != [{"op":"opening","key":"selected","slots":DUO}] or not panel._waiting:
		return false
	var answer := _forecast(7)
	answer.merge({"hero_ids":["1","2"],"slots":DUO,"personal_warnings":[]},true)
	for i in 2:
		answer.opening[i].targets = 2
	match change:
		"goal": panel.personal.select(0)
		"late": answer.slots = SLOTS
		"excluded": answer.opening[0].targets = 1; answer.opening[1].targets = 1
	_map.receive_teams("opening",JSON.parse_string(JSON.stringify(answer)))
	if _map._party.slots != SLOTS or _map._goal != original or _calls.size() != 1:
		return false
	if change in ["goal","late","excluded"]:
		return not panel._waiting and panel.preview.is_empty() and not panel._home.visible
	if not panel._home.visible or panel.preview.get("rooms") != [2,2,1] or panel._applied:
		return false
	panel._start.pressed.emit()
	if not panel._applied or _calls.size() != 1 or not panel._back.has_focus():
		return false
	if change == "cancel":
		var esc := InputEventKey.new()
		esc.keycode = KEY_ESCAPE
		esc.pressed = true
		root.push_input(esc,true)
		return (panel.visible and not panel._home.visible and panel.preview.is_empty()
			and panel.personal_goal() == GOAL and _map._goal == original and _map._party.slots == SLOTS and _calls.size() == 1)
	if change == "revision":
		_map._party._snapshot.revision = "19"
	panel._start.pressed.emit()
	if change == "revision":
		return _calls.size() == 1 and _map._party.slots == SLOTS and _map._goal == original
	return _calls.size() == 2 and _calls.back() == {"op":"depart","key":"selected","revision":"18",
		"slots":DUO,"background":true,"repeat":true,"away":false,"until_personal":GOAL}


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	for change in ["goal","late","excluded","cancel","revision","start"]:
		if not _trial(change):
			push_error("Проверка строя перед повтором · " + change)
			_map.free()
			quit(1)
			return
	_map.free()
	print("GL_PAIR_REPEAT_ENTRY_OK")
	quit()
