extends "res://verification/peer_entry.gd"

const TEAM := ["1","2","","",""]


func _order_result(failed: bool) -> Dictionary:
	var row := _result_for(false)
	row.erase("peer_find")
	row.merge({"assignment_id":RUN,"slots":TEAM,"route_id":7,"difficulty":0,"grant_version":4,
		"goal_selected":false,"order":"escort","secured":true,"bonus_pending":false,
		"escort_failed":failed,"protected_hero_id":"2","alloy":"0" if failed else "1"},true)
	row.members.append(row.members[0].duplicate(true))
	for i in 2:
		row.members[i].hero_id = TEAM[i]
		row.members[i].actor_id = 101+i
	return row


func _order_home(row: Dictionary) -> Dictionary:
	var home := _pair_home()
	home.reports = [row.duplicate(true)]
	home.reports[0].id = RUN
	home.reports[0].find_id = ""
	return home


func _orders_response() -> Dictionary:
	var rows := []
	for id in ["1","2"]:
		rows.append({"id":"escort","protected_hero_id":id,"allowed":true,"key":"option-"+id,
			"reason":"","risk":"Условие","alloy":1,"plan":"plan_escort"})
	return {"key":"here","orders":rows}


func _open_choice(failed: bool) -> bool:
	var row := _order_result(failed)
	var home := _order_home(row)
	_game.calls.clear()
	_game.snapshot = home
	_game._read_report(RUN)
	_reply("receipt",home,row)
	if _receipt.escort_origin.get("protected_hero_id") != "2":
		return false
	_receipt._retry.pressed.emit()
	_reply("receipt",home,row)
	if _game.calls != [REPORT,REPORT,{"op":"map"}]:
		return false
	var atlas := _atlas(home)
	atlas.orders_enabled = true
	atlas.retry.slots = TEAM
	atlas.routes[0].grant_version = 4
	atlas.routes[0].cleared = true
	_reply("map",home,atlas)
	var request := {"op":"orders","key":"here","slots":TEAM,"repeat":false,"away":false,"revision":"33"}
	return _game.calls.size() == 4 and _game.calls.back() == request and _map._order.is_empty()


func _cancel_choice() -> bool:
	if not _open_choice(true):
		return false
	var row := _order_result(true)
	var home := _order_home(row)
	_reply("orders",home,_orders_response())
	if not _map._orders._close.has_focus() or not _map._order.is_empty():
		return false
	_key(KEY_ESCAPE)
	if _game.calls.size() != 5 or _game.calls.back() != REPORT:
		return false
	_reply("receipt",home,row)
	return _receipt._retry.has_focus() and _game.snapshot.revision == "33" and _receipt.escort_origin.escort_failed


func _changed_slots() -> bool:
	if not _open_choice(false):
		return false
	_map._party.slots = ["1","3","","",""]
	_reply("orders",_order_home(_order_result(false)),_orders_response())
	return not _map._orders.visible and _map._order.is_empty() and _game.calls.size() == 4


func _manual_choice() -> bool:
	var home := _order_home(_order_result(false))
	_map._party.slots = TEAM.duplicate()
	_map._open_orders()
	_reply("orders",home,_orders_response())
	var selected := false
	for button in _map._orders._list.get_children():
		if button is Button and button.text.contains("№1"):
			button.pressed.emit()
			selected = true
			break
	if not selected or _game.calls.size() != 5 or _map._order.get("protected_hero_id") != "1":
		return false
	_map._confirm()
	if _game.calls.size() != 6 or _game.calls.back().op != "orders":
		return false
	# Перехватываем только команду, которая ушла бы после отдельной отправки.
	_map.party_requested.disconnect(_game._send)
	_map.party_requested.connect(func(command): _game.calls.append(command))
	var fresh := _orders_response()
	fresh.orders[0].key = "fresh"
	_reply("orders",home,fresh)
	return _game.calls.size() == 7 and _game.calls.back() == {
		"op":"depart","key":"here","slots":TEAM,"order_key":"fresh","revision":"33"}


func _changed_link() -> bool:
	_bag = true
	if not _start_from_first():
		return false
	_reply("receipt",_pair_home(),_result_for(false))
	_reply("receipt",_pair_home(),_result_for(true))
	if _receipt._peer.visible:
		return false
	_key(KEY_ESCAPE)
	_bag = false
	_reply("receipt",_pair_home(),_result_for(false))
	return _game.calls == [REPORT,REPORT,SECOND,REPORT] and not _receipt._peer.has_focus()


func _run() -> void:
	var yard := preload("res://studio/home.gd").new()
	yard.name = "Home"
	_game.add_child(yard)
	_receipt.name = "Receipt"
	_map.name = "Map"
	_game.add_child(_receipt)
	_game.add_child(_map)
	for id in ["Progress","Ambience","Outdoors"]:
		var node := Stub.new()
		node.name = id
		node.hide()
		_game.add_child(node)
	root.add_child(_game)
	_receipt.retry_requested.connect(_game._retry_from_report)
	_receipt.peer_requested.connect(_game._peer_from_report)
	_receipt.close_requested.connect(_game._leave)
	_game.snapshot = _pair_home()
	await process_frame
	if not _changed_link():
		push_error("Другое основание ссылки не должно забирать фокус")
	elif not _cancel_choice():
		push_error("Отмена должна вернуть к исходной попытке без заказа")
	elif not _changed_slots():
		push_error("Смена мест должна отменить запоздалый показ")
	elif not _manual_choice():
		push_error("Отправка должна использовать только новый ключ выбранного героя")
	else:
		print("GL_ORDER_RETURN_OK")
		quit(0)
		return
	quit(1)
