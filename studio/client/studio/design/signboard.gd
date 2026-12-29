extends RefCounted

## Оформляет существующую кнопку. Размер, ввод и подпись задаёт её владелец.
const UI := preload("ui.gd")
const SIGNS := preload("signs.svg")
const MARKS := {"tavern":0, "gear":1, "bag":2, "chapters":3}
const GOLD := Color("ffd691")
const FILL := Color("102020")
const HOVER := Color("392b20")
const DOWN := Color("231c15")
const RIM := Color("0e1719")
var source: Rect2
var icon: Rect2
var plate: Rect2
var _button: Button
var _styles: Array[StyleBoxFlat] = []


func _init(button: Button, op: String) -> void:
	_button = button
	var cell := SIGNS.get_height()
	source = Rect2(MARKS[op] * cell, 0, cell, cell)
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_override("font", UI.face("title"))
	button.add_theme_color_override("font_focus_color", UI.TITLE)
	for state: String in UI.STATES:
		var fill := FILL
		var edge := UI.BRONZE
		if state == "hover":
			fill = HOVER
			edge = UI.FOCUS
		elif state in ["pressed", "hover_pressed"]:
			fill = DOWN
			edge = UI.GOLD
		elif state == "disabled":
			fill = UI.FIELD
			edge = UI.RULE
		var box := UI.box(fill, edge)
		box.shadow_color = RIM
		box.shadow_size = 3
		_styles.append(box)
		button.add_theme_stylebox_override(state, box)
		var key := "font_color" if state == "normal" else "font_" + state + "_color"
		button.add_theme_color_override(key, UI.MUTED if state == "disabled" else UI.TITLE)
	button.add_theme_stylebox_override("focus", UI.ring())
	button.draw.connect(_draw)


func fit() -> void:
	# Сохраняем полную строку и высоту цели 48 даже при переносе знака.
	var points := _button.get_theme_font_size("font_size")
	var unit := float(points) / UI.TYPE.control.x
	var text := _button.get_theme_font("font").get_string_size(
			_button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points)
	var size := _button.size
	var side := roundf(1.17 * points)
	var gap := roundf(UI.TIGHT * unit)
	var stacked := text.x + side + gap + UI.GAP * unit > size.x
	var reserve := Vector2.ZERO
	if stacked:
		side = minf(side, size.y - text.y - ceilf(8 * unit))
		reserve.y = side + roundf(2 * unit)
		icon = Rect2(((size - Vector2(side, reserve.y + text.y)) / 2).round(), Vector2.ONE * side)
	else:
		reserve.x = side + gap
		icon = Rect2(((size - Vector2(reserve.x + text.x, side)) / 2).round(), Vector2.ONE * side)
	var inset := Vector2.ZERO
	if not stacked:
		inset.x = maxf(0, icon.position.x - roundf(13 * unit))
		inset.y = roundf(UI.STEP * unit)
	plate = Rect2(inset, size - inset * 2)
	var trim := roundi(unit)
	for box: StyleBoxFlat in _styles:
		box.set_border_width_all(trim)
		box.content_margin_left = trim + reserve.x
		box.content_margin_top = trim + reserve.y
		box.expand_margin_left = -inset.x
		box.expand_margin_right = -inset.x
		box.expand_margin_top = -inset.y
		box.expand_margin_bottom = -inset.y
	var focus := _button.get_theme_stylebox("focus") as StyleBoxFlat
	var weight := ceili(2 * unit)
	var pad := mini(4, weight + 1)
	focus.set_border_width_all(weight)
	focus.expand_margin_left = pad - inset.x
	focus.expand_margin_right = pad - inset.x
	focus.expand_margin_top = pad - inset.y
	focus.expand_margin_bottom = pad - inset.y
	_button.queue_redraw()


func _draw() -> void:
	_button.draw_texture_rect_region(SIGNS, icon, source, UI.MUTED if _button.disabled else GOLD)
