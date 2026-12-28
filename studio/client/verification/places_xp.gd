extends SceneTree

# Вымышленные ответы, без файлов кампании, адаптера и отправки отряда.
var _board := preload("res://r02/map/places.gd").new()
var _routes := []
var _home := {"xp_per_level":100, "heroes":[
	{"id":"1","name":"Ира","level":"2","xp_to_next":45},
	{"id":"2","name":"Ира","level":"1","xp_to_next":40},
	{"id":"3","name":"Олег","level":"7","xp_to_next":10}]}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(_board)
	for i in 2:
		_routes.append({"id":i,"location_id":i,"location":"Место %d" % i,"title":"Путь",
			"difficulty":0,"unlocked":true,"key":"view","payout":{"gold":0,"xp":40 + 10*i}})
	if not _route_change() or not _new_party() or not _capacity() or not _legacy():
		quit(1)
		return
	print("GL_PLACES_XP_OK")
	quit(0)


func _route_change() -> bool:
	_board.open(_routes,0,[],["1","2"],_home)
	var lines := _board._outcomes
	if not lines[0].visible or not lines[0].tooltip_text.contains("останется 5 опыта") or not lines[1].text.contains("1 → 2") or lines[2].visible:
		push_error("40 опыта должны оставить первому герою 5 и повысить уровень второго ровно на пороге")
		return false
	_board._pins[1].pressed.emit()
	if not lines[0].text.contains("2 → 3") or not _board._pins[1].has_focus() or _board._selected != 1:
		push_error("При выборе другого места 50 опыта должны повысить уровень первого героя")
		return false
	for i in 2:
		var area := lines[i].get_rect()
		if area.position.y < _board._names[i].get_rect().end.y or area.end.y >= _board._hint.position.y:
			push_error("Прогноз не должен перекрывать имя или подсказку")
			return false
	return true


func _new_party() -> bool:
	var lines := _board._outcomes
	_board.open(_routes,0,[],["2","1"],_home)
	if not lines[0].tooltip_text.begins_with("№2 ") or not lines[1].tooltip_text.contains("останется 5 опыта"):
		push_error("При перестановке тёзок прогноз должен следовать за номером")
		return false
	var several: Dictionary = _routes[0].duplicate(true)
	several.payout.xp = 210
	_board.open([several],0,[],["3"],_home)
	if not lines[0].text.contains("7 → 10") or lines[1].visible or lines[2].visible:
		push_error("При смене строя нужно показать все три уровня только участнику")
		return false
	return true


func _capacity() -> bool:
	var state := _home.duplicate(true)
	state.heroes[0].merge({"level":"184467440737095516","xp_to_next":25,"xp_capacity":40},true)
	state.heroes[1].xp_to_next = null
	_board.open(_routes,0,[],["1","2"],state)
	var lines := _board._outcomes
	if not lines[0].tooltip_text.contains("184467440737095517") or not lines[0].text.contains("+1 ур.") or lines[1].visible:
		push_error("Граница опыта должна сохранить точный уровень и скрыть недостижимый порог")
		return false
	_board._pins[1].pressed.emit()
	if lines[0].visible or not lines[0].tooltip_text.is_empty():
		push_error("Нельзя прогнозировать уровень при превышении ёмкости счётчика")
		return false
	return true


func _legacy() -> bool:
	_board.open(_routes,0,[],["1"],_home)
	var old := {"heroes":[{"id":"1","name":"Ира","level":"1"}]}
	_board.open(_routes,0,[],["1"],old)
	if not _board._portraits[0].visible or _board._outcomes.any(func(line): return line.visible or not line.text.is_empty()):
		push_error("При смене кампании старый ответ не должен наследовать прогноз")
		return false
	var route: Dictionary = _routes[0].duplicate(true)
	route.payout.erase("xp")
	_board.open([route],0,[],["1"],_home)
	if _board._outcomes[0].visible or _board._facts.get_parsed_text().contains("опыта"):
		push_error("Отсутствующую выплату опыта нельзя считать нулевой")
		return false
	return true
