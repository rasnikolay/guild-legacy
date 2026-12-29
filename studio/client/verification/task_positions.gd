extends "res://verification/task_choice.gd"

const MOVED := ["1","","","2",""]


func _contact(side: int, slots: Array, tick: int) -> Dictionary:
	return {"route_id":8 + side,"difficulty":0,"slots":slots,"hero_ids":["1","2"],
		"opening":[{"room":1,"risk":{"front":2,"back":6,"heavy":0},
		"first_threat":{"contact_tick":tick,"hits":1,"raw_damage":6}}]}


func _delayed() -> bool:
	_map.present(_tasks())
	_map._show_places(0)
	var panel = _map._places
	panel.toggle_tasks()
	if _reads.size() != 1 or _reads[0].slots != TEAM:
		return false
	var cached := _contact(0, TEAM, 32)
	_map.inspected_opening(_reads[0], cached)
	if _reads.size() != 2 or _reads[1].slots != TEAM:
		return false
	var fresh := _tasks()
	fresh.company.slots = MOVED.duplicate()
	fresh.routes[0].openings = [cached]
	_map.discard()
	_map.present(fresh)
	_map._show_places(0)
	panel.toggle_tasks()
	var board = panel.tasks
	if not board.visible or board.indices != [0,1] or _reads.size() != 3 or _reads[2].slots != MOVED:
		return false
	board.select(1)
	_map.inspected_opening(_reads[0], cached)
	if board._risk[0].text != "Сторона 0" or board._risk[1].text != "Сторона 1" or _reads.size() != 3:
		return false
	_map.inspected_opening(_reads[2], _contact(0, MOVED, 46))
	if _reads.size() != 4 or _reads[3].slots != MOVED or not board._risk[0].text.contains("Шаг 46"):
		return false
	_map.inspected_opening(_reads[1], _contact(1, TEAM, 38))
	if board._risk[1].text != "Сторона 1" or not board._risk[0].text.contains("Шаг 46"):
		return false
	_map.inspected_opening(_reads[3], _contact(1, MOVED, 40))
	return (board._risk[1].text.contains("Шаг 40") and board._risk[0].text.contains("Шаг 46")
			and board.side == 1 and _reads.size() == 4 and _calls.is_empty())


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.inspect_opening.connect(func(request): _reads.append(request))
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	var ok := _delayed()
	_map.free()
	if ok:
		print("GL_TASK_POSITIONS_OK")
	else:
		push_error("Обе угрозы должны ждать ответа для новых мест, даже если номера героев сохранились")
	quit(0 if ok else 1)
