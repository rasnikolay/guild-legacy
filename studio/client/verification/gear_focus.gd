extends "res://verification/wardrobe.gd"

# Одна и та же кнопка рисует разные экземпляры на страницах по 18 и 30.
func _stock_view() -> Dictionary:
	var view := _view(12)
	for key in ["focus_id","focus_slot","find_compare","ring_find_compare"]:
		view.erase(key)
	view.rows.clear()
	for i in 168:
		view.rows.append(_card(str(160+i),1+i%11))
	return view


func _hold_third(width: int, zoom: float) -> bool:
	await _resize(width,zoom)
	gear.present(_stock_view())
	for key in [KEY_HOME,KEY_PAGEDOWN,KEY_RIGHT,KEY_RIGHT]: _key(key)
	if not _tap(gear._rows[2]): return false
	var id := "295" if width == 1280 else "307"
	if width == 740:
		if not _check(gear._board.pair.visible and gear._compare_tab.has_focus() and not gear._rows[2].is_visible_in_tree()
				and gear._chosen().id == id,"Выбор должен сразу открыть сравнение той же вещи"): return false
		_key(KEY_ESCAPE)
		if not _check(gear._board.inventory_tab and gear._catalog.start == 18,"Esc должен вернуть на вторую страницу"): return false
	return _check(gear._catalog.held == id and gear._rows[2].has_focus() and commands.is_empty(),
			"удержана третья вещь второй страницы")


func _keep_focus(width: int, zoom: float) -> bool:
	if not await _hold_third(width,zoom): return false
	var id: String = gear.selected_item_id()
	await _resize(740 if width == 1280 else 1280,zoom)
	if not _check(gear._catalog.count == (18 if width == 1280 else 30),"новая вместимость страницы"): return false
	if not _check(gear._active_row().has_focus() and gear._active_row()._item.id == id,
			"после смены ширины фокус должен остаться на №"+id): return false
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	if not _check(commands == [{"op":"equip","key":"item-"+id}],"подтверждение той же вещи №"+id): return false
	commands.clear()
	gear.show_error("Отклонено")
	return true


func _removed() -> bool:
	if not await _hold_third(1280,1.25): return false
	var view := _stock_view()
	view.rows = view.rows.filter(func(row): return row.id != "295")
	gear.present(view)
	await _resize(740,1.25)
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	return _check(commands.is_empty() and gear._catalog.held.is_empty(),
			"при исчезновении вещи Enter не должен отправить команду для соседней")


func _grid_geometry() -> bool:
	var window := Rect2(Vector2.ZERO,root.size).grow(1)
	var occupied: Array[Control] = []
	for button in gear._board.get_children():
		if not button is Button or not button.is_visible_in_tree(): continue
		var rect := _bounds(button)
		if not _check(window.encloses(rect),"Кнопка сумки за границей · "+button.name): return false
		for other in occupied:
			if not _check(not rect.intersects(_bounds(other)),"Пересечение кнопок · "+button.name+" и "+other.name): return false
		occupied.append(button)
		if button in [gear._sort,gear._filter,gear._inventory_tab,gear._compare_tab]:
			var px: int = button.get_theme_font_size("font_size")
			var room: float = button.size.x-button.get_theme_stylebox("normal").get_minimum_size().x
			var width: float = button.get_theme_font("font").get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
			if not _check(width <= room,"Надпись должна помещаться · "+button.text): return false
	return _check(gear._rows[0].size.x >= (68 if gear._board.narrow else 50) and _visible(gear._rows[0])
			and gear._board.inventory_tab != gear._board.pair.visible,"Сетка и сравнение должны занимать свои области")


func _sort_and_return(width: int, zoom: float) -> bool:
	await _resize(1280,zoom)
	var view := _stock_view()
	for i in view.rows.size():
		var item: Dictionary = view.rows[i]
		item.color = ["#c6cfd3","#96caff","#9ce3b9",""][i%4]
		item.pinned = true
	gear.present(view)
	await _resize(width,zoom)
	if width == 740:
		if not _check(gear._compare_tab.has_focus() and gear._board.pair.visible and not gear._rows[0].visible,
				"При первом входе должны быть видны карточки"): return false
		_key(KEY_LEFT)
		_key(KEY_ENTER)
		if not _check(gear._board.inventory_tab and gear._active_row().has_focus(),"В сумку можно войти без мыши"): return false
	if not _tap(gear._filter): return false
	_key(KEY_HOME)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	if not _tap(gear._sort): return false
	_key(KEY_END)
	_key(KEY_ENTER)
	if not _check(gear._catalog.sort == 4 and gear._catalog.filter == 1 and gear._sort.has_focus(),
			"После смены сортировки фильтр и фокус должны сохраниться"): return false
	for i in 4:
		if not _check(gear._catalog.rows[i*42].color == ["#96caff","#9ce3b9","#c6cfd3",""][i],
				"Сначала должны идти редкие вещи, затем обычные, неизвестные — в конце"): return false
	if not _grid_geometry(): return false
	_key(KEY_HOME)
	_key(KEY_PAGEDOWN)
	_key(KEY_RIGHT)
	var id: String = gear.selected_item_id()
	var page: int = gear._catalog.start
	_key(KEY_ENTER)
	if not _check(gear._equip.has_focus() and gear._board.pair.visible and gear._chosen().id == id and commands.is_empty(),
			"Enter должен показать выбранную вещь без надевания"): return false
	if width == 740:
		if not _tap(gear._inventory_tab): return false
		if not _check(gear._rows[1].has_focus() and gear._rows[1]._item.id == id and gear._catalog.start == page
				and gear._catalog.filter == 1 and gear._catalog.sort == 4,"Возврат к выбранной вещи с прежним порядком и страницей"): return false
		if not _grid_geometry(): return false
	return true


func _initial_escape() -> bool:
	await _resize(740,1.25)
	gear.present(_stock_view())
	_key(KEY_ESCAPE)
	return _check(commands == ["close"],"Один Esc при входе должен закрыть экран")


func _run() -> void:
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			gear = Gear.instantiate()
			root.add_child(gear)
			gear.equip_requested.connect(func(key): commands.append(gear.item_request(key,"equip")))
			if not await _sort_and_return(width,zoom): return
			gear.free()
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.close_requested.connect(func(): commands.append("close"))
	if not await _initial_escape(): return
	commands.clear()
	gear.free()
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.equip_requested.connect(func(key): commands.append(gear.item_request(key,"equip")))
	gear.unequip_requested.connect(func(key): commands.append({"op":"unequip","key":key}))
	for width in [1280,740]:
		for zoom in [1.0,1.25]:
			if not await _keep_focus(width,zoom): return
	if not await _removed(): return
	gear.free()
	print("GEAR_FOCUS_OK")
	quit(0)
