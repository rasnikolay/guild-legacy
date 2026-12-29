extends "res://verification/wardrobe.gd"

# Только учебная примерка. Общий профиль и адаптер для неё не нужны.
const Comparison := preload("res://r02/gear/comparison.gd")
var _pair: Comparison


func _fixture(reduced := false) -> Dictionary:
	var data := {"hero_id":"1", "hero_name":"Рен", "slots":[], "rows":[], "reduced_motion":reduced}
	for slot in 16:
		var worn := _card(str(slot + 1), slot, "1")
		worn.stat = "Атака +8"
		data.slots.append({"worn":worn, "items":[], "total":0, "start":0})
	# Два одноимённых экземпляра с соседними номерами за пределом точности double.
	for i in 3:
		var item := _card([TARGET, TWIN, "104"][i], 0)
		item.shape = ["a", "d", "g"][i]
		item.name = "Клинок"
		item.stat = ["Атака +6", "Атака +4", "Атака +9"][i]
		item.score = {"before":"80", "after":["64", "40", "96"][i],
				"delta":["−16", "−40", "+16"][i], "tone":"gain" if i == 2 else "loss"}
		data.rows.append(item)
	return data


func _move(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, false)


func _idle() -> bool:
	return not _pair.is_processing() and _pair._phase == 1.0 and _pair._choice.self_modulate == Color.WHITE


func _captions() -> Array:
	var labels := []
	for label: Label in _pair.get_children():
		if label.visible:
			labels.append([label.name, label.text, label.accessibility_name, label.get_rect(),
					label.get_theme_color("font_color"), label.modulate, label.self_modulate])
	return labels


func _left() -> Array:
	return [_pair._items[0].id, _pair._icon_at(0), _pair._radius, _pair._top, _pair._cards_end,
			_pair.get_node("WornName").text, _pair.get_global_rect(), _pair.modulate, _pair.self_modulate]


func _pointer_choice(data: Dictionary) -> bool:
	var left := _left()
	var point := _bounds(gear._rows[1]).get_center()
	var original := data.duplicate(true)
	_move(point)
	if not _check(gear.selected_item_id() == TWIN and _pair.is_processing() and _pair._phase == 0.0
			and _pair._items[1].shape == "d" and _pair._choice.self_modulate.a > 0.5
			and _pair._choice.self_modulate.a < 1 and _pair._score_span() == 48.0,
			"Наведение должно сразу показать новый знак и верную длину правой полосы"): return false
	if not _check(_pair.get_node("BagName").tooltip_text.begins_with("№" + TWIN)
			and _pair.get_node("Before").text == "80" and _pair.get_node("After").text == "40"
			and _pair.get_node("Delta").text == "−40" and _pair._score == data.rows[1].score,
			"Номер и все значения должны соответствовать выбору с первого кадра"): return false
	var labels := _captions()
	_pair._process(0.085)
	if not _check(is_equal_approx(_pair._choice.self_modulate.a, 0.78)
			and _pair._score_light(0).a == 0 and _pair._score_light(0.5).a > 0
			and _pair._score_light(1).a > _pair._score_light(0.5).a and _pair._score_span() == 48.0,
			"Свет должен пройти по заполненной части без изменения масштаба оценки"): return false
	_move(Vector2.ONE)
	_move(point)
	gear._board.refresh_pair()
	if not _check(is_equal_approx(_pair._phase, 0.5) and _captions() == labels and _left() == left,
			"Повторное наведение должно сохранить фазу, текст, рамки и левую вещь"): return false
	_pair._process(0.085)
	_move(Vector2.ONE)
	return _check(_idle() and data == original and _captions() == labels and _left() == left,
			"Через 170 мс переход должен завершиться без изменений снимка или карточек")


func _keyboard_choice() -> bool:
	_key(KEY_HOME)
	_pair._process(0.04)
	_key(KEY_RIGHT)
	_key(KEY_RIGHT)
	if not _check(gear._rows[2].has_focus() and gear.selected_item_id() == "104"
			and _pair._choice_id == "104" and _pair._phase == 0.0 and _pair.is_processing()
			and _pair.get_node("After").text == "96" and _pair._score_span() == 96.0,
			"Быстрые стрелки должны сразу выбрать последний экземпляр и его оценку"): return false
	_pair._process(0.085)
	await process_frame
	_key(KEY_HOME)
	_pair._process(0.17)
	return _check(_idle() and gear.selected_item_id() == TARGET and not gear._stroke.visible,
			"Выбор с клавиатуры не должен запускать штрих экипировки")


func _same_item(zoom: float) -> bool:
	var data := _fixture()
	# Новые строки передвигают прежний выбор на другую страницу.
	for i in gear._catalog.count:
		var entry := _card(str(200 + i), 0)
		entry["new"] = true
		data.rows.append(entry)
	data.rows[0].key = "updated"
	gear.present(data)
	if not _check(gear._catalog.start == gear._catalog.count and gear.selected_item_id() == TARGET
			and _idle(), "Перенос на другую страницу и смена ключа не должны повторять переход"): return false
	root.content_scale_factor = 1.25 if zoom == 1.0 else 1.0
	gear._layout.update()
	var stable: bool = _idle() and gear.selected_item_id() == TARGET
	root.content_scale_factor = zoom
	gear._layout.update()
	return _check(stable and _idle(), "Изменение масштаба текста не должно запускать эффект")


func _stop_motion() -> bool:
	_key(KEY_RIGHT)
	_pair._process(0.05)
	if not _check(_pair.is_processing(), "Перед скрытием должен идти переход"): return false
	gear.hide()
	if not _check(_idle(), "Скрытие экрана должно сразу остановить обработку сравнения"): return false
	gear.show()
	if not _check(_idle(), "Возврат не должен продолжать прежний переход"): return false
	_key(KEY_LEFT)
	if not _check(_pair.is_processing(), "После возврата другой выбор должен снова двигаться"): return false
	gear.present(_fixture(true))
	if not _check(_pair.reduced_motion and _idle(), "Снижение движения должно завершить текущий переход"): return false
	_key(KEY_HOME)
	_key(KEY_RIGHT)
	return _check(_idle() and gear.selected_item_id() == TWIN and _pair.get_node("After").text == "40"
			and gear._rows[1].has_focus(), "При снижении движения выбор и фокус должны меняться сразу")


func _empty() -> bool:
	var data := _fixture()
	var worn: Dictionary = data.slots[0].worn
	_pair.reduced_motion = false
	_pair.present(0, "Оружие", worn, worn, false, gear._board.text_scale)
	if not _check(_idle() and _pair._choice_id.is_empty() and _pair._score_span() == 0,
			"Пустая правая карточка не должна сохранять оценку или подсветку"): return false
	_pair.present(0, "Оружие", worn, data.rows[0], true, gear._board.text_scale)
	if not _check(_idle(), "Первый экземпляр после пустой карточки должен появиться сразу"): return false
	for value in ["—", "0", "-1"]:
		data.rows[1].score.after = value
		_pair.present(0, "Оружие", worn, data.rows[1], true, gear._board.text_scale)
		if not _check(_pair._score_span() == 0 and _pair.get_node("After").text == value,
				"Без заполненного отрезка должны остаться только исходные значения оценки"): return false
	return true


func _run() -> void:
	home.heroes = [{"id":"1", "name":"Рен", "level":1, "attack":12, "health":40, "busy_reason":""}]
	root.notify_mouse_entered()
	for height in [1040, 1107]:
		root.size = Vector2i(1710, height)
		for zoom in [1.0, 1.25]:
			root.content_scale_factor = zoom
			gear = Gear.instantiate()
			root.add_child(gear)
			gear.heroes.present(home)
			_pair = gear._board.pair
			var data := _fixture()
			gear.present(data)
			for frame in 3: await process_frame
			if not _check(_idle() and _pair.is_visible_in_tree() and gear.selected_item_id() == TARGET
					and _pair._choice.mouse_filter == Control.MOUSE_FILTER_IGNORE,
					"Первый показ должен быть неподвижным и не перехватывать ввод"): return
			if not _pointer_choice(data): return
			if not await _keyboard_choice(): return
			if not _same_item(zoom): return
			if not _stop_motion(): return
			if not _empty(): return
			gear.free()
			await process_frame
	if not errors.failed: print("GL_GEAR_COMPARISON_MOTION_OK")
	quit(1 if errors.failed else 0)
