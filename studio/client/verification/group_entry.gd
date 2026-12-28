extends "res://verification/guild_entry.gd"

var board = preload("res://r02/map/map.tscn").instantiate()


func _proposal() -> Dictionary:
	var view := _view("route")
	view.contribution_enabled = true
	var source := {"kind":"route","route_id":2,"difficulty":0,"text":"Путь"}
	for row in view.skills.actions:
		if row.id == "guild_drill":
			row.merge({"title":"Учения","gold":60,"metal":6,"missing_gold":12,"missing_metal":1,
				"resource_source":source},true)
	var groups := []
	for i in 2:
		groups.append({"group_key":"preview%d" % i,"route_id":i+1,"difficulty":0,"title":"Путь %d" % (i+1),
			"hero_id":str(i+1),"condition":"normal","gold":6,"repeat_reason":"","danger":"Угроза %d" % (i+1),
			"slots":["1","","","",""] if i == 0 else ["2","3","","",""],"names":["Лев"] if i == 0 else ["Лев","Ира"]})
	view.focus = {"id":"guild_drill","title":"Учения","cost":{"gold":60,"metal":6},"source":source,
		"have":{"gold":48,"metal":5},"missing":{"gold":12,"metal":1},"ready":true,"selected":false,"funded":false,
		"distribution":{"groups":groups,"text":"Если оба победят, останется 1 металл.","missing_after":{"gold":0,"metal":1}}}
	return view


func _atlas() -> Dictionary:
	var view := {"runs":[],"routes":[],"selected":1,"opening_enabled":true,"contribution_enabled":true,
		"company":{"slots":["1","","","",""],"limit":3,"heroes":[],"recruits":[]},"focus":_proposal().focus}
	for id in ["1","2","3"]:
		view.company.heroes.append({"id":id,"name":"Лев","level":"4","attack":"8","health":"40","busy_reason":"",
			"reason":"","items":[],"sets":[],"exchanges":[],"experience":"375"})
	for row in view.focus.distribution.groups:
		row.group_key = "fresh%d" % row.route_id
		view.routes.append({"id":row.route_id,"difficulty":0,"title":row.title,"condition":"normal","active":false,
			"location_id":0,"scene_id":0,"location":"Двор","wins":"1","best":"","detail":"","loot":[],
			"start_speed":2,"repeat_reason":"","unlocked":true,"cleared":true,"key":str(row.route_id),"openings":[]})
	return view


func _entry() -> void:
	var home := _home("48","5")
	menu._show_page("progress",{"home":home,"view":JSON.parse_string(JSON.stringify(_proposal()))})
	progress._lesson._guild.pressed.emit()
	_check(hall._card.text == "Два отряда" and hall._go.visible,"Пара не вытесняет обычный источник")
	hall._card.pressed.emit()
	var skills = progress._skills
	_check(skills._groups_on_map[0].has_focus() and skills._detail.text.contains("1 металл") and skills._detail.text.contains("Угроза 1"),"Фокус, остаток и угроза")
	_escape()
	_check(hall.visible and hall._card.has_focus() and menu.calls.is_empty(),"Отмена карточки без команд")
	hall._card.pressed.emit()
	skills._groups_on_map[1].pressed.emit()
	_check(menu.calls == [{"op":"home"}] and not menu._skill_goal.distribution.groups[1].has("group_key"),"На карту без ключа прежней выдачи")
	_reply("home",home,{})
	_reply("map",home,_atlas())
	_check(board._party.visible and board._party.slots == ["2","3","","",""] and board._tracked.key == "fresh2","Карта должна использовать свежую вторую группу")
	if not board._party.visible:
		return
	var slots := ["","3","","2",""]
	_check(board._party.prepare_group(slots),"Перестановка прежних участников")
	_escape()
	_check(menu.calls.back() == {"op":"opening","key":"2","slots":slots},"Пересчитать первый залп без старта")
	var rooms := []
	for i in 3:
		rooms.append({"room":i+1,"targets":1,"shield":0})
	_reply("opening",home,{"route_id":2,"difficulty":0,"hero_ids":["3","2"],"slots":slots,"opening":rooms})
	_check(board._tracked.key == "fresh2","Перестановка сохраняет привязку")
	_escape()
	_check(menu.calls.back().op == "progress","Esc возвращает к развитию")
	_reply("progress",home,_proposal())
	_check(skills._groups_on_map[1].has_focus(),"Возврат к выбранной кнопке")
	_escape()
	_check(hall._card.has_focus() and menu.calls.size() == 4,"Тот же узел без отправки и оплаты")


func _fresh_key() -> void:
	var link := preload("res://r02/map/contribution.gd").new()
	var view: Dictionary = JSON.parse_string(JSON.stringify(_atlas()))
	link.choose({"id":"guild_drill","group":1,"gold":60,"metal":6},view.focus.distribution.groups[1])
	view.focus.distribution.groups[1].group_key = "renewed"
	_check(link.refresh(view) and link.key == "renewed","Второй ключ обновляется для тех же условий")
	_check(not link.matches(Vector2i(1,0),["2","3","","",""]) and not link.matches(Vector2i(2,0),["1","3","","",""]),"Замена пути или участника снимает связь")
	view.focus.distribution.groups[1].group_key = ""
	_check(not link.refresh(view),"Недоступный отряд нельзя отправить со старым ключом")
	view.focus.distribution.groups[1].group_key = "other"
	view.focus.cost.metal = 7
	_check(not link.refresh(view),"Новая цена требует нового выбора")


func _limits() -> void:
	var view := _proposal()
	var goal: Dictionary = view.focus
	var rows: Array = goal.distribution.groups
	rows[0].group_key = ""
	_check(preload("res://r02/progress/research.gd").has_pair(goal,goal.id),"Можно подготовить второй доступный отряд")
	rows[1].group_key = ""
	_check(not preload("res://r02/progress/research.gd").has_pair(goal,goal.id),"Нет доступных кнопок")
	rows[1].group_key = "current"
	goal.missing.gold = 0
	goal.source = {"kind":"salvage","item_id":"12","metal":1}
	_check(not preload("res://r02/progress/research.gd").has_pair(goal,goal.id),"При нехватке только металла нет предложения по золоту")
	_check(preload("res://r02/progress/research.gd").source_for({"id":goal.id},goal) == goal.source,"Точный источник для металла")
	var origin := {"id":"watch","title":"Школа","context":{"guild_hero":"4"}}
	_check(Menu._study_origin(origin,_home()).id == "watch" and Menu._study_origin(origin,{"hero_id":"5"}).is_empty(),"Узел маршрута принадлежит тому же герою")


func _run() -> void:
	_mount()
	board.name = "Map"
	menu.add_child(board)
	board.hide()
	menu._screens["map"] = board
	board.party_requested.connect(menu._send)
	board.close_requested.connect(menu._leave)
	await process_frame
	_fresh_key()
	_limits()
	_entry()
	menu.free()
	if not failed:
		print("GL_GROUP_ENTRY_OK")
	quit(1 if failed else 0)
