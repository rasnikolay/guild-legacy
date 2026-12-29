extends "res://verification/desktop_click.gd"

const Warehouse := preload("res://studio/desktop/warehouse.gd")
var canvas: Vector2i
var mode: Window.ContentScaleMode
var aspect: Window.ContentScaleAspect


func _restored(zoom: float) -> bool:
	var expected := canvas
	if is_instance_valid(game) and game.page == "bag":
		expected = Vector2i(clampi(roundi(720.0 * root.size.x / root.size.y),740,1280),720)
	var ratio := Window.CONTENT_SCALE_ASPECT_EXPAND if is_instance_valid(game) and game._settings.visible else aspect
	return _check(root.content_scale_size == expected and root.content_scale_mode == mode
			and root.content_scale_aspect == ratio and is_equal_approx(root.content_scale_factor, zoom),
			"после выхода из двора должны восстановиться параметры соседнего экрана")


func _bounds(node: Control) -> Rect2:
	return root.get_final_transform() * node.get_global_rect()


func _controls(home: Control) -> bool:
	var frame := (root.get_final_transform() * root.get_visible_rect()).intersection(Rect2(Vector2.ZERO,root.size))
	var buttons: Array = home._entrances.actions.values()
	buttons.append_array([home._settings, home._lands, home._stocks, home._menu, home._place, home._weather])
	for button: Button in buttons:
		var ring := root.get_final_transform() * button.get_global_rect().grow(4)
		var pixels := _bounds(button).size
		if not _check(frame.encloses(ring) and minf(pixels.x, pixels.y) >= 39.99,
				"рамка и цель щелчка " + button.name + str(ring)): return false
	return true


func _zoomed(home: Control, expected: float) -> bool:
	# Нажатия меняют цель сразу. Камера и входы догоняют её за несколько тактов.
	if not _check(is_equal_approx(home._target_zoom, expected), "цель после нажатия " + str(expected)): return false
	if not await _wait_for_camera(): return false
	return _check(is_equal_approx(home._zoom, expected), "достигнутый масштаб " + str(expected))


func _overview(home: Control) -> bool:
	_key(KEY_HOME)
	if not await _zoomed(home, 1.0): return false
	_key(KEY_MINUS)
	if not await _zoomed(home, 0.9): return false
	for i in 3: _key(KEY_PLUS)
	if not await _zoomed(home, 1.2): return false
	_key(KEY_W)
	_key(KEY_A)
	return _check(is_equal_approx(home._zoom, 1.2), "сохранить 120% при сдвиге")


func _pause(home: Control, page: Control, zoom: float) -> bool:
	_tap(_pixel(home._entrances.gate))
	if not await _page("chapters"): return false
	_tap(_pixel(page.world.get_node("Go")))
	_tap(_pixel(page.labels.get_node("Action")))
	_tap(_pixel(page.lineup.start))
	if not await _page("chapters"): return false
	_tap(_pixel(page.labels.get_node("Pause")))
	var frame: float = page.field.frame
	root.content_scale_factor = zoom
	for i in 3: await process_frame
	if not _check(page.field.paused and page.field.frame == frame, "при смене масштаба бой остаётся на паузе"): return false
	if page._first_playback and not await _finish_first(page): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	return await _return_to(home._entrances.gate)


func _warehouse(home: Control, zoom: float) -> bool:
	var yard = game.get_node("Outdoors")
	var before: Transform2D = yard.transform
	var pixel := root.get_final_transform() * before * Warehouse.DOOR
	_tap(pixel)
	if not await _page("bag") or not _restored(zoom): return false
	if not _second(pixel) or not _check(landed.is_empty(), "второй щелчок не должен попадать в сумку"): return false
	var back := _pixel(game.get_node("Bag")._back)
	_tap(back)
	if not await _page("home"): return false
	if not _second(back) or not _check(landed.is_empty(), "повтор выхода из сумки"): return false
	if not await _wait_for_camera(): return false
	return _check(home._entrances.store.has_focus() and yard.transform == before, "к складу с прежней камерой")


func _map_again(home: Control, page: Control) -> bool:
	var progress: int = page.cleared
	var point := _pixel(home._entrances.gate)
	_tap(point)
	if not await _page("chapters"): return false
	if not _check(page._previous_size == canvas, "главы должны получить исходный холст окна"): return false
	if not _second(point) or not await _page("chapters"): return false
	if not _check(landed.is_empty() and not page._watching and page.cleared == progress and orders.is_empty(),
			"повторный щелчок не должен запускать бой"): return false
	return await _return_to(home._entrances.gate)


func _run() -> void:
	canvas = root.content_scale_size
	mode = root.content_scale_mode
	aspect = root.content_scale_aspect
	if not await _start(): return
	root.size = Vector2i(1280,720)
	var home = game.get_node("Home")
	var page = game.get_node("Chapters")
	if not await _prepare(home, page): return
	page.requested.connect(func(data):
		if data.op == "chapter": orders.append(data.order.kind))
	if not await _overview(home): return
	for width in [1280,740]:
		root.size = Vector2i(width,720)
		for zoom in [1.0,1.1,1.25]:
			root.content_scale_factor = 1.0
			for i in 3: await process_frame
			var camera: Transform2D = game.get_node("Outdoors").transform
			var before: Vector2 = camera.affine_inverse() * (home._panorama.frame * 0.5)
			if not await _pause(home, page, zoom): return
			print("GL_YARD_SIZE ",width," ",zoom," ",home.size, " ", _bounds(home._settings)," ",_bounds(home._entrances.gate))
			# В узком окне при смене масштаба интерфейса логическая высота округляется.
			# Сравниваем видимую точку в координатах двора, а не матрицы разных холстов.
			var after: Vector2 = game.get_node("Outdoors").transform.affine_inverse() * (home._panorama.frame * 0.5)
			if not _check(before.distance_to(after) < 0.5, "точка обзора после паузы"): return
			if not _controls(home): return
			orders.clear()
			if not await _warehouse(home, zoom) or not await _map_again(home, page): return
			_key(KEY_LEFT)
			if not _check(home._entrances.store.has_focus(), "с ворот к складу по стрелке"): return
			_key(KEY_ENTER)
			if not await _page("bag") or not _restored(zoom): return
			if not await _return_to(home._entrances.store): return
			var restored: Transform2D = game.get_node("Outdoors").transform
			_tap(_pixel(home._settings))
			if not _check(game._settings.visible, "переход в настройки") or not _restored(zoom): return
			_key(KEY_ESCAPE)
			await process_frame
			if not _check(home._settings.has_focus() and game.get_node("Outdoors").transform.is_equal_approx(restored),
					"фокус и камера при возврате из настроек"): return
			if not await _overview(home): return
	root.remove_child(game)
	game.free()
	if not _restored(1.25): return
	print("GL_DESKTOP_SCALE_OK")
	quit(0)
