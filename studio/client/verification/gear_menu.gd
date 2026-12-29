extends "res://verification/gear_filters.gd"

const Menu := preload("res://r02/gear/gear_menu.gd")
const Stock := preload("res://r02/gear/stock.gd")


func _caption(field: Menu.Field, value: String) -> bool:
	var points := field.get_theme_font_size("font_size")
	var width := field.get_theme_font("font").get_string_size(field.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x
	var frame := field.get_theme_stylebox("normal")
	return _check(value in field.accessibility_name and field.tooltip_text.is_empty()
			and not field.text.is_empty() and "▾" not in field.text and not field.expanded
			and frame.get_margin(SIDE_RIGHT) >= Menu.Opener.RIGHT and width + frame.get_minimum_size().x <= field.size.x,
			"Подпись и шеврон должны помещаться в кнопку · " + value)


func _panel(field: Menu.Field, values: Array) -> bool:
	if not _tap(field): return false
	for i in 3: await process_frame
	var menu = gear._choice
	var rect := _bounds(menu.sheet)
	var area := _bounds(menu.scroll)
	var anchor := _bounds(field)
	if not _check(field.expanded and not menu.heading.visible and menu.buttons.size() == values.size()
			and rect.position.y > anchor.end.y and rect.position.y - anchor.end.y < 10
			and Rect2(Vector2.ZERO,root.size).encloses(rect) and rect.grow(-3).encloses(area),
			"Список должен стоять под кнопкой, строки внутри рамки · %s %s %s" % [field.kind,rect,area]): return false
	for i in values.size():
		var row: Menu.Option = menu.buttons[i]
		var chosen: bool = gear._catalog.get(field.kind) == i
		if not _check(row.index == i and row.text == values[i] and row.selected == chosen
				and row.accessibility_name.begins_with(values[i]) and row.tooltip_text.is_empty()
				and row.get_combined_minimum_size().x <= row.size.x and _bounds(row).size.x <= area.size.x + 1,
				"Значок, полное название и отметка выбора должны относиться к одной строке · " + values[i]): return false
	_key(KEY_ESCAPE)
	return _check(field.has_focus() and not field.expanded, "Esc должен вернуть фокус и закрыть шеврон")


func _values(field: Menu.Field, values: Array) -> bool:
	if not await _panel(field,values): return false
	for i in values.size():
		_key(KEY_SPACE)
		_key(KEY_HOME)
		for step in i: _key(KEY_DOWN)
		_key(KEY_ENTER)
		if not _check(gear._catalog.get(field.kind) == i and field.has_focus(),
				"Enter должен применить исходный индекс · " + values[i]): return false
		if not _caption(field,values[i]): return false
	if not await _panel(field,values): return false
	_key(KEY_ENTER)
	_key(KEY_HOME)
	_key(KEY_ENTER)
	return true


func _resize_open() -> bool:
	if not _tap(gear._filter): return false
	_key(KEY_END)
	for i in 3: await process_frame
	var top: int = gear._choice.scroll.scroll_vertical
	gear.begin_refresh()
	gear.refresh_live(home,_mixed())
	for i in 3: await process_frame
	if not _check(top > 0 and gear._choice.scroll.scroll_vertical == top and gear._choice.buttons.back().has_focus(),
			"После обновления списка прокрутка и фокус должны остаться внизу"): return false
	for width in [740,1280]:
		await _resize(width,1.25)
		var last: Button = gear._choice.buttons.back()
		if not _check(last.has_focus() and gear._filter.expanded
				and _bounds(gear._choice.scroll).grow(1).encloses(_bounds(last))
				and _bounds(gear._choice.sheet).position.y > _bounds(gear._filter).end.y,
				"После смены ширины нужен видимый последний пункт · %s фокус %s, строка %s, список %s" % [
					width,gear._choice.buttons.find(root.gui_get_focus_owner()),_bounds(last),_bounds(gear._choice.scroll)]): return false
	_key(KEY_ESCAPE)
	return true


func _other_openers() -> bool:
	if not _tap(gear.heroes): return false
	if not _check(gear.heroes.expanded and gear._choice.heading.visible and not gear._filter.expanded,
			"После фильтра заголовок списка героев должен вернуться"): return false
	_key(KEY_ESCAPE)
	if not _tap(gear._fit_menu): return false
	_key(KEY_ENTER)
	if not _check(gear._fit_menu.expanded and gear._goal.expanded and not gear.heroes.expanded,
			"Открытые подбор и выбор цели должны показывать оба шеврона вверх"): return false
	_key(KEY_ESCAPE)
	if not _check(not gear._goal.expanded and gear._fit_menu.expanded and gear._goal.has_focus(),
			"Первый Esc должен закрыть только выбор цели"): return false
	_key(KEY_ESCAPE)
	return _check(not gear._fit_menu.expanded and gear._fit_menu.has_focus(), "Второй Esc должен закрыть подбор")


func _keyboard() -> bool:
	if not await _start(): return false
	if not _tap(game.get_node("Home")._buttons.gear) or not await _page("gear"): return false
	gear = game.get_node("Gear")
	for width in [1280,740]:
		await _resize(width,1.25)
		if not _inventory(): return false
		for step in 24:
			if gear._filter.has_focus(): break
			_key(KEY_TAB)
		_key(KEY_ENTER)
		if not _check(gear._filter.expanded and gear._choice.visible, "Tab и Enter должны открыть фильтр"): return false
		# В русской раскладке З на месте P. Горячая клавиша не должна
		# перехватывать поиск пункта, пока открыт список.
		var letter := InputEventKey.new()
		letter.physical_keycode = KEY_P
		letter.unicode = "З".unicode_at(0)
		letter.pressed = true
		root.push_input(letter,true)
		if not _check(gear._choice.buttons[1].has_focus() and gear._catalog.filter == 0,
				"Буква должна только выделить пункт"): return false
		_key(KEY_ESCAPE)
		_key(KEY_RIGHT)
		_key(KEY_SPACE)
		_key(KEY_DOWN)
		_key(KEY_KP_ENTER)
		if not _check(gear._catalog.quality == 1 and gear._quality.has_focus() and game.pending == ""
				and game.page == "gear", "Клавиши должны дойти только до открытого списка редкости"): return false
		if not _tap(gear._reset): return false
		if not _other_openers(): return false
	return true


func _run() -> void:
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.present(_mixed())
	for width in [1280,740]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			if not _inventory(): return
			if not await _values(gear._filter,Stock.FILTERS): return
			if not await _values(gear._quality,Stock.QUALITIES): return
			if not await _values(gear._sort,Stock.SORTS): return
	await _resize(1280,1.0)
	if not await _resize_open(): return
	gear.free()
	if not await _keyboard(): return
	print("GEAR_MENU_OK")
	quit(0)
