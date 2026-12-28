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
	report.erase("moment")
	view.erase("briefing")
	view.won = false
	page.present(view)
	if summary.jump.visible or summary._chapter.visible or summary._reward.visible or summary._event.text != report.reason:
		_fail("Старый итог без события не должен наследовать героя, главу и награду")
		return
	_training(page)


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
