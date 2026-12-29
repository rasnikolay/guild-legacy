extends SceneTree

const Episodes := preload("res://r02/receipt/episodes.gd")
const Journal := preload("res://journal/journal.gd")
const Receipt := preload("res://r02/receipt/receipt.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "sweep_credit" in args or "guard_effect" in args or "pair_credit" in args or "pressure_pair" in args or "team_goals" in args or "task_issue" in args or "tempo" in args or "moves" in args or "timing" in args or "journal" in args or "loot" in args or "issued" in args or "shield" in args or "health" in args or "benefit" in args or "treasury" in args:
		_overview.call_deferred()
		return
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
	if "sweep_credit" in OS.get_cmdline_user_args():
		if _sweep_credit(page, view):
			print("GL_SWEEP_CREDIT_OK")
			quit(0)
		return
	if "guard_effect" in OS.get_cmdline_user_args():
		if _guard_effect(page, view):
			print("GL_GUARD_EFFECT_OK")
			quit(0)
		return
	if "pressure_pair" in OS.get_cmdline_user_args():
		if _pressure_pair(page, view):
			print("GL_RECEIPT_PRESSURE_PAIR_OK")
			quit(0)
		return
	if "pair_credit" in OS.get_cmdline_user_args():
		if _pair_opening() and _pair_credit(page, view):
			print("GL_PAIR_CREDIT_OK")
			quit(0)
		return
	if "team_goals" in OS.get_cmdline_user_args():
		if _team_goals(page, view):
			print("GL_RECEIPT_TEAM_GOALS_OK")
			quit(0)
		return
	if "task_issue" in OS.get_cmdline_user_args():
		if _task_issue(page, view):
			print("GL_RECEIPT_TASK_ISSUE_OK")
			quit(0)
		return
	if "tempo" in OS.get_cmdline_user_args():
		if _tempo(page, view):
			print("GL_RECEIPT_TEMPO_OK")
			quit(0)
		return
	if "moves" in OS.get_cmdline_user_args():
		if await _moves(page, view):
			print("GL_RECEIPT_MOVES_OK")
			quit(0)
		return
	if "timing" in OS.get_cmdline_user_args():
		view.merge({"id":"8","assignment_id":"8","run_id":"8","difficulty":1,
			"steps":"1071","seconds":"17,9 с","timing":{"cycles":"1","steps":"1071","active_units":"2142"}}, true)
		if _active_time(page, view) and _series_time(page, view.duplicate(true)) and _missing_time(page, view):
			print("GL_RECEIPT_TIMING_OK")
			quit(0)
		return
	if "journal" in OS.get_cmdline_user_args():
		if await _journal_trip(page, view):
			print("GL_RECEIPT_JOURNAL_OK")
			quit(0)
		return
	if "loot" in OS.get_cmdline_user_args():
		if _loot(page, view):
			print("GL_RECEIPT_LOOT_OK")
			quit(0)
		return
	if "issued" in OS.get_cmdline_user_args():
		if _issued(page, view):
			print("GL_RECEIPT_ISSUED_OK")
			quit(0)
		return
	if "shield" in OS.get_cmdline_user_args():
		if _shield(page, view):
			print("GL_RECEIPT_SHIELD_OK")
			quit(0)
		return
	if "treasury" in OS.get_cmdline_user_args():
		if _treasury(page, view):
			print("GL_RECEIPT_TREASURY_OK")
			quit(0)
		return
	if "benefit" in OS.get_cmdline_user_args():
		if _action_facts(page, view.duplicate(true)) and _transferred(page, view):
			print("GL_RECEIPT_BENEFIT_OK")
			quit(0)
		return
	if "health" in OS.get_cmdline_user_args():
		if _health(page, _loss(view)):
			print("GL_RECEIPT_HEALTH_OK")
			quit(0)
		return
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
	if not _series_result(page, view.duplicate(true)):
		return
	var loss := _loss(view.duplicate(true))
	if not _last_hit(page, loss) or not _incompatible(page, loss) or not _prepare(page, loss):
		return
	report.erase("moment")
	view.erase("briefing")
	view.won = false
	page.present(view)
	if summary.jump.visible or summary._chapter.visible or summary._reward.visible or summary._event.text != report.reason:
		_fail("Старый итог без события не должен наследовать героя, главу и награду")
		return
	_training(page)


func _guard_effect(page: Receipt, sample: Dictionary) -> bool:
	# Из пяти единиц блока только одна от связки. Два тёзки.
	sample.merge({"id":"8","run_id":"8","assignment_id":"8","slots":["3","","2","",""],
		"route_id":8,"difficulty":0,"grant_version":1,"cycle":2,
		"receipt_home":{"heroes":[{"id":"2","busy_reason":""},{"id":"3","busy_reason":""}]}})
	sample.members.reverse()
	sample.battle.merge({"blocked":5,"brace_blocked":2,"rules_version":1,"focused_power":true}, true)
	sample.members[0].merge({"actor_id":0,"facts":{"secondary":"cover","best_guard":{
		"tick":84,"action_id":3,"by_action_id":2,"by_attack":"cover","victim_id":"2",
		"absorbed":2,"blocked":2,"hp_loss":1}},"useful":{"cover":1},"mastery":{"cover":1}},true)
	sample.members[1].merge({"actor_id":101,"pair":"guard","pair_spent":true,"pair_blocked":1,
		"pair_ticks":0,"blocked":5,"brace_blocked":2,"facts":{"guard_equipped":true},
		"threat_report":{"flank":{"contacts":2,"blocked":5,"hp_loss":1,"interrupted":0}}},true)
	var view: Dictionary = JSON.parse_string(JSON.stringify(sample))
	var hero: Dictionary = view.members[1]
	var prior := view.duplicate(true)
	prior.attempt_id = "80"
	prior.members[1].pair_blocked = 0.0
	view.previous = prior
	view.comparable = true
	page.present(view)
	var text := page._results.text
	var summary: Label = page.get_node("%Battle/Summary")
	if (not text.contains("Попытка №81 · №2 · зал 3 · связка «Защита» · первый обход · поглощено 1 из 5")
			or not text.contains("Попытка №80 · №2 · зал 3 · связка «Защита» · первый обход дошёл, дополнительного поглощения нет")
			or summary.text.contains("связка «Защита»") or not summary.text.contains("Заблокировано  5")
			or not page._compare.text.contains("нагрудник и обувь")):
		_fail("Личный эффект должен оставаться частью общего блока и отличаться от нуля в архиве")
		return false
	page._pick_person(0)
	if page._results.text.contains("«Защита»") or page._compare.text.contains("нагрудник"):
		_fail("Помощь тёзки не должна переносить на него связку получателя")
		return false
	for key in ["pair_blocked","slots","run","flank","excess"]:
		var other := view.duplicate(true)
		match key:
			"pair_blocked":
				other.members[1].erase(key)
			"slots":
				other.slots[2] = "3"
			"run":
				other.run_id = "9"
			"flank":
				other.members[1].threat_report.flank.contacts = 0
			"excess":
				other.members[1].pair_blocked = 4
		page.present(other)
		if page._results.text.contains("«Защита»") or page._compare.text.contains("нагрудник"):
			_fail("Нельзя подставлять прежний эффект при расхождении " + key)
			return false
	page.present(view)
	var calls := []
	page.compare_requested.connect(func(id): calls.append(id))
	page._compare.pressed.emit()
	if calls != [hero.hero_id]:
		_fail("Кнопка должна открыть текущие наборы владельца без применения")
		return false
	return true


func _tempo(page: Receipt, view: Dictionary) -> bool:
	# Два тёзки. В первой попытке у автора срыва откат не сократился.
	view.merge({"route_id":1, "difficulty":0, "grant_version":1, "slots":["2","","3","",""],
		"receipt_home":{"heroes":[{"id":"2","busy_reason":""},{"id":"3","busy_reason":""}]}})
	view.battle.merge({"rules_version":1, "focused_power":true})
	var hero: Dictionary = view.members[0]
	view.battle.interrupted = 1
	hero.interrupted = 1
	hero.merge({"pair":"tempo","pair_spent":true,"pair_ticks":0,"pair_blocked":0})
	var previous := view.duplicate(true)
	previous.attempt_id = "80"
	view.previous = previous
	view.comparable = true
	hero.pair_ticks = 12.0
	page.present(view)
	var text := page._results.text
	if (not text.contains("Попытка №80 · №2 · зал 3 · связка «Темп» · тяжёлый удар сорван, откат второго приёма не сократился.")
			or not text.contains("Попытка №81 · №2 · зал 3 · связка «Темп»")
			or not text.contains("на 12 шагов.") or text.contains("30 шагов")):
		_fail("Итог должен различать нулевой и частичный эффект одного героя")
		return false
	page._pick_person(1)
	if page._results.text.contains("«Темп»") or page._compare.text.contains("связки"):
		_fail("Срыв не должен переходить к тёзке")
		return false
	hero.erase("pair_ticks")
	previous.battle.focused_power = false
	page.present(view)
	if not page._results.text.contains("Изменение отката неизвестно.") or page._results.text.contains("не сократился"):
		_fail("Пропуск числа нельзя считать нулём или заменять прошлым эффектом")
		return false
	hero.pair_ticks = 12
	hero.room = 2
	page.present(view)
	if page._results.text.contains("«Темп»"):
		_fail("Нельзя приписывать эффект другому залу")
		return false
	hero.room = 3
	page.present(view)
	var calls := []
	page.compare_requested.connect(func(id): calls.append(id))
	page._compare.pressed.emit()
	if calls != ["2"] or not page._compare.text.contains("связки"):
		_fail("Просмотр наборов должен открыть героя этого зала")
		return false
	return true


func _pair_opening() -> bool:
	const Pair := preload("res://r02/map/repeat_pair.gd")
	var goal := {"hero_id":"1", "id":"assault"}
	var slots := ["2","1","3","",""]
	var source := {"route_id":7.0,"difficulty":0.0,"slots":slots,"hero_ids":["2","1","3"],
		"opening":[{"room":1.0,"targets":1.0},{"room":2.0,"targets":0.0},{"room":3.0,"targets":1.0}],
		"personal_warnings":[{"hero_id":"1","id":"assault","missing_uses":1.0,"skill":"sweep","slot":"secondary"}]}
	var route := {"id":7.0,"difficulty":0.0,"openings":[source]}
	var draft := Pair.preview(route, slots, goal)
	if draft.get("slots") != ["1","2","","",""] or draft.get("home_id") != "3" or draft.get("rooms") != []:
		_fail("До второго прогноза должны быть известны только места примерки")
		return false
	var candidate := {"route_id":7.0,"difficulty":0.0,"slots":draft.slots,"hero_ids":["1","2"],
		"opening":[{"room":1.0,"targets":2.0},{"room":2.0,"targets":1.0},{"room":3.0,"targets":1.0}],
		"personal_warnings":[]}
	route.openings.push_front(candidate)
	if Pair.preview(route, slots, goal).get("rooms") != [2,1,1] or slots != ["2","1","3","",""]:
		_fail("Примерка должна показать цели по залам без применения")
		return false
	candidate.personal_warnings = source.personal_warnings
	if not Pair.preview(route, slots, goal).is_empty():
		_fail("При оставшемся предупреждении рубежа нельзя предлагать пару")
		return false
	candidate.personal_warnings = []
	candidate.hero_ids.reverse()
	if not Pair.preview(route, slots, goal).get("rooms", []).is_empty():
		_fail("Чужой порядок участников не должен подтверждать прогноз")
		return false
	return true


func _pair_credit(page: Receipt, view: Dictionary) -> bool:
	view.slots = ["1","2","","",""]
	view.review_hero = "1"
	view.until_personal = {"hero_id":"1","id":"assault"}
	view.members[1].hero_id = "2"
	var hero: Dictionary = view.members[0]
	hero.hero_id = "1"
	var mark := {"id":"assault","uses":12.0,"missing_uses":1.0,"missing_level":0,"reached":false}
	hero.path = {"hero_id":"1","id":"assault","skill_title":"Размах","uses":11.0,"milestones":[mark],"missing":{"gold":0,"metal":0}}
	hero.facts = {"secondary":"sweep","reserve":null,"hp_dealt":4,"shield_removed":0,
		"shield_left":0,"simultaneous_loss":0,"shielded_followups":0}
	hero.useful = {"sweep":0.0}
	hero.mastery = {"sweep":0.0}
	page.present(view)
	var summary: Label = page.get_node("%Battle").get_node("Summary")
	if not page._results.text.contains("полезных применений нет") or not summary.text.contains("зачёты 11/12"):
		_fail("Урон и победа не должны засчитывать приём без полезного применения")
		return false
	view.attempt_id = "82"
	hero.useful.sweep = 1.0
	hero.mastery.sweep = 1.0
	hero.path.uses = 12.0
	mark.missing_uses = 0.0
	mark.reached = true
	page.present(view)
	if (not summary.text.contains("полезных применений  1    ·    мастерство +1")
			or not summary.text.contains("зачёты 12/12") or page._results.text.contains("полезных применений нет")):
		_fail("Нужно различать применение в зале и текущий счёт героя")
		return false
	mark.missing_uses = 1.0
	mark.reached = false
	page.present(view)
	if summary.text.contains("зачёты 12/12"):
		_fail("При расхождении остатка нельзя подтверждать счёт")
		return false
	return true


func _moves(page: Receipt, view: Dictionary) -> bool:
	view.slots = ["2", "", "3", "", ""]
	view.receipt_home = {"heroes":[{"id":"2","busy_reason":""},{"id":"3","busy_reason":""}]}
	view.study_origin = {"id":"linked","title":"Узел"}
	view.until_personal = {"hero_id":"2","id":"assault"}
	var hero: Dictionary = view.members[0]
	hero.path = {"hero_id":"2","id":"assault","milestones":[],
		"cost":{"gold":18,"metal":2},"missing":{"gold":2,"metal":0}}
	hero.facts = {"secondary":"brace_hit","reserve":"sweep","hp_dealt":4,"shield_removed":0,
		"shield_left":0,"simultaneous_loss":0,"shielded_followups":0}
	hero.useful = {"brace_hit":1,"sweep":0}
	hero.mastery = hero.useful.duplicate()
	hero.mastery_reason = {"sweep":"single_target"}
	var clicks := []
	page.compare_requested.connect(func(id): clicks.append(id))
	page.present(view)
	await process_frame
	if (not page._results.text.contains("Резерв «Размах» · полезных применений нет.")
			or not page._results.text.contains("После залпа осталась одна цель.")
			or not page._path.tooltip_text.contains("не хватало 2 золота")
			or not page._compare.text.begins_with("№2") or page.research_id != "linked"):
		_fail("Резерв и остаток должны относиться к герою, связанная цель должна сохраниться")
		return false
	page._compare.pressed.emit()
	page._compare.pressed.emit()
	hero.name = "Длинное имя участника отряда"
	hero.path.missing.gold = 1
	page.present(view)
	page.resume_comparison("2")
	await process_frame
	if (clicks != ["2"] or not page._compare.has_focus() or not page._path.tooltip_text.contains("не хватало 1 золота")
			or not page._compare.tooltip_text.contains(hero.name) or page.research_id != "linked"
			or page._results.get_line_count() * page._results.get_line_height() > page._results.size.y):
		_fail("Возврат должен заново показать доступные условия и сохранить адресата")
		return false
	hero.facts.erase("reserve")
	hero.mastery_reason = {}
	page.present(view)
	if page._results.text.contains("не был выбран") or not page._compare.tooltip_text.is_empty():
		_fail("Отсутствующее поле резерва не доказывает пустую ячейку")
		return false
	hero.facts.secondary = "cover"
	hero.useful = {"cover":1,"sweep":0}
	hero.mastery = hero.useful.duplicate()
	page.present(view)
	if not page._results.text.contains("«Размах». В этом зале он не был выбран."):
		_fail("Основной приём исключает такой резерв")
		return false
	hero.facts = {"secondary":"sweep"}
	hero.useful = {"sweep":null}
	page.present(view)
	if page._results.text.contains("Последний зал") or not page._compare.tooltip_text.is_empty():
		_fail("Неизвестный счётчик нельзя считать нулём")
		return false
	return true


func _active_time(page: Receipt, view: Dictionary) -> bool:
	page.present(view)
	var stats: Label = page.get_node("%Stats")
	var first := stats.text
	var credit := page._overview._reward.text
	if not first.contains("В бою 8,9 с") or first.contains(view.seconds) or first.contains("Серия"):
		_fail("Одиночный поход должен показывать фактическое время с учётом темпа")
		return false
	var closed := view.duplicate(true)
	closed.timing.activity = {"active_units":"2142","paused_units":"120","other_units":"960"}
	closed.away_seconds = "13"
	page.present(closed)
	if stats.text != first or page._overview._reward.text != credit or page._sent:
		_fail("Закрытие общего окна не должно прибавлять время или доход вернувшемуся отряду")
		return false
	return true


func _series_time(page: Receipt, view: Dictionary) -> bool:
	view.income = {"cycles":"3","wins":"3","losses":"0","gold":"18","metal":"1","auto_metal":"1",
		"loot":"3","kept":"2","salvaged":"1","targets":"0","recent_ids":[],"members":[]}
	view.timing = {"active_units":"6426","steps":"3213","cycles":"3"}
	page.present(view)
	var stats: Label = page.get_node("%Stats")
	var width := stats.get_theme_font("font").get_string_size(stats.text, HORIZONTAL_ALIGNMENT_LEFT,
		-1, stats.get_theme_font_size("font_size")).x
	if (not stats.text.contains("Серия · в бою 26,8 с") or width > stats.size.x
			or not stats.accessibility_description.contains("Последний поход · шагов 1071")):
		_fail("Сумму серии нужно округлить один раз, отдельно от шагов последнего похода")
		return false
	view.won = false
	view.steps = "15"
	view.seconds = "0,3 с"
	view.income.merge({"cycles":"2","wins":"1","losses":"1","gold":"6","loot":"1","kept":"0",
		"members":[{"hero_id":"2","name":"А","xp":"30","mastery":{"cover":"1"}}]}, true)
	view.until_personal = {"hero_id":"2","id":"rally"}
	view.members[0].path = {"hero_id":"2","id":"rally","skill_title":"Прикрытие",
		"milestones":[{"id":"rally","reached":false,"missing_level":0,"missing_uses":1}]}
	view.timing = {"active_units":"240","steps":"60","cycles":"2",
		"activity":{"active_units":"240","paused_units":"0","other_units":"0"}}
	page.present(view)
	if (not stats.text.contains("Серия · в бою 1,0 с")
			or not page._overview._series.text.contains("№2 · Прикрытие +1 · опыт +30")
			or not page.income._goal.text.contains("Сейчас осталось · зачётов «Прикрытие» 1")
			or not page._path.text.begins_with("К рубежу") or page._path.tooltip_text.contains("золота")
			or page._overview._reward.text != "Зачислено отрядом за серию · золото +6 · металл +1"):
		_fail("Поражение входит во время серии, доход и металл за разбор учитываются один раз")
		return false
	view.timing.cycles = "3"
	page.present(view)
	if stats.text.contains("в бою") or stats.text.contains("В бою"):
		_fail("Время другой серии не должно попадать в итог")
		return false
	return true


func _missing_time(page: Receipt, view: Dictionary) -> bool:
	var stats: Label = page.get_node("%Stats")
	for timing in [null, {}, {"steps":"1070","cycles":"1","active_units":"2142"},
			{"steps":"1071","cycles":"1","active_units":"0"},
			{"steps":"1071","cycles":"1","active_units":"4285"},
			{"steps":"1071","cycles":"1","active_units":2142}]:
		view.timing = timing
		if timing == null:
			view.erase("timing")
		page.present(view)
		var header := stats.text.trim_suffix("    ·    Разбор боя ниже ↓")
		if (header != "Зал 3 из 3    ·    Повышенная сложность" or stats.tooltip_text.contains(view.seconds)
				or stats.tooltip_text.contains("бою") or stats.accessibility_description.contains(view.seconds)
				or stats.accessibility_description.contains("бою")):
			_fail("При отсутствии наблюдения нельзя подставлять длительность при ×1")
			return false
	return true


func _treasury(page: Receipt, view: Dictionary) -> bool:
	view.merge({"run_id":"8", "assignment_id":"8", "id":"8", "study_origin":{"id":"linked","title":"Узел"}})
	view.focus = {"id":"test", "title":"Цель", "effect":"Пример", "selected":false,
		"have":{"gold":16,"metal":2}, "cost":{"gold":18,"metal":2}, "missing":{"gold":2,"metal":0},
		"ready":true, "busy_reason":"", "available":false}
	view.income = {"cycles":"2","wins":"2","losses":"0","gold":"14","metal":"1","auto_metal":"1",
		"loot":"2","kept":"1","salvaged":"1","targets":"0","recent_ids":[],"members":[]}
	page.present(view)
	var summary := page._overview
	var credit := "Зачислено отрядом за серию · золото +14 · металл +1\nПоследний поход · +5 золота"
	if (not summary.goal_strip.visible or summary._reward.text != credit
			or not page._details.accessibility_description.contains("в казне 16 из 18 · осталось добыть 2")):
		_fail("Доход серии уже учтён в казне, включая металл за разбор")
		return false
	var current: Dictionary = view.focus.duplicate(true)
	current.have.gold = 18
	current.missing.gold = 0
	current.available = true
	page._details.grab_focus()
	page.refresh_focus(current)
	if page._attempt.focus.have.gold != 16 or not page._details.has_focus():
		_fail("Выплата соседей не должна менять попытку или перехватывать фокус")
		return false
	if summary._reward.text != credit or not page._details.accessibility_description.contains("в казне 18 из 18"):
		_fail("Состояние цели при открытии не должно менять зачисление за серию")
		return false
	if not page._study.text.contains("18/18") or page.research_id != "linked" or page.get_node("%Develop").text != "К условиям · Узел" or page._training.visible:
		_fail("Связанное действие должно сохраниться отдельно от обновлённого запаса")
		return false
	current.have.metal = 1
	current.missing.metal = 1
	current.source = {"kind":"salvage", "metal":1, "item_id":"9", "text":"Проверить"}
	page.refresh_focus(current)
	if page.metal_goal.get("item_id") != "9":
		_fail("Проверить разбор можно только по свежей цели")
		return false
	page.refresh_focus({})
	if page._study.visible or page._metal.visible or not page.metal_goal.is_empty() or page.research_id != "linked":
		_fail("После снятия цели нельзя оставлять старое предложение разбора")
		return false
	if summary.goal_strip.visible or not page._details.accessibility_description.is_empty():
		_fail("Снятие общей цели убирает полосу сразу")
		return false
	var selected: Dictionary = view.focus
	view.erase("focus")
	page.present(view)
	if summary._reward.text != credit or summary.goal_strip.visible:
		_fail("Снятие цели гильдии не должно менять зачисление и доход последнего похода")
		return false
	view.focus = selected
	view.assignment_id = "9"
	page.present(view)
	if summary._reward.text.contains(credit):
		_fail("Доход другого назначения не должен попадать в карточку")
		return false
	view.suggested = view.focus
	view.erase("focus")
	page.present(view)
	if summary.goal_strip.visible or not page._details.accessibility_description.is_empty() or summary._reward.text != view.gold:
		_fail("При снятии цели нужно очистить полосу и описание")
		return false
	return true


func _series_result(page: Receipt, view: Dictionary) -> bool:
	var owner := {"hero_id":"1", "name":"А", "xp":"45", "mastery":{"cover":"0"}}
	view.until_personal = {"hero_id":"1","id":"rally"}
	view.stop_reason = "Серия остановлена."
	view.income = {"cycles":"1","wins":"1","losses":"0","gold":"8","metal":"0","auto_metal":"0",
		"loot":"1","kept":"1","salvaged":"0","targets":"0","recent_ids":[],
		"members":[{"hero_id":"2","name":"А","xp":"45","mastery":{"cover":"9"}}, owner]}
	view.members[1].hero_id = "1"
	view.members[1].mastery = {"cover":3}
	view.members[1].path = {"hero_id":"1","id":"rally","skill_title":"Прикрытие",
		"milestones":[{"id":"rally","reached":false,"missing_level":0,"missing_uses":1}]}
	var summary := page._overview
	summary.present(view, {})
	page.income.present(view, false)
	if (summary._series.text != "За серию · №1 · Прикрытие без зачёта · опыт +45"
			or not page.income._totals.text.begins_with(view.stop_reason)
			or not page.income._goal.text.contains("Сейчас осталось · зачётов «Прикрытие» 1")
			or not page.income.remaining.visible):
		_fail("Личный итог должен разделять зачёты серии, причину остановки и остаток сейчас")
		return false
	owner.mastery.cover = "1"
	owner.xp = "60"
	summary.present(view, {})
	if summary._series.text != "За серию · №1 · Прикрытие +1 · опыт +60":
		_fail("Одна победа должна показать фактический зачёт участника")
		return false
	view.income.merge({"wins":"4","cycles":"4","gold":"40","loot":"4","kept":"4"}, true)
	owner.xp = "240"
	owner.mastery.cover = "2"
	view.members[1].path.milestones[0].merge({"reached":true,"missing_uses":0}, true)
	page.income.present(view, false)
	summary.present(view, {})
	if (summary._series.text != "За серию · №1 · Прикрытие +2 · опыт +240"
			or not summary._reward.text.begins_with("Последний поход")
			or not page.income._goal.text.begins_with("Сейчас · личный рубеж достигнут")):
		_fail("Несколько побед должны показать уже суммированный прогресс один раз")
		return false
	for old in [null, {}, {"cover":null}, {"cover":0}]:
		owner.mastery = old
		page.income.present(view, false)
		summary.present(view, {})
		if summary._series.visible or page.income._people.text.contains("без изменений"):
			_fail("Неизвестный счётчик нельзя выдавать за отсутствие зачёта")
			return false
	owner.mastery = {"cover":"2"}
	view.income.members.append(owner.duplicate(true))
	summary.present(view, {})
	if summary._series.visible:
		_fail("Две строки одного героя не должны давать личный итог")
		return false
	return true


# Условный удар на шаге 173, независимо от общей длины похода.
func _loss(view: Dictionary) -> Dictionary:
	var slots := ["","","3","",""]
	var member: Dictionary = view.members[1]
	member.merge({"room":1, "actor_id":0, "hero_hp":0, "threat_report":{"fatal":{
		"actor_id":1, "action_id":17, "tick":173, "threat":"heavy", "phase":"opening"}}}, true)
	view.merge({"id":"8", "run_id":"8", "route_id":7, "difficulty":0, "can_adjust":true,
		"slots":slots, "room":1, "won":false, "has_find":false, "steps":"675", "members":[member],
		"receipt_home":{"heroes":[{"id":"2","name":"А","busy_reason":"Занят"},
			{"id":"3","name":"А","busy_reason":""}],
			"reports":[{"id":"8","attempt_id":"81","room":1,"won":false,"slots":slots.duplicate()}]}}, true)
	view.battle.merge({"room":1, "ticks":675, "hero_hp":0, "moment":{"attack":"counter",
		"hp":0,"actor_id":1,"victim_id":0,"hero_id":"3","action_id":17,"tick":173,
		"threat":"heavy","damage":2,"blocked":1,"shield_loss":0,"shield":0}}, true)
	return view


func _health(page: Receipt, view: Dictionary) -> bool:
	var requests := []
	page.forecast_requested.connect(func(id, room): requests.append([id, room]))
	view.compare_enabled = true
	view.receipt_home.hero_id = "2"
	view.receipt_home.heroes[0].health = "40"
	var current: Dictionary = view.receipt_home.heroes[1]
	current.health = "35"
	page.present(view)
	var button := page._forecast
	if (not button.is_visible_in_tree() or not button.text.contains("№3 · зал 1 · в конце 0 ОЗ · сейчас до 35 ОЗ")
			or not page._compare.visible or not page._overview._personal.text.ends_with("здоровье 0")):
		_fail("Сравнение должно различать здоровье в итоге и максимум участника сейчас")
		return false
	button.pressed.emit()
	button.pressed.emit()
	current.health = "30"
	page.present(view)
	page.resume_comparison("3", true)
	if (requests != [["3",1]] or not button.has_focus() or not button.text.contains("до 30 ОЗ")
			or not page._overview._personal.text.ends_with("здоровье 0")):
		_fail("Возврат должен обновить только текущий максимум и вернуть фокус к сравнению")
		return false
	current.erase("health")
	page.present(view)
	if button.text.contains("ОЗ") or not button.tooltip_text.is_empty():
		_fail("Без максимума героя не должно остаться чужого здоровья")
		return false
	view.compare_enabled = false
	page.present(view)
	if button.visible or not page._compare.visible:
		_fail("Без прогноза должен остаться доступ к осмотру наборов")
		return false
	return true


func _last_hit(page: Receipt, view: Dictionary) -> bool:
	var summary := page._overview
	page.present(view)
	if (summary._personal.text != "№3 А · Тыл 1 · здоровье 0" or not summary._sign.visible
			or not summary._event.text.contains("шаг 173") or summary._event.text.contains("675")
			or not summary._event.text.contains("Блок 1 · потеря здоровья 2")):
		_fail("Поражение должно связать последний удар с местом героя и личным событием")
		return false
	var mismatches := {"hero_id":"2","actor_id":2,"victim_id":101,"action_id":18,
		"hp":1,"tick":174,"threat":"flank","attack":"basic"}
	for key in mismatches:
		var wrong := view.duplicate(true)
		wrong.battle.moment[key] = mismatches[key]
		summary.present(wrong, {})
		if summary._sign.visible or summary._event.text.contains("Блок") or not summary._event.text.contains("шаг 173"):
			_fail("Личный факт не должен получать урон от другого контакта · " + str(key))
			return false
	var old := view.duplicate(true)
	old.members[0].erase("threat_report")
	old.battle.erase("moment")
	old.erase("can_adjust")
	page.present(old)
	if summary.jump.visible or not page._retry.visible or not summary._event.text.contains("не сохранились"):
		_fail("Старый итог должен сохранить обычную навигацию без выдуманного события")
		return false
	return true


func _incompatible(page: Receipt, view: Dictionary) -> bool:
	for reason in ["Изменился состав отряда.", "Разные залы или правила боя."]:
		var other := view.duplicate(true)
		other.previous = view.duplicate(true)
		other.previous.attempt_id = "80"
		other.comparable = false
		other.compare_reason = reason
		if reason.begins_with("Изменился"):
			other.previous.members[0].hero_id = "2"
			other.previous.slots[2] = "2"
		else:
			other.previous.battle.focused_power = false
			other.battle.focused_power = true
		page.present(other)
		if page._results.text != "Без сравнения · " + reason:
			_fail("Карточка должна сохранить отказ от сравнения при смене участника или правил")
			return false
	return true


func _prepare(page: Receipt, view: Dictionary) -> bool:
	var requests := []
	page.adjust_requested.connect(func(id, attempt): requests.append([id, attempt, page.adjust_origin.duplicate(true)]))
	page.present(view)
	var jump := page._overview.jump
	if not jump.has_focus() or jump.text != "Подготовить №3":
		_fail("Свободный герой должен получить адресную подготовку независимо от занятого тёзки")
		return false
	jump.pressed.emit()
	jump.pressed.emit()
	var origin := {"run_id":"8","attempt_id":"81","hero_id":"3","route_id":7,
		"difficulty":0,"slots":["","","3","",""],"quick":true}
	if requests != [["3", "81", origin]]:
		_fail("Подготовка должна передать одну попытку и все места ровно один раз")
		return false
	view.receipt_home.reports.push_front({"id":"9","attempt_id":"82"})
	view.receipt_home.heroes[1].weapon = "5"
	view.speed = 4
	page.present(view)
	page._retry.grab_focus()
	page.resume_comparison("3", true, false, true, origin)
	if not jump.has_focus() or requests.size() != 1 or not page._overview._event.text.contains("шаг 173"):
		_fail("Возврат после завершения соседнего похода должен сохранить попытку и фокус")
		return false
	var busy := view.duplicate(true)
	busy.receipt_home.heroes[1].busy_reason = "Занят"
	page.present(busy)
	if not page._quick.is_empty() or not page._retry.visible:
		_fail("Занятому участнику нельзя предлагать быструю подготовку")
		return false
	var changed := view.duplicate(true)
	changed.slots = ["3","","","",""]
	changed.receipt_home.reports[1].slots = changed.slots.duplicate()
	page.present(changed)
	page.resume_comparison("3", true, false, true, origin)
	if not page._retry.has_focus() or jump.visible:
		_fail("При смене строя возврат не должен выбирать чужую подготовку")
		return false
	page.present(view)
	view.receipt_home.reports[1].attempt_id = "83"
	jump.pressed.emit()
	if requests.size() != 1 or jump.visible or page._sent:
		_fail("Устаревшая попытка не должна открыть подготовку")
		return false
	return true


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


func _return_to_author(page: Receipt, index: int, line: String) -> bool:
	if not page._volley.visible or not page._volley._columns[0].get_parsed_text().contains(line):
		_fail("Личный итог должен открыть зал подтверждённого приёма")
		return false
	var esc := InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	root.push_input(esc, true)
	esc.pressed = false
	root.push_input(esc, true)
	if page._volley.visible or not page._tabs[index].has_focus() or page._sent:
		_fail("Отмена разбора должна вернуть фокус автору без отправки")
		return false
	return true


func _team_goals(page: Receipt, view: Dictionary) -> bool:
	var board := preload("res://r02/map/teams.gd").new()
	root.add_child(board)
	board.goals_enabled = true
	var loot := [{"slot":2.0,"name":"Перчатки в меди","quality":"Необычная","stat":"Атака +3",
		"chance":"65 %","goal_key":"first","goal_name":"Перчатки +3"},
		{"slot":2.0,"name":"Перчатки в меди","quality":"Редкая","stat":"Атака +4",
		"chance":"35 %","goal_key":"second","goal_name":"Перчатки +4"}]
	board.open({"id":4,"title":"Путь","key":"road","difficulty":0,"cleared":true,"unlocked":true,
			"grant_version":2,"loot":loot}, [["2","","","",""],["","3","","",""]], [], "")
	for side in 2:
		var menu := board._goals[side]
		var label := menu.get_item_text(2 - side)
		if not label.contains(loot[1 - side].goal_name) or label.contains("в меди"):
			_fail("Обе цели должны описывать свойства без отделки следующего номера")
			return false
	board.reset()
	board.queue_free()
	view.battle.erase("moment")
	view.merge({"title":"Краги", "description":"Атака +3", "quality":"Зелёные", "slot":2,
		"route_id":4, "difficulty":0, "has_find":true, "find_retry_enabled":true, "goal_selected":true})
	for i in [0, 1, 0]:
		var row: Dictionary = view.duplicate(true)
		var hero: String = row.members[i].hero_id
		row.members = [row.members[i]]
		row.review_hero = hero
		row.slots = [hero, "", "", "", ""] if i == 0 else ["", hero, "", "", ""]
		row.run_id = str(71 + i)
		row.attempt_id = str(81 + i)
		row.find_id = str(13 + i)
		row.title = "Перчатки в меди" if i == 0 else "Краги с гребнем"
		row.goal_met = i == 1
		row.goal_name = loot[1 - i].goal_name
		page.present(row, "", hero)
		var text: String = page._overview._reward.text
		var outcome: String = "Цель получена" if i == 1 else "Цель не выпала"
		if (not text.contains("№%s %s · Атака +3" % [row.find_id, row.title])
				or not text.ends_with(outcome + " · " + row.goal_name)
				or text.contains("№%d " % (14 - i))
				or page.find_origin.get("item_id") != row.find_id or page.find_origin.get("hero_id") != hero
				or page.find_origin.get("run_id") != row.run_id or page.find_origin.get("attempt_id") != row.attempt_id):
			_fail("При смене группы итог должен сохранить её цель и точный номер собственной выдачи")
			return false
	return true


func _task_issue(page: Receipt, view: Dictionary) -> bool:
	var calls := []
	page.journal_requested.connect(func(id): calls.append(id))
	page.gear_requested.connect(func(): calls.append("gear"))
	page.report_requested.connect(func(id): calls.append(id))
	view.merge({"run_id":"8","title":"Образец","find_id":"9","has_find":true,"find_retry_enabled":true,
		"slots":["2","","3","",""],"route_id":4,"difficulty":0,"grant_version":2,"color":"#9ce3b9",
		"goal_selected":true,"goal_met":false,"journal_id":"shift","journal_link":{
			"tasks":true,"route_id":4,"difficulty":0,"grant_version":2,"index":1,
			"label":"Образец","color":"#9ce3b9","text":"Текст по выдаче"}})
	page.present(view, "", "2")
	var message: Label = page.get_node("%Message")
	if (page.find_origin.get("item_id") != "9" or not page._gear.visible
			or not message.text.contains("Текст по выдаче") or not page._journal.visible):
		_fail("Промах должен сохранить ссылку на выданный экземпляр и строку по факту")
		return false
	view.has_find = false
	page.present(view, "", "2")
	page._gear.pressed.emit()
	page._journal.pressed.emit()
	if calls != ["shift"] or page._gear.visible or not page.find_origin.is_empty() or not page._compare.visible:
		_fail("После разбора должны остаться запись и осмотр наборов без перехода к другой вещи")
		return false
	view.auto_metal = "2"
	view.auto_available = true
	page.present(view, "", "2")
	var restore: Button = page.get_node("%Bag")
	restore.pressed.emit()
	if not restore.visible or calls != ["shift","9"]:
		_fail("Возврат после авторазбора должен открыть отчёт по номеру экземпляра")
		return false
	view.goal_met = true
	page.present(view, "", "2")
	if message.text.contains("Текст по выдаче") or page._journal.tooltip_text.contains("Текст по выдаче"):
		_fail("Текст о промахе не должен переноситься на найденную цель")
		return false
	view.journal_link.erase("tasks")
	page.present(view, "", "2")
	if page._journal.visible:
		_fail("Без подтверждения связи задач запись не должна вести на другую вещь")
		return false
	return true


func _journal_trip(page: Receipt, view: Dictionary) -> bool:
	var journal: Journal = preload("res://journal/journal.tscn").instantiate()
	root.add_child(journal)
	journal.hide()
	var opened := []
	var closed := []
	page.journal_requested.connect(func(id: String): opened.append(id))
	journal.close_requested.connect(func(): closed.append(true))
	view.merge({"run_id":"8", "id":"8", "assignment_id":"8", "journal_id":"supply",
		"route_id":10, "difficulty":0, "grant_version":7, "color":"#9ce3b9",
		"journal_link":{"route_id":10,"difficulty":0,"grant_version":7,"index":1,"label":"Образец","color":"#9ce3b9"},
		"find_id":"9", "has_find":false, "title":"Образец", "description":"Атака +3", "slot":2})
	page.present(view)
	await process_frame
	var button := page._journal
	if not button.is_visible_in_tree() or not button.accessibility_description.contains("№9"):
		_fail("Запись подтверждает выдачу, даже когда вещи уже нет в сумке")
		return false
	button.grab_focus()
	button.pressed.emit()
	button.pressed.emit()
	if opened != ["supply"]:
		_fail("Кнопка должна один раз передать только номер записи")
		return false
	page.hide()
	journal.show()
	journal.present([{"id":"other","title":"Образец"},
		{"id":"supply","title":"Образец","observations":["Запись"],"sources":["Поход"]}], {"id":opened[0]})
	await process_frame
	if journal._current != 1 or not journal._rows[1].has_focus():
		_fail("При равных заголовках должна открыться запись выдачи")
		return false
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc, true)
	esc.pressed = false
	root.push_input(esc, true)
	if closed != [true]:
		_fail("Esc должен один раз закрыть журнал")
		return false
	journal.hide()
	page.present(view.duplicate(true))
	await page.resume_journal(opened[0], "8", "81")
	if not button.has_focus() or not page._scroll.get_global_rect().encloses(button.get_global_rect()) or page._sent:
		_fail("Возврат должен показать кнопку выдачи и восстановить на ней фокус")
		return false
	for field in ["run_id", "attempt_id", "journal_id"]:
		var other := view.duplicate(true)
		other[field] = "82"
		page.present(other)
		page.resume_journal(opened[0], "8", "81")
		if button.has_focus():
			_fail("Нельзя восстановить фокус другой записи при смене " + field)
			return false
	for change in ["missing", "route", "index", "color"]:
		var incomplete := view.duplicate(true)
		match change:
			"missing": incomplete.erase("journal_link")
			"route": incomplete.journal_link.route_id = 4
			"index": incomplete.journal_link.index = 0.5
			"color": incomplete.journal_link.color = "#96caff"
		page.present(incomplete)
		button.pressed.emit()
		if button.visible or opened.size() != 1 or page._sent:
			_fail("Общий раздел без точной находки не должен открывать первую строку")
			return false
	var old := view.duplicate(true)
	old.erase("journal_id")
	page.present(old)
	button.pressed.emit()
	if button.visible or not button.accessibility_description.is_empty() or opened.size() != 1 or page._sent:
		_fail("Прежний итог без своей записи не должен наследовать действие")
		return false
	return true


func _loot(page: Receipt, view: Dictionary) -> bool:
	var slots := ["2", "3", "", "", ""]
	var alternative := {"route_id":4, "difficulty":1, "index":0}
	var loot := {"reason":"", "available":true, "reached":false, "alternatives":[alternative]}
	view.merge({"run_id":"8", "id":"8", "assignment_id":"8", "find_id":"9", "slots":slots,
		"title":"Краги", "description":"Атака +3", "quality":"Зелёные", "slot":2,
		"shape":"j", "color":"#9ce3b9", "route_id":10, "difficulty":0, "has_find":true,
		"goal_selected":true, "goal_met":false, "goal_name":"Перчатки +4",
		"continuation":{"assignment_id":"8", "attempt_id":"81", "slots":slots,
			"route_id":10, "difficulty":0, "loot":loot}})
	var calls := []
	page.remaining_requested.connect(func(): calls.append(page.remaining.duplicate(true)))
	page.present(view, "", "2")
	var reward: Label = page._overview._reward
	var jump: Button = page._overview.jump
	if (not reward.text.contains("№9 Краги · Атака +3") or not reward.text.contains("Цель не выпала · Перчатки +4")
			or page._appearance.shape != "j" or page._appearance.color != "#9ce3b9"
			or not jump.visible or jump.text != "Выбрать путь к цели" or page._sent):
		_fail("При другой выдаче рисунок должен принадлежать полученной вещи, а выбор пути исходной цели")
		return false
	jump.pressed.emit()
	jump.pressed.emit()
	if calls != [view.continuation]:
		_fail("Выбор пути должен передать только исходные условия и только один раз")
		return false
	# Возврат с карты открывает отчёт заново. Привязка прежней серии остаётся.
	loot.merge({"hero_id":"2", "preset":0})
	page.present(view, "", "2")
	if (page._sent or calls.size() != 1 or page.remaining != view.continuation
			or jump.text != "Выбрать путь к цели" or jump.tooltip_text != jump.accessibility_description
			or not jump.tooltip_text.contains("прежнем пути") or not jump.tooltip_text.contains("отдельного похода")):
		_fail("Возврат должен сохранить условия прежнего повтора и объяснение отдельного похода")
		return false
	for unavailable in [{"order":"mining"}, {"loot":{"available":false}},
			{"loot":{"alternatives":[{"route_id":10,"difficulty":0,"index":1}, {"route_id":4,"difficulty":1}]}}]:
		var other := view.duplicate(true)
		other.order = unavailable.get("order", "")
		other.continuation.loot.merge(unavailable.get("loot", {}), true)
		page.present(other, "", "2")
		if jump.text != "К оставшимся целям" or not jump.accessibility_description.is_empty() or page._sent:
			_fail("Без разрешения на отдельный поход итог не должен предлагать выбор пути")
			return false
	loot.alternatives = []
	page.present(view, "", "2")
	if jump.text != "К оставшимся целям" or not jump.accessibility_description.is_empty():
		_fail("Без другого доступного пути должна остаться прежняя кнопка")
		return false
	loot.alternatives = [alternative]
	view.continuation.attempt_id = "80"
	page.present(view, "", "2")
	if page._resume.visible or not page.remaining.is_empty():
		_fail("Разрешение другой попытки нельзя переносить в этот итог")
		return false
	view.continuation.attempt_id = "81"
	loot.reached = true
	view.merge({"goal_met":true,"title":"Перчатки","description":"Атака +4","find_id":"10",
		"shape":"k","quality":"Синие","color":"#96caff"}, true)
	page.present(view, "", "2")
	if (page._resume.visible or not reward.text.contains("Цель получена · Перчатки +4")
			or not reward.text.contains("№10 Перчатки · Атака +4") or page._appearance.shape != "k"
			or page._appearance.color != "#96caff" or not page._gear.visible or page._sent):
		_fail("Найденную цель можно осмотреть без новой отправки или применения")
		return false
	return true


func _issued(page: Receipt, view: Dictionary) -> bool:
	view.merge({"run_id":"8", "id":"8", "assignment_id":"8", "find_id":"9",
		"title":"Краги", "description":"Атака +3", "quality":"Зелёные", "slot":2,
		"goal_selected":true, "goal_met":false, "has_find":true})
	page.present(view)
	var reward: Label = page._overview._reward
	if not reward.text.contains("№9 Краги · Атака +3") or not reward.text.contains("Цель не выпала"):
		_fail("Итог должен показывать выданную вещь даже при несовпадении с целью")
		return false
	view.income = {"cycles":"2","wins":"2","losses":"0","gold":"10","metal":"0","auto_metal":"0",
		"loot":"2","kept":"2","salvaged":"0","targets":"1","recent_ids":["9","7"],"members":[]}
	page.present(view)
	if (not reward.text.ends_with("Последний поход · +5 золота · №9 Краги · Цель не выпала")
			or not reward.tooltip_text.contains("№9 Краги · Атака +3") or page._sent):
		_fail("Цель из прошлой попытки серии не должна заменять последнюю выдачу")
		return false
	return true


func _shield(page: Receipt, view: Dictionary) -> bool:
	view.merge({"run_id":"8", "id":"8", "cycle":2})
	view.members[0].actor_id = 0
	view.members[1].actor_id = 101
	view.last_room = {"run_id":"8", "attempt_id":"81", "cycle":2, "members":[
		{"hero_id":"2", "name":"А", "actor_id":0, "room":2},
		{"hero_id":"3", "name":"А", "actor_id":101, "room":2}],
		"battle":{"room":2, "ticks":77, "volley_hits":[
			{"actor_id":0, "action_id":5, "tick":16, "victim_id":1,
				"damage":8, "hp":12, "shield_loss":0, "shield":0},
			{"actor_id":0, "action_id":5, "tick":16, "victim_id":2,
				"damage":4, "hp":16, "shield_loss":4, "shield":0}],
			"volley_remaining":[{"id":2,"hp":16,"shield":36},{"id":1,"hp":12,"shield":0}]}}
	page.present(view)
	page._overview.jump.pressed.emit()
	var panel := page._volley
	var text := panel._columns[1].get_parsed_text()
	if (page._person != 0 or not panel._stamp.visible or panel._stamp.texture == null
			or not text.contains("Цель №2 · щит −4 → 0 · Щит разбит")
			or text.contains("Цель №1 · щит −0 → 0 · Щит разбит")
			or not text.contains("щит 36") or not text.contains("действие №5")):
		_fail("Раскол должен остаться у цели второго контакта до восстановления защиты")
		return false
	if not _return_to_author(page, 0, "Зал 2 · шаг 16 · залп по цели №2"):
		return false
	if panel._stamp.texture != null or not panel._back.accessibility_description.is_empty():
		_fail("При выходе разбор должен отпустить знак и описание удара")
		return false
	for field in ["shield_loss", "action_id", "attempt_id"]:
		var stale := view.duplicate(true)
		if field == "attempt_id":
			stale.last_room.attempt_id = "80"
		else:
			stale.last_room.battle.volley_hits[1].erase(field)
		page.present(stale)
		page._overview.jump.pressed.emit()
		if panel.visible or page._overview._personal.text.contains("щит разбит") or page._sent:
			_fail("Неполный или чужой контакт не должен открывать разбор при утрате " + field)
			return false
	return true


# Модель по arena/volley_tests.rs. Две потери по 6, у второй цели
# осталось 3 ОЗ. Примерка для подтверждения факта не нужна.
func _sweep_credit(page: Receipt, sample: Dictionary) -> bool:
	sample.merge({"run_id":"8","id":"8","cycle":2,"route_id":1,"difficulty":0,"slots":["2","","3","",""]})
	sample.members[0].actor_id = 0
	sample.members[1].actor_id = 101
	var pair := {"hero_id":"2","attempt_id":"81","room":1,"hits":[]}
	for target in [1,2]:
		pair.hits.append({"actor_id":0,"action_id":5,"tick":76,"victim_id":target,
			"damage":6,"hp":0 if target == 1 else 3,"shield_loss":0,"shield":0})
	sample.action_room = {"run_id":"8","attempt_id":"81","cycle":2,"members":[
		{"hero_id":"2","room":1,"name":"А","actor_id":0,"useful":{"sweep":1},"mastery":{"sweep":1}},
		{"hero_id":"3","room":1,"name":"А","actor_id":101}],
		"battle":{"room":1,"ticks":100,"sweep_pair":pair,"volley_hits":[
			{"actor_id":0,"action_id":1,"tick":16,"victim_id":1,"damage":16,"hp":6,"shield_loss":0,"shield":0}]}}
	var view: Dictionary = JSON.parse_string(JSON.stringify(sample))
	page.present(view)
	page._pick_person(1)
	page._overview.jump.pressed.emit()
	var quote := "Один взмах — две отметины"
	var text: String = page._volley._columns[0].get_parsed_text()
	if (page._person != 0 or text.count(quote) != 1 or text.count("мастерство Размаха +1") != 1
			or not text.contains("Вторая цель №2 · здоровье −6 → 3")):
		_fail("Один подтверждённый Размах должен объяснить один зачёт у его автора")
		return false
	if not _return_to_author(page, 0, quote):
		return false
	for key in ["second", "action", "mastery", "multiple"]:
		var other := view.duplicate(true)
		var room: Dictionary = other.action_room
		var second: Dictionary = room.battle.sweep_pair.hits[1]
		var author: Dictionary = room.members[0]
		match key:
			"second":
				second.damage = 0
			"action":
				second.action_id = 6
			"mastery":
				author.erase("mastery")
			"multiple":
				author.useful.sweep = 2
				author.mastery.sweep = 2
		var fact := Episodes.fact(other, other.members[0], true)
		var line: String = fact.get("line", "")
		if line.contains(quote) or (key == "multiple" and not line.contains("за весь зал")):
			_fail("Нельзя приписывать отдельный зачёт по неполному основанию · " + key)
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
	hits[0].damage = 8
	var pair := {"room":2, "hero_id":"3", "attempt_id":"81", "hits":hits}
	var prior := {"hero_id":"3", "name":"А", "actor_id":101, "room":2,
		"useful":{"sweep":1}, "mastery":{"sweep":1}}
	view.last_room = {"run_id":"8", "attempt_id":"81", "cycle":2, "members":[
		{"hero_id":"2", "name":"А", "actor_id":0, "room":2}, prior],
		"battle":{"room":2, "ticks":77, "volley_hits":[{"actor_id":101, "action_id":1,
			"tick":16, "victim_id":1, "damage":16, "hp":16, "shield_loss":0, "shield":0}], "sweep_pair":pair}}
	page.present(view)
	var line := "Зал 2 · шаг 76 · Размах ×1 · две цели −8 и −5 ОЗ (всего 13)"
	var summary: Label = page.get_node("%Battle/Summary")
	if page._person != 0 or summary.text.contains(line) or not page._overview._personal.text.ends_with(line):
		_fail("Личный факт должен принадлежать автору, даже когда выбран его тёзка")
		return false
	page._overview.jump.pressed.emit()
	if page._person != 1 or summary.text.count(line) != 1 or page._sent:
		_fail("Два попадания одного действия должны дать одну строку с одним зачётом")
		return false
	if not _return_to_author(page, 1, line):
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
	hits[0].damage = 11
	prior.useful.sweep = 2
	prior.mastery.sweep = 2
	if Episodes.personal(view, hero) != line.replace("−8", "−11").replace("13)", "16)"):
		_fail("Другой Размах в зале не должен удвоить зачёт первого")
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
	if Episodes.personal(view, hero) != "Зал 3 · «Защитный удар» · в блоке героя 2":
		_fail("Поглощение должно показываться у получателя без второго зачёта")
		return false
	return true


func _transferred(page: Receipt, view: Dictionary) -> bool:
	view.merge({"run_id":"8", "id":"8", "cycle":2})
	view.review_hero = "3"
	var owner: Dictionary = view.members[0]
	owner.actor_id = 0
	view.members[1].actor_id = 101
	owner.first_brace = {"run_id":"8", "attempt_id":"81", "cycle":2, "room":1, "ticks":101,
		"hero_id":"2", "block":{"actor_id":0, "tick":76, "action_id":5, "counter_id":6,
		"blocked_at":80, "absorbed":2, "victim_id":"3"}}
	view.action_room = {"run_id":"8","attempt_id":"81","cycle":2,
		"battle":{"room":1,"ticks":101,"volley_hits":[{"actor_id":0, "action_id":1, "tick":16,
			"victim_id":1,"damage":16,"hp":8,"shield_loss":0,"shield":0}]},
		"members":[{"hero_id":"2","name":"А","actor_id":0,"room":1,"hero_hp":11},
			{"hero_id":"3","name":"А","actor_id":101,"room":1,"hero_hp":23}]}
	var line := "Зал 1 · Защитный удар ×1 · шаг 76 → 80 · блок 2 для №3"
	page.present(view)
	if page._overview._personal.text != "№2 А   ·   " + line or not Episodes.personal(view, view.members[1]).is_empty():
		_fail("Переданная защита должна назвать автора и получателя отдельно от контакта в финале")
		return false
	page._overview.jump.pressed.emit()
	if page._person != 0 or page.get_node("%Battle/Summary").text.count(line) != 1 or page._sent:
		_fail("Карточка должна открыть один факт автора защиты")
		return false
	if not _return_to_author(page, 0, line + "\nЗдоровье в конце зала · 11"):
		return false
	view.action_room.cycle = 1
	page.present(view)
	page._overview.jump.pressed.emit()
	if page._volley.visible or not page._tabs[0].has_focus():
		_fail("Чужой зал должен оставить игрока в личном итоге")
		return false
	var wrong := {"counter_id":5, "actor_id":101, "victim_id":"4", "blocked_at":75, "absorbed":0}
	for key in wrong:
		var changed := view.duplicate(true)
		changed.members[0].first_brace.block[key] = wrong[key]
		if not Episodes.personal(changed, owner).is_empty():
			_fail("Несовпадение блока не должно подтверждать личный приём " + key)
			return false
	view.cycle = 3
	if not Episodes.personal(view, owner).is_empty():
		_fail("Блок прошлого похода не должен попасть в итог следующего")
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


func _pressure_pair(page: Receipt, source: Dictionary) -> bool:
	source.run_id = "81"
	source.review_hero = "3"
	source.slots = ["2", "3", "", "", ""]
	source.battle.damage_taken = 5
	var owner: Dictionary = source.members[1]
	owner.damage_taken = 4
	owner.facts = {"simultaneous_loss":4}
	owner.threat_report = {
		"pressure":{"contacts":2,"hp_loss":4,"blocked":0,"interrupted":0},
		"heavy":{"contacts":0,"hp_loss":0,"blocked":0,"interrupted":0},
		"flank":{"contacts":0,"hp_loss":0,"blocked":0,"interrupted":0}}
	var view: Dictionary = JSON.parse_string(JSON.stringify(source))
	var summary := page._overview
	page.present(view)
	var label: Label = summary._personal
	if (summary._pair_width <= 0 or not label.text.begins_with("№3 А")
			or not label.text.ends_with("удары по герою совпали в зале 3")
			or label.accessibility_name != label.text or label.text.contains("Потери от")
			or page.get_node("%Battle/Summary").text.count("Потери от одновременных ударов · 4") != 1):
		_fail("Личный итог должен отметить получателя и оставить сумму только в подробностях")
		return false
	for change in ["hero", "group", "attempt", "zero", "mixed"]:
		var other: Dictionary = view.duplicate(true)
		match change:
			"hero":
				other.review_hero = "2"
				other.battle.moment.hero_id = "2"
				other.battle.moment.actor_id = 0
			"group":
				other.slots[0] = "1"
			"attempt":
				other.attempt_id = "82"
				other.members[1].erase("facts")
			"zero":
				other.members[1].facts.simultaneous_loss = 0
			"mixed":
				other.members[1].threat_report.pressure.contacts = 1
				other.members[1].threat_report.heavy.contacts = 1
		page.present(other)
		var expected := "№2 А" if change == "hero" else "№3 А"
		if (summary._pair_width != 0 or not label.text.begins_with(expected)
				or label.text.contains("совпали") or label.accessibility_name != label.text):
			_fail("Итог должен очищать отметку без подтверждения · " + change)
			return false
		page.present(view)
	return true


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
