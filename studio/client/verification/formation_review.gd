extends "res://verification/task_choice.gd"

const ORIGINAL := ["1","","2","",""]
const MOVED := ["2","","1","",""]


func _formation_result(slots: Array) -> Dictionary:
	var current := {"opening":{"room":1,"targets":2,"shield":0},"max_hp":30,"group":6}
	if slots == ORIGINAL:
		current.sweep = {"tick":76,"hero_id":"1","hits":[{"victim_id":1,"damage":4,"hp":2},
			{"victim_id":2,"damage":4,"hp":3}]}
	return JSON.parse_string(JSON.stringify({"current":current,"slots":slots,"route_id":1,"difficulty":0,
		"hero_id":"1","room":1,"goal_index":0,"campaign_id":"21","revision":"18","grant_version":4}))


func _review(change: String) -> bool:
	_map.discard()
	_calls.clear()
	var view := _tasks()
	view.selected = 1
	view.routes[0].id = 1
	view.company.slots = ORIGINAL.duplicate()
	view.compare_enabled = true
	_map.present(JSON.parse_string(JSON.stringify(view)))
	_map._mark_goal(0)
	_map._open_party("1")
	var party = _map._party
	party._swap_buttons[0].pressed.emit()
	var request := {"op":"compare_sets","slots":ORIGINAL,"key":"goal-0","hero_id":"1","room":1}
	if _calls != [request] or not party._stay.has_focus():
		return false
	_map.receive_comparison(_formation_result(ORIGINAL))
	if _calls != [request,merged_request(request)] or party.slots != ORIGINAL:
		return false
	var second := _formation_result(MOVED)
	match change:
		"revision": second.revision = "19"
		"slots": second.slots = ORIGINAL
		"goal": second.goal_index = 1
		"stale": party.invalidate()
		"missing": second.erase("current")
		"cancel": party.leave()
	_map.receive_comparison(second)
	if _calls.size() != 2 or party.slots != ORIGINAL or _map._goal.index != 0:
		return false
	if not change.is_empty():
		return not party._swap.visible and not party._swap_art.visible
	if (party._move.disabled or not party._columns[0].text.contains("76")
			or not party._columns[1].text.contains("нет прогноза")):
		return false
	party._move.pressed.emit()
	return party.slots == MOVED and _calls.size() == 2 and _map._goal.index == 0


func merged_request(request: Dictionary) -> Dictionary:
	var second := request.duplicate()
	second.slots = MOVED
	return second


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	for change in ["revision","slots","goal","stale","missing","cancel",""]:
		if not _review(change):
			push_error("Сверка мест и явного применения · " + change)
			quit(1)
			return
	print("GL_FORMATION_REVIEW_OK")
	quit(0)
