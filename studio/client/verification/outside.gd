extends SceneTree

const Home := preload("res://studio/home.gd")
const Outdoors := preload("res://studio/outdoors.gd")
const Yard := preload("res://studio/outdoors.tscn")
const TIMEOUT_MS := 15000
const VIEW := {
	"guild": "А", "founder": "Б", "level": 1, "weapon": "В", "room": 0,
	"attack": "1", "health": "2", "gold": "3", "metal": "4", "last": false, "forge": false,
}

var _viewport := SubViewport.new()
var _home := Home.new()
var _yard: Outdoors
var _hero: Node2D
var _zoom := 1.0
var _zoom_events := 0
var _mute_events: Array[bool] = []
var _deadline := 0
var _failed := false
var _errors := InputErrors.new()


# Ошибка в обработчике сигнала может не прервать сам сценарий.
class InputErrors extends Logger:
	var failed := false

	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify,
			error_type, _script_backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			failed = true


func _initialize() -> void:
	OS.add_logger(_errors)
	_deadline = Time.get_ticks_msec() + TIMEOUT_MS
	process_frame.connect(_check_timeout)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _check_timeout() -> void:
	if Time.get_ticks_msec() >= _deadline:
		_failed = true
		push_error("Проверка двора превысила лимит времени")
		quit(1)


func _run() -> void:
	_viewport.size = Vector2i(1280, 720)
	_viewport.handle_input_locally = true
	root.add_child(_viewport)
	_viewport.notify_mouse_entered()
	_yard = Yard.instantiate()
	_viewport.add_child(_yard)
	_hero = _yard.get_node("Actors/Hero")
	_viewport.add_child(_home)
	_home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_home.weather_changed.connect(_yard.set_weather)
	_home.place_changed.connect(_yard.set_place)
	_home.zoom_changed.connect(_on_zoom)
	_home.mute_changed.connect(func(value: bool): _mute_events.append(value))
	_home.present(VIEW, false)
	await process_frame
	await process_frame
	_check_camera(1.0, "При открытии")
	await _zoom_controls(_key.bind(KEY_PLUS), _key.bind(KEY_MINUS), "Клавиши")
	await _zoom_controls(_wheel.bind(MOUSE_BUTTON_WHEEL_UP), _wheel.bind(MOUSE_BUTTON_WHEEL_DOWN),
			"Колёсико")
	_check_weather()
	_check_place()
	_check_mute()
	await _check_hidden()
	_viewport.queue_free()
	await process_frame
	if _failed or _errors.failed:
		quit(1)
	else:
		print("GL_OUTSIDE_OK")
		quit(0)


func _zoom_controls(closer: Callable, farther: Callable, source: String) -> void:
	closer.call()
	await _settle_zoom(1.1, source + " · приближение")
	for i in 12:
		closer.call()
	await _settle_zoom(2.0, source + " · верхняя граница")
	farther.call()
	await _settle_zoom(1.9, source + " · отдаление от границы")
	for i in 14:
		farther.call()
	await _settle_zoom(0.8, source + " · нижняя граница")
	_key(KEY_HOME)
	await _settle_zoom(1.0, source + " · сброс")


func _settle_zoom(expected: float, context: String) -> void:
	_expect(is_equal_approx(_home._target_zoom, expected), context + " · неверная цель масштаба")
	var until := Time.get_ticks_msec() + 2000
	while _zoom != _home._target_zoom and Time.get_ticks_msec() < until:
		await process_frame
	_expect(_zoom == _home._target_zoom, context + " · камера не завершила движение")
	_check_camera(expected, context)


func _on_zoom(factor: float) -> void:
	_zoom_events += 1
	_zoom = factor
	_expect(factor >= 0.8 and factor <= 2.0, "Масштаб должен оставаться в пределах 80–200%")


func _check_camera(expected: float, context: String) -> void:
	_expect(is_equal_approx(_zoom, expected), "%s · ожидался масштаб %s, получен %s" % [
			context, expected, _zoom])
	_expect(_yard.scale.is_equal_approx(Outdoors.yard_transform(expected).get_scale()),
			context + " · масштаб должен применяться ко всему двору")
	_check_hero()


func _check_hero() -> void:
	_expect(_hero.position.is_equal_approx(Vector2(854, 472)), "Герой должен оставаться на месте во дворе")
	_expect(_hero.global_position.is_equal_approx(_home._panorama.view * _hero.position),
			"Подошвы должны перемещаться вместе с мостовой при приближении от указателя")


func _check_weather() -> void:
	_expect(_yard.weather == Outdoors.Weather.AUTO, "При открытии погода должна меняться автоматически")
	for mode in [Outdoors.Weather.FAIR, Outdoors.Weather.OVERCAST, Outdoors.Weather.SHOWER,
			Outdoors.Weather.NIGHT, Outdoors.Weather.AUTO]:
		_click(_home._weather)
		_expect(_yard.weather == mode, "Кнопка погоды должна выбрать режим %s" % mode)
		_yard.advance(3.0)
		if mode in [Outdoors.Weather.FAIR, Outdoors.Weather.SHOWER]:
			var wet: CanvasItem = _yard.get_node("A/Wet")
			_expect((wet.modulate.a > 0.0) == (mode == Outdoors.Weather.SHOWER),
					"Поверхность должна быть мокрой в дождь и сухой в ясную погоду")


func _check_place() -> void:
	_expect(_yard.location == 0, "При открытии должен быть выбран первый вид")
	for index in [1, 0]:
		_click(_home._place)
		_yard.advance(1.0)
		_expect(_yard.location == index and _yard.get_node("A").visible == (index == 0)
				and _yard.get_node("B").visible == (index == 1),
				"После смены места должен остаться только выбранный вид %s" % index)
		_check_camera(1.0, "После смены места")


func _check_mute() -> void:
	var mute: Button = _home._mute
	_home.present(VIEW, true)
	_expect(mute.button_pressed and _mute_events.is_empty(), "Показ должен принять тишину без команды")
	_home.present(VIEW, false)
	_expect(not mute.button_pressed and _mute_events.is_empty(), "Показ должен вернуть звук без команды")
	_click(_home._menu)
	_click(mute)
	_click(_home._close)
	_expect(mute.button_pressed and _mute_events == [true], "Щелчок должен один раз отключить звук")


func _check_hidden() -> void:
	var mute: Button = _home._mute
	_click(_home._weather)
	_click(_home._place)
	_key(KEY_PLUS)
	await process_frame
	await process_frame
	_expect(_zoom > 1.0 and _zoom < 1.1, "Перед уходом должно начаться плавное приближение")
	var paused_zoom := _zoom
	var events := _zoom_events
	_home.hide()
	_yard.hide()
	_wheel(MOUSE_BUTTON_WHEEL_UP)
	_key(KEY_PLUS)
	for button in [_home._weather, _home._place, _home._mute]:
		_click(button)
	await process_frame
	await process_frame
	_expect(_zoom_events == events, "Скрытый экран не должен продолжать приближение")
	_check_camera(paused_zoom, "На скрытом экране")
	_expect(_yard.weather == Outdoors.Weather.FAIR and _yard.location == 1,
			"Скрытый экран не должен менять погоду и место")
	_expect(_mute_events == [true], "Скрытый экран не должен менять звук")
	_yard.show()
	_home.show()
	_home.present(VIEW, true)
	await _settle_zoom(1.1, "После возврата без учёта ввода на скрытом экране")
	_expect(_yard.weather == Outdoors.Weather.FAIR and _yard.location == 1,
			"При возврате должны сохраниться выбранные погода и место")
	_expect(mute.button_pressed and _mute_events == [true], "Возврат должен сохранить тишину без команды")
	_click(_home._menu)
	_click(mute)
	_click(_home._close)
	_expect(not mute.button_pressed and _mute_events == [true, false],
			"После возврата щелчок должен один раз включить звук")


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		_viewport.push_input(event, true)


func _click(button: Button) -> void:
	_mouse(button.get_global_rect().get_center(), MOUSE_BUTTON_LEFT)


func _wheel(direction: MouseButton) -> void:
	_mouse(Vector2(900, 360), direction)


func _mouse(point: Vector2, index: MouseButton) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	_viewport.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = index
		event.factor = 1.0
		event.position = point
		event.global_position = point
		event.pressed = down
		_viewport.push_input(event, true)


func _expect(condition: bool, message: String) -> void:
	if not condition and not _failed:
		_failed = true
		push_error("Двор · " + message)
