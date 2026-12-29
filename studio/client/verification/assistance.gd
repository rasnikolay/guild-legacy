extends SceneTree

const Decisions := preload("res://r02/receipt/decisions.gd")
const Assistance := preload("res://r02/receipt/assistance.gd")


# Факты из guarded(triple) в session/atlas/catalogue_tests.rs.
# Модель открытого урока, тёзки и номера назначения заданы для проверки.
func _report() -> Dictionary:
	return JSON.parse_string("""{
		"id":"8","assignment_id":"8","run_id":"8","attempt_id":"8","won":true,
		"slots":["1","2","3","",""],"room":3,"battle":{"room":3,"ticks":100},
		"briefing":{"stage":"complete","lesson":{"training":true,"watch":true,"infirmary":true}},
		"receipt_home":{"campaign_id":"17","reports":[{"id":"8","assignment_id":"8","attempt_id":"8",
			"room":3,"slots":["1","2","3","",""],"cycles":"1","won":true}]},
		"members":[
			{"hero_id":"1","name":"Ира","room":3,"blocked":4,"brace_blocked":2,
			 "facts":{"best_heal":{"tick":88,"action_id":13,"primary":{"hero_id":"1","restored":3},
			 "extra":{"hero_id":"2","restored":2}}}},
			{"hero_id":"2","name":"Ира","room":3,"useful":{"cover":0},
			 "facts":{"secondary":"cover","best_guard":{"tick":98,"action_id":19,"by_action_id":16,
			 "by_attack":"cover","victim_id":"1","absorbed":2,"blocked":4,"hp_loss":1}}},
			{"hero_id":"3","name":"Ян","room":3,
			 "facts":{"secondary":"brace_hit","best_guard":{"tick":98,"action_id":19,"by_action_id":17,
			 "by_attack":"brace_hit","victim_id":"1","absorbed":2,"blocked":4,"hp_loss":1}}}
		]}""")


func _directions() -> bool:
	var view := _report()
	var before := view.duplicate(true)
	var both := Assistance.note(view)
	if (both != {"kind":"mutual","from_id":"2","to_id":"1","from_name":"Ира","to_name":"Ира",
			"text":"У этой стрелки два острия. Они помогли друг другу"}
			or Assistance.note(view) != both or view != before):
		return false
	var heal: Dictionary = view.members[0].facts.best_heal
	heal.extra.hero_id = "3"
	if Assistance.note(view).get("kind") != "cover":
		return false
	# Два разных получателя. Встречная помощь имеет приоритет над первой целью.
	heal.primary.hero_id = "3"
	heal.extra.hero_id = "2"
	if Assistance.note(view) != both:
		return false
	view.members[1].facts.best_guard.absorbed = 0
	var single := Assistance.note(view)
	if single.get("kind") != "heal" or single.from_id != "1" or single.to_id != "3":
		return false
	heal.primary.hero_id = "1"
	heal.extra.restored = 0
	if not Assistance.note(view).is_empty():
		return false
	heal.erase("extra")
	view.last_room = before
	return Assistance.note(view).is_empty()


func _scope() -> String:
	var series := _report()
	series.won = false
	series.attempt_id = "81"
	series.income = {"cycles":"2"}
	series.receipt_home.reports[0].merge({"attempt_id":"81","won":false,"cycles":"2"}, true)
	if Assistance.note(series).get("kind") != "mutual":
		return "отступление"
	for key in ["stage","watch","cycle","campaign","id","assignment","attempt","room","slots","duplicate","member","empty"]:
		var view := series.duplicate(true)
		var row: Dictionary = view.receipt_home.reports[0]
		match key:
			"stage": view.briefing.stage = "start"
			"watch": view.briefing.lesson.watch = false
			"cycle": view.cycle = 1
			"campaign": view.campaign_id = "18"
			"id": row.id = "9"
			"assignment": row.assignment_id = "9"
			"attempt": row.attempt_id = "82"
			"room": view.members[0].room = 2
			"slots": row.slots.reverse()
			"duplicate": view.receipt_home.reports.append(row)
			"member": view.members[1].hero_id = "1"
			"empty": view.members[1].name = ""
		if not Assistance.note(view).is_empty():
			return key
	return ""


func _credit() -> bool:
	var view := _report()
	# Остальные условия перехода выполнены. Меняем только личный счётчик.
	view.members[0].damage_taken = 1
	var links: Array[Dictionary] = []
	Decisions.cover_links("1", view.members, 100, links)
	var note := Assistance.note(view)
	if note.get("kind") != "mutual" or not links.is_empty() or view.members[1].useful.cover != 0:
		return false
	view.members[1].useful.cover = 1
	Decisions.cover_links("1", view.members, 100, links)
	return links.size() == 1 and links[0].author_id == "2" and Assistance.note(view) == note


func _initialize() -> void:
	if not _credit():
		push_error("Подпись о встречной помощи не должна давать личный зачёт")
		quit(1)
		return
	if not _directions():
		push_error("Направления помощи должны принадлежать одной паре без повторного зачёта")
		quit(1)
		return
	var failure := _scope()
	if not failure.is_empty():
		push_error("Проверьте основание подписи · " + failure)
		quit(1)
		return
	print("GL_ASSISTANCE_OK")
	quit(0)
