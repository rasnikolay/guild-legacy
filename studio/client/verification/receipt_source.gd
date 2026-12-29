extends "res://verification/founder_entry.gd"

const Reports := preload("res://studio/reports.gd")
var receipt = preload("res://r02/receipt/receipt.tscn").instantiate()


func _current() -> Dictionary:
	return {"id":"7","assignment_id":"7","attempt_id":"10","cycle":2,"title":"А",
		"room":1,"route_id":0,"speed":2,"difficulty":0,"paused":false,"away":true,"repeat":true,
		"slots":["4","","","",""],"goal_selected":false,"away_seconds":"0",
		"last_away_seconds":"0","last_away_units":"0","stop_reason":"",
		"income":{"cycles":"1","wins":"1","losses":"0","gold":"6","metal":"0","auto_metal":"0",
			"loot":"1","salvaged":"0","kept":"1","targets":"0","recent_ids":[],
			"members":[{"hero_id":"4","name":"А","xp":"1","mastery":null}]}}


func _open(index: int, interval: bool, archive: bool) -> bool:
	var home := _yard()
	home.campaign_id = "1"
	home.revision = str(index)
	home.away_pending = interval
	home.reports = []
	var row := _current()
	home.runs = [row]
	var reports = menu.get_node("Home").reports
	if interval:
		var before := Reports.before_break(home)
		home.away_pending = false
		row.last_away_units = "240"
		row.away_seconds = "1"
		reports.finish_break(before, home)
	if archive:
		row.merge({"won":false,"run_id":row.id,"steps":"100","has_find":false,"battle":null,"members":[]})
		home.runs = []
		home.reports = [row]
	var original := row.duplicate(true)
	menu.snapshot = home
	if archive:
		menu._from_reports = true
		menu._show_page("receipt", {"home":home,"view":row})
	else:
		menu._read_report(row.id)
	var shown: Dictionary = receipt._attempt
	# Сначала проверяем отсутствие ссылки. Сравнение циклических словарей не нужно.
	if row.has("receipt_home"):
		row.erase("receipt_home")
		return false
	if (row != original or is_same(shown,row) or not is_same(shown.get("receipt_home"),home)
			or not is_same(shown.income, row.income) or shown.get("can_adjust") != false
			or shown.get("manual_report") != archive or shown.has("break_text") != interval):
		return false
	menu._leave()
	if menu.calls.is_empty() or menu.calls.back().op != "home":
		return false
	_reply("home",_yard(),{})
	return menu.page == "home" and not is_same(home,menu.snapshot) and row == original


func _run() -> void:
	_mount()
	menu.add_child(form)
	form.hide()
	receipt.name = "Receipt"
	menu.add_child(receipt)
	menu._screens.receipt = receipt
	await process_frame
	for i in 6:
		_check(_open(i, i % 3 == 1, i % 3 == 2), "Открытие итога должно оставлять исходную строку без полей экрана")
		if failed:
			break
	await process_frame
	menu.free()
	await process_frame
	if not failed:
		print("GL_RECEIPT_SOURCE_OK")
	quit(1 if failed else 0)
