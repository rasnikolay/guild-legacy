extends RefCounted

const UI := preload("../design/ui.gd")
const Light := preload("yard_light.gd")
const GOLD := Color("ffda96")
const INK := Color("081515")
const SIGNS := preload("../design/signs.svg")


static func tool(button: Button, hint: String, mark := "") -> void:
	button.tooltip_text = hint
	button.accessibility_name = hint
	button.clip_text = true
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state: String in UI.STATES:
		var active := state in ["pressed", "hover_pressed"]
		var box := UI.box(Color("392d1e") if active else Color("0d1b1af5"), UI.FOCUS if active else UI.BRONZE)
		box.shadow_color = Color("071110e0")
		box.shadow_size = 3
		button.add_theme_stylebox_override(state, box)
		var key := "font_color" if state == "normal" else "font_" + state + "_color"
		button.add_theme_color_override(key, UI.MUTED if state == "disabled" else GOLD)
	button.add_theme_stylebox_override("focus", UI.ring())
	button.add_theme_font_override("font", UI.face("text"))
	if not mark.is_empty():
		button.draw.connect(_mark.bind(button, mark))


static func _path(canvas: CanvasItem, points: Array, tone := GOLD, width := 1.5) -> void:
	var line := PackedVector2Array()
	for i in range(0, points.size(), 2):
		line.append(Vector2(points[i], points[i+1]))
	canvas.draw_polyline(line, tone, width, true)


static func _mark(button: Button, mark: String) -> void:
	var light: Light = button.get_meta(&"yard_light")
	light.paint(Rect2(Vector2.ZERO, button.size))
	var unit := button.size.y / 40
	button.draw_set_transform(button.size / 2 - Vector2.ONE * 12 * unit, 0, Vector2.ONE * unit)
	var tone := UI.MUTED if button.disabled else GOLD.lerp(Light.PALE, light.level)
	var center := Vector2(12, 12)
	match mark:
		"stocks":
			button.draw_texture_rect_region(SIGNS, Rect2(1,1,22,22), Rect2(96,0,48,48), tone)
		"lands":
			_path(button, [2,6,9,3,15,6,22,3,22,18,15,21,9,18,2,21,2,6], tone)
			_path(button, [9,3,9,18], tone)
			_path(button, [15,6,15,21], tone)
		"menu":
			_path(button, [4,3,17,3,17,21,4,21,4,3], tone)
			for y in [7,12,17]:
				_path(button, [2,y,6,y], tone)
			_path(button, [9,7,14,7], tone)
			_path(button, [9,11,14,11], tone)
		"settings":
			button.draw_arc(center, 7, 0, TAU, 40, tone, 1.6, true)
			button.draw_arc(center, 2.5, 0, TAU, 20, tone, 1.5, true)
			for i in 8:
				var spoke := Vector2.RIGHT.rotated(i * TAU / 8)
				button.draw_line(center + spoke * 7, center + spoke * 10, tone, 2.4, true)
		"weather":
			button.draw_arc(center, 5, 0, TAU, 32, tone, 1.5, true)
			for i in 8:
				var ray := Vector2.RIGHT.rotated(i * TAU / 8)
				button.draw_line(center + ray * 7, center + ray * 10, tone, 1.5, true)
		"place":
			_path(button, [2,20,11,5,16,14,19,10,23,20,2,20], tone)
			_path(button, [7,12,10,13,12,11,15,13], tone)
			button.draw_arc(Vector2(5,6), 2, 0, TAU, 16, tone, 1.4, true)
	button.draw_set_transform(Vector2.ZERO)


static func crest(button: Button) -> void:
	var light: Light = button.get_meta(&"yard_light")
	var tone := UI.MUTED if button.disabled else GOLD.lerp(Light.PALE, light.level)
	var unit := button.size.y / 64
	button.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * unit)
	var edge := PackedVector2Array([Vector2(3,4), Vector2(51,4), Vector2(49,43),
			Vector2(27,60), Vector2(5,43), Vector2(3,4)])
	button.draw_polyline(edge, Color("020808a0"), 5, true)
	button.draw_colored_polygon(edge, Color("102c2b").lerp(Color("51391c"), light.level))
	if light.level > 0:
		button.draw_polyline(edge, Color(GOLD, 0.20 * light.level), 5, true)
	button.draw_polyline(edge, tone, 1.4, true)
	_path(button, [7,6,9,41,27,55,45,41,47,6], Color("c29d60"), 1.1)
	_path(button, [24,24,20,20,27,13,34,20,22,32,27,37,32,32], tone, 2)
	_path(button, [30,29,35,24,42,31,34,39,27,32], tone, 2)
	_path(button, [21,25,13,32,20,39,28,31,21,25], tone, 2)
	_path(button, [22,37,27,44,34,38], tone, 2)
	for x in [3,51]:
		button.draw_circle(Vector2(x,4), 2.4, UI.FOCUS, true, -1, true)
	button.draw_set_transform(Vector2.ZERO)


static func underline(button: Button) -> void:
	var light: Light = button.get_meta(&"yard_light")
	var unit := button.size.y / 64
	light.gleam(Vector2(button.size.x / 2, button.size.y - 2 * unit), button.size.x, unit)


static func shade(canvas: Control) -> void:
	var clear := Color("07121200")
	for edge in [0,canvas.size.y]:
		var inner := 144.0 if edge == 0 else canvas.size.y - 130
		var shadow := Color("051113a8") if edge == 0 else Color("040a0bd4")
		canvas.draw_polygon(PackedVector2Array([Vector2(0,edge),Vector2(canvas.size.x,edge),
				Vector2(canvas.size.x,inner),Vector2(0,inner)]), PackedColorArray([shadow,shadow,clear,clear]))
