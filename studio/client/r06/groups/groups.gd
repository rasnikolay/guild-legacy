extends Control

signal action_requested(key: String)
signal close_requested()

const CANVAS := Vector2(1280, 720)
const IVORY := Color("fbefd8")
const GOLD := Color("edc285")
const SILVER := Color("bdd1d9")
const COPPER := Color("ffb697")
const METRICS := ["elapsed", "credited", "discarded", "completed", "earned"]
const CAPTIONS := ["Прошло", "Зачтено", "Не учтено", "Встреч завершено", "Уже получено"]
const TINTS := [IVORY, IVORY, COPPER, IVORY, GOLD]
const WEIGHTS := [1.0, 1.0, 1.0, 1.2, 1.75]

@onready var _stage: Control = $Stage

var _groups: Array[VBoxContainer] = []
var _actions: Array[Button] = []
var _keys: Array[String] = ["", ""]
var _report_scroll: ScrollContainer
var _notice_scroll: ScrollContainer
var _amounts: Array[Label] = []
var _reason: Label
var _empty: Label
var _notice: Label
var _back: Button
var _order: Array[Control] = []
var _waiting := false
var _closing := false
var _last_action := 0


func _ready() -> void:
	resized.connect(_fit)
	_fit()
	_caption(Rect2(73, 21, 470, 26), "П О Х О Д Н Ы Й    Ж У Р Н А Л", 15, GOLD)
	_caption(Rect2(70, 46, 580, 63), "Отряды гильдии", 45, IVORY, true)
	_make_group(46, 0)
	_make_group(640, 1)
	_caption(Rect2(74, 364, 530, 24), "Цена вмешательства", 17, GOLD)
	_caption(Rect2(74, 390, 548, 49),
			"Активный бой встанет на паузу. Учёт времени\nзадания придётся возобновить вручную.", 17, IVORY)
	_caption(Rect2(668, 364, 530, 24), "Фоновое задание", 17, GOLD)
	_caption(Rect2(668, 390, 548, 49),
			"Пауза в бою не останавливает задание.\nУскорение боя не увеличивает добычу отряда.", 17, IVORY)
	_make_report()
	var notices := _scroll(Rect2(72, 656, 940, 54))
	_notice_scroll = notices.get_parent()
	_notice = _line(notices, 16, SILVER)
	_back = _button(Rect2(1032, 658, 174, 46))
	_back.text = "Закрыть   Esc"
	_back.pressed.connect(_close)
	visibility_changed.connect(_refresh)
	_set_view({})


func _fit() -> void:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	_stage.scale = Vector2.ONE * factor
	_stage.position = (size - CANVAS * factor) * 0.5
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("09131c"))


func _make_group(x: float, index: int) -> void:
	var content := _scroll(Rect2(x + 104, 145, 464, 142))
	content.alignment = BoxContainer.ALIGNMENT_BEGIN
	content.add_theme_constant_override("separation", 6)
	_groups.append(content)
	_line(content, 28, IVORY, true).name = "Title"
	_line(content, 19, GOLD).name = "Status"
	_line(content, 18, SILVER).name = "Members"
	_line(content, 16, COPPER).name = "Reason"
	var button := _button(Rect2(x + 28, 298, 538, 44))
	button.pressed.connect(_request.bind(index))
	_actions.append(button)


func _make_report() -> void:
	_caption(Rect2(73, 451, 362, 42), "Отчёт о задании", 28, IVORY, true)
	var risk := _caption(Rect2(443, 454, 762, 38),
			"До 8 ч за перерыв. Первое поражение остановит задание.", 17, COPPER)
	risk.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var report := _scroll(Rect2(74, 503, 1132, 122))
	_report_scroll = report.get_parent()
	report.add_theme_constant_override("separation", 13)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	report.add_child(row)
	for i in METRICS.size():
		var column := VBoxContainer.new()
		column.size_flags_horizontal = SIZE_EXPAND_FILL
		column.size_flags_stretch_ratio = WEIGHTS[i]
		row.add_child(column)
		_line(column, 16, SILVER).text = CAPTIONS[i]
		_amounts.append(_line(column, 23, TINTS[i]))
	_reason = _line(report, 17, SILVER)
	_empty = _caption(Rect2(90, 510, 1100, 94),
			"Отчёта пока нет. Здесь появятся время в пути, итоги встреч и добыча.", 19, SILVER)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	_set_view(view)


func _set_view(view: Dictionary) -> void:
	_waiting = false
	_closing = false
	_fill_group(0, _section(view, "active"))
	_fill_group(1, _section(view, "reserve"))
	var report := _section(view, "report")
	_empty.visible = report.is_empty()
	_report_scroll.visible = not report.is_empty()
	for i in METRICS.size():
		_amounts[i].text = _field(report, METRICS[i], "—")
	_reason.text = _field(report, "reason")
	_reason.visible = not _reason.text.is_empty()
	for control in _order:
		if control is ScrollContainer:
			control.scroll_vertical = 0
	_message("Tab или стрелки   Выбор       Enter   Действие       PgUp / PgDn   Прокрутка", SILVER)
	_refresh()


func _section(data: Dictionary, key: String) -> Dictionary:
	var value: Variant = data.get(key)
	return value if value is Dictionary else {}


func _field(data: Dictionary, key: String, fallback := "") -> String:
	var value: Variant = data.get(key)
	return value if value is String and not value.strip_edges().is_empty() else fallback


func _fill_group(index: int, data: Dictionary) -> void:
	var group := _groups[index]
	var fallback := "Активный отряд" if index == 0 else "Фоновый отряд"
	group.get_node("Title").text = _field(data, "title", fallback)
	group.get_node("Status").text = _field(data, "status", "Нет сведений")
	var names := PackedStringArray()
	var members: Variant = data.get("members")
	if members is Array or members is PackedStringArray:
		for member in members:
			if member is String and not member.strip_edges().is_empty():
				names.append(member)
	var roster := "   •   ".join(names) if not names.is_empty() else "—"
	group.get_node("Members").text = "Состав   ·   " + roster
	var caption := _field(data, "action")
	_keys[index] = _field(data, "key") if not caption.is_empty() else ""
	var reason: Label = group.get_node("Reason")
	var blocked := _keys[index].is_empty() and not caption.is_empty()
	reason.text = _field(data, "reason", "Действие недоступно" if blocked else "")
	reason.visible = not reason.text.is_empty()
	var button := _actions[index]
	button.text = caption if not caption.is_empty() else "Недоступно"
	button.tooltip_text = button.text


func show_error(text: String) -> void:
	if not is_node_ready():
		await ready
	_waiting = false
	_closing = false
	_message(text if not text.strip_edges().is_empty() else "Запрос не выполнен.", COPPER)
	_refresh()


func _message(text: String, tint: Color) -> void:
	_notice.text = text
	_notice.add_theme_color_override("font_color", tint)
	_notice_scroll.scroll_vertical = 0


func _request(index: int) -> void:
	if _waiting or _closing or not is_visible_in_tree() or _actions[index].disabled:
		return
	var key := _keys[index]
	if key.is_empty():
		return
	_waiting = true
	_last_action = index
	_message("Ждём подтверждения…", GOLD)
	_refresh()
	action_requested.emit(key)


func _close() -> void:
	if _closing or not is_visible_in_tree():
		return
	_closing = true
	_refresh()
	close_requested.emit()


func _refresh() -> void:
	var active := is_visible_in_tree() and not _closing
	set_process_input(active)
	for i in _actions.size():
		_enable(_actions[i], active and not _waiting and not _keys[i].is_empty())
	_enable(_back, active)
	_link_focus()
	if not active:
		return
	if not _actions[_last_action].disabled:
		_actions[_last_action].grab_focus()
	elif not _actions[1 - _last_action].disabled:
		_actions[1 - _last_action].grab_focus()
	else:
		_back.grab_focus()


func _enable(button: Button, enabled: bool) -> void:
	button.disabled = not enabled
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND if enabled else CURSOR_ARROW


func _link_focus() -> void:
	if not is_inside_tree():
		return
	var available: Array[Control] = []
	for control in _order:
		var usable := control.is_visible_in_tree() and not _closing
		if control is Button:
			usable = usable and not control.disabled
		elif control is ScrollContainer:
			usable = usable and control.get_v_scroll_bar().visible
		control.focus_mode = FOCUS_ALL if usable else FOCUS_NONE
		if usable:
			available.append(control)
	for i in available.size():
		var control := available[i]
		control.focus_previous = control.get_path_to(available[i - 1])
		control.focus_next = control.get_path_to(available[(i + 1) % available.size()])
		control.focus_neighbor_left = control.focus_previous
		control.focus_neighbor_right = control.focus_next
		control.focus_neighbor_top = control.focus_previous
		control.focus_neighbor_bottom = control.focus_next


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _closing:
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()
	elif event is InputEventMouseButton and event.double_click and event.pressed:
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed:
		if event.echo and event.is_action(&"ui_accept"):
			get_viewport().set_input_as_handled()
		elif event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
			var focus := get_viewport().gui_get_focus_owner()
			if focus is ScrollContainer and focus in _order:
				var step := int(focus.size.y) - 22
				focus.scroll_vertical += step if event.keycode == KEY_PAGEDOWN else -step
				get_viewport().set_input_as_handled()


func _scroll(bounds: Rect2) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.position = bounds.position
	scroll.size = bounds.size
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_stage.add_child(scroll)
	_order.append(scroll)
	scroll.get_v_scroll_bar().visibility_changed.connect(_link_focus, CONNECT_DEFERRED)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	content.size_flags_vertical = SIZE_EXPAND_FILL
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	scroll.add_child(content)
	return content


func _button(bounds: Rect2) -> Button:
	var button := Button.new()
	button.position = bounds.position
	button.size = bounds.size
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_stage.add_child(button)
	_order.append(button)
	return button


func _line(parent: Control, pixels: int, tint: Color, heading := false) -> Label:
	var label := Label.new()
	if heading:
		label.theme_type_variation = &"Heading"
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _caption(bounds: Rect2, text: String, pixels: int, tint: Color, heading := false) -> Label:
	var label := _line(_stage, pixels, tint, heading)
	label.position = bounds.position
	label.size = bounds.size
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text = text
	return label
