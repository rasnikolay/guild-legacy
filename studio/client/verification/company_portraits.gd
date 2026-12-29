extends SceneTree

# В импортированном клиенте запустить с --headless --audio-driver Dummy.
const Portraits := preload("res://actors/portraits/portraits.gd")
var failed := false


func _initialize() -> void:
	_check(Portraits.get_portrait(0) == null, "Неизвестный ID не должен получить чужой портрет")
	for id in [3, 1, 2]:
		var texture := Portraits.get_portrait(id)
		if texture == null:
			_check(false, "Должен быть портрет %d" % id)
			continue
		_check(texture.resource_path == "res://actors/portraits/%d.png" % id,
				"Портрет должен соответствовать ID %d независимо от порядка" % id)
		_check(texture.get_size() == Vector2(256, 256), "Размер портрета %d" % id)
		var portrait := texture.get_image()
		if portrait == null:
			_check(false, "Должна открываться текстура %d" % id)
			continue
		_check(portrait.has_mipmaps(), "Для уменьшения портрета %d нужны mipmaps" % id)
		_check(_cutout(portrait), "Прозрачный фон и видимый центр портрета %d" % id)
	if not failed:
		print("GL_COMPANY_PORTRAITS_OK")
	quit(int(failed))


func _cutout(portrait: Image) -> bool:
	# Допускаем погрешность фильтра на краю при уменьшении исходной иллюстрации.
	for y in 24:
		for x in 24:
			if portrait.get_pixel(x, y).a8 > 1 or portrait.get_pixel(255 - x, y).a8 > 1:
				return false
	return portrait.get_pixel(128, 128).a > 0.95


func _check(ok: bool, clue: String) -> void:
	if not ok:
		failed = true
		push_error(clue)
