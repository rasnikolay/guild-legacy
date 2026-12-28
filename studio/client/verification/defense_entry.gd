extends "res://verification/skills.gd"

var _home := {"hero_id":"2","campaign_id":"1","revision":"7","gold":"0","metal":"0",
	"heroes":[{"id":"2","name":"А","level":"5","attack":"7","health":"30","busy_reason":""}]}


func _json(value: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(value))


func _card(active := "none") -> Dictionary:
	var actions := []
	for id in ["brace_hit","defense","reaction_defense","reaction_none"]:
		var chosen: bool = id in ["brace_hit","defense","reaction_" + active]
		actions.append({"id":id,"category":"reaction" if id.begins_with("reaction") else ("branch" if id == "defense" else "secondary"),
			"title":id,"selected":chosen,"available":not chosen,"key":"" if chosen else id,
			"gold":0,"metal":0,"missing_gold":0,"missing_metal":0,"effect":"Выбор","condition":"","source":"","reason":""})
	var cost := {"gold":0,"metal":0}
	return _json({"hero_id":"2","hero_name":"А","reactions_enabled":true,"options_enabled":true,
		"path":{"id":"defense","hero_id":"2","skill_selected":true,"skill_title":"Удар","level":5,
			"next":{"kind":"done","id":"defense","reason":""},"branch":{"id":"defense","selected":true},
			"busy_reason":"","effect":"","parts":[],"nodes":[],"milestones":[],"have":cost,"cost":cost,"missing":cost},
		"skills":{"secondary":"brace_hit","branch":"defense","reaction":active,"actions":actions,
			"mastery":{"basic":"1","power_strike":"3","brace_hit":"12"}}})


func _run() -> void:
	var page = Progress.instantiate()
	root.add_child(page)
	page.skill_requested.connect(func(request: Dictionary): _calls.append(request))
	var panel: Skills = page._skills
	for active in ["none","defense"]:
		var id := "reaction_defense" if active == "none" else "reaction_none"
		page.present(_card(active),_home,"personal")
		page._path._go.pressed.emit()
		_check(panel.visible and panel.selected == id and _calls.is_empty(),"Из достигнутого рубежа только к карточке")
		panel._preview.pressed.emit()
		_check(_calls == [{"op":"skill_preview","key":id}],"Проверяется только противоположная настройка")
		var view := _card(active)
		view.skill_offer = {"id":id,"hero_id":"2","key":"accept","effect":"Выбор","title":id,"gold":0,"metal":0}
		page.present(_json(view),_home,id)
		_check(not panel._commit.disabled and panel.reaction_matches(_home),"Нулевая цена из JSON")
		panel._commit.pressed.emit()
		_check(_calls.back() == {"op":"confirm","key":"accept"} and panel.accepts_request(_calls.back(),_home),"Явное подтверждение")
		_calls.clear()
		page.present(_card(active),_home,"defense")
		panel._preview.pressed.emit()
		_check(_calls == [{"op":"skill_preview","key":id}],"У выбранной ветви та же проверка")
		_calls.clear()
		view.skill_offer.hero_id = "1"
		page.present(_json(view),_home,id)
		_check(not panel._commit.visible and panel._refresh,"Чужая проверка недоступна")
	_reject(page)
	_compare()
	page.queue_free()
	if not _failed:
		print("GL_DEFENSE_ENTRY_OK")
	quit(1 if _failed else 0)


func _reject(page) -> void:
	var panel: Skills = page._skills
	for field in ["busy","revision","cost","settle"]:
		var home := _home.duplicate(true)
		var view := _card()
		page.present(view,home,"reaction_defense")
		panel._preview.pressed.emit()
		_calls.clear()
		view = _card()
		view.skill_offer = {"id":"reaction_defense","hero_id":"2","key":"offer","title":"reaction_defense",
			"effect":"Выбор","gold":0,"metal":0}
		match field:
			"busy": home.heroes[0].busy_reason = "Занят"
			"revision": home.revision = "8"
			"cost": view.skill_offer.gold = 0.1
		page.present(_json(view),home,"reaction_defense")
		if field == "settle":
			page.invalidate_path()
		panel._commit.pressed.emit()
		_check(_calls.is_empty() and not panel._commit.visible,"Отказ без изменения · " + field)


func _compare() -> void:
	var board := preload("res://r02/map/comparison.gd").new()
	root.add_child(board)
	for mode in ["pair","solo","busy","late"]:
		var slots := ["2","","" if mode == "solo" else "1","",""]
		var row := {"name":"А","preset":0,"reason":"","items":[],"skills":"",
			"preview":{"max_hp":30,"group":8,"shielded":8,"opening":{"targets":2,"shield":0}},
			"defense":{"reaction":"none","can_share":false}}
		var second := row.duplicate(true)
		second.preset = 1
		second.defense = {"reaction":"defense","can_share":mode != "solo"}
		if mode == "busy":
			row.reason = "Занят"
		board.open({"title":"Путь","condition":"normal","id":8,"difficulty":0,"key":"k"},
			slots,_home.heroes[0],1,"",false,false,false,_home)
		board.receive(_json({"hero_id":"2","route_id":8,"room":1,"difficulty":0,"slots":slots,
			"campaign_id":"1","revision":"6" if mode == "late" else "7","sets":[row,second]}),"",slots)
		var a: String = board._columns[0].accessibility_description
		var b: String = board._columns[1].accessibility_description
		_check(a.contains("заряда себе") == (mode in ["pair","solo"]),"Первый набор · " + mode)
		_check(b.contains("союзника") == (mode in ["pair","busy"]) and b.contains("заряда себе") == (mode == "solo"),
			"Второй набор · " + mode)
	board.queue_free()
