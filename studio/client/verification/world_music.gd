extends "res://verification/music_entry.gd"


func _visit(page: Control, chapter: int) -> bool:
	var theme := "chapter_%02d" % chapter
	if not _check(sound._music._target == theme, "тема выбранной главы"): return false
	_remember_playbacks()
	_click(page.labels.get_node("Back"))
	if not _check(page.world.visible and sound._music._target == "world", "открытие карты меняет тему"): return false
	# Обе команды приходят за один кадр. Запись карты может уже исчезнуть к process_frame.
	_remember_playbacks()
	_key(KEY_ENTER)
	return _check(not page.world.visible and page.field.layer.get_child(0).has_focus()
			and sound._music._target == theme, "Возврат к этапу возвращает фокус и тему главы")


func _signal_reaches_mixer(player: AudioStreamPlayer) -> bool:
	var bus := AudioServer.get_bus_index(sound.Mixer.MUSIC)
	if not _check(bus > 0 and player.bus == sound.Mixer.MUSIC and AudioServer.is_bus_mute(bus),
			"для проверки нужна заглушённая шина музыки"): return false
	# Захват внутри шины до mute. На выход Dummy сигнал не отправляем.
	var capture := AudioEffectCapture.new()
	AudioServer.add_bus_effect(bus, capture)
	var start := player.get_playback_position()
	var until := Time.get_ticks_msec() + 1200
	var peak := 0.0
	while Time.get_ticks_msec() < until and (peak < 0.001 or player.get_playback_position() <= start):
		OS.delay_msec(2)
		await process_frame
		for sample in capture.get_buffer(capture.get_frames_available()):
			peak = maxf(peak, sample.length())
	AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus) - 1)
	return _check(peak >= 0.001 and player.get_playback_position() > start,
			"запись карты должна передавать сигнал в микшер")


func _choose_stage(page: Control) -> bool:
	_click(page.labels.get_node("Back"))
	game._send({"op":"settle"})
	if not await _page("chapters"): return false
	if not _check(page.world.visible and sound._music._target == "world", "расчёт не должен прервать тему карты"): return false
	var until := Time.get_ticks_msec() + 2500
	while sound._music._blend < 1.0 and Time.get_ticks_msec() < until:
		OS.delay_msec(2)
		await process_frame
	var player = sound._music._current
	if not _check(sound._music._blend == 1.0 and not sound._music._previous.has_stream_playback()
			and player.playing and player.stream.resource_path == "res://assets/music/world.ogg",
			"для карты должна включиться её запись"): return false
	if not await _signal_reaches_mixer(player): return false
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
	sound = game.get_node("Ambience")
	# Только Dummy, все шины заглушены базовым сценарием desktop_entry.
	sound._silent_scene = false
	sound.set_muted(false)
	process_frame.connect(_remember_playbacks)
	var terrain = page.world.terrain
	var lock_point: Vector2 = terrain.get_global_rect().position + terrain.signs[1].get_center()
	_tap(root.get_final_transform() * lock_point)
	if not _check(page.world.visible and sound._music._target == "world", "закрытая глава не меняет тему карты"): return
	_click(page.world.get_node("Go"))
	if not _visit(page, 1): return
	if not await _choose_stage(page): return
	process_frame.disconnect(_remember_playbacks)
	_remember_playbacks()
	sound.set_place("silent")
	game.queue_free()
	# В --fixed-fps таймер дерева может истечь до следующего такта Dummy.
	var until := Time.get_ticks_msec() + 2000
	while (is_instance_valid(game) or not _released()) and Time.get_ticks_msec() < until:
		OS.delay_msec(2)
		await process_frame
	if not _check(not is_instance_valid(game) and not _playbacks.is_empty() and _released(),
			"сцена карты и все её звуковые потоки должны освободиться"): return
	print("GL_WORLD_MUSIC_OK")
	quit()
