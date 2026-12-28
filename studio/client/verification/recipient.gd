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
	if "cover" in OS.get_cmdline_user_args():
		_cover(page, report, members)
		return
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


func _cover(page: Receipt, report: Dictionary, members: Array) -> void:
	var author: Dictionary = members[1]
	var hit := {"tick":84.0, "action_id":19.0, "by_action_id":17.0, "by_attack":"cover",
		"victim_id":"1", "absorbed":2.0, "blocked":3.0, "hp_loss":1.0}
	author.facts = {"secondary":"cover", "hp_dealt":4, "shield_removed":0, "shield_left":0,
		"simultaneous_loss":0, "shielded_followups":0, "best_guard":hit}
	author.useful.cover = 1.0
	author.mastery.cover = 1.0
	page._attempt = {"members":members, "battle":report, "won":true, "attempt_id":"81"}
	page.show()
	page._pick_person(1)
	var summary: Label = page.get_node("%Battle").get_node("Summary")
	var rows := _rows(page)
	if (rows.size() != 1 or rows[0].hero_id != "1"
			or summary.text.count("мастерство +1") != 1 or summary.text.contains("Шаг 84")):
		_fail("Прикрытие должно вести к одному союзнику и учитывать применение один раз")
		return
	rows[0].button.pressed.emit()
	rows = _rows(page)
	if (page._person != 2 or not page._tabs[2].has_focus() or rows.size() != 1
			or rows[0].hero_id != "3" or summary.text.contains("мастерство +1")):
		_fail("Получатель должен видеть вклад автора в этот удар без второго зачёта")
		return
	var line: Label = rows[0].get_child(1)
	if not line.text.contains("шаг 84 · Прикрытие от А №3 · поглощено 2 из 3"):
		_fail("Нужно показать поглощение этого удара, а не блок за зал")
		return
	rows[0].button.pressed.emit()
	if page._person != 1 or not page._tabs[1].has_focus():
		_fail("Обратная ссылка должна вернуть фокус к автору прикрытия")
		return
	var earlier := members.duplicate(true)
	for i in members.size():
		members[i].actor_id = [0,101,102][i]
		earlier[i].actor_id = members[i].actor_id
		earlier[i].room = 2.0
	author.facts.erase("best_guard")
	author.facts.cover_ids = [102]
	page._attempt.merge({"room":3,"run_id":"8","cycle":1,"last_room":{
		"run_id":"8","attempt_id":"81","cycle":1,"battle":{"room":2.0,"ticks":100.0},"members":earlier}})
	page._pick_person(2)
	rows = _rows(page)
	if rows.size() != 1 or rows[0].hero_id != "3" or not rows[0].get_child(1).text.begins_with("Зал 2 · шаг 84"):
		_fail("Подтверждённый контакт предыдущего зала должен остаться в своём зале")
		return
	page._attempt.last_room.attempt_id = "80"
	page._pick_person(2)
	if not _rows(page).is_empty():
		_fail("Одного списка адресатов и счётчика недостаточно для подтверждения удара")
		return
	author.facts.best_guard = hit
	hit.absorbed = 0.0
	page._pick_person(1)
	if not _rows(page).is_empty():
		_fail("Общий блок не должен подменять поглощение от Прикрытия")
		return
	print("GL_RECEIVED_COVER_OK")
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
