extends Control

signal close_requested()
signal action_requested(key: String)

const CANVAS := Vector2(1280, 720)
const IVORY := Color("fbefd7")
const SILVER := Color("bed2dc")
const GOLD := Color("efc584")
const JADE := Color("a6e2d5")
const COPPER := Color("ffb28e")
const HELP := "Tab   Выбор       Enter   Действие       PgUp / PgDn   Прокрутка"
const PLAN_COUNT := 4
const ACTION_COUNT := 3
const ACTION_WIDTH := 368.0

@onready var _stage: Control = $Stage

var _heading: RichTextLabel
var _current: RichTextLabel
var _preview: RichTextLabel
var _rules: RichTextLabel
var _strength: RichTextLabel
var _risk: RichTextLabel
var _report: RichTextLabel
var _notice: RichTextLabel
var _back: Button
var _plans: Array[Button] = []
var _actions: Array[Button] = []
var _reasons: Array[RichTextLabel] = []
var _order: Array[Control] = []
var _keys: Dictionary[Button, String] = {}
var _selected: Button
var _pending := ""
var _rejected: Array[String] = []
var _pressed_key := ""
var _closing := false


func _ready() -> void:
	resized.connect(_fit)
	_fit()
	_caption(Rect2(68, 15, 390, 25), "В О Е Н Н Ы Й    С О В Е Т", 15, GOLD)
	_heading = _text(Rect2(66, 42, 454, 65), 40, IVORY, true)
	_caption(Rect2(919, 15, 290, 25), "План отряда", 17, JADE)
	_current = _text(Rect2(918, 44, 306, 62), 25, IVORY, true)

	_caption(Rect2(69, 130, 276, 37), "Выбор профиля", 22, GOLD)
	for i in PLAN_COUNT:
		_plans.append(_command(Rect2(127, 192 + 78 * i, 217, 64)))
	_caption(Rect2(398, 136, 185, 36), "Предпросмотр", 21, GOLD)
	_preview = _text(Rect2(587, 131, 621, 46), 30, IVORY, true)
	_caption(Rect2(398, 199, 426, 31), "Порядок правил", 19, GOLD)
	_rules = _text(Rect2(398, 236, 436, 144), 18, IVORY)
	_caption(Rect2(911, 199, 290, 31), "Сильная сторона", 19, JADE)
	_strength = _text(Rect2(882, 232, 326, 56), 18, IVORY)
	_caption(Rect2(911, 291, 290, 31), "Уязвимость", 19, COPPER)
	_risk = _text(Rect2(882, 324, 326, 56), 18, IVORY)
	_caption(Rect2(398, 405, 810, 28), "Разбор решения", 18, GOLD)
	_report = _text(Rect2(398, 438, 810, 65), 18, IVORY)

	for i in ACTION_COUNT:
		_actions.append(_command(Rect2(68, 533, ACTION_WIDTH, 46)))
		_reasons.append(_text(Rect2(68, 585, ACTION_WIDTH, 44), 16, SILVER))
	_notice = _text(Rect2(68, 650, 930, 58), 17, SILVER)
	_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_back = _button(Rect2(1032, 654, 180, 46))
	_back.text = "Закрыть   Esc"
	_back.pressed.connect(_close)
	visibility_changed.connect(_refresh)
	_refresh()


func _fit() -> void:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	_stage.scale = Vector2.ONE * factor
	_stage.position = (size - CANVAS * factor) * 0.5
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("09151e"))


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	if _closing:
		return
	_keys.clear()
	_selected = null
	_write(_heading, view.get("heading", "Тактика отряда"))
	_write(_current, view.get("current", "—"))
	_fill_plans(view.get("plans", []))
	_fill_rules(view.get("rules", []))
	_write(_strength, view.get("strength", ""))
	_write(_risk, view.get("risk", ""))
	_write(_report, view.get("report", ""))
	_fill_actions(view.get("actions", []))
	# Повтор того же снимка не подтверждает одноразовую команду.
	if not _pending.is_empty() and _pending in _keys.values():
		_refresh()
		return
	if not _pending.is_empty():
		_rejected.clear()
	_pending = ""
	_message(HELP, SILVER)
	_refresh()


func _fill_plans(plans: Array) -> void:
	var title := "—"
	for i in PLAN_COUNT:
		var plan: Dictionary = plans[i] if i < plans.size() else {}
		var button := _plans[i]
		var selected: bool = plan.get("selected", false)
		_bind(button, plan, true)
		if selected:
			_selected = button
			title = button.text
			button.text = "›  " + title
			var accent := button.get_theme_stylebox(&"pressed")
			button.add_theme_stylebox_override(&"normal", accent)
			button.add_theme_stylebox_override(&"hover", accent)
		else:
			button.remove_theme_stylebox_override(&"normal")
			button.remove_theme_stylebox_override(&"hover")
	_write(_preview, title)


func _fill_rules(rules: Array) -> void:
	var lines := PackedStringArray()
	for i in mini(3, rules.size()):
		lines.append("%d.   %s" % [i + 1, rules[i]])
	_write(_rules, "\n\n".join(lines) if not lines.is_empty() else "Нет правил")


func _fill_actions(actions: Array) -> void:
	var count := mini(ACTION_COUNT, actions.size())
	var left := (CANVAS.x - count * ACTION_WIDTH - (count - 1) * 20.0) * 0.5
	var has_reason := false
	for i in count:
		if not actions[i].get("reason", "").is_empty():
			has_reason = true
	for i in ACTION_COUNT:
		var button := _actions[i]
		var reason := _reasons[i]
		button.visible = i < count
		reason.visible = false
		if i >= count:
			continue
		var action: Dictionary = actions[i]
		button.position = Vector2(left + i * (ACTION_WIDTH + 20), 533 if has_reason else 551)
		reason.position.x = button.position.x
		_bind(button, action, action.get("enabled", false))
		_write(reason, action.get("reason", ""))
		if not reason.text.is_empty():
			reason.show()
			button.tooltip_text += "\n" + reason.text


func _bind(button: Button, item: Dictionary, enabled: bool) -> void:
	button.text = item.get("title", "")
	button.tooltip_text = button.text
	var key: String = item.get("key", "")
	if enabled and not key.is_empty() and not button.text.is_empty() and key not in _rejected:
		_keys[button] = key


func _arm(button: Button) -> void:
	# Между нажатием и отпусканием кнопка может получить другую команду.
	_pressed_key = _keys.get(button, "")


func _request(button: Button) -> void:
	if _closing or not _pending.is_empty() or not button.is_visible_in_tree() or button.disabled:
		return
	if not _keys.has(button) or (not _pressed_key.is_empty() and _pressed_key != _keys[button]):
		return
	_pressed_key = ""
	_pending = _keys[button]
	_message("Ждём ответа…", GOLD)
	_refresh()
	# Стенд может передать следующий снимок прямо из обработчика сигнала.
	action_requested.emit(_pending)


func show_error(text: String) -> void:
	if not is_node_ready():
		await ready
	if _closing:
		return
	if _pending in _keys.values():
		_rejected.append(_pending)
		_keys.erase(_keys.find_key(_pending))
	_pending = ""
	_message(text if not text.is_empty() else "Не удалось выполнить команду.", COPPER)
	_refresh()


func _close() -> void:
	if _closing or not is_visible_in_tree():
		return
	_closing = true
	_refresh()
	close_requested.emit()


func _refresh() -> void:
	var active := is_visible_in_tree() and not _closing
	set_process_input(active)
	for control in _order:
		if control is Button:
			control.disabled = not active or (control != _back and (
					not _pending.is_empty() or not _keys.has(control)))
			control.focus_mode = FOCUS_NONE if control.disabled else FOCUS_ALL
			control.mouse_default_cursor_shape = CURSOR_ARROW if control.disabled else CURSOR_POINTING_HAND
	if not active or not _pending.is_empty():
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus in _order and focus != _back and _usable(focus):
		return
	if _selected != null and not _selected.disabled:
		_selected.grab_focus()
	else:
		_cycle(null, 1)


func _usable(control: Control) -> bool:
	if not control.is_visible_in_tree():
		return false
	if control is RichTextLabel:
		return control.get_v_scroll_bar().visible
	return control is Button and not control.disabled


func _cycle(owner_control: Control, direction: int) -> void:
	var index := _order.find(owner_control) if owner_control != null else -1
	for step in _order.size():
		index = posmod(index + direction, _order.size())
		if _usable(_order[index]):
			_order[index].grab_focus()
			return


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _closing:
		return
	if event is InputEventMouseButton and event.pressed and event.double_click:
		if event.button_index == MOUSE_BUTTON_LEFT and get_viewport().gui_get_hovered_control() in _order:
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed:
		return
	if event.alt_pressed or event.is_command_or_control_pressed():
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and not is_ancestor_of(focus):
		return
	var code: Key = event.keycode
	if code == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if not event.echo:
			_close()
	elif code == KEY_TAB:
		get_viewport().set_input_as_handled()
		_cycle(focus, -1 if event.shift_pressed else 1)
	elif event.echo and event.is_action(&"ui_accept"):
		get_viewport().set_input_as_handled()
	elif focus is RichTextLabel and code in [KEY_PAGEUP, KEY_PAGEDOWN, KEY_UP, KEY_DOWN]:
		var delta := 26.0 if code in [KEY_UP, KEY_DOWN] else focus.size.y * 0.85
		focus.get_v_scroll_bar().value += -delta if code in [KEY_UP, KEY_PAGEUP] else delta
		get_viewport().set_input_as_handled()


func _message(text: String, tint: Color) -> void:
	_notice.add_theme_color_override(&"default_color", tint)
	_write(_notice, text)


func _write(label: RichTextLabel, text: String) -> void:
	label.text = text
	label.scroll_to_line(0)


func _caption(box: Rect2, text: String, pixels: int, tint: Color) -> void:
	var label := Label.new()
	label.position = box.position
	label.size = box.size
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", pixels)
	label.add_theme_color_override(&"font_color", tint)
	label.text = text
	_stage.add_child(label)


func _text(box: Rect2, pixels: int, tint: Color, heading := false) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.position = box.position
	label.size = box.size
	if heading:
		label.theme_type_variation = &"Heading"
	label.focus_mode = FOCUS_ALL
	label.add_theme_font_size_override(&"normal_font_size", pixels)
	label.add_theme_color_override(&"default_color", tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.bbcode_enabled = false
	_stage.add_child(label)
	_order.append(label)
	return label


func _button(box: Rect2) -> Button:
	var button := Button.new()
	button.position = box.position
	button.size = box.size
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_stage.add_child(button)
	_order.append(button)
	return button


func _command(box: Rect2) -> Button:
	var button := _button(box)
	button.button_down.connect(_arm.bind(button))
	button.pressed.connect(_request.bind(button))
	return button
