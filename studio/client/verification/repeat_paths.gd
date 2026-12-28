extends SceneTree

const Paths := preload("res://r02/map/repeat_paths.gd")
const SLOTS := ["2","1","3","",""]
const GOAL := {"hero_id":"1","id":"rally"}
var _calls := []
var _map = preload("res://r02/map/map.tscn").instantiate()


func _initialize() -> void:
	_run.call_deferred()


func _forecast(id: int) -> Dictionary:
	return {"route_id":id,"difficulty":0,"slots":SLOTS,"hero_ids":["2","1","3"],
		"opening":[{"room":1,"targets":1,"shield":0},{"room":2,"targets":4 if id == 2 else 1,"shield":0},
			{"room":3,"targets":1,"shield":0}],
		"personal_warnings":[] if id == 2 else [{"hero_id":"1","id":"rally","skill":"cover","missing_uses":1,"warning":"Три зала"}]}


func _view() -> Dictionary:
	var heroes := []
	for id in ["1","2","3"]:
		heroes.append({"id":id,"name":"Ира","level":"4","attack":"8","health":"40","busy_reason":"",
			"reason":"","items":[],"sets":[],"exchanges":[],"experience":"375"})
	heroes[0].path = {"hero_id":"1","id":"rally","level":4,"uses":23,"busy_reason":"",
		"milestones":[{"id":"rally","level":7,"uses":24,"reason":""}]}
	var view := {"company":{"slots":SLOTS,"limit":3,"heroes":heroes,"recruits":[]},
		"runs":[],"routes":[],"selected":7,"repeat_enabled":true,"opening_enabled":true,"until_personal_enabled":true}
	for id in [7,2]:
		view.routes.append({"id":id,"scene_id":0,"difficulty":0,"condition":"normal","location_id":0,"location":"Двор",
			"title":"Путь %d" % id,"active":false,"key":str(id),"unlocked":true,"cleared":true,
			"wins":"1","best":"","detail":"","loot":[],"start_speed":2,"repeat_reason":"","repeat_condition":"Победа",
			"openings":[_forecast(id)]})
	return view


func _excluded() -> bool:
	var routes: Array = _view().routes
	var source: Dictionary = routes[0].openings[0]
	var candidate: Dictionary = routes[1].openings[0]
	for row in [source, candidate]:
		for field in ["slots","hero_ids","opening"]:
			var original: Array = row[field]
			row[field] = original.duplicate()
			row[field].reverse()
			if not Paths.choices(routes,0,SLOTS,["2","1","3"],GOAL,false).is_empty():
				return false
			row[field] = original
	var warning: Dictionary = source.personal_warnings[0]
	for field in ["hero_id","id","skill","missing_uses"]:
		var original: Variant = warning[field]
		warning[field] = 0 if field == "missing_uses" else "other"
		if not Paths.choices(routes,0,SLOTS,["2","1","3"],GOAL,true).is_empty():
			return false
		warning[field] = original
	candidate.opening[1].targets = 1
	return Paths.choices(routes,0,SLOTS,["2","1","3"],GOAL,true).is_empty()


func _choose() -> void:
	var panel = _map._repeat
	panel.paths.select(1)
	panel.paths.item_selected.emit(1)


func _open(view: Dictionary) -> void:
	_map.present(view)
	_map._mode(1)
	var panel = _map._repeat
	panel.personal.select(1)
	panel.personal.item_selected.emit(1)
	panel._away.button_pressed = true
	_choose()


func _preview() -> bool:
	var view := _view()
	view.routes[1].openings.clear()
	_open(view)
	var panel = _map._repeat
	if _calls != [{"op":"opening","key":"2","slots":SLOTS}] or not panel._start.disabled:
		return false
	_map.receive_teams("opening",_forecast(2))
	if not panel._details.text.contains("1 / 4 / 1") or _map.selection() != Vector2i(7,0):
		return false
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc,true)
	if not panel.visible or not panel.paths.has_focus() or not panel.preview.is_empty() or panel.personal_goal() != GOAL or not panel._away.button_pressed:
		return false
	_choose()
	_map._routes[1].key = "changed"
	panel._start.pressed.emit()
	return _calls.size() == 1 and _map.selection() == Vector2i(7,0)


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	if not _excluded():
		push_error("Для смены пути нужны точный рубеж, места и три зала")
	elif not _preview():
		push_error("Осмотр, Esc и смена ключа должны сохранить исходный путь без отправки")
	else:
		_calls.clear()
		_open(_view())
		_map._repeat._start.pressed.emit()
		_map._repeat._start.pressed.emit()
		if _calls == [{"op":"depart","key":"2","slots":SLOTS,"repeat":true,"background":true,"away":true,"until_personal":GOAL}]:
			print("GL_REPEAT_PATHS_OK")
			quit()
			return
		push_error("Только явный старт должен один раз отправить тот же строй с личным рубежом и выбранным режимом")
	quit(1)
