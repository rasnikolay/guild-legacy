extends "res://verification/founder_entry.gd"


func _run() -> void:
	_mount()
	form.name = "Saves"
	menu.add_child(form)
	menu._screens.saves = form
	form.requested.connect(menu._send)
	form.close_requested.connect(menu._leave)
	await process_frame
	var view := {"rows":[{"key":"fresh","current":false,"valid":true,"number":"1","label":"Дом","detail":"Запись"}],"preview":{}}
	menu.page = "home"
	menu.pending = "saves"
	_reply("saves",_yard(),view)
	_check(form._notice.get_parsed_text().is_empty() and not form._back.disabled,"Обычный список без предупреждения о копии")
	menu.pending = "confirm_copy"
	menu._leaving = "home"
	view.requires_selection = true
	_reply("saves",{},view)
	_escape()
	menu._leave()
	_check(menu.snapshot.is_empty() and menu._leaving.is_empty() and menu.calls.is_empty() and form._back.disabled and not form._open.disabled,"Esc оставляет явный выбор")
	form._new.pressed.emit()
	_escape()
	_check(form._browsing() and form._back.disabled and menu.calls.is_empty(),"Отмена формы возвращает только к выбору")
	form._open.pressed.emit()
	_check(menu.calls == [{"op":"open","key":"fresh"}],"Только выбранная кампания")
	_reply("home",_yard(),{})
	_check(menu.page == "home" and menu.calls.size() == 1,"Нет повторной команды после открытия")
	menu.free()
	if not failed:
		print("GL_SELECTION_ENTRY_OK")
	quit(1 if failed else 0)
