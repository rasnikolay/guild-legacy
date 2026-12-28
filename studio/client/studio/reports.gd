extends ScrollContainer

signal shift_requested(shift: Dictionary)
signal selected(id: String)
signal dismissed()
signal find_requested(source: Dictionary)
const Series := preload("res://r02/bag/series.gd")
var _actions: Array[Button] = []

const Runs := preload("res://studio/runs.gd")
const Strip := preload("res://r02/insignia/party_strip.gd")
var _list := VBoxContainer.new()
var _read := {}
var _breaks := {}
var _rows: Array = []
var _focus := {}
var _item := ""
var _offset := 0
var _busy := false
var _note_button: Button
var _note
var _note_focus := {}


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
	_note_focus = {}
	_read.clear()
	_breaks.clear()
	_focus = {}
	_item = ""
	_offset = 0
	_clear()


func _clear() -> void:
	if _note != null:
		_note.present("")
		_note = null
		_note_button = null
	_actions.clear()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()


static func _stamp(row: Dictionary) -> String:
	var cycles := str(row.income.cycles) if row.get("income") is Dictionary else "0"
	return "%s/%s/%s/%s/%s/%s/%s/%s" % [row.get("attempt_id", ""), row.get("can_decline", false), row.get("bonus_won"), cycles, "итог" if row.has("won") else "в пути", row.get("stop_reason", ""),
		row.get("away_seconds", "0"), row.get("last_away_units", "0")]


static func before_break(home: Dictionary) -> Dictionary:
	var saved := {}
	for row in home.get("runs", []):
		if row.get("assignment_id", "") != row.id or not row.get("income") is Dictionary or row.get("slots", []).size() != 5:
			continue
		saved[row.id] = {"slots":row.slots.duplicate(), "income":row.income.duplicate(true),
			"campaign":home.get("campaign_id"), "pending":home.get("away_pending"),
			"attempt":row.get("attempt_id"), "away":row.get("away"), "paused":row.get("paused")}
	return saved


static func _increase(before: Dictionary, after: Dictionary, field: String) -> int:
	var old: Variant = before.get(field)
	var now: Variant = after.get(field)
	if not old is String or not now is String or not old.is_valid_int() or not now.is_valid_int():
		return -1
	if str(int(old)) != old or str(int(now)) != now or int(old) < 0 or int(now) < int(old):
		return -1
	return int(now) - int(old)


func finish_break(saved: Dictionary, home: Dictionary) -> void:
	_breaks.clear()
	for row in home.get("reports", []) + home.get("runs", []):
		if not saved.has(row.id) or row.get("assignment_id") != row.id or row.get("slots") != saved[row.id].slots or not row.get("income") is Dictionary:
			continue
		var start: Dictionary = saved[row.id]
		if start.campaign != home.get("campaign_id"):
			continue
		var old: Dictionary = start.income
		var current: Dictionary = row.income
		var cycles := _increase(old, current, "cycles")
		var wins := _increase(old, current, "wins")
		var gold := _increase(old, current, "gold")
		var metal := _increase(old, current, "metal")
		if cycles < 0 or wins < 0 or wins > cycles or gold < 0 or metal < 0:
			continue
		var parts := PackedStringArray(["За перерыв · циклов +%d" % cycles,
			"побед +%d" % wins, "золото +%d" % gold, "металл +%d" % metal])
		var entry := {"text":" · ".join(parts), "slots":row.slots.duplicate(), "cycles":current.cycles}
		if start.campaign != null:
			if (not start.campaign is String or start.campaign.is_empty() or start.pending != true
					or home.get("away_pending") != false or home.get("storage_hold", false)
					or start.away != true or start.paused != false
					or not start.attempt is String or start.attempt.is_empty()
					or not row.get("attempt_id") is String or row.attempt_id.is_empty()
					or _increase(old, current, "losses") != cycles - wins
					or _increase({"last_away_units":"0"}, row, "last_away_units") <= 0):
				continue
			entry.campaign = start.campaign
			entry.last_away_units = row.last_away_units
			entry.away_seconds = row.get("away_seconds")
			entry.attempt_id = row.attempt_id
			entry.end = {"cycles":current.cycles, "wins":current.wins, "losses":current.losses,
				"gold":current.gold, "metal":current.metal}
			var auto := _increase(old,current,"auto_metal")
			if auto > 0 and auto <= metal:
				entry.end.auto_metal = current.auto_metal
				entry.text += " · из них от авторазбора %d" % auto
		if cycles == 0:
			if not entry.has("campaign") or row.has("won") or row.attempt_id != start.attempt or gold != 0 or metal != 0:
				continue
			entry.text = "За перерыв · поход продвинулся, завершённых циклов нет"
		_breaks[row.id] = entry


# До mark читаем зафиксированную разность. Последующие циклы в игре
# меняют общие суммы, но не границу уже законченного расчёта.
func break_text(id: String, home: Dictionary, view: Dictionary) -> String:
	var entry: Dictionary = _breaks.get(id, {})
	if (not entry.has("campaign") or entry.campaign != home.get("campaign_id")
			or home.get("away_pending") != false or home.get("storage_hold", false)
			or id.is_empty() or view.get("id") != id or view.get("assignment_id") != id
			or view.get("run_id", id) != id or view.get("slots") != entry.slots
			or not view.get("income") is Dictionary):
		return ""
	for field in ["last_away_units", "away_seconds"]:
		if not entry[field] is String or view.get(field) != entry[field]:
			return ""
	var matches := 0
	for row in home.get("reports", []) + home.get("runs", []):
		if row.get("id") != id:
			continue
		matches += 1
		for field in ["assignment_id", "attempt_id", "slots", "last_away_units", "away_seconds", "won"]:
			if row.get(field) != view.get(field):
				return ""
		if row.get("income") != view.income:
			return ""
	if matches != 1 or not view.get("attempt_id") is String or view.attempt_id.is_empty():
		return ""
	var later := _increase(entry.end, view.income, "cycles")
	if later == 0 and entry.attempt_id != view.attempt_id:
		return ""
	for field in entry.end:
		var change := _increase(entry.end, view.income, field)
		if change < 0 or (later == 0 and change != 0):
			return ""
	return entry.text


func mark(id: String, data: Dictionary = {}) -> void:
	if id.is_empty():
		return
	var current: Array = data.get("reports", []) + data.get("runs", []) if not data.is_empty() else _rows
	for row in current:
		if row.id == id:
			_read[id] = _stamp(row)
			_breaks.erase(id)
			return


func update_rows(rows: Array, runs: Array = []) -> String:
	var previous := _rows
	_rows = rows.duplicate()
	for run in runs:
		var earned: bool = run.get("income") is Dictionary and run.income.cycles != "0"
		var elapsed := int(run.get("last_away_units", "0")) > 0 or int(run.get("away_seconds", "0")) > 0
		if not run.get("bonus", false) and not earned and not elapsed and str(run.get("stop_reason", "")).is_empty():
			continue
		if not _rows.any(func(row: Dictionary): return row.id == run.id):
			_rows.append(run)
	var unread := 0
	var retained := {}
	for row in _rows:
		if _breaks.has(row.id) and row.get("assignment_id") == row.id and row.get("slots") == _breaks[row.id].slots:
			if row.get("income") is Dictionary and _increase(_breaks[row.id], row.income, "cycles") >= 0:
				retained[row.id] = _breaks[row.id]
		if _read.get(row.id) != _stamp(row):
			unread += 1
	_breaks = retained
	if previous != _rows:
		if not _focus.is_empty() and (not _focus.attempt is String or _focus.attempt.is_empty()):
			# В старой строке один номер группы не доказывает ту же попытку.
			_focus.stale = true
		if visible:
			_offset = scroll_vertical
			open()
	if not _breaks.is_empty():
		return "За перерыв · %d" % _breaks.size()
	if unread == 1:
		return "Итоги · 1 новый"
	return "Итоги · %d новых" % unread if unread > 0 else "Итоги · %d" % _rows.size()


func should_reopen() -> bool:
	# Пока читали сводку, единственной строкой могла стать другая попытка.
	return _rows.size() > 1 or (_rows.size() == 1 and not _focus.is_empty()
			and _focus != _identity(_rows[0]))


func has_rows() -> bool:
	return not _rows.is_empty()


func toggle() -> void:
	if _busy:
		return
	if visible:
		_dismiss()
	elif _rows.size() == 1 and _breaks.is_empty() and not should_reopen():
		_choose(_identity(_rows[0]))
	else:
		open()


static func _identity(row: Dictionary) -> Dictionary:
	return {"id":row.id, "assignment":row.get("assignment_id"), "attempt":row.get("attempt_id"),
		"slots":row.get("slots", []).duplicate()}


static func shift_in(rows: Array) -> Dictionary:
	var source := {}
	for row in rows:
		if row.get("shift") is Dictionary:
			if not source.is_empty():
				return {}
			source = row
	if source.is_empty():
		return {}
	var shift: Dictionary = source.shift
	if not shift.get("compare") is Array or shift.compare.size() != 2:
		return {}
	for field in ["campaign_id","revision","text"]:
		if not shift.get(field) is String or shift[field].strip_edges().is_empty():
			return {}
	for link in shift.compare:
		if not link is Dictionary or link.get("tasks") != true:
			return {}
		for field in ["run_id","attempt_id","label","color"]:
			if not link.get(field) is String or link[field].strip_edges().is_empty():
				return {}
		for field in ["route_id","difficulty","grant_version","index"]:
			var n: Variant = link.get(field)
			if not (n is int or n is float) or n < 0 or int(n) != n:
				return {}
		var matches := 0
		for row in rows:
			if (row.get("id") == link.run_id and row.get("attempt_id") == link.attempt_id
					and row.get("assignment_id") == link.run_id and row.get("won") is bool
					and row.get("slots") is Array and row.slots.size() == 5):
				matches += 1
		if matches != 1:
			return {}
	var a: Dictionary = shift.compare[0]
	var b: Dictionary = shift.compare[1]
	if (source.get("id") != a.run_id or source.get("attempt_id") != a.attempt_id
			or a.run_id == b.run_id or a.attempt_id == b.attempt_id or a.route_id == b.route_id):
		return {}
	return shift


static func same_shift(home: Dictionary, shift: Dictionary) -> bool:
	return (not shift.is_empty() and home.get("campaign_id") == shift.get("campaign_id")
		and home.get("revision") == shift.get("revision") and shift_in(home.get("reports",[])) == shift)


# При завершении соседнего зала ревизия меняется даже без новых итогов.
static func refreshed_shift(before: Dictionary, home: Dictionary, shift: Dictionary) -> Dictionary:
	if (not same_shift(before,shift) or home.get("storage_hold",false) or home.get("away_pending",false)
			or not before.get("hero_id") is String or before.hero_id != home.get("hero_id")):
		return {}
	var fresh := shift.duplicate()
	fresh.revision = home.get("revision")
	if not same_shift(home,fresh):
		return {}
	var old_goal: Dictionary = before.focus if before.get("focus") is Dictionary else {}
	var goal: Dictionary = home.focus if home.get("focus") is Dictionary else {}
	if old_goal.get("id") != goal.get("id") or old_goal.get("cost") != goal.get("cost"):
		return {}
	for link in fresh.compare:
		var old: Array = before.reports.filter(func(row): return row.id == link.run_id)
		var rows: Array = home.reports.filter(func(row): return row.id == link.run_id)
		if old.size() != 1 or rows.size() != 1 or _identity(old[0]) != _identity(rows[0]) or old[0].won != rows[0].won:
			return {}
	return fresh


func _remember(identity: Dictionary, item := "") -> void:
	_note_focus = {}
	_focus = identity
	_item = item


func _remember_shift(identity: Dictionary, shift: Dictionary) -> void:
	_remember(identity)
	_note_focus = shift


func _compare(button: Button, identity: Dictionary, shift: Dictionary) -> void:
	if _busy or button != _note_button or not button.is_visible_in_tree() or shift_in(_rows) != shift:
		return
	_remember_shift(identity,shift)
	_offset = scroll_vertical
	shift_requested.emit(shift.duplicate(true))


func _append_note(identity: Dictionary, shift: Dictionary) -> Button:
	var button := Button.new()
	_list.add_child(button)
	button.custom_minimum_size = Vector2(464,84)
	button.text = "→  "
	button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	button.add_theme_font_size_override("font_size",26)
	button.accessibility_name = "Сравнить задачи"
	button.accessibility_description = shift.text
	button.tooltip_text = "Сравнить задачи · выбор цели отдельно"
	var note := preload("res://r02/insignia/report_note.gd").new()
	button.add_child(note)
	note.position = Vector2(4,2)
	note.size = Vector2(398,80)
	if not note.present(shift.text):
		button.free()
		return null
	_note = note
	_note_button = button
	button.disabled = _busy
	_actions.append(button)
	button.focus_entered.connect(_remember_shift.bind(identity,shift))
	button.pressed.connect(_compare.bind(button,identity,shift))
	return button


func open() -> void:
	var owner := get_viewport().gui_get_focus_owner()
	var restore := not visible or owner == null or is_ancestor_of(owner)
	_clear()
	if _rows.is_empty() and _focus.is_empty():
		hide()
		return
	var preferred: Control
	var first: Button
	var previous: Button
	var shift := shift_in(_rows).duplicate(true)
	for row in _rows:
		var identity := _identity(row)
		var b := Button.new()
		if first == null:
			first = b
		b.focus_entered.connect(_remember.bind(identity, ""))
		if identity == _focus and _item.is_empty():
			preferred = b
		var container: Container = _list
		if _breaks.has(row.id):
			var block := VBoxContainer.new()
			_list.add_child(block)
			container = block
			var label := Label.new()
			block.add_child(label)
			label.text = _breaks[row.id].text
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.add_theme_font_size_override("font_size", 16)
			label.add_theme_color_override("font_color", Color("#ffda99"))
		var source := Series.report(row)
		_actions.append(b)
		if source.is_empty():
			container.add_child(b)
		else:
			var line := HBoxContainer.new()
			container.add_child(line)
			line.add_child(b)
			b.size_flags_horizontal = SIZE_EXPAND_FILL
			var find := Button.new()
			line.add_child(find)
			_actions.append(find)
			find.custom_minimum_size.x = 110
			find.clip_text = true
			find.text = "В сумку\n№" + source.item
			find.tooltip_text = "Серия №%s · к находке №%s" % [source.assignment_id, source.item]
			find.focus_entered.connect(_remember.bind(identity, source.item))
			find.pressed.connect(_find.bind(find, identity, source))
			if identity == _focus and _item == source.item:
				preferred = find
			b.focus_neighbor_right = b.get_path_to(find)
			find.focus_neighbor_left = find.get_path_to(b)
		if previous != null:
			previous.focus_neighbor_bottom = previous.get_path_to(b)
			b.focus_neighbor_top = b.get_path_to(previous)
		previous = b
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
		if identity.attempt is String and not identity.attempt.is_empty():
			b.tooltip_text += "\nПопытка №" + identity.attempt
		var window := preload("res://r02/receipt/episodes.gd").rear(row)
		var rooms := preload("res://r02/receipt/episodes.gd").rooms(row)
		if not window.is_empty() or not rooms.is_empty():
			var hint := "Тыл №%s" % window.hero_id if not window.is_empty() else "Разбор зала %d" % rooms[0].battle.room
			b.text = "%s%s\n%s · №%s" % [fresh, outcome, hint, row.id]
			b.tooltip_text += "\n" + (preload("res://r02/receipt/episodes.gd").caption(window) if not window.is_empty() else hint)
		var series := Runs.series_goal(row)
		if not series.is_empty():
			b.tooltip_text += "\n" + series
			if row.get("repeat") == true:
				b.tooltip_text += " · повтор включён"
			if row.get("stop_reason") == "На момент остановки условие по средствам было выполнено.":
				b.tooltip_text += "\n" + row.stop_reason
				if source.is_empty():
					b.text = b.text.get_slice("\n",0) + "\nПри остановке хватало"
			elif source.is_empty() and rooms.is_empty() and window.is_empty():
				b.text = b.text.get_slice("\n",0) + "\n" + Runs.series_goal(row,true)
			b.accessibility_description = b.tooltip_text
		b.pressed.connect(_choose.bind(identity, b))
		if not shift.is_empty() and row.get("shift") == shift:
			var action := _append_note(identity,shift)
			if action != null:
				b.focus_neighbor_bottom = b.get_path_to(action)
				action.focus_neighbor_top = action.get_path_to(b)
				previous = action
				if identity == _focus and _note_focus == shift:
					preferred = action
	if _focus.is_empty():
		preferred = first
	if preferred == null:
		var notice := Label.new()
		_list.add_child(notice)
		_list.move_child(notice, 0)
		notice.focus_mode = FOCUS_ALL
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		notice.text = "Итог группы №%s изменился или выбыл из списка. " % _focus.id
		if not _item.is_empty():
			notice.text = "Ссылка на находку №%s изменилась. " % _item
		if first != null:
			notice.text += "Выберите строку заново ↓ · Esc во двор"
			notice.focus_neighbor_bottom = notice.get_path_to(first)
			notice.focus_next = notice.get_path_to(first)
		else:
			notice.text += "Esc во двор"
		preferred = notice
		_offset = 0
	show()
	if restore:
		preferred.grab_focus()
		_restore_scroll.call_deferred(preferred)


func _restore_scroll(control: Control) -> void:
	if is_instance_valid(control) and control.is_visible_in_tree() and control.has_focus():
		scroll_vertical = _offset
		ensure_control_visible(control)


func _find(button: Button, identity: Dictionary, source: Dictionary) -> void:
	if _busy or not button.is_visible_in_tree() or button not in _actions:
		return
	_remember(identity)
	_offset = scroll_vertical
	hide()
	find_requested.emit(source.duplicate(true))


func _choose(identity: Dictionary, button: Button = null) -> void:
	if _busy or (button != null and (not button.is_visible_in_tree() or button not in _actions)):
		return
	_remember(identity)
	_offset = scroll_vertical
	hide()
	selected.emit(identity.id)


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
	for b in _actions:
		b.disabled = value
