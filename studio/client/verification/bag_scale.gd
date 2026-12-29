extends "res://verification/desktop_entry.gd"

# Тот же изолированный запуск с --fixed-fps 60. Координаты мыши — в окне,
# включая поля keep. Локальный ввод допускал бы щелчок за границей окна.
func _physical(button: Control) -> Rect2:
	return root.get_final_transform() * button.get_global_rect()


func _press_mouse(button: Button) -> bool:
	var point := _physical(button).get_center()
	if not _check(button.is_visible_in_tree() and not button.disabled and
			Rect2(Vector2.ZERO, Vector2(root.size)).has_point(point), "недоступная цель " + button.name): return false
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		root.push_input(event, false)
	return true


func _fits(bag) -> bool:
	var back: Button = bag._back
	var ring: Rect2 = back.get_global_transform() * Rect2(Vector2.ZERO, back.size).grow(3)
	var bounds: Rect2 = bag.get_global_rect().grow(0.1)
	if not _check(bounds.encloses(bag._stage.get_global_rect()) and bounds.encloses(ring)
			and not ring.intersects(bag._filters.get_global_rect())
			and not ring.intersects(bag._title.get_global_rect()), "выход и рамка фокуса должны помещаться в шапке"): return false
	var box := _physical(back)
	return _check(Rect2(Vector2.ZERO, Vector2(root.size)).encloses(box)
			and minf(box.size.x, box.size.y) >= 39.99, "цель щелчка " + str(box))


func _back_home(camera: Transform2D) -> bool:
	if not await _page("home"): return false
	var store = game.get_node("Home")._entrances.store
	for i in 60:
		if store.has_focus() and game.get_node("Outdoors").transform == camera: return true
		await process_frame
	return _check(false, "возврат камеры и фокуса к складу")


func _zoom_on_pause(doors) -> bool:
	if not _press_mouse(doors.gate) or not await _page("chapters"): return false
	var page = game.get_node("Chapters")
	if not _press_mouse(page.world.get_node("Go")): return false
	if not _press_mouse(page.labels.get_node("Action")) or not _press_mouse(page.lineup.start) or not await _page("chapters"): return false
	if not _press_mouse(page.labels.get_node("Pause")): return false
	var paused_at: float = page.field.frame
	root.content_scale_factor = 1.25
	for i in 3: await process_frame
	if not _check(page.field.paused and page.field.frame == paused_at, "пауза при изменении масштаба"): return false
	if not await _finish_first(page): return false
	_key(KEY_ESCAPE)
	if not _check(not page._watching and game.page == "chapters", "возврат к этапу"): return false
	_key(KEY_ESCAPE)
	if not _check(page.world.visible, "возврат к карте"): return false
	return await _return_to(doors.gate)


func _resize_with_focus(bag, width: int, context: Dictionary) -> bool:
	for target in [1280 if width == 740 else 740, width]:
		root.size = Vector2i(target, 720)
		await process_frame
		if not _fits(bag): return false
	for zoom in [1.1, 1.25]:
		root.content_scale_factor = zoom
		await process_frame
		if not _fits(bag): return false
	return _check(bag._back.has_focus() and bag.forge_context() == context,
			"фокус и фильтр после изменения размера")


func _journey(width: int) -> bool:
	root.size = Vector2i(width, 720)
	root.content_scale_factor = 1.0
	for i in 3: await process_frame
	var doors = game.get_node("Home")._entrances
	var camera: Transform2D = game.get_node("Outdoors").transform
	var hero: String = game.snapshot.hero_id
	var bag = game.get_node("Bag")
	if not _press_mouse(doors.store) or not await _page("bag") or not _fits(bag): return false
	if not _check(not bag._rows.is_empty(), "предмет для проверки фильтра"): return false
	var item: String = bag._rows.keys().front()
	bag._search.clear()
	bag._search.insert_text_at_caret("№" + item)
	await process_frame
	await process_frame
	if not _check(bag._selected == item and bag._filtered.size() == 1, "фильтр по номеру"): return false
	var context: Dictionary = bag.forge_context()
	if not _press_mouse(bag._back) or not await _back_home(camera): return false
	if not await _zoom_on_pause(doors): return false
	camera = game.get_node("Outdoors").transform
	var canvas: Vector2i = game.get_node("Home")._previous_canvas

	for method in ["мышь", "Enter", "Esc"]:
		if not _press_mouse(doors.store) or not await _page("bag") or not _fits(bag): return false
		if not _check(root.content_scale_size == Vector2i(width,720) and root.content_scale_factor == 1.25
				and bag._layout._canvas == canvas and _physical(bag._stage).size.is_equal_approx(Vector2(width,720)),
				"сумка использует всё окно без изменения масштаба и помнит прежний холст"): return false
		if not _check(bag.forge_context() == context and game.snapshot.hero_id == hero,
				"фильтр, предмет и герой после возврата"): return false
		match method:
			"мышь":
				print("GL_BAG_SCALE ", root.size, " ", _physical(bag._back))
				if not _press_mouse(bag._back): return false
			"Enter":
				for i in 32:
					if bag._back.has_focus(): break
					_key(KEY_TAB)
				if not _check(bag._back.has_focus(), "переход к выходу по Tab"): return false
				if not await _resize_with_focus(bag, width, context): return false
				_key(KEY_ENTER)
			"Esc":
				_key(KEY_ESCAPE)
		if not await _back_home(camera): return false
		if not _check(game.get_node("Home")._previous_canvas == canvas and root.content_scale_factor == 1.25,
				"при выходе сумка возвращает прежние настройки окна"): return false
	return true


func _run() -> void:
	if not await _start(): return
	game._send({"op":"saves"})
	if not await _page("saves"): return
	game._send({"op":"create", "guild":"Дом", "founder":"Основатель"})
	if not await _page("home"): return
	# После однократного создания продолжения контекст проверяем в одной кампании.
	var gate = game.get_node("Home")._entrances.gate
	if not _press_mouse(gate) or not await _page("chapters"): return
	var chapters = game.get_node("Chapters")
	if chapters.view.copy:
		if not _press_mouse(chapters.world.get_node("Go")): return
		if not _press_mouse(chapters.labels.get_node("Action")) or not await _page("saves"): return
		if not _press_mouse(game.get_node("Saves")._confirm) or not await _page("chapters"): return
	_key(KEY_ESCAPE)
	if not await _page("home"): return
	for width in [740, 1280]:
		if not await _journey(width): return
	print("GL_BAG_SCALE_OK")
	quit(0)
