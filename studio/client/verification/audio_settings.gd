extends SceneTree

# В памяти, без запуска кампании, проигрывания файлов и чтения пользовательского каталога.
const Settings := preload("res://studio/settings.gd")
const Mixer := preload("res://features/sound/mixer.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var config := ConfigFile.new()
	config.set_value("window", "size", Vector2i(1280, 720))
	var menu := Settings.new()
	root.add_child(menu)
	menu.setup(config, null, false)
	menu.open(false)
	await process_frame
	for id in ["Title", "Subtitle"]:
		var line: Label = menu._panel.get_node(id)
		if menu._back.get_global_rect().end.x + 16 > line.get_global_rect().position.x:
			_fail("Кнопка возврата должна оставлять зазор перед заголовком настроек")
			return
	var music := AudioServer.get_bus_index(Mixer.MUSIC)
	var effects := AudioServer.get_bus_index(Mixer.EFFECTS)
	if music <= 0 or effects <= 0 or music == effects:
		_fail("Нужны две отдельные игровые шины")
		return
	menu._levels.music.value = 31
	menu._levels.effects.value = 74
	menu._switches.music.button_pressed = true
	if not AudioServer.is_bus_mute(music) or AudioServer.is_bus_mute(effects) or not _at(effects, 74):
		_fail("Отключение музыки не должно менять звуки")
		return
	var restored := ConfigFile.new()
	if restored.parse(config.encode_to_text()) != OK or restored.get_value("window", "size") != Vector2i(1280, 720):
		_fail("Настройки звука должны сохранять секцию окна")
		return
	menu.leave()
	menu.queue_free()
	var reopened := Settings.new()
	root.add_child(reopened)
	reopened.setup(restored, null, false)
	reopened.open(false)
	if not reopened._switches.music.button_pressed or reopened._levels.music.value != 31 or reopened._levels.effects.value != 74:
		_fail("При чтении должны восстановиться обе громкости и отключение музыки")
		return
	reopened._switches.effects.button_pressed = true
	reopened._switches.music.button_pressed = false
	if not AudioServer.is_bus_mute(effects) or AudioServer.is_bus_mute(music) or not _at(music, 31):
		_fail("Музыка должна вернуться с прежней громкостью отдельно от звуков")
		return
	reopened.set_muted(true)
	reopened._unmute.pressed.emit()
	if reopened.muted or not AudioServer.is_bus_mute(effects) or AudioServer.is_bus_mute(music):
		_fail("Общее включение должно сохранить выбор категорий")
		return
	reopened.setup(restored, null, true)
	reopened._unmute.pressed.emit()
	if reopened._unmute.visible or not AudioServer.is_bus_mute(effects) or not AudioServer.is_bus_mute(music):
		_fail("Техническое отключение не должно сниматься из меню")
		return
	print("GL_AUDIO_SETTINGS_OK")
	quit(0)


func _at(bus: int, percent: int) -> bool:
	return is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(bus)), percent / 100.0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
