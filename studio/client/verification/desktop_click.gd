extends "res://verification/desktop_entry.gd"

# Точки всегда заданы в пикселях окна. Между нажатиями главы могут поменять холст.
var orders := []
var landed := []


func _tap(point: Vector2, twice := false, button := MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = point
		event.global_position = point
		event.double_click = twice and down
		event.pressed = down
		root.push_input(event)


func _pixel(button: Button) -> Vector2:
	return root.get_final_transform() * button.get_global_rect().get_center()


func _observe(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		landed.append(event.pressed)


func _second(point: Vector2, button := MOUSE_BUTTON_LEFT) -> bool:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion)
	var under := root.gui_get_hovered_control()
	landed.clear()
	if not _check(under != null, "под указателем должен быть доступный элемент"): return false
	under.gui_input.connect(_observe)
	_tap(point, true, button)
	if is_instance_valid(under):
		under.gui_input.disconnect(_observe)
	return true


func _prepare(home: Control, page: Control) -> bool:
	game._send({"op":"saves"})
	if not await _page("saves"): return false
	game._send({"op":"create", "guild":"Дом", "founder":"Основатель"})
	if not await _page("home"): return false
	_click(home._entrances.gate)
	if not await _page("chapters"): return false
	if not _check(page.world.is_visible_in_tree(), "главы должны начинаться с карты мира"): return false
	_click(page.world.get_node("Go"))
	if page.view.copy:
		_click(page.labels.get_node("Action"))
		if not await _page("saves"): return false
		_click(game.get_node("Saves")._confirm)
		if not await _page("chapters"): return false
		if page.world.visible: _click(page.world.get_node("Go"))
	if not _check(page.board.is_visible_in_tree() and page.cleared == 0 and not page.view.copy, "нужна новая кампания для глав"): return false
	_key(KEY_ESCAPE)
	if not _check(page.world.is_visible_in_tree(), "выйти из этапа на карту мира"): return false
	_key(KEY_ESCAPE)
	return await _page("home")


func _store(home: Control) -> bool:
	var yard = game.get_node("Outdoors")
	var before: Transform2D = yard.transform
	var point := _pixel(home._entrances.store)
	_tap(point)
	if not await _page("bag"): return false
	if not _second(point): return false
	if not _check(landed.is_empty() and game.pending == "" and game.page == "bag",
			"продолжение щелчка по складу не должно попадать в сумку"): return false
	var back := _pixel(game.get_node("Bag")._back)
	_tap(back)
	if not await _page("home"): return false
	if not _second(back): return false
	if not await _wait_for_camera(): return false
	return _check(landed.is_empty() and game.page == "home" and home._entrances.store.has_focus()
			and yard.transform == before, "возврат из сумки в ту же точку без сквозного нажатия")


func _gate(home: Control, page: Control, point: Vector2, delay: int) -> bool:
	if not _check(home._entrances.gate.get_global_rect().has_point(root.get_final_transform().affine_inverse() * point),
			"первая точка должна попадать в ворота"): return false
	var before := Time.get_ticks_msec()
	_tap(point)
	if not await _page("chapters"): return false
	if not _check(page.world.is_visible_in_tree() and not page.board.visible,
			"за воротами должна быть карта мира, команда боя скрыта"): return false
	while Time.get_ticks_msec() - before < delay:
		await process_frame
	print("GL_DESKTOP_GATE ",root.size," ",point," ",Time.get_ticks_msec()-before," ms")
	if not _second(point + (Vector2(2,1) if root.size.x == 740 else Vector2.ZERO)): return false
	if not await _page("chapters"): return false
	return _check(orders.is_empty() and page.world.visible and page.cleared == 0 and not page._watching and landed.is_empty(),
			"двойной щелчок должен открыть только карту, команд боя %d, пройдено %d" % [orders.size(), page.cleared])


func _separate_clicks(page: Control, point: Vector2) -> bool:
	_tap(point)
	if not await _page("chapters"): return false
	if not _second(point, MOUSE_BUTTON_RIGHT): return false
	if not _check(landed == [true,false], "другая кнопка мыши должна пройти"): return false
	# Главы отсекают обе фазы double_click. Выход в другой точке — самостоятельное нажатие.
	var back: Button = page.world.get_node("Back")
	landed.clear()
	back.gui_input.connect(_observe)
	_tap(_pixel(back))
	if is_instance_valid(back): back.gui_input.disconnect(_observe)
	if not _check(landed == [true,false], "кнопка выхода должна получить нажатие и отпускание"): return false
	return await _page("home")


func _other_target(home: Control) -> bool:
	# На переходе во двор из сумки проверяем именно радиус защиты двора.
	# Помеченное повторным нажатие вдали от входа должно пройти сразу.
	var point := _pixel(home._entrances.store)
	_tap(point)
	if not await _page("bag"): return false
	var back := _pixel(game.get_node("Bag")._back)
	if not _check(back.distance_to(point) > home._transition_click.RADIUS, "выход должен быть вдали от склада"): return false
	if not _second(back): return false
	if not _check(landed == [true,false], "помеченный щелчок в другой точке должен пройти целиком"): return false
	if not await _page("home") or not await _wait_for_camera(): return false
	return _check(home._entrances.store.has_focus(), "возврат к складу по одному щелчку в другой точке")


func _run() -> void:
	if not await _start(): return
	root.size = Vector2i(1280,720)
	var home = game.get_node("Home")
	var page = game.get_node("Chapters")
	if not await _prepare(home, page): return
	page.requested.connect(func(data):
		if data.op == "chapter": orders.append(data.order.kind))
	if not await _gate(home, page, _pixel(home._entrances.gate), 130): return
	if not await _return_to(home._entrances.gate): return
	if not await _separate_clicks(page, _pixel(home._entrances.gate)): return
	if not await _other_target(home): return

	for width in [740,1280]:
		root.size = Vector2i(width,720)
		await process_frame
		_key(KEY_HOME)
		if not await _wait_for_camera(): return
		for i in 2: _key(KEY_PLUS)
		if not await _wait_for_camera(): return
		_key(KEY_W)
		_key(KEY_A)
		if not await _store(home): return
		var point := _pixel(home._entrances.gate)
		if not _check(Rect2(Vector2.ZERO,root.size).has_point(point), "ворота доступны после обзора"): return
		if not await _gate(home, page, point, 70): return
		if not await _return_to(home._entrances.gate): return
	# Два самостоятельных нажатия в той же точке, без ожидания после открытия.
	var launch := _pixel(home._entrances.gate)
	_tap(launch)
	if not await _page("chapters"): return
	var go: Button = page.world.get_node("Go")
	if not _check(go.is_visible_in_tree() and not go.disabled, "переход к этапу доступен"): return
	var entry := _pixel(go)
	_tap(entry)
	if not _check(page.board.is_visible_in_tree() and not page.world.visible, "самостоятельный переход к этапу"): return
	if not _second(entry) or not await _page("chapters"): return
	if not _check(landed.is_empty() and orders.is_empty() and page.cleared == 0, "двойной щелчок по переходу не запускает бой"): return
	var single: Button = page.labels.get_node("Action")
	if not _check(single.is_visible_in_tree() and not single.disabled, "нужна команда одного боя"): return
	launch = _pixel(single)
	_tap(launch)
	if not _check(page.lineup.visible and orders.is_empty() and page.cleared == 0, "подготовка до старта"): return
	launch = _pixel(page.lineup.start)
	_tap(launch)
	if not await _page("chapters"): return
	if not _check(orders == ["deploy"] and page.cleared == 1 and page._watching, "прогресс только после явного боя"): return
	var revision: String = game.snapshot.revision
	if not _second(launch): return
	if not await _page("chapters"): return
	if not _check(landed.is_empty() and game.pending == "" and orders == ["deploy"] and page._watching
			and page.cleared == 1 and game.snapshot.revision == revision,
			"продолжение двойного щелчка не должно запустить второй бой или изменить результат"): return
	print("GL_DESKTOP_CLICK_OK")
	quit(0)
