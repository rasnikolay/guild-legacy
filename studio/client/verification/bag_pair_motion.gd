extends "res://verification/bag_grid.gd"

# Автономная Сумка. Одинаковые название и цвет у двух разных экземпляров.
var _errors := preload("res://verification/desktop_entry.gd").Errors.new()
var _pair := _bag._pair


func _initialize() -> void:
	OS.add_logger(_errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _run() -> void:
	create_timer(30).timeout.connect(func(): quit(1))
	root.size = Vector2i(1710, 1040)
	root.add_child(_bag)
	_bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bag.requested.connect(func(request: Dictionary): _calls.append(request))
	root.notify_mouse_entered()
	for height in [1040, 1107]:
		root.size = Vector2i(1710, height)
		for zoom in [1.0, 1.25]:
			root.content_scale_factor = zoom
			_bag.begin(false, false)
			_present(false)
			await _frames()
			_expect(_idle() and _selected("3") and _tile(0).has_focus(),
					"Первый показ должен выбрать экземпляр сразу и без подсветки")
			if not _failed and not _errors.failed:
				_keyboard_motion()
				_pointer_motion()
				await _settles()
				await _interruptions()
			if _failed or _errors.failed:
				quit(1)
				return
	print("GL_BAG_PAIR_MOTION_OK")
	quit(0)


func _present(reduced: bool) -> void:
	var worn := _row(1)
	worn.owner_id = "1"
	worn.owner = "Герой"
	var rows := [worn]
	for id in [2, 3]:
		var item := _row(id)
		item.stat = "Атака +%d" % id
		item.score = {"before":"1", "after":str(id), "delta":"+%d" % (id - 1), "tone":"gain"}
		rows.append(item)
	_bag.present({"rows":rows, "hero_id":"1", "metal":"0", "message":"", "code":"ready"},
			{"heroes":[{"id":"1", "name":"Герой"}], "reduced_motion":reduced})


func _tile(index: int) -> Button:
	return _bag._list.get_child(index).get_node("Inspect")


func _tap(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event, true)


func _idle() -> bool:
	return not _pair.is_processing() and not _pair._rim.visible and _pair._rim.self_modulate.a == 0.0


func _selected(id: String) -> bool:
	return _bag._selected == id and _pair.shows_stat() and _pair._items[0].id == "1" \
			and _pair._items[1].id == id and _pair.get_node("WornStatAmount").text == "+1 ↓" \
			and _pair.get_node("BagStatAmount").text == "+" + id + " ↑" \
			and _bag._score.get_node("After").text == id and _calls.is_empty()


func _appearance() -> Array:
	var state := [_pair.get_global_rect(), _pair._plates.duplicate(), _pair._sockets.duplicate(),
			_pair.modulate, _pair.self_modulate]
	for label: Label in _pair.get_children():
		state.append([label.get_global_rect(), label.visible, label.text, label.modulate,
				label.self_modulate, label.get_theme_color("font_color")])
	return state


func _keyboard_motion() -> void:
	var rim := _pair._rim
	_tap(KEY_RIGHT)
	_expect(_tile(1).has_focus() and _selected("2") and _pair.is_processing()
			and rim.self_modulate.a == 0.0, "Стрелка должна обновить числа до первого кадра")
	var stable := _appearance()
	_pair._process(0.02)
	_expect(rim.is_visible_in_tree() and is_equal_approx(rim.self_modulate.a, 0.5),
			"Подсветка оправы должна нарастать плавно")
	_pair._process(0.02)
	var border := rim.get_theme_stylebox("panel") as StyleBoxFlat
	_expect(rim.get_rect() == _pair._sockets[1] and not rim.get_rect().intersects(_pair._plates[0])
			and not border.draw_center and border.border_color.a > 0 and rim.self_modulate.a == 1.0
			and rim.mouse_filter == Control.MOUSE_FILTER_IGNORE and _appearance() == stable,
			"На пике должны оставаться прежними левая оправа, раскладка и подписи")
	_pair._process(0.06)
	_tap(KEY_ENTER)
	_expect(_selected("2") and is_equal_approx(rim.self_modulate.a, 0.5) and _appearance() == stable,
			"Повторный осмотр не должен менять яркость или показатели")
	_pair._process(0.05)
	_expect(_pair.is_processing() and rim.self_modulate.a < 0.1, "Повтор не должен продлевать отклик")
	_pair._process(0.011)
	_expect(_idle() and _appearance() == stable,
			"Через 160 мс оправа должна вернуться к исходному цвету и остановиться")
	_press_mouse(_tile(1))
	_expect(_idle() and _selected("2"), "Щелчок по той же вещи не должен запускать отклик")


func _pointer_motion() -> void:
	_press_mouse(_tile(0))
	_pair._process(0.02)
	var light := _pair._rim.self_modulate.a
	_expect(_tile(0).has_focus() and _selected("3") and _pair.is_processing() and light > 0,
			"Щелчок должен сразу выбрать другой экземпляр и подсветить оправу")
	_tap(KEY_RIGHT)
	_expect(_tile(1).has_focus() and _selected("2") and _pair._rim.self_modulate.a == light,
			"Быстрый переход должен продолжиться с текущей яркости без задержки выбора")
	_pair._process(0.04)


func _settles() -> void:
	# Даём движку отрисовать оправу и самостоятельно закончить переход.
	await create_timer(0.20).timeout
	_expect(_idle() and _selected("2"), "Без ввода подсветка должна погаснуть сама")
	_present(false)
	_expect(_idle() and _selected("2"), "Обновление того же экземпляра не должно повторять отклик")
	await _frames()


func _interruptions() -> void:
	_tap(KEY_LEFT)
	_pair._process(0.04)
	_expect(_pair.is_processing(), "Перед скрытием должен быть виден отклик")
	_bag._panel.hide()
	_expect(_idle(), "Скрытие родителя должно сразу остановить подсветку")
	_bag._panel.show()
	_expect(_idle() and _selected("3"), "Возврат к паре должен быть спокойным")
	_tap(KEY_RIGHT)
	_pair._process(0.04)
	_expect(_pair.is_processing(), "Перед сменой масштаба должен быть виден отклик")
	root.content_scale_factor = 1.25 if root.content_scale_factor == 1.0 else 1.0
	await process_frame
	_expect(_idle() and _selected("2"), "Смена масштаба должна остановить отклик и сохранить выбор")
	_tap(KEY_LEFT)
	_pair._process(0.04)
	_expect(_pair.is_processing(), "Перед включением настройки должен быть виден отклик")
	_present(true)
	_expect(_idle() and _selected("3"), "Снижение движения должно погасить текущий отклик")
	await _frames()
	_tap(KEY_RIGHT)
	_expect(_idle() and _selected("2"), "При снижении движения выбор должен меняться без подсветки")
	_bag._inspect("")
	await process_frame
	_expect(_idle() and not _pair.visible, "Без выбранной вещи обработка кадров должна остановиться")
