extends "res://verification/adjust_entry.gd"

const SECOND := {"op":"report","run_id":"8"}


var _bag := false


func _pair_home() -> Dictionary:
	var home := _home("")
	home.merge({"campaign_id":"17","revision":"33"})
	home.reports[0].slots = ["1","","","",""]
	home.reports[1].won = true
	home.reports[1].room = 3
	return home


func _result_for(second: bool) -> Dictionary:
	var row := _loss()
	row.merge({"won":true,"title":"Вещь","room":3,"slot":2,"has_find":true,
		"find_id":"10" if second else "11","goal_selected":true,"goal_met":false,"goal_name":"Цель",
		"peer_find":{"run_id":RUN,"attempt_id":ATTEMPT,"find_id":"11"} if second else
			{"run_id":"8","attempt_id":"8","find_id":"10"}},true)
	if _bag:
		row.bag_find = row.peer_find
		row.erase("peer_find")
	row.battle.room = 3
	row.battle.hero_hp = 8
	row.battle.reason = ""
	row.members[0].hero_hp = 8
	if second:
		row.run_id = "8"
		row.attempt_id = "8"
		row.slots = ["1","","","",""]
		row.members[0].hero_id = "1"
		row.members[0].actor_id = 101
	return row


func _start_from_first() -> bool:
	_game.calls.clear()
	_game._read_report(RUN)
	_reply("receipt",_pair_home(),_result_for(false))
	if not _receipt._peer.is_visible_in_tree() or _receipt._peer.has_focus() or _receipt._attempt.goal_met:
		return false
	_receipt._peer.pressed.emit()
	return _game.calls == [REPORT,REPORT] and _game._report_id == RUN and _game._report_item == "11"


func _visit() -> bool:
	if not _start_from_first():
		return false
	_reply("receipt",_pair_home(),_result_for(false))
	if _game.calls != [REPORT,REPORT,SECOND] or _receipt._attempt.run_id != RUN:
		return false
	_reply("receipt",_pair_home(),_result_for(true))
	if (_receipt._peer.visible or _game._report_id != "8" or _game._report_item != "10"
			or _receipt._attempt.goal_met or not _receipt._gear.visible):
		return false
	_key(KEY_ESCAPE)
	if _game.calls != [REPORT,REPORT,SECOND,REPORT]:
		return false
	_reply("receipt",_pair_home(),_result_for(false))
	return (_game._report_id == RUN and _receipt._attempt.attempt_id == ATTEMPT and _receipt._peer.has_focus()
		and not _receipt._attempt.goal_met and _game._report_item == "11" and _game._peer_report.is_empty())


func _gone() -> bool:
	if not _start_from_first():
		return false
	var current := _result_for(false)
	current.erase("peer_find")
	_reply("receipt",_pair_home(),current)
	return _game.calls == [REPORT,REPORT] and not _receipt._peer.visible and _game._report_item == "11"


func _changed(field: String) -> bool:
	if not _start_from_first():
		return false
	_reply("receipt",_pair_home(),_result_for(false))
	var changed := _result_for(true)
	var home := _pair_home()
	if field == "revision":
		home.revision = "34"
	else:
		changed[field] = "99"
	_reply("receipt",home,changed)
	if _game.calls != [REPORT,REPORT,SECOND,REPORT] or _game._report_id != RUN or _game._report_item != "11":
		return false
	_reply("receipt",home,_result_for(false))
	return _game._report_id == RUN and _game._peer_report.is_empty() and not _receipt._peer.visible


func _refused_link() -> bool:
	if not _start_from_first():
		return false
	_reply("receipt",_pair_home(),_result_for(false))
	_game.reply = JSON.stringify({"ok":false,"error":"Итог недоступен"})
	_game._process(0)
	if _game.calls != [REPORT,REPORT,SECOND,REPORT] or _receipt._attempt.run_id != RUN:
		return false
	_reply("receipt",_pair_home(),_result_for(false))
	return not _receipt._peer.visible and _game._report_id == RUN and _game._report_item == "11"


func _foreign_campaign() -> bool:
	if not _start_from_first():
		return false
	var other := _pair_home()
	other.campaign_id = "18"
	_reply("receipt",other,_result_for(false))
	return _game._peer_report.is_empty() and _game.calls == [REPORT,REPORT,{"op":"home"}]


func _bag_entry() -> bool:
	_bag = true
	if not _visit():
		return false
	var button: Button = _receipt._peer
	if (button.text != "В сумке есть подходящая вещь · проверить" or button.icon == null
			or not button.tooltip_text.contains("Цель · Находка №10")
			or button.accessibility_description != button.tooltip_text):
		return false
	var blocked := _result_for(false)
	blocked.salvage_find = {"item_id":"11","metal":1}
	if not _receipt.peer_link(blocked).is_empty():
		return false
	# При закреплении вещи повторное чтение уже не даёт адреса.
	if not _start_from_first():
		return false
	blocked.erase("salvage_find")
	blocked.erase("bag_find")
	_reply("receipt",_pair_home(),blocked)
	if (_game.calls != [REPORT,REPORT] or button.visible or button.icon != null
			or not button.tooltip_text.is_empty() or not button.accessibility_description.is_empty()):
		return false
	if not _changed("find_id") or not _start_from_first():
		return false
	# Подмена основания при тех же трёх номерах требует нового выбора.
	_bag = false
	_reply("receipt",_pair_home(),_result_for(false))
	return (_game.calls == [REPORT,REPORT] and not button.visible and _game._report_id == RUN
		and _game._report_item == "11" and not _receipt._attempt.goal_met)


func _run() -> void:
	_game.add_child(preload("res://studio/home.gd").new())
	_game.get_child(0).name = "Home"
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
	_receipt.peer_requested.connect(_game._peer_from_report)
	_receipt.close_requested.connect(_game._leave)
	_game.snapshot = _pair_home()
	await process_frame
	if "bag_find" in OS.get_cmdline_user_args():
		var verified := _bag_entry()
		_game.queue_free()
		await process_frame
		await process_frame
		if verified:
			print("GL_BAG_ENTRY_OK")
		else:
			push_error("Проверьте номер вещи, основание ссылки и возврат к промаху")
		quit(0 if verified else 1)
		return
	var ok := _visit()
	if not ok:
		push_error("Esc должен вернуть исходную попытку без переноса чужой находки")
	elif not _gone():
		ok = false
		push_error("Без подтверждения свободной вещи второй итог открываться не должен")
	else:
		for field in ["attempt_id","find_id","revision"]:
			if not _changed(field):
				ok = false
				push_error("Изменение данных не должно подменять итог · " + field)
				break
	if ok and not _refused_link():
		ok = false
		push_error("При отказе должен остаться проверенный исходный итог")
	if ok and not _foreign_campaign():
		ok = false
		push_error("Такие же номера в другой кампании не разрешают переход")
	_game.queue_free()
	await process_frame
	await process_frame
	if ok:
		print("GL_PEER_ENTRY_OK")
	quit(0 if ok else 1)
