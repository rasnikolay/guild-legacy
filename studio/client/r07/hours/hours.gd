extends Control

signal close_requested()
signal action_requested(key: String)

const CANVAS := Vector2(1280, 720)
const IVORY := Color("fff0d6")
const GOLD := Color("ffcf84")
const SILVER := Color("c1d6dc")
const COPPER := Color("ffb59a")
const TINTS := [IVORY, IVORY, GOLD, COPPER]
const HINT := "Tab   Выбор         Enter   Действие         PgUp / PgDn   Прокрутка"

@onready var _stage: Control = $Stage

var _heading: Label
var _state: Label
var _titles: Array[Label] = []
var _values: Array[Label] = []
var _report: VBoxContainer
var _commands: VBoxContainer
var _notice: Label
var _exit: Button
var _scrolls: Array[ScrollContainer] = []
var _available: Array[Button] = []
var _pending_key := ""
var _closing := false


func _ready() -> void:
	resized.connect(_fit)
	_fit()
	var header := _column(Rect2(164, 16, 512, 126), 3, true)
	_heading = _label(header, 44, IVORY, true)
	_state = _label(header, 21, GOLD)
	for i in TINTS.size():
		var metric := _column(Rect2(64 + i * 297, 171, 261, 82), 4, true)
		var title := _label(metric, 18, SILVER)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_titles.append(title)
		var value := _label(metric, 32, TINTS[i], true)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_values.append(value)

	_report = _column(Rect2(74, 289, 710, 330), 16)
	var caption := _label(_stage, 28, IVORY, true)
	caption.position = Vector2(835, 280)
	caption.size = Vector2(152, 42)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.text = "Действия"
	_commands = _column(Rect2(835, 327, 372, 294), 10)
	_notice = _label(_column(Rect2(72, 653, 930, 56), 0, true), 17, SILVER)
	_exit = _button(_stage, "Закрыть   Esc")
	_exit.position = Vector2(1031, 657)
	_exit.size = Vector2(176, 50)
	_exit.pressed.connect(_close)
	visibility_changed.connect(_refresh)
	_refresh()


func _fit() -> void:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	_stage.scale = Vector2.ONE * factor
	_stage.position = (size - CANVAS * factor) * 0.5
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("09141e"))


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	var actions: Array = view.get("actions", [])
	# Повтор прежнего снимка не подтверждает уже отправленную команду.
	if not _pending_key.is_empty():
		for action: Dictionary in actions:
			if action.get("key") == _pending_key:
				return
	_pending_key = ""
	_closing = false
	_heading.text = view.get("heading", "")
	_state.text = view.get("state", "")
	var metrics: Array = view.get("metrics", [])
	for i in _titles.size():
		var metric: Dictionary = metrics[i] if i < metrics.size() else {}
		_titles[i].text = metric.get("title", "")
		_values[i].text = metric.get("value", "")

	_clear(_report)
	_label(_report, 27, IVORY, true).text = view.get("summary", "")
	for line: String in view.get("lines", []):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 13)
		_report.add_child(row)
		var marker := _label(row, 18, GOLD)
		marker.autowrap_mode = TextServer.AUTOWRAP_OFF
		marker.text = "◆"
		var fact := _label(row, 18, SILVER)
		fact.size_flags_horizontal = SIZE_EXPAND_FILL
		fact.text = line

	_available.clear()
	_clear(_commands)
	for action: Dictionary in actions:
		_add_action(action)
	for scroll in _scrolls:
		scroll.scroll_vertical = 0
	_message(HINT, SILVER)
	_refresh()


func _clear(column: VBoxContainer) -> void:
	# Кнопка, нажатая до смены снимка, не должна получить новый ключ.
	for child: Control in column.get_children():
		child.hide()
		child.queue_free()


func _add_action(action: Dictionary) -> void:
	var title: String = action.get("title", "")
	var key: String = action.get("key", "")
	var reason: String = action.get("reason", "")
	var button := _button(_commands, title)
	var valid := not key.strip_edges().is_empty() and not title.strip_edges().is_empty()
	if valid and action.get("enabled", false):
		_available.append(button)
		button.pressed.connect(_request.bind(button, key))
	else:
		_enable(button, false)
	if not reason.is_empty():
		_label(_commands, 16, COPPER).text = reason


func _request(button: Button, key: String) -> void:
	if _closing or not _pending_key.is_empty() or not is_visible_in_tree():
		return
	if button not in _available or button.disabled:
		return
	_pending_key = key
	_message("Ждём ответа…", GOLD)
	_refresh()
	# Стенд может вызвать present() внутри обработчика сигнала.
	action_requested.emit(key)


func show_error(text: String) -> void:
	if not is_node_ready():
		await ready
	_pending_key = ""
	_closing = false
	_message(text if not text.is_empty() else "Не удалось выполнить действие.", COPPER)
	_refresh()


func _message(text: String, tint: Color) -> void:
	_notice.text = text
	_notice.add_theme_color_override("font_color", tint)
	_scrolls.back().scroll_vertical = 0


func _close() -> void:
	if _closing or not is_visible_in_tree():
		return
	_closing = true
	_refresh()
	close_requested.emit()


func _refresh() -> void:
	var active := is_visible_in_tree() and not _closing
	set_process_input(active)
	for button in _available:
		_enable(button, active and _pending_key.is_empty())
	_enable(_exit, active)
	if active:
		if _available.is_empty() or not _pending_key.is_empty():
			_exit.grab_focus()
		else:
			_available.front().grab_focus()


func _enable(button: Button, enabled: bool) -> void:
	button.disabled = not enabled
	button.focus_mode = FOCUS_ALL if enabled else FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND if enabled else CURSOR_ARROW


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.double_click:
		if event.button_index == MOUSE_BUTTON_LEFT and _stage.get_global_rect().has_point(event.position):
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()
		return
	if not event is InputEventKey or not event.pressed:
		return
	var current := get_viewport().gui_get_focus_owner()
	if current != null and not is_ancestor_of(current):
		return
	if event.echo and event.is_action(&"ui_accept"):
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_TAB:
		get_viewport().set_input_as_handled()
		_cycle(current, -1 if event.shift_pressed else 1)
	elif current is ScrollContainer and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		var step := int(current.size.y) - 30
		current.scroll_vertical += step if event.keycode == KEY_PAGEDOWN else -step
		get_viewport().set_input_as_handled()


func _cycle(current: Control, direction: int) -> void:
	var order: Array[Control] = []
	for button in _available:
		if not button.disabled:
			order.append(button)
	for scroll in _scrolls:
		if scroll.get_v_scroll_bar().visible:
			order.append(scroll)
	order.append(_exit)
	var index := order.find(current)
	if index < 0:
		index = -1 if direction > 0 else 0
	order[posmod(index + direction, order.size())].grab_focus()


func _column(bounds: Rect2, gap: int, centered := false) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.position = bounds.position
	scroll.size = bounds.size
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.get_v_scroll_bar().focus_mode = FOCUS_NONE
	scroll.focus_mode = FOCUS_ALL
	scroll.follow_focus = true
	_stage.add_child(scroll)
	_scrolls.append(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	column.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", gap)
	if centered:
		column.alignment = BoxContainer.ALIGNMENT_CENTER
	scroll.add_child(column)
	return column


func _label(parent: Control, pixels: int, tint: Color, heading := false) -> Label:
	var label := Label.new()
	if heading:
		label.theme_type_variation = &"Heading"
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _button(parent: Control, title: String) -> Button:
	var button := Button.new()
	button.text = title
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.tooltip_text = title
	button.custom_minimum_size = Vector2(0, 50)
	button.gui_input.connect(_mouse_focus.bind(button))
	parent.add_child(button)
	return button


func _mouse_focus(event: InputEvent, button: Button) -> void:
	if event is InputEventMouseMotion and not event.relative.is_zero_approx() and not button.disabled:
		button.grab_focus()
