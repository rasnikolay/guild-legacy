extends SceneTree

const Home := preload("res://studio/home.gd")
const Outdoors := preload("res://studio/outdoors.gd")
const Panorama := preload("res://studio/desktop/panorama.gd")
const VIEW := {
	"guild":"Дом", "founder":"А", "level":"1", "room":0,
	"attack":"8", "health":"40", "gold":"3", "metal":"4", "last":false, "forge":true,
}
const LEFT := Vector2(64, 510)
const MOVEMENT := {
	KEY_A: Vector2.RIGHT, KEY_D: Vector2.LEFT, KEY_W: Vector2.DOWN, KEY_S: Vector2.UP,
	KEY_LEFT: Vector2.RIGHT, KEY_RIGHT: Vector2.LEFT, KEY_UP: Vector2.DOWN, KEY_DOWN: Vector2.UP,
}
var yard: Outdoors = preload("res://studio/outdoors.tscn").instantiate()
var home := Home.new()
var camera := home._panorama
var errors := preload("res://verification/desktop_entry.gd").Errors.new()
var commands := []
var deadline := 0


func _initialize() -> void:
	OS.add_logger(errors)
	deadline = Time.get_ticks_msec() + 15000
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if errors.failed or Time.get_ticks_msec() > deadline:
		quit(1)
	return false


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not errors.failed:
		push_error("%s, окно %s, интерфейс %s, камера %s" % [
				clue, root.size, root.content_scale_factor, home._zoom])


func _run() -> void:
	root.add_child(yard)
	yard.set_zoom(1.0)
	root.add_child(home)
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	home.requested.connect(func(op): commands.append(op))
	home.present(VIEW, true)
	for width in [740, 1280]:
		root.size = Vector2i(width, 720)
		for factor in [1.0, 1.25]:
			root.content_scale_factor = factor
			await process_frame
			await process_frame
			var extent := root.get_final_transform() * Rect2(Vector2.ZERO, camera.frame)
			_expect(root.size.x == width and extent.position.length() < 1
					and extent.size.distance_to(root.size) < 1,
					"Игровой холст должен заполнять физическое окно без полей")
			for zoom in [0.8, 1.0, 1.25, 2.0]:
				home._center(zoom)
				home._process(1.0)
				_expect(camera.view.is_equal_approx(camera.initial(zoom)),
						"Сброс должен вернуть исходный ракурс")
				_drag_left()
				_keys()
				_limits()
				_sign()
			_gestures()
			_over_sign()
			_over_menu()
			_return_from_terrace()
			if errors.failed:
				quit(1)
				return
	print("GL_YARD_CAMERA_OK")
	quit(0)


func _button(point: Vector2, down: bool, index := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = root.get_final_transform() * point
	event.global_position = event.position
	event.button_index = index
	event.pressed = down
	root.push_input(event)


func _motion(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = root.get_final_transform() * point
	event.global_position = event.position
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(event)


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	root.push_input(event)


func _drag_left() -> void:
	var start := camera.view.origin
	_button(LEFT, true)
	_motion(LEFT + Vector2(28, 17))
	_button(LEFT + Vector2(28, 17), false)
	_expect(yard.position.is_equal_approx(start + Vector2(28, 17)),
			"Перетаскивание слева должно следовать за мышью по обеим осям")
	_expect(root.gui_get_focus_owner() == null, "Осмотр должен снять фокус с кнопки")


func _keys() -> void:
	for code in MOVEMENT:
		var before := camera.view.origin
		_key(code, true)
		var first := camera.view.origin
		home._process(0.02)
		_key(code, false)
		var end := camera.view.origin
		home._process(0.02)
		_expect((first - before).dot(MOVEMENT[code]) > 0
				and (end - first).dot(MOVEMENT[code]) > 0 and end == camera.view.origin,
				"Камера должна двигаться до отпускания " + OS.get_keycode_string(code))
	var rest := camera.view
	_key(KEY_TAB, true)
	_key(KEY_TAB, false)
	var focus := root.gui_get_focus_owner()
	_key(KEY_RIGHT, true)
	_key(KEY_RIGHT, false)
	_expect(focus != null and root.gui_get_focus_owner() != null
			and focus != root.gui_get_focus_owner() and camera.view == rest,
			"После Tab стрелки должны управлять фокусом")


func _limits() -> void:
	for corner in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
		camera.pan((corner * 2 - Vector2.ONE) * Panorama.FRAME)
		var image: Transform2D = root.get_final_transform() * yard.get_node("A/Depth").global_transform
		var picture: Rect2 = image * yard.get_node("A/Depth").get_rect()
		var screen := Rect2(Vector2.ZERO, root.size)
		_expect(picture.grow(1).encloses(screen)
				and camera.view.origin.is_equal_approx(corner * (camera.frame - Panorama.FRAME * camera.view.x.x)),
				"В углу край картины должен точно доходить до края холста")
		_expect(camera.view == yard.transform and camera.view == home._entrances._camera,
				"Входы должны сдвигаться вместе с рисунком")
	var before := camera.view
	camera.approach()
	_expect(camera.advance(Panorama.DURATION), "Должен завершиться вход")
	camera.back()
	camera.advance(Panorama.DURATION)
	_expect(camera.view == before and yard.transform == before,
			"Возврат должен сохранить крайний ракурс")
	camera.zoom(home._zoom, true)


func _sign() -> void:
	var point := home._entrances.store.get_global_rect().get_center()
	var before := camera.view
	_button(point, true)
	_motion(point + Vector2(20, 12))
	_expect(camera.view != before, "Перетаскивание за вывеску должно сдвигать двор")
	_motion(point)
	_button(point, false)
	_expect(camera.view.is_equal_approx(before) and camera.travel == Panorama.Travel.IDLE
			and commands.is_empty(), "Возврат мыши не должен превращать жест во вход")


func _gestures() -> void:
	home._center(1.0)
	home._process(1.0)
	var before := camera.view.origin
	var pan := InputEventPanGesture.new()
	pan.position = root.get_final_transform() * LEFT
	pan.delta = Vector2(0.4, -0.5)
	root.push_input(pan)
	_expect(yard.position.x < before.x and yard.position.y > before.y,
			"Трекпад должен сдвигать двор по обеим осям")
	var anchor := camera.view.affine_inverse() * LEFT
	_button(LEFT, true, MOUSE_BUTTON_WHEEL_UP)
	_button(LEFT, false, MOUSE_BUTTON_WHEEL_UP)
	home._process(1.0)
	_expect(home._zoom > 1.0 and (camera.view * anchor).is_equal_approx(LEFT),
			"Колесо должно приближать точку под мышью")
	var pinch := InputEventMagnifyGesture.new()
	pinch.position = root.get_final_transform() * LEFT
	pinch.factor = 1.2
	root.push_input(pinch)
	home._process(1.0)
	_expect(is_equal_approx(home._zoom, 1.32), "Жест двумя пальцами должен применить коэффициент один раз")
	_key(KEY_0, true)
	_key(KEY_0, false)
	home._process(1.0)
	_expect(camera.view.is_equal_approx(camera.initial(0.8)),
			"Общий план должен вернуть центр")


func _over_sign() -> void:
	var point := home._entrances.store.get_global_rect().get_center()
	var anchor := camera.view.affine_inverse() * point
	_button(point, true)
	_button(point, true, MOUSE_BUTTON_WHEEL_UP)
	_button(point, false, MOUSE_BUTTON_WHEEL_UP)
	_button(point, false)
	home._process(1.0)
	_expect(is_equal_approx(home._zoom, 0.9) and (camera.view * anchor).is_equal_approx(point)
			and camera.travel == Panorama.Travel.IDLE and commands.is_empty(),
			"Колесо над зажатой вывеской должно один раз приблизить двор без входа")
	point = home._entrances.store.get_global_rect().get_center()
	var before := camera.view
	_button(point, true)
	_key(KEY_W, true)
	_key(KEY_W, false)
	_button(point, false)
	_expect(camera.view.origin.y > before.origin.y and camera.travel == Panorama.Travel.IDLE
			and commands.is_empty(), "Сдвиг с клавиатуры не должен открывать зажатую вывеску")


func _over_menu() -> void:
	var menu := home._menu.get_global_rect().get_center()
	_button(menu, true)
	_button(menu, false)
	var before := camera.view
	_button(LEFT, true)
	_motion(LEFT + Vector2(24, 18))
	_button(LEFT, false)
	_button(LEFT, true, MOUSE_BUTTON_WHEEL_UP)
	_button(LEFT, false, MOUSE_BUTTON_WHEEL_UP)
	_key(KEY_W, true)
	home._process(0.1)
	_key(KEY_W, false)
	_expect(home._sheet.visible and camera.view == before,
			"Панель не должна пропускать ввод камере")
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)


func _return_from_terrace() -> void:
	camera.pan(Vector2(100, -100))
	var before := camera.view
	for side in [1, 0]:
		var point := home._place.get_global_rect().get_center()
		_button(point, true)
		_button(point, false)
		home._process(0.1)
		_expect(home._side == side, "Кнопка смены вида должна оставаться доступной")
	_expect(camera.view.is_equal_approx(before), "Возврат с террасы должен сохранить границу двора")
