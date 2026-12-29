extends "res://verification/gear_focus.gd"

# Достаточно зелёного оружия для второй страницы на обеих ширинах.
# Неизвестный цвет и зелёная вещь другого места не должны попасть в отбор.
func _mixed() -> Dictionary:
	var view := _stock_view()
	view.rows.clear()
	for i in 40:
		var item := _card(str(100+i),0)
		item.quality = "Зелёный"
		item.color = "#9ce3b9"
		item.pinned = i%2 == 0
		item.rank = "+%d"%(i%3)
		view.rows.append(item)
	var other := _card("200",2)
	other.color = "#9ce3b9"
	var blue := _card("201",2)
	blue.color = "#96caff"
	var unknown := _card("202",0)
	unknown.erase("color")
	view.rows.append_array([other,blue,unknown,_card("203",0)])
	return view


func _controls_fit() -> bool:
	if not _grid_geometry(): return false
	for button: Button in [gear._quality,gear._reset]:
		var px := button.get_theme_font_size("font_size")
		var room := button.size.x-button.get_theme_stylebox("normal").get_minimum_size().x
		var text := button.get_theme_font("font").get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px)
		if not _check(text.x <= room and text.y <= button.size.y and not button.accessibility_name.is_empty(),
				"Подпись и имя действия · "+button.text): return false
	return true


func _filter_and_sort() -> bool:
	if gear._board.narrow:
		_key(KEY_LEFT)
		_key(KEY_ENTER)
	if not _check(gear._reset.disabled and gear._quality.visible,"При входе должны быть видны все редкости"): return false
	if not _controls_fit(): return false
	for i in 20:
		if gear._filter.has_focus(): break
		_key(KEY_TAB)
	if not _check(gear._filter.has_focus(),"Tab должен приводить к фильтрам"): return false
	for key in [KEY_ENTER,KEY_HOME,KEY_DOWN,KEY_DOWN,KEY_ENTER,KEY_RIGHT]: _key(key)
	if not _check(gear._quality.has_focus() and gear._catalog.rows.size() == 42,
			"После выбора оружия без ограничения редкости должны остаться и вещи без цвета"): return false
	for key in [KEY_ENTER,KEY_HOME,KEY_DOWN,KEY_DOWN,KEY_ENTER]: _key(key)
	if not _check(gear._catalog.filter == 2 and gear._catalog.quality == 2 and gear._catalog.rows.size() == 40
			and gear._catalog.rows.all(func(item): return item.slot == 0 and item.color == "#9ce3b9")
			and "Зелёные" in gear._quality.accessibility_name and not gear._reset.disabled,
			"Зелёное оружие должно отбираться по двум условиям"): return false
	if not _tap(gear._sort): return false
	for key in [KEY_HOME,KEY_DOWN,KEY_DOWN,KEY_ENTER]: _key(key)
	if not _check(gear._sort.has_focus() and gear._catalog.sort == 2 and gear._catalog.rows.size() == 40
			and gear._catalog.rows.front().rank == "+2" and gear._catalog.rows.back().rank == "+0",
			"Сортировка по заточке должна работать внутри отбора"): return false
	return _controls_fit()


func _return_to_item() -> bool:
	for key in [KEY_HOME,KEY_PAGEDOWN,KEY_RIGHT]: _key(key)
	var id: String = gear.selected_item_id()
	var page: int = gear._catalog.start
	_key(KEY_ENTER)
	if not _check(gear._board.pair.visible and gear._catalog.held == id and gear._equip.has_focus()
			and page == gear._catalog.count and commands.is_empty(),"Enter должен открыть осмотр вещи второй страницы"): return false
	if gear._board.narrow:
		if not _check(not gear._reset.visible and not gear._quality.visible,"Фильтры не должны перекрывать сравнение"): return false
		_key(KEY_ESCAPE)
	else:
		if not _tap(gear._more): return false
		_key(KEY_ESCAPE)
		if not _check(gear._more.has_focus(),"Закрытие подробностей должно вернуть фокус"): return false
	gear.present(_mixed())
	if not _check(gear._catalog.filter == 2 and gear._catalog.quality == 2 and gear._catalog.sort == 2
			and gear._catalog.start == page and gear._catalog.held == id and gear._rows[1]._item.id == id
			and gear._rows[1]._marked and (not gear._board.narrow or gear._rows[1].has_focus()),
			"После осмотра и обновления должны остаться прежние вещь, порядок, отбор и страница"): return false
	if not _tap(gear._reset): return false
	return _check(gear._catalog.rows.size() == 44 and not gear._catalog.filtered() and gear._catalog.sort == 2
			and gear._catalog.held == id and gear._active_row()._item.id == id and gear._filter.has_focus()
			and gear._reset.disabled,"Сброс должен убрать оба фильтра и сохранить порядок и удержанную вещь")


func _empty_and_reset() -> bool:
	if not _tap(gear._filter): return false
	for key in [KEY_HOME,KEY_DOWN,KEY_ENTER]: _key(key)
	if not _tap(gear._quality): return false
	for key in [KEY_HOME,KEY_DOWN,KEY_DOWN,KEY_ENTER]: _key(key)
	if not _check(gear._catalog.rows.size() == 20 and gear._catalog.rows.all(func(item): return item.pinned),
			"Редкость должна сочетаться с закреплением"): return false
	if not _tap(gear._quality): return false
	_key(KEY_END)
	_key(KEY_ENTER)
	if not _check(gear._catalog.rows.is_empty() and gear._catalog.held.is_empty() and gear._equip.disabled
			and not gear._rows[0].visible and gear._quality.has_focus(),"При пустом отборе нельзя надеть скрытую вещь"): return false
	_key(KEY_DOWN)
	if not _check(gear._reset.has_focus(),"Из пустой выдачи нужен доступ к сбросу стрелкой"): return false
	_key(KEY_ENTER)
	return _check(gear._catalog.rows.size() == 44 and gear._rows[0].visible and gear._filter.has_focus()
			and commands.is_empty(),"Сброс с клавиатуры должен вернуть полный список без команд")


func _refresh_menu() -> bool:
	if not _tap(gear._quality): return false
	_key(KEY_END)
	gear.begin_refresh()
	gear.refresh_live(home,_mixed())
	if not _check(gear._choice.visible and gear._choice.source == gear._quality
			and gear._choice.buttons[3].has_focus() and gear._catalog.quality == 0,
			"Обновление должно оставить меню с выделенным пунктом без применения"): return false
	_key(KEY_ESCAPE)
	return _check(gear._quality.has_focus() and not gear._catalog.filtered(),"Esc должен закрыть список без применения")


func _direct_item() -> bool:
	if not _tap(gear._quality): return false
	_key(KEY_END)
	_key(KEY_ENTER)
	if not _check(gear._catalog.rows.size() == 1 and gear.selected_item_id() == "201",
			"Отбор по редкости без места должен показывать подходящую вещь"): return false
	var view := _mixed()
	view.focus_id = "203"
	gear.present(view)
	return _check(not gear._catalog.filtered() and gear._catalog.sort == 2 and gear._catalog.held == "203"
			and gear._chosen().id == "203" and gear._active_row()._item.id == "203",
			"Явный переход должен показать экземпляр, скрытый прежним фильтром редкости")


func _initial_items() -> bool:
	if not await _start(): return false
	if not _tap(game.get_node("Home")._buttons.gear) or not await _page("gear"): return false
	gear = game.get_node("Gear")
	await _resize(740,1.25)
	if not _tap(gear._inventory_tab): return false
	for place in gear._slots:
		if not _check(place._title in place.accessibility_name,"Полное название места должно быть доступно"): return false
	var captions := []
	for i in 2:
		var row = gear._rows[i]
		var art := preload("res://r02/gear/art.gd").new(row)
		var title: String = row.caption(art)
		captions.append(title)
		if not _check(art.width(title,13) <= row.size.x and "№"+row._item.id in title,
				"Короткие имена одинаковых вещей должны дополняться номером"): return false
		if not _tap(row): return false
		var pair: Control = gear._board.pair
		if not _check(pair.get_node("BagName").text+" "+pair.get_node("BagId").text == title
				and pair.get_node("WornId").text == "№"+gear._worn().id,
				"Имя и номер под значком должны совпадать с карточкой выбранной вещи"): return false
		_key(KEY_ESCAPE)
	return _check(captions[0] != captions[1],"Одноимённые вещи в сумке должны различаться")


func _run() -> void:
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			gear = Gear.instantiate()
			root.add_child(gear)
			gear.equip_requested.connect(func(key): commands.append(key))
			gear.unequip_requested.connect(func(key): commands.append(key))
			gear.close_requested.connect(func(): commands.append("close"))
			await _resize(width,zoom)
			gear.present(_mixed())
			if not _filter_and_sort() or not _return_to_item(): return
			if not _empty_and_reset() or not _refresh_menu() or not _direct_item(): return
			gear.free()
	if not await _initial_items(): return
	print("GEAR_FILTERS_OK")
	quit(0)
