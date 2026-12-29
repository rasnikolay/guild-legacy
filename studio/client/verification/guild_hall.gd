extends SceneTree

const Hall := preload("res://r02/insignia/guild_hall.gd")
const Interface := preload("res://r02/insignia/interface.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var hall := Hall.new()
	root.add_child(hall)
	if hall.size != Vector2(1280,720) or hall.focus_mode != Control.FOCUS_NONE or hall.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		push_error("Фон не должен забирать ввод")
		quit(1)
		return
	var button := Button.new()
	root.add_child(button)
	button.text = "Учения гильдии"
	button.size = Vector2(240,76)
	button.add_theme_font_size_override("font_size",18)
	Interface.button(button,"secondary")
	button.grab_focus()
	var box := button.get_rect()
	var focus := button.get_theme_stylebox("focus")
	var minimum := button.get_combined_minimum_size()
	for flags in [1,2,4,5,0]:
		Hall.frame(button,bool(flags & 1),bool(flags & 2),bool(flags & 4))
		await process_frame
		if button.get_rect() != box or button.get_combined_minimum_size() != minimum:
			push_error("Смена состояния сдвинула узел")
			quit(1)
			return
		if button.get_theme_stylebox("focus") != focus or not button.has_focus() or button.get_theme_font_size("font_size") != 18:
			push_error("Обрамление изменило фокус или шрифт")
			quit(1)
			return
		var plate := button.get_theme_stylebox("normal") as StyleBoxFlat
		if (plate.border_width_left == 4) != bool(flags & 1) or (plate.border_width_right == 4) != bool(flags & 4):
			push_error("Перенесено прежнее состояние")
			quit(1)
			return
		if (plate.border_width_top == 3) != bool(flags & 2):
			push_error("Знак цели не совпал с выбором")
			quit(1)
			return
	hall.hide()
	if hall.is_processing():
		push_error("Скрытый зал должен остановить свет")
		quit(1)
		return
	print("STUDIO_GUILD_HALL_OK")
	quit()
