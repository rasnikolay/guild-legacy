extends ScrollContainer

signal selected(id: String)
signal dismissed()

const Strip := preload("res://r02/insignia/party_strip.gd")
var _list := VBoxContainer.new()
var _read := {}
var _rows: Array = []
var _focus := ""
var _offset := 0
var _busy := false


func _ready() -> void:
	position = Vector2(760, 316)
	size = Vector2(496, 304)
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	follow_focus = true
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	add_child(_list)
	hide()


func reset() -> void:
	hide()
	_rows = []
	_read.clear()
	_focus = ""
	_offset = 0
	_clear()


func _clear() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()


func mark(id: String) -> void:
	if not id.is_empty():
		_read[id] = true


func update_rows(rows: Array) -> String:
	_rows = rows
	var unread := 0
	for row in rows:
		if not _read.has(row.id):
			unread += 1
	if unread == 1:
		return "Итоги · 1 новый"
	return "Итоги · %d новых" % unread if unread > 0 else "Итоги · %d" % rows.size()


func has_rows() -> bool:
	return not _rows.is_empty()


func toggle() -> void:
	if _busy:
		return
	if visible:
		_dismiss()
	elif _rows.size() == 1:
		_choose(_rows[0].id)
	else:
		open()


func open() -> void:
	_clear()
	if _rows.is_empty():
		hide()
		return
	var preferred: Button
	for row in _rows:
		var b := Button.new()
		_list.add_child(b)
		b.custom_minimum_size = Vector2(0, 68)
		b.clip_text = true
		b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		b.add_theme_font_size_override("font_size", 16)
		for state in ["normal", "pressed", "hover", "disabled"]:
			var box := StyleBoxFlat.new()
			box.bg_color = Color("#18323b") if state == "hover" else Color("#0c1c25f5")
			box.content_margin_left = 176
			box.content_margin_right = 10
			b.add_theme_stylebox_override(state, box)
		var strip := Strip.new()
		b.add_child(strip)
		strip.position = Vector2(6, 16)
		strip.present(row.get("slots", []), [], int(row.get("scene_id", -1)), false, true)
		var outcome := "Победа" if row.won else "Поражение"
		var fresh := "" if _read.has(row.id) else "Новое · "
		b.text = "%s%s №%s\n%s · %d шагов" % [fresh, outcome, row.id, row.title, int(row.steps)]
		b.tooltip_text = b.text
		b.pressed.connect(_choose.bind(row.id))
		if preferred == null or row.id == _focus:
			preferred = b
	show()
	preferred.grab_focus()
	set_deferred("scroll_vertical", _offset)


func _choose(id: String) -> void:
	if _busy:
		return
	_focus = id
	_offset = scroll_vertical
	hide()
	selected.emit(id)


func _dismiss() -> void:
	_offset = scroll_vertical
	hide()
	dismissed.emit()


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and not _busy and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_dismiss()


func set_busy(value: bool) -> void:
	_busy = value
	for b in _list.get_children():
		b.disabled = value
