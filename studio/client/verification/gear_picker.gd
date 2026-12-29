extends "res://verification/loot_route.gd"

# Точка снаружи списка попадает точно в действие. Сначала отменяем
# выбор героя, только отдельный следующий жест вправе поменять вещь.
var gear
var landed := []


func _edge(point: Vector2, down: bool, cancelled := false) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.canceled = cancelled
	root.push_input(event,false)


func _opened() -> bool:
	return gear._choice.visible


func _dropdown() -> bool:
	if not _tap(gear.heroes): return false
	for i in 3: await process_frame
	return _check(_opened(),"не открылся выбор героя")


func _cancel_on_action() -> bool:
	var original: Dictionary = game.snapshot.duplicate(true)
	var id: String = gear.selected_item_id()
	var point := _bounds(gear._equip).get_center()
	if not await _dropdown(): return false
	_edge(point,true)
	await process_frame
	_edge(point,false)
	for i in 3: await process_frame
	if not _check(landed.is_empty() and game.pending == "" and game.snapshot == original,
			"закрытие по фону не должно надевать вещь или посылать другие команды"): return false
	if not _check(not _opened() and gear.heroes.has_focus() and gear.selected_item_id() == id,
			"закрытие с возвратом к выбору героя"): return false
	if not await _dropdown(): return false
	var inside := _bounds(gear._choice.heading).get_center()
	_edge(inside,true)
	_edge(point,false)
	if not _check(_opened(),"жест из списка должен оставить выбор открытым"): return false
	_edge(point,true)
	_edge(inside,false)
	if not _check(_opened(),"жест внутрь не должен закрыть список"): return false
	_edge(point,true)
	_edge(point,false,true)
	if not _check(_opened(),"отменённое нажатие"): return false
	_key(KEY_ESCAPE)
	if not _check(not _opened() and gear.heroes.has_focus(),"Esc возвращает фокус"): return false
	_key(KEY_SPACE)
	if not _check(_opened(),"пробел открывает список"): return false
	_key(KEY_ENTER)
	if not _check(not _opened() and landed.is_empty() and game.snapshot == original and game.pending == "",
			"выбор текущего героя не отправляет команд"): return false
	_key(KEY_ENTER)
	if not _check(_opened(),"Enter открывает список"): return false
	_mouse(point)
	if not _check(not _opened() and landed.is_empty(),"фон закрывает список"): return false
	if not _tap(gear._equip) or not await _page("gear"): return false
	if not _check(landed == ["equip"] and gear._worn_id == id and int(game.snapshot.revision) == int(original.revision)+1,
			"после закрытия новый щелчок должен надеть вещь ровно один раз"): return false
	landed.clear()
	return true


func _run() -> void:
	if not await _start(): return
	if not _tap(game.get_node("Home")._buttons.gear) or not await _page("gear"): return
	gear = game.get_node("Gear")
	for action in ["equip","unequip","forge","trial","loadout"]:
		gear.connect(action+"_requested",func(_data): landed.append(action))
	gear.pin_requested.connect(func(_key,_pinned): landed.append("pin"))
	gear.page_requested.connect(func(_slot,_index): landed.append("page"))
	gear.close_requested.connect(func(): landed.append("close"))
	gear.retry_requested.connect(func(): landed.append("retry"))
	for width in [740,1280]:
		for zoom in [1.25,1.1,1.0]:
			await _resize(width,zoom)
			if gear._board.narrow and not _tap(gear._inventory_tab): return
			if not _tap(gear._rows[0]) or not _check(not gear._catalog.held.is_empty() and _visible(gear._equip),
					"свободная вещь удерживается"): return
			if not await _cancel_on_action(): return
	print("GEAR_PICKER_OK")
	quit(0)
