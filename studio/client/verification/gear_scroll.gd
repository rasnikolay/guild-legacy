extends "res://verification/wardrobe.gd"

func _row_in_view() -> bool:
	var owner := root.gui_get_focus_owner()
	return owner is Button and owner in gear._choice.buttons and _bounds(gear._choice.scroll).grow(1).encloses(_bounds(owner))


func _page_choice(start: Key, step: Key) -> bool:
	if not _tap(gear._filter): return false
	for i in 3: await process_frame
	_key(start)
	await process_frame
	var old: int = gear._choice.buttons.find(root.gui_get_focus_owner())
	_key(step)
	for i in 2: await process_frame
	var next: int = gear._choice.buttons.find(root.gui_get_focus_owner())
	if not _check(_row_in_view() and (next < old if step == KEY_PAGEUP else next > old),
			"после прокрутки страницы фокус должен перейти на видимую строку"): return false
	_key(KEY_ENTER)
	return _check(gear._catalog.filter == next and gear._filter.has_focus(),"применить только видимую строку")


func _wheel(down: bool) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
		event.position = _bounds(gear._choice.scroll).get_center()
		event.global_position = event.position
		event.factor = 1.0
		event.pressed = pressed
		root.push_input(event,false)


func _mouse_scroll() -> bool:
	var saved: int = gear._catalog.filter
	if not _tap(gear._filter): return false
	for i in 3: await process_frame
	if not _check(_row_in_view() and gear._choice.buttons[saved].has_focus(),"повторное открытие на выбранной строке"): return false
	_key(KEY_HOME)
	for down in [true,false]:
		for i in 8:
			_wheel(down)
			await process_frame
		var distance: int = gear._choice.scroll.scroll_vertical
		if not _check((distance > 0) == down and _row_in_view(),"колесо должно оставлять выбор в поле зрения"): return false
	_key(KEY_ESCAPE)
	if not _check(gear._filter.has_focus() and gear._catalog.filter == saved,"прокрутка с отменой"): return false
	if not _tap(gear._filter): return false
	for i in 3: await process_frame
	_key(KEY_END)
	await process_frame
	var point := _bounds(gear._choice.buttons[-2]).get_center()
	_edge(point,true)
	_wheel(false)
	await process_frame
	_edge(point,false)
	if not _check(gear._choice.visible and gear._catalog.filter == saved,"прокрутка внутри жеста отменяет выбор"): return false
	_key(KEY_END)
	await process_frame
	if not _tap(gear._choice.buttons[-2]): return false
	return _check(gear._catalog.filter == 16 and commands.is_empty(),"после прокрутки выбирается нажатая строка")


func _rapid_keys() -> bool:
	if not _tap(gear._filter): return false
	for i in 3: await process_frame
	_key(KEY_END)
	_key(KEY_PAGEUP)
	var current: int = gear._choice.buttons.find(root.gui_get_focus_owner())
	_key(KEY_ENTER)
	return _check(current < 17 and gear._catalog.filter == current and gear._filter.has_focus(),
			"быстрая последовательность не должна применять скрытый последний пункт")


func _run() -> void:
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.loadout_requested.connect(commands.append)
	gear.present(_view(12))
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			if not _inventory(): return
			if not await _page_choice(KEY_END,KEY_PAGEUP): return
			if not await _page_choice(KEY_HOME,KEY_PAGEDOWN): return
			if not await _mouse_scroll() or not await _rapid_keys(): return
	gear.free()
	print("GEAR_SCROLL_OK")
	quit(0)
