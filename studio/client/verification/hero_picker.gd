extends SceneTree

const Picker := preload("res://r02/hero_picker.gd")
var _calls: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var host := Control.new()
	root.add_child(host)
	var home := {"hero_id":"1", "heroes":[
		{"id":"1","name":"А","level":"4","attack":"5","health":"30","busy_reason":"В походе"},
		{"id":"9007199254740993","name":"А","level":"2","attack":"6","health":"35","busy_reason":""}]}
	for page in ["home", "progress", "gear", "bag"]:
		var picker := Picker.new()
		picker.mount(host, Rect2(0, 0, 360, 48), page)
		picker.requested.connect(func(request: Dictionary): _calls.append(request))
		picker.present(home)
		picker.item_selected.emit(1)
		if _calls.is_empty() or _calls.pop_back() != {"op":"select_hero","id":home.heroes[1].id,"page":page}:
			push_error("Выбор должен передавать точный ID и текущую страницу")
			quit(1)
			return
		if picker.current.id != "1" or not picker.tooltip_text.contains("В походе"):
			push_error("До ответа сравнение должно относиться к прежнему герою")
			quit(1)
			return
		picker.queue_free()
	quit(0)
