extends SceneTree

const Runs := preload("res://studio/runs.gd")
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
	quit(0)
