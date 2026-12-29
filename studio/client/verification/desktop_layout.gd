extends SceneTree

const Home := preload("res://studio/home.gd")
const Geometry := preload("res://studio/desktop/yard/geometry.gd")
const Warehouse := preload("res://studio/desktop/warehouse.gd")
const Outdoors := preload("res://studio/outdoors.gd")
const DOORS := {"bag":Warehouse.DOOR, "gear":Geometry.SMITH_DOOR, "tavern":Geometry.TAVERN_DOOR, "chapters":Geometry.GATE_DOOR}
const UI := preload("res://r02/insignia/interface.gd")
const VIEW := {
	"guild":"Дом", "founder":"А", "level":"1", "room":0,
	"attack":"8", "health":"40", "gold":"3", "metal":"4", "last":false, "forge":true,
}

var home := Home.new()
var doors := home._entrances
var sent := []
var failed := false
var errors := preload("res://verification/desktop_entry.gd").Errors.new()


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not failed:
		failed = true
		push_error("Двор · " + clue)


func _mouse(pt: Vector2, down: bool, cancel := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = root.get_final_transform() * pt
	event.global_position = event.position
	event.pressed = down
	event.canceled = cancel
	root.push_input(event)


func _key(code: Key, shift := false) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.shift_pressed = shift
		key.pressed = down
		root.push_input(key, true)


func _zoom(value: float) -> void:
	home._zoom_to(value)
	home._process(1.0)


func _bounds() -> void:
	var canvas := root.get_final_transform()
	var window := Rect2(Vector2.ZERO, root.size)
	var frame := (canvas * root.get_visible_rect()).intersection(window)
	_expect(frame.size.is_equal_approx(window.size) or frame.size.distance_to(window.size) <= 1, "двор должен занять окно %s %s" % [frame,window])
	_expect(home._about.get_rect().encloses(home._guild.get_rect())
			and not home._buttons.saves.get_rect().intersects(home._about.get_rect()),
			"герб и название гильдии должны иметь разные цели")
	_expect(not home._ledger.bar.is_visible_in_tree() and not home._sheet.visible,
			"в основном виде запасам и делам гильдии нужна только кнопка")
	var reserved := [home._about, home._buttons.saves, home._stocks, home._ledger.map_button, home._menu,
			home._mute, home._pace, home._buttons.practice, home._settings,
			home._place, home._weather,
			home._summary, home._buttons.map, home._buttons.preset_open, home._buttons.journal, home._buttons.receipt]
	reserved.append_array(home.runs.buttons)
	reserved.append_array(home.runs._reviews)
	reserved.append_array(home.runs._stop)
	for share in home._shares:
		reserved.append(share.get_parent())
	var facades := []
	for button: Button in doors.actions.values():
		var rect := button.get_global_rect()
		for earlier: Rect2 in facades:
			_expect(not rect.intersects(earlier), "вывеска не должна перекрывать другой фасад " + button.name)
		if button.facade.has_area():
			var facade: Rect2 = button.facade
			facade.position += rect.position
			_expect(frame.grow(0.01).encloses(canvas * facade), "фасад должен оставаться видимым %s %s" % [button.name, facade])
			for other: Control in reserved:
				if other.is_visible_in_tree():
					_expect(not facade.intersects(other.get_global_rect()),
							"фасад %s не должен перекрывать %s" % [button.name, other.name])
			for earlier: Rect2 in facades:
				_expect(not facade.intersects(earlier), "пересечение фасадов %s %s и %s" % [button.name, facade, earlier])
			facades.append(facade)
		_expect(doors.field.encloses(rect), "вывеска должна находиться в пределах панорамы " + button.name)
		_expect(frame.grow(0.01).encloses(canvas * rect.grow(4)), "вывеска должна оставаться внутри игровой области")
		_expect((canvas * rect).size.y >= 47.99, "при сжатии должна сохраняться высота цели")
		var font := button.get_theme_font("font")
		var text_size := font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
				button.get_theme_font_size("font_size"))
		var inner := rect.size - button.get_theme_stylebox("normal").get_minimum_size()
		_expect(inner.x >= text_size.x and inner.y >= text_size.y, "должна помещаться вся подпись " + button.text + str(text_size) + str(inner))
		for other: Control in reserved:
			if other.is_visible_in_tree():
				_expect(not rect.grow(4).intersects(other.get_global_rect()), "вывески не должны перекрывать управление")
		reserved.append(button)


func _tools() -> void:
	var canvas := root.get_final_transform()
	var frame := (canvas * root.get_visible_rect()).intersection(Rect2(Vector2.ZERO, root.size))
	var previous := Rect2()
	for button: Button in [home._stocks, home._ledger.map_button, home._menu, home._settings, home._place, home._weather]:
		var rect := button.get_global_rect()
		var pixels := (canvas * rect).size
		_expect(frame.encloses(canvas * rect.grow(3)) and not previous.intersects(rect),
				"управление должно помещаться с рамкой фокуса " + button.name)
		_expect(minf(pixels.x, pixels.y) >= 39.99, "цель щелчка " + button.name + str(pixels))
		if button.text.is_empty():
			_expect(not button.tooltip_text.is_empty() and not button.accessibility_name.is_empty(), "подсказка инструмента")
			continue
		var font := button.get_theme_font("font")
		var points := button.get_theme_font_size("font_size")
		var text := font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points)
		var inner := rect.size - button.get_theme_stylebox("normal").get_minimum_size()
		_expect(inner.x >= text.x and inner.y >= text.y and points * canvas.get_scale().y >= 13.8,
				"подпись " + button.text + str(text) + str(inner))
		previous = rect


func _edges() -> void:
	for corner in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
		home._panorama.pan((corner * 2 - Vector2.ONE) * home._panorama.frame)
		_bounds()
	home._center(1.0)
	home._process(1.0)


func _hit(point: Vector2, op: String) -> void:
	sent.clear()
	_mouse(point, true)
	_mouse(point, false)
	_expect(sent == [op] and doors.actions[op].has_focus(), "вход и фокус %s через %s при %s" % [op, point, root.size])


func _door() -> void:
	home.present(VIEW, true)
	for zoom in [0.8, 1.0, 1.2, 2.0]:
		_zoom(zoom)
		var view := home._panorama.view
		_expect(view.is_equal_approx(home._panorama.initial(zoom)), "исходный вид двора")
		for op: String in DOORS:
			var b = doors.actions[op]
			var point: Vector2 = view * DOORS[op]
			if Rect2(Vector2.ZERO, home._panorama.frame).has_point(point) and not doors._reserved.any(
					func(rect): return rect.has_point(point)):
				_expect(b.facade.has_point(point - b.position), "проём %s %s при %s" % [op,point,zoom])
				_hit(point, op)
			else:
				_expect(b.direction.dot(point - b.get_rect().get_center()) > 0, "указатель к двери " + op)
			_hit(b.get_rect().get_center(), op)
	home._center(1.0)
	home._process(1.0)


func _under_runs(runs: Dictionary) -> void:
	var active := runs.duplicate(true)
	for count in [1, 2]:
		active.runs = runs.runs.slice(0, count)
		home.present(active, true)
		for zoom in [0.8, 0.9, 1.0]:
			_zoom(zoom)
			_bounds()
			_hit(home._panorama.view * Warehouse.DOOR, "bag")
			_hit(doors.tavern.get_rect().get_center(), "tavern")


func _busy_view() -> Dictionary:
	var data := VIEW.duplicate(true)
	data.runs = []
	var groups := []
	for i in 3:
		var slots := [str(i + 1), "", "", "", ""]
		data.runs.append({"id":str(i + 1), "slots":slots, "scene_id":0, "title":"Путь",
				"room":1, "speed":2, "paused":false, "repeat":true, "cycle":1})
		if i < 2:
			groups.append({"slots":slots, "names":["А"], "title":"Путь", "gold":1})
	data.focus = {"title":"Цель", "distribution":{"groups":groups}}
	return data


func _clicks() -> void:
	home.present(VIEW, true)
	for op: String in doors.actions:
		var b = doors.actions[op]
		_expect(home._buttons[op] == b, "у входа не должно быть дубля")
		var center: Vector2 = b.global_position + b.facade.get_center()
		sent.clear()
		_mouse(center, true)
		_mouse(center, false)
		_expect(sent == [op], "фасад должен открывать одно действие " + op)
		sent.clear()
		b.grab_focus()
		_key(KEY_ENTER)
		_expect(sent == [op], "Enter должен повторить действие фасада " + op)
	for zoom in [0.8, 1.0, 2.0]:
		home._center(zoom)
		home._process(1.0)
		var before := home._panorama.view
		_expect(before.is_equal_approx(home._panorama.initial(zoom)), "исходный вид перед перетаскиванием")
		var point := before * Vector2(1001, 345)
		_hit(point, "gear")
		sent.clear()
		_mouse(point, true)
		_mouse(point, false, true)
		_mouse(point, true)
		var motion := InputEventMouseMotion.new()
		motion.position = point + Vector2(18, 0)
		motion.global_position = motion.position
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(motion, true)
		_mouse(point, false)
		_expect(sent.is_empty(), "отмена и перетаскивание не должны открывать вход")
		var after := home._panorama.view
		_expect(is_equal_approx(after.origin.x - before.origin.x, 18.0), "сдвиг с фасада")
		_hit(after * Vector2(1001, 345), "gear")
		sent.clear()
	_key(KEY_F3)
	_expect(sent.is_empty() and doors.gate.has_focus(), "F3 должен только поставить фокус на ворота")
	_key(KEY_TAB, true)
	_expect(doors.store.has_focus(), "Shift+Tab должен вернуться к предыдущему объекту")
	_key(KEY_TAB)
	_expect(doors.gate.has_focus(), "Tab должен вернуть фокус к воротам")
	_key(KEY_LEFT)
	_key(KEY_ENTER)
	_expect(sent == ["bag"], "стрелка и Enter должны открыть склад")
	home.reset_focus()
	home.present(VIEW, true)
	_expect(home._buttons.begin.has_focus(), "сброс кампании должен забывать источник")


func _layers() -> void:
	sent.clear()
	_key(KEY_F2)
	_key(KEY_F3)
	_expect(home._briefing.visible and not doors.visible, "входы не должны перехватывать фокус карточки")
	_key(KEY_ESCAPE)
	_expect(doors.visible and home._about.has_focus(), "после карточки должен вернуться двор")
	home.reports.show()
	_expect(not doors.visible, "вывески не должны мешать итогам")
	home.reports.hide()
	home._switch_place()
	_key(KEY_F3)
	_expect(not doors.visible, "на террасе не должно быть входов двора")
	_key(KEY_ESCAPE)
	_expect(doors.gate.has_focus(), "с террасы Esc должен вернуть к воротам")
	home.set_busy(true)
	_mouse(doors.gate.get_global_rect().get_center(), true)
	_mouse(doors.gate.get_global_rect().get_center(), false)
	_expect(sent.is_empty(), "при ожидании не должно быть перехода")
	var held := VIEW.duplicate()
	held.storage_hold = true
	home.present(held, true)
	_expect(home._info.visible and not home._info.text.is_empty() and not home.shortcut_available(),
			"при остановке похода должны быть видны дальнейшие действия")
	_expect(doors.store.has_focus() and doors.gate.disabled, "при переполнении должен остаться вход в сумку")


func _zoom_keys() -> void:
	home.present(VIEW, true)
	_key(KEY_PLUS)
	_expect(is_equal_approx(home._target_zoom, 1.1), "плюс приближает двор")
	_key(KEY_MINUS)
	_expect(is_equal_approx(home._target_zoom, 1.0), "минус отдаляет двор")
	_key(KEY_0)
	_expect(is_equal_approx(home._target_zoom, 0.8), "ноль показывает общий план")
	_key(KEY_HOME)
	_expect(is_equal_approx(home._target_zoom, 1.0), "Home возвращает исходный ракурс")


func _directory(data: Dictionary) -> void:
	home.present(data, true)
	_expect(home.shortcut_available(), "команды двора доступны после возврата")
	if data.has("runs"):
		_expect(home._count.visible and home._count.text == str(data.runs.size()), "число действующих отрядов")
	elif data.has("lands"):
		_expect(doors.construction.always_label and doors.construction.caption.ends_with(" с")
				and doors.site.seconds == data.lands.works[0].remaining_secs, "срок стройки должен быть виден без наведения")
	elif data.last:
		_expect(home._count.visible and home._count.text == "!", "на кнопке дел должно быть уведомление об итоге")
	else:
		_expect(not home._count.visible, "без отрядов и итогов счётчик скрыт")
	var targets := doors.actions.values()
	targets.append_array([home._menu, home._stocks, home._about, home._buttons.saves])
	for i in 28:
		targets.erase(root.gui_get_focus_owner())
		_key(KEY_TAB)
	_expect(targets.is_empty(), "Tab должен достигать каждого входа, герба и меню")
	home._menu.grab_focus()
	_key(KEY_ENTER)
	_expect(home._sheet.visible and not home.shortcut_available() and not doors.visible,
			"дела гильдии должны перехватить управление")
	var occupied := [home._ledger.bar, home._close, home._details, home._mute, home._buttons.journal,
			home._buttons.receipt, home._buttons.map, home._buttons.preset_open, home._pace, home._buttons.practice]
	occupied.append_array(home.runs.buttons)
	occupied.append_array(home.runs._reviews)
	occupied.append_array(home.runs._stop)
	for share in home._shares: occupied.append(share.get_parent())
	var used: Array[Rect2] = []
	for control: Control in occupied:
		if not control.is_visible_in_tree(): continue
		var rect := control.get_global_rect()
		_expect(root.get_visible_rect().grow(0.01).encloses(rect), "положение в меню " + control.name)
		for previous in used:
			_expect(not rect.intersects(previous), "перекрытие в меню " + control.name)
		used.append(rect)
	_key(KEY_F2)
	_expect(home._briefing.visible and not home.shortcut_available(), "карточка по F2")
	_key(KEY_ESCAPE)
	_expect(home._details.has_focus(), "вернуть фокус в дела гильдии")
	_key(KEY_ESCAPE)
	_expect(home._menu.has_focus() and home.shortcut_available(), "закрыть дела гильдии")


func _run() -> void:
	UI.apply(home)
	root.add_child(home)
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	home.requested.connect(func(op): sent.append(op))
	var busy := _busy_view()
	var runs := busy.duplicate()
	runs.erase("focus")
	var early := VIEW.duplicate()
	early.forge = false
	early.has_preset = true
	var resumed := VIEW.duplicate()
	resumed.room = 1
	resumed.last = true
	for dims in [Vector2i(740, 720), Vector2i(1280, 720), Vector2i(1440, 900), Vector2i(1920, 1080)]:
		root.size = dims
		await process_frame
		_expect(root.size == dims, "должен примениться размер окна")
		for factor in [1.0,1.1,1.25] if dims.x <= 1280 else [1.0]:
			root.content_scale_factor = factor
			await process_frame
			var building := VIEW.duplicate()
			building.lands = {"works":[{"index":0,"name":"Дом","built":false,"remaining_secs":12},
					{"index":1,"name":"Дом","built":false,"remaining_secs":0}]}
			for data in [early, resumed, VIEW, runs, busy, building]:
				home.present(data, true)
				await process_frame
				for i in range(8, 21):
					_zoom(i / 10.0)
					_bounds()
				for zoom in [2.0, 1.0]:
					_zoom(zoom)
					_edges()
			_zoom_keys()
			_directory(early)
			_directory(busy)
			_directory(building)
			_directory(resumed)
			for i in home.WEATHER.size():
				_tools()
				home._switch_weather()
			print("GL_DESKTOP_SIZE ", root.size, " ", factor, " ", home.size, " ", root.get_final_transform() * doors.gate.get_global_rect())
			_door()
			_under_runs(runs)
	_clicks()
	_layers()
	if not failed and not errors.failed:
		print("GL_DESKTOP_LAYOUT_OK")
	quit(1 if failed or errors.failed else 0)
