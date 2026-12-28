extends "res://verification/series_choice.gd"

const Harness := preload("res://verification/adjust_entry.gd")
var menu := Harness.Menu.new()


func _bound() -> Dictionary:
	var view := _series()
	view.retry.continuation.loot.merge({"hero_id":"1","preset":0,"previous_id":"9","found_id":"","stop":false})
	view.set_target = {"hero_id":"1","hero":"Ира","preset":0,"previous_id":"9","id":"","stop":false,
		"route_id":10,"difficulty":0,"goal_key":"goal-other","reason":""}
	view.party_home.reports = [{"id":"15","attempt_id":"17","slots":TEAM}]
	return view


func _prepare() -> bool:
	_map.discard()
	_calls.clear()
	var view := _bound()
	_map.present(view)
	_map.open_remaining(view.retry.continuation,view.retry)
	var panel = _map._repeat
	if not panel.visible or panel.personal.item_count != 4:
		return false
	panel.personal.select(2)
	panel.personal.item_selected.emit(2)
	if not panel._start.text.contains("Открыть отдельный поход"):
		return false
	panel._start.pressed.emit()
	return _calls == [{"op":"map"}]


func _unbound(change := "") -> Dictionary:
	var view := _bound()
	view.erase("retry")
	if change != "target":
		view.erase("set_target")
	for route in view.routes:
		route.key += "-fresh"
		if change != "key":
			route.loot[0].goal_key += "-fresh"
	match change:
		"revision": view.party_home.revision = "9007199254740994"
		"attempt": view.party_home.reports[0].attempt_id = "18"
		"slots": view.party_home.reports[0].slots = ["2","1","","",""]
		"version": view.routes[0].grant_version = 42
		"link": view.routes[2].loot[0].alternatives.clear()
	return view


func _refuse_change(change: String) -> bool:
	if not _prepare():
		return false
	_map.present(_unbound(change))
	return not _map._repeat.visible and _calls == [{"op":"map"}]


func _cancel_separate() -> bool:
	if not _prepare():
		return false
	var view := _unbound()
	menu.snapshot = view.party_home
	_map.present(view)
	if not _map._repeat._back.has_focus() or not _map._set_target.is_empty():
		return false
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	_map._input(event)
	return menu.calls == [{"op":"report","run_id":"15"}] and _calls == [{"op":"map"}]


func _confirmed() -> bool:
	if not _prepare():
		return false
	_map.present(_unbound())
	var panel = _map._repeat
	if not panel.visible or not panel._details.text.contains("Без привязки") or _calls.size() != 1:
		return false
	panel._start.pressed.emit()
	panel._start.pressed.emit()
	return _calls == [{"op":"map"},{"op":"depart","key":"goal-r0-fresh","slots":TEAM,
		"revision":REVISION,"background":true,"repeat":true,"away":false}]


func _interrupted() -> bool:
	if not _confirmed():
		return false
	menu._after_settle = _calls.back()
	var home: Dictionary = _unbound("revision").party_home
	menu._settled({"ok":true,"page":"run_ack","home":home})
	if not menu.calls.is_empty() or not _map._back.has_focus():
		return false
	var event := InputEventKey.new()
	event.keycode = KEY_ENTER
	event.pressed = true
	_map._input(event)
	return menu.calls == [{"op":"report","run_id":"15"}] and _calls.size() == 2


func _run() -> void:
	var home := Control.new()
	home.name = "Home"
	menu.add_child(home)
	var receipt = preload("res://r02/receipt/receipt.tscn").instantiate()
	receipt.name = "Receipt"
	receipt.hide()
	menu.add_child(receipt)
	_map.name = "Map"
	menu.add_child(_map)
	root.add_child(menu)
	menu.page = "map"
	_map.show()
	_map.party_requested.disconnect(menu._send)
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	var ok := true
	for change in ["revision","attempt","target","key","slots","version","link"]:
		if not _refuse_change(change):
			push_error("Повторная сверка не отклонила изменение · " + change)
			ok = false
			break
	if ok and not _interrupted():
		push_error("После отмены отправки Enter должен открыть исходный итог")
		ok = false
	menu.calls.clear()
	menu.pending = ""
	if ok and not _cancel_separate():
		push_error("Esc должен открыть прежний итог без запуска")
		ok = false
	menu.free()
	if ok:
		print("GL_SEPARATE_ENTRY_OK")
	quit(0 if ok else 1)
