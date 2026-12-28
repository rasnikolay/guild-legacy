extends SceneTree

const Interface := preload("res://r02/insignia/interface.gd")
var _failed := false


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var page := Control.new()
	root.add_child(page)
	Interface.apply(page)
	_button(page,"primary","Выбрать Защитный удар",Vector2(436,54),21)
	_button(page,"secondary","Выключено",Vector2(164,48),17)
	_button(page,"back","Назад",Vector2(48,44),17)
	page.free()
	if not _failed:
		print("STUDIO_BUTTON_FINISH_OK")
	quit(1 if _failed else 0)


func _button(page: Control, role: String, caption: String, dimensions: Vector2, px: int) -> void:
	var button := Button.new()
	page.add_child(button)
	button.text = caption
	button.size = dimensions
	Interface.button(button,role)
	if role == "back":
		_expect(button.text.is_empty() and button.tooltip_text == caption and button.accessibility_name == caption,
			"Стрелка должна сохранить название для подсказки и чтения")
	var ring := button.get_theme_stylebox("focus") as StyleBoxFlat
	_expect(not ring.draw_center and ring.get_expand_margin(SIDE_TOP) > ring.border_width_top,
		"Фокус должен отделяться от поверхности клавиши")
	button.grab_focus()
	_expect(button.has_focus() and button.size == dimensions and button.get_theme_font_size("font_size") == px,
		"Фокус не должен менять размер кнопки или текста")
	var font := button.get_theme_font("font")
	var width := font.get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
	for state: String in Interface.STATES:
		var plate := button.get_theme_stylebox(state) as StyleBoxFlat
		var key := "font_color" if state == "normal" else "font_" + state + "_color"
		var ink := button.get_theme_color(key).srgb_to_linear().get_luminance()
		var fill := plate.bg_color.srgb_to_linear().get_luminance()
		_expect((maxf(ink,fill)+0.05)/(minf(ink,fill)+0.05) >= 4.5,
			"Подпись должна сохранять контраст " + role + " " + state)
		_expect(plate.expand_margin_left == 0 and plate.expand_margin_right == 0
			and plate.expand_margin_top == 0 and plate.expand_margin_bottom == 0
			and width + plate.get_minimum_size().x <= dimensions.x,
			"Текст и материал должны оставаться внутри клавиши " + role + " " + state)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)
