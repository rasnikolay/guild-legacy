extends Control

signal requested(command: Dictionary)
signal close_requested()

const Board := preload("res://r02/saves/board.gd")
const GuildUI := preload("res://r02/insignia/interface.gd")
const Navigation := preload("res://studio/navigation.gd")
const Layout := preload("res://r02/saves/layout.gd")

@onready var _board: Board = $Board
@onready var _list: ScrollContainer = $Board/List
@onready var _rows: VBoxContainer = $Board/List/Rows
@onready var _details: RichTextLabel = $Board/Details
@onready var _notice: RichTextLabel = $Board/Notice
@onready var _file: FileDialog = $File

var _settings := Button.new()
var _window: Window
var _aspect: Window.ContentScaleAspect
var _fitting := false
var _heading_label: Label
var _guild_label: Label
var _founder_label: Label
var _question: Label
var _safety: Label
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
	_heading_label = _board.label(_board, "Наследие гильдии", Rect2(), 30, Board.PAPER, true)
	_campaigns = _board.label(_board, "Кампании", Rect2(), 24, Board.PAPER, true)
	_count = _board.label(_board, "", Rect2(), 17, Board.SOFT)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_empty = _board.label(_board, "Кампаний пока нет", Rect2(), 22, Board.SOFT)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title = _board.label(_board, "", Rect2(), 24, Board.PAPER, true)
	_new = _board.action("Новая кампания", _start_form)
	_import = _board.action("Принять файл", _choose_file.bind(false))
	_backup = _board.action("Проверить резерв", _request_row.bind("backup"))
	_export = _board.action("Экспортировать", _choose_file.bind(true))
	_open = _board.action("Открыть кампанию", _request_row.bind("open"), true)
	_confirm = _board.action("Создать отдельную копию", _confirm_copy, true)
	_back = _board.action("", _return)
	_board.add_child(_settings)
	_settings.text = "Настройки"
	GuildUI.button(_settings, "secondary")
	_build_form()
	_back.tooltip_text = "Назад · Esc"
	GuildUI.button(_back, "back")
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
	_list.resized.connect(_scroll_to_selection, CONNECT_DEFERRED)
	_rows.resized.connect(_scroll_to_selection, CONNECT_DEFERRED)
	_details.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_notice.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_refresh()
	if is_visible_in_tree(): _visibility_changed()


func _build_form() -> void:
	_form = Control.new()
	_board.add_child(_form)
	_form.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_form.mouse_filter = MOUSE_FILTER_IGNORE
	_form.add_child(_founding)
	_guild_label = _board.label(_form, "Название гильдии", Rect2(), 18, Board.GOLD)
	_guild = _board.field(_form, _guild_label.text)
	_founder_label = _board.label(_form, "Имя основателя", Rect2(), 18, Board.GOLD)
	_founder = _board.field(_form, _founder_label.text)
	_question = _board.label(_form, "Как тебя звать, когда суп готов?", Rect2(), 18, Board.PALE)
	_safety = _board.label(_form, "Другие кампании сохранятся.", Rect2(), 18, Board.SOFT)
	var ribbon := ColorRect.new()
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
	_create = _board.action("Создать гильдию", _submit_form, true)
	_guild.text_submitted.connect(_founder.grab_focus.unbind(1))
	_founder.text_submitted.connect(_submit_form.unbind(1))


func _preview_names() -> void:
	var founder := _founder.text.strip_edges()
	var guild := _guild.text.strip_edges()
	_crest_name.text = founder if not founder.is_empty() else "Основатель"
	_crest_guild.text = "Гильдия «%s»" % guild if not guild.is_empty() else "Новая гильдия"
	for caption: Label in [_crest_name, _crest_guild]:
		caption.tooltip_text = caption.text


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
	_board.creating = _creating
	_empty.visible = _board.empty and not _creating
	_list.visible = not _board.empty and not _creating
	_campaigns.visible = not _creating
	_count.visible = not _creating
	_new.visible = _browsing()
	_import.visible = _browsing()
	_count.text = "Всего   %d" % _data.size()
	GuildUI.button(_new, "primary" if _board.empty and _browsing() else "secondary")
	_details.clear()
	_details.get_v_scroll_bar().value = 0
	fit_window()
	if _creating:
		_title.text = "Новая кампания"
	elif not _preview.is_empty():
		match source:
			"backup":
				_title.text = "Копия из резерва"
			"preview":
				_title.text = "Копия из файла"
			_:
				_title.text = "Предпросмотр копии"
		_summary(_preview)
		_paragraph(_preview.note, Board.GOLD)
		if source == "preview" or String(_preview.note).is_empty():
			_paragraph("Другие кампании сохранятся.", Board.SOFT)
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
	_title.text = "Текущая кампания" if data.current else "Выбранная кампания"
	if not data.valid:
		_title.text = "Запись недоступна"
	_summary(data)
	if String(data.key).is_empty():
		_paragraph("Эта кампания недоступна. Выберите другую или примите файл.", Board.ALERT)
	elif not data.valid:
		_paragraph("Проверьте резерв. Его можно открыть отдельной копией.", Board.SOFT)


func _summary(data: Dictionary) -> void:
	_heading(data.label)
	var fields := Board.facts(data)
	if data.has("number"):
		_paragraph(data.number, Board.GOLD, "\n\n" if fields.is_empty() else "\n")
	if data.get("valid") == false:
		_paragraph("Основную запись не удалось прочитать. Открытие и экспорт недоступны.", Board.ALERT)
	if fields.is_empty():
		_paragraph(data.detail)
		return
	_gap()
	for key in fields:
		_details.push_font_size(Board.CAPTION_SIZE)
		_paragraph(key, Board.SOFT, "\t")
		_details.pop()
		_paragraph(fields[key], Board.PAPER, "\n")
	_gap()
	var last: bool = _preview.is_empty() and data.valid and not String(data.key).is_empty()
	_paragraph(Board.detail(data, fields), Board.PAPER, "" if last else "\n")


func _gap() -> void:
	_details.push_font_size(3)
	_details.add_text("\n")
	_details.pop()


func _heading(text: String) -> void:
	_details.push_font(_board.serif)
	_details.push_font_size(22)
	_details.add_text(text + "\n")
	_details.pop()
	_details.pop()


func _paragraph(text: String, tint := Board.PAPER, suffix := "\n\n") -> void:
	if not text.is_empty():
		_details.push_color(tint)
		_details.add_text(text + suffix)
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
		if _window == null:
			_window = get_window()
			_aspect = _window.content_scale_aspect
			_window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		fit_window()
		_focus_default()
	else:
		_restore_window()
		if _file.visible:
			_file.hide()
			_file_canceled()


func _restore_window() -> void:
	if not is_instance_valid(_window): return
	var win := _window
	_window = null
	win.content_scale_aspect = _aspect


func _exit_tree() -> void:
	_restore_window()


func fit_window() -> void:
	if _window == null or _fitting or not is_visible_in_tree(): return
	if size.x <= 0 or size.y <= 0: return
	_fitting = true
	var width := clampi(roundi(720.0 * size.x / size.y), 740, 1280)
	var zoom := minf(_window.content_scale_factor, width / 740.0)
	var area := (Vector2(width, 720) / zoom).round()
	_board.scale = Vector2.ONE * minf(size.x / area.x, size.y / area.y)
	Layout.fit(self, area)
	_fitting = false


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
		# В координатах списка масштаб доски не округляет край строки.
		var row := _buttons[_index].get_rect()
		_list.scroll_vertical = clampi(_list.scroll_vertical,
				ceili(row.end.y - _list.size.y), floori(row.position.y))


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
