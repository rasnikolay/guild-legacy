extends SceneTree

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
	quit(0)
