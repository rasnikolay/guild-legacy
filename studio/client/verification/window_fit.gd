extends SceneTree

const Preferences := preload("res://studio/window_preferences.gd")


func _initialize() -> void:
	var fresh := Preferences.fitted(Vector2i(1920, 1040), null)
	if fresh.x < 1600 or fresh.x * 9 != fresh.y * 16 or fresh.y > 992:
		push_error("При первом входе окно должно занять большую часть рабочего экрана")
		quit(1)
		return
	var prior := Vector2i(1317, 781)
	if Preferences.fitted(Vector2i(1920, 1040), prior) != prior:
		push_error("Окно должно сохранить выбранный пользователем размер")
		quit(1)
		return
	if Preferences.fitted(Vector2i(1200, 700), prior) != Vector2i(1176, 652):
		push_error("На меньшем экране окно должно помещаться вместе с рамкой")
		quit(1)
		return
	if Preferences.fitted(Vector2i(1920, 1040), "invalid") != fresh:
		push_error("При неизвестном размере нужен безопасный начальный вариант")
		quit(1)
		return
	print("GL_WINDOW_FIT_OK")
	quit(0)
