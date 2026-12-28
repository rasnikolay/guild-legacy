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
	for path in ["res://places/a/particles/effect_2.png", "res://r02/landscapes/paper/Paper004_1K-JPG_Color.jpg"]:
		if not load(path) is Texture2D:
			_fail("Не загрузилась текстура " + path)
			return
	var block := load("res://assets/audio/kenney-impact/impactMetal_light_004.ogg") as AudioStreamOggVorbis
	if block == null or block.get_length() <= 0.0 or block.loop:
		_fail("Для блока нужен одиночный клип")
		return
	for path in [
		"res://assets/audio/kenney-impact/README.md",
		"res://assets/audio/kenney-impact/CC0-1.0.txt",
		"res://places/a/particles/SOURCE.md",
		"res://places/a/particles/LICENSE",
		"res://r02/landscapes/paper/SOURCE.md",
		"res://r02/landscapes/paper/LICENSE",
	]:
		if FileAccess.get_file_as_string(path).is_empty():
			_fail("Отсутствует сопроводительный файл " + path)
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
	# Картины загружаются по запросу. Открытие PackedScene их не проверяет.
	var catalog = load("res://r02/landscapes/atlas.gd")
	if catalog == null:
		_fail("Не найден атлас поля")
		return
	for scene_id in range(10):
		var image: Texture2D = catalog.painting(scene_id)
		if image == null or image.get_width() <= 0 or image.get_height() <= 0:
			_fail("Не открылась картина поля %d" % scene_id)
			return
		var preview: Texture2D = catalog.preview(scene_id)
		if preview is AtlasTexture:
			var bounds := Rect2(Vector2.ZERO, image.get_size())
			if preview.atlas != image or not preview.region.has_area() or not bounds.encloses(preview.region):
				_fail("Неверная область превью поля %d" % scene_id)
				return
		elif preview != image:
			_fail("Не открылось превью поля %d" % scene_id)
			return
	_check_strip.call_deferred(catalog.painting(3))


func _check_strip(shared: Texture2D) -> void:
	# Keep the original alive, as a second visible card would. Only the
	# strip's own reference should disappear when its parent is hidden.
	var strip_class = load("res://r02/insignia/party_strip.gd")
	if strip_class == null or shared == null:
		_fail("Не загрузились ресурсы строки двора")
		return
	var host := Control.new()
	host.hide()
	root.add_child(host)
	var strip = strip_class.new()
	host.add_child(strip)
	strip.present(["1"], ["1"], 3, false, false)
	if strip._picture != null:
		host.free()
		_fail("Скрытая строка получила картину до показа")
		return
	for pass_index in 2:
		# No new snapshot on return. Let the actual draw notification run.
		host.show()
		await process_frame
		await process_frame
		if not strip._picture is AtlasTexture or strip._picture.atlas != shared:
			host.free()
			_fail("Строка не получила общую картину при показе %d" % (pass_index + 1))
			return
		host.hide()
		if strip._picture != null:
			host.free()
			_fail("Скрытая строка удерживает картину")
			return
	host.free()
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
