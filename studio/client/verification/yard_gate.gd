extends "res://verification/desktop_click.gd"

const Geometry := preload("res://studio/desktop/yard/geometry.gd")


func _arch(home: Control, page: Control) -> bool:
	var gate = home._entrances.gate
	var view: Transform2D = game.get_node("Outdoors").transform
	var opening := view * Geometry.GATE_DOOR
	var point := (root.get_final_transform() * opening).round()
	if not _check(gate.facade.has_point(opening - gate.position) and gate.direction.is_zero_approx()
			and gate.board != null, "проём ворот должен быть связан с вывеской"): return false
	var progress: int = page.cleared
	_tap(point)
	if not _check(home._target_zoom == 1.0, "центр арки не должен приближать двор"): return false
	if not await _page("chapters") or not _second(point): return false
	if not await _page("chapters") or not _check(landed.is_empty() and not page._watching
			and page.cleared == progress and orders.is_empty(), "повтор щелчка по арке не начинает бой"): return false
	if not await _return_to(gate): return false
	return _check(view == game.get_node("Outdoors").transform, "вернуть прежнюю камеру")


func _tools(home: Control) -> bool:
	_tap(_pixel(home._settings))
	if not _check(game._settings.visible, "настройки слева от арки"): return false
	_key(KEY_ESCAPE)
	await process_frame
	_tap(_pixel(home._zoom_up))
	if not _check(is_equal_approx(home._target_zoom, 1.1), "плюс должен приближать двор"): return false
	for i in 9: _tap(_pixel(home._zoom_up))
	if not await _wait_for_camera() or not _check(home._zoom == 2, "увеличение до 200%"): return false
	_tap(_pixel(home._place))
	if not _check(home._side == 1, "смена вида справа от арки"): return false
	_tap(_pixel(home._place))
	_tap(_pixel(home._zoom_down))
	if not _check(is_equal_approx(home._target_zoom, 1.9), "минус должен отдалять двор"): return false
	_tap(_pixel(home._zoom_reset))
	if not await _wait_for_camera(): return false
	return _check(home._zoom == 1.0 and home._side == 0, "вернуться к 100%")


func _run() -> void:
	var dir := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and dir.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == dir and OS.get_user_data_dir().begins_with(dir + "/"),
			"нужны Dummy и изолированный HOME"): return
	if not await _start(): return
	var home = game.get_node("Home")
	var page = game.get_node("Chapters")
	if not await _prepare(home, page): return
	page.requested.connect(func(data):
		if data.op == "chapter": orders.append(data.order.kind))
	for size in [Vector2i(740, 720), Vector2i(1280, 720), Vector2i(1710, 1040)]:
		for factor in [1.0, 1.25]:
			root.size = size
			root.content_scale_factor = factor
			for i in 3: await process_frame
			if not await _arch(home, page) or not await _tools(home): return
	print("GL_YARD_GATE_OK")
	quit()
