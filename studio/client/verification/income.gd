extends SceneTree

const Receipt := preload("res://r02/receipt/receipt.tscn")
const Reports := preload("res://studio/reports.gd")
const Bag := preload("res://r02/bag/bag.gd")


func _initialize() -> void:
	_check.call_deferred()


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
