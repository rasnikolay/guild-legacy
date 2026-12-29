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


func _run() -> void:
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
