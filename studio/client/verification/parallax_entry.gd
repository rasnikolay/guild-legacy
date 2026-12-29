extends "res://verification/desktop_entry.gd"

var _menu
var _yard
var _home
var _state: Dictionary
var _config_path: String


func _move(at: Vector2) -> void:
	var mouse := InputEventMouseMotion.new()
	mouse.position = at
	mouse.global_position = at
	root.push_input(mouse, true)


func _edit() -> bool:
	_click(_home._settings)
	_click(_menu._display)
	await process_frame
	return _check(_menu._parallax.is_visible_in_tree(),"параллакс на вкладке экрана")


func _saved(expected: bool) -> bool:
	var settings := ConfigFile.new()
	return _check(settings.load(_config_path) == OK and settings.get_value("window","parallax") == expected
			and game.snapshot == _state and not _state.has("parallax"),"отдельная настройка окна")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/") and AudioServer.get_driver_name() == "Dummy",
			"нужны изолированный HOME и Dummy"): return
	if not await _start(): return
	_menu = game._settings
	_yard = game.get_node("Outdoors")
	_home = game.get_node("Home")
	_config_path = OS.get_cmdline_user_args()[0].path_join("studio-settings.cfg")
	_state = game.snapshot.duplicate(true)
	if not _check(_yard.parallax_enabled and _menu.parallax,"исходный вид двора"): return
	if not await _edit(): return
	for wh in [Vector2i(1710,1040),Vector2i(1710,1107)]:
		for ratio in [1.0,1.25]:
			root.size = wh
			root.content_scale_factor = ratio
			for i in 4: await process_frame
			var rects: Array[Rect2] = []
			for b: Button in [_menu._screen,_menu._motion,_menu._parallax]:
				var bounds := b.get_global_rect().grow(3)
				if not _check(_menu._content.get_global_rect().encloses(bounds),"кнопка в пределах раздела " + b.text): return
				for previous in rects:
					if not _check(not bounds.intersects(previous),"границы кнопок настроек"): return
				rects.append(bounds)
	_menu._motion.grab_focus()
	_key(KEY_RIGHT)
	if not _check(_menu._parallax.has_focus(),"переход к параллаксу"): return
	_key(KEY_ENTER)
	_key(KEY_ESCAPE)
	if not _saved(false): return
	_move(Vector2(50,84))
	for i in 20: await process_frame
	if not _check(not _yard.parallax_enabled and _yard._parallax.shift == Vector2.ZERO,"покой"): return
	if not await _edit(): return
	_click(_menu._parallax)
	_click(_menu._motion)
	if not _check(_menu._parallax.disabled and _menu.parallax and _menu.reduced_motion,"пауза по настройке движения"): return
	_key(KEY_ESCAPE)
	if not _saved(true): return
	_move(Vector2(1164,531))
	for i in 20: await process_frame
	if not _check(_yard._parallax.shift == Vector2.ZERO,"до снятия паузы двор неподвижен"): return
	if not await _edit(): return
	_click(_menu._motion)
	_key(KEY_ESCAPE)
	if not _saved(true): return
	var tower: Button = _home._entrances.tower
	var before := tower.get_global_rect()
	_move(Vector2(23,105))
	for i in 30: await process_frame
	if not _check(_yard._parallax.shift.length() > 0.1 and tower.get_global_rect().is_equal_approx(before),"вывеска сохраняет опору"): return
	_click(tower)
	if not await _page("chapters"): return
	if not _check(game.get_node("Chapters").world.showing_lands and _yard._parallax.shift == Vector2.ZERO,
			"башня открывает карту, смещение снято"): return
	_key(KEY_ESCAPE)
	if not await _page("home"): return
	if not _check(tower.has_focus() and _yard.parallax_enabled,"возврат на опору"): return
	print("GL_PARALLAX_ENTRY_OK")
	quit(0)
