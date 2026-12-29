extends SceneTree
# Контроль импортированных дорожек и переключения источников без профиля игрока.

const Ambience := preload("res://features/ambience/ambience.gd")
var sound := Ambience.new()
var failures := PackedStringArray()
var _playbacks: Array[WeakRef] = []


func _initialize() -> void:
	_run.call_deferred()


func _require(test: bool, message: String) -> void:
	if not test:
		failures.append(message)


func _watch(player: AudioStreamPlayer) -> void:
	if player.has_stream_playback():
		_playbacks.append(weakref(player.get_stream_playback()))


func _released() -> bool:
	return _playbacks.all(func(ref): return ref.get_ref() == null)


func _run() -> void:
	if DisplayServer.get_name() != "headless" or AudioServer.get_driver_name() != "Dummy":
		sound.free()
		quit(2)
		return
	root.add_child(sound)
	for bed in [sound._rain, sound._home, sound._dungeon]:
		_require(bed.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "loop mode")
		_require(bed.stream.loop_begin == 0 and bed.stream.get_length() > 15, "clip length")
	sound.set_place("home")
	sound._process(0.7)
	_watch(sound._music._current)
	_watch(sound._home)
	var normal := sound._home.volume_linear
	_require(sound._home.playing and normal > 0 and not sound._rain.playing, "clear sky")
	sound.set_rain(1.0)
	sound._process(0.07)
	var start := sound._rain.volume_linear
	sound._process(0.65)
	_watch(sound._rain)
	_require(start > 0 and sound._rain.volume_linear > start and sound._home.volume_linear < normal, "rain fade")
	sound.equipped(true)
	_watch(sound._detail)
	_require(sound._detail.playing and sound._detail.stream == sound.Clips.HAMMER, "forge")
	sound.equipped()
	_watch(sound._detail)
	_require(sound._detail.stream == sound.Clips.BUCKLE, "gear")
	sound.set_place("dungeon")
	sound._process(0.7)
	_watch(sound._music._current)
	_watch(sound._dungeon)
	_require(not sound._rain.playing and not sound._home.playing and sound._dungeon.playing, "dungeon")
	var level := sound._dungeon.volume_linear
	sound.set_paused(true)
	sound._process(0.7)
	_require(is_equal_approx(sound._dungeon.volume_linear,level * sound.PAUSE_GAIN), "pause")
	sound.set_muted(true)
	sound.set_place("home")
	sound.set_rain(0.8)
	sound.set_paused(false)
	sound.equipped(true)
	_require(not sound._detail.playing and not sound._rain.playing and not sound._home.playing
			and not sound._dungeon.playing and not sound.is_processing(), "mute")
	sound.set_muted(false)
	sound._process(0.7)
	_watch(sound._music._current)
	_watch(sound._home)
	_watch(sound._rain)
	_require(sound._rain.playing and not sound._detail.playing, "unmute without old impact")
	sound.set_rain(0.0)
	sound._process(0.7)
	_require(not sound._rain.playing and is_equal_approx(normal,sound._home.volume_linear), "clear again")
	sound.set_place("silent")
	for player in [sound._rain, sound._home, sound._dungeon, sound._detail, sound._music._current, sound._music._previous]:
		_require(not player.has_stream_playback(), "При остановке у плеера не должно остаться потока")
	sound.queue_free()
	# Dummy освобождает буферы в звуковом потоке, независимо от --fixed-fps.
	var deadline := Time.get_ticks_msec() + 2000
	while not _released() and Time.get_ticks_msec() < deadline:
		OS.delay_msec(2)
		await process_frame
	_require(not _playbacks.is_empty() and _released(), "После остановки микшер должен освободить все потоки")
	if failures.is_empty():
		print("GL_STUDIO_MIX_OK")
		quit(0)
	else:
		push_error(", ".join(failures))
		quit(1)
