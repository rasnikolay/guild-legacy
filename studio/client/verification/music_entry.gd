extends "res://verification/desktop_click.gd"

# Тот же новый каталог с .gl-test, что у desktop_entry. Только Dummy.
var sound: Node


func _place(theme: String, background := "home") -> bool:
	return _check(sound._theme == theme and sound._place == background and sound._music._target == theme,
			"тема и окружение должны соответствовать месту " + theme)


func _menu(home: Control) -> bool:
	var track = sound._music._current
	var playing = track.get_stream_playback()
	_click(home._settings)
	if not _check(game._settings.visible and playing != null, "настройки поверх двора"): return false
	_key(KEY_ESCAPE)
	return _check(home.visible and track == sound._music._current and playing == track.get_stream_playback(),
			"закрытие настроек должно продолжить ту же запись")


func _lands(home: Control) -> bool:
	_click(home._ledger.lands)
	if not await _page("home") or not _check(game._lands.visible, "открытие земель"): return false
	if not _place("lands"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	return _check(home.visible, "возврат во двор") and _place("home")


func _chapter(home: Control, page: Control) -> bool:
	_click(home._entrances.gate)
	if not await _page("chapters") or not _place("chapter_01"): return false
	_click(page.labels.get_node("Chapter2"))
	if not _place("chapter_02"): return false
	_key(KEY_HOME)
	if not _place("chapter_01"): return false
	# Дать закончиться переходу после быстрого переключения.
	await create_timer(2.0).timeout
	var track = sound._music._current
	var playing = track.get_stream_playback()
	if not _check(playing != null and track.theme == "chapter_01", "должна начаться выбранная запись"): return false
	_click(page.labels.get_node("Lessons"))
	if not _check(page.modal.visible, "меню поверх карты") or not _place("chapter_01"): return false
	_key(KEY_ESCAPE)
	_click(page.labels.get_node("Single"))
	if not await _page("chapters") or not _check(page._watching, "просмотр боя"): return false
	if not _place("chapter_01", "dungeon"): return false
	_key(KEY_ESCAPE)
	if not _place("chapter_01"): return false
	return _check(not page._watching and track == sound._music._current and playing == track.get_stream_playback(),
			"бой и возврат к выбору должны продолжить ту же запись главы")


func _run() -> void:
	var home_dir := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and home_dir.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == home_dir and OS.get_user_data_dir().begins_with(home_dir + "/"),
			"нужны Dummy и изолированный HOME"): return
	if not await _start(): return
	root.size = Vector2i(1280,720)
	var home = game.get_node("Home")
	var page = game.get_node("Chapters")
	sound = game.get_node("Ambience")
	# В headless у узла сцены отключено даже создание потока. Шины остаются заглушены.
	sound._silent_scene = false
	sound.set_muted(false)
	if not _place("home") or not _menu(home) or not await _lands(home): return
	if not await _prepare(home, page) or not await _chapter(home, page): return
	_key(KEY_ESCAPE)
	if not await _page("home") or not _place("home"): return
	_click(home._buttons.begin)
	if not await _page("map"): return
	_click(game.get_node("Map")._depart)
	if not await _page("fight") or not _place("chapter_01", "dungeon"): return
	_key(KEY_ESCAPE)
	if not await _page("home") or not _place("home"): return
	sound.set_place("silent")
	game.queue_free()
	await create_timer(0.5).timeout
	print("GL_MUSIC_ENTRY_OK")
	quit()
