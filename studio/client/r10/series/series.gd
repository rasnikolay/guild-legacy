extends Control

signal close_requested()
signal action_requested(key: String)

const CANVAS := Vector2(1280, 720)
const IVORY := Color("fbefd7")
const SILVER := Color("c2d4d7")
const GOLD := Color("f5cd8a")
const MINT := Color("a6ebce")
const COPPER := Color("ffb697")
const HELP := "Tab   Выбор       Enter   Действие       PgUp / PgDn   Прокрутка"
const ACTION_LIMIT := 5

@onready var _stage: Control = $Stage
@onready var _light: ColorRect = $Stage/Light

var _heading: RichTextLabel
var _caption: RichTextLabel
var _rows: Array[Dictionary] = []
var _state: RichTextLabel
var _summary: RichTextLabel
var _notice: RichTextLabel
var _back: Button
var _actions: Array[Button] = []
var _reasons: Array[RichTextLabel] = []
var _order: Array[Control] = []
var _keys: Dictionary[Button, String] = {}
var _used: Dictionary[String, bool] = {}
var _held: Dictionary[Button, String] = {}
var _last: Button
var _waiting := false
var _closing := false
var _glow: Tween


func _ready() -> void:
	resized.connect(_fit)
	_fit()
	_heading = _text(Rect2(63, 4, 750, 51), 38, IVORY, true)
	_caption = _text(Rect2(65, 55, 746, 51), 16, SILVER)
	_label(Rect2(66, 115, 224, 36), "Пробные бои", 23, GOLD)
	_label(Rect2(308, 115, 604, 36), "Даже 20 побед из 20 не гарантируют следующую победу.", 17, IVORY)
	_label(Rect2(972, 115, 90, 36), "Победа", 16, MINT)
	_label(Rect2(1102, 115, 120, 36), "Поражение", 16, COPPER)
	_label(Rect2(66, 157, 230, 27), "Тактика и результат", 16, SILVER)
	_label(Rect2(934, 157, 280, 27), "Время и потери", 16, SILVER)
	for y in [184, 282]:
		_rows.append({
			"title": _text(Rect2(66, y + 4, 226, 48), 20, IVORY, true),
			"wins": _text(Rect2(66, y + 53, 226, 40), 19, MINT),
			"median": _text(Rect2(934, y + 6, 280, 32), 18, IVORY),
			"reason": _text(Rect2(934, y + 39, 280, 54), 16, SILVER),
		})
	_label(Rect2(160, 391, 386, 31), "Зачёт и допуск к повтору", 21, GOLD)
	_state = _text(Rect2(160, 425, 386, 83), 18, IVORY)
	_label(Rect2(588, 391, 626, 31), "Сводка отряда", 21, GOLD)
	_summary = _text(Rect2(588, 425, 626, 83), 18, IVORY)
	for i in ACTION_LIMIT:
		var button := _button(Rect2(0, 0, 220, 54))
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.hide()
		button.button_down.connect(_arm.bind(button))
		button.pressed.connect(_request.bind(button))
		_actions.append(button)
		_reasons.append(_text(Rect2(0, 592, 220, 48), 16, SILVER))
	_notice = _text(Rect2(65, 656, 940, 54), 17, SILVER)
	_back = _button(Rect2(1032, 660, 182, 46))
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
	draw_rect(Rect2(Vector2.ZERO, size), Color("091720"))


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	if _closing:
		return
	var panels: Array = view.get("panels", [])
	var sample_changed := _caption.text != str(view.get("caption", ""))
	_write(_heading, view.get("heading", "Тренировка отряда"))
	_write(_caption, view.get("caption", ""))
	for i in _rows.size():
		var panel: Dictionary = panels[i] if i < panels.size() else {}
		for field: String in _rows[i]:
			_write(_rows[i][field], panel.get(field, "—"))
	$Stage/Marks.present(panels)
	_write(_state, view.get("state", ""))
	_write(_summary, view.get("summary", ""))
	_fill_actions(view.get("actions", []))
	var status: String = view.get("_status", "")
	_message(status if not status.is_empty() else HELP, SILVER)
	if _waiting:
		_highlight(sample_changed)
	_waiting = false
	_refresh()


func _fill_actions(actions: Array) -> void:
	_keys.clear()
	var count := mini(actions.size(), ACTION_LIMIT)
	var width := minf(336, floorf((1152.0 - 14 * (count - 1)) / maxi(1, count)))
	var start := floorf((1280 - count * width - (count - 1) * 14) * 0.5)
	var with_notes := false
	for action: Dictionary in actions:
		if not action.get("reason", "").is_empty():
			with_notes = true
	for i in ACTION_LIMIT:
		var button := _actions[i]
		var note := _reasons[i]
		button.visible = i < count
		note.hide()
		if i >= count:
			continue
		var item: Dictionary = actions[i]
		var x := start + i * (width + 14)
		button.position = Vector2(x, 530 if with_notes else 554)
		button.size.x = width
		button.text = item.get("title", "")
		button.tooltip_text = button.text
		var key: String = item.get("key", "")
		if item.get("enabled", false) and not key.is_empty() and not button.text.is_empty():
			_keys[button] = key
		var reason: String = item.get("reason", "")
		if not reason.is_empty():
			note.position.x = x + 2
			note.size.x = width - 4
			note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			note.show()
			_write(note, reason)
			button.tooltip_text += "\n" + reason


func _arm(button: Button) -> void:
	# Пока нажата кнопка, стенд может сменить набор действий.
	_held[button] = _keys.get(button, "")


func _request(button: Button) -> void:
	if _waiting or _closing or not button.is_visible_in_tree() or button.disabled:
		return
	var key: String = _keys.get(button, "")
	if key.is_empty() or _used.has(key) or _held.get(button, key) != key:
		return
	_used[key] = true
	_last = button
	_waiting = true
	_message("Ждём результата…", GOLD)
	_refresh()
	# Ответ может прийти синхронно и заменить весь снимок.
	action_requested.emit(key)


func show_error(text: String) -> void:
	if not is_node_ready():
		await ready
	if _closing:
		return
	_waiting = false
	_message(text if not text.is_empty() else "Команда не выполнена.", COPPER)
	_refresh()


func _message(text: String, color: Color) -> void:
	_notice.add_theme_color_override(&"default_color", color)
	_write(_notice, text)


func _highlight(sample_changed: bool) -> void:
	if _glow != null:
		_glow.kill()
	_light.position.y = 157 if sample_changed else 381
	_light.size.y = 222 if sample_changed else 135
	_light.color.a = 0.0
	_glow = create_tween().set_trans(Tween.TRANS_SINE)
	_glow.tween_property(_light, "color:a", 0.13, 0.12)
	_glow.tween_property(_light, "color:a", 0.0, 0.52)


func _close() -> void:
	if _closing or not is_visible_in_tree():
		return
	_closing = true
	_refresh()
	close_requested.emit()


func _refresh() -> void:
	var active := is_visible_in_tree() and not _closing
	set_process_input(active)
	for button in _actions:
		var key: String = _keys.get(button, "")
		_enable(button, active and not _waiting and not key.is_empty() and not _used.has(key))
	_enable(_back, active)
	if not active or _waiting:
		return
	if _last != null and not _last.disabled:
		_last.grab_focus()
		return
	for button in _actions:
		if not button.disabled:
			button.grab_focus()
			return
	_back.grab_focus()


func _enable(button: Button, enabled: bool) -> void:
	button.disabled = not enabled
	button.focus_mode = FOCUS_ALL if enabled else FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND if enabled else CURSOR_ARROW


func _cycle(focus: Control, step: int) -> void:
	var i := _order.find(focus) if focus != null else -1
	if i == -1 and step < 0:
		i = 0
	for n in _order.size():
		i = posmod(i + step, _order.size())
		var target := _order[i]
		if not target.is_visible_in_tree():
			continue
		if target is Button and not target.disabled:
			target.grab_focus()
			return
		if target is RichTextLabel and target.get_v_scroll_bar().visible:
			target.grab_focus()
			return


func _input(event: InputEvent) -> void:
	if _closing or not is_visible_in_tree():
		return
	if event is InputEventMouseButton and event.pressed and event.double_click:
		if event.button_index == MOUSE_BUTTON_LEFT and get_viewport().gui_get_hovered_control() in _actions:
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed:
		return
	if event.alt_pressed or event.is_command_or_control_pressed():
		return
	var focus := get_viewport().gui_get_focus_owner()
	if event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if not event.echo:
			_close()
	elif focus != null and not is_ancestor_of(focus):
		return
	elif event.keycode == KEY_TAB:
		get_viewport().set_input_as_handled()
		_cycle(focus, -1 if event.shift_pressed else 1)
	elif event.echo and event.is_action(&"ui_accept"):
		get_viewport().set_input_as_handled()
	elif focus is RichTextLabel and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN, KEY_UP, KEY_DOWN]:
		var shift := 22.0 if event.keycode in [KEY_UP, KEY_DOWN] else focus.size.y * 0.8
		focus.get_v_scroll_bar().value += -shift if event.keycode in [KEY_UP, KEY_PAGEUP] else shift
		get_viewport().set_input_as_handled()


func _write(label: RichTextLabel, text: String) -> void:
	label.text = text
	label.scroll_to_line(0)


func _text(box: Rect2, pixels: int, color: Color, heading := false) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.position = box.position
	label.size = box.size
	if heading:
		label.theme_type_variation = &"Heading"
	label.add_theme_font_size_override(&"normal_font_size", pixels)
	label.add_theme_color_override(&"default_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.focus_mode = FOCUS_ALL
	_stage.add_child(label)
	_order.append(label)
	return label


func _label(box: Rect2, text: String, pixels: int, color: Color) -> void:
	var label := Label.new()
	label.position = box.position
	label.size = box.size
	label.text = text
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", pixels)
	label.add_theme_color_override(&"font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stage.add_child(label)


func _button(box: Rect2) -> Button:
	var button := Button.new()
	button.position = box.position
	button.size = box.size
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_stage.add_child(button)
	_order.append(button)
	return button
