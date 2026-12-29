extends "res://verification/task_choice.gd"


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	var main := preload("res://studio/main.gd").new()
	# Не запускаем _ready и настройку окна. Узлы, которые они обычно
	# присоединяют, должны освободиться вместе с этим образцом.
	main.add_child(main._preferences)
	main._preferences.add_child(main._preferences._delay)
	main.add_child(main._settings)
	var settings = main._settings
	for node in [settings._panel, settings._back, settings._screen, settings._unmute,
			settings._campaigns, settings._exit]:
		settings.add_child(node)
	main.page = "map"
	var party = _map._party
	party.can_request = main._can_request_party
	var view := _tasks()
	view.company.slots = ["1","2","3","",""]
	view.compare_enabled = true
	_map.present(JSON.parse_string(JSON.stringify(view)))
	_map._open_party("1")
	party._swap_buttons[1].pressed.emit()
	main.pending = "compare_sets"
	party.leave()
	var ok: bool = party._swap_buttons[1].has_focus() and _calls.size() == 1
	party.open_cycles("")
	ok = ok and not party._pending and not party._history and _calls.size() == 1
	main.pending = ""
	_map.receive_comparison({})
	party._swap_buttons[1].pressed.emit()
	ok = ok and party._proposed == ["3","2","1","",""] and _calls.size() == 2
	party.leave()
	party.open_cycles("")
	ok = ok and party._pending and _calls.size() == 3 and _calls.back().op == "compare_cycles"
	party.receive_cycles({"reason":"Нет данных"})
	party.leave()
	ok = ok and not party._pending and not party._history
	_map.free()
	main.free()
	if ok:
		print("GL_FORMATION_WAIT_OK")
	else:
		push_error("Отмена должна сохранить партнёра и разрешать выход во время прежнего запроса")
	quit(0 if ok else 1)
