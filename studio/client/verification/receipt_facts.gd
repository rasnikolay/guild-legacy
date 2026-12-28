extends SceneTree

const Episodes := preload("res://r02/receipt/episodes.gd")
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
	if not summary._personal.text.contains("№3 А") or not summary._personal.text.ends_with("14"):
		_fail("Личный итог должен показывать здоровье в конце зала отдельно от остатка на контакте")
		return
	if not summary._event.text.contains("урон 6") or summary._event.text.contains("шаг") or summary._reward.text != view.gold or summary._routes.text != "На карте · А   /   Б" or page._person != 0:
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
	if page._person != 1 or not page._tabs[1].has_focus() or page._sent or not page.get_node("%Battle/Moment/Heading").text.contains("шаг 76"):
		_fail("Переход должен выбрать героя события по номеру даже при совпадении имён")
		return
	if not _action_facts(page, view.duplicate(true)):
		return
	if not _find_recipient(page, view.duplicate(true)):
		return
	report.erase("moment")
	view.erase("briefing")
	view.won = false
	page.present(view)
	if summary.jump.visible or summary._chapter.visible or summary._reward.visible or summary._event.text != report.reason:
		_fail("Старый итог без события не должен наследовать героя, главу и награду")
		return
	_training(page)


func _find_recipient(page: Receipt, view: Dictionary) -> bool:
	view.merge({"run_id":"8", "find_id":"9", "has_find":true, "title":"Клинок",
		"find_retry_enabled":true, "slots":["2","3","","",""], "route_id":2, "difficulty":0,
		"receipt_home":{"hero_id":"2","hero_name":"А"}})
	page.present(view, "", "2")
	page._overview.jump.pressed.emit()
	if (page._person != 1 or not page._gear.visible or page._gear.text != "Сравнить · №2 А"
			or not page._gear.tooltip_text.contains("№9") or page.find_origin.get("hero_id") != "2"
			or page.find_origin.get("item_id") != "9"):
		_fail("Личный итог тёзки не должен менять адресата сравнения и номер находки")
		return false
	return true


func _action_facts(page: Receipt, view: Dictionary) -> bool:
	view.merge({"run_id":"8", "id":"8", "cycle":2})
	view.members[0].actor_id = 0
	var hero: Dictionary = view.members[1]
	hero.actor_id = 101.0
	var hits := []
	for victim in [1, 2]:
		hits.append({"actor_id":101, "victim_id":victim, "action_id":5, "tick":76,
			"damage":5, "hp":8, "shield_loss":0, "shield":0})
	var pair := {"room":2, "hero_id":"3", "attempt_id":"81", "hits":hits}
	var prior := {"hero_id":"3", "name":"А", "actor_id":101, "room":2,
		"useful":{"sweep":1}, "mastery":{"sweep":1}}
	view.last_room = {"run_id":"8", "attempt_id":"81", "cycle":2, "members":[
		{"hero_id":"2", "name":"А", "actor_id":0, "room":2}, prior],
		"battle":{"room":2, "ticks":77, "volley_hits":[{}], "sweep_pair":pair}}
	page.present(view)
	var line := "Зал 2 · 2 цели за Размах · мастерство за зал +1"
	var summary: Label = page.get_node("%Battle/Summary")
	if page._person != 0 or summary.text.contains(line) or not page._overview._personal.text.ends_with(line):
		_fail("Личный факт должен принадлежать автору, даже когда выбран его тёзка")
		return false
	page._overview.jump.pressed.emit()
	if page._person != 1 or summary.text.count(line) != 1 or page._sent:
		_fail("Два попадания одного действия должны дать одну строку с одним зачётом")
		return false
	var wrong := {"run_id":"9", "attempt_id":"9", "cycle":1}
	for field in wrong:
		var other := view.duplicate(true)
		other.last_room[field] = wrong[field]
		if not Episodes.personal(other, hero).is_empty():
			_fail("Чужая запись не должна давать личный факт при расхождении " + field)
			return false
	for field in ["hero_id", "actor_id", "room", "mastery"]:
		var missing := view.duplicate(true)
		missing.members[1].mastery.sweep = 2
		missing.last_room.members[1].erase(field)
		if not Episodes.personal(missing, missing.members[1]).is_empty():
			_fail("Нельзя подставлять данные финала вместо личного " + field + " прошлого зала")
			return false
	hits[1].action_id = 6
	if not Episodes.personal(view, hero).is_empty():
		_fail("Разные действия не должны объединяться в один Размах")
		return false
	view.erase("last_room")
	hero.blocked = 2
	hero.useful.brace_hit = 1
	hero.mastery.brace_hit = 1
	hero.erase("brace_blocked")
	if not Episodes.personal(view, hero).is_empty():
		_fail("Общий блок не должен доказывать поглощение от приёма")
		return false
	hero.brace_blocked = 2
	if Episodes.personal(view, hero) != "Зал 3 · защита поглотила 2 урона по герою":
		_fail("Поглощение должно показываться у получателя без второго зачёта")
		return false
	return true


func _training(page: Receipt) -> void:
	var view := {"room":3, "steps":"240", "seconds":"10 с", "won":true, "attempt_id":"81",
		"receipt_home":{"hero_id":"2","heroes":[{"id":"2","busy_reason":""}]},
		"suggested":{"id":"training","title":"Тренировка","effect":"Пример","available":true,
			"ready":true,"funded":true,"busy_reason":"","missing":{"gold":0,"metal":0},
			"have":{"gold":5,"metal":2},"cost":{"gold":5,"metal":2}}}
	var requests := []
	page.progress_requested.connect(func(): requests.append(page.research_id))
	page.present(view, "", "2")
	if not page._training.has_focus() or not requests.is_empty():
		_fail("Доступная тренировка должна ждать выбора игрока")
		return
	page._training.pressed.emit()
	if requests != ["training"]:
		_fail("Кнопка должна открывать проверку стоимости")
		return
	view.receipt_home.heroes[0].busy_reason = "Занят"
	page.present(view, "", "2")
	if page._training.visible:
		_fail("Занятому герою нельзя предлагать тренировку")
		return
	view.receipt_home.heroes[0].busy_reason = ""
	page.present(view, "Личная цель", "2")
	if page._training.visible:
		_fail("Подсказка тренировки не должна вытеснять личную цель")
		return
	_roads(page)


func _roads(page: Receipt) -> void:
	var visits: Array[Vector2i] = []
	var retries := []
	page.chapter_requested.connect(func(pair: Vector2i): visits.append(pair))
	page.retry_requested.connect(func(): retries.append(true))
	var first := {"title":"А", "route_id":2.0, "difficulty":0.0}
	var second := {"title":"Б", "route_id":7.0, "difficulty":0.0}
	var view := {"room":3, "steps":"240", "seconds":"10 с", "won":true,
		"attempt_id":"81", "run_id":"8", "route_id":1, "difficulty":0,
		"briefing":{"stage":"promises", "title":"Глава", "routes":[first, second]}}
	page.present(view)
	var summary := page._overview
	var pair := Vector2i(7, 0)
	if summary.links.size() != 2 or not summary.links.values().has(pair):
		_fail("Из итога должны быть доступны обе дороги текущей главы")
		return
	var button: Button = summary.links.find_key(pair)
	button.pressed.emit()
	button.pressed.emit()
	if visits != [pair] or not retries.is_empty() or view.route_id != 1:
		_fail("Переход должен один раз открыть выбранную дорогу и сохранить исходный маршрут")
		return
	view.briefing = {"stage":"eyes", "title":"Глава", "routes":[second]}
	page.present(view)
	page.resume_chapter(pair)
	if summary.links.size() != 1 or summary.links.get(root.gui_get_focus_owner()) != pair:
		_fail("После возврата фокус должен следовать за дорогой при смене её позиции")
		return
	view.briefing = {"stage":"complete", "title":"Глава", "routes":[]}
	page.present(view)
	page.resume_chapter(pair)
	button.pressed.emit()
	if not summary.links.is_empty() or not page._primary.has_focus() or visits != [pair]:
		_fail("Исчезнувшая дорога не должна повторно открываться из архива")
		return
	view.briefing = {"stage":"eyes", "title":"Глава", "routes":[{"title":"А", "route_id":2}]}
	page.present(view)
	if not summary.links.is_empty():
		_fail("Без сложности нельзя выбирать маршрут по одному названию")
		return
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
