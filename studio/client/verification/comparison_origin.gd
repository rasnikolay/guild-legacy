extends "res://verification/clip_entry.gd"


func _eligible(origin: String, ordered: bool) -> bool:
	var view := _view()
	view.company.slots = TEAM
	view.compare_enabled = true
	view.selected = 3
	view.routes[0].merge({"id":3,"scene_id":3,"key":"fresh","openings":[]},true)
	if not ordered:
		view.retry = {"route_id":3,"difficulty":0,"slots":TEAM,"goal_key":"","reason":"","attempt_id":origin}
	_map.present(view)
	if ordered:
		_map._order = {"id":"mining"}
	_map.compare("1",1,not ordered,Vector2i(3,0),"81")
	_map.receive_comparison(_answer(1))
	var page = _map._comparison
	var expected := not ordered and origin == "81"
	var valid: bool = page._play.visible == expected and not page._columns[0].get_parsed_text().is_empty()
	page.hide()
	_map.discard()
	return valid


func _run() -> void:
	root.add_child(_map)
	_map.show()
	await process_frame
	for source in ["81","82",""]:
		if not _eligible(source,false):
			push_error("Для записи необходима исходная попытка")
			quit(1)
			return
	if not _eligible("",true):
		push_error("Для заказа должен остаться только прогноз")
		quit(1)
		return
	print("GL_COMPARISON_ORIGIN_OK")
	quit()
