extends "res://verification/source_choice.gd"

const REVISION := "9007199254740993"


func _series() -> Dictionary:
	var view := _options()
	var loot := {"name":"Вещь","available":true,"reached":false,"reason":"",
		"alternatives":view.routes[2].loot[0].alternatives.duplicate(true)}
	view.party_home = {"revision":REVISION}
	view.retry = {"route_id":10,"difficulty":0,"slots":TEAM.duplicate(),"attempt_id":"17",
		"goal_key":"goal-other","reason":""}
	view.retry.continuation = view.retry.duplicate(true)
	view.retry.continuation.merge({"assignment_id":"15","loot":loot})
	return view


func _pick_series(index: int) -> bool:
	_calls.clear()
	var view := _series()
	_map.present(view)
	_map.open_remaining(view.retry.continuation,view.retry)
	var panel = _map._repeat
	if not panel.visible or panel.personal.item_count != 4 or not panel._start.disabled:
		return false
	panel.personal.select(index)
	panel.personal.item_selected.emit(index)
	return _calls.is_empty() and not panel._start.disabled and _map.selection() == Vector2i(10,0)


func _restore_source() -> bool:
	if not _pick_series(3) or not _map._repeat._details.text.contains("щит 40"):
		return false
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	_map._input(event)
	var route: Dictionary = _map._routes[_map._selected]
	return not _map._repeat.visible and _calls.is_empty() and _map._party.slots == TEAM and _map._goal_index(route) == 0 and route.loot[0].goal_key == "goal-other"


func _expired_series() -> bool:
	if not _pick_series(2):
		return false
	_map.refresh_live({"runs":[],"revision":"9007199254740994"})
	_map._repeat._start.pressed.emit()
	return _calls.is_empty() and not _map._repeat.visible and _map._stale


func _changed_series() -> bool:
	if not _pick_series(2):
		return false
	_map._routes[0].loot[0].goal_key = "replaced"
	_map._repeat._start.pressed.emit()
	return _calls.is_empty()


func _start_series(index: int, expected: String) -> bool:
	if not _pick_series(index):
		return false
	_map._repeat._start.pressed.emit()
	_map._repeat._start.pressed.emit()
	var request := {"op":"depart","key":expected,"slots":TEAM,"background":true,"repeat":true,"away":false}
	if index == 1:
		request.continuation_id = "15"
	else:
		request.revision = REVISION
	return _calls == [request]


func _personal_only() -> bool:
	var view := _series()
	view.opening_enabled = false
	var source: Dictionary = view.retry.continuation
	source.personal = {"hero_id":"1","id":"rally","available":true,"reached":false,"reason":"",
		"missing_level":1,"missing_uses":1,"keep_target":false}
	_map.present(view)
	_map.open_remaining(source,view.retry)
	var panel = _map._repeat
	if not panel.visible or panel.personal.item_count != 5:
		return false
	panel.personal.select(1)
	panel.personal.item_selected.emit(1)
	var text: String = panel._details.get_parsed_text()
	panel.cancel()
	return text.contains("Без цели вещи") and not text.contains("До находки") and not text.contains("Новая серия")


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	if not _personal_only():
		push_error("Личная остановка без привязки не должна обещать находку")
	elif not _restore_source():
		push_error("Esc должен оставить прежнюю вещь и строй")
	elif not _expired_series():
		push_error("Новая ревизия должна закрыть выбор без отправки")
	elif not _changed_series():
		push_error("Замена ключа не должна менять отправку молча")
	elif not _start_series(1,"goal-other"):
		push_error("Прежний путь должен сохранить назначение")
	elif not _start_series(2,"goal-r0") or not _start_series(3,"goal-r1"):
		push_error("Другой путь должен отправляться отдельно по своему ключу")
	else:
		print("GL_SERIES_CHOICE_OK")
		quit()
		return
	quit(1)
