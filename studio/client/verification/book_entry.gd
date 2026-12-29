extends "res://verification/adjust_entry.gd"

const FIRST := {"route_id":10,"difficulty":0,"grant_version":7,"index":0,"label":"Первый","color":"#9ce3b9"}
const LINK := {"route_id":10,"difficulty":0,"grant_version":7,"index":1,"label":"Образец","color":"#96caff"}
var _book = preload("res://journal/journal.tscn").instantiate()


class EmptyGear extends Control:
	func discard_sets() -> void: pass


class EmptyBag extends Control:
	func clear_storage() -> void: pass


func _entries_for_test() -> Array:
	return [{"id":"other","title":"Запись"},
		{"id":"supply","title":"Запись","observations":["Первая","Вторая"],"sources":["Источник"],"compare":[FIRST,LINK]}]


func _fresh() -> Dictionary:
	var view := _atlas(_home(""))
	view.erase("retry")
	var first: Dictionary = view.routes[0]
	first.merge({"id":4,"grant_version":1,"condition":"normal","location_id":10,"payout":{"gold":7,"xp":40}},true)
	var second := first.duplicate(true)
	second.merge({"id":10,"grant_version":7,"key":"fresh","payout":{"gold":6,"xp":30}},true)
	view.routes.append(second)
	for row in view.routes:
		row.loot = []
		for link in [FIRST,LINK]:
			row.loot.append({"name":"Образец","chance":"65 %" if link == FIRST else "35 %","percent":65 if link == FIRST else 35,"color":link.color,"goal_key":"goal-"+row.key,
			"alternatives":[{"route_id":4 if row.id == 10 else 10,"difficulty":0,"index":link.index}]})
	view.selected = 4
	return view


func _read_book(rows: Array) -> void:
	_game.reply = JSON.stringify({"ok":true,"page":"journal","home":_home(""),"view":rows})
	_game._process(0)


func _inspect_book() -> bool:
	var result := _loss()
	result.merge({"won":true,"journal_id":"supply","journal_link":LINK,"color":LINK.color,"difficulty":0,"title":"Образец","find_id":"9","has_find":false,
		"room":3,"route_id":10,"grant_version":7,"slot":2},true)
	result.battle.room = 3
	result.battle.hero_hp = 8
	result.battle.reason = ""
	result.members[0].hero_hp = 8
	_game._show_page("receipt",{"home":_home(""),"view":result})
	_receipt._journal.pressed.emit()
	if _game.calls != [{"op":"journal"}]:
		return false
	_read_book(_entries_for_test())
	if _book._source.selected != 1 or _book._current != 1 or not _book._rows[1].has_focus() or not _book._stamp.visible:
		return false
	_game.pending = "settle"
	_book._compare.pressed.emit()
	_book._compare.pressed.emit()
	if _game.calls != [{"op":"journal"}]:
		return false
	_reply("run_ack",_home(""))
	if _game.calls != [{"op":"journal"},{"op":"map"}]:
		return false
	var busy := _fresh()
	for route in busy.routes:
		route.key = ""
		for item in route.loot:
			item.goal_key = ""
	_reply("map",_home(""),busy)
	if not _map._places.visible or _map._places._context.get("inspect_index") != 1 or not _map._depart.disabled or _map._places._selected != 1 or not _map._goal.is_empty() or _map.selection() != Vector2i(4,0):
		return false
	if not _book._entries.is_empty() or _book._stamp.visible:
		return false
	_key(KEY_ESCAPE)
	if _game.calls != [{"op":"journal"},{"op":"map"},{"op":"journal"}]:
		return false
	var rows := _entries_for_test()
	rows.reverse()
	rows[0].compare.reverse()
	_read_book(rows)
	if _book._source.selected != 0 or _book._current != 0 or not _book._compare.has_focus():
		return false
	_key(KEY_ESCAPE)
	if _game.calls != [{"op":"journal"},{"op":"map"},{"op":"journal"},REPORT]:
		return false
	_reply("receipt",_home(""),result)
	return _receipt._journal.has_focus() and _game.calls.size() == 4


func _invalid_link(reason: String) -> bool:
	var view := _fresh()
	var route: Dictionary = view.routes[1]
	match reason:
		"version": route.grant_version += 1
		"color": route.loot[1].color = "#9ce3b9"
		"other": view.routes[0].unlocked = false
		"index": route.loot[1].alternatives[0].index = 2
	_map.present(view)
	return not _map.inspect_source(LINK) and not _map._places.visible and _map._goal.is_empty()


func _changed_campaign() -> bool:
	_game._show_page("journal",{"home":_home(""),"view":_entries_for_test()})
	_book._rows[1].grab_focus()
	_book._compare.pressed.emit()
	if not _game._journal_bookmark.has("link"):
		return false
	_game.pending = ""
	_game._show_page("journal",{"home":_home(""),"view":[{"id":"other","title":"Запись"}]},true)
	return _game._journal_bookmark.is_empty() and not _book._stamp.visible and not _book._compare.visible and _book._source.item_count == 0 and _book._rows[0].has_focus()


func _run() -> void:
	var home := preload("res://studio/home.gd").new()
	home.name = "Home"
	_map.name = "Map"
	_receipt.name = "Receipt"
	var bag := EmptyBag.new()
	bag.name = "Bag"
	var gear := EmptyGear.new()
	gear.name = "Gear"
	for node in [home,_map,_receipt,_book,bag,gear]:
		_game.add_child(node)
	for id in ["Progress","Ambience","Outdoors"]:
		var node := Stub.new()
		node.name = id
		node.hide()
		_game.add_child(node)
	root.add_child(_game)
	_game._screens.journal = _book
	_receipt.journal_requested.connect(_game._journal_from_report)
	_book.compare_requested.connect(_game._journal_compare)
	_book.close_requested.connect(_game._leave)
	await process_frame
	var ok := _inspect_book()
	if not ok:
		push_error("Осмотр и Esc должны вернуть фокус к записи без выбора пути")
	elif not _changed_campaign():
		push_error("Другая кампания не должна получать ссылку из прежней")
		ok = false
	else:
		for reason in ["version","color","other","index"]:
			if not _invalid_link(reason):
				push_error("Отказ при изменении источника · " + reason)
				ok = false
				break
	_game.free()
	if ok:
		print("GL_BOOK_ENTRY_OK")
	quit(0 if ok else 1)
