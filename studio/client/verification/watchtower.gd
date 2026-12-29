extends "res://verification/desktop_entry.gd"

# Точки на самой панораме, независимо от разметки кнопок.
const FIRE := Vector2(781, 534)
const PIER := Vector2(825, 604)
var home: Control
var tower: Button
var orders: Array[String] = []


func _point(world: Vector2) -> Vector2:
	return game.get_node("Outdoors").transform * world


func _button(point: Vector2, down: bool, index := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = root.get_final_transform() * point
	event.global_position = event.position
	event.button_index = index
	event.pressed = down
	root.push_input(event)


func _move(point: Vector2, held := false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = root.get_final_transform() * point
	event.global_position = event.position
	if held: event.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(event)


func _facade() -> bool:
	root.gui_release_focus()
	for point in [Vector2(781, 473), Vector2(735, 514), Vector2(818, 540),
			Vector2(748, 582), Vector2(782, 622), FIRE]:
		_move(_point(point))
		if not _check(root.gui_get_hovered_control() == tower,
				"крыша, окно и основание должны вести в башню " + str(point)): return false
	await process_frame
	await process_frame
	if not _check(tower.light.level > 0 and tower.caption == "Карта мира"
			and tower.accessibility_name == "Дозорная башня · Земли",
			"при наведении на огонь должна раскрыться подпись карты"): return false
	var label: Rect2 = tower.board.expanded()
	label.position += tower.global_position
	if not _check(root.get_visible_rect().encloses(label.grow(3)),
			"подпись с рамкой должна помещаться во дворе"): return false
	for other: Button in home._entrances.buildings:
		if other != tower and not _check(not label.intersects(other.get_global_rect()),
				"подпись карты не должна закрывать " + other.name): return false
	for section: Rect2 in home._entrances.gate.sections:
		if not _check(not label.intersects(home._panorama.view * section),
				"вывеска не должна перекрывать ворота"): return false
	_move(tower.get_global_rect().get_center())
	_move(label.position + Vector2(16, label.size.y / 2))
	return _check(root.gui_get_hovered_control() == tower,
			"раскрытая подпись и значок должны оставаться одной кнопкой")


func _drag(point: Vector2) -> bool:
	orders.clear()
	var before: Transform2D = home._panorama.view
	_move(point)
	_button(point, true)
	_move(point + Vector2(31, -17), true)
	if not _check(home._panorama.view != before and home._entrances.dragging,
			"башня должна передать перетаскивание камере"): return false
	# Отпускаем на исходной цели. Одного сравнения начальной и конечной точек мало.
	_move(point, true)
	_button(point, false)
	await process_frame
	return _check(orders.is_empty() and game.page == "home" and not home._entrances.dragging
			and before.is_equal_approx(home._panorama.view),
			"возврат мыши не должен превращать жест во вход")


func _zoom_at_fire() -> bool:
	var point := _point(FIRE)
	var zoom: float = home._zoom
	orders.clear()
	_move(point)
	_button(point, true)
	_button(point, true, MOUSE_BUTTON_WHEEL_UP)
	_button(point, false, MOUSE_BUTTON_WHEEL_UP)
	_button(point, false)
	if not await _wait_for_camera(): return false
	return _check(orders.is_empty() and is_equal_approx(home._zoom, zoom + 0.1)
			and _point(FIRE).distance_to(point) < 0.5,
			"колесо должно один раз приблизить огонь без входа на карту")


func _visit(source: Button, point: Vector2) -> bool:
	var lands: bool = source != home._entrances.gate
	var op := "world_lands" if lands else "chapters"
	var before: Transform2D = home._panorama.view
	orders.clear()
	_move(point)
	_button(point, true)
	_button(point, false)
	if not _check(orders == [op], "щелчок должен дать ровно одну команду " + op): return false
	if not await _page("chapters"): return false
	var atlas = game.get_node("Chapters").world
	if not _check(atlas.is_visible_in_tree() and atlas.showing_lands == lands,
			"на карте должен открыться нужный слой " + op): return false
	if not await _return_to(source): return false
	return _check(orders == [op] and before.is_equal_approx(home._panorama.view),
			"Esc должен сохранить ракурс без повторного входа")


func _run() -> void:
	root.size = Vector2i(1710, 1040)
	if not await _start(): return
	home = game.get_node("Home")
	tower = home._entrances.tower
	home.requested.connect(func(op: String): orders.append(op))
	for height in [1040, 1107]:
		root.size = Vector2i(1710, height)
		for factor in [1.0, 1.25]:
			root.content_scale_factor = factor
			await process_frame
			await process_frame
			if not await _facade(): return
			if not await _drag(_point(FIRE)): return
			if not await _drag(tower.get_global_rect().get_center()): return
			if not await _zoom_at_fire(): return
			if not await _visit(tower, _point(FIRE)): return
			_key(KEY_HOME)
			if not await _wait_for_camera(): return
			var top: Button = home._ledger.lands
			if not await _visit(top, top.get_global_rect().get_center()): return
			if not await _visit(tower, tower.get_global_rect().get_center()): return
			if not await _visit(home._entrances.gate, _point(PIER)): return
			_key(KEY_TAB)
			if not _check(tower.has_focus(), "с ворот Tab должен переходить к башне"): return
	print("GL_WATCHTOWER_OK")
	quit(0)
