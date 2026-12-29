extends SceneTree

const Runs := preload("res://studio/runs.gd")
const Reports := preload("res://studio/reports.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var reports := Reports.new()
	root.add_child(reports)
	var row: Dictionary = JSON.parse_string("""{"id":"7","assignment_id":"7","attempt_id":"9",
		"slots":["1","","","",""],"room":1,"title":"Путь","paused":true,"away":true,"repeat":false,
		"stop_reason":"На момент остановки условие по средствам было выполнено.",
		"until_focus":"watch","series_focus":{"id":"watch","title":"Условие","funded":false,
		"selected":false,"missing":{"gold":8,"metal":1}}}""")
	var task := Runs._assignment(row,{"id":"other","title":"Другая"})
	reports.update_rows([], [row])
	reports.open()
	var ok := task.contains("Цель серии · Условие") and task.contains("Закреплено отдельно · Другая")
	if reports._actions.is_empty():
		ok = false
	else:
		var b: Button = reports._actions[0]
		ok = ok and b.text.contains("При остановке хватало") and b.accessibility_description.contains("8 зол. / 1 мет.")
	row.until_focus = "other"
	ok = ok and Runs.series_goal(row).is_empty()
	row.until_focus = "watch"
	row.series_focus.missing.gold = 0.5
	ok = ok and Runs.series_goal(row).is_empty()
	reports.free()
	if ok:
		print("GL_SERIES_STATUS_OK")
	else:
		push_error("Условие серии и достаточность при остановке должны отличаться от текущей отметки")
	quit(0 if ok else 1)
