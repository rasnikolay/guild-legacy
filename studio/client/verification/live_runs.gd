extends SceneTree

const Runs := preload("res://studio/runs.gd")
const History := preload("res://r02/map/cycle_history.gd")
var _calls: Array[String] = []


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var host := Control.new()
	root.add_child(host)
	var rows := []
	for i in 3:
		rows.append({"id":["17", "9007199254740993", "24"][i], "slots":[str(i + 1), "", "", "", ""],
			"scene_id":0, "title":"Путь", "speed":[1, 4, 2][i], "paused":i == 1, "room":i + 1})
	var switches := Runs.new()
	switches.mount(host, true)
	switches.observe.connect(func(id: String): _calls.append(id))
	switches.present({"runs":rows}, "17")
	switches.buttons[0].pressed.emit()
	switches.buttons[1].pressed.emit()
	switches.buttons[1].pressed.emit()
	if _calls != ["9007199254740993"] or not switches.buttons[1].text.contains("Пауза ×4"):
		push_error("Переключение должно выбрать точный ID один раз и показать личную паузу")
		quit(1)
		return
	switches.present({"runs":rows}, "24")
	switches.buttons[0].button_down.emit()
	switches.present({"runs":[rows[1], rows[2]]}, "24")
	switches.buttons[0].pressed.emit()
	if _calls.size() != 1:
		push_error("При исчезновении строки нажатие не должно переключить другой отряд")
		quit(1)
		return
	switches.present({"runs":[rows[1]]}, rows[1].id)
	if switches.buttons.any(func(b: Button): return b.visible):
		push_error("После завершения остальных походов кнопки переключения должны исчезнуть")
		quit(1)
		return
	var yard := Runs.new()
	yard.mount(host, false)
	var stopped := []
	yard.stop_repeat.connect(func(id: String): stopped.append(id))
	rows[1].merge({"repeat":true, "away":true, "cycle":3})
	yard.present({"runs":rows})
	yard._stop[1].button_down.emit()
	yard._stop[1].pressed.emit()
	yard._stop[1].pressed.emit()
	if stopped != ["9007199254740993"] or yard._stop[0].visible:
		push_error("Остановка должна затрагивать только повтор выбранного отряда один раз")
		quit(1)
		return
	if not _away_only(yard, rows, stopped):
		push_error("После остановки повтора должно быть можно снять АФК только у выбранного отряда")
		quit(1)
		return
	if not _cycle_work():
		push_error("За один общий интервал должны быть видны активное время и шаги каждого отряда")
		quit(1)
		return
	quit(0)


func _away_only(yard: Runs, rows: Array, stopped: Array) -> bool:
	rows[1].repeat = false
	yard.present({"runs":rows})
	var button := yard._stop[1]
	if not button.visible or button.disabled or button.text != "Снять АФК" or not yard.buttons[1].text.contains("АФК"):
		return false
	stopped.clear()
	button.button_down.emit()
	button.pressed.emit()
	button.pressed.emit()
	rows[1].away = false
	yard.present({"runs":rows})
	return stopped == ["9007199254740993"] and not button.visible and not yard.buttons[1].text.contains("АФК")


func _cycle_work() -> bool:
	var slow := {"elapsed_units":"480","active_units":"244","steps":"61","title":"А",
		"cycles":"1","wins":"1","losses":"0","gold":"6","metal":"0","loot":"1","members":[]}
	var fast := slow.duplicate()
	fast.merge({"active_units":"120","steps":"120","title":"Б"}, true)
	var view := {"matched":true, "groups":[slow, fast]}
	var text := History.describe(view, "Прогноз")
	if text.count("общий интервал с паузами · 2 с") != 1 or not text.contains(
			"Активное время отряда · 1 с + 4/240 с\nШагов за полные циклы · 61"):
		return false
	if not text.contains("Активное время отряда · 0 с + 120/240 с\nШагов за полные циклы · 120"):
		return false
	fast.erase("steps")
	return History.describe(view, "Прогноз").count("Шагов за полные циклы") == 1
