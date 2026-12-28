extends Control

# Фон не знает расположения и числа узлов. Связи принадлежат экрану.
const Interface := preload("res://r02/insignia/interface.gd")
const SLATE := Color("799ba3")
const JADE := Color("76d8bb")
const BRASS := Color("f6c575")
const THREAD := Color("d2c3a0")


func _init() -> void:
	size = Vector2(1280,720)
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	clip_contents = true


# У кнопок остаются подпись, иконка, размер, навигация и внешний фокус
# общей темы. Утолщения направлены внутрь, поля текста неизменны.
static func frame(button: Button, learned: bool, goal: bool, required: bool) -> void:
	var rim := BRASS if goal else JADE if learned else THREAD if required else SLATE
	var enamel := Color("392f25") if goal else Color("123934") if learned else Color("132834")
	for i in Interface.STATES.size():
		var state: String = Interface.STATES[i]
		var plate := Interface._plate(i,false)
		var original := button.get_theme_stylebox(state)
		for edge in [SIDE_LEFT,SIDE_TOP,SIDE_RIGHT,SIDE_BOTTOM]:
			plate.set_content_margin(edge,original.get_margin(edge))
		var pressed := state in ["pressed","hover_pressed"]
		plate.bg_color = enamel
		plate.border_color = rim
		plate.corner_radius_top_left = 12
		plate.corner_radius_bottom_right = 12
		if goal:
			plate.border_width_top = 3
			plate.border_width_bottom = 3
		if learned:
			plate.border_width_left = 4
		if required:
			plate.border_width_right = 4
		if state == "disabled":
			plate.bg_color = Color("1f2c32")
			plate.border_color = rim.lerp(plate.bg_color,0.44)
		elif pressed:
			plate.bg_color = enamel.darkened(0.30)
			plate.border_color = rim.lightened(0.30)
			plate.border_width_top = 4
		else:
			plate.shadow_size = 3
			plate.shadow_offset = Vector2(0,1)
			plate.shadow_color = Color("040c16bc")
			if state == "hover":
				plate.bg_color = enamel.lerp(rim,0.16)
				plate.border_color = rim.lightened(0.34)
		button.add_theme_stylebox_override(state,plate)
