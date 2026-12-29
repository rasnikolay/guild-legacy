extends "res://verification/bag.gd"

# Изолированный ответ склада после run_ack, без перехода на другую страницу.
var hero := {"id":"2", "name":"Игнат", "level":"1", "attack":"12", "health":"30", "busy_reason":"В походе"}
var home := {"hero_id":"2", "heroes":[hero], "gold":"7", "metal":"3", "revision":"1"}
var view := {"hero_id":"2", "rows":[], "metal":"3", "revision":"1", "code":"ready", "message":""}


func _frames() -> void:
	for i in 5: await process_frame


func _refresh() -> void:
	_bag.income_changed(home)
	_expect(_bag.can_refresh_live(), "Возврат разрешает чтение склада")
	_bag.begin_refresh()
	_expect(not _bag.can_refresh_live() and _bag._pending, "До ответа нельзя начать второе чтение")
	_bag.refresh_live(home, view)
	await _frames()


func _row_focus() -> void:
	var line := _bag._list.get_child(6)
	line.get_node("Inspect").grab_focus()
	_expect(line.get_child(1).is_visible_in_tree(), "Выбор должен открыть действие строки")
	line.get_child(1).grab_focus()
	await _frames()
	var id := _bag._selected
	var y := _bag._scroll.scroll_vertical
	var before := _bag._rows[id].key as String
	home.revision = "2"
	view.revision = "2"
	hero.busy_reason = ""
	view.rows = view.rows.duplicate(true)
	for row in view.rows:
		row.key = "fresh-" + row.id
		row.can_forge = true
	await _refresh()
	_expect(_bag._selected == id and _bag._rows[id].key != before and not _bag._forge.disabled
		and _bag.heroes.current.id == home.hero_id and not _bag.heroes.text.contains("занят"),
		"Ключ, занятость и кузница должны обновиться у той же вещи и героя")
	_expect(y > 0 and _bag._scroll.scroll_vertical == y and _bag._list.get_child(6).get_child(1).has_focus(),
		"После замены строк должна сохраниться прокрутка и колонка действия")


func _moved() -> void:
	var last := _bag._list.get_child(7).get_node("Inspect") as Button
	last.grab_focus()
	var id := _bag._selected
	view.rows.append(_row(17))
	await _refresh()
	var first := _bag._list.get_child(0).get_node("Inspect") as Button
	_expect(_bag._page == 1 and _bag._selected == id and first.has_focus()
		and _bag._scroll.get_global_rect().encloses(first.get_global_rect()),
		"После сдвига страницы фокус должен следовать за номером вещи")


func _details() -> void:
	var id := _bag._selected
	_bag._details.grab_focus()
	await _frames()
	var bar := _bag._details.get_v_scroll_bar()
	bar.value = 52
	var scroll := bar.value
	await _refresh()
	_expect(_bag._details.has_focus() and _bag._selected == id and scroll > 0 and bar.value == scroll,
		"В свойствах должны сохраниться фокус и прокрутка")


func _expired() -> void:
	var id := _bag._selected
	_bag._quick(id)
	var proposed := view.merged({"code":"preview", "offer":{"key":"expired", "ids":[id], "metal":2, "count":1}}, true)
	_bag.present(proposed, home)
	_bag._review.pressed.emit()
	_expect(_calls.back() == {"op":"confirm", "key":"expired"}, "Подтверждение уже ожидает расчёта")
	_calls.clear()
	await _refresh()
	_bag._review.pressed.emit()
	_expect(_calls.is_empty() and _bag._offer.is_empty() and not _bag._review.visible
		and _bag._message.text.contains("отменено") and _bag._selected == id,
		"Обновление должно убрать предложение и объяснить отмену без повторной записи")


func _check_bag() -> void:
	root.size = Vector2i(1280,720)
	root.add_child(_bag)
	_bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bag.requested.connect(func(request): _calls.append(request))
	for i in range(1,17):
		var row := _row(i)
		row.can_forge = false
		row.note = "Свойства\n".repeat(32)
		view.rows.append(row)
	_bag.begin(false, false)
	_bag.heroes.present(home)
	_bag.present(view, home)
	await _frames()
	await _row_focus()
	await _moved()
	await _details()
	await _expired()
	_bag.begin(false, true)
	_expect(not _bag.can_refresh_live(), "Отдельный выбор для кузницы не должен перехватываться")
	if not _failed: print("GL_BAG_REFRESH_OK")
	quit(1 if _failed else 0)
