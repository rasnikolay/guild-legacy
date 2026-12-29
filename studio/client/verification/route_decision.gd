extends "res://verification/repeat_paths.gd"

const Trip := preload("res://r02/map/source_trip.gd")
const Runs := preload("res://studio/runs.gd")
const RepeatPanel := preload("res://r02/map/repeat_panel.gd")
const TEAM := ["1","2","","",""]
var _reads := []


func _offer_view() -> Dictionary:
	var view := _view()
	view.company.slots = TEAM.duplicate()
	view.selected = 4
	for i in 2:
		var row: Dictionary = view.routes[i]
		row.id = 4
		row.key = "r%d" % i
		row.title = "Один путь"
		row.difficulty = i
		row.condition = "normal" if i == 0 else "fortified"
		row.openings = []
		row.risk = {"final_shield":32 + i*8,"hp_bonus_percent":25*i}
		row.payout = {"gold":7 + 2*i,"xp":40 + 10*i,"metal":0,"missing_after":{"gold":2 - 2*i,"metal":0}}
	return view


func _answer(level: int, shield: int) -> Dictionary:
	var data := _forecast(4)
	data.slots = TEAM.duplicate()
	data.hero_ids = ["1","2"]
	data.difficulty = level
	data.opening[2].shield = shield
	return data


func _comparison() -> bool:
	var view := _offer_view()
	view.focus = {"id":"a","title":"Общая цель","cost":{"gold":18,"metal":2},"have":{"gold":9,"metal":2},"missing":{"gold":9,"metal":0}}
	_map.present(view)
	_map._show_places(0)
	var board = _map._places
	if _reads.size() != 1 or _reads[0].slots != TEAM or _reads[0].key != "r0" or not board._strip.visible:
		return false
	_map.inspected_opening(_reads[0],_answer(0,0))
	var text: String = board._facts.get_parsed_text()
	if not text.contains("Останется добыть 2 золота") or text.contains("→") or not text.contains("После вашего залпа 0"):
		return false
	board._cycle(2)
	if _reads.size() != 2 or _reads[1].key != "r1" or board._facts.get_parsed_text().contains("После вашего залпа"):
		return false
	_map.inspected_opening(_reads[1],_answer(1,8))
	text = board._facts.get_parsed_text()
	for expected in ["+25%","32 → 40","После вашего залпа 0 → 8","7 → 9","40 → 50","На цель хватит"]:
		if not text.contains(expected):
			return false
	if not RepeatPanel._reward(board._routes[1]).contains("9 золота"):
		return false
	board.cancel()
	return _calls.is_empty() and not board._strip.visible and board._facts.get_parsed_text().is_empty() and board.choose.accessibility_description.is_empty() and _map.selection() == Vector2i(4,0)


func _mismatch() -> bool:
	for field in ["slots","hero_ids","route_id","difficulty"]:
		_reads.clear()
		_map.present(_offer_view())
		_map._show_places(0)
		var data := _answer(0,0)
		data[field] = {"slots":["2","1","","",""],"hero_ids":["2","1"],"route_id":3,"difficulty":1}[field]
		if _reads.size() != 1:
			return false
		_map.inspected_opening(_reads[0],data)
		if _map._places._facts.get_parsed_text().contains("После вашего залпа"):
			return false
		_map._places.cancel()
	return true


func _single_variant() -> bool:
	var view := _offer_view()
	view.routes[0].unlocked = false
	view.routes[1].erase("risk")
	view.routes[1].danger = "Условие пути"
	_reads.clear()
	_map.present(view)
	_map._show_places(1)
	var board = _map._places
	var text: String = board._facts.get_parsed_text()
	var good: bool = _reads.is_empty() and board._hint.visible and board._steps[1].disabled and text.contains("Условие пути") and not text.contains("→")
	board.cancel()
	return good


func _source() -> bool:
	var home := {"hero_id":"1","revision":"18"}
	var rows := []
	var offer := {"item_id":"12","rank":"+0","hero_id":"1","owner_id":"","revision":"18","routes":[]}
	for id in [3,4]:
		rows.append({"id":id,"difficulty":0,"grant_version":1,"unlocked":true,"key":str(id)})
		offer.routes.append({"route_id":id,"difficulty":0,"grant_version":1,"order":"" if id == 3 else "mining"})
	var source := {"item_id":"12","hero_id":"1","workshop":offer.duplicate(true)}
	for op in ["orders","depart"]:
		var original := {"op":op,"key":"4","slots":TEAM}
		var expected := original.duplicate()
		expected.revision = home.revision
		if Trip.command(original,source,offer,home,rows) != expected or original.has("revision"):
			return false
		if Trip.command(original,{},offer,home,rows) != original:
			return false
		if not Trip.command(original,source,{},home,rows).is_empty():
			return false
	offer.routes[0].grant_version = 2
	if Trip.current(source,offer,home,rows):
		return false
	home.revision = "19"
	if Trip.current(source,source.workshop,home,rows):
		return false
	var item := {"id":"12","rank":"+0","owner_id":"","can_forge":true}
	if not Trip.can_return(source,item,home):
		return false
	for field in ["owner_id","rank","id"]:
		var other := item.duplicate()
		other[field] = "2"
		if Trip.can_return(source,other,home):
			return false
	return true


func _credit() -> bool:
	var row := {"id":"9","assignment_id":"9","attempt_id":"10","goal_name":"Перчатки","income":{"gold":"7","metal":"2","auto_metal":"1"}}
	var text := Runs._assignment(row)
	row.assignment_id = "8"
	return text.contains("Перчатки") and text.contains("7 зол. / 2 мет.") and not Runs._assignment(row).contains("Получено")


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.inspect_opening.connect(func(request): _reads.append(request))
	_map.party_requested.connect(func(command): _calls.append(command))
	_map.depart_requested.connect(func(key): _calls.append(key))
	await process_frame
	if not _comparison():
		push_error("Две сложности должны сравниваться для текущих мест без отправки")
	elif not _mismatch():
		push_error("Ответ другой расстановки или дороги не должен давать остаток щита")
	elif not _single_variant():
		push_error("Одиночное условие без чисел должно сохранять текст угрозы")
	elif not _source():
		push_error("Возврат к той же вещи после боя не должен разрешать прежнюю отправку")
	elif not _credit():
		push_error("Зачисление должно относиться к назначению без повторного учёта разбора")
	else:
		print("GL_ROUTE_DECISION_OK")
		quit()
		return
	quit(1)
