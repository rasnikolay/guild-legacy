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
	if "shared_brace" in OS.get_cmdline_user_args():
		_shared_brace(page, report, members)
		return
	if "cover_return" in OS.get_cmdline_user_args():
		_cover_return(page, report, members)
		return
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


# Фрагмент best_guard из проверки cover_contact в observation.rs.
# Две похожие записи одного состава, без запуска боя.
static func cover_record() -> Dictionary:
	return JSON.parse_string("""{
		"run_id":"8","attempt_id":"81","cycle":2,"battle":{"room":2,"ticks":100},
		"members":[
			{"hero_id":"2","name":"А","actor_id":0,"room":2,"useful":{"cover":1},"mastery":{"cover":1},
			 "facts":{"secondary":"cover","best_guard":{"tick":84,"action_id":3,"by_action_id":2,
			 "by_attack":"cover","victim_id":"1","absorbed":2,"blocked":2,"hp_loss":4}}},
			{"hero_id":"1","name":"А","actor_id":101,"room":2,"blocked":2,"damage_taken":4}
		]}""")


func _cover_return(page: Receipt, report: Dictionary, members: Array) -> void:
	var record := cover_record()
	members.remove_at(1)
	for i in members.size():
		members[i].actor_id = record.members[i].actor_id
	var first := record.duplicate(true)
	first.battle.room = 1
	for member in first.members:
		member.room = 1
	page._attempt = {"id":"8","run_id":"8","assignment_id":"8","attempt_id":"81","cycle":2,"room":3,
		"won":true,"members":members,"battle":report,"last_room":record,"action_room":first,
		"watched_room":record.duplicate(true)}
	page.show()
	page._tabs[1].pressed.emit()
	var rows := _rows(page)
	if (rows.size() != 2 or rows[0].hero_id != "2" or not rows[0].get_child(1).text.begins_with("Зал 2 · шаг 84")
			or not rows[1].get_child(1).text.begins_with("Зал 1 · шаг 84")):
		_fail("Один контакт из двух источников должен появиться один раз рядом с похожим из другого зала")
		return
	for index in [0,1,0]:
		rows[0].button.pressed.emit()
		rows = _rows(page)
		if (page._person != index or rows.size() != 2 or not rows[0].button.has_focus()
				or not rows[0].get_child(1).text.begins_with("Зал 2 · шаг 84")):
			_fail("Фокус должен возвращаться к контакту второго зала между тёзками")
			return
	page._attempt.erase("watched_room")
	for field in ["attempt_id","run_id","hero_id","facts"]:
		var other := record.duplicate(true)
		match field:
			"hero_id":
				other.members[0].hero_id = "3"
			"facts":
				other.members[0].erase("facts")
			_:
				other[field] = "99"
		page._attempt.last_room = other
		rows[0].button.pressed.emit()
		if page._person != 0:
			_fail("Устаревшая ссылка не должна открыть соседний зал при изменении " + field)
			return
	page._tabs[1].pressed.emit()
	rows = _rows(page)
	if rows.size() != 1 or not rows[0].get_child(1).text.begins_with("Зал 1 · шаг 84"):
		_fail("После исчезновения записи должна остаться только подтверждённая помощь в первом зале")
		return
	print("GL_COVER_RETURN_OK")
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)


# Модель по arena/decision_tests.rs, 8/0, зал 1. Вклад 2 из 2, потеря 4,
# одно полезное применение. Номера действий и шаг условные.
func _shared_brace(page: Receipt, report: Dictionary, members: Array) -> void:
	var record: Dictionary = JSON.parse_string("""{
		"run_id":"8","attempt_id":"81","cycle":1,"battle":{"room":1,"ticks":133},
		"members":[
			{"hero_id":"1","name":"А","actor_id":0,"room":1,"useful":{"brace_hit":1},
			 "facts":{"secondary":"brace_hit","best_guard":{"tick":132,"action_id":19,"by_action_id":12,
			 "by_attack":"brace_hit","victim_id":"2","absorbed":2,"blocked":2,"hp_loss":4}}},
			{"hero_id":"2","name":"А","actor_id":101,"room":1,"blocked":2,"brace_blocked":2,"damage_taken":10}
		]}""")
	members.resize(2)
	for i in members.size():
		members[i].hero_id = record.members[i].hero_id
		members[i].actor_id = record.members[i].actor_id
	page._attempt = {"run_id":"8","attempt_id":"81","cycle":1,"room":3,"won":true,
		"members":members,"slots":["1","","2","",""],"battle":report,"action_room":record}
	page.show()
	page._pick_person(1)
	var rows := _rows(page)
	if (rows.size() != 1 or rows[0].hero_id != "1"
			or not rows[0].get_child(1).text.contains("Защитный удар от А №1 · поглощено 2 из 2")):
		_fail("Получатель должен видеть вклад союзника в один блок")
		return
	rows[0].button.pressed.emit()
	rows = _rows(page)
	if (page._person != 0 or rows.size() != 1 or not rows[0].button.has_focus()
			or not rows[0].get_child(1).text.contains("А №1 → А №2. Блок 2, из него 2 от приёма. Потеря здоровья 4.")):
		_fail("Возврат к автору должен сохранить потерю этого контакта")
		return
	var current: Dictionary = record.members[0].facts.best_guard
	current.by_action_id = 13
	rows[0].button.pressed.emit()
	if page._person != 0:
		_fail("Ссылка на другое действие не должна переключать героя")
		return
	current.by_action_id = 12
	for field in ["self","absent","personal","expired","missing"]:
		var other := record.duplicate(true)
		match field:
			"self": other.members[0].facts.best_guard.victim_id = "1"
			"absent": other.members[0].useful.brace_hit = 0
			"personal": other.members[1].brace_blocked = 0
			"expired": other.attempt_id = "82"
			"missing": other.members[0].erase("facts")
		page._attempt.action_room = other
		page._pick_person(1)
		if not _rows(page).is_empty():
			_fail("Передача требует подтверждения · " + field)
			return
	print("GL_SHARED_BRACE_OK")
	quit(0)
