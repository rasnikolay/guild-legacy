extends "res://verification/peer_entry.gd"

const Trip := preload("res://r02/map/source_trip.gd")
var forge = preload("res://r02/forge/forge.tscn").instantiate()


func _order_result() -> Dictionary:
	var row := _result_for(false)
	row.erase("peer_find")
	row.merge({"route_id":4,"order":"mining","secured":true,"bonus_pending":false,"alloy":"1",
		"find_owner_id":"","workshop_find":{"campaign_id":"17","revision":"33","hero_id":"1","run_id":RUN,
			"attempt_id":ATTEMPT,"mode":0,"item_id":"11","owner_id":"","rank":"+0"}},true)
	return row


func _reject_link() -> bool:
	for field in ["campaign_id","revision","attempt_id","run_id","item_id","hero_id","owner_id"]:
		var row := _order_result()
		row.workshop_find[field] = "99"
		if not Trip.from_report(row,_pair_home()).is_empty():
			return false
	var pending := _order_result()
	pending.bonus_pending = true
	return Trip.from_report(pending,_pair_home()).is_empty()


func _order_visit() -> bool:
	_game._read_report(RUN)
	_reply("receipt",_pair_home(),_order_result())
	if not _receipt._workshop.visible or not _receipt._workshop.text.contains("№11"):
		return false
	_receipt._workshop.pressed.emit()
	if _game.calls != [REPORT,{"op":"bag"}]:
		return false
	var item := {"id":"11","owner_id":"","rank":"+0","can_forge":true,"key":"own"}
	var other := item.duplicate()
	other.merge({"id":"12","key":"other"},true)
	_reply("bag",_pair_home(),{"rows":[other,item]})
	if _game.calls.back() != {"op":"forge","key":"own"}:
		return false
	var before := {"level":0,"health":35,"group":8,"shielded":8,"effective_trait":""}
	var after := before.duplicate()
	after.level = 1
	var view := {"id":"11","item_id":"11","name":"Вещь","rank":"+0","owner_id":"","details":"Склад",
		"workshop_enabled":true,"workshop_stock":{"gold":"10","metal":"1"},"alloy":"1","sources":[],
		"plan_escort":false,"plan_mining":false,"reforge":{"allowed":false,"reason":"Недоступно","key":""},
		"alloy_sharpen":{"allowed":true,"id":"alloy_sharpen","key":"check","hero":"Ира","hero_id":"1",
			"before":before,"after":after,"gold":3,"metal":1,"alloy_cost":1,
			"remaining":{"gold":"7","metal":"0","alloy":"0"}}}
	_reply("forge",_pair_home(),view)
	var panel = forge._workshop
	if not panel.is_visible_in_tree() or not panel._stock.visible or not panel._body.text.contains("Останется · золото 7, металл 0, сплав 0"):
		return false
	_key(KEY_ESCAPE)
	if panel.visible or _game.calls.size() != 3:
		return false
	_key(KEY_ESCAPE)
	if _game.calls.back() != {"op":"home"}:
		return false
	_reply("home",_pair_home())
	if _game.calls.back() != REPORT:
		return false
	_reply("receipt",_pair_home(),_order_result())
	return _game.calls.size() == 5 and _receipt._workshop.has_focus() and _game.snapshot.revision == "33"


func _run() -> void:
	for node in [preload("res://studio/home.gd").new(),_receipt,_map,forge]:
		_game.add_child(node)
	_game.get_child(0).name = "Home"
	_receipt.name = "Receipt"
	_map.name = "Map"
	forge.name = "Forge"
	var chapters := preload("res://studio/chapters/page.gd").new()
	chapters.name = "Chapters"
	chapters.hide()
	_game.add_child(chapters)
	for id in ["Progress","Ambience","Outdoors"]:
		var node := Stub.new()
		node.name = id
		node.hide()
		_game.add_child(node)
	root.add_child(_game)
	_game._screens.forge = forge
	_receipt.workshop_requested.connect(_game._return_to_item)
	forge.close_requested.connect(_game._leave)
	forge.skill_requested.connect(_game._send)
	_game.snapshot = _pair_home()
	await process_frame
	var ok := _reject_link() and _order_visit()
	if ok:
		print("GL_WORKSHOP_ENTRY_OK")
	else:
		push_error("Мастерская должна открыть точный номер и вернуть исходный итог без оплаты")
	_game.free()
	quit(0 if ok else 1)
