extends SceneTree

# В изолированном снимке клиента: godot --headless --audio-driver Dummy -s verification/music.gd
const Ambience := preload("res://features/ambience/ambience.gd")
const Mixer := preload("res://features/sound/mixer.gd")
const Queue := preload("res://features/ambience/music_queue.gd")
var sound := Ambience.new()
var music := sound._music
var failures := PackedStringArray()
var finished_count := 0


func _initialize() -> void:
	_run.call_deferred()


func _require(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)


func _yard() -> void:
	var count := 0
	for i in range(1, 4):
		if ResourceLoader.exists("res://assets/music/yard_%02d.ogg" % i):
			count += 1
	var starts := {}
	for seed_value in 8:
		var queue := Queue.new()
		queue._rng.seed = seed_value
		var last := ""
		for cycle in 3:
			var seen := {}
			for i in count:
				var clip := queue.next("home")
				_require(not clip.loop and clip.packet_sequence.sampling_rate == 48000, "Импорт двора должен сохранять 48 кГц без повтора")
				if last.is_empty():
					starts[clip.resource_path] = true
				_require(count == 1 or last != clip.resource_path, "Двор не должен повторять тему на границе очереди")
				last = clip.resource_path
				seen[last] = true
			_require(seen.size() == count, "За круг должны прозвучать все доступные темы двора")
	_require(count > 0 and (count == 1 or starts.size() > 1), "Старт двора должен зависеть от выбора очереди")


func _places() -> void:
	var keys := ["tavern", "world", "lands"]
	for i in range(1, 11):
		keys.append("chapter_%02d" % i)
	for key: String in keys:
		sound.set_place(key)
		music._advance(2.0)
		var track := music._current
		var path := "res://assets/music/" + key + ".ogg"
		if ResourceLoader.exists(path):
			_require(track.playing and track.stream.resource_path == path and not track.stream.loop
				and track.stream.packet_sequence.sampling_rate == 48000, "Должна звучать импортированная запись места " + key)
		else:
			_require(track.stream == null and track._voices.any(func(v): return v.playing and v.bus == Mixer.MUSIC),
				"Без записи должна звучать прежняя партитура")
		if key.begins_with("chapter_"):
			var playback := track.get_stream_playback() if track.playing else null
			sound.set_place(key.replace("chapter_", "dungeon_"))
			_require(sound._place == "dungeon" and track == music._current and track.theme == key
				and (playback == null or playback == track.get_stream_playback()), "Вход в бой не должен перезапускать тему главы")
	sound.set_place("silent")


func _transitions() -> void:
	sound.set_place("home")
	var yard := music._current
	var playback := yard.get_stream_playback()
	sound.set_place("home")
	sound.set_place("dungeon")
	music._advance(0.75)
	var battle := music._current
	_require(yard.playing and battle.playing and battle.theme == "chapter_01"
		and is_equal_approx(yard.volume_linear, sqrt(0.5)) and is_equal_approx(yard.volume_linear, battle.volume_linear),
		"На середине перехода обе записи должны звучать с равной мощностью")
	sound.set_place("home")
	_require(yard == music._current and playback == yard.get_stream_playback(), "Возврат должен продолжить ту же запись")
	music._advance(1.0)
	_require(battle.stream == null and not battle.playing, "После перехода прежняя запись должна освобождаться")
	sound.set_place("dungeon")
	sound.set_place("home")
	_require(battle.stream == null, "Немедленная отмена не должна оставлять второй поток")
	sound.set_place("dungeon")
	music._advance(0.4)
	sound.set_place("world")
	sound.set_place("lands")
	sound.set_place("tavern")
	music._advance(0.2)
	music._advance(1.6)
	_require(music._current.theme == "tavern" and music._previous.theme.is_empty() and music.get_child_count() == 2,
		"Частая навигация должна сохранить только последний запрос")
	sound.set_place("silent")


func _levels() -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "music", 31)
	Mixer.apply(config, false)
	sound.set_place("dungeon")
	var track := music._current
	var bus := AudioServer.get_bus_index(Mixer.MUSIC)
	_require(track.bus == Mixer.MUSIC and is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(bus)), 0.31),
		"Запись должна идти через регулятор музыки")
	var capture := AudioEffectCapture.new()
	AudioServer.add_bus_effect(bus, capture)
	track.seek(15.0)
	var playback := track.get_stream_playback()
	var speed := Engine.time_scale
	Engine.time_scale = 4.0
	var start := Time.get_ticks_msec()
	await create_timer(0.45, true, false, true).timeout
	Engine.time_scale = speed
	var elapsed := (Time.get_ticks_msec() - start) / 1000.0
	_require(absf(track.get_playback_position() - 15.0 - elapsed) < 0.3,
		"При ускорении музыка должна идти с обычной скоростью")
	var samples := capture.get_buffer(capture.get_frames_available())
	var peak := 0.0
	for sample in samples:
		peak = maxf(peak, sample.length())
	_require(peak > 0.001 and peak < 1.0, "Dummy должен получить ненулевой сигнал без перегрузки")
	AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus) - 1)
	config.set_value("audio", "music_muted", true)
	Mixer.apply(config, false)
	_require(AudioServer.is_bus_mute(bus) and not AudioServer.is_bus_mute(AudioServer.get_bus_index(Mixer.EFFECTS)),
		"Отключение музыки не должно отключать окружение")
	config.set_value("audio", "music_muted", false)
	Mixer.apply(config, true)
	sound.set_muted(true)
	_require(track.stream_paused and not music.is_processing(), "Общее отключение должно приостановить запись")
	Mixer.apply(config, false)
	sound.set_muted(false)
	sound.set_paused(true)
	music._advance(0.3)
	_require(is_equal_approx(track.volume_linear, music.PAUSE_GAIN), "Пауза боя должна плавно приглушить музыку")
	sound.set_paused(false)
	music._advance(0.3)
	_require(track.playing and track.get_stream_playback() == playback and is_equal_approx(track.volume_linear, 1.0)
		and track.pitch_scale == 1.0 and not AudioServer.is_bus_mute(bus) and Mixer.level(config, "music") == 31,
		"Возобновление должно сохранить поток, темп и настройку")
	sound.set_place("silent")


func _endings() -> void:
	sound.set_place("home")
	var first := music._current
	var path := first.stream.resource_path
	var alternatives := not music._queue._bag.is_empty()
	first.finished.connect(func(): finished_count += 1, CONNECT_ONE_SHOT)
	first.seek(first.stream.get_length() - 0.8)
	await create_timer(0.4).timeout
	_require(first == music._previous and music._current.playing and first.playing, "Следующая запись должна вступить до конца текущей")
	await create_timer(0.8).timeout
	_require(finished_count == 1 and first.stream == null and music._current.playing
		and (not alternatives or music._current.stream.resource_path != path),
		"Завершение хвоста не должно переключить очередь второй раз")
	# Пропущен кадр у конца записи. Плеер по-прежнему присылает finished.
	music.set_process(false)
	var current := music._current
	current.seek(current.stream.get_length() - 0.16)
	var playback := current.get_stream_playback()
	await create_timer(0.55).timeout
	_require(current.playing and current.get_stream_playback() != playback and music._previous.stream == null,
		"После пропуска перехода finished должен продолжить очередь")


func _run() -> void:
	if DisplayServer.get_name() != "headless" or AudioServer.get_driver_name() != "Dummy":
		sound.free()
		quit(2)
		return
	root.add_child(sound)
	music._queue._rng.seed = 123
	_yard()
	_places()
	_transitions()
	await _levels()
	await _endings()
	sound.set_place("silent")
	sound.queue_free()
	await create_timer(0.5).timeout
	if failures.is_empty():
		print("GL_STUDIO_MUSIC_OK")
		quit(0)
	else:
		push_error(", ".join(failures))
		quit(1)
