extends "res://verification/battle_set.gd"

const Card := preload("res://r02/progress/battle_set_card.gd")
const UI := preload("res://studio/design/ui.gd")
var _errors := preload("res://verification/desktop_entry.gd").Errors.new()


func _initialize() -> void:
	OS.add_logger(_errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _run() -> void:
	create_timer(30).timeout.connect(func(): quit(1))
	var host := Control.new()
	root.add_child(host)
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(_screen)
	root.notify_mouse_entered()
	for height in [1040, 1107]:
		root.size = Vector2i(1710, height)
		root.content_scale_size = Vector2i(roundi(720.0 * 1710 / height), 720)
		for zoom in [1.0, 1.25]:
			root.content_scale_factor = zoom
			var data := _data()
			data.reduced_motion = false
			_screen.present(data)
			for frame in 3: await process_frame
			_move(Vector2.ONE)
			_step(0.2)
			_selection()
			_hover()
			var freed := _write()
			# Даём отрисоваться отблеску, а время переходов сверяем точным шагом.
			await process_frame
			_step(0.2)
			_screen._refresh()
			_check(_idle(), "Обновление того же набора не должно повторять отклик")
			_transfer(freed)
			_hidden(host)
			_reduced()
			_screen.leave()
			if _failed or _errors.failed:
				quit(1)
				return
	print("GL_BATTLE_SET_MOTION_OK")
	quit(0)


func _step(seconds: float) -> void:
	for card: Card in _screen._slots + _book._pool:
		if card.is_processing():
			card._process(seconds)


func _idle() -> bool:
	for card: Card in _screen._slots + _book._pool:
		if card.is_processing() or card._motion.moving(): return false
	return true


func _move(point: Vector2) -> void:
	var mouse := InputEventMouseMotion.new()
	mouse.position = root.get_final_transform() * point
	mouse.global_position = mouse.position
	root.push_input(mouse)


func _geometry_of(card: Card) -> Array:
	return [card.get_global_rect(), card._mark.get_global_rect(), card._title.get_global_rect(),
			card._kind.get_global_rect(), card._number.get_global_rect(), card.modulate, card._title.modulate]


func _selection() -> void:
	var first := _screen._slots[0]
	var second := _screen._slots[1]
	var bounds := _geometry_of(second)
	_tap(KEY_RIGHT)
	_tap(KEY_ENTER)
	_check(second.has_focus() and second.button_pressed and _screen._place == 1
			and second.is_processing(), "Клавиатура должна выбрать место до первого кадра")
	_step(0.08)
	var middle := second._motion.selection
	_check(is_equal_approx(middle, 0.5) and is_equal_approx(first._motion.selection, 0.5)
			and bounds == _geometry_of(second), "Подсветка должна переходить между неподвижными местами")
	_tap(KEY_LEFT)
	_tap(KEY_ENTER)
	_check(first.has_focus() and first.button_pressed and second._motion.selection == middle,
			"Обратный выбор должен продолжиться с текущего оттенка")
	_step(0.04)
	_check(second._motion.selection > 0 and second._motion.selection < middle,
			"При смене выбора прежнее место должно плавно гаснуть")
	_step(0.18)
	_check(first._motion.selection == 1 and second._motion.selection == 0 and _idle(),
			"После выбора все карточки должны выйти из обработки")


func _hover() -> void:
	var card := _book.cards[2]
	var bounds := _geometry_of(card)
	_move(card.get_global_rect().get_center())
	_step(0.065)
	var half := card._motion.hover
	_check(card.is_hovered() and is_equal_approx(half, 0.5) and bounds == _geometry_of(card)
			and _screen._choice.is_empty(), "Наведение должно менять только подсветку и сравнение")
	_move(Vector2.ONE)
	_step(0.03)
	var fading := card._motion.hover
	_move(card.get_global_rect().get_center())
	_check(fading > 0 and fading < half and card._motion.hover == fading,
			"Повторное наведение должно начинаться без скачка")
	_step(0.13)
	_check(card._motion.hover == 1 and _idle(), "Подсветка под указателем должна остановиться")
	_move(Vector2.ONE)
	_step(0.13)


func _write() -> String:
	var slot := _screen._slots[0]
	var source := _book.cards[0]
	var first := source.skill_id
	_tap(KEY_DOWN)
	_tap(KEY_ENTER)
	_step(0.08)
	_check(_screen._replace.has_focus() and is_equal_approx(source._motion.selection, 0.5),
			"При выборе карточки подтверждение должно быть доступно сразу")
	_tap(KEY_ENTER)
	_check(slot.has_focus() and _screen._draft[0] == first and slot.is_processing()
			and source.skill_id != first and source._motion.selection == 0,
			"Добавление должно сразу обновить черновик и снять цвет с переиспользованной карточки")
	var bounds := _geometry_of(slot)
	_step(0.072)
	_check(slot._motion.accent().is_equal_approx(UI.GOOD) and bounds == _geometry_of(slot),
			"У добавленного приёма должен проявиться отблеск без смещения подписи")
	_step(0.036)
	var previous := slot._motion.accent()
	_screen._refresh()
	_check(slot._motion.accent() == previous, "Обновление должно сохранять фазу отклика")
	var next := source.skill_id
	_click(source)
	_click(_screen._replace)
	_check(_screen._draft[0] == next and slot._motion.accent() == previous,
			"Замена мышью должна сразу сменить приём без скачка света")
	_step(0.072)
	var peak := slot._motion.accent()
	_screen._clear.pressed.emit()
	_check(_screen._draft[0].is_empty() and slot.skill_id.is_empty() and slot._motion.accent() == peak,
			"Освобождение места должно сохранить текущий свет при смене знака")
	_step(0.072)
	_check(slot._motion.accent().is_equal_approx(UI.GOLD), "Пустое место должно отозваться золотом")
	return next


func _transfer(id: String) -> void:
	_screen._slots[1].pressed.emit()
	for card in _book.cards:
		if card.skill_id == id:
			card.pressed.emit()
			break
	_screen._replace.pressed.emit()
	_step(0.05)
	_check(_screen._draft == ["", id, "", "", ""] and _screen._slots[1]._motion.accent().a > 0
			and _screen._slots[0]._motion.accent().a == 0,
			"При переносе приёма отклик должен появиться на новом месте")


func _hidden(host: Control) -> void:
	_book.cards[0].pressed.emit()
	_step(0.05)
	_check(not _idle(), "До скрытия выбор должен меняться")
	host.hide()
	_check(_idle(), "Скрытие родителя должно остановить места и карточки книги")
	host.show()
	_check(_idle(), "Возврат не должен проигрывать старый переход")


func _reduced() -> void:
	_screen.present(_data())
	var slot := _screen._slots[1]
	var card := _book.cards[0]
	var id := card.skill_id
	_move(card.get_global_rect().get_center())
	_check(card._motion.hover == 1 and _idle(), "При снижении движения наведение должно быть мгновенным")
	_move(Vector2.ONE)
	_tap(KEY_RIGHT)
	_tap(KEY_ENTER)
	_check(slot.has_focus() and slot._motion.selection == 1 and _idle(),
			"При снижении движения выбор должен сразу перейти к новому месту")
	card.pressed.emit()
	_screen._replace.pressed.emit()
	_check(_screen._draft[1] == id and slot._motion.accent().a == 0 and _idle(),
			"При снижении движения добавление должно обойтись без отблеска")
