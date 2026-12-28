extends "res://verification/field_ranks.gd"

const Decisions := preload("res://r02/receipt/decisions.gd")


# Модель JSON. Из arena/pair_tests.rs взяты автор 0, шаг 76 и 30 шагов
# сокращения. Разные автор и адресат замаха — как в arena/decision_tests.rs.
func _check_tempo() -> String:
	var heavy := _start(1, 60, "heavy")
	heavy.victim_id = 101
	var start := _frame(76, 2, [], [heavy])
	start.heroes[0].merge({"pair":"tempo","pair_spent":false})
	start.heroes.append({"actor_id":101,"hero_id":"2","slot":2,"selected":1,
		"hp":18,"max_hp":18,"equipment":{}})
	var cancel := _cancel(heavy, 76)
	cancel.merge({"by_actor_id":0,"by_action_id":12,"pair_ticks":30})
	var hit := {"kind":"contact","attack":"brace_hit","tick":76,"start_tick":60,"contact_tick":76,
		"actor_id":0,"victim_id":1,"action_id":12,"damage":4,"hp":14}
	var packet := start.duplicate(true)
	packet.tick = 80
	packet.run.tick = 80
	packet.windups = []
	packet.targets[0].hp = 14
	packet.events = [cancel, hit]
	packet.heroes[0].merge({"pair_spent":true,"pair_ticks":30,"interrupted":1},true)
	packet = JSON.parse_string(JSON.stringify(packet))
	_field.start(2, start, {})
	_field.present(packet)
	_field.present(packet)
	if _field._contacts.get_child_count() != 1:
		return "Повтор пакета должен сохранить один контакт"
	var contact = _field._contacts.get_child(0)
	if contact.pair_ticks != 30 or contact.pair_emblem != _field._members[0].emblem:
		return "Кольцо должно принадлежать автору срыва"

	var report: Dictionary = JSON.parse_string(JSON.stringify({"run_id":"8","attempt_id":"81",
		"slots":["1","","2","",""],"room":2,"battle":{"room":2,"ticks":193},
		"members":[{"hero_id":"1","name":"А","room":2,"interrupted":1,"pair":"tempo",
			"pair_spent":true,"pair_ticks":30,"pair_blocked":0,"facts":{"heavy_stagger":{
			"tick":76,"contact_tick":88,"action_id":11,"by_action_id":12,"by_attack":"brace_hit","victim_id":"2"}}},
			{"hero_id":"2","name":"А","room":2,"threat_report":{"heavy":{"interrupted":1}}}]}))
	var owner: Dictionary = report.members[0]
	var line := Decisions.pair_effect(report, owner)
	if (not line.contains("№1 · зал 2 · связка «Темп» · шаг 76") or line.count("на 30 шагов") != 1
			or not Decisions.pair_effect(report, report.members[1]).is_empty()):
		return "Сокращение отката должно относиться к шагу автора, даже при совпадении имён"
	owner.facts.heavy_stagger.victim_id = "1"
	line = Decisions.pair_effect(report, owner)
	if line.contains("шаг 76") or not line.contains("на 30 шагов"):
		return "Без подтверждённой цели остаётся только итог зала"
	owner.attempt_id = "82"
	if not Decisions.pair_effect(report, owner).is_empty():
		return "Соседняя попытка не подтверждает эффект"

	for key in ["pair_ticks","by_actor_id","by_action_id"]:
		var other := packet.duplicate(true)
		other.events[0][key] = 31 if key == "pair_ticks" else 101
		_field.start(2, start, {})
		_field.present(other)
		if _field._contacts.get_child_count() != 1 or _field._contacts.get_child(0).pair_emblem != -1:
			return "При подмене сохраняется контакт без кольца · " + key
	return ""


func _run() -> void:
	_field = preload("res://r02/field/field.tscn").instantiate()
	root.add_child(_field)
	var failure := _check_tempo()
	if failure.is_empty():
		print("GL_TEMPO_CONTACT_OK")
	else:
		push_error(failure)
	quit(0 if failure.is_empty() else 1)
