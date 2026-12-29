extends "res://verification/bag.gd"

# Экран с учебным ответом bag. Сетку и кнопки создаёт сам экран.
const Grid := preload("res://r02/bag/grid.gd")


func _frames() -> void:
	for i in 5: await process_frame


func _point(button: Button) -> void:
	var event := InputEventMouseMotion.new()
	event.position = root.get_final_transform() * button.get_global_rect().get_center()
	event.global_position = event.position
	root.push_input(event, false)


func _press_mouse(button: Button) -> void:
	var point := root.get_final_transform() * button.get_global_rect().get_center()
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = point
		event.global_position = point
		root.push_input(event, false)


func _click(button: Button) -> void:
	_press_mouse(button)
	await _frames()


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event, true)
	await _frames()


func _geometry(columns: int) -> void:
	var list := _bag._list
	var frame := _bag._scroll.get_global_rect().grow(0.1)
	_expect(list.columns == columns and list.get_child_count() == 8,
			"Число колонок меняется без изменения состава страницы")
	for i in list.get_child_count():
		var line: Panel = list.get_child(i)
		var button: Button = line.get_node("Inspect")
		var title: Label = button.get_node("Title")
		var square := Grid._square(line)
		var rect := line.get_rect()
		_expect(frame.encloses(line.get_global_rect()) and square.size.x >= 70 and
				not square.intersects(title.get_rect()) and title.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER
				and absf(square.get_center().x - title.get_rect().get_center().x) <= 0.5,
				"Рисунок и название должны располагаться по центру без пересечения")
		if i >= columns:
			var top: Rect2 = list.get_child(i - columns).get_rect()
			_expect(rect.position.x == top.position.x and rect.position.y >= top.end.y + 6,
					"Столбцы должны сохранять шаг и просвет по вертикали")
		if i % columns > 0:
			var left: Rect2 = list.get_child(i - 1).get_rect()
			_expect(rect.position.y == left.position.y and rect.position.x >= left.end.x + 6,
					"Соседние цели должны иметь просвет по горизонтали")
		var item: Dictionary = button.get_meta("row")
		_expect(item.name in button.accessibility_name and "№" + item.id in button.tooltip_text
				and not button.get_node("Stat").visible, "Полные данные остаются доступны за короткой подписью")
		var width := title.get_theme_font("font").get_string_size(title.text,0,-1,title.get_theme_font_size("font_size")).x
		_expect(width <= title.size.x and not title.text.is_empty() and title.get_visible_line_count() == 1,
				"Короткая подпись должна помещаться целиком в одну строку")
		var owner: Label = button.get_node("Caption")
		_expect(owner.visible == (item.owner != "") and (not owner.visible or
				(owner.text == item.owner and not title.get_rect().intersects(owner.get_rect()))),
				"Владелец должен быть виден только у надетой вещи")
		var action: Button = line.get_node("Action")
		_expect(action.visible == (item.can_salvage and item.id == _bag._selected),
				"Молоток доступен только на выбранной свободной вещи")
		if action.visible:
			var hit := root.get_final_transform() * action.get_global_rect()
			_expect(hit.size.x >= 39.99 and hit.size.y >= 39.99 and line.get_global_rect().encloses(action.get_global_rect())
					and not action.get_rect().intersects(button.get_rect()) and not action.accessibility_name.is_empty(),
					"Молоток должен быть отдельной целью от 40 пикселей")


func _hover(button: Button) -> void:
	var hover: Grid.Hover = button.get_node("Hover")
	var line: Panel = button.get_parent()
	var before := button.get_global_rect()
	var selected := _bag._selected
	_point(button)
	_expect(hover.is_processing() and hover.heat == 0.0, "Указатель должен запускать плавную подсветку")
	hover._process(0.07)
	_expect(is_equal_approx(hover.heat, 0.5) and _bag._selected == selected and button.get_global_rect() == before,
			"Через 70 мс подсветка должна пройти половину пути без выбора и изменения цели")
	_point(_bag._back)
	hover._process(0.035)
	_expect(is_equal_approx(hover.heat, 0.25), "При развороте затухание начинается с текущей яркости")
	_point(button)
	hover._process(0.105)
	_expect(is_equal_approx(hover.heat, 1.0) and not hover.is_processing()
			and line.get_theme_stylebox("panel") is StyleBoxEmpty and button.get_global_rect() == before,
			"В конце перехода нет обработки кадров и лишней подложки")
	_point(_bag._back)
	hover._process(0.07)
	_expect(is_equal_approx(hover.heat, 0.5), "Угасание занимает те же 140 мс")
	hover._process(0.07)
	_expect(hover.heat == 0.0 and not hover.is_processing(), "После ухода указателя обработка должна остановиться")


func _motion_off(button: Button) -> void:
	var hover: Grid.Hover = button.get_node("Hover")
	_point(button)
	hover._process(0.05)
	_bag._reduced_motion = true
	await _frames()
	_expect(hover.heat == 1.0 and not hover.is_processing(), "Снижение движения завершает текущий переход")
	_point(_bag._back)
	_expect(hover.heat == 0.0 and not hover.is_processing(), "При снижении движения нет затухания")
	_point(button)
	_expect(hover.heat == 1.0 and not hover.is_processing(), "При снижении движения наведение мгновенно")
	_bag._reduced_motion = false
	_point(_bag._back)
	hover._process(0.05)
	_bag._list.hide()
	_expect(hover.heat == 0.0 and not hover.is_processing(), "Скрытие прекращает подсветку")
	_bag._list.show()
	await _frames()


func _instant_selection(button: Button) -> void:
	var hover: Grid.Hover = button.get_node("Hover")
	_point(button)
	hover._process(0.07)
	_press_mouse(button)
	_expect(button.has_focus() and button.get_meta("active") and _bag._selected == button.get_meta("item")
			and button.get_parent().get_node("Action").visible and is_equal_approx(hover.heat,0.5),
			"Фокус, выбор и молоток не должны ждать завершения наведения")
	_point(_bag._back)
	await create_timer(0.18).timeout
	_expect(hover.heat == 0.0 and not hover.is_processing() and button.get_meta("active"),
			"После затухания выбранная вещь остаётся подсвеченной")


func _scrolling() -> void:
	await _click(_bag._extras)
	_bag._message.text = "Сообщение"
	await _frames()
	var last: Panel = _bag._list.get_child(7)
	var first: Panel = _bag._list.get_child(1)
	last.get_node("Inspect").grab_focus()
	await _frames()
	var bar := _bag._scroll.get_v_scroll_bar()
	_expect(bar.visible and _bag._scroll.scroll_vertical > 0 and last.position.x == first.position.x
			and _bag._scroll.get_global_rect().grow(1).encloses(last.get_global_rect())
			and _bag._list.get_global_rect().end.x <= bar.get_global_rect().position.x + 0.1,
			"При прокрутке последняя строка сохраняет колонку и не заходит под полосу")
	_bag._message.text = ""
	await _click(_bag._extras)


func _switch_mode() -> void:
	var list := _bag._list
	var id := _bag._selected
	await _click(_bag._mode)
	var line: Panel = list.get_child(0)
	_expect(_bag._list == list and list.columns == 1 and line.get_node("Action") is CheckBox
			and line.get_node("Inspect/Stat").visible, "Партия использует прежний список с отметками")
	await _click(_bag._mode)
	_expect(_bag._list == list and list.columns == 3 and _bag._selected == id,
			"Возврат к просмотру должен сохранить выбранную вещь")


func _keyboard() -> void:
	var list := _bag._list
	var top: Button = list.get_child(1).get_node("Inspect")
	var below: Button = list.get_child(1 + list.columns).get_node("Inspect")
	await _key(KEY_DOWN)
	_expect(below.has_focus() and _bag._selected == below.get_meta("item"),
			"Стрелка вниз должна оставаться в том же столбце")
	await _key(KEY_UP)
	_expect(top.has_focus() and _bag._selected == top.get_meta("item") and _calls.is_empty(),
			"Возврат к вещи стрелкой не должен запрашивать разбор")


func _long_ids() -> void:
	var rows := [_row(9007199254740993), _row(9007199254740994)]
	_bag.begin(false, false)
	_bag.present({"rows":rows, "metal":"7", "code":"ready", "message":"", "offer":null})
	await _frames()
	for line in _bag._list.get_children():
		var button: Button = line.get_node("Inspect")
		var title: Label = button.get_node("Title")
		var id: String = button.get_meta("item")
		var width := title.get_theme_font("font").get_string_size(title.text,0,-1,title.get_theme_font_size("font_size")).x
		_expect(title.text.ends_with(id.right(4)) and width <= title.size.x
				and id in button.tooltip_text and id in button.accessibility_name,
				"Длинные номера должны различаться окончанием и читаться целиком в подсказке")


func _check_bag() -> void:
	root.add_child(_bag)
	_bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bag.requested.connect(func(request: Dictionary): _calls.append(request))
	var rows := []
	for i in range(1,10):
		var row := _row(i)
		row.name = "Длинное имя экземпляра %d" % i
		row.short = "Клинок" if i >= 8 else "Меч"
		if i == 4: row.short = ""
		row.owner = "Ира" if i == 7 else ""
		row.pinned = i == 6
		row.can_salvage = not row.pinned and row.owner.is_empty()
		rows.append(row)
	_bag.begin(false, false)
	_bag.present({"rows":rows, "metal":"7", "surplus_enabled":true, "code":"ready", "message":"", "offer":null})
	await _frames()
	var second: Button = _bag._list.get_child(1).get_node("Inspect")
	_hover(second)
	await _motion_off(second)
	await _instant_selection(second)
	for width in [1280,740]:
		root.size = Vector2i(width,720)
		for zoom in [1.0,1.25]:
			root.content_scale_factor = zoom
			await _frames()
			_geometry(4 if width == 1280 else 3)
			_expect(second.has_focus() and _bag._selected == "8" and _calls.is_empty(),
					"При смене размера осмотр не должен терять фокус или отправлять команду")
			for i in 2:
				var button: Button = _bag._list.get_child(i).get_node("Inspect")
				_expect(button.get_node("Title").text.contains("№" + button.get_meta("item")),
						"Одноимённые вещи должны различаться номером")
		await _keyboard()
	await _scrolling()
	await _switch_mode()
	await _click(_bag._next)
	_expect(_bag._list.get_child_count() == 1 and _bag._list.get_child(0).size.x <= _bag._scroll.size.x / 3 + 1,
			"Один предмет на второй странице не растягивается на всю ширину")
	await _click(_bag._prev)
	var line: Panel = _bag._list.get_child(1)
	var button: Button = line.get_node("Inspect")
	_point(button)
	button.get_node("Hover")._process(0.04)
	_press_mouse(button)
	_point(line.get_node("Action"))
	_press_mouse(line.get_node("Action"))
	_expect(_calls == [{"op":"salvage_preview", "ids":["8"]}],
			"Молоток должен сразу запросить расчёт выбранного номера даже во время затухания")
	await _long_ids()
	if not _failed: print("GL_BAG_GRID_OK")
	quit(1 if _failed else 0)
