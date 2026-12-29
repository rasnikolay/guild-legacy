extends Control

signal requested(command: Dictionary)

const WARM := Color("fbefd7")
const GOLD := Color("f0c687")
const MOSS := Color("a4ddc9")
const ASH := Color("bed0d0")
const ALERT := Color("ffb69e")

@onready var _header: Control = $Board/Header
@onready var _list: ScrollContainer = $Board/List
@onready var _rows: VBoxContainer = $Board/List/Rows
@onready var _empty: Panel = $Board/Empty
@onready var _review: Panel = $Board/Preview
@onready var _details: RichTextLabel = $Board/Preview/Details
@onready var _notice: RichTextLabel = $Board/Notice
@onready var _file: FileDialog = $File

var _demo: Button
var _import: Button
var _confirm: Button
var _cancel: Button
var _count: Label
var _buttons: Array[Dictionary] = []
var _data: Array = []
var _preview: Dictionary = {}
var _pending := "initial"
var _source := ""
var _source_key := ""
var _serif := SystemFont.new()
var _plain := _button_theme(false)
var _gold := _button_theme(true)
var _fade: Tween


func _ready() -> void:
	_serif.font_names = PackedStringArray(["Georgia", "Cambria", "Times New Roman"])
	$Board/Place.set_environment(0.0, 0.68, 0.0, 0.34)
	$Board/Surface.add_theme_stylebox_override("panel", _plate(Color("0d1b25e6"), Color("84908a")))
	_empty.add_theme_stylebox_override("panel", _plate(Color("10222ac9"), Color("4b686c")))
	_review.add_theme_stylebox_override("panel", _plate(Color("10222af5"), Color("987d55")))
	_count = _label(_header, "", Rect2(1, 0, 500, 27), 15, GOLD)
	_label(_header, "Копии отряда", Rect2(0, 25, 490, 54), 39, WARM, true)
	_demo = _button(_header, "Demo", "Создать учебный отряд", Rect2(530, 13, 308, 54))
	_demo.pressed.connect(_choose.bind("demo"))
	_import = _button(_header, "Import", "Принять файл", Rect2(856, 13, 208, 54))
	_import.tooltip_text = "Просмотреть файл .glsave, .glstudio или .glparty"
	_import.pressed.connect(_choose.bind("preview"))

	_center("Здесь пока нет копий", 215, 30, WARM)
	_center("Создайте учебный отряд или выберите сохранение с другого устройства.", 269, 19, ASH)
	_center("Перед переносом вы сможете проверить данные.", 302, 19, ASH)
	_label(_review, "ПРОСМОТР КОПИИ", Rect2(36, 20, 970, 32), 16, GOLD)
	_label(_review, "Исходная запись и другие копии останутся без изменений.",
		Rect2(36, 256, 992, 34), 19, MOSS)
	_cancel = _button(_review, "Cancel", "Отмена    Esc", Rect2(36, 316, 200, 54))
	_cancel.pressed.connect(_decide.bind(false))
	_confirm = _button(_review, "Confirm", "Создать отдельную копию", Rect2(700, 316, 328, 54), true)
	_confirm.pressed.connect(_decide.bind(true))

	_list.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_details.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_notice.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_file.file_selected.connect(_file_selected)
	_file.canceled.connect(_file_canceled)
	visibility_changed.connect(_visibility_changed)
	_controls()


func _plate(fill: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(7)
	return style


func _button_theme(primary: bool) -> Theme:
	var skin := Theme.new()
	var fill := Color("e6bb7c") if primary else Color("203640")
	var edge := Color("eac58b") if primary else Color("6c8587")
	var ink := Color("1b2326") if primary else WARM
	skin.set_font_size("font_size", "Button", 19)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		skin.set_color(state, "Button", ink)
	skin.set_color("font_disabled_color", "Button", Color("85969b"))
	skin.set_stylebox("normal", "Button", _plate(fill, edge))
	skin.set_stylebox("hover", "Button", _plate(fill.lightened(0.13), GOLD))
	skin.set_stylebox("pressed", "Button", _plate(fill.darkened(0.12), edge))
	skin.set_stylebox("disabled", "Button", _plate(Color("152730"), Color("41575f")))
	var ring := _plate(Color.TRANSPARENT, Color("fff3c9"))
	ring.set_border_width_all(2)
	ring.set_expand_margin_all(4.0)
	skin.set_stylebox("focus", "Button", ring)
	return skin


func _button(parent: Control, id: String, words: String, box: Rect2, primary := false) -> Button:
	var button := Button.new()
	button.name = id
	button.theme = _gold if primary else _plain
	button.text = words
	button.position = box.position
	button.size = box.size
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	parent.add_child(button)
	return button


func _label(parent: Control, words: String, box: Rect2, pt: int, tint: Color, title := false) -> Label:
	var line := Label.new()
	line.text = words
	line.mouse_filter = MOUSE_FILTER_IGNORE
	line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.clip_text = true
	line.max_lines_visible = 1
	line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_theme_font_size_override("font_size", pt)
	line.add_theme_color_override("font_color", tint)
	if title:
		line.add_theme_font_override("font", _serif)
	parent.add_child(line)
	line.position = box.position
	line.size = box.size
	return line


func _center(words: String, y: int, pt: int, tint: Color) -> void:
	var line := _label(_empty, words, Rect2(24, y, 1016, 43), pt, tint, pt > 20)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	_reset_pending()
	_preview = view.get("preview", {}).duplicate()
	_data = view.get("rows", []).duplicate(true)
	var browsing := _preview.is_empty()
	_count.text = "НА ЭТОМ УСТРОЙСТВЕ"
	if not _data.is_empty():
		_count.text += "    ·    ВСЕГО  %d" % _data.size()
	_demo.theme = _gold if _data.is_empty() else _plain
	_list.visible = browsing and not _data.is_empty()
	_empty.visible = browsing and _data.is_empty()
	_review.visible = not browsing
	_rebuild()
	if not browsing:
		_describe()
	_controls()
	_message(view.get("message", ""))
	_focus_default()
	if _fade and _fade.is_valid():
		_fade.kill()
	var page: Control = _list
	if _review.visible:
		page = _review
	elif _empty.visible:
		page = _empty
	page.modulate.a = 0.65
	_fade = create_tween()
	_fade.tween_property(page, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_SINE)


func _rebuild() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_buttons.clear()
	if not _preview.is_empty():
		return
	var normal := _plate(Color("10262ff5"), Color("4b686c"))
	var problem := _plate(Color("30262af5"), Color("966355"))
	for i in _data.size():
		var entry: Dictionary = _data[i]
		var card := Panel.new()
		card.name = "Row%d" % i
		card.custom_minimum_size.y = 94
		card.add_theme_stylebox_override("panel", normal if entry.valid else problem)
		_rows.add_child(card)
		var info: String = entry.detail
		if not entry.valid:
			info = "Запись недоступна" + ("  ·  " + info if not info.is_empty() else "")
		card.tooltip_text = "%s   %s\n%s" % [entry.label, entry.number, info]
		_label(card, entry.label, Rect2(22, 10, 350, 36), 25, WARM, true)
		var number := _label(card, str(entry.number), Rect2(378, 12, 197, 34), 16, GOLD)
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_label(card, info, Rect2(22, 48, 553, 32), 17, ASH if entry.valid else ALERT)
		var actions := {
			"open": _button(card, "Open", "Открыть", Rect2(602, 23, 138, 48), entry.valid),
			"backup": _button(card, "Backup", "Резерв", Rect2(754, 23, 124, 48), not entry.valid),
			"export": _button(card, "Export", "Экспорт", Rect2(892, 23, 126, 48)),
		}
		actions.backup.tooltip_text = "Проверить предыдущую запись перед созданием копии"
		actions["export"].tooltip_text = "Сохранить отряд в новом файле .glparty"
		for op in actions:
			actions[op].pressed.connect(_choose.bind(op, i))
		_buttons.append(actions)


func _describe() -> void:
	_details.clear()
	_details.push_font(_serif)
	_details.push_font_size(30)
	_paragraph(_preview.label, WARM)
	_details.pop()
	_details.pop()
	_paragraph(_preview.detail, ASH)
	_paragraph(_preview.note, GOLD)
	if String(_preview.key).is_empty():
		_paragraph("Просмотр устарел. Отмените его и выберите источник снова.", ALERT)
	_details.get_v_scroll_bar().value = 0


func _paragraph(words: String, tint: Color) -> void:
	if words.is_empty():
		return
	_details.push_color(tint)
	_details.add_text(words + "\n")
	_details.pop()


func _message(words: String, failure := false) -> void:
	if words.is_empty():
		if not _preview.is_empty():
			words = "Проверьте данные отряда перед созданием копии."
		elif _data.is_empty():
			words = "Можно принять файлы .glsave, .glstudio и .glparty."
		else:
			words = "Резерв откроет предыдущую запись для просмотра. Экспорт сохранит копию в новом файле .glparty."
	_notice.add_theme_color_override("default_color", ALERT if failure else ASH)
	_notice.text = words
	_notice.get_v_scroll_bar().value = 0


func _controls() -> void:
	var busy := not _pending.is_empty()
	var blocked := busy or not _preview.is_empty()
	_enable(_demo, not blocked)
	_enable(_import, not blocked)
	_enable(_cancel, not busy and not _preview.is_empty())
	_enable(_confirm, not _cancel.disabled and not String(_preview.get("key", "")).is_empty())
	for i in _buttons.size():
		var row := _buttons[i]
		var available := not blocked and not String(_data[i].key).is_empty()
		_enable(row.backup, available)
		_enable(row.open, available and _data[i].valid)
		_enable(row["export"], available and _data[i].valid)


func _enable(button: Button, active: bool) -> void:
	button.disabled = not active
	button.focus_mode = FOCUS_ALL if active else FOCUS_NONE


func _choose(op: String, index := -1) -> void:
	if not _pending.is_empty() or not _preview.is_empty() or not is_visible_in_tree():
		return
	if index >= 0 and (index >= _buttons.size() or _buttons[index][op].disabled):
		return
	_source = op
	_source_key = _data[index].key if index >= 0 else ""
	match op:
		"preview", "export":
			_choose_file(op == "export")
		"demo":
			_send({"op": "demo"})
		"open", "backup":
			_send({"op": op, "key": _source_key})


func _decide(confirm: bool) -> void:
	if _preview.is_empty() or not is_visible_in_tree():
		return
	if not confirm:
		_send({"op": "cancel_copy"})
	elif not _confirm.disabled:
		_send({"op": "confirm_copy", "key": _preview.key})


func _send(command: Dictionary) -> void:
	if not _pending.is_empty():
		return
	_pending = command.op
	_controls()
	_message("Подождите…")
	requested.emit(command)


func _reset_pending() -> void:
	_pending = ""
	if _file.visible:
		_file.hide()


func show_error(text: String) -> void:
	if not is_node_ready():
		await ready
	_reset_pending()
	_controls()
	_message(text, true)
	_focus_default()


func _choose_file(saving: bool) -> void:
	_pending = "file"
	_controls()
	_file.file_mode = FileDialog.FILE_MODE_SAVE_FILE if saving else FileDialog.FILE_MODE_OPEN_FILE
	_file.title = "Экспорт в новый файл" if saving else "Выберите сохранение для просмотра"
	if saving:
		_file.filters = PackedStringArray(["*.glparty ; Копия отряда"])
	else:
		_file.filters = PackedStringArray(["*.glsave,*.glstudio,*.glparty ; Кампании"])
	_file.current_file = "party.glparty" if saving else ""
	_file.popup_centered_clamped(Vector2i(960, 554))
	_file.get_ok_button().text = "Сохранить" if saving else "Выбрать"
	_file.get_cancel_button().text = "Отмена"


func _file_selected(path: String) -> void:
	if _pending != "file":
		return
	_reset_pending()
	var extension := path.get_extension().to_lower()
	if not path.is_absolute_path() or "://" in path or path.get_file().strip_edges() in ["", ".", ".."]:
		show_error("Укажите полный путь с именем файла.")
	elif _source == "export":
		if extension != "glparty":
			path += ".glparty"
		_send({"op": "export", "key": _source_key, "path": path})
	elif extension in ["glsave", "glstudio", "glparty"]:
		_send({"op": "preview", "path": path})
	else:
		show_error("Выберите файл .glsave, .glstudio или .glparty.")


func _file_canceled() -> void:
	if _pending == "file":
		_reset_pending()
		_controls()
		_focus_default()


func _visibility_changed() -> void:
	if is_visible_in_tree():
		_focus_default()
	elif _pending == "file":
		_file_canceled()


func _focus_default() -> void:
	if not is_visible_in_tree() or not _pending.is_empty():
		return
	if not _preview.is_empty():
		_cancel.grab_focus()
		return
	if _source == "preview":
		_import.grab_focus()
		return
	if not _source_key.is_empty():
		for i in _data.size():
			if _data[i].key == _source_key:
				_focus_row(i, _source)
				return
	if _source != "demo" and not _buttons.is_empty():
		_focus_row(0, "open")
	else:
		_demo.grab_focus()


func _focus_row(index: int, op: String) -> void:
	var target: Button = _buttons[index][op]
	if target.disabled:
		target = _buttons[index].backup
	if target.disabled:
		_demo.grab_focus()
		return
	target.grab_focus()
	_reveal.call_deferred(target)


func _reveal(target: Button) -> void:
	if is_instance_valid(target) and target.has_focus() and _list.is_visible_in_tree():
		_list.ensure_control_visible(target.get_parent() as Control)


func _jump(code: Key) -> void:
	var owner_button := get_viewport().gui_get_focus_owner()
	var index := 0
	var op := "open"
	if owner_button and _rows.is_ancestor_of(owner_button):
		index = owner_button.get_parent().get_index()
		op = _buttons[index].find_key(owner_button)
	match code:
		KEY_HOME:
			index = 0
		KEY_END:
			index = _buttons.size() - 1
		KEY_PAGEUP:
			index -= 4
		KEY_PAGEDOWN:
			index += 4
	_focus_row(clampi(index, 0, _buttons.size() - 1), op)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _file.visible:
		return
	if not _pending.is_empty():
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_decide(false)
		return
	if not (event is InputEventKey and event.pressed):
		return
	if event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]:
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN] and (event.shift_pressed or _review.visible):
		get_viewport().set_input_as_handled()
		var pane := _notice if event.shift_pressed else _details
		var bar := pane.get_v_scroll_bar()
		bar.value += (pane.size.y - 28) * (1 if event.keycode == KEY_PAGEDOWN else -1)
	elif _list.visible and event.keycode in [KEY_HOME, KEY_END, KEY_PAGEUP, KEY_PAGEDOWN]:
		get_viewport().set_input_as_handled()
		_jump(event.keycode)
