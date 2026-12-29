extends Control

# Дочерний маршрут двора. Очередь команд и перенос кампании остаются в main.
const UI := preload("../design/ui.gd")
const Sheet := preload("../design/dialog.gd")
const Hall := preload("hall.gd")
const Roster := preload("roster.gd")

signal requested(request: Dictionary)
signal closed

var _area := Control.new()
var _header := Panel.new()
var _back := UI.button("←  Во двор")
var _title := UI.label("Таверна", "page")
var _counts := UI.label("", "control", UI.GOLD)
var _hall := Hall.new()
var _roster := Roster.new()
var _dialog: Sheet
var _home := {}
var _campaign := ""
var _guest := true
var _id := ""
var _pending := ""
var _window: Window
var _canvas: Vector2i


func _init() -> void:
	name = "Tavern"
	hide()
	theme = UI.theme_for()


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_area)
	_area.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_area.add_child(_hall)
	_area.add_child(_roster)
	_area.add_child(_header)
	var frame := UI.box(Color("0d1d26"), UI.BRONZE, 0)
	frame.set_corner_radius_all(0)
	frame.set_border_width(SIDE_BOTTOM, 1)
	_header.add_theme_stylebox_override("panel", frame)
	var line := UI.row(UI.INSET)
	_header.add_child(line)
	line.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	line.offset_left = 26
	line.offset_right = -26
	_back.custom_minimum_size = Vector2(132, 42)
	_back.size_flags_vertical = SIZE_SHRINK_CENTER
	_back.tooltip_text = "Во двор · Esc"
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	line.add_child(_back)
	line.add_child(_title)
	line.add_child(_counts)
	_back.pressed.connect(_leave)
	_hall.door.pressed.connect(_leave)
	_hall.hostess.pressed.connect(_section.bind(true))
	_hall.table.pressed.connect(_section.bind(false))
	_hall.inspect.pressed.connect(_inspect)
	_roster.section_changed.connect(_section)
	_roster.selected.connect(_select)
	_roster.hire.pressed.connect(_review)
	_roster.retry.pressed.connect(_read)
	resized.connect(_fit)
	visibility_changed.connect(_resize_canvas)
	tree_exiting.connect(_restore_canvas)


func _resize_canvas() -> void:
	if not is_visible_in_tree():
		_restore_canvas()
		return
	if get_viewport() != get_window(): return
	if _window == null:
		_window = get_window()
		_canvas = _window.content_scale_size
		_window.size_changed.connect(_resize_canvas)
	var physical := _window.size
	if physical.y <= 0: return
	var target := Vector2i(clampi(roundi(720.0 * physical.x / physical.y), 740, 1280), 720)
	if _window.content_scale_size != target:
		_window.content_scale_size = target


func _restore_canvas() -> void:
	if not is_instance_valid(_window): return
	_window.size_changed.disconnect(_resize_canvas)
	_window.content_scale_size = _canvas
	_window = null


func _fit() -> void:
	if not is_node_ready() or size.y <= 0: return
	var narrow := size.x <= 930 or size.x / size.y < 1.4
	var top := 60 if narrow or size.y < 660 else 72
	var split := 0.0 if narrow else size.x - roundf(maxf(408, size.x * 460 / 1280))
	var floor_y := roundf(size.y * 0.46) if narrow else float(top)
	_header.size = Vector2(size.x, top)
	_title.add_theme_font_size_override("font_size", 25 if narrow else 35)
	_counts.add_theme_font_size_override("font_size", 14 if narrow else 16)
	_hall.margin = 14 if narrow else 26
	_hall.position = Vector2(0, top)
	_hall.size = Vector2(size.x if _hall.looking or narrow else split,
			(floor_y if narrow and not _hall.looking else size.y) - top)
	_roster.visible = not _hall.looking
	_roster.position = Vector2(split, floor_y)
	_roster.size = size - _roster.position
	_roster.fit(narrow)


func reset() -> void:
	if is_instance_valid(_dialog): _dialog.close()
	hide()
	_home = {}
	_campaign = ""
	_pending = ""
	_id = ""
	_guest = true
	_counts.text = ""
	_hall.zoom(0)
	_hall.present(true, false)
	_roster.notice("")


func open(snapshot: Dictionary) -> void:
	if visible or snapshot.get("storage_hold", false) or snapshot.get("away_pending", false): return
	_campaign = snapshot.get("campaign_id", "")
	show()
	_fit()
	_hall.present(true, false)
	_read()


func _read() -> void:
	if not _available(): return
	_pending = "lands"
	_roster.notice("Знакомимся с гостями…")
	_back.grab_focus()
	requested.emit({"op":"lands"})


func _available() -> bool:
	return is_visible_in_tree() and _pending.is_empty() and not is_instance_valid(_dialog)


func _leave() -> void:
	if not _available(): return
	reset()
	closed.emit()


func _problem(text: String) -> void:
	if is_instance_valid(_dialog): _dialog.close()
	_home = {}
	_counts.text = ""
	_id = ""
	_guest = true
	_hall.present(true, false)
	_fit()
	_roster.notice(text, true)
	_roster.retry.grab_focus()


func _valid(home: Dictionary) -> bool:
	if home.get("storage_hold", false) or home.get("away_pending", false): return false
	if not home.get("campaign_id") is String or home.campaign_id.is_empty(): return false
	if not home.get("lands") is Dictionary: return false
	var data: Dictionary = home.lands
	if not data.get("key") is String or data.key.is_empty() or not data.get("revision") is String \
			or data.revision.is_empty() or home.get("revision") != data.revision \
			or not data.get("plots") is Array or not data.get("candidates") is Array \
			or not data.get("recruits") is Array or data.has("error"): return false
	if not home.get("runs", []) is Array or not home.get("heroes", []) is Array: return false
	for run in home.get("runs", []):
		if not run is Dictionary or not run.get("slots") is Array or not run.get("title") is String: return false
	for hero in home.get("heroes", []):
		if not hero is Dictionary or not hero.get("id") is String: return false
	var seen := {}
	for person in data.recruits + data.candidates:
		if not person is Dictionary or not person.get("id") is String or person.id.is_empty() \
				or seen.has(person.id) or not person.get("name") is String or not person.get("reason") is String:
			return false
		seen[person.id] = true
	for person in data.candidates:
		if not person.get("free") is bool or not person.get("on_guard") is bool or not person.get("in_line") is bool:
			return false
	for plot in data.plots:
		if not plot is Dictionary or not plot.get("guard") is String or not plot.get("name") is String: return false
	return true


func receive(answer: Dictionary) -> bool:
	if not visible or answer.get("page", "home") != "home":
		reset()
		return false
	var home: Dictionary = answer.home if answer.get("home") is Dictionary else {}
	if not _campaign.is_empty() and home.has("campaign_id") and home.campaign_id != _campaign:
		reset()
		return false
	if _pending.is_empty(): return true
	var joining := _pending == "land"
	_pending = ""
	if not answer.get("ok", false) or not _valid(home):
		_problem(answer.get("error", "Не удалось обновить список спутников."))
		return true
	_campaign = home.campaign_id
	_home = home
	if joining:
		if not home.lands.candidates.any(func(person): return person.id == _id):
			_problem("Найм не подтверждён. Обновите список спутников.")
			return true
		_guest = false
	else:
		_guest = not home.lands.recruits.is_empty()
	_present()
	_focus_person()
	return true


# true отменяет только поставленный за settle приказ land в очереди main.
func refresh_live(snapshot: Dictionary) -> bool:
	if not visible: return false
	var queued := _pending == "land"
	if snapshot.get("campaign_id") != _campaign:
		reset()
		closed.emit()
		return queued
	if _home.is_empty() or _pending == "lands": return false
	if not _valid(snapshot):
		_pending = ""
		_problem("Сведения о спутниках изменились. Обновите список.")
		return queued
	if snapshot.revision == _home.revision and snapshot.lands.key == _home.lands.key \
			and snapshot.lands.recruits == _home.lands.recruits and snapshot.lands.candidates == _home.lands.candidates:
		return false
	var interrupted := queued or is_instance_valid(_dialog)
	if is_instance_valid(_dialog): _dialog.close()
	var focus := get_viewport().gui_get_focus_owner()
	var on_person := focus != null and _roster.choices.is_ancestor_of(focus)
	_pending = ""
	_home = snapshot
	_present()
	if interrupted:
		_roster.message.text = "Состав обновился. Проверьте выбор перед наймом."
		_roster.message.add_theme_color_override("font_color", UI.GOLD)
		_roster.message.show()
	if interrupted or on_person or (focus == _roster.hire and not _can_hire()):
		_focus_person()
	elif focus == _roster.hire:
		_roster.hire.grab_focus()
	return queued


func _present() -> void:
	var people: Array = _home.lands.recruits if _guest else _home.lands.candidates
	if not people.any(func(person): return person.id == _id):
		_id = "" if people.is_empty() else people[0].id
	var free := 0
	for person in _home.lands.candidates:
		if Roster.available(_home, person): free += 1
	_counts.text = "Спутников  %d     ·     Свободно  %d" % [_home.lands.candidates.size(), free]
	_hall.present(_guest, _hall.looking)
	_roster.present(_home, _guest, _id)


func _focus_person() -> void:
	for choice in _roster.choices.get_children():
		if choice.get_meta("id") == _id:
			choice.grab_focus()
			return
	(_roster.guests if _guest else _roster.members).grab_focus()


func _section(guests: bool) -> void:
	if not _available() or _home.is_empty():
		_hall.present(_guest, _hall.looking)
		return
	_guest = guests
	_hall.present(_guest, false)
	_fit()
	_present()
	_focus_person()


func _select(id: String) -> void:
	if not _available() or _home.is_empty(): return
	_roster.message.hide()
	_id = id
	_roster.select(_home, _guest, id)


func _can_hire() -> bool:
	return _guest and not _home.is_empty() and _home.lands.recruits.any(
			func(person): return person.id == _id and person.reason.is_empty())


func _review() -> void:
	if not _available() or not _can_hire() or _hall.looking: return
	var person: Dictionary = _home.lands.recruits.filter(func(row): return row.id == _id).front()
	_roster.message.hide()
	_dialog = Sheet.new()
	_dialog.closed.connect(func(): _dialog = null)
	_dialog.open(_area, _roster.hire, "Принять в гильдию?")
	var caption := Roster.display_name(_home, person)
	_dialog.body.add_child(UI.paragraph("%s вступит в гильдию бесплатно. Отряд или караул можно выбрать позже." % caption))
	_dialog.actions("Нанять", _join.bind(_dialog))


func _join(source: Sheet) -> void:
	if source != _dialog or not is_instance_valid(source) or not source.visible \
			or not _pending.is_empty() or not _can_hire(): return
	_pending = "land"
	source.close()
	_roster.hire.disabled = true
	_back.grab_focus()
	requested.emit({"op":"land", "key":_home.lands.key, "revision":_home.lands.revision,
			"order":{"action":"join", "id":_id}})


func _inspect() -> void:
	if not _available() or _home.is_empty(): return
	_hall.present(_guest, not _hall.looking)
	_fit()
	_hall.inspect.grab_focus()


func _input(event: InputEvent) -> void:
	if not _available() or not event is InputEventKey or not event.pressed or event.echo: return
	match event.keycode:
		KEY_ESCAPE:
			if _hall.looking: _inspect()
			else: _leave()
		KEY_HOME: _hall.zoom(0)
		KEY_PLUS, KEY_EQUAL, KEY_KP_ADD: _hall.zoom(1)
		KEY_MINUS, KEY_KP_SUBTRACT: _hall.zoom(-1)
		_: return
	get_viewport().set_input_as_handled()
