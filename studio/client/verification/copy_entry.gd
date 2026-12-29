extends "res://verification/founder_entry.gd"


func _transition(confirm: bool) -> void:
	menu.calls.clear()
	var home := _yard()
	menu._show_page("progress",{"home":home,"view":_view("route")})
	menu._skill_travel("set_target",{"id":"targets","title":"Вещь","key":"old","stop":true})
	menu._leaving = "map"
	_reply("saves",home,{"rows":[],"preview":{"label":"Дом","key":"copy","detail":"Отдельная запись","note":"Просмотр"}})
	_check(form._back.has_focus() and menu.calls.size() == 1 and menu._skill_goal.is_empty(),"Отмена в фокусе, прежняя команда остановлена")
	if confirm:
		form._confirm.pressed.emit()
		_check(menu.calls.back() == {"op":"confirm_copy","key":"copy"},"Только ключ копии")
		_reply("home",home,{})
		_check(menu.page == "home" and menu.calls.size() == 2 and menu.pending.is_empty(),"Во двор без повторной команды")
	else:
		_escape()
		_check(menu.calls.back() == {"op":"cancel_copy"},"Esc отменяет предпросмотр")
		_reply("saves",home,{"rows":[]})
		_check(menu.page == "saves" and form._confirm.disabled and menu.calls.size() == 2,"Отмена не открывает другую кампанию")


func _run() -> void:
	_mount()
	form.name = "Saves"
	menu.add_child(form)
	menu._screens.saves = form
	form.requested.connect(menu._send)
	await process_frame
	_transition(false)
	_transition(true)
	menu.free()
	if not failed:
		print("GL_COPY_ENTRY_OK")
	quit(1 if failed else 0)
