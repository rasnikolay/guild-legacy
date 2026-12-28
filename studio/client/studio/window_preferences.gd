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
	_window.size_changed.connect(_resized)
	if _saved_mode():
		_switching = true
		_window.mode = Window.MODE_FULLSCREEN
		_resized()


func _saved_mode() -> bool:
	var value: Variant = config.get_value("window", "fullscreen", false)
	return value is bool and value


func _place() -> void:
	var area := DisplayServer.screen_get_usable_rect(_window.current_screen)
	if not area.has_area():
		return
	var frame := _window.get_size_with_decorations() - _window.size
	var usable := area.size - Vector2i(maxi(0, frame.x - 24), maxi(0, frame.y - 48))
	var desired := fitted(usable, config.get_value("window", "size", Vector2i.ZERO))
	_window.size = desired
	var inset := _window.position - _window.get_position_with_decorations()
	_window.position = area.position + (area.size - _window.get_size_with_decorations()) / 2 + inset


func fullscreen() -> bool:
	if _window == null or _switching:
		return _saved_mode()
	return _window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


func set_fullscreen(enabled: bool) -> void:
	if enabled == fullscreen():
		return
	_capture()
	config.set_value("window", "fullscreen", enabled)
	if _window != null:
		_switching = true
		_window.mode = Window.MODE_FULLSCREEN if enabled else Window.MODE_WINDOWED
		_resized()
	_write()


func _resized() -> void:
	# На macOS первый resize может прийти до завершения системного перехода.
	if _switching:
		_finish_switch.call_deferred()
	schedule()


func _finish_switch() -> void:
	if not _switching:
		return
	if fullscreen():
		if _window.mode not in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]:
			return
	elif _window.mode == Window.MODE_WINDOWED:
		_place()
	else:
		return
	_switching = false


func schedule() -> void:
	_delay.start()


func _capture() -> void:
	if _window == null or _switching or _window.mode == Window.MODE_MINIMIZED:
		return
	config.set_value("window", "fullscreen", fullscreen())
	if _window.mode == Window.MODE_WINDOWED and _window.size.x >= 640 and _window.size.y >= 360:
		config.set_value("window", "size", _window.size)


func flush() -> void:
	_delay.stop()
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
