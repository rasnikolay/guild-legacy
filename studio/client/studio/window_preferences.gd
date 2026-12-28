extends Node

signal saved(ok: bool)
var config := ConfigFile.new()
var _path := ""
var _window: Window
var _delay := Timer.new()
var _stored := ""
var _switching := false


static func fitted(usable: Vector2i, previous: Variant) -> Vector2i:
	var limit := Vector2i(maxi(1, usable.x - 24), maxi(1, usable.y - 48))
	if previous is Vector2i and previous.x >= 640 and previous.y >= 360:
		return Vector2i(mini(previous.x, limit.x), mini(previous.y, limit.y))
	var scale_factor := minf(limit.x / 16.0, limit.y / 9.0)
	return Vector2i(16, 9) * maxi(1, floori(scale_factor * 0.96))


func setup(path: String, manage_window: bool) -> void:
	_path = path
	if FileAccess.file_exists(path) and config.load(path) != OK:
		config.clear()
	_stored = config.encode_to_text()
	add_child(_delay)
	_delay.one_shot = true
	_delay.wait_time = 0.45
	_delay.timeout.connect(flush)
	if not manage_window or DisplayServer.get_name() == "headless":
		return
	_window = get_window()
	if _window.mode == Window.MODE_WINDOWED:
		_place()
	if config.get_value("window", "fullscreen", false) == true:
		_window.mode = Window.MODE_FULLSCREEN
	_window.size_changed.connect(schedule)


func _place() -> void:
	var area := DisplayServer.screen_get_usable_rect(_window.current_screen)
	if not area.has_area():
		return
	var desired := fitted(area.size, config.get_value("window", "size", null))
	_window.size = desired
	_window.position = area.position + (area.size - desired) / 2


func fullscreen() -> bool:
	if _window == null or _switching:
		return config.get_value("window", "fullscreen", false) == true
	return _window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


func set_fullscreen(enabled: bool) -> void:
	if enabled == fullscreen():
		return
	_capture()
	config.set_value("window", "fullscreen", enabled)
	if _window != null:
		_switching = true
		_window.mode = Window.MODE_FULLSCREEN if enabled else Window.MODE_WINDOWED
		if not enabled and _window.mode == Window.MODE_WINDOWED:
			_place()
		_delay.start()
	_write()


func schedule() -> void:
	_delay.start()


func _capture() -> void:
	if _window == null or _switching or _window.mode == Window.MODE_MINIMIZED:
		return
	config.set_value("window", "fullscreen", fullscreen())
	if _window.mode == Window.MODE_WINDOWED and _window.size.x >= 640 and _window.size.y >= 360:
		config.set_value("window", "size", _window.size)


func flush() -> void:
	if _switching and _window != null:
		var actual := _window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
		if actual != fullscreen() and not _delay.is_stopped():
			_write()
			return
	_delay.stop()
	_switching = false
	_capture()
	_write()


func _write() -> void:
	var current := config.encode_to_text()
	if current == _stored:
		return
	var temporary := _path + ".tmp"
	var ok := config.save(temporary) == OK and DirAccess.rename_absolute(temporary, _path) == OK
	if ok:
		_stored = current
	saved.emit(ok)
