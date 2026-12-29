extends SceneTree

# Вход через окно Studio. Данные учебные, без адаптера и профиля.
const Orbit := preload("res://r02/progress/guild_orbit.gd")
const STAGE := Vector2(1280, 720)
const MAP := Vector2(898, 590)
const CENTER := Vector2(449, 295)
const UNIT := 590.0 / 840.0
const MAIN := Vector2(120, -60)
const TALENT := Vector2(200, -60)
const SMALL := Vector2(180, -60)
const SECTORS := [Vector2(-163, -163), Vector2(-163, 163), Vector2(163, -163), Vector2(163, 163)]

var _orbit := Orbit.new()
var _stage := Control.new()
var _errors := preload("res://verification/desktop_entry.gd").Errors.new()
var _picks: Array[int] = []
var _zooms: Array[float] = []
var _panels := 0
var _failed := false


func _initialize() -> void:
	OS.add_logger(_errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _check(ok: bool, clue: String) -> void:
	if not ok:
		_failed = true
		push_error("Круг гильдии · %s · окно %s · текст %s" % [clue, root.size, root.content_scale_factor])


func _point(id: int, group: int, tier: int, offset: Vector2, icon: String) -> Dictionary:
	return {
		"id": id, "name": "Узел %d" % id if id != 0 else "Сердце гильдии",
		"group": group, "tier": tier, "x": 615.0 + offset.x, "y": 424.0 + offset.y,
		"rank": 0 if id != 0 else 1, "max": 8 if tier == -1 else 1,
		"cost": 1 if tier == -1 else (2 if id != 0 else 0),
		"icon": icon, "effect": "Учебное усиление на один ранг."
	}


func _data() -> Dictionary:
	var sample := {
		"hero": "1", "name": "Учебная гильдия", "key": "sample", "level": 1,
		"bonus": "+1%", "points": 12, "spent": 0, "locked": "", "reduced_motion": false,
		"nodes": [
			_point(0, -1, 0, Vector2.ZERO, "r"),
			_point(1, 0, 2, Vector2(-82, -82), "a0"),
			_point(2, 1, 2, Vector2(-82, 82), "b0"),
			_point(3, 2, 2, MAIN, "c0"),
			_point(4, 3, 2, Vector2(82, 82), "d0"),
			_point(5, 2, 1, TALENT, "c1"),
			_point(6, 2, -1, MAIN + Vector2(20, 0), "c2"),
			_point(7, 2, -1, SMALL, "c3"),
			_point(8, 2, 3, Vector2(255, -255), "c7"),
		],
		"edges": [[0, 1, false], [0, 2, false], [0, 3, false], [0, 4, false], [3, 4, true],
			[3, 6, false], [6, 7, false], [7, 5, false], [5, 8, false]],
	}
	# Как при чтении сообщения Studio, номера и ранги приходят из JSON.
	return JSON.parse_string(JSON.stringify(sample))


func _pixel(local: Vector2) -> Vector2:
	return root.get_final_transform() * (_orbit.get_global_transform() * local)


func _button(at: Vector2, down: bool, index := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = _pixel(at)
	event.global_position = event.position
	event.button_index = index
	event.pressed = down
	root.push_input(event)


func _move(at: Vector2, held := false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = _pixel(at)
	event.global_position = event.position
	if held:
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(event)


func _tap(at: Vector2, index := MOUSE_BUTTON_LEFT) -> void:
	_move(at)
	_button(at, true, index)
	_button(at, false, index)


func _key(code: Key, shift := false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.shift_pressed = shift
		event.pressed = down
		root.push_input(event, true)


func _select(id: int) -> void:
	_picks.append(id)
	_orbit.highlight(id, [])


func _reset() -> void:
	_orbit.setup(_data())
	_picks.clear()
	_zooms.clear()
	_panels = 0


func _layout(dimensions: Vector2i, zoom: float) -> void:
	root.size = dimensions
	root.content_scale_size = Vector2i(roundi(720.0 * dimensions.x / dimensions.y), 720)
	root.content_scale_factor = zoom
	await process_frame
	await process_frame
	var view := root.get_visible_rect().size
	var ratio := minf(view.x / STAGE.x, view.y / STAGE.y)
	_stage.scale = Vector2.ONE * ratio
	_stage.position = (view - STAGE * ratio) * 0.5
	await process_frame
	_check(root.size == dimensions and is_equal_approx(root.content_scale_factor, zoom),
			"Должны примениться размер окна и масштаб текста")
	var bounds := Rect2(_pixel(Vector2.ZERO), _pixel(MAP) - _pixel(Vector2.ZERO))
	var physical := minf(dimensions.x / STAGE.x, dimensions.y / STAGE.y)
	_check(_orbit.size == MAP and bounds.size.distance_to(MAP * physical) < 3.0
			and Rect2(Vector2.ZERO, dimensions).encloses(bounds),
			"Карта 898×590 должна помещаться в окно с равномерным масштабом")


func _geometry() -> void:
	_reset()
	_check(_orbit._project(Vector2.ZERO).is_equal_approx(CENTER) and _orbit._hit(CENTER) == 0,
			"Сердце должно находиться в центре общего вида")
	for i in [1, 2, 3, 4, 8]:
		var point := _orbit._chart.nodes[i]
		var at := CENTER + point.at * UNIT
		_check(_orbit._hit(at) == i and _orbit._project(point.at).distance_to(at) < 0.01,
				"Видимый узел %d должен совпадать с областью выбора" % i)
	for group in 4:
		_orbit.direction(group)
		_check(_orbit.factor > 1.0 and _orbit._project(SECTORS[group]).distance_to(CENTER) < 1.0,
				"Переход должен приблизить сектор %d" % group)
	_orbit.overview()
	_check(_orbit.factor == 1.0 and _orbit._hit(CENTER) == 0,
			"Общий вид должен вернуть масштаб и положение Сердца")


func _cursor_zoom() -> void:
	_reset()
	var anchor := CENTER + MAIN * UNIT
	_tap(anchor, MOUSE_BUTTON_WHEEL_UP)
	_check(_zooms.size() == 1 and _zooms[0] > 1.0 and is_equal_approx(_zooms[0], _orbit.factor),
			"Один шаг колеса должен один раз сообщить новый масштаб")
	_check(_orbit._project(MAIN).distance_to(anchor) < 0.1
			and _orbit._project(Vector2.ZERO).distance_to(CENTER) > 5.0 and _picks.is_empty(),
			"Колесо должно удерживать узел под курсором без выбора")
	var pinch := InputEventMagnifyGesture.new()
	pinch.position = _pixel(anchor)
	pinch.factor = 1.5
	var before := _orbit.factor
	root.push_input(pinch)
	_check(is_equal_approx(_orbit.factor, before * 1.5) and _orbit._project(MAIN).distance_to(anchor) < 0.1,
			"Жест увеличения должен сохранить ту же точку")
	_orbit.zoom_by(10.0)
	_check(_orbit.factor == 5.0, "Приближение должно остановиться на пятикратном масштабе")
	_orbit.zoom_by(0.01)
	_check(_orbit.factor == 1.0 and _orbit._hit(CENTER) == 0,
			"Отдаление должно остановиться на общем виде")


func _detail() -> void:
	_reset()
	_tap(CENTER + TALENT * UNIT)
	_tap(CENTER + SMALL * UNIT)
	_check(_picks.is_empty(), "На общем виде скрытые обычный и малый узлы не должны принимать клик")
	_orbit.zoom_by(1.78)
	_tap(CENTER + TALENT * UNIT * 1.78)
	_tap(CENTER + SMALL * UNIT * 1.78)
	_check(_picks == [5], "На среднем масштабе должен открыться только обычный узел")
	_orbit.zoom_by(3.25 / 1.78)
	_tap(CENTER + SMALL * UNIT * 3.25)
	_check(_picks == [5, 7], "При раскрытии рангов малый узел должен принимать клик")


func _drag() -> void:
	_reset()
	_orbit.focus_node(3)
	var travel := Vector2(-61, 38)
	_move(CENTER)
	_button(CENTER, true)
	_move(CENTER + travel, true)
	_check(_orbit._project(MAIN).distance_to(CENTER + travel) < 0.1,
			"Приближённый узел должен следовать за мышью по обеим осям")
	_button(CENTER + travel, false)
	_check(_picks.is_empty(), "Перетаскивание за узел не должно выбирать его")
	_button(CENTER + travel, true)
	_move(CENTER, true)
	_move(CENTER + travel, true)
	_button(CENTER + travel, false)
	_check(_picks.is_empty(), "Возврат указателя в точку нажатия после движения не должен стать кликом")


func _click_without_jump() -> void:
	_reset()
	_orbit.focus_node(3)
	var at := CENTER + (SMALL - MAIN) * UNIT * _orbit.factor
	var center_before := _orbit._project(Vector2.ZERO)
	var scale_before := _orbit.factor
	_move(at)
	_check(_orbit._hovered == 7 and _picks.is_empty(), "Наведение должно выделить малый узел без выбора")
	await process_frame
	_tap(at)
	await process_frame
	_check(_picks == [7] and _orbit._chart.chosen == 7 and _orbit.factor == scale_before
			and _orbit._project(SMALL).distance_to(at) < 0.1
			and _orbit._project(Vector2.ZERO).is_equal_approx(center_before),
			"Клик по видимому узлу вне центра не должен сдвигать или приближать карту")


func _keyboard() -> void:
	_reset()
	_orbit.grab_focus()
	_key(KEY_RIGHT)
	_check(_picks == [3], "Стрелка должна выбрать ближайший видимый узел справа")
	_key(KEY_SPACE)
	_check(_orbit.factor > 1 and _orbit._hit(CENTER) == 3, "Пробел должен приблизить выбранный узел")
	_key(KEY_DOWN, true)
	_check(_orbit._project(MAIN).y < CENTER.y and _picks == [3],
			"Shift со стрелкой должен двигать карту без смены выбора")
	_key(KEY_ENTER)
	_check(_panels == 1 and _picks == [3], "Enter должен один раз запросить карточку")
	_key(KEY_HOME)
	_check(_orbit.factor == 1.0 and _orbit._hit(CENTER) == 0 and _orbit._chart.chosen == 3,
			"Home должен вернуть общий вид с прежним выбором")


func _purchase() -> void:
	_reset()
	_orbit.focus_node(3)
	_orbit.highlight(7, [0.0, 3.0, 6.0, 7.0])
	var before := _orbit._project(SMALL)
	var factor := _orbit.factor
	var paid := _data()
	paid.nodes[3].rank = 1.0
	paid.nodes[6].rank = 1.0
	paid.nodes[7].rank = 2.0
	paid.points = 7.0
	paid.spent = 5.0
	_orbit.refresh(paid)
	_check(_orbit._chart.points == 7 and _orbit._chart.nodes[7].rank == 2,
			"Обновление после покупки должно показать новый ранг и остаток очков")
	_check(_orbit._chart.chosen == 7 and _orbit.factor == factor
			and _orbit._project(SMALL).is_equal_approx(before) and _orbit._hit(before) == 7
			and _picks.is_empty(), "Покупка должна сохранить камеру и выбор без повторного сигнала")


func _motion() -> void:
	_reset()
	_orbit.highlight(7, [0, 3, 6, 7])
	await process_frame
	_check(_orbit.is_processing() and _orbit._motion.is_visible_in_tree(),
			"До сокращения движения активный маршрут должен включать слой света")
	var still := _data()
	still.reduced_motion = true
	_orbit.refresh(still)
	_orbit.highlight(7, [0, 3, 6, 7])
	var phase := _orbit._phase
	await process_frame
	await process_frame
	_check(not _orbit.is_processing() and not _orbit._motion.visible and _orbit._phase == phase
			and _orbit._chart.route == [0, 3, 6, 7],
			"При сокращении движения подсветка должна оставаться без анимации и обработки кадров")


func _camera_motion() -> void:
	_reset()
	_orbit.focus_node(3, true)
	for frame in 4: await process_frame
	var zoom := _orbit.factor
	var point := _orbit._project(MAIN)
	_check(zoom > 1.0 and zoom < 2.65 and _orbit.in_motion() and _orbit._hit(point) == 3,
			"Во время приближения видимая точка должна оставаться активной")
	_tap(point)
	for frame in 18: await process_frame
	_check(_picks == [3] and not _orbit.in_motion() and _orbit.factor == zoom
			and _orbit._project(MAIN).distance_to(point) < 0.1,
			"Клик во время движения должен остановить камеру ровно под указателем")
	_orbit.zoom_by(1.26, true)
	_orbit.zoom_by(1.26, true)
	for frame in 18: await process_frame
	_check(not _orbit.in_motion() and is_equal_approx(_orbit.factor, zoom * 1.26 * 1.26),
			"Два быстрых нажатия должны дать два шага масштаба")
	_orbit.direction(1, true)
	_orbit.hide()
	_orbit.show()
	_check(not _orbit.in_motion(), "При скрытии камеры переход должен прекратиться")
	var still := _data()
	still.reduced_motion = true
	_orbit.refresh(still)
	_orbit.overview(true)
	_check(not _orbit.in_motion() and _orbit.factor == 1.0 and _orbit._camera == Vector2.ZERO,
			"Меньше движения должно переключать масштаб сразу")


func _path_light() -> void:
	_reset()
	var learned := _data()
	learned.nodes[3].rank = 1
	_orbit.refresh(learned)
	_orbit.highlight(7, [3, 6, 7])
	_check(_orbit._trail == [0, 3, 6, 7] and _orbit._chart.route == [3, 6, 7] and not _orbit._gold,
			"Свет должен пройти от Сердца, сохранив цену от последнего изученного узла")
	_orbit._process(0.06)
	var phase := _orbit._phase
	_orbit.highlight(7, [3, 6, 7])
	_check(phase > 0.0 and phase == _orbit._phase, "Изменение числа рангов не должно перезапускать свет")
	_orbit.highlight(4, [0, 4])
	_check(_orbit._phase == 0.0 and _orbit._trail == [0, 4], "Новый выбор должен заменить незавершённый путь")
	learned.nodes[4].rank = 1
	_orbit.refresh(learned)
	_orbit.highlight(4, [])
	_check(_orbit._gold and _orbit.is_processing() and _orbit._trail == [0, 4], "После изучения путь должен стать золотым")
	_orbit._process(0.75)
	_check(not _orbit.is_processing() and not _orbit._motion.visible, "После одного прохода обработка кадров должна остановиться")
	_orbit.highlight(7, [3, 6, 7])
	_orbit.hide()
	_orbit.show()
	_check(not _orbit.is_processing(), "Скрытый путь не должен продолжать свечение при возврате")


func _run() -> void:
	create_timer(30).timeout.connect(func(): quit(1))
	root.add_child(_stage)
	_stage.size = STAGE
	_stage.add_child(_orbit)
	_orbit.position = Vector2(12, 65)
	_orbit.selected.connect(_select)
	_orbit.zoom_changed.connect(func(value: float): _zooms.append(value))
	_orbit.panel_requested.connect(func(): _panels += 1)
	root.notify_mouse_entered()
	for dimensions: Vector2i in [Vector2i(1710, 1040), Vector2i(1710, 1107)]:
		for zoom: float in [1.0, 1.25]:
			await _layout(dimensions, zoom)
			_geometry()
			_cursor_zoom()
			_detail()
			_drag()
			await _click_without_jump()
			_keyboard()
			_purchase()
			await _camera_motion()
			_path_light()
			await _motion()
			if _failed or _errors.failed:
				quit(1)
				return
	print("GL_GUILD_ORBIT_OK")
	quit(0)
