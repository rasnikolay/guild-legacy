extends Control

signal close_requested()
signal action_requested(key: String)

const Plan := preload("res://r11/estate/plan.gd")
const SIZE := Vector2(1280, 720)
const IVORY := Color("fff0d6")
const BRASS := Color("ac8253")
const GOLD := Color("ffd692")
const MIST := Color("bfd6db")
const RUST := Color("ffb28e")

@onready var _stage: Control = $Stage
@onready var _plan: Plan = $Stage/Frame/Plan

var _heading: Label
var _funds: Label
var _notes := ScrollContainer.new()
var _notice: Label
var _title: Label
var _detail: Label
var _summary: Label
var _reasons: Label
var _buttons: Array[Button] = []
var _keys: Array[String] = []
var _reset: Button
var _back: Button
var _armed := ""
var _waiting := false
var _closing := false


func _ready() -> void:
	resized.connect(_fit)
	_fit()
	_heading = _caption(Rect2(82, 13, 455, 62), "", 36, IVORY, true)
	_funds = _caption(Rect2(546, 18, 510, 54), "", 19, GOLD)
	_funds.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_back = _button(Rect2(1080, 23, 168, 44), "Закрыть   Esc")
	_back.pressed.connect(_close)
	_reset = _button(Rect2(32, 650, 182, 46), "Весь дом   Home")
	_reset.pressed.connect(_overview)
	_caption(Rect2(236, 644, 604, 26), "Колесо или щипок — масштаб    ·    Тяните план мышью", 17, IVORY)
	_caption(Rect2(236, 672, 604, 26), "Стрелки и Enter — выбор    ·    Tab — переход к действиям", 16, MIST)
	_make_notes()
	for i in 4:
		var button := _button(Rect2(888, 0, 336, 46), "")
		button.button_down.connect(_arm.bind(i))
		button.pressed.connect(_activate.bind(i))
		_buttons.append(button)
		_keys.append("")
	_plan.chosen.connect(_request)
	visibility_changed.connect(_refresh)
	_fill({})


func _fit() -> void:
	var factor := minf(size.x / SIZE.x, size.y / SIZE.y)
	_stage.scale = Vector2.ONE * factor
	_stage.position = (size - SIZE * factor) / 2.0
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("09151f"))
	draw_set_transform(_stage.position, 0, _stage.scale)
	draw_rect(Rect2(0, 0, 1280, 84), Color("172b35"))
	draw_line(Vector2(0, 83), Vector2(1280, 83), BRASS)
	draw_rect(Rect2(864, 96, 384, 600), Color("142732"))
	for box: Rect2 in [Rect2(31, 95, 810, 534), Rect2(864, 96, 384, 600)]:
		draw_rect(box, BRASS, false, 1)
		draw_rect(box.grow(4), Color("8b6a4366"), false, 1)
		for point: Vector2 in [box.position, box.end, Vector2(box.end.x, box.position.y),
				Vector2(box.position.x, box.end.y)]:
			draw_circle(point, 4, BRASS)
			draw_circle(point, 2, GOLD)
	# Медная эмблема на ленте.
	draw_colored_polygon(PackedVector2Array([Vector2(32, 0), Vector2(68, 0),
			Vector2(68, 58), Vector2(50, 75), Vector2(32, 58)]), Color("89442e"))
	draw_polyline(PackedVector2Array([Vector2(37, 0), Vector2(37, 56), Vector2(50, 68),
			Vector2(63, 56), Vector2(63, 0)]), BRASS, 1.5, true)
	draw_polyline(PackedVector2Array([Vector2(39, 39), Vector2(50, 26), Vector2(61, 39)]),
			GOLD, 3, true)
	draw_rect(Rect2(43, 40, 14, 11), GOLD)
	draw_rect(Rect2(48, 44, 4, 7), Color("70321f"))


func _make_notes() -> void:
	_notes.position = Vector2(888, 116)
	_notes.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_notes.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_notes.focus_mode = FOCUS_ALL
	_stage.add_child(_notes)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 13)
	_notes.add_child(column)
	_notice = _line(column, 17, RUST)
	_title = _line(column, 28, GOLD, true)
	_detail = _line(column, 19, IVORY)
	_summary = _line(column, 17, MIST)
	_reasons = _line(column, 16, RUST)


func _line(parent: Control, pixels: int, tint: Color, heading := false) -> Label:
	var label := Label.new()
	if heading:
		label.theme_type_variation = &"Heading"
	label.add_theme_font_size_override(&"font_size", pixels)
	label.add_theme_color_override(&"font_color", tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _caption(box: Rect2, caption: String, pixels: int, tint: Color, heading := false) -> Label:
	var label := _line(_stage, pixels, tint, heading)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.clip_text = true
	label.max_lines_visible = 1
	label.position = box.position
	label.size = box.size
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text = caption
	return label


func _header(label: Label, text: String, pixels: int) -> void:
	label.text = text.replace("\n", " ")
	label.tooltip_text = text
	label.mouse_filter = MOUSE_FILTER_PASS
	var font := label.get_theme_font(&"font")
	while pixels > 16 and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > label.size.x:
		pixels -= 1
	label.add_theme_font_size_override(&"font_size", pixels)


func _button(box: Rect2, caption: String) -> Button:
	var button := Button.new()
	button.position = box.position
	button.size = box.size
	button.text = caption
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_stage.add_child(button)
	return button


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	_fill(view)


func _fill(view: Dictionary) -> void:
	_waiting = false
	_armed = ""
	_header(_heading, view.get("heading", ""), 36)
	_header(_funds, view.get("funds", ""), 19)
	var plots: Array = view.get("plots", [])
	_plan.present(plots, view.get("heading", "") == "Башня")
	var title := ""
	for plot: Dictionary in plots:
		if plot.selected:
			title = plot.title
			if not plot.level.is_empty():
				title += "  ·  " + plot.level
			break
	_note(_notice, "")
	_note(_title, title)
	_note(_detail, view.get("detail", ""))
	_note(_summary, view.get("summary", ""))
	var actions: Array = view.get("actions", [])
	var reasons := PackedStringArray()
	var count := mini(_buttons.size(), actions.size())
	var top := 686 - 58 * count
	_notes.size = Vector2(336, top - 136)
	_notes.scroll_vertical = 0
	for i in _buttons.size():
		var button := _buttons[i]
		button.visible = i < count
		_keys[i] = ""
		if i >= count:
			continue
		var action: Dictionary = actions[i]
		button.position.y = top + 58 * i
		button.text = action.title
		button.tooltip_text = action.title
		if action.enabled and not button.text.is_empty():
			_keys[i] = action.key
		if not action.reason.is_empty():
			reasons.append(action.title + " — " + action.reason)
			button.tooltip_text += "\n" + action.reason
	_note(_reasons, "\n".join(reasons))
	_refresh()


func _note(label: Label, text: String) -> void:
	label.text = text
	label.visible = not text.is_empty()


func show_error(text: String) -> void:
	if not is_node_ready():
		await ready
	_waiting = false
	_armed = ""
	_note(_notice, text if not text.is_empty() else "Не удалось выполнить действие.")
	_notes.scroll_vertical = 0
	_refresh()


func _refresh() -> void:
	var active := is_visible_in_tree() and not _closing
	set_process_input(active)
	_plan.interactive = active and not _waiting
	_plan.cancel_press()
	_armed = ""
	for i in _buttons.size():
		var button := _buttons[i]
		button.disabled = not _plan.interactive or _keys[i].is_empty()
		button.mouse_default_cursor_shape = CURSOR_ARROW if button.disabled else CURSOR_POINTING_HAND
	if active:
		_plan.grab_focus()


func _arm(index: int) -> void:
	_armed = _keys[index]


func _activate(index: int) -> void:
	if _armed == _keys[index] and not _buttons[index].disabled:
		_request(_armed)


func _request(key: String) -> void:
	if key.is_empty() or _waiting or _closing or not is_visible_in_tree():
		return
	_waiting = true
	_note(_notice, "Ждём подтверждения…")
	_refresh()
	action_requested.emit(key)


func _overview() -> void:
	_plan.overview()
	_plan.grab_focus()


func _close() -> void:
	if _closing or not is_visible_in_tree():
		return
	_closing = true
	_refresh()
	close_requested.emit()


func _tab(reverse: bool) -> void:
	var stops: Array[Control] = [_plan]
	if _notes.get_v_scroll_bar().visible:
		stops.append(_notes)
	for button in _buttons:
		if button.visible and not button.disabled:
			stops.append(button)
	stops.append(_reset)
	stops.append(_back)
	var current := stops.find(get_viewport().gui_get_focus_owner())
	var step := -1 if reverse else 1
	stops[posmod(current + step, stops.size()) if current >= 0 else 0].grab_focus()


func _input(event: InputEvent) -> void:
	if _closing or not is_visible_in_tree():
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()
	elif event is InputEventMouseButton and event.pressed and event.double_click:
		var point: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
		if Rect2(Vector2.ZERO, size).has_point(point):
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed:
		if event.echo and event.is_action(&"ui_accept"):
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_TAB:
			get_viewport().set_input_as_handled()
			_tab(event.shift_pressed)
		elif event.keycode == KEY_HOME:
			get_viewport().set_input_as_handled()
			_overview()
		elif event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
			get_viewport().set_input_as_handled()
			var step := maxi(1, int(_notes.size.y) - 30)
			_notes.scroll_vertical += step if event.keycode == KEY_PAGEDOWN else -step
