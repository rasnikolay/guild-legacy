extends "res://verification/wardrobe.gd"

# Нажатие и отпускание независимы. Событие движения может не прийти.
func _release(point: Vector2, cancelled := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.global_position = point
	event.canceled = cancelled
	root.push_input(event,false)


func _gestures(button: Button, neighbor: Button, width: int, zoom: float) -> bool:
	for i in 3: await process_frame
	var inside := _bounds(button).get_center()
	var next := _bounds(neighbor).get_center()
	var outside := _bounds(gear._equip).get_center()
	if _bounds(gear._choice.sheet).has_point(outside): outside = Vector2(26,26)
	var focus := root.gui_get_focus_owner()
	for end in [outside,next]:
		_edge(inside,true)
		_release(end)
		if not _check(gear._choice.visible and commands.is_empty(),
				"отпускание вне нажатой кнопки не должно отправлять команду"): return false
	_edge(inside,true)
	var motion := InputEventMouseMotion.new()
	motion.position = outside
	motion.global_position = outside
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion,false)
	_release(outside)
	if not _check(gear._choice.visible and commands.is_empty(),"уход с кнопки при перетаскивании"): return false
	_edge(inside,true)
	_release(inside,true)
	if not _check(gear._choice.visible and commands.is_empty(),"отменённое нажатие"): return false
	_edge(inside,true)
	await _resize(740 if width == 1280 else 1280,zoom)
	_release(_bounds(button).get_center())
	if not _check(gear._choice.visible and commands.is_empty() and focus.has_focus(),
			"смена ширины прерывает жест, оставляя выбор и фокус"): return false
	await _resize(width,zoom)
	return true


func _pick_person(width: int, zoom: float) -> bool:
	gear.present(_view(12))
	if not _tap(gear.heroes): return false
	var buttons: Array = gear._choice.buttons
	if not await _gestures(buttons[1],buttons[2],width,zoom): return false
	if not _tap(buttons[1]): return false
	if not _check(commands == [{"op":"select_hero","id":"2","page":"gear"}],
			"отдельный клик выбирает только второго героя"): return false
	commands.clear()
	return true


func _apply(width: int, zoom: float) -> bool:
	var view := _view(12)
	view.fit_offer = {"rows":[{"hero_name":"Герой","slot":2,"before":"А","after":"Б"}],"reason":"","key":"fresh"}
	gear.present(view)
	var buttons: Array = gear._choice.buttons
	if not await _gestures(buttons[1],buttons[0],width,zoom): return false
	_key(KEY_TAB)
	_key(KEY_ENTER)
	if not _check(commands == [{"op":"confirm","key":"fresh"}],"отдельное подтверждение с клавиатуры"): return false
	commands.clear()
	gear.show_error("Отклонено")
	return true


func _run() -> void:
	for id in ["1","2","3"]:
		home.heroes.append({"id":id,"level":1,"attack":12,"health":40,"busy_reason":"","name":"Герой "+id})
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.heroes.present(home)
	gear.loadout_requested.connect(commands.append)
	gear.equip_requested.connect(func(key): commands.append(gear.item_request(key,"equip")))
	gear.close_requested.connect(func(): commands.append("close"))
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			if not await _pick_person(width,zoom) or not await _apply(width,zoom): return
	gear.free()
	print("GEAR_GESTURE_OK")
	quit(0)
