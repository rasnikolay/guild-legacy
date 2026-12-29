extends RefCounted

## У малой метки сохраняется цель 48 пикселей. Подпись раскрывается в сторону
## свободного края и не двигает соседние фасады под указателем.
const UI := preload("../design/ui.gd")
const GOLD := Color("ffd691")
var plate: Rect2
var _width := 0.0
var _button: Button
var _op: String


func _init(button: Button, op: String) -> void:
	_button = button
	_op = op
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_override("font", UI.face("title"))
	for state in UI.STATES + ["focus"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	button.draw.connect(_draw)


func fit() -> void:
	plate = Rect2(Vector2.ZERO, _button.size).grow(-_button.size.y / 8)
	var points := _button.get_theme_font_size("font_size")
	var width := _button.get_theme_font("font").get_string_size(_button.caption, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	_width = ceilf(width + 9 * _button.size.y / UI.ACTION)
	_button.queue_redraw()


func expanded() -> Rect2:
	var b := _button
	if not b.always_label and (b.disabled or not (b.has_focus() or b.is_hovered())):
		return plate
	var rect := plate
	rect.size.x += _width
	if b.position.x + rect.end.x > b.get_parent().frame.x - 12:
		rect.position.x -= _width
	return rect


func _draw() -> void:
	var b := _button
	var lit := not b.disabled and (b.has_focus() or b.is_hovered())
	var tone := UI.MUTED if b.disabled else UI.FOCUS if lit else GOLD
	var unit := b.size.y / UI.ACTION
	var rect := expanded()
	var box := UI.box(Color("392d1e") if lit else Color("0d1b1af5"), tone if lit else UI.BRONZE, roundi(unit))
	box.shadow_color = UI.DARK
	box.shadow_size = 3
	box.set_corner_radius_all(roundi(6 * unit))
	b.draw_style_box(box, rect)
	if b.has_focus(): b.draw_style_box(UI.ring(), rect)
	if rect != plate:
		var flip := rect.position.x < plate.position.x
		var text: String = b.caption
		var font := b.get_theme_font("font")
		var points := b.get_theme_font_size("font_size")
		var origin := Vector2(rect.position.x + 9 * unit if flip else plate.end.x,
				rect.get_center().y + (font.get_ascent(points) - font.get_descent(points)) / 2)
		b.draw_string(font, origin.round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, UI.TITLE)
	b.draw_set_transform(plate.get_center() - Vector2.ONE * 11 * unit, 0, Vector2.ONE * unit * 22 / 24)
	_mark(tone)
	b.draw_set_transform(Vector2.ZERO)


static func pointer(b: Button) -> void:
	var plate: Rect2 = b.board.plate
	var lit := not b.disabled and (b.has_focus() or b.is_hovered())
	var tone := UI.MUTED if b.disabled else UI.FOCUS if lit else GOLD
	var unit := b.size.y / UI.ACTION
	var direction: Vector2 = b.direction
	if not direction.is_zero_approx():
		var at := plate.get_center() + direction * (plate.size / 2 + Vector2.ONE * 6 * unit)
		at = at.clamp(Vector2.ONE * 6 * unit - b.position, b.get_parent().frame - b.position - Vector2.ONE * 6 * unit)
		var tip := direction * 3 * unit
		b.draw_circle(at, 5 * unit, UI.DARK, true, -1, true)
		b.draw_polyline(PackedVector2Array([at - tip + tip.orthogonal(), at + tip,
				at - tip - tip.orthogonal()]), tone, 2 * unit, true)
		return
	var anchor: Vector2 = b.anchor
	var down := anchor.y > plate.get_center().y
	var start := Vector2(clampf(anchor.x, plate.position.x + 8, plate.end.x - 8), plate.end.y if down else plate.position.y)
	var end := start + Vector2.DOWN * (13 if down else -13) * unit
	b.draw_line(start, end, UI.DARK, 3 * unit, true)
	b.draw_line(start, end, tone, unit, true)
	b.draw_set_transform(end, PI / 4, Vector2.ONE * unit)
	b.draw_rect(Rect2(-4, -4, 8, 8), UI.ON_GOLD)
	b.draw_rect(Rect2(-3, -3, 6, 6), UI.FOCUS if lit else tone)
	b.draw_set_transform(Vector2.ZERO)


func _mark(tone: Color) -> void:
	var paths := []
	match _op:
		"begin":
			paths = [[3,5,16,5,21,10,16,15,3,15,3,5], [12,2,12,5], [12,15,12,22], [7,22,17,22]]
		"progress":
			paths = [[12,7,6,4,2,4,2,18,6,18,12,21,18,18,22,18,22,4,18,4,12,7,12,21]]
		"construction":
			paths = [[3,20,14,9,16,11,5,22,3,20], [9,6,14,1,22,9,17,14,9,6]]
		"trial":
			paths = [[3,3,7,4,18,15,15,18,4,7,3,3], [13,20,20,13], [17,17,22,22],
				[3,22,8,17], [4,13,11,20], [15,9,20,4,22,3,21,8,17,12]]
	for path in paths:
		var points := PackedVector2Array()
		for i in range(0, path.size(), 2):
			points.append(Vector2(path[i], path[i + 1]))
		_button.draw_polyline(points, tone, 1.65, true)
