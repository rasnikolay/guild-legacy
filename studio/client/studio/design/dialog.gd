extends ColorRect

# Окно и перекрываемый раздел — соседи. Закрывается только верхний слой.
const UI := preload("ui.gd")
signal closed
var sheet := Panel.new()
var scroll := ScrollContainer.new()
var content := UI.column(UI.BLOCK)
var body := UI.column()
var heading := UI.row(UI.INSET)
var close_button := UI.button("×","plain")
var cancel: Button
var action: Button
var _under: Control
var _origin: Control
var _old_focus: int
var _old_mouse: int
var _margin := UI.inset(content)
var _limit: int
var _pointer := -2
var _contacts := {}
var _start := Vector2.ZERO
var _slop := float(ProjectSettings.get_setting("gui/common/drag_threshold", UI.TIGHT))


func open(area: Control, source: Control, caption: String, limit := UI.FORM, detail := "") -> void:
	_under = area
	_origin = source
	_limit = limit
	_old_focus = area.focus_behavior_recursive
	_old_mouse = area.mouse_behavior_recursive
	area.focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED
	area.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	if area.has_method("cancel_pointer"):
		area.cancel_pointer()
	color = UI.SCRIM
	if not area.has_method("cancel_pointer"):
		var dim := ShaderMaterial.new()
		dim.shader = preload("scrim.gdshader")
		material = dim
	theme = UI.theme_for()
	area.get_parent().add_child(self)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(sheet)
	var frame := UI.box(UI.PANEL, UI.BRONZE)
	frame.shadow_color = Color("00000090")
	frame.shadow_size = UI.BLOCK
	frame.shadow_offset = Vector2(0, UI.GAP)
	sheet.add_theme_stylebox_override("panel", frame)
	_light()
	sheet.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.add_child(_margin)
	_margin.size_flags_horizontal = SIZE_EXPAND_FILL
	var head := UI.column()
	content.add_child(head)
	head.add_child(heading)
	var title := UI.label(caption, "title")
	heading.add_child(title)
	if not detail.is_empty():
		heading.add_child(UI.paragraph(detail, "note"))
	else:
		title.size_flags_horizontal = SIZE_EXPAND_FILL
	close_button.name = "Close"
	close_button.accessibility_name = "Закрыть"
	close_button.tooltip_text = "Закрыть · Esc"
	close_button.custom_minimum_size = Vector2.ONE * UI.HIT
	close_button.add_theme_font_override("font", UI.face("text"))
	close_button.add_theme_font_size_override("font_size", UI.TYPE.title.x)
	close_button.pressed.connect(close)
	heading.add_child(close_button)
	head.add_child(UI.rule())
	content.add_child(body)
	resized.connect(_resize)
	_margin.minimum_size_changed.connect(_fit)
	_resize()
	close_button.grab_focus()

func _light() -> void:
	var glow := TextureRect.new()
	var texture := GradientTexture2D.new()
	texture.gradient = Gradient.new()
	texture.gradient.colors = PackedColorArray([Color("1d3841"), Color("0c1a25")])
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2.ZERO
	texture.fill_to = Vector2(0.9,0.65)
	glow.texture = texture
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.mouse_filter = MOUSE_FILTER_IGNORE
	sheet.add_child(glow)
	glow.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	glow.offset_left = 1
	glow.offset_top = 1
	glow.offset_right = -1
	glow.offset_bottom = -1

func actions(caption: String, callback: Callable, dangerous := false) -> void:
	var pair := BoxContainer.new()
	pair.add_theme_constant_override("separation", UI.GAP)
	pair.vertical = size.x < 360
	resized.connect(func(): pair.vertical = size.x < 360)
	content.add_child(pair)
	cancel = UI.button("Отмена", "primary" if dangerous else "normal")
	action = UI.button(caption, "danger" if dangerous else "primary")
	cancel.name = "Cancel"
	action.name = "Action"
	for button in [cancel,action]:
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		pair.add_child(button)
	cancel.pressed.connect(close)
	action.pressed.connect(callback)
	cancel.grab_focus()

func _resize() -> void:
	cancel_pointer()
	var pad := UI.padding(size.x)
	for side in ["top","bottom","left","right"]:
		_margin.add_theme_constant_override("margin_" + side, pad)
	var narrow := size.x <= 520
	heading.get_child(0).theme = UI.theme_for(narrow)
	content.add_theme_constant_override("separation", 20 if narrow else UI.BLOCK)
	_fit()

func _fit() -> void:
	var room := size - Vector2.ONE * UI.padding(size.x)
	sheet.size = Vector2(minf(_limit, room.x), minf(_margin.get_combined_minimum_size().y, room.y))
	sheet.position = ((size - sheet.size) * 0.5).round()

func close() -> void:
	if not visible: return
	hide()
	cancel_pointer()
	_under.focus_behavior_recursive = _old_focus
	_under.mouse_behavior_recursive = _old_mouse
	if is_instance_valid(_origin) and _available(_origin):
		_origin.grab_focus()
	else:
		for node in _under.find_children("*","Control",true,false):
			if _available(node):
				node.grab_focus()
				break
	closed.emit()
	queue_free()

func _available(node: Control) -> bool:
	return node.is_visible_in_tree() and node.get_focus_mode_with_override() == FOCUS_ALL \
		and not (node is BaseButton and node.disabled)

func _tab(reverse: bool) -> void:
	var stops: Array[Control] = []
	for node in content.find_children("*","Control",true,false):
		if _available(node) and not node.get_meta("skip_tab",false):
			stops.append(node)
	var index := stops.find(get_viewport().gui_get_focus_owner())
	stops[posmod(index + (-1 if reverse else 1), stops.size())].grab_focus()

func cancel_pointer() -> void:
	_pointer = -2
	_contacts.clear()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT,NOTIFICATION_DRAG_BEGIN,NOTIFICATION_APPLICATION_FOCUS_OUT]:
		cancel_pointer()

func _input(e: InputEvent) -> void:
	if not is_visible_in_tree() or focus_behavior_recursive == FOCUS_BEHAVIOR_DISABLED: return
	if e is InputEventKey and e.pressed:
		if e.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			if not e.echo: close()
		elif e.keycode == KEY_TAB:
			get_viewport().set_input_as_handled()
			_tab(e.shift_pressed)
	elif e is InputEventMouseButton and e.device != InputEvent.DEVICE_ID_EMULATION:
		if e.button_index == MOUSE_BUTTON_LEFT:
			_edge(-1,e.position,e.pressed,e.canceled or (e.pressed and e.double_click))
		else:
			cancel_pointer()
	elif e is InputEventScreenTouch:
		_edge(e.index,e.position,e.pressed,e.canceled or (e.pressed and e.double_tap))
	elif e is InputEventGesture:
		cancel_pointer()
	elif e is InputEventScreenDrag or e is InputEventMouseMotion:
		if _pointer != -2 and e.position.distance_to(_start) > _slop:
			cancel_pointer()

func _edge(id: int, point: Vector2, down: bool, canceled: bool) -> void:
	var outside := not sheet.get_global_rect().has_point(point)
	if down and not canceled:
		_pointer = id if outside and _contacts.is_empty() else -2
		_contacts[id] = true
		_start = point
	else:
		_contacts.erase(id)
		var dismiss := not canceled and _pointer == id and outside and point.distance_to(_start) <= _slop
		_pointer = -2
		if dismiss:
			get_viewport().set_input_as_handled()
			close()
