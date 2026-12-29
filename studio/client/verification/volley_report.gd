extends SceneTree

const Volley := preload("res://r02/map/volley.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var panel := Volley.new()
	root.add_child(panel)
	var battle := {"room":1, "opening":{"room":1, "remaining":[
		{"id":1, "hp":6, "shield":0}, {"id":2, "hp":9, "shield":0}]},
		"volley_remaining":[{"id":2, "hp":0, "shield":0}, {"id":1, "hp":0, "shield":0}],
		"volley_hits":[{"tick":16, "actor_id":0, "action_id":5, "victim_id":1,
			"damage":20, "hp":0, "shield_loss":0, "shield":0},
			{"tick":16, "actor_id":0, "action_id":5, "victim_id":2,
			"damage":23, "hp":0, "shield_loss":0, "shield":0}]}
	panel.report(battle, [], "А")
	var plan := panel._columns[0].get_parsed_text()
	var fact := panel._columns[1].get_parsed_text()
	if (not plan.contains("№1    ·    здоровье 6") or not plan.contains("№2    ·    здоровье 9")
			or fact.count("·    здоровье 0    ·") != 2 or fact.find("№1") < 0 or fact.find("№1") >= fact.find("№2")):
		_fail("Остатки 6 и 9 должны сопоставляться с двумя нулями по номерам целей")
		return
	panel.leave()
	if panel.visible or not panel._columns[1].get_parsed_text().is_empty():
		_fail("При выходе панель должна отпускать предыдущий итог")
		return
	var other := battle.duplicate(true)
	other.volley_remaining[0].hp = 3
	panel.report(other, [], "Б")
	fact = panel._columns[1].get_parsed_text()
	if not fact.contains("№2    ·    здоровье 3") or not fact.contains("№1    ·    здоровье 0"):
		_fail("При повторе того же зала должны использоваться номера целей новой попытки")
		return
	other.volley_remaining[0].id = 1
	panel.report(other, [], "Б")
	if panel._columns[1].get_parsed_text().contains("№1    ·    здоровье 3"):
		_fail("Повторяющийся номер не должен подменять соседнюю цель")
		return
	var restored := battle.duplicate(true)
	restored.room = 3
	restored.opening = {"room":3, "remaining":[{"id":1, "hp":60, "shield":36}]}
	restored.volley_remaining = restored.opening.remaining.duplicate(true)
	restored.volley_hits = [{"tick":20, "actor_id":0, "action_id":6, "victim_id":1,
		"damage":16, "hp":60, "shield_loss":0, "shield":0}]
	panel.report(restored, [], "Б")
	fact = panel._columns[1].get_parsed_text()
	if not fact.contains("щит 36") or not fact.contains("щит −0 → 0") or fact.contains("№2"):
		_fail("После восстановления щит в конце шага должен отличаться от щита при попадании")
		return
	restored.erase("volley_remaining")
	panel.report(restored, [], "Б")
	fact = panel._columns[1].get_parsed_text()
	if not fact.contains("не записан") or fact.contains("щит 36") or not fact.contains("Шаг 20"):
		_fail("Старый итог должен сохранить попадания без подстановки остатка")
		return
	restored.opening.room = 2
	panel.report(restored, [], "Б")
	if panel._columns[0].get_parsed_text().contains("щит 36"):
		_fail("Прогноз другого зала не должен попадать в сравнение")
		return
	print("volley_report OK")
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
