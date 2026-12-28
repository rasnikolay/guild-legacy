extends SceneTree

const Comparison := preload("res://r02/map/comparison.gd")
const TEAM := ["1", "2", "", "", ""]
const ROAD := {"id":9, "difficulty":0, "title":"Путь", "condition":"normal", "key":"fresh"}
const HERO := {"id":"2", "name":"А"}
const PASSIVES := ["Стойкость", "Защита строя"]


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var page := Comparison.new()
	root.add_child(page)
	var calls: Array[Dictionary] = []
	page.requested.connect(func(command: Dictionary): calls.append(command))
	var home := {"heroes":[{"id":"1","name":"А"}, HERO]}
	var rows: Array = []
	for i: int in 2:
		rows.append({"preset":i, "name":"Набор", "reason":"", "skills":"", "items":[],
			"matches_current":i == 0, "role":{"title":"Мечник", "effect":"Общее описание"},
			"automatic":"Мощный удар", "passive":PASSIVES[i],
			"preview":{"max_hp":40, "group":8, "shielded":8, "opening":{"targets":2, "shield":0}}})
	var view: Dictionary = JSON.parse_string(JSON.stringify({"route_id":9, "difficulty":0,
			"hero_id":"2", "room":1, "sets":rows}))
	page.open(ROAD, TEAM, HERO, 1, "", false, false, false, home)
	if not page.receive(view, "", TEAM) or not page._heading.text.contains("№2 А"):
		_fail("Сравнение должно сохранить номер выбранного тёзки")
		return
	for i: int in 2:
		var column: RichTextLabel = page._columns[i]
		var text: String = column.get_parsed_text()
		if (not text.contains("Мечник\nСам выберет · Мощный удар\nПассивно · " + PASSIVES[i])
				or text.contains(PASSIVES[1 - i]) or text.contains("Общее описание")
				or text.contains("Как сейчас") != (i == 0)):
			_fail("При одинаковой роли каждый набор должен показывать собственное условие")
			return
		column.grab_focus()
		if not column.has_focus() or page.return_preset != i or not page._back.text.begins_with("К набору №%d" % (i + 1)):
			_fail("Фокус должен возвращать к выбранному набору")
			return
	page.leave()
	if calls.size() != 1 or calls[0].op != "compare_sets" or calls[0].hero_id != "2" or page.return_preset != 1:
		_fail("Выбор колонки не должен применять набор")
		return
	view.sets[0].erase("automatic")
	view.sets[0].erase("passive")
	view.sets[1].reason = "Недоступно"
	view.sets[1].erase("preview")
	page.open(ROAD, TEAM, HERO, 1, "", false)
	if not page.receive(view, "", TEAM):
		_fail("Старое сравнение должно открываться без новых полей")
		return
	for column: RichTextLabel in page._columns:
		var text: String = column.get_parsed_text()
		if not text.contains("Общее описание") or text.contains("Пассивно") or text.contains("Сам выберет"):
			_fail("Без подтверждения нельзя оставлять прогноз предыдущего выбора")
			return
	print("GL_COMPARISON_CHOICE_OK")
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
