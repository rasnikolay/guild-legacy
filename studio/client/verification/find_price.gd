extends "res://verification/adjust_entry.gd"

const ITEM := "9007199254740995"
const WIRE := """{
	"run_id":"9007199254740993","attempt_id":"9007199254740993","won":true,
	"room":3,"steps":"100","seconds":"2","goal_selected":true,"goal_met":false,
	"has_find":true,"find_id":"9007199254740995",
	"focus":{"id":"watch","title":"Цель","effect":"Пример","ready":true,"selected":false,
		"available":false,"busy_reason":"","cost":{"gold":18,"metal":3},"have":{"gold":19,"metal":2},
		"missing":{"gold":0,"metal":1},"source":{"kind":"salvage","item_id":"4","metal":1,"text":"Другая вещь"}},
	"salvage_find":{"focus_id":"watch","item_id":"9007199254740995","metal":1,"remaining":{"gold":"1","metal":"0"}}
}"""

var _bag := preload("res://r02/bag/bag.gd").new()


func _inventory() -> Dictionary:
	var rows := []
	for id in ["4",ITEM]:
		rows.append({"id":id,"key":"row-"+id,"name":"Вещь","rank":"+0","quality":"Серый",
			"color":"#c6cfd3","slot":0,"new":false,"owner":"","reason":"","can_salvage":true,
			"pinned":false,"can_forge":true,"metal":1,"stat":"Атака +1","effect":"","comparison":[],"note":"","shape":"a"})
	return {"rows":rows,"metal":"2","revision":"33","message":"","code":"ready","offer":null}


func _check_price() -> bool:
	var home := _home("")
	for hero in home.heroes:
		hero.merge({"attack":"5","health":"30","busy_reason":""})
	home.merge({"gold":"19","campaign_id":"17","revision":"33"},true)
	home.reports = [{"id":RUN,"attempt_id":RUN,"won":true,"slots":SLOTS,"steps":"100","title":"Путь"}]
	var report: Dictionary = JSON.parse_string(WIRE)
	_game.snapshot = home
	_game._read_report(RUN)
	_reply("receipt",home,report)
	if not _receipt._metal.visible or _receipt.metal_goal.get("item_id") != ITEM:
		return false
	for field in ["goal_met","find_id","salvage_find"]:
		var other := report.duplicate(true)
		other[field] = {"goal_met":true,"find_id":"4","salvage_find":null}[field]
		if not _receipt.metal_candidate(other).is_empty():
			return false
	var started := {"runs":[{"id":RUN,"attempt_id":RUN}]}
	_map._intent = {"research":{"id":"watch","cost":report.focus.cost.duplicate()}}
	_game._remember_find(started,false)
	if not _game._issued_candidate(report,home).is_empty():
		return false
	_game._remember_find(started,true)
	var changed := report.duplicate(true)
	changed.focus.cost.gold += 1
	if not _game._issued_candidate(changed,home).is_empty():
		return false
	_receipt._metal.pressed.emit()
	_reply("receipt",home,report)
	var bag := _inventory()
	_reply("bag",home,bag)
	if _game.calls != [REPORT,REPORT,{"op":"bag"},{"op":"salvage_preview","ids":[ITEM]}]:
		return false
	var preview := bag.duplicate(true)
	preview.code = "preview"
	preview.offer = {"key":"one","ids":[ITEM],"count":1,"metal":1}
	_reply("bag",home,preview)
	if _bag._selected != ITEM or not _bag._back.has_focus():
		return false
	_bag._back.pressed.emit()
	_reply("bag",home,bag)
	_reply("home",home)
	_reply("receipt",home,report)
	if _game.calls.slice(4) != [{"op":"bag"},{"op":"home"},REPORT] or not _receipt._metal.has_focus():
		return false
	_receipt._metal.pressed.emit()
	home.revision = "34"
	_reply("receipt",home,report)
	return _game.calls.size() == 8 and _game.calls.back() == REPORT and not _receipt._metal.visible


func _run() -> void:
	var yard := preload("res://studio/home.gd").new()
	yard.name = "Home"
	_game.add_child(yard)
	_receipt.name = "Receipt"
	_map.name = "Map"
	_bag.name = "Bag"
	for node in [_receipt,_map,_bag]:
		_game.add_child(node)
	for id in ["Progress","Ambience","Outdoors"]:
		var stub := Stub.new()
		stub.name = id
		stub.hide()
		_game.add_child(stub)
	root.add_child(_game)
	_game._screens.bag = _bag
	_receipt.metal_requested.connect(_game._review_metal)
	_bag.requested.connect(_game._send)
	if _check_price():
		print("GL_FIND_PRICE_OK")
		quit(0)
	else:
		push_error("Проверка должна сохранить номер находки и отменить устаревший переход")
		quit(1)
