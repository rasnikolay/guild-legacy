extends SceneTree

const Receipt := preload("res://r02/receipt/receipt.tscn")
const Reports := preload("res://studio/reports.gd")
const Bag := preload("res://r02/bag/bag.gd")


func _initialize() -> void:
	if "current_run" in OS.get_cmdline_user_args():
		_current_run.call_deferred()
	else:
		_check.call_deferred()


func _current_run() -> void:
	var receipt = Receipt.instantiate()
	root.add_child(receipt)
	# У действующего назначения нет run_id. Счётчики и номера приходят строками.
	var first: Dictionary = JSON.parse_string("""{
		"id":"7","assignment_id":"7","attempt_id":"7","cycle":1,"title":"Путь",
		"room":1,"speed":2,"difficulty":0,"paused":true,"away":true,"repeat":true,
		"slots":["2","","","",""],"goal_selected":true,"goal_name":"Перчатки +3",
		"away_seconds":"0","last_away_seconds":"0","last_away_units":"120","stop_reason":"",
		"income":{"cycles":"0","wins":"0","losses":"0","gold":"0","metal":"0","auto_metal":"0",
			"loot":"0","salvaged":"0","kept":"0","targets":"0","recent_ids":[],
			"members":[{"hero_id":"2","name":"А","xp":"0","mastery":null}]}
	}""")
	var other: Dictionary = first.duplicate(true)
	other.merge({"id":"8","assignment_id":"8","attempt_id":"10","cycle":2,"speed":4,
		"slots":["","","3","",""],"goal_selected":false,"goal_name":null,"paused":false,
		"away":false,"repeat":false,"stop_reason":"Повтор выключен.","away_seconds":"6",
		"last_away_seconds":"1","last_away_units":"240"}, true)
	other.income.merge({"cycles":"1","wins":"1","gold":"7","loot":"1","kept":"1","recent_ids":["12"],
		"members":[{"hero_id":"3","name":"А","xp":"40","mastery":null}]}, true)
	var label: Label = receipt.income._totals
	receipt.present(first, "", "2", true)
	var before: String = label.text
	if (not before.contains("120/240 с") or not before.contains("№2 · поход №7 · первый поход ещё не завершён")
			or not before.contains("Перчатки +3") or not before.contains("▶ ×2") or not before.contains("АФК тоже ждёт")):
		push_error("До первого итога должны быть видны учтённое время и способ продолжения этого отряда")
		quit(1)
		return
	receipt.present(other, "", "2", true)
	if (not label.text.contains("№3 · поход №10") or not label.text.contains("Золото +7")
			or not label.text.contains("После закрытия игры этот отряд не продвинется")
			or label.text.contains("Перчатки") or label.text.contains("▶") or label.text.contains("первый поход")):
		push_error("Другой отряд должен показать свои условия и доход серии без цели и паузы соседа")
		quit(1)
		return
	receipt.present(first, "", "2", true)
	if label.text != before:
		push_error("Повторное открытие должно сохранить сводку без накопления")
		quit(1)
		return
	first.erase("away")
	receipt.present(first, "", "2", true)
	if label.text.contains("АФК") or label.text.contains("После закрытия") or not label.text.contains("120/240 с"):
		push_error("Старый снимок должен сохранить время без предположений о режиме")
		quit(1)
		return
	print("GL_CURRENT_RUN_OK")
	quit(0)


func _check() -> void:
	var receipt = Receipt.instantiate()
	root.add_child(receipt)
	var tally := {"cycles":"2", "wins":"2", "losses":"0", "gold":"10", "metal":"7", "auto_metal":"3",
		"loot":"2", "salvaged":"1", "kept":"1", "targets":"0",
		"recent_ids":["9007199254740993", "9007199254740995"],
		"members":[{"hero_id":"2","name":"А","xp":"50","mastery":{"cover":"3"}},
			{"hero_id":"3","name":"Б","xp":"50","mastery":null}]}
	var row := {"id":"7","cycle":3,"title":"Путь","room":2,"speed":4,"difficulty":0,"paused":true,
		"income":tally,"away_seconds":"28800","stop_reason":"Предел перерыва"}
	receipt.present(row, "", "2", true)
	var summary = receipt.income
	if receipt.get_node("%Outcome").text != "Поход на паузе" or not summary._totals.text.contains("8 ч 00 мин") or not summary._totals.text.contains("Металл +7, в том числе за разбор +3"):
		push_error("При лимите сводка должна показать паузу и включённый в общий металл разбор")
		quit(1)
		return
	if not summary._people.text.contains("Прикрытие +3") or not summary._people.text.contains("Прирост мастерства не записан"):
		push_error("Отсутствующее начальное владение нельзя считать нулевым приростом")
		quit(1)
		return
	var reports := Reports.new()
	root.add_child(reports)
	reports.update_rows([], [row])
	reports.mark(row.id)
	if reports.update_rows([], [row]).contains("новый"):
		push_error("Прочитанный цикл не должен повторно увеличивать счётчик")
		quit(1)
		return
	tally.cycles = "3"
	if not reports.update_rows([], [row]).contains("новый"):
		push_error("С новым циклом того же назначения должна появиться непросмотренная сводка")
		quit(1)
		return
	var early := row.duplicate(true)
	early.income.cycles = "0"
	early.stop_reason = ""
	early.away_seconds = "0"
	early.last_away_seconds = "0"
	early.last_away_units = "120"
	reports.update_rows([], [early])
	if not reports.has_rows():
		push_error("Короткий перерыв должен быть виден до первой победы")
		quit(1)
		return
	row.last_away_seconds = "3"
	row.last_away_units = "720"
	receipt.present(row, "", "2", true)
	if not summary._totals.text.contains("Последний перерыв · 0 ч 00 мин 03 с") or not summary._totals.text.contains("Все перерывы серии · 8 ч"):
		push_error("Сводка должна различать последний перерыв и сумму серии")
		quit(1)
		return
	var bag := Bag.new()
	root.add_child(bag)
	bag.open_recent(summary.recent)
	if not bag._matches({"id":"9007199254740993","name":"А"}) or bag._matches({"id":"9007199254740994","name":"А"}):
		push_error("Фильтр похода должен различать одноимённые вещи по строковому номеру")
		quit(1)
		return
	receipt.present({"won":false, "room":1, "steps":"5", "seconds":"0,1 с"})
	if summary.visible or not summary.recent.is_empty():
		push_error("Обычный итог не должен наследовать накопления прошлого просмотра")
		quit(1)
		return
	quit(0)
