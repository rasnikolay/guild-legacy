extends SceneTree

const Lands := preload("res://studio/lands/lands.gd")
const SIZES := [Vector2i(740, 720), Vector2i(1280, 720), Vector2i(1710, 1040)]
var view := SubViewport.new()
var screen: Lands
var requests: Array[Dictionary] = []
var failed := false
var capture := false
var sample := ""

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, clue: String) -> void:
	if not condition:
		failed = true
		push_error(sample + " · " + clue)

# Условная фикстура. Тарифы и запас намеренно отличаются от игровых.
static func fixture() -> Dictionary:
	var data := {"key":"t1", "revision":"9007199254740993", "now":"100", "plots":[],
		"candidates":[{"name":"Арина", "id":"2", "free":true, "in_line":true, "on_guard":false, "reason":""}],
		"recruits":[{"name":"Лев", "id":"3", "reason":""}]}
	var names := ["Лес", "Каменоломня", "Поля", "Мраморный карьер", "Серебряный рудник", "Золотой рудник"]
	var resources := ["Древесина", "Камень", "Пшеница", "Мрамор", "Серебряная руда", "Золотая руда"]
	for i in names.size():
		data.plots.append({"index":i, "key":Lands.Stock.KEYS[i], "name":names[i], "resource_name":resources[i],
			"guard":"", "guard_name":"", "owned":i < 2, "stock":str(48 + i), "rate":"0", "base_rate":"14",
			"level":0, "upgraded_rate":"21", "duration_secs":19, "remaining_secs":0,
			"cost":["20","10","0","0","0","0"], "deficit":["0","0","0","0","0","0"],
			"can_upgrade":i < 2, "reason":"" if i < 2 else "Сначала возьмите землю под защиту."})
	return data

func _reply(data: Dictionary, ok := true) -> void:
	screen.receive({"page":"home", "home":{"lands":data}, "ok":ok, "error":"Проверьте условия."})

func _run() -> void:
	create_timer(35).timeout.connect(func(): quit(1))
	var args := OS.get_cmdline_user_args()
	capture = args.has("capture")
	var data := fixture()
	if capture or args.has("live"):
		var home := OS.get_environment("HOME")
		if not home.begins_with("/private/tmp/gl-") or not OS.get_user_data_dir().begins_with(home + "/") \
				or (capture and (DisplayServer.get_name() == "headless" or not root.unfocusable or AudioServer.get_driver_name() != "Dummy")):
			push_error("Для снимков нужна изоляция и окно без фокуса и звука.")
			quit(1)
			return
		if args.has("live"):
			data = FileAccess.open("user://lands.dat", FileAccess.READ).get_var()
		if capture: DirAccess.make_dir_recursive_absolute("user://lands")
	view.handle_input_locally = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.size_2d_override_stretch = true
	root.add_child(view)
	for extent in SIZES:
		for zoom: float in [1.0, 1.25]:
			view.size = extent
			view.oversampling_override = zoom
			view.size_2d_override = Vector2i(Vector2(extent) / zoom)
			sample = "%dx%d-%d" % [extent.x, extent.y, roundi(zoom * 100)]
			screen = Lands.new()
			view.add_child(screen)
			screen.requested.connect(func(request): requests.append(request))
			screen.open()
			_check(requests.pop_front() == {"op":"lands"}, "Вход должен начать с чтения")
			_reply(data)
			_check(requests.pop_front().order == {"action":"settle"}, "Расчёт при входе")
			_reply(data)
			await _stage("map")
			screen._map.marks[4].grab_focus()
			_key(KEY_ENTER)
			_check(screen._index == 4 and screen._guard.has_focus(), "Enter должен выбрать землю")
			await _stage("plot")
			_key(KEY_ENTER)
			await _stage("guard")
			_escape()
			_check(screen._guard.has_focus(), "Esc должен вернуть фокус из гарнизона")
			screen._improve.pressed.emit()
			await _stage("upgrade")
			_escape()
			_escape()
			_check(screen._index == -1 and screen._map.marks[4].has_focus(), "Esc должен вернуть фокус метке")
			if not args.has("live"): await _orders()
			_escape()
			_check(requests.pop_front().order == {"action":"settle"}, "Расчёт при выходе")
			_reply(data)
			_check(not screen.visible and requests.is_empty(), "Выход должен завершить маршрут")
			screen.free()
	if not failed: print("GL_LANDS_OK")
	quit(1 if failed else 0)

func _escape() -> void:
	_key(KEY_ESCAPE)

func _key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = down
		view.push_input(key, true)

func _stage(kind: String) -> void:
	for frame in 6: await process_frame
	var bounds := Rect2(Vector2.ZERO, screen.size)
	for mark in screen._map.marks:
		_check(screen._map.get_global_rect().encloses(mark.get_global_rect()), "Метка должна быть на карте")
		for other in screen._map.marks:
			if other != mark:
				_check(not mark.get_rect().intersects(other.get_rect()), "Метки не должны перекрываться")
	for node in screen.find_children("*", "Control", true, false):
		if not node.is_visible_in_tree() or not (node is Label or node is Button): continue
		_check(bounds.grow(1).encloses(node.get_global_rect()), "%s · за границей %s" % [kind, node.get_global_rect()])
		if node is Button: _check(node.size.y >= 40, "Высота цели")
		if node is Label: _check(node.get_visible_line_count() >= node.get_line_count(), "Высота подписи")
	if capture:
		await RenderingServer.frame_post_draw
		var image := view.get_texture().get_image()
		_check(image != null and image.get_size() == view.size and image.save_png("user://lands/%s-%s.png" % [sample, kind]) == OK, "Снимок")

func _orders() -> void:
	var data := fixture()
	screen._select(0)
	screen._guard.pressed.emit()
	var dialog := screen._dialog
	dialog._choices[0].pressed.emit()
	_check(dialog._hint.text.contains("покинет строй"), "Назначение должно предупредить о выходе из строя")
	dialog.action.pressed.emit()
	dialog.action.pressed.emit()
	_check(requests.size() == 1 and requests[0].order == {"action":"assign", "index":0, "id":"2"}, "Один приказ назначения")
	requests.clear()
	data.key = "t2"
	data.revision = "9007199254740994"
	_reply(data, false)
	_check(screen._warning.is_visible_in_tree() and screen._index == 0 and screen._guard.disabled, "Ошибка должна сохранить выбор")
	screen._retry.pressed.emit()
	_check(requests.pop_front() == {"op":"lands"}, "Обновление не должно повторять приказ")
	_reply(data)
	screen._guard.pressed.emit()
	screen._dialog._choices[1].pressed.emit()
	screen._dialog.action.pressed.emit()
	_check(requests.pop_front() == {"op":"land", "key":data.key, "revision":data.revision, "order":{"action":"join", "id":"3"}}, "Найм по новой ревизии")
	data.candidates.append({"name":"Лев", "id":"3", "free":true, "in_line":false, "on_guard":false, "reason":""})
	data.recruits.clear()
	_reply(data)
	_check(screen._dialog.action.disabled, "Найм не должен назначать автоматически")
	_escape()
	screen._improve.pressed.emit()
	screen._dialog.action.pressed.emit()
	_check(requests.pop_front().order == {"action":"upgrade", "index":0}, "Заказ улучшения")
	data.plots[0].merge({"guard":"3", "guard_name":"Лев", "rate":"14"}, true)
	_reply(data)
	await _stage("held")
	screen._recall.pressed.emit()
	screen._dialog.action.pressed.emit()
	_check(requests.pop_front().order == {"action":"recall", "index":0}, "Отзыв")
	_reply(fixture())
	_escape()
