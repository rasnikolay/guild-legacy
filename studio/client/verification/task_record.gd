extends "res://verification/task_choice.gd"


func _inspect_task() -> bool:
	var view := _tasks()
	var link := {"tasks":true,"route_id":9,"difficulty":0,"grant_version":5,"index":1,"color":"blue","label":"Вещь"}
	view.note = {"route_id":8,"difficulty":0,"other_id":9,"other_difficulty":0,"text":"Проверенная строка"}
	var extra: Dictionary = view.routes[1].loot[0].duplicate()
	extra.color = link.color
	extra.goal_key = "another"
	view.routes[1].loot.append(extra)
	view.routes[1].scene_id = 4
	view.routes[0].scene_id = 3
	_map.present(view)
	if not _map.inspect_source(link):
		return false
	var board = _map._places
	if not board.tasks.visible or board.tasks.items[0] != 1 or board._scene.texture == null or not board._note.visible:
		return false
	var original: Texture2D = board._scene.texture
	board.tasks.select(1)
	if board._scene.texture == null or board._scene.texture == original or not board._note.visible:
		return false
	board.cancel()
	if board.visible or board._scene.texture != null or board._note.visible or not _map._goal.is_empty() or not _calls.is_empty():
		return false
	_map.discard()
	view.routes[0].location = "Длинное название ".repeat(12)
	view.note.other_id = 12
	_map.present(view)
	_map._show_places(0)
	board.toggle_tasks()
	if board._note.visible or not board._hint.visible or board._scene.visible:
		return false
	_map.discard()
	view.erase("note")
	_map.present(view)
	if not _map.inspect_source(link) or board._note.visible:
		return false
	_map.discard()
	view.routes[1].grant_version += 1
	_map.present(view)
	return not _map.inspect_source(link) and not board.visible and _calls.is_empty()


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	var ok := _inspect_task()
	_map.free()
	if ok:
		print("GL_TASK_RECORD_OK")
	else:
		push_error("Осмотр записи должен сохранить точный предмет и сбросить чужую подпись")
	quit(0 if ok else 1)
