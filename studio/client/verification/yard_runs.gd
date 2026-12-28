extends SceneTree

const Home := preload("res://studio/home.gd")
const Runs := preload("res://studio/runs.gd")


func _initialize() -> void:
	_check.call_deferred()


func _matches(button: Button, status: String) -> bool:
	var line: String = status + " · Смотреть"
	var font: Font = button.get_theme_font("font")
	var width: float = font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1,
			button.get_theme_font_size("font_size")).x
	var available: float = button.size.x - button.get_theme_stylebox("normal").get_margin(SIDE_LEFT) \
			- button.get_theme_stylebox("normal").get_margin(SIDE_RIGHT)
	return button.text.get_slice("\n", 1) == line and button.accessibility_name.contains(status) \
			and width <= minf(available, 304.0)


func _check() -> void:
	var host := Control.new()
	root.add_child(host)
	var yard := Runs.new()
	yard.mount(host, false)
	var rows := []
	for i in 3:
		rows.append({"id":str(21 + i), "slots":[str(i + 1), "", "", "", ""], "scene_id":0,
			"room":i + 1, "title":"Путь", "speed":[1, 2, 4][i], "paused":i == 1, "away":i != 2,
			"repeat":i != 2, "cycle":1})
	rows[0].slots[4] = "4"
	rows[2].goal_name = "Образец"
	# Exercise the same numeric variants as the live snapshot, including the
	# unpaused, non-repeating run visible in the yard and compact switcher.
	rows = JSON.parse_string(JSON.stringify(rows))
	var data := {"runs":rows, "hero_id":"4", "heroes":[{"id":"4", "name":"А"}, {"id":"1", "name":"А"},
		{"id":"2", "name":"Б"}, {"id":"3", "name":"В"}], "tempo":{"new_speed":2, "cleared_speed":4}}
	yard.present(data)
	if not (_matches(yard.buttons[0], "×1 · и вне игры") and _matches(yard.buttons[1], "Пауза ×2 · АФК ждёт")
			and _matches(yard.buttons[2], "×4 · только в игре")):
		_fail("Три строки должны показывать личный режим целиком без наведения")
		return
	var unchanged: Array = [yard.buttons[1].text, yard.buttons[2].text]
	rows[0].speed = 2.0
	yard.present(data)
	if not _matches(yard.buttons[0], "×2 · и вне игры") or unchanged != [yard.buttons[1].text, yard.buttons[2].text]:
		_fail("Изменение скорости одного похода не должно менять соседние строки")
		return
	var compact := Runs.new()
	compact.mount(host, true)
	var snapshot: Dictionary = data.duplicate(true)
	snapshot.runs[2].speed = JSON.parse_string("2.0")
	yard.present(snapshot)
	compact.present(snapshot)
	if not _matches(yard.buttons[2], "×2 · только в игре") or not compact.buttons[2].text.ends_with(" · ×2"):
		_fail("Число 2.0 из JSON должно показывать темп во дворе и при переключении")
		return
	for invalid: Variant in [2.5, 3, "2", true, null]:
		snapshot.runs[2].speed = invalid
		yard.present(snapshot)
		compact.present(snapshot)
		if (yard.buttons[2].text.get_slice("\n", 1) != "Смотреть" or yard.buttons[2].accessibility_name.contains("×")
				or not compact.buttons[2].text.ends_with("зал 3")):
			_fail("Неизвестный темп не должен оставлять режим прежнего похода")
			return
	compact.queue_free()
	rows[0].assignment_id = rows[0].id
	rows[0].income = {"gold":"7", "metal":"2"}
	rows[0].repeat = false
	rows[2].paused = true
	data.hero_id = "3"
	yard.present(data)
	if not yard._names[2].text.contains("[В] · Цель · Образец") or not yard._names[0].text.contains("7 зол. / 2 мет."):
		_fail("При смене героя должны остаться цель и доход своих отрядов")
		return
	if not _matches(yard.buttons[0], "×2 · АФК до конца") or not _matches(yard.buttons[2], "Пауза ×4 · только в игре"):
		_fail("После отмены повтора нужно отличать завершение похода от паузы без АФК")
		return
	rows[0].erase("income")
	rows[2].paused = false
	data.hero_id = "4"
	yard.present(data)
	if not yard._names[0].text.contains("[№4 · А (место 5)]") or not yard.buttons[0].text.contains("зал 1/3"):
		_fail("При одинаковых именах отряд должен показывать выбранное место и зал")
		return
	if Runs._party(["4","1"], {"4":"А","1":"А"}, "4") != "[№4 · А (место 1)]   ·   №1 · А (место 2)":
		_fail("При перестановке тёзок номер героя должен сохраниться")
		return
	var summary: Dictionary = JSON.parse_string(JSON.stringify(data))
	var caption := Home._pace_caption(summary)
	if not caption.contains("сейчас 2 · после закрытия 1") or not caption.contains("новое ×2 · пройденное ×4"):
		_fail("Сводка из JSON должна сохранить скорости старта и исключить паузу из движения")
		return
	for key: String in ["new_speed", "cleared_speed"]:
		summary.tempo = data.tempo.duplicate()
		summary.tempo[key] = 2.5
		if Home._pace_caption(summary) != caption.get_slice("\n", 0):
			_fail("Дробная скорость не должна превращаться в настройку старта или скрывать движение")
			return
	rows[2].erase("away")
	rows[0].erase("repeat")
	yard.present(data)
	if not _matches(yard.buttons[2], "×4") or not _matches(yard.buttons[0], "×2"):
		_fail("Без подтверждения режима нужно убрать старое уточнение")
		return
	if Home._pace_caption(data).contains("после закрытия"):
		_fail("Пропуск разрешения не должен подменяться отказом")
		return
	data.storage_hold = true
	yard.present(data)
	for button: Button in yard.buttons:
		if not _matches(button, "Остановлено") or button.accessibility_name.contains("АФК"):
			_fail("Остановка сохранения должна исключить обещание движения")
			return
	if Home._pace_caption(data).contains("сейчас"):
		_fail("При остановке сохранения нельзя показывать движение отрядов")
		return
	data.storage_hold = false
	var seen := []
	yard.observe.connect(func(id: String): seen.append(id))
	yard.buttons[0].button_down.emit()
	rows.remove_at(0)
	yard.present(data)
	if not _matches(yard.buttons[0], "Пауза ×2 · АФК ждёт") or not _matches(yard.buttons[1], "×4"):
		_fail("После возврата режим должен следовать за походом при смене строки")
		return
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
