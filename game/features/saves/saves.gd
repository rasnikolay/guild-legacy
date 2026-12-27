extends Control

signal open_requested(id: String)
signal backup_requested(id: String)
signal export_requested(id: String)
signal import_requested()
signal confirm_copy_requested()
signal cancel_preview_requested()
signal close_requested()

enum Mode { BROWSE, CHECKING_BACKUP, PREVIEW, COPYING }

var _slots: Array = []
var _current_id := ""
var _selected := -1
var _mode := Mode.BROWSE
var _return_button: Button

@onready var _rows: VBoxContainer = %Rows
@onready var _back: Button = %Back
@onready var _import: Button = %Import
@onready var _open: Button = %Open
@onready var _backup: Button = %Backup
@onready var _export: Button = %Export
@onready var _cancel: Button = %Cancel
@onready var _confirm: Button = %Confirm
@onready var _error: Label = %Error


func _ready() -> void:
	resized.connect(queue_redraw)
	_back.pressed.connect(_leave)
	_cancel.pressed.connect(_leave)
	_import.pressed.connect(_choose_file)
	_open.pressed.connect(_request_open)
	_backup.pressed.connect(_request_backup)
	_export.pressed.connect(_request_export)
	_confirm.pressed.connect(_confirm_copy)
	_build_list()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101a22"))
	# Знак раскрытой книги в шапке.
	var brass := Color("dfbb7d")
	draw_set_transform(Vector2(110, 80))
	draw_circle(Vector2.ZERO, 36, Color("20313a"))
	draw_arc(Vector2.ZERO, 36, 0, TAU, 96, Color("967950"), 1.5, true)
	draw_arc(Vector2.ZERO, 31, 0, TAU, 96, Color("584f40"), 1.0, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, -25), Vector2(2, -15), Vector2(9, -13), Vector2(2, -11),
		Vector2(0, -4), Vector2(-2, -11), Vector2(-9, -13), Vector2(-2, -15)
	]), brass)
	for side: int in [-1, 1]:
		draw_polyline(PackedVector2Array([
			Vector2(0, 3), Vector2(8 * side, -1), Vector2(17 * side, -2),
			Vector2(17 * side, 12), Vector2(8 * side, 13), Vector2(0, 17)
		]), brass, 1.8, true)
		draw_line(Vector2(5 * side, 19), Vector2(21 * side, 15), brass, 1.3, true)
	draw_line(Vector2(0, 3), Vector2(0, 17), brass, 1.8, true)


func present(slots: Array, current_id: String) -> void:
	_return_button = null
	_slots = slots.duplicate(true)
	_current_id = current_id
	if is_node_ready():
		_build_list()


func _build_list() -> void:
	for row in _rows.get_children():
		_rows.remove_child(row)
		row.queue_free()

	_selected = -1 if _slots.is_empty() else 0
	var group := ButtonGroup.new()
	for index in _slots.size():
		var slot: Dictionary = _slots[index]
		var active: bool = slot.id == _current_id
		if active:
			_selected = index
		var row := Button.new()
		row.toggle_mode = true
		row.button_group = group
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.clip_text = true
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		row.text = "%s%s\n%s" % [
			"Текущая  ·  " if active else "", _line(slot.label), _line(slot.guild)
		]
		if slot.revision > 0:
			row.text += "\n" + _stats(slot)
		row.tooltip_text = row.text
		row.pressed.connect(_select.bind(index))
		_rows.add_child(row)

	%Count.text = str(_slots.size())
	%NoSlots.visible = _slots.is_empty()
	%Scroll.visible = not _slots.is_empty()
	_browse()
	if _selected >= 0:
		_rows.get_child(_selected).button_pressed = true
		_scroll_to_selection.call_deferred()
	_restore_focus()


func _scroll_to_selection() -> void:
	if _selected >= 0 and is_visible_in_tree():
		%Scroll.ensure_control_visible(_rows.get_child(_selected))


func _stats(data: Dictionary) -> String:
	return "Уровень %d     ·     Запись №%d" % [data.level, data.revision]


func _line(value: String) -> String:
	return value.replace("\r", " ").replace("\n", " ").replace("\t", " ")


func _select(index: int) -> void:
	if _mode != Mode.BROWSE:
		return
	_selected = index
	_clear_error()
	_show_details(_slots[index])


func _browse() -> void:
	_mode = Mode.BROWSE
	_clear_error()
	_back.show()
	_import.disabled = false
	_backup.disabled = false
	for row in _rows.get_children():
		row.disabled = false
	%PreviewActions.hide()
	%LocalActions.visible = _selected >= 0
	%Empty.visible = _selected < 0
	%Details.visible = _selected >= 0
	if _selected >= 0:
		_show_details(_slots[_selected])


func _show_details(data: Dictionary) -> void:
	%Details.show()
	%Empty.hide()
	%Guild.text = _line(data.guild)
	%Guild.tooltip_text = data.guild
	%Mark.text = _line(data.label)
	%Mark.tooltip_text = data.label
	var readable: bool = data.revision > 0
	%Stats.visible = readable
	%Stats.text = _stats(data) if readable else ""
	if _mode == Mode.PREVIEW and data.get("is_backup", false):
		%Heading.text = "ПРОСМОТР РЕЗЕРВА"
		%Hint.text = (
			"Предыдущее состояние кампании можно открыть в отдельной копии. "
			+ "Исходная кампания и резерв останутся без изменений."
		)
		return
	if _mode == Mode.PREVIEW:
		%Heading.text = "ПРЕДВАРИТЕЛЬНЫЙ ПРОСМОТР"
		%Hint.text = "Будет создана отдельная кампания. Местные сохранения останутся без изменений."
	else:
		for action: Button in [_open, _export]:
			action.disabled = not readable
			action.focus_mode = FOCUS_ALL if readable else FOCUS_NONE
		_open.text = "Просмотреть" if data.requires_copy else "Открыть"
		%Heading.text = "ТЕКУЩАЯ КАМПАНИЯ" if data.id == _current_id else "ВЫБРАННАЯ КАМПАНИЯ"
		if not readable:
			%Hint.text = "Не удалось прочитать сохранение. Проверьте резерв этой кампании или выберите другую в списке."
			return
		%Hint.text = "Экспорт сохранит эту кампанию в файл .glsave для переноса на другой компьютер."
	if data.requires_copy:
		%Hint.text = "Прежний формат. Продолжить можно в отдельной копии. Исходная запись сохранится."


func _clear_error() -> void:
	_error.hide()
	_error.text = ""
	_import.text = "Импортировать…"


func _choose_file() -> void:
	if _mode != Mode.BROWSE:
		return
	_clear_error()
	_return_button = _import
	import_requested.emit()


func _request_backup() -> void:
	if _mode != Mode.BROWSE or _selected < 0:
		return
	_mode = Mode.CHECKING_BACKUP
	_clear_error()
	_return_button = _backup
	_backup.disabled = true
	backup_requested.emit(_slots[_selected].id)


func _can_use_save() -> bool:
	return _mode == Mode.BROWSE and _selected >= 0 and _slots[_selected].revision > 0


func _request_open() -> void:
	if not _can_use_save():
		return
	_clear_error()
	_return_button = null
	open_requested.emit(_slots[_selected].id)


func _request_export() -> void:
	if not _can_use_save():
		return
	_clear_error()
	_return_button = null
	export_requested.emit(_slots[_selected].id)


func show_preview(data: Dictionary) -> void:
	if _mode == Mode.COPYING:
		return
	_mode = Mode.PREVIEW
	_clear_error()
	_back.hide()
	_import.disabled = true
	for row in _rows.get_children():
		row.disabled = true
	%LocalActions.hide()
	%PreviewActions.show()
	_confirm.disabled = false
	_cancel.disabled = false
	_show_details(data)
	_cancel.grab_focus()


func _confirm_copy() -> void:
	if _mode != Mode.PREVIEW:
		return
	_mode = Mode.COPYING
	_confirm.disabled = true
	_cancel.disabled = true
	%Hint.text = "Создание отдельной копии…"
	confirm_copy_requested.emit()


func show_error(message: String) -> void:
	_browse()
	_error.text = message
	_error.tooltip_text = message
	_error.show()
	if _return_button == _import:
		_import.text = "Выбрать другой файл…"
	_restore_focus()


func _restore_focus() -> void:
	if _return_button != null:
		_return_button.grab_focus()
		_return_button = null
	elif _selected < 0:
		_import.grab_focus()
	else:
		_rows.get_child(_selected).grab_focus()


func _leave() -> void:
	match _mode:
		Mode.PREVIEW:
			_browse()
			_restore_focus()
			cancel_preview_requested.emit()
		Mode.BROWSE:
			close_requested.emit()


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_leave()
