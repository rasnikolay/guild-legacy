extends Control

const UI := preload("res://studio/design/ui.gd")
const GOLD := Color("#ebc58a")
const PAPER := Color("#f8ecd5")
const SOFT := Color("#bdcfd2")
const INK := Color("#091219")
const ALERT := Color("#ffc1a8")
const RULE := Color("#40545b")
const PALE := Color("#ffedbd")

var serif := UI.face("title")
var empty := false
var creating := false
var left := Rect2()
var right := Rect2()
var header := 52.0


func _draw() -> void:
	if left.size.x <= 0: return
	var edge := left.position.x
	for y in [left.position.y - 14, left.end.y + 14]:
		draw_line(Vector2(edge, y), Vector2(right.end.x, y), Color("#99794f"))
		for x in [edge, right.end.x]:
			draw_set_transform(Vector2(x, y), PI / 4)
			draw_rect(Rect2(-3, -3, 6, 6), GOLD)
			draw_set_transform(Vector2.ZERO)
	var panel := UI.curved_box(Color("#10232cef"), RULE, 26)
	panel.shadow_color = Color("#03091260")
	panel.shadow_offset = Vector2(1, 4)
	panel.shadow_size = 3
	for box: Rect2 in [left, right]:
		draw_style_box(panel, box)
		if creating and box == left: continue
		var line := box.position + Vector2(16,header)
		draw_line(line, line + Vector2(box.size.x - 32, 0), RULE)
		draw_line(line, line + Vector2(46, 0), GOLD)
	_book(Vector2(edge + 26, (left.position.y - 14) * 0.5), 0.45)
	if empty and not creating:
		var center := left.get_center() + Vector2(0,-39)
		for radius in [69, 76]:
			draw_arc(center, radius, 0, TAU, 96, RULE, 1.0, true)
		for i in 12:
			var direction := Vector2.UP.rotated(i * PI / 6)
			draw_line(center + direction * 69, center + direction * 76, GOLD, 1.5, true)
		_book(center, 1.08)


func _book(center: Vector2, factor: float) -> void:
	draw_set_transform(center, 0, Vector2.ONE * factor)
	for side: int in [-1, 1]:
		var edge := 49 * side
		var leaf := 43 * side
		var spine := 2 * side
		draw_colored_polygon(PackedVector2Array([
			Vector2(0, -20), Vector2(edge, -30), Vector2(edge, 29), Vector2(0, 39)
		]), Color("#ae7041"))
		draw_colored_polygon(PackedVector2Array([
			Vector2(spine, -22), Vector2(leaf, -35), Vector2(leaf, 23), Vector2(spine, 33)
		]), PALE if side < 0 else GOLD)
		for y: int in [-9, 0, 9, 18]:
			draw_line(Vector2(10 * side, y), Vector2(34 * side, y - 7), Color("#94623c"), 2, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(17, -27), Vector2(29, -31), Vector2(29, 42),
		Vector2(23, 36), Vector2(17, 45)
	]), Color("#a83e32"))
	draw_line(Vector2(19, -26), Vector2(19, 38), Color("#ef9070"), 1.5, true)
	draw_set_transform(Vector2.ZERO)


func _style(bg: Color, edge: Color, thickness := 1) -> StyleBoxFlat:
	return UI.curved_box(bg, edge, 14, thickness)


func _focus_ring(node: Control, inset := false) -> void:
	var ring := _style(Color.TRANSPARENT, PALE, 2)
	ring.draw_center = false
	if not inset:
		ring.set_expand_margin_all(3)
	node.add_theme_stylebox_override(&"focus", ring)


func label(parent: Control, title: String, area: Rect2, points: int, color: Color, book := false) -> Label:
	var node := Label.new()
	parent.add_child(node)
	node.mouse_filter = MOUSE_FILTER_IGNORE
	node.clip_text = true
	node.max_lines_visible = 1
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.add_theme_color_override(&"font_color", color)
	node.add_theme_font_size_override(&"font_size", points)
	if book:
		node.add_theme_font_override(&"font", serif)
	node.text = title
	node.position = area.position
	node.size = area.size
	return node


func surface(button: Button, primary := false, selected := false) -> void:
	var bg := Color("#393129") if selected else Color("#192931")
	var edge := Color("#c59e68") if selected else Color("#526772")
	button.add_theme_stylebox_override(&"normal", _style(GOLD if primary else bg, PALE if primary else edge))
	button.add_theme_stylebox_override(&"hover", _style(
		Color("#f9d99d") if primary else bg.lightened(0.09), GOLD))
	button.add_theme_stylebox_override(&"pressed", _style(
		Color("#c89955") if primary else INK, PALE))
	button.add_theme_stylebox_override(&"disabled", _style(Color("#142027"), Color("#35454b")))
	button.add_theme_color_override(&"font_disabled_color", Color("#899a9f"))
	for state in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		button.add_theme_color_override(state, Color("#24190e") if primary else PAPER)


func action(title: String, handler: Callable, primary := false) -> Button:
	var button := Button.new()
	add_child(button)
	button.text = title
	button.add_theme_font_size_override(&"font_size", 19)
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(handler)
	_focus_ring(button)
	surface(button, primary)
	return button


func row(parent: VBoxContainer, data: Dictionary) -> Button:
	var button := Button.new()
	parent.add_child(button)
	button.custom_minimum_size.y = 80
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_focus_ring(button, true)
	surface(button)
	var state := "Текущая" if data.current else ""
	if not data.valid:
		state = "Недоступна"
	var tint := GOLD if data.valid else ALERT
	var title := label(button, data.label, Rect2(14, 8, 0, 32), 20, PAPER, true)
	title.anchor_right = 1
	title.offset_right = -14
	var number := label(button, data.number, Rect2(14, 42, 0, 26), 15, SOFT)
	number.anchor_right = 1
	number.offset_right = -14 if state.is_empty() else -116
	var badge := label(button, state, Rect2(0, 42, 102, 26), 15, tint)
	badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	badge.offset_left = -116
	badge.offset_right = -14
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	button.accessibility_name = ("%s  %s  %s" % [data.label, data.number, state]).strip_edges()
	button.accessibility_description = data.detail
	return button


func field(parent: Control, title: String) -> LineEdit:
	var edit := LineEdit.new()
	parent.add_child(edit)
	edit.accessibility_name = title
	edit.add_theme_font_size_override(&"font_size", 21)
	edit.add_theme_color_override(&"font_color", PAPER)
	edit.add_theme_color_override(&"caret_color", GOLD)
	edit.clear_button_enabled = true
	for state in [&"normal", &"read_only"]:
		var style := _style(INK, Color("#718996"))
		style.content_margin_left = 14
		style.content_margin_right = 14
		edit.add_theme_stylebox_override(state, style)
	_focus_ring(edit)
	return edit
