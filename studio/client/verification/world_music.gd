extends "res://verification/desktop_click.gd"


func _visit(page: Control, sound: Node, chapter: int) -> bool:
	var theme := "chapter_%02d" % chapter
	if not _check(sound._music._target == theme, "тема выбранной главы"): return false
	_click(page.labels.get_node("World"))
	if not _check(page.world.visible and sound._music._target == "world", "открытие карты меняет тему"): return false
	_key(KEY_ESCAPE)
	return _check(not page.world.visible and page.labels.get_node("World").has_focus()
			and sound._music._target == theme, "Esc возвращает фокус и тему исходной главы")


func _choose_stage(page: Control, sound: Node) -> bool:
	_click(page.labels.get_node("World"))
	game._send({"op":"settle"})
	if not await _page("chapters"): return false
	if not _check(page.world.visible and sound._music._target == "world", "расчёт не должен прервать тему карты"): return false
	var until := Time.get_ticks_msec() + 2500
	while sound._music._blend < 1.0 and Time.get_ticks_msec() < until:
		await process_frame
	var player = sound._music._current
	if not _check(player.playing and player.stream.resource_path == "res://assets/music/world.ogg",
			"для карты должна включиться её запись"): return false
	_key(KEY_ENTER)
	return _check(not page.world.visible and page.chapter == 1 and sound._music._target == "chapter_01",
			"при выборе этапа звучит его глава")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and home.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == home and OS.get_user_data_dir().begins_with(home + "/"),
			"нужны Dummy и изолированный HOME"): return
	if not await _start(): return
	root.size = Vector2i(1280,720)
	_click(game.get_node("Home")._entrances.gate)
	if not await _page("chapters"): return
	var page = game.get_node("Chapters")
	var sound = game.get_node("Ambience")
	# Только Dummy, все шины заглушены базовым сценарием desktop_entry.
	sound._silent_scene = false
	sound.set_muted(false)
	if not _visit(page, sound, 1): return
	_click(page.labels.get_node("Chapter2"))
	if not _visit(page, sound, 2): return
	if not await _choose_stage(page, sound): return
	sound.set_place("silent")
	game.queue_free()
	await create_timer(0.5).timeout
	print("GL_WORLD_MUSIC_OK")
	quit()
