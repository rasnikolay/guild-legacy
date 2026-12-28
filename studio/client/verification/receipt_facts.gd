extends SceneTree

const Receipt := preload("res://r02/receipt/receipt.gd")


func _initialize() -> void:
	var facts := {"fatal":{"hero_id":"3", "actor_id":2, "tick":16, "threat":"flank", "phase":"opening"},
		"flank":{"contacts":1, "hp_loss":5, "blocked":2, "interrupted":0},
		"heavy":{"contacts":0, "hp_loss":0, "blocked":0, "interrupted":1}}
	var lines := Receipt._threats(facts)
	if lines.size() != 3 or not lines[0].contains("герой №3 · Обход · враг №2") or not lines[0].ends_with("шаг 16") or not lines[1].contains("потеря здоровья 5 · блок 2") or not lines[2].ends_with("сорвано атак врага 1"):
		push_error("Отчёт должен различать последний удар, потерю здоровья и сорванную атаку")
		quit(1)
		return
	if not Receipt._threats(null).is_empty():
		push_error("Старый итог не должен получать вымышленную причину")
		quit(1)
		return
	_overview.call_deferred()


func _overview() -> void:
	var page: Receipt = preload("res://r02/receipt/receipt.tscn").instantiate()
	root.add_child(page)
	var report := {"room":3, "ticks":100, "reason":"Итог зала", "advice":"", "hero_hp":14,
		"damage_taken":1, "interrupted":0, "blocked":0, "brace_blocked":0, "useful":{}, "mastery":{}}
	var members := []
	for id in ["2", "3"]:
		var member := report.duplicate(true)
		member.merge({"hero_id":id, "name":"А", "xp":1})
		members.append(member)
	report.moment = {"hero_id":"3", "tick":76, "action_id":5, "attack":"basic",
		"actor_id":101, "victim_id":1, "blocked":0, "damage":6, "hp":1, "shield_loss":0, "shield":0}
	var view := {"room":3, "seconds":"10 с", "steps":"240", "attempt_id":"81", "won":true,
		"gold":"+5 золота", "members":members, "battle":report, "review_hero":"2",
		"briefing":{"title":"Глава", "routes":[{"title":"А"}, {"title":"Б"}]}}
	page.present(view)
	await process_frame
	await process_frame
	var summary := page._overview
	if not summary._event.text.contains("шаг 76") or summary._reward.text != view.gold or summary._routes.text != "На карте · А   /   Б" or page._person != 0:
		_fail("Итог должен отделить событие и награду попытки от доступных сейчас путей")
		return
	page._details.pressed.emit()
	if page._scroll.scroll_vertical <= 0:
		_fail("Подробности должны открывать прежний отчёт")
		return
	page._details.pressed.emit()
	if page._scroll.scroll_vertical != 0:
		_fail("Возврат к итогу должен показывать событие")
		return
	summary.jump.pressed.emit()
	if page._person != 1 or not page._tabs[1].has_focus() or page._sent:
		_fail("Переход должен выбрать героя события по номеру даже при совпадении имён")
		return
	report.erase("moment")
	view.erase("briefing")
	view.won = false
	page.present(view)
	if summary.jump.visible or summary._chapter.visible or summary._reward.visible or summary._event.text != report.reason:
		_fail("Старый итог без события не должен наследовать героя, главу и награду")
		return
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
