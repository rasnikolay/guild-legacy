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


static func _stamp(row: Dictionary) -> String:
	var cycles := str(row.income.cycles) if row.get("income") is Dictionary else "0"
	return "%s/%s/%s/%s/%s/%s/%s" % [row.get("can_decline", false), row.get("bonus_won"), cycles, "итог" if row.has("won") else "в пути", row.get("stop_reason", ""),
		row.get("away_seconds", "0"), row.get("last_away_units", "0")]


func mark(id: String, data: Dictionary = {}) -> void:
	if id.is_empty():
		return
	var current: Array = data.get("reports", []) + data.get("runs", []) if not data.is_empty() else _rows
	for row in current:
		if row.id == id:
			_read[id] = _stamp(row)
			return


func update_rows(rows: Array, runs: Array = []) -> String:
	_rows = rows.duplicate()
	for run in runs:
		var earned: bool = run.get("income") is Dictionary and run.income.cycles != "0"
		var elapsed := int(run.get("last_away_units", "0")) > 0 or int(run.get("away_seconds", "0")) > 0
		if not run.get("bonus", false) and not earned and not elapsed and str(run.get("stop_reason", "")).is_empty():
			continue
		if not _rows.any(func(row: Dictionary): return row.id == run.id):
			_rows.append(run)
	var unread := 0
	for row in _rows:
		if _read.get(row.id) != _stamp(row):
			unread += 1
	if unread == 1:
		return "Итоги · 1 новый"
	return "Итоги · %d новых" % unread if unread > 0 else "Итоги · %d" % _rows.size()


func multiple() -> bool:
	return _rows.size() > 1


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
		var finished: bool = row.has("won")
		strip.present(row.get("slots", []), [], int(row.get("scene_id", -1)), row.get("paused", false), finished)
		var outcome := "На паузе" if row.get("paused", false) else "В пути"
		if finished:
			outcome = "Победа" if row.won else "Поражение"
		if row.get("can_decline", false):
			outcome = "Добавка"
		var fresh := "" if _read.get(row.id) == _stamp(row) else "Новое · "
		var detail := "%s шагов" % row.get("steps", "0") if finished else "зал %d" % int(row.room)
		if row.get("income") is Dictionary:
			detail = "побед %s" % row.income.wins
		b.text = "%s%s №%s\n%s · %s" % [fresh, outcome, row.id, row.title, detail]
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
