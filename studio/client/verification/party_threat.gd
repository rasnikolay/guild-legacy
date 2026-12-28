extends "res://verification/task_choice.gd"

const BEFORE := ["","3","1","","2"]
const AFTER := ["","1","3","","2"]


func _contact(slots: Array) -> Dictionary:
	return {"route_id":9,"difficulty":0,"slots":slots,"hero_ids":slots.filter(func(id): return id != ""),
		"opening":[{"room":1,"targets":2,"shield":0,"risk":{"front":8,"back":0,"heavy":0},
		"first_threat":{"contact_tick":40,"hits":2,"raw_damage":8}}]}


func _open_editor() -> void:
	_map.discard()
	_reads.clear()
	var view := _tasks()
	view.company.slots = BEFORE.duplicate()
	view.selected = 9
	_map.present(JSON.parse_string(JSON.stringify(view)))
	_map.get_node("%Company").pressed.emit()


func _swap() -> void:
	var party = _map._party
	party._tabs[party._ids.find("1")].pressed.emit()
	party._places[1].pressed.emit()


func _shown(id: String) -> bool:
	var party = _map._party
	var marks: Array = party._intents.filter(func(mark): return mark.visible)
	if id.is_empty():
		return marks.is_empty() and not party._places[1].text.contains("до защиты")
	var button: Button = party._places[1]
	return (marks.size() == 1 and marks[0].get_parent() == button and button.text.contains("№" + id)
		and button.text.contains("8 до защиты") and not marks[0].has_focus())


func _moved() -> bool:
	_open_editor()
	if _reads.size() != 1 or _reads[0].slots != BEFORE or not _shown(""):
		return false
	_map.inspected_opening(_reads[0],_contact(BEFORE))
	if not _shown("3"):
		return false
	_swap()
	if _reads.size() != 2 or _reads[1].slots != AFTER or not _shown(""):
		return false
	_map.inspected_opening(_reads[0],_contact(BEFORE))
	if not _shown(""):
		return false
	_map.inspected_opening(_reads[1],_contact(AFTER))
	if not _shown("1"):
		return false
	_map.refresh_live({"campaign_id":"21","revision":"19","runs":[]})
	return _shown("") and _map._party._stale


func _delayed() -> bool:
	_open_editor()
	_swap()
	if _reads.size() != 1:
		return false
	_map.inspected_opening(_reads[0],_contact(BEFORE))
	if _reads.size() != 2 or _reads[1].slots != AFTER or not _shown(""):
		return false
	_map.inspected_opening(_reads[1],_contact(AFTER))
	if not _shown("1"):
		return false
	_map._party.leave()
	return _shown("") and _calls.is_empty()


func _ambiguous(change: String) -> bool:
	_open_editor()
	var data := _contact(BEFORE)
	var first: Dictionary = data.opening[0]
	match change:
		"ids": data.hero_ids.reverse()
		"route": data.route_id = 8
		"slots": data.slots = ["3","","1","","2"]
		"duplicate": data.opening.append(first.duplicate(true))
		"incomplete": first.erase("targets")
		"old": first.erase("first_threat")
		"back": first.risk.back = 1
		"heavy": first.risk.heavy = 1
		"damage": first.first_threat.raw_damage = 7
		"hits": first.first_threat.hits = 1
	_map.inspected_opening(_reads[0],data)
	if change == "incomplete":
		if not _shown("") or _map._party_route().openings.has(data):
			return false
		_map._party.leave()
	return _shown("")


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.inspect_opening.connect(func(request): _reads.append(request))
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	var ok := _moved()
	if not ok:
		push_error("Перестановка должна скрыть угрозу до ответа для новых мест")
	elif not _delayed():
		ok = false
		push_error("Поздний ответ должен уступить новому строю без отправки")
	else:
		for change in ["ids","route","slots","duplicate","incomplete","old","back","heavy","damage","hits"]:
			if not _ambiguous(change):
				ok = false
				push_error("Недостаточно данных для адресата · " + change)
				break
	_map.free()
	if ok:
		print("GL_PARTY_THREAT_OK")
	quit(0 if ok else 1)
