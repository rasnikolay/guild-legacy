extends SceneTree

const Fittings := preload("res://studio/desktop/yard/fittings.gd")
var errors := preload("res://verification/desktop_entry.gd").Errors.new()
var drawn := false


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not errors.failed:
		push_error(clue)


func _run() -> void:
	_atlas()
	_swords()
	_swing()
	var canvas := Node2D.new()
	root.add_child(canvas)
	canvas.draw.connect(_render.bind(canvas), CONNECT_ONE_SHOT)
	canvas.queue_redraw()
	await process_frame
	await process_frame
	_expect(drawn and canvas.get_child_count() == 0, "Предметы должны рисоваться без новых узлов")
	canvas.free()
	if not errors.failed:
		print("GL_YARD_FITTINGS_OK")
	quit(1 if errors.failed else 0)


func _atlas() -> void:
	var image := Fittings.ART.get_image()
	_expect(image != null and image.has_mipmaps(), "При отдалении нужны уменьшенные копии рисунка")
	if image == null: return
	var stand := _size(image, Fittings.STAND)
	var bench := _size(image, Fittings.BENCH)
	var frame := _size(image, Fittings.FRAME)
	var length := _size(image, Fittings.LONG_TUBE).y - _size(image, Fittings.SHORT_TUBE).y
	for cell: Rect2 in [Fittings.SWORD, Fittings.LEDGE, Fittings.GLINT]:
		_size(image, cell)
	_expect(stand.x >= 35 and stand.x <= 40, "Ширина стойки с тенью должна быть близка к 36, получено %s" % stand)
	_expect(bench.x >= 37 and bench.x <= 42 and bench.y >= 20 and bench.y <= 24,
			"Скамья с тенью должна умещаться в отведённом месте, получено %s" % bench)
	_expect(frame.x >= 32 and frame.x <= 37 and frame.y >= 40 and frame.y <= 44,
			"Рама с тенью должна умещаться в отведённом месте, получено %s" % frame)
	_expect(length > 6 and length < 7,
			"Левая подвеска должна быть длиннее правой")


func _size(image: Image, cell: Rect2) -> Vector2:
	var tile := image.get_region(Rect2i(cell.position * Fittings.PIXELS, cell.size * Fittings.PIXELS))
	var used := tile.get_used_rect()
	_expect(used.has_area() and Rect2i(Vector2i.ZERO, tile.get_size()).grow(-4).encloses(used),
			"У детали %s должен остаться прозрачный край" % cell)
	return Vector2(used.size) * (Fittings.MODEL / Fittings.PIXELS)


func _swords() -> void:
	for side in [-1, 1]:
		var grip := Vector2(Fittings.GUARD.x * side, Fittings.GUARD.y)
		var sword := Transform2D(Fittings.CROSSING * side, grip)
		var tip := sword * Vector2(0, 26.7)
		var top := sword * Vector2(0, -8.9)
		_expect(tip.x * side < -6 and absf(tip.x) < 9 and tip.y < -2 and tip.y > -4,
				"Оба клинка должны опираться на бортик за противоположной скобой")
		_expect(top.y < -31 and top.y > -33 and absf(top.x) < 16,
				"Рукояти должны выступать над рамой в пределах высоты стойки")


func _swing() -> void:
	_expect(Fittings.HINGES.size() == 2, "На раме должны оставаться две серьги")
	for i in 2:
		_expect(Fittings._sway(i, 8.2, 0.0) == 0.0, "При штиле подвески должны висеть отвесно")
		var previous := 0.0
		for frame in 1201:
			var angle := Fittings._sway(i, frame / 120.0, 1.0)
			var end: Vector2 = Fittings.HINGES[i] + Vector2(0, 27 if i == 0 else 20.5).rotated(angle)
			_expect(absf(end.x) > 3.8 and absf(end.x) < 6.7 and end.y < -5.0,
					"Кромки не должны задевать опоры, соседнюю трубку или землю")
			_expect(absf(angle - previous) < 0.001, "Качание должно быть непрерывным")
			previous = angle
		_expect(Fittings._sway(i, 6.83, 0.9) * Fittings._sway(i, 8.2, 0.9) < -0.001,
				"Ветер должен отклонять каждую трубку в обе стороны")


func _render(canvas: Node2D) -> void:
	var before := canvas.transform
	for shade: Color in [Color.WHITE, Color("6582a6")]:
		Fittings.rack(canvas, Vector2(120, 90), shade)
		Fittings.bandages(canvas, Vector2(210, 90), shade)
		Fittings.chimes(canvas, Vector2(300, 90), shade, 0.0, 0.0)
		Fittings.chimes(canvas, Vector2(390, 90), shade, 6.83, 0.9)
	_expect(canvas.transform == before and canvas.modulate == Color.WHITE,
			"Освещение и поворот предметов не должны менять положение или цвет двора")
	drawn = true
