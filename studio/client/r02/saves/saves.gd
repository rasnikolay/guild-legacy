extends Control

signal requested(command: Dictionary)
signal close_requested()

const Board := preload("res://r02/saves/board.gd")
const GuildUI := preload("res://r02/insignia/interface.gd")
const Navigation := preload("res://studio/navigation.gd")
const MAIN := Rect2(648, 530, 576, 52)

@onready var _board: Board = $Board
@onready var _list: ScrollContainer = $Board/List
@onready var _rows: VBoxContainer = $Board/List/Rows
@onready var _details: RichTextLabel = $Board/Details
@onready var _notice: RichTextLabel = $Board/Notice
@onready var _file: FileDialog = $File

var _settings := Button.new()
var _hint: Label
var _count: Label
var _empty: Label
var _title: Label
var _form: Control
var _campaigns: Label
var _founding := preload("res://r02/insignia/founding.tscn").instantiate() as Control
var _crest_name: Label
var _crest_guild: Label
var _guild: LineEdit
var _founder: LineEdit
var _new: Button
var _import: Button
var _backup: Button
var _export: Button
var _open: Button
var _create: Button
var _confirm: Button
var _back: Button

var _data: Array = []
var _buttons: Array[Button] = []
var _index := -1
var _preview: Dictionary = {}
var requires_selection := false
var _creating := false
var _pending := "initial"
var _export_key := ""


func _ready() -> void:
	_board.serif.font_names = PackedStringArray(["Arial", "Liberation Sans", "DejaVu Sans"])
	GuildUI.label(_board.label(_board, "Наследие гильдии", Rect2(102, 14, 412, 60), 26, Board.PAPER), "title")
	_hint = _board.label(_board, "", Rect2(518, 22, 730, 44), 17, Board.SOFT)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_campaigns = _board.label(_board, "Кампании", Rect2(50, 103, 364, 44), 24, Board.PAPER, true)
	_count = _board.label(_board, "", Rect2(414, 103, 176, 44), 17, Board.SOFT)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_empty = _board.label(_board, "Кампаний пока нет", Rect2(48, 402, 544, 40), 22, Board.SOFT)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title = _board.label(_board, "", Rect2(648, 103, 576, 44), 24, Board.PAPER, true)
	_new = _board.action("Новая кампания", Rect2(48, 530, 264, 52), _start_form)
	_import = _board.action("Принять файл", Rect2(328, 530, 264, 52), _choose_file.bind(false))
	_backup = _board.action("Проверить резерв", Rect2(648, 462, 280, 52), _request_row.bind("backup"))
	_export = _board.action("Экспортировать", Rect2(944, 462, 280, 52), _choose_file.bind(true))
	_open = _board.action("Открыть кампанию", MAIN, _request_row.bind("open"), true)
	_confirm = _board.action("Создать отдельную копию", MAIN, _confirm_copy, true)
	_back = _board.action("", Rect2(40, 638, 48, 44), _return)
	_board.add_child(_settings)
	_settings.text = "Настройки"
	_settings.position = Vector2(1064, 638)
	_settings.size = Vector2(160, 44)
	GuildUI.button(_settings, "secondary")
	_build_form()
	_back.tooltip_text = "Назад · Esc"
	GuildUI.button(_back, "back")
	_back.size = Vector2(48, 44)
	for button: Button in [_open, _confirm, _create]:
		GuildUI.button(button, "primary")
	for button: Button in [_import, _backup, _export]:
		GuildUI.button(button, "secondary")
	_backup.tooltip_text = "Проверить предыдущую запись и открыть её отдельной копией"
	_export.tooltip_text = "Сохранить кампанию в новом файле .glstudio"
	_file.file_selected.connect(_file_selected)
	_file.canceled.connect(_file_canceled)
	visibility_changed.connect(_visibility_changed)
	_list.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_details.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_notice.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_refresh()


func _build_form() -> void:
	_form = Control.new()
	_board.add_child(_form)
	_form.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_form.mouse_filter = MOUSE_FILTER_IGNORE
	_form.add_child(_founding)
	_founding.position = Vector2(48, 112)
	_guild = _board.field(_form, "Название гильдии", 179)
	_founder = _board.field(_form, "Имя основателя", 302)
	_board.label(_form, "Как тебя звать, когда суп готов?", Rect2(648, 400, 576, 32), 18, Board.PALE)
	_board.label(_form, "Другие кампании сохранятся.", Rect2(648, 438, 576, 36), 18, Board.SOFT)
	var ribbon := ColorRect.new()
	ribbon.position = Vector2(56, 508)
	ribbon.size = Vector2(528, 66)
	ribbon.color = Color("#07161ded")
	ribbon.mouse_filter = MOUSE_FILTER_IGNORE
	_form.add_child(ribbon)
	_crest_name = _board.label(ribbon, "", Rect2(14, 2, 500, 34), 23, Board.PALE, true)
	_crest_guild = _board.label(ribbon, "", Rect2(14, 36, 500, 26), 17, Board.SOFT)
	for caption: Label in [_crest_name, _crest_guild]:
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.mouse_filter = MOUSE_FILTER_PASS
	for edit: LineEdit in [_guild, _founder]:
		edit.text_changed.connect(_preview_names.unbind(1))
	_create = _board.action("Создать гильдию", MAIN, _submit_form, true)
	_guild.text_submitted.connect(_founder.grab_focus.unbind(1))
	_founder.text_submitted.connect(_submit_form.unbind(1))
	for control: Control in [_guild, _founder, _create, _back]:
		control.focus_entered.connect(_form_hint.bind(control))


func _preview_names() -> void:
	var founder := _founder.text.strip_edges()
	var guild := _guild.text.strip_edges()
	_crest_name.text = founder if not founder.is_empty() else "Основатель"
	_crest_guild.text = "Гильдия «%s»" % guild if not guild.is_empty() else "Новая гильдия"
	for caption: Label in [_crest_name, _crest_guild]:
		caption.tooltip_text = caption.text


func _form_hint(control: Control) -> void:
	if not _creating:
		return
	var action := "Создать гильдию"
	if control == _guild:
		action = "К имени основателя"
	elif control == _back:
		action = "Отмена"
	_hint.text = "Tab · далее      Enter · %s      Esc · назад" % action


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	var previous := _pending
	_reset_pending()
	var selected := ""
	if _index >= 0 and previous in ["backup", "preview", "cancel_copy", "export"]:
		selected = _data[_index].key
	_creating = false
	requires_selection = view.get("requires_selection") == true
	_preview = view.get("preview", {}).duplicate()
	_data = view.get("rows", []).duplicate(true)
	if requires_selection:
		for row in _data:
			row.current = false
	_rebuild(selected)
	_refresh(previous)
	_message(view.get("message", ""))
	_focus_default()


func _rebuild(selected: String) -> void:
	for button in _buttons:
		_rows.remove_child(button)
		button.queue_free()
	_buttons.clear()
	_index = -1
	var retained := -1
	for i in _data.size():
		var data: Dictionary = _data[i]
		var button := _board.row(_rows, data)
		button.pressed.connect(_select.bind(i))
		button.focus_entered.connect(_select.bind(i))
		_buttons.append(button)
		if _index < 0 or data.current:
			_index = i
		if not selected.is_empty() and data.key == selected:
			retained = i
	if retained >= 0:
		_index = retained
	if _index >= 0:
		_board.surface(_buttons[_index], false, true)


func show_error(text: String) -> void:
	if not is_node_ready():
		await ready
	_reset_pending()
	_controls()
	_message(text, true)
	_focus_default()


func _reset_pending() -> void:
	if _pending == "file":
		_file.hide()
	_export_key = ""
	_pending = ""


func _message(text: String, failure := false) -> void:
	_notice.clear()
	_notice.push_color(Board.ALERT if failure else Board.SOFT)
	_notice.add_text(text)
	_notice.pop()
	_notice.get_v_scroll_bar().value = 0


func _browsing() -> bool:
	return not _creating and _preview.is_empty()


func _controls() -> void:
	var busy := not _pending.is_empty()
	var browsing := _browsing()
	var has_row := browsing and _index >= 0
	var keyed := has_row and not String(_data[_index].key).is_empty()
	var valid := keyed and bool(_data[_index].valid)
	for button in _buttons:
		button.disabled = busy or not browsing
		button.modulate.a = 0.65 if button.disabled else 1.0
	_notice.offset_right = 1040 if browsing else 1248
	_settings.visible = browsing
	_settings.disabled = busy
	_new.disabled = busy or not browsing
	_import.disabled = busy or not browsing
	_open.visible = has_row
	_export.visible = has_row
	_backup.visible = has_row
	_open.disabled = busy or not valid
	_export.disabled = busy or not valid
	_backup.disabled = busy or not keyed
	_back.tooltip_text = "Назад · Esc" if browsing else "Отмена · Esc"
	_back.accessibility_name = _back.tooltip_text
	_back.disabled = busy or (browsing and requires_selection)
	if browsing and requires_selection:
		_back.tooltip_text = "Сначала откройте кампанию"
		_back.accessibility_name = _back.tooltip_text
	_confirm.visible = not _preview.is_empty()
	_confirm.disabled = busy or String(_preview.get("key", "")).is_empty()
	_create.visible = _creating
	_create.disabled = busy
	_form.visible = _creating
	for edit: LineEdit in [_guild, _founder]:
		edit.editable = not busy
	_details.visible = not _creating


func _refresh(source := "") -> void:
	_controls()
	_board.empty = _data.is_empty()
	_board.queue_redraw()
	_empty.visible = _board.empty and not _creating
	_list.visible = not _board.empty and not _creating
	for control: Control in [_campaigns, _count, _new, _import]:
		control.visible = not _creating
	_count.text = "Всего   %d" % _data.size()
	GuildUI.button(_new, "primary" if _board.empty and _browsing() else "secondary")
	_details.clear()
	_details.get_v_scroll_bar().value = 0
	_details.offset_bottom = 512
	_hint.text = "Выберите кампанию      Enter · открыть" if requires_selection and _browsing() else "Стрелки · выбор      Enter · выбрать      Esc · назад"
	if _creating:
		_title.text = "Новая кампания"
		_form_hint(get_viewport().gui_get_focus_owner())
	elif not _preview.is_empty():
		match source:
			"backup":
				_title.text = "Копия из резерва"
			"preview":
				_title.text = "Копия из файла"
			_:
				_title.text = "Предпросмотр копии"
		_heading(_preview.label)
		_paragraph(_preview.detail)
		_paragraph(_preview.note, Board.GOLD)
		_paragraph("Откроется отдельная кампания. Исходная запись и другие кампании сохранятся.", Board.SOFT)
		if String(_preview.key).is_empty():
			_paragraph("Просмотр устарел. Отмените его и выберите источник снова.", Board.ALERT)
	elif _board.empty:
		_title.text = "Первая кампания"
		_heading("Новая кампания")
		_paragraph("Дайте имя основателю и назовите гильдию. Первый поход начнётся только по вашей команде.")
		_heading("Принять файл")
		_paragraph("Для готовой кампании выберите файл .glsave или .glstudio. Сначала вы увидите его описание.")
	else:
		_describe(_data[_index])


func _describe(data: Dictionary) -> void:
	_details.offset_bottom = 450
	_title.text = "Текущая кампания" if data.current else "Выбранная кампания"
	_heading(data.label)
	_paragraph(data.number, Board.GOLD)
	if not data.valid:
		_title.text = "Запись недоступна"
		_paragraph("Основную запись не удалось прочитать. Открытие и экспорт недоступны.", Board.ALERT)
	_paragraph(data.detail)
	if String(data.key).is_empty():
		_paragraph("Эта кампания недоступна. Выберите другую или примите файл.", Board.ALERT)
	elif not data.valid:
		_paragraph("Проверьте резерв. Его можно открыть отдельной копией.", Board.SOFT)


func _heading(text: String) -> void:
	_details.push_font(_board.serif)
	_details.push_font_size(26)
	_details.add_text(text + "\n")
	_details.pop()
	_details.pop()


func _paragraph(text: String, tint := Board.PAPER) -> void:
	if not text.is_empty():
		_details.push_color(tint)
		_details.add_text(text + "\n\n")
		_details.pop()


func _select(index: int) -> void:
	if not _pending.is_empty() or not _browsing() or _index == index:
		return
	_board.surface(_buttons[_index])
	_index = index
	_board.surface(_buttons[_index], false, true)
	_message("")
	_refresh()


func _start_form() -> void:
	if not _pending.is_empty() or not _browsing():
		return
	_creating = true
	_guild.clear()
	_founder.clear()
	_preview_names()
	_message("")
	_refresh()
	_guild.grab_focus()


func _submit_form() -> void:
	if not _creating or not _pending.is_empty():
		return
	var guild := _guild.text.strip_edges()
	var founder := _founder.text.strip_edges()
	if guild.is_empty() or founder.is_empty():
		_message("Укажите название гильдии и имя основателя.", true)
		(_guild if guild.is_empty() else _founder).grab_focus()
		return
	_send({"op": "create", "guild": guild, "founder": founder})


func _request_row(op: String) -> void:
	if not _browsing() or _index < 0 or _backup.disabled:
		return
	if op == "open" and _open.disabled:
		return
	_send({"op": op, "key": _data[_index].key})


func _confirm_copy() -> void:
	if not _preview.is_empty() and not _confirm.disabled:
		_send({"op": "confirm_copy", "key": _preview.key})


func _return() -> void:
	if not _pending.is_empty() or _file.visible:
		return
	if not _preview.is_empty():
		_send({"op": "cancel_copy"})
	elif _creating:
		_creating = false
		_message("")
		_refresh()
		_focus_default()
	elif requires_selection:
		if _notice.get_parsed_text().is_empty():
			_message("Выбор не подтверждён. Нажмите «Открыть кампанию».")
		_focus_default()
	else:
		_pending = "close"
		_controls()
		close_requested.emit()


func _send(command: Dictionary) -> void:
	if not _pending.is_empty():
		return
	_pending = command.op
	_controls()
	_message("Подождите…")
	requested.emit(command)


func _choose_file(saving: bool) -> void:
	if not _pending.is_empty() or not _browsing() or (saving and (_index < 0 or _export.disabled)):
		return
	_export_key = _data[_index].key if saving else ""
	_pending = "file"
	_controls()
	_file.file_mode = FileDialog.FILE_MODE_SAVE_FILE if saving else FileDialog.FILE_MODE_OPEN_FILE
	_file.title = "Экспорт в новый файл" if saving else "Выберите сохранение для просмотра"
	if saving:
		_file.filters = PackedStringArray(["*.glstudio ; Кампания"])
	else:
		_file.filters = PackedStringArray(["*.glsave,*.glstudio ; Кампании"])
	_file.current_file = "guild.glstudio" if saving else ""
	_file.popup_centered_clamped(Vector2i(960, 554))


func _file_selected(path: String) -> void:
	if _pending != "file":
		return
	var key := _export_key
	_export_key = ""
	_pending = ""
	var extension := path.get_extension().to_lower()
	if path.get_file().strip_edges().is_empty():
		show_error("Укажите имя файла.")
	elif not key.is_empty():
		if extension != "glstudio":
			path += ".glstudio"
		# Проверить, что путь свободен, и создать файл без замены может только владелец записи.
		_send({"op": "export", "key": key, "path": path})
	elif extension in ["glsave", "glstudio"]:
		_send({"op": "preview", "path": path})
	else:
		show_error("Выберите сохранение .glsave или .glstudio.")


func _file_canceled() -> void:
	if _pending != "file":
		return
	var source := _import if _export_key.is_empty() else _export
	_pending = ""
	_export_key = ""
	_controls()
	if is_visible_in_tree():
		source.grab_focus()


func _visibility_changed() -> void:
	if is_visible_in_tree():
		_focus_default()
	elif _file.visible:
		_file.hide()
		_file_canceled()


func _focus_default() -> void:
	if not is_visible_in_tree() or not _pending.is_empty():
		return
	if _creating:
		_guild.grab_focus()
	elif not _preview.is_empty():
		_back.grab_focus()
	elif _index >= 0:
		_buttons[_index].grab_focus()
		_scroll_to_selection.call_deferred()
	else:
		_new.grab_focus()


func _scroll_to_selection() -> void:
	if is_visible_in_tree() and _index >= 0 and _buttons[_index].has_focus():
		_list.ensure_control_visible(_buttons[_index])


func _cycle(step: int) -> void:
	var order: Array[Control] = []
	if _browsing() and _index >= 0:
		order.append(_buttons[_index])
	if _creating:
		order.append(_guild)
		order.append(_founder)
	for button: Button in [_open, _backup, _export, _new, _import, _create, _confirm, _back, _settings]:
		if button.visible and not button.disabled:
			order.append(button)
	var index := order.find(get_viewport().gui_get_focus_owner())
	order[posmod(index + step, order.size())].grab_focus()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _file.visible or not (event is InputEventKey and event.pressed):
		return
	if not _pending.is_empty():
		get_viewport().set_input_as_handled()
		return
	var owner := get_viewport().gui_get_focus_owner()
	if event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN] and not (owner is LineEdit and event.keycode in [KEY_LEFT, KEY_RIGHT]):
		var selected: Button = _buttons[_index] if _index >= 0 else null
		Navigation.link([[selected, _backup, _export], [_guild], [_founder], [_new, _import, _open, _create, _confirm], [_back, _settings]])
		if owner != null and owner == selected and event.keycode in [KEY_UP, KEY_DOWN]:
			if event.keycode == KEY_DOWN and _index + 1 == _buttons.size():
				_new.grab_focus()
				get_viewport().set_input_as_handled()
				return
		elif Navigation.move(owner, event.keycode):
			get_viewport().set_input_as_handled()
			return
	match event.keycode:
		KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			if not event.echo:
				_return()
		KEY_TAB:
			get_viewport().set_input_as_handled()
			_cycle(-1 if event.shift_pressed else 1)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if event.echo and (event.keycode != KEY_SPACE or not _creating):
				get_viewport().set_input_as_handled()
			elif _browsing() and _index >= 0 and _buttons[_index].has_focus():
				get_viewport().set_input_as_handled()
				if event.keycode == KEY_SPACE or _open.disabled:
					_cycle(1)
				else:
					_request_row("open")
		KEY_UP, KEY_DOWN, KEY_HOME, KEY_END:
			if _browsing() and _index >= 0 and owner == _buttons[_index]:
				get_viewport().set_input_as_handled()
				var next := _index + (1 if event.keycode == KEY_DOWN else -1)
				if event.keycode == KEY_HOME:
					next = 0
				elif event.keycode == KEY_END:
					next = _buttons.size() - 1
				_buttons[clampi(next, 0, _buttons.size() - 1)].grab_focus()
		KEY_PAGEUP, KEY_PAGEDOWN:
			get_viewport().set_input_as_handled()
			var panel := _notice if event.shift_pressed or _creating else _details
			var bar := panel.get_v_scroll_bar()
			bar.value += (panel.size.y - 28) * (1 if event.keycode == KEY_PAGEDOWN else -1)
