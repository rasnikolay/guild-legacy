extends SceneTree

const Receipt := preload("res://r02/receipt/receipt.gd")
const Recipient := preload("res://r02/insignia/recipient.gd")
const Screen := preload("res://r02/receipt/receipt.tscn")


func _initialize() -> void:
	_check.call_deferred()


func _rows(page: Receipt) -> Array[Recipient]:
	var rows: Array[Recipient] = []
	for child in page.get_node("%Battle").get_children():
		if child is Recipient:
			rows.append(child)
	return rows


func _check() -> void:
	var page: Receipt = Screen.instantiate()
	root.add_child(page)
	var report := {"room":3, "ticks":100, "reason":"", "advice":"", "hero_hp":14,
		"damage_taken":1, "interrupted":1, "blocked":4, "brace_blocked":2, "useful":{}, "mastery":{}}
	var members := []
	for id in ["2", "3", "1"]:
		var member := report.duplicate(true)
		member.merge({"hero_id":id, "name":"А", "xp":1})
		members.append(member)
	var facts := {"secondary":"brace_hit", "hp_dealt":4, "shield_removed":0, "shield_left":0,
		"simultaneous_loss":0, "shielded_followups":0,
		"best_guard":{"tick":98, "action_id":19, "by_action_id":17, "by_attack":"brace_hit",
			"victim_id":"1", "absorbed":2, "blocked":4, "hp_loss":1},
		"heavy_stagger":{"tick":95, "action_id":16, "by_action_id":17, "by_attack":"brace_hit",
			"victim_id":"2", "contact_tick":104}}
	members[1].facts = facts
	page._attempt = {"members":members, "battle":report, "won":true, "attempt_id":"81"}
	page._adjust.hide()
	page.show()
	page._pick_person(1)
	var rows := _rows(page)
	if rows.size() != 2 or rows[0].hero_id != "1" or rows[1].hero_id != "2":
		_fail("Два контакта должны различать адресатов даже при одинаковых именах")
		return
	rows[1].button.pressed.emit()
	if page._person != 0 or not page._tabs[0].has_focus() or page._adjust.visible or not _rows(page).is_empty():
		_fail("Просмотр должен сменить вкладку без открытия недоступного изменения строя")
		return
	page._adjust.show()
	page._pick_person(1)
	var requests := []
	page.adjust_requested.connect(func(hero, attempt): requests.append([hero, attempt]))
	_rows(page)[0].button.pressed.emit()
	if page._person != 2 or not requests.is_empty():
		_fail("Выбор получателя должен только открыть его итог")
		return
	page._adjust.pressed.emit()
	if requests != [["1", "81"]]:
		_fail("Изменение строя должно сохранить героя и попытку")
		return
	page._sent = false
	facts.heavy_stagger.erase("victim_id")
	facts.best_guard.victim_id = "9"
	page._pick_person(1)
	if not _rows(page).is_empty():
		_fail("Без подтверждённого адресата перехода быть не должно")
		return
	print("recipient OK")
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
