extends "res://verification/field_ranks.gd"

const Decisions := preload("res://r02/receipt/decisions.gd")


# Модель, не запись боя. Расход после обычного блока из arena/pair_tests.rs
# и два источника помощи из receipt_facts.gd. Вход через JSON, как у клиента.
func _check_guard() -> bool:
	var start := _frame(84, 3, [], [])
	start.heroes[0].hero_id = "3"
	start.heroes.append({"actor_id":101,"hero_id":"2","slot":2,"selected":1,
		"hp":18,"max_hp":18,"equipment":{},"pair":"guard","pair_spent":false})
	var packet := start.duplicate(true)
	packet.tick = 88
	packet.run.tick = 88
	packet.heroes[1].merge({"blocked":5,"brace_blocked":2,"pair_spent":true,"pair_blocked":1},true)
	packet.events = [{"kind":"contact","attack":"counter","actor_id":3,"victim_id":101,
		"action_id":9,"tick":84,"start_tick":64,"contact_tick":84,"threat":"flank",
		"raw_damage":5,"damage":0,"hp":18,"blocked":5,"brace_blocked":2,"brace_action_id":5,
		"cover_actor_id":0,"cover_action_id":4,"cover_blocked":2,"pair_blocked":1}]
	packet = JSON.parse_string(JSON.stringify(packet))
	_field.start(2, start, {})
	for key in ["attempt_id","room"]:
		var other := packet.duplicate(true)
		if key == "attempt_id":
			other.run.attempt_id = "82"
		else:
			other.run.room = 3
			other.room = 3
		_field.present(other)
		if _field._contacts.get_child_count() != 0:
			return false
	_field.present(packet)
	if _field._contacts.get_child_count() != 1:
		return false
	var hit = _field._contacts.get_child(0)
	if (hit.pair_blocked != 1 or hit.pair_emblem != _field._members[101].emblem
			or hit.school == null or hit.school._cover != 2 or not hit._absorbed):
		return false

	var report: Dictionary = JSON.parse_string(JSON.stringify({"run_id":"8","attempt_id":"81",
		"slots":["3","","2","",""],"room":2,"battle":{"room":2,"ticks":100},
		"members":[{"hero_id":"3","room":2,"name":"А","useful":{"cover":1},
			"facts":{"secondary":"cover","best_guard":{"by_attack":"cover","tick":84,
			"action_id":9,"by_action_id":4,"victim_id":"2","absorbed":2,"blocked":5,"hp_loss":0}}},
			{"hero_id":"2","room":2,"name":"А","damage_taken":0,"blocked":5,"brace_blocked":2,
			"threat_report":{"flank":{"contacts":1,"blocked":5}},"pair":"guard",
			"pair_spent":true,"pair_blocked":1,"pair_ticks":0}]}))
	var owner: Dictionary = report.members[1]
	var links: Array[Dictionary] = []
	Decisions.cover_links("2", report.members, 100, links)
	var line := Decisions.pair_effect(report, owner)
	if (not line.contains("№2 · зал 2") or not line.contains("поглощено %d из 5" % hit.pair_blocked)
			or links.size() != 1 or links[0].author_id != "3" or not links[0].text.contains("2 из 5")
			or not Decisions.pair_effect(report, report.members[0]).is_empty()):
		return false
	for key in ["room","pair_blocked","attempt_id"]:
		var bad := owner.duplicate(true)
		if key == "attempt_id":
			bad.attempt_id = "82"
		else:
			bad[key] = 3 if key == "room" else 2
		report.members[1] = bad
		if not Decisions.pair_effect(report, bad).is_empty():
			return false

	for key in ["victim_id","pair_blocked"]:
		var wrong := packet.duplicate(true)
		wrong.events[0][key] = 0 if key == "victim_id" else 2
		if key == "pair_blocked":
			wrong.heroes[1].pair_blocked = 2
		_field.start(2, start, {})
		_field.present(wrong)
		if _field._contacts.get_child_count() != 1 or _field._contacts.get_child(0).pair_emblem != -1:
			return false
	return true


func _run() -> void:
	_field = preload("res://r02/field/field.tscn").instantiate()
	root.add_child(_field)
	if not _check_guard():
		push_error("Поле и личный итог должны отделять вклад связки от помощи союзника")
		quit(1)
		return
	print("GL_GUARD_CONTACT_OK")
	quit(0)
