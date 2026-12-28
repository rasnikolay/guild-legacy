extends SceneTree

const Home := preload("res://studio/home.gd")
const Runs := preload("res://studio/runs.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var host := Control.new()
	root.add_child(host)
	var yard := Runs.new()
	yard.mount(host, false)
	var rows := []
	for i in 3:
		rows.append({"id":str(21 + i), "slots":[str(i + 1), "", "", "", ""], "scene_id":0,
			"room":i + 1, "title":"Путь", "speed":[1, 2, 4][i], "paused":i == 1, "away":i != 2})
	rows[0].slots[4] = "4"
	var data := {"runs":rows, "hero_id":"4", "heroes":[{"id":"4", "name":"А"}, {"id":"1", "name":"А"},
		{"id":"2", "name":"Б"}, {"id":"3", "name":"В"}], "tempo":{"new_speed":2, "cleared_speed":4}}
	yard.present(data)
	if not yard._names[0].text.contains("[№4 · А (место 5)]") or not yard.buttons[0].text.contains("зал 1/3"):
		_fail("При одинаковых именах отряд должен показывать выбранное место и зал")
		return
	if Runs._party(["4","1"], {"4":"А","1":"А"}, "4") != "[№4 · А (место 1)]   ·   №1 · А (место 2)":
		_fail("При перестановке тёзок номер героя должен сохраниться")
		return
	var caption := Home._pace_caption(data)
	if not caption.contains("сейчас 2 · после закрытия 1") or not caption.contains("новое ×2 · пройденное ×4"):
		_fail("Пауза должна исключать отряд из движения без изменения настроек старта")
		return
	rows[2].erase("away")
	if Home._pace_caption(data).contains("после закрытия"):
		_fail("Пропуск разрешения не должен подменяться отказом")
		return
	data.storage_hold = true
	if Home._pace_caption(data).contains("сейчас"):
		_fail("При остановке сохранения нельзя показывать движение отрядов")
		return
	data.storage_hold = false
	var seen := []
	yard.observe.connect(func(id: String): seen.append(id))
	yard.buttons[0].button_down.emit()
	rows.remove_at(0)
	yard.present(data)
	yard.buttons[0].pressed.emit()
	if not seen.is_empty() or yard._names[0].text != "Б" or not yard._names[2].text.is_empty():
		_fail("После смены назначения старое нажатие не должно открывать другой поход")
		return
	yard.buttons[0].button_down.emit()
	yard.buttons[0].pressed.emit()
	if seen != ["22"]:
		_fail("Новое нажатие должно открыть только показанный поход")
		return
	print("yard_runs OK")
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
