extends Control

signal close_requested()
signal action_requested(key: String)

const SIZE := Vector2(1280, 720)
const IVORY := Color("f5ead1")
const SILVER := Color("bfd2dd")
const GOLD := Color("efbd79")
const FROST := Color("9cd9df")
const RUST := Color("ffac80")
const KEYS := ["previous_key", "next_key", "confirm_key", "undo_key"]

@onready var _stage: Control = $Stage
@onready var _sheet: Control = $Stage/Sheet
@onready var _list: ScrollContainer = $Stage/Sheet/List
@onready var _rows: VBoxContainer = $Stage/Sheet/List/Rows
@onready var _modal: ColorRect = $Stage/Modal

var _summary: RichTextLabel
var _page: Label
var _empty: Label
var _detail: RichTextLabel
var _consequence: RichTextLabel
var _notice: RichTextLabel
var _close: Button
var _previous: Button
var _next: Button
var _review: Button
var _undo: Button
var _warning: RichTextLabel
var _cancel: Button
var _confirm: Button

var _view: Dictionary = {}
var _selected_id := ""
var _remembered: Dictionary = {}
var _selected: Button
var _waiting := false
var _closing := false
var _error := ""


func _ready() -> void:
	resized.connect(_fit)
	_fit()
	_build_sheet()
	_build_modal()
	visibility_changed.connect(_visibility_changed)
	_render()


func _fit() -> void:
	_stage.scale = Vector2.ONE * minf(size.x / SIZE.x, size.y / SIZE.y)
	_stage.position = (size - SIZE * _stage.scale) * 0.5


func _build_sheet() -> void:
	_label(_sheet, Rect2(117, 18, 320, 24), "Г И Л Ь Д И Я    /    С К Л А Д", 14, GOLD)
	_label(_sheet, Rect2(115, 40, 350, 50), "Проверка склада", 34, IVORY)
	_summary = _paragraph(_sheet, Rect2(476, 23, 578, 69), 19, IVORY)
	_close = _button(_sheet, Rect2(1082, 32, 162, 46), "Назад   Esc")
	_close.pressed.connect(_leave)

	_label(_sheet, Rect2(68, 122, 400, 34), "Вещь и причина", 17, SILVER)
	_label(_sheet, Rect2(470, 122, 148, 34), "Решение", 17, SILVER)
	_label(_sheet, Rect2(616, 122, 132, 34), "Металл", 17, SILVER).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_empty = _label(_sheet, Rect2(58, 342, 714, 48), "На этой странице нет вещей", 20, SILVER)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_previous = _button(_sheet, Rect2(48, 604, 186, 40), "Ранее   PgUp")
	_previous.pressed.connect(_request.bind("previous_key"))
	_page = _label(_sheet, Rect2(242, 604, 346, 40), "", 17, SILVER)
	_page.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_next = _button(_sheet, Rect2(596, 604, 186, 40), "Далее   PgDn")
	_next.pressed.connect(_request.bind("next_key"))

	_label(_sheet, Rect2(840, 234, 376, 28), "Выбранная вещь", 17, GOLD)
	_detail = _paragraph(_sheet, Rect2(840, 268, 382, 116), 18, IVORY)
	_label(_sheet, Rect2(840, 408, 376, 28), "Итог отбора", 17, GOLD)
	_consequence = _paragraph(_sheet, Rect2(840, 444, 382, 116), 18, IVORY)
	_undo = _button(_sheet, Rect2(836, 580, 186, 52), "Восстановить")
	_undo.pressed.connect(_request.bind("undo_key"))
	_review = _button(_sheet, Rect2(1036, 580, 188, 52), "Разобрать…", true)
	_review.pressed.connect(_ask)
	_notice = _paragraph(_sheet, Rect2(42, 665, 1196, 49), 16, SILVER)


func _build_modal() -> void:
	var panel := Panel.new()
	panel.position = Vector2(310, 168)
	panel.size = Vector2(660, 384)
	panel.add_theme_stylebox_override("panel", _box(Color("12202b"), GOLD, 2))
	_modal.add_child(panel)
	_label(_modal, Rect2(344, 186, 592, 46), "Подтвердить разбор?", 28, IVORY)
	_label(_modal, Rect2(344, 236, 592, 32), "Будут разобраны все отобранные вещи.", 19, RUST)
	_warning = _paragraph(_modal, Rect2(344, 284, 592, 164), 19, SILVER)
	_cancel = _button(_modal, Rect2(344, 472, 260, 50), "Отмена   Esc")
	_cancel.pressed.connect(_dismiss)
	_confirm = _button(_modal, Rect2(664, 472, 272, 50), "Подтвердить разбор", true)
	_confirm.pressed.connect(_request.bind("confirm_key"))


func present(view: Dictionary) -> void:
	if _waiting and not _closing and view == _view:
		return
	_waiting = false
	_closing = false
	_error = ""
	if _valid(view):
		_view = view.duplicate(true)
	else:
		_view = {}
		_error = "Не удалось показать отбор. Откройте склад заново."
	if is_node_ready():
		_render()


func _valid(view: Dictionary) -> bool:
	if view.is_empty():
		return true
	var entries: Variant = view.get("rows")
	if not entries is Array or entries.size() > 40:
		return false
	for field in KEYS + ["summary", "page", "consequence"]:
		if not view.get(field, "") is String:
			return false
	var seen := {}
	for entry in entries:
		if not entry is Dictionary or not entry.get("keep") is bool:
			return false
		for field in ["id", "title", "reason", "value"]:
			if not entry.get(field) is String:
				return false
		if entry.id.strip_edges().is_empty() or entry.title.strip_edges().is_empty() or seen.has(entry.id):
			return false
		seen[entry.id] = true
	return true


func show_error(text: String) -> void:
	_error = text if not text.strip_edges().is_empty() else "Команда не выполнена."
	_waiting = false
	_closing = false
	if is_node_ready():
		_modal.hide()
		_update_controls()
		_focus_row()


func _render() -> void:
	_modal.hide()
	_set_text(_summary, _view.get("summary", ""))
	_set_text(_consequence, _view.get("consequence", ""))
	_page.text = _view.get("page", "")
	_page.tooltip_text = _page.text
	_selected = null
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	var entries: Array = _view.get("rows", [])
	var remembered: String = _remembered.get(_page.text, "")
	var positions := {}
	for i in entries.size():
		var entry: Dictionary = entries[i]
		_add_row(entry, i)
		positions[entry.id] = i
	_empty.visible = entries.is_empty()
	if entries.is_empty():
		_set_text(_detail, "Нет выбранной вещи.")
	else:
		_select(positions.get(_selected_id, positions.get(remembered, 0)))
	_update_controls()
	_focus_row.call_deferred()


func _add_row(entry: Dictionary, index: int) -> void:
	var row := _button(_rows, Rect2(0, 0, 704, 54), "")
	row.custom_minimum_size = Vector2(704, 54)
	row.add_theme_stylebox_override("normal", _row_style(index, false))
	row.focus_entered.connect(_select.bind(index))
	row.pressed.connect(_select.bind(index))
	var decision := "Сохранить" if entry.keep else "Разбор"
	var color := FROST if entry.keep else GOLD
	_label(row, Rect2(20, 1, 382, 26), entry.title, 18, IVORY)
	_label(row, Rect2(20, 27, 382, 24), entry.reason, 15, SILVER)
	_label(row, Rect2(422, 0, 144, 54), decision, 17, color)
	_label(row, Rect2(568, 0, 132, 54), entry.value, 17, color).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.tooltip_text = _description(entry)
	row.accessibility_name = row.tooltip_text


func _description(entry: Dictionary) -> String:
	var decision := "Сохранить" if entry.keep else "Разбор"
	if not entry.value.is_empty():
		decision += "   ·   " + entry.value
	return entry.title + "\n" + decision + "\n" + entry.reason


func _select(index: int) -> void:
	var row := _rows.get_child(index) as Button
	if _selected == row:
		return
	if _selected != null:
		_selected.add_theme_stylebox_override("normal", _row_style(_selected.get_index(), false))
	_selected = row
	_selected.add_theme_stylebox_override("normal", _row_style(index, true))
	var entry: Dictionary = _view.rows[index]
	_selected_id = entry.id
	_remembered[_page.text] = _selected_id
	_set_text(_detail, _description(entry))


func _focus_row() -> void:
	if not is_visible_in_tree() or _modal.visible or _closing:
		return
	if _selected == null:
		_close.grab_focus()
	else:
		_selected.grab_focus()
		_list.ensure_control_visible(_selected)


func _visibility_changed() -> void:
	if is_visible_in_tree():
		_focus_row.call_deferred()
	elif _modal.visible:
		_modal.hide()
		_update_controls()


func _available(field: String) -> bool:
	var key: String = _view.get(field, "")
	return not _waiting and not _closing and not key.strip_edges().is_empty()


func _update_controls() -> void:
	_sheet.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if _modal.visible else Control.FOCUS_BEHAVIOR_INHERITED
	_previous.disabled = not _available("previous_key")
	_next.disabled = not _available("next_key")
	_review.disabled = not _available("confirm_key")
	_undo.disabled = not _available("undo_key")
	_close.disabled = _closing
	_notice.add_theme_color_override("default_color", SILVER if _error.is_empty() else RUST)
	if _waiting or _closing:
		_set_text(_notice, "Ждём ответа…")
	elif not _error.is_empty():
		_set_text(_notice, _error)
	else:
		_set_text(_notice, "↑ ↓   Выбор вещи        Home / End   Начало и конец списка        Tab   Перейти        Enter   Действие")


func _ask() -> void:
	if not _available("confirm_key") or _modal.visible:
		return
	_set_text(_warning, _summary.text + "\n\n" + _consequence.text)
	_modal.show()
	_update_controls()
	_cancel.grab_focus()


func _dismiss() -> void:
	_modal.hide()
	_update_controls()
	_review.grab_focus()


func _request(field: String) -> void:
	if not _available(field) or _modal.visible != (field == "confirm_key"):
		return
	_waiting = true
	_error = ""
	_modal.hide()
	_update_controls()
	_focus_row()
	action_requested.emit(_view[field])


func _leave() -> void:
	if _modal.visible:
		_dismiss()
	elif not _closing:
		_closing = true
		_update_controls()
		close_requested.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventMouseButton and event.double_click and event.button_index == MOUSE_BUTTON_LEFT:
		# Ответ может прийти синхронно и заменить команду под указателем.
		if get_viewport().gui_get_hovered_control() in [_previous, _next, _review, _undo, _confirm, _close]:
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed:
		return
	if event.alt_pressed or event.is_command_or_control_pressed():
		return
	var owner_control := get_viewport().gui_get_focus_owner()
	if owner_control != null and not is_ancestor_of(owner_control):
		return
	var key: Key = event.keycode
	if event.echo and key in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_PAGEUP, KEY_PAGEDOWN, KEY_TAB]:
		get_viewport().set_input_as_handled()
		return
	if key == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_leave()
	elif key == KEY_TAB:
		get_viewport().set_input_as_handled()
		_cycle(owner_control, -1 if event.shift_pressed else 1)
	elif key in [KEY_PAGEUP, KEY_PAGEDOWN] and not _modal.visible:
		get_viewport().set_input_as_handled()
		_request("previous_key" if key == KEY_PAGEUP else "next_key")
	elif key in [KEY_UP, KEY_DOWN, KEY_HOME, KEY_END]:
		if owner_control is RichTextLabel:
			get_viewport().set_input_as_handled()
			var bar: VScrollBar = owner_control.get_v_scroll_bar()
			bar.value = _offset(key, bar.value, bar.max_value, 30)
		elif not _modal.visible and _selected != null and not _waiting and not _closing:
			get_viewport().set_input_as_handled()
			var index := int(_offset(key, _selected.get_index(), _rows.get_child_count() - 1, 1))
			var row := _rows.get_child(index) as Button
			row.grab_focus()
			_list.ensure_control_visible(row)


func _offset(key: Key, current: float, limit: float, step: float) -> float:
	if key == KEY_HOME:
		return 0
	if key == KEY_END:
		return limit
	return clampf(current + (step if key == KEY_DOWN else -step), 0, limit)


func _cycle(current: Control, direction: int) -> void:
	var controls := [_selected, _previous, _next, _detail, _consequence, _undo, _review, _summary, _notice, _close]
	if _modal.visible:
		controls = [_cancel, _confirm, _warning]
	var order: Array[Control] = []
	for control in controls:
		if control == null or (control is Button and control.disabled):
			continue
		if control is RichTextLabel and not control.get_v_scroll_bar().visible:
			continue
		order.append(control)
	if not order.is_empty():
		var target := order[posmod(order.find(current) + direction, order.size())]
		target.grab_focus()
		if target == _selected:
			_list.ensure_control_visible(target)


func _set_text(label: RichTextLabel, text: String) -> void:
	label.text = text
	label.scroll_to_line(0)


func _box(fill: Color, edge: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(width)
	style.set_corner_radius_all(3)
	return style


func _row_style(index: int, selected: bool) -> StyleBoxFlat:
	var fill := Color("132430") if index % 2 == 0 else Color("101e29")
	var style := _box(Color("283d48") if selected else fill, GOLD, 0)
	style.border_width_left = 5 if selected else 0
	return style


func _button(parent: Control, bounds: Rect2, caption: String, warm := false) -> Button:
	var button := Button.new()
	button.position = bounds.position
	button.size = bounds.size
	button.text = caption
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 18)
	button.add_theme_color_override("font_color", IVORY)
	button.add_theme_color_override("font_disabled_color", Color("879ba7"))
	button.add_theme_stylebox_override("normal", _box(Color("843d25") if warm else Color("192c38"), GOLD if warm else Color("597485"), 1))
	button.add_theme_stylebox_override("hover", _box(Color("a6542b") if warm else Color("294656"), GOLD, 1))
	button.add_theme_stylebox_override("pressed", _box(Color("4a3123"), GOLD, 2))
	button.add_theme_stylebox_override("disabled", _box(Color("14212a"), Color("354652"), 1))
	button.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, Color("a4e7ff"), 2))
	parent.add_child(button)
	return button


func _label(parent: Control, bounds: Rect2, caption: String, points: int, tint: Color) -> Label:
	var label := Label.new()
	label.position = bounds.position
	label.size = bounds.size
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", tint)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.max_lines_visible = 1
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.text = caption
	parent.add_child(label)
	return label


func _paragraph(parent: Control, bounds: Rect2, points: int, tint: Color) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.position = bounds.position
	label.size = bounds.size
	label.focus_mode = Control.FOCUS_ALL
	label.add_theme_font_size_override("normal_font_size", points)
	label.add_theme_color_override("default_color", tint)
	label.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, FROST, 1))
	label.bbcode_enabled = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label
