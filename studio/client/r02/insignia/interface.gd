extends RefCounted

# Литая кромка и два срезанных угла повторяют оправу герба.
const INK := Color("17242a")
const IVORY := Color("fff1d2")
const MUTED := Color("b9ccce")
const STATES := ["normal", "hover", "pressed", "hover_pressed", "disabled"]
const FILLS := ["152f38", "28505b", "0b1c25", "16343d", "202b30"]
const BRASS := ["edbd6c", "ffda89", "d3a354", "e4b265", "303c41"]
const FOCUS := Color("9af8f1")
static var _skin: Theme


static func apply(root: Control) -> void:
	root.theme = _shared()


static func _face(weight: int) -> SystemFont:
	var face := SystemFont.new()
	face.font_names = PackedStringArray(["Arial", "Liberation Sans", "DejaVu Sans"])
	face.font_weight = weight
	return face


static func _shared() -> Theme:
	if _skin != null:
		return _skin
	_skin = Theme.new()
	_skin.default_font = _face(400)
	_skin.default_font_size = 17
	_skin.set_color("font_color", "Label", IVORY)
	_skin.set_font("font", "Button", _face(700))
	_skin.set_constant("outline_size", "Button", 0)
	_skin.set_color("font_color", "TooltipLabel", IVORY)
	_skin.set_stylebox("panel", "TooltipPanel", _plate(0, false))
	for kind in ["Button", "GuildPrimary"]:
		var primary: bool = kind == "GuildPrimary"
		if primary:
			_skin.set_type_variation(kind, "Button")
		for i in STATES.size():
			_skin.set_stylebox(STATES[i], kind, _plate(i, primary))
		for state in ["", "hover_", "pressed_", "hover_pressed_", "focus_", "disabled_"]:
			var tone := INK if primary else IVORY
			if state == "disabled_":
				tone = MUTED
			_skin.set_color("font_" + state + "color", kind, tone)
		var ring := StyleBoxFlat.new()
		ring.draw_center = false
		ring.set_border_width_all(3 if primary else 2)
		# Тёмный просвет отделяет фокус от латуни и остаётся при нажатии.
		ring.border_color = FOCUS
		ring.set_expand_margin_all(4 if primary else 3)
		ring.set_corner_radius_all(5)
		ring.corner_radius_top_left = 12
		ring.corner_radius_bottom_right = 12
		ring.shadow_color = Color("04141ce8")
		ring.shadow_size = 2
		_skin.set_stylebox("focus", kind, ring)
	return _skin


static func _plate(index: int, primary: bool) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	var down := index in [2, 3]
	box.bg_color = Color(BRASS[index] if primary else FILLS[index])
	box.border_color = Color("fff0b9") if primary else Color("73949a")
	if down:
		box.border_color = Color("9e642e") if primary else Color("ceab6d")
	elif index == 1:
		box.border_color = Color("fff6cb") if primary else Color("b0d7d6")
	if index == 4:
		box.border_color = Color("54666b")
	box.set_border_width_all(1)
	box.border_width_top = 3 if down else 1
	box.border_width_bottom = 1 if down or index == 4 else 3
	box.set_corner_radius_all(2)
	box.corner_radius_top_left = 9
	box.corner_radius_bottom_right = 9
	box.content_margin_left = 6
	box.content_margin_right = 6
	box.content_margin_top = 2
	box.content_margin_bottom = 2
	return box


static func label(node: Label, role: String) -> void:
	var skin := _shared()
	node.add_theme_font_override("font", skin.get_font("font", "Button") if role == "title" else skin.default_font)
	node.add_theme_font_size_override("font_size", 26 if role == "title" else (15 if role == "note" else 17))
	node.add_theme_color_override("font_color", MUTED if role == "note" else IVORY)


static func button(node: Button, role: String) -> void:
	# Сравниваем с минимумом до замены гарнитуры и полей.
	var expanded := role == "back" and not node.text.is_empty() and node.size.y == 44.0 \
		and node.size.x <= node.get_combined_minimum_size().x
	var skin := _shared()
	var kind := "GuildPrimary" if role == "primary" else "Button"
	var inset: StyleBox
	if node.has_theme_stylebox_override("normal"):
		inset = node.get_theme_stylebox("normal")
	for state in STATES + ["focus"]:
		var plate := skin.get_stylebox(state, kind)
		if inset != null and state != "focus":
			plate = plate.duplicate() as StyleBox
			for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
				plate.set_content_margin(side, inset.get_margin(side))
		node.add_theme_stylebox_override(state, plate)
	for key in skin.get_color_list(kind):
		node.add_theme_color_override(key, skin.get_color(key, kind))
	node.add_theme_font_override("font", skin.get_font("font", "Button"))
	if not node.has_theme_font_size_override("font_size"):
		node.add_theme_font_size_override("font_size", 21 if role == "primary" else 17)
	node.focus_mode = Control.FOCUS_ALL
	if role == "back":
		# При присвоении подписи Godot уже мог растянуть кнопку до ширины
		# текста. Сохраняем явно более широкую область, заданную сценой.
		if node.tooltip_text.is_empty():
			node.tooltip_text = node.text if not node.text.is_empty() else "Назад"
		if node.accessibility_name.is_empty():
			node.accessibility_name = node.tooltip_text
		node.text = ""
		node.icon = null
		if expanded:
			node.size.x = 48
	node.set_meta("guild_role", role)
	var paint := _engrave.bind(node)
	if not node.draw.is_connected(paint):
		node.draw.connect(paint)
	node.queue_redraw()


static func _engrave(node: Button) -> void:
	var role: String = node.get_meta("guild_role")
	var mode := node.get_draw_mode()
	var down := mode in [BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED]
	var hover := mode in [BaseButton.DRAW_HOVER, BaseButton.DRAW_HOVER_PRESSED]
	if not node.disabled and node.size.x >= 48 and node.size.y >= 40 and node.size.y <= 64:
		_bevel(node,role == "primary",down,hover)
	if role != "back":
		return
	var center := node.size * 0.5
	if down:
		center.y += 1
	var tone := MUTED if node.disabled else IVORY
	node.draw_line(center + Vector2(-11, 0), center + Vector2(11, 0), tone, 3, true)
	node.draw_polyline(PackedVector2Array([center + Vector2(-2, -9), center + Vector2(-12, 0),
		center + Vector2(-2, 9)]), tone, 3, true)
	node.draw_line(center + Vector2(8, -4), center + Vector2(8, 4), tone, 2, true)


static func _bevel(node: Button, brass: bool, down: bool, hover: bool) -> void:
	# Обе кромки занимают только поля. Поворот переносит отражение вниз
	# вместе со срезанным углом, сохраняя неподвижной надпись.
	var w := node.size.x
	var h := node.size.y
	var light := Color("fff4bf") if brass else Color("a6e0e1")
	var dark := Color("743d19") if brass else Color("03111a")
	var depth := 9.0 if brass and h >= 50 else 6.0
	var shine := 0.78 if brass else 0.32
	if down:
		node.draw_set_transform(node.size,PI)
		shine += 0.18
	elif hover:
		shine += 0.12
	node.draw_polygon(PackedVector2Array([Vector2(10,2),Vector2(w-2,2),
		Vector2(w-2,depth),Vector2(5,depth)]),PackedColorArray([
		Color(light,shine*0.8),Color(light,shine*0.3),Color(light,0),Color(light,0)]))
	node.draw_polygon(PackedVector2Array([Vector2(2,h-depth),Vector2(w-6,h-depth),
		Vector2(w-11,h-4),Vector2(2,h-4)]),PackedColorArray([
		Color(dark,0),Color(dark,0),Color(dark,0.65),Color(dark,0.32)]))
	if brass or down:
		var x := w * (0.44 if hover else 0.32)
		var span := minf(82.0,0.21*w)
		node.draw_polygon(PackedVector2Array([Vector2(x-span,3),Vector2(x,2),
			Vector2(x+span,3),Vector2(x-4,5)]),PackedColorArray([
			Color(light,0),Color(light,shine),Color(light,0),Color(light,shine)]))
	if down:
		node.draw_set_transform(Vector2.ZERO)
