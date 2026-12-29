extends "res://verification/practice_entry.gd"


func _visit_goal(gold: int, suggested := false, changed := false) -> void:
	var account := _account_for("4")
	account.gold = str(gold)
	account.campaign_id = "101"
	var view := _fresh_view(account)
	var row: Dictionary = view.skills.actions[1]
	row.missing_gold = maxi(0,60-gold)
	if gold < 60:
		row.key = ""
		row.reason = "Нужно золото"
		row.available = false
		row.resource_source = {"kind":"route","route_id":4,"difficulty":0,"text":"Путь"}
	var node := row.duplicate(true)
	node.cost = {"gold":60,"metal":6}
	node.missing = {"gold":row.missing_gold,"metal":0}
	node.key = ""
	account.focus = null if suggested else node
	account.suggested = node if suggested else null
	view.focus = account.focus
	view.suggested = account.suggested
	menu.calls.clear()
	menu._show_page("home",{"home":account})
	var yard = menu.get_node("Home")
	yard._menu.pressed.emit()
	var button: Button = yard._buttons.guild_goal
	_check(button.is_visible_in_tree() and yard._buttons.practice.is_visible_in_tree(),"Общая цель и личное действие видны вместе")
	_check(yard._pace.text.contains("Проверить цену" if gold >= 60 else "%d золота" % (60-gold)),"Остаток или проверка цены")
	button.button_down.emit()
	button.pressed.emit()
	_check(menu.calls == [{"op":"progress"}],"Из двора сначала запросить условия")
	var response := account.duplicate(true)
	if changed:
		response.campaign_id = "102"
	_reply("progress",response,view)
	if changed:
		_check(menu.calls.size() == 1 and not hall.is_visible_in_tree(),"Другая кампания не наследует адрес")
		return
	_check(hall.is_visible_in_tree() and hall._current == row.id,"Открыть указанный узел")
	if gold < 60:
		_check(menu.calls.size() == 1 and hall._kind == "map","Только предложить карту")
		_escape()
		return
	_check(menu.calls == [{"op":"progress"},{"op":"skill_preview","key":"fresh"}],"Только проверка без закрепления")
	view.skill_offer = {"title":row.title,"key":"pay","effect":row.effect,"gold":60,"metal":6}
	_reply("progress",account,view)
	_check(hall._pin.has_focus() and hall._kind == "confirm","Сначала фокус на отмене")
	_escape()
	_check(menu.calls.size() == 3 and menu.calls.back() == {"op":"progress"},"Отмена без оплаты")
	view.erase("skill_offer")
	_reply("progress",account,view)
	_escape()


func _run() -> void:
	_mount()
	menu.add_child(form)
	form.hide()
	menu.get_node("Home").requested.connect(menu._navigate)
	progress.close_requested.connect(menu._leave)
	await process_frame
	_visit_goal(52)
	_visit_goal(59)
	_visit_goal(61)
	_visit_goal(61,true)
	_visit_goal(61,false,true)
	residents.free()
	menu.free()
	await process_frame
	if not failed:
		print("GL_GUILD_GOAL_ENTRY_OK")
	quit(1 if failed else 0)
