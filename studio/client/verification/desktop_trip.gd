extends "res://verification/desktop_entry.gd"

const Warehouse := preload("res://studio/desktop/warehouse.gd")
var sent := []


func _mouse(pt: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = root.get_final_transform() * pt
	event.global_position = event.position
	event.pressed = down
	root.push_input(event)


func _move_to(point: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	move.position = root.get_final_transform() * point
	move.global_position = move.position
	root.push_input(move)


func _battle(home: Control) -> bool:
	_click(home._entrances.gate)
	if not await _page("chapters"): return false
	var page = game.get_node("Chapters")
	if page.view.copy:
		_click(page.world.get_node("Go"))
		print("GL_DESKTOP_COPY")
		_click(page.labels.get_node("Action"))
		if not await _page("saves"): return false
		_click(game.get_node("Saves")._confirm)
		if not await _page("chapters"): return false
		# При создании продолжения смена кампании сбрасывает предыдущий адрес.
		if not await _return_to(home._entrances.road): return false
		_click(home._entrances.gate)
		if not await _page("chapters"): return false
	if not _check(page.view.goal == 1 and not page.view.copy, "новая глава"): return false
	_click(page.world.get_node("Go"))
	_click(page.labels.get_node("Action"))
	_click(page.lineup.start)
	if not await _page("chapters"): return false
	if not _check(page._watching and page.receipt.last.stage == 1, "должна открыться запись боя"): return false
	var frame: int = page.field.frame
	for i in 12:
		await process_frame
	if not _check(page.field.frame > frame, "запись боя должна двигаться"): return false
	if not await _finish_first(page): return false
	_key(KEY_ESCAPE)
	if not _check(not page._watching and game.page == "chapters", "первый выход к главе"): return false
	_key(KEY_ESCAPE)
	if not _check(page.world.visible, "второй выход к карте"): return false
	return await _return_to(home._entrances.gate)


func _store(home: Control, yard: Node2D) -> bool:
	var start := yard.transform
	var hero: String = game.snapshot.hero_id
	var roof := start * (Warehouse.ORIGIN - Vector2(0, 60) * Warehouse.UNIT)
	var end := roof + Vector2(63, 23)
	_mouse(roof, true)
	_move_to(end)
	_move_to(roof)
	_mouse(roof, false)
	if not _check(yard.transform == start and not home._busy, "возврат мыши не должен превращать жест в щелчок"): return false
	_mouse(roof, true)
	_move_to(end)
	_mouse(end, false)
	for i in 20:
		await process_frame
	if not _check(sent.is_empty() and game.page == "home" and yard.position.is_equal_approx(start.origin + Vector2(63, 23)),
			"перетаскивание с крыши должно только сдвинуть двор"): return false
	var before := yard.position
	_key(KEY_D)
	if not _check(yard.position.x < before.x and is_equal_approx(yard.position.y, before.y), "сдвиг с клавиатуры"): return false
	var camera := yard.transform
	var door := camera * Warehouse.DOOR
	for i in 2:
		_mouse(door, true)
		_mouse(door, false)
	for i in 6:
		await process_frame
	if not _check(yard.transform != camera and sent.is_empty(), "камера должна начать движение к двери"): return false
	if not await _page("bag"): return false
	if not _check(sent == ["bag"] and game.get_node("Bag")._stage.visible, "один вход в настоящую сумку"): return false
	var near := yard.transform
	if not _check((near * Warehouse.DOOR).is_equal_approx(Vector2(856, 492)), "дверь должна быть в центре обзора склада"): return false
	var bag = game.get_node("Bag")
	bag._search.insert_text_at_caret("щит")
	_click(bag._back)
	if not await _page("home"): return false
	if not _check(yard.transform != camera and yard.transform != near, "камера должна отъезжать от склада"): return false
	if not await _wait_for_camera(): return false
	return _check(yard.transform == camera and home._entrances.store.has_focus() and game.snapshot.hero_id == hero,
			"возврат к точной позиции, герою и складу")


func _cancel(home: Control, yard: Node2D) -> bool:
	sent.clear()
	var camera := yard.transform
	_key(KEY_ENTER)
	for i in 5:
		await process_frame
	if not _check(yard.transform != camera, "Enter должен начать приближение"): return false
	_key(KEY_ESCAPE)
	# Отмена действует сразу. За оставшееся время движения вход не должен сработать.
	await create_timer(home.Panorama.DURATION).timeout
	return _check(sent.is_empty() and not home._busy and game.page == "home"
			and yard.transform == camera and home._entrances.store.has_focus(),
			"Esc при движении к двери должен отменить вход")


func _edges(home: Control, yard: Node2D) -> bool:
	for i in 10:
		_key(KEY_PLUS)
	if not await _wait_for_camera(): return false
	for key in [KEY_A, KEY_D]:
		sent.clear()
		for i in ceili(1280 * (yard.scale.x - 1.0) * 60 / home.Panorama.SPEED) + 1:
			_key(key)
		var camera := yard.transform
		if not _check(is_equal_approx(camera.origin.x, 0.0 if key == KEY_A else 1280.0 * (1.0 - camera.x.x))
				and not home._entrances.store.facade.has_area(), "достигнут край панорамы при 200%"): return false
		if not _check(home._entrances.store.direction.x * (1 if key == KEY_A else -1) > 0,
				"вывеска должна указывать в сторону двери"): return false
		if key == KEY_A:
			_click(home._entrances.store)
		else:
			_key(KEY_F3)
			_key(KEY_LEFT)
			_key(KEY_ENTER)
		if not await _page("bag"): return false
		if not _check(sent == ["bag"], "один вход с края панорамы"): return false
		if not _check(game.get_node("Bag")._search.text == "щит", "при повторном входе должен сохраниться поиск"): return false
		if not await _return_to(home._entrances.store): return false
		if not _check(yard.transform == camera and home._zoom == 2, "возврат к краю панорамы"): return false
	_key(KEY_0)
	if not await _wait_for_camera(): return false
	if not _check(yard.transform.is_equal_approx(yard.yard_transform(0.8)) and home._zoom == 0.8, "0 должен показать весь двор"): return false
	_key(KEY_HOME)
	if not await _wait_for_camera(): return false
	return _check(yard.transform.is_equal_approx(yard.yard_transform(1.0)), "сброс к исходному виду")


func _run() -> void:
	if not await _start(): return
	root.size = Vector2i(1920, 1080)
	var home = game.get_node("Home")
	var yard = game.get_node("Outdoors")
	game._send({"op":"saves"})
	if not await _page("saves"): return
	game._send({"op":"create", "guild":"Дом", "founder":"Основатель"})
	if not await _page("home"): return
	if not await _battle(home): return
	home.requested.connect(func(op): sent.append(op))
	if not await _store(home, yard): return
	if not await _cancel(home, yard): return
	if not await _edges(home, yard): return
	print("GL_DESKTOP_TRIP_OK")
	quit(0)
