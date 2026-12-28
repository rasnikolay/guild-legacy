extends "res://verification/task_choice.gd"

const Opening := preload("res://r02/map/task_opening.gd")
const FIRST := ["1","2","3","",""]
const SECOND := ["3","2","1","",""]


func _address(id: int, slots: Array) -> Dictionary:
	var seat := 2 if id == 8 else 0
	var room := {"room":1,"targets":2,"shield":0,"risk":{"front":2 if id == 8 else 8,"back":6 if id == 8 else 0,"heavy":0},
		"first_threat":{"contact_tick":46 if id == 8 else 40,"hits":1 if id == 8 else 2,"raw_damage":6 if id == 8 else 8},
		"first_target":{"hero_id":slots[seat],"slot":seat}}
	return JSON.parse_string(JSON.stringify({"route_id":id,"difficulty":0,"slots":slots,
		"hero_ids":slots.slice(0,3),"opening":[room]}))


func _roads() -> Dictionary:
	var view := _tasks()
	view.company.slots = FIRST
	for row in view.routes:
		row.grant_version = 5
		row.location_id = 14
		row.payout.gold = 12
		row.payout.xp = 65
		row.loot[0].percent = 50
		row.loot[0].chance = "50 %"
		var item: Dictionary = row.loot[0].duplicate()
		item.name += " Б"
		item.goal_key += "-b"
		row.loot.append(item)
		row.openings = [_address(row.id,FIRST)]
	return JSON.parse_string(JSON.stringify(view))


func _partial() -> bool:
	var view := _roads()
	var row: Dictionary = view.routes[1]
	var room: Dictionary = row.openings[0].opening[0]
	for target in [{"slot":0,"hero_id":"3"},{"slot":0.1,"hero_id":"1"},null]:
		room.first_target = target
		var reading := Opening.forecast(row,FIRST,true)
		if reading.get("front") != 8 or reading.has("first_target"):
			return false
	row.key = view.routes[0].key
	if not Opening.source(view.routes,view.party_home).is_empty():
		return false
	row.key = "r1"
	row.grant_version = 5.5
	return Opening.source(view.routes,view.party_home).is_empty()


func _return_to_tasks() -> bool:
	_map.present(_roads())
	_map._show_places(0)
	var panel = _map._places
	panel.toggle_tasks()
	var board = panel.tasks
	if not board._risk[0].text.contains("замах на №3") or not board._risk[1].text.contains("замах на №1"):
		return false
	board.picks[1].pressed.emit()
	panel.edit.pressed.emit()
	var party = _map._party
	party._tabs[0].pressed.emit()
	party._places[2].pressed.emit()
	if party.slots != SECOND or _reads.size() != 1 or _reads[0].slots != SECOND:
		return false
	var request: Dictionary = _reads[0]
	_map.inspected_opening(request,_address(8 if request.key == "r0" else 9,SECOND))
	party.leave()
	if _reads.size() != 2 or _reads[1].slots != SECOND or _reads[1].key == request.key:
		return false
	var other: Dictionary = _reads[1]
	var reply := _address(8 if other.key == "r0" else 9,SECOND)
	_map.inspected_opening(other.duplicate(true),reply)
	if board._risk[0].text.contains("замах") and board._risk[1].text.contains("замах"):
		return false
	_map.inspected_opening(other,reply)
	return (board._risk[0].text.contains("замах на №1") and board._risk[1].text.contains("замах на №3")
		and board.tabs[1].accessibility_description.contains("Вещь 1 Б") and board.side == 1
		and board.items == [0,1] and panel.edit.has_focus() and _map._goal.is_empty() and _calls.is_empty())


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.inspect_opening.connect(func(request): _reads.append(request))
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	var ok := _partial() and _return_to_tasks()
	_map.free()
	if ok:
		print("GL_TASK_TARGETS_OK")
	else:
		push_error("Обе задачи должны проверить места тёзок и сохранить выбор без отправки")
	quit(0 if ok else 1)
