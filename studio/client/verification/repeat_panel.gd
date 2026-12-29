extends SceneTree

const Continuation := preload("res://r02/map/continuation.gd")
const History := preload("res://r02/map/cycle_history.gd")
const Navigator := preload("res://r02/map/navigator.gd")
const PanelScript := preload("res://r02/map/repeat_panel.gd")
var _calls: Array[bool] = []
var _goals: Array[String] = []


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var panel := PanelScript.new()
	root.add_child(panel)
	panel.started.connect(func(away: bool, goal: String):
		_calls.append(away)
		_goals.append(goal)
	)
	var route := {"title":"Путь", "condition":"normal", "repeat_condition":"Победа",
		"repeat_reason":"Нужна победа", "loot":[{"name":"Щит", "chance":"15 %"}]}
	panel.open(route, ["А"], 0, true)
	panel._start.pressed.emit()
	if not _calls.is_empty() or not panel._details.text.contains("Нужна победа"):
		push_error("При запрете повтора должна быть причина без отправки")
		quit(1)
		return
	route.repeat_reason = ""
	panel.open(route, ["А"], 0, true)
	panel._away.button_pressed = true
	panel.cancel()
	panel.open(route, ["А"], 0, true)
	if panel._away.button_pressed or not panel._details.text.contains("Щит · 15 %"):
		push_error("После отмены должно сохраниться описание цели без разрешения перерыва")
		quit(1)
		return
	panel._start.pressed.emit()
	panel._start.pressed.emit()
	panel.open(route, ["А"], 0, true)
	panel._away.button_pressed = true
	panel._start.pressed.emit()
	if _calls != [false, true]:
		push_error("Отправка должна учитывать только явный выбор и не повторяться")
		quit(1)
		return
	var node := {"id":"training", "title":"Тренировка", "ready":true, "funded":false, "selected":false}
	panel.open(route, ["А"], 0, true, true, {}, node)
	panel._until.button_pressed = true
	panel._start.pressed.emit()
	panel.open(route, ["А"], 0, true, true, {}, node)
	panel._start.pressed.emit()
	if _goals != ["", "", "training", ""] or _calls != [false, true, false, false]:
		push_error("Остановка по цели должна быть независима от перерыва и действовать только для выбранной серии")
		quit(1)
		return
	var choice := {"hero_id":"2", "id":"relay"}
	var marks := [{"caption":"А", "goal":choice, "reason":""},
		{"caption":"Б", "goal":{"hero_id":"1", "id":"rally"}, "reason":"Уже достигнут"}]
	panel.open(route, ["А", "Б"], 0, true, true, {}, node, marks)
	if not panel._back.has_focus():
		push_error("Открытие условий должно переводить фокус на отмену")
		quit(1)
		return
	if not panel.personal_goal().is_empty() or not panel.personal.is_item_disabled(2):
		push_error("Личная цель должна выбираться явно и только для доступного рубежа")
		quit(1)
		return
	panel.personal.select(1)
	if panel.personal_goal() != choice:
		push_error("Личная цель должна сохранять ID героя и рубежа")
		quit(1)
		return
	panel.cancel()
	panel.open(route, ["А", "Б"], 0, true, true, {}, node, marks)
	if not panel.personal_goal().is_empty():
		push_error("Отмена должна сбросить личное условие серии")
		quit(1)
		return
	var rooms := [{"room":1,"targets":0,"sweep_excluded":"volley_end"},
		{"room":2,"targets":0,"sweep_excluded":"volley_end"},
		{"room":3,"targets":1,"sweep_excluded":"single_target"}]
	if not Navigator.sweep_excluded(rooms) or Navigator.sweep_excluded(rooms.slice(1)) or Navigator.sweep_excluded([rooms[0], rooms[0], rooms[2]]):
		push_error("Предупреждение требует трёх разных залов с причиной")
		quit(1)
		return
	rooms[1] = {"room":2, "targets":2}
	if Navigator.sweep_excluded(rooms):
		push_error("При двух целях нельзя исключать зачёт")
		quit(1)
		return
	marks[0].warning = "Проверьте состав"
	panel.open(route, ["А", "Б"], 0, true, false, {}, node, marks)
	panel.personal.select(1)
	panel.personal.item_selected.emit(1)
	if panel._start.disabled or not panel._details.text.begins_with(marks[0].warning) or not panel._details.text.contains("Находка не завершает повтор"):
		push_error("Предупреждение не должно менять условия и блокировать отправку")
		quit(1)
		return
	panel.personal.select(0)
	panel.personal.item_selected.emit(0)
	if panel._details.text.contains(marks[0].warning) or not panel.personal_goal().is_empty():
		push_error("При снятии условия должно исчезнуть предупреждение")
		quit(1)
		return
	route.key = "plain"
	route.loot[0].goal_key = "fresh"
	var slots := ["2", "", "", "1", ""]
	var source := {"assignment_id":"7", "attempt_id":"11", "route_id":1, "difficulty":0, "slots":slots,
		"personal":{"hero_id":"2", "id":"relay", "available":true, "reached":false, "reason":"",
			"missing_level":0, "missing_uses":2, "keep_target":true},
		"loot":{"name":"Щит", "available":true, "reached":false, "reason":""}}
	var retry := {"attempt_id":"11", "slots":slots, "route_id":1, "difficulty":0, "continuation":source, "goal_key":"fresh"}
	var old := source.duplicate(true)
	old.assignment_id = "6"
	if Continuation.same_source(old, retry, Vector2i(1,0), slots) or not Continuation.same_source(source, retry, Vector2i(1,0), slots):
		push_error("Прежняя кнопка должна отклоняться при смене назначения")
		quit(1)
		return
	var options := Continuation.choices(retry, route, marks)
	panel.open_remaining(route, ["А", "Б"], source, options)
	if not panel._start.disabled or panel._until.visible or panel._away.button_pressed:
		push_error("Продолжение требует отдельного выбора условия")
		quit(1)
		return
	panel.personal.select(1)
	panel.personal.item_selected.emit(1)
	var first := Continuation.departure(source, options[0], false)
	var second := Continuation.departure(source, options[1], false)
	if panel._start.disabled or first.until_personal != choice or first.key != "fresh" or second.has("until_personal") or second.key != "fresh" or second.continuation_id != "7":
		push_error("Защита находки и остановка по ней должны различаться")
		quit(1)
		return
	source.personal.keep_target = false
	if Continuation.choices(retry, route, marks)[0].key != "plain":
		push_error("Без защиты нужен ключ маршрута")
		quit(1)
		return
	panel.cancel()
	var history := {"matched":true, "groups":[{"elapsed_units":"480","active_units":"240","title":"А",
		"cycles":"1","wins":"1","losses":"0","gold":"6","metal":"0","loot":"1","members":[]}]}
	var summary := History.describe(history, "Прогноз")
	history.matched = false
	if not summary.contains("с паузами · 2 с") or not summary.contains("Активное время отряда · 1 с") or History.describe(history, "Прогноз").contains("Активное время"):
		push_error("Активное время должно быть отдельно от общего и только при совпадении")
		quit(1)
		return
	print("GL_UI_REPEAT_PANEL_OK")
	quit(0)
