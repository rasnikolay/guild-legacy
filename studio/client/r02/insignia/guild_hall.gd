extends Control

# Фон не знает расположения и числа узлов. Связи принадлежат экрану.
const Interface := preload("res://r02/insignia/interface.gd")
const SLATE := Color("799ba3")
const JADE := Color("76d8bb")
const BRASS := Color("f6c575")
const THREAD := Color("d2c3a0")
const HALL := preload("res://r02/insignia/guild_hall.png")
const GLOW := preload("res://features/room_details/light.svg")
const SHADE := Color("06141e")
var _lamps := Node2D.new()
var _elapsed := 0.0
var _sample := -1


func _init() -> void:
	size = Vector2(1280,720)
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	clip_contents = true
	add_child(_lamps)
	_lamps.draw.connect(_light)
	visibility_changed.connect(_refresh)
	set_process(false)


func _ready() -> void:
	_refresh()


func _refresh() -> void:
	set_process(is_visible_in_tree())


func _draw() -> void:
	draw_texture_rect(HALL,Rect2(Vector2.ZERO,size),false)
	# Непрерывная растяжка оставляет панораму между карточками.
	_band(0,72,0.87,0.80)
	_band(72,113,0.80,0.44)
	_band(113,406,0.44,0.49)
	_band(406,456,0.49,0.86)
	_band(456,720,0.86,0.94)
	draw_line(Vector2(36,449),Vector2(1244,449),Color(BRASS,0.46),1.0)


func _band(top: float, bottom: float, start: float, finish: float) -> void:
	var first := Color(SHADE,start)
	var last := Color(SHADE,finish)
	draw_polygon(PackedVector2Array([Vector2(0,top), Vector2(size.x,top),
			Vector2(size.x,bottom), Vector2(0,bottom)]),PackedColorArray([first,first,last,last]))


func _process(delta: float) -> void:
	_elapsed += delta
	var sample_index := floori(_elapsed * 16)
	if _sample != sample_index:
		_sample = sample_index
		_lamps.queue_redraw()


func _light() -> void:
	# Обновляются только блики у двух неподвижных фонарей.
	for x: float in [163,1117]:
		var phase := _elapsed * 3.2 + x
		var strength := 0.16 + 0.036 * sin(phase) + 0.018 * sin(phase * 2.7)
		_lamps.draw_texture_rect(GLOW,Rect2(x-68,179,136,112),false,Color("ffb55e",strength))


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
