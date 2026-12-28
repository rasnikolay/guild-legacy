extends "res://verification/route_decision.gd"

const Home := preload("res://studio/home.gd")
const Places := preload("res://r02/map/places.gd")


func _active_view() -> Dictionary:
	var view := _offer_view()
	view.focus = {"id":"a","title":"Учения","selected":false,"ready":true,"funded":false,
		"cost":{"gold":18,"metal":2},"have":{"gold":9,"metal":2},"missing":{"gold":9,"metal":0}}
	view.runs = [{"id":"8","attempt_id":"11","assignment_id":"8","until_focus":"a","repeat":true,
		"away":false,"title":"Соседний путь","room":2,"paused":false,"speed":4,"cycle":3,"scene_id":0,
		"condition":"normal","slots":["3","","","",""],"income":{"gold":"6","metal":"2","auto_metal":"1"}}]
	view.routes[0].payout.with_active = {"focus_id":"a","attempt_id":"11","assignment_id":"8","gold":6}
	return view


func _joint_is_exact() -> bool:
	var view := _active_view()
	var row: Dictionary = view.routes[0]
	if Places.joint(view.focus,row,view.runs).is_empty() or not Places.joint(view.focus,view.routes[1],view.runs).is_empty():
		return false
	for field in ["assignment_id","attempt_id","until_focus","paused","repeat"]:
		var other: Array = view.runs.duplicate(true)
		other[0][field] = {"paused":true,"repeat":false}.get(field,"другой")
		if not Places.joint(view.focus,row,other).is_empty():
			return false
	view.focus.cost.gold += 1
	return Places.joint(view.focus,row,view.runs).is_empty()


func _pause() -> bool:
	var view := _active_view()
	_map.present(view)
	_map._show_places(0)
	if not _map._places._facts.get_parsed_text().contains("Две победы покроют цену"):
		return false
	var next := view.duplicate(true)
	next.runs[0].paused = true
	_map.refresh_live(next)
	return _map._stale and not _map._places.visible and _calls.is_empty()


func _rearrange() -> bool:
	_reads.clear()
	_map.present(_offer_view())
	_map._show_places(0)
	var board = _map._places
	if _reads.size() != 1:
		return false
	board._cycle(2)
	_map.inspected_opening(_reads[0],_answer(0,0))
	if _reads.size() != 2:
		return false
	board._cycle(2)
	_map.inspected_opening(_reads[1],_answer(1,8))
	board._cycle(2)
	if _reads.size() != 2 or not board._facts.get_parsed_text().contains("0 → 8"):
		return false
	board.cancel()
	var shifted := ["","2","1","",""]
	if not _map._party.prepare_group(shifted):
		return false
	_map._show_places(1)
	var ok: bool = _reads.size() == 3 and _reads[2].slots == shifted and not board._facts.get_parsed_text().contains("После вашего залпа")
	board.cancel()
	return ok and _calls.is_empty()


func _yard() -> bool:
	var view := _active_view()
	var focus: Dictionary = view.focus
	var rows: Array = view.runs
	var text := Home._goal_caption(focus,rows)
	if not text.contains("№3") or not text.contains("9 золота"):
		return false
	rows[0].until_focus = "другая"
	if Home._goal_caption(focus,rows).contains("№3"):
		return false
	focus.distribution = {"groups":[{"slots":rows[0].slots}]}
	focus.contribution = {"groups":[{"assignment_id":"8","status":"running","series":true,"gold":"6","metal":"0"}]}
	rows[0].paused = true
	text = Home._share_caption(focus,0,rows,"")
	if text != "№3 · Учения · пауза\nЗачислено 6 золота · за серию":
		return false
	focus.missing.gold = 0
	focus.have.gold = 18
	return Home._goal_caption(focus,rows).contains("Средств хватает") and Runs._assignment(rows[0]).contains("6 зол. / 2 мет.")


func _return_mode() -> bool:
	var source := {"tab":"salvage","workshop":{"routes":[
		{"route_id":3,"difficulty":0,"order":""},{"route_id":4,"difficulty":0,"order":"mining"}]}}
	var ordinary := Trip.after_departure(source,{"route_id":3,"difficulty":0})
	if ordinary.get("regular") != true or ordinary.tab != "sharpen" or source.tab != "salvage" or source.has("regular"):
		return false
	var other := {"route_id":4,"difficulty":0}
	if not Trip.after_departure(source,other).is_empty():
		return false
	other.order = "mining"
	return Trip.after_departure(source,other) == source


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.inspect_opening.connect(func(request): _reads.append(request))
	_map.party_requested.connect(func(command): _calls.append(command))
	_map.depart_requested.connect(func(key): _calls.append(key))
	await process_frame
	if not _joint_is_exact():
		push_error("Совместный прогноз требует действующей попытки, цены и цели")
	elif not _return_mode():
		push_error("Возврат к заточке требует совпадения пути и заказа, а отмена сохраняет прежнюю вкладку")
	elif not _yard():
		push_error("Двор должен отличать факт за серию от остатка до цели")
	elif not _pause():
		push_error("Пауза другой группы должна снять совместный прогноз без отправки")
	elif not _rearrange():
		push_error("Для двух условий нужны два запроса и новая сверка после перестановки")
	else:
		print("GL_ACTIVE_GOAL_OK")
		quit()
		return
	quit(1)
