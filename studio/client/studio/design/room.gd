extends Control

# room-forge-develop.png. Проверяем видимую часть панорамы под шапкой,
# даже если само полотно продолжается за её полупрозрачным фоном.
const UI := preload("ui.gd")
const BAR := 72
const REFERENCE := Vector2(1280,720)
const VIEW := 820
const SIDE := 460
const MARGIN := 26
signal exited
var header := Panel.new()
var panorama := TextureRect.new()
var service := Panel.new()
var back := UI.button("←  Во двор")
var title := UI.label("Зал гильдии","page")
var slots := UI.row(UI.BLOCK)
var details := UI.column(UI.INSET)
var _pad := UI.inset(details,MARGIN)

static func check(view_size: Vector2, head: Rect2, art: Rect2, panel: Rect2) -> PackedStringArray:
	var issues := PackedStringArray()
	var wide := panel.position.x > 0
	if not head.position.is_zero_approx() or head.size.x != view_size.x or head.size.y <= 0:
		issues.append("Шапка должна занимать всю ширину · room.gd")
	if art.position != Vector2(0,head.end.y) or not art.has_area() or not panel.has_area():
		issues.append("Панорама должна начинаться под шапкой · room.gd")
	if wide:
		if art.end.y != view_size.y or panel.position != Vector2(art.end.x,head.end.y):
			issues.append("Панорама до нижней кромки, панель вплотную справа · room.gd")
	elif art.end.x != view_size.x or panel.position.y != art.end.y:
		issues.append("Узкая компоновка · панель сразу под панорамой")
	if panel.end != view_size: issues.append("Панель должна доходить до правого нижнего угла")
	if view_size == REFERENCE and (head.size.y != BAR or art.size.x != VIEW or panel.size.x != SIDE):
		issues.append("room-forge-develop.png · при 1280×720 нужны 72 / 820 / 460")
	return issues

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme_for()
	add_child(panorama)
	panorama.texture = preload("res://r02/insignia/guild_hall.png")
	panorama.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	panorama.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(header)
	add_child(service)
	_panel(header, SIDE_BOTTOM)
	_panel(service, SIDE_LEFT)
	var line := UI.row(UI.BLOCK)
	header.add_child(line)
	line.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	line.offset_left = MARGIN
	line.offset_right = -MARGIN
	back.custom_minimum_size.x = 130
	back.size_flags_vertical = SIZE_SHRINK_CENTER
	back.pressed.connect(func(): exited.emit())
	line.add_child(back)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	line.add_child(title)
	slots.size_flags_vertical = SIZE_SHRINK_CENTER
	line.add_child(slots)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	service.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_pad.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(_pad)
	resized.connect(_fit)
	_fit()
	if is_visible_in_tree(): back.grab_focus()

func _panel(node: Panel, edge: Side) -> void:
	var box := UI.box(Color(UI.FIELD,0.96) if node == header else UI.FIELD, UI.BRONZE,0)
	box.set_corner_radius_all(0)
	box.set_border_width(edge,1)
	node.add_theme_stylebox_override("panel", box)

func _fit() -> void:
	var wide := size.x >= 1000
	var split := roundf(size.x * VIEW / REFERENCE.x)
	var height := size.y - BAR
	header.size = Vector2(size.x,BAR)
	panorama.position = Vector2(0,BAR)
	panorama.size = Vector2(split,height) if wide else Vector2(size.x,roundf(height * 0.36))
	service.position = Vector2(split,BAR) if wide else Vector2(0,panorama.get_rect().end.y)
	service.size = size - service.position
	_panel(service,SIDE_LEFT if wide else SIDE_TOP)
	var tight := not wide or service.size.x < 400
	details.add_theme_constant_override("separation", UI.TIGHT if tight else UI.INSET)
	for side in ["top","bottom","left","right"]:
		_pad.add_theme_constant_override("margin_" + side, UI.GAP if tight else MARGIN)
	slots.visible = wide

func _unhandled_key_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		exited.emit()
