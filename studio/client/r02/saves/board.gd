extends Control

const GOLD := Color("#ebc58a")
const PAPER := Color("#f8ecd5")
const SOFT := Color("#bdcfd2")
const INK := Color("#091219")
const ALERT := Color("#ffc1a8")
const RULE := Color("#40545b")
const PALE := Color("#ffedbd")

var serif := SystemFont.new()
var empty := false


func _ready() -> void:
	serif.font_names = PackedStringArray(["Georgia", "Times New Roman", "serif"])
	serif.font_weight = 700


func _draw() -> void:
	for y in [80, 616]:
		draw_line(Vector2(32, y), Vector2(1248, y), Color("#99794f"))
		for x in [32, 1248]:
			draw_set_transform(Vector2(x, y), PI / 4)
			draw_rect(Rect2(-3, -3, 6, 6), GOLD)
			draw_set_transform(Vector2.ZERO)
	for box: Rect2 in [Rect2(32, 96, 576, 504), Rect2(624, 96, 624, 504)]:
		draw_rect(Rect2(box.position + Vector2(3, 5), box.size), Color("#03091260"))
		draw_rect(box, Color("#101d24ef"))
		for j in 18:
			var sheen := Color(Color("#7095b0"), 0.08 * (1.0 - j / 18.0))
			draw_rect(Rect2(box.position + Vector2(0, j * 3), Vector2(box.size.x, 3)), sheen)
		draw_rect(box, RULE, false)
		draw_line(box.position, box.position + Vector2(box.size.x * 0.32, 0), Color("#bd9c6a"))
		draw_line(Vector2(box.position.x + 16, 153), Vector2(box.end.x - 16, 153), RULE)
	_book(Vector2(60, 44), 0.48)
	if empty:
		var center := Vector2(320, 291)
		for radius in [83, 90]:
			draw_arc(center, radius, 0, TAU, 96, RULE, 1.0, true)
		for i in 12:
			var direction := Vector2.UP.rotated(i * PI / 6)
			draw_line(center + direction * 83, center + direction * 90, GOLD, 1.5, true)
		_book(center, 1.25)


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
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = edge
	style.set_border_width_all(thickness)
	return style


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


func action(title: String, area: Rect2, handler: Callable, primary := false) -> Button:
	var button := Button.new()
	add_child(button)
	button.text = title
	button.add_theme_font_size_override(&"font_size", 19)
	button.position = area.position
	button.size = area.size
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
	label(button, data.label, Rect2(18, 8, 484, 32), 22, PAPER, true)
	label(button, data.number, Rect2(18, 42, 350, 26), 16, SOFT)
	var badge := label(button, state, Rect2(372, 42, 130, 26), 16, tint)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	button.tooltip_text = "%s   %s\n%s" % [data.label, data.number, data.detail]
	return button


func field(parent: Control, title: String, y: int) -> LineEdit:
	label(parent, title, Rect2(648, y, 576, 32), 18, GOLD)
	var edit := LineEdit.new()
	parent.add_child(edit)
	edit.position = Vector2(648, y + 40)
	edit.size = Vector2(576, 52)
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
