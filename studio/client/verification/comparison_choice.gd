extends SceneTree

const Comparison := preload("res://r02/map/comparison.gd")
const TEAM := ["1", "2", "", "", ""]
const ROAD := {"id":9, "difficulty":0, "title":"Путь", "condition":"normal", "key":"fresh"}
const HERO := {"id":"2", "name":"А"}
const AUTOMATIC := "По готовности · Мощный удар, Защитный удар по одной цели. Резерв 1 раз за зал · Размах при 2+ врагах"
const BASIC := "По готовности · Мощный удар, Защитный удар по одной цели"
const PASSIVES := ["Защита строя · при одновременных ударах по герою −1 к остатку каждого", "Стойкость · +5 здоровья"]
const REFUSAL := "Сначала сохраните снаряжение."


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
			"matches_current":i == 0, "role":{"title":"Защитник", "effect":"Общее описание"},
			"automatic":AUTOMATIC, "passive":PASSIVES[i],
			"preview":{"max_hp":40, "group":8, "shielded":8, "opening":{"targets":2, "shield":0}}})
	var view: Dictionary = JSON.parse_string(JSON.stringify({"route_id":9, "difficulty":0,
			"hero_id":"2", "room":1, "sets":rows}))
	page.open(ROAD, TEAM, HERO, 1, "", false, false, false, home)
	if not page.receive(view, "", TEAM) or not page._heading.text.contains("№2 А"):
		_fail("Сравнение должно сохранить номер выбранного тёзки")
		return
	# Narrowest viewport when both action rows are present. Keep the fixture
	# independent of their unrelated eligibility checks.
	for panel: RichTextLabel in page._columns:
		panel.size.y = 330 - 52
	await process_frame
	for i: int in 2:
		var column: RichTextLabel = page._columns[i]
		var text: String = column.get_parsed_text()
		var expected: String = "Защитник\nСам выберет · " + AUTOMATIC + "\nПассивно · " + PASSIVES[i]
		if (not text.contains(expected) or not column.accessibility_description.contains(expected)
				or not column.accessibility_description.contains("Отличается пассивное умение.")
				or column.accessibility_description.contains("Отличается автоматический выбор.")
				or not column.accessibility_name.begins_with("№2 А · набор %d" % (i + 1))
				or text.contains(PASSIVES[1 - i]) or text.contains("Общее описание")
				or text.contains("Как сейчас") != (i == 0)):
			_fail("При одинаковой роли каждый набор должен показывать собственное условие")
			return
		# The blank paragraph following the passive must already be visible.
		if column.get_visible_paragraph_count() < 5 or column.get_v_scroll_bar().value > 0.0:
			_fail("Условие и резерв должны помещаться без прокрутки")
			return
		column.grab_focus()
		if not column.has_focus():
			_fail("Колонка %d должна получить фокус" % (i + 1))
			return
		if page.return_preset != i:
			_fail("После разбора JSON выбран набор %d вместо %d" % [page.return_preset, i])
			return
		if not page._back.text.begins_with("К набору №%d" % (i + 1)):
			_fail("Подпись возврата должна соответствовать выбранному набору")
			return
	page.leave()
	if calls.size() != 1 or calls[0].op != "compare_sets" or calls[0].hero_id != "2" or page.return_preset != 1:
		_fail("Выбор колонки не должен применять набор")
		return
	view.sets[1].automatic = BASIC
	view.sets[1].passive = PASSIVES[0]
	page.open(ROAD, TEAM, HERO, 1, "", false)
	if not page.receive(view, "", TEAM):
		_fail("Нужно открыть сравнение с одинаковым пассивным умением")
		return
	for i: int in 2:
		var details: String = page._columns[i].accessibility_description
		var choice: String = AUTOMATIC if i == 0 else BASIC
		if (not details.contains("Сам выберет · " + choice + "\nПассивно · " + PASSIVES[0])
				or not details.contains("Отличается автоматический выбор.")
				or details.contains("Отличается пассивное умение.")):
			_fail("Если совпадает пассивное умение, должен отличаться только автоматический выбор")
			return
	page.leave()
	view.sets[0].erase("automatic")
	view.sets[0].erase("passive")
	view.sets[1].reason = REFUSAL
	view.sets[1].role = null
	view.sets[1].erase("automatic")
	view.sets[1].erase("passive")
	view.sets[1].erase("preview")
	page.open(ROAD, TEAM, HERO, 1, "", false)
	if not page.receive(view, "", TEAM):
		_fail("Старое сравнение должно открываться без новых полей")
		return
	if (not page._columns[0].get_parsed_text().contains("Общее описание")
			or not page._columns[1].get_parsed_text().contains(REFUSAL)
			or not page._columns[1].accessibility_description.contains(REFUSAL)):
		_fail("Прежнее описание и причина отказа должны остаться в своих колонках")
		return
	for column: RichTextLabel in page._columns:
		var text: String = column.get_parsed_text() + column.accessibility_description
		if text.contains("Пассивно") or text.contains("Сам выберет") or text.contains("Отличается"):
			_fail("Без подтверждения нельзя оставлять прогноз предыдущего выбора")
			return
	print("GL_COMPARISON_CHOICE_OK")
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
