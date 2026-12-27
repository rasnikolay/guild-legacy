extends SceneTree
# Запуск внешним скриптом с --main-pack готовой студии. Не открывает кампании.

const MAIN := "res://studio/main.tscn"
const EXTRA := ["verification", "workshop", "volume", "r03", "r04", "r05", "r06",
		"r07", "r08", "r09", "r10", "r11"]


func _initialize() -> void:
	if not ClassDB.class_exists(&"GuildStudio") or ClassDB.class_exists(&"GuildWorkshop"):
		_fail("Загружен неверный вариант библиотеки")
		return
	var folder := ResourceLoader.list_directory("res://")
	for excluded in EXTRA:
		if (excluded + "/") in folder:
			_fail("В проект попали материалы стенда")
			return
	if not _scene(MAIN):
		return
	for page in ["field", "fight", "forge", "gear", "map", "progress", "receipt", "saves", "trial"]:
		if not _scene("res://r02/%s/%s.tscn" % [page,page]):
			return
	for interior in ["studio/outdoors", "places/a/location", "places/b/location",
			"sky/light/rays", "sky/rain/weather", "features/combat_hud/combat_hud",
			"features/sound_toggle/sound_toggle", "journal/journal"]:
		if not _scene("res://%s.tscn" % interior):
			return
	var clips := 0
	var loops := 0
	for file in ResourceLoader.list_directory("res://assets/audio"):
		if not file.ends_with(".wav"):
			continue
		var clip := load("res://assets/audio/" + file) as AudioStreamWAV
		if clip == null or clip.get_length() <= 0.0:
			_fail("Не удалось прочитать звуковую запись")
			return
		clips += 1
		if clip.loop_mode != AudioStreamWAV.LOOP_DISABLED:
			loops += 1
	if clips != 16 or loops != 3:
		_fail("В архиве осталось записей %d, из них зацикленных %d" % [clips, loops])
		return
	print("GL_RESOURCES_CHECK_OK")
	quit(0)


func _scene(path: String) -> bool:
	var scene := load(path) as PackedScene
	if scene == null or not scene.can_instantiate():
		_fail("Не открылась сцена " + path)
		return false
	return true


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
