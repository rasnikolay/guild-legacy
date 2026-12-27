extends Control

signal close_requested()
signal tempo_requested(request: Dictionary)
signal depart_requested(key: String)
signal party_requested(request: Dictionary)

const Party := preload("res://r02/map/party.gd")
const Crest := preload("res://r02/insignia/company.gd")

const Card := preload("res://r02/map/card.gd")
const LootSheet := preload("res://r02/map/loot.gd")
const Atlas := preload("res://r02/landscapes/atlas.gd")
const Navigator := preload("res://r02/map/navigator.gd")
const RouteCard := preload("res://r02/map/card.tscn")

@onready var _cards: Array[Card] = [$Page/Route0, $Page/Route1, $Page/Route2]
@onready var _depart: Button = %Depart
@onready var _loot: Button = %Loot
@onready var _sheet: LootSheet = %LootSheet
@onready var _back: Button = $Page/Back
@onready var _details: ScrollContainer = $Page/Details
@onready var _notice: ScrollContainer = $Page/Notice

@onready var _rates: Array[OptionButton] = [$Page/Tempo/New, $Page/Tempo/Cleared]

var _background := Button.new()
var _live := false
var _run_count := 0
var _stale := false
var _reopen := ""
var _goal := {}
var _nav := Navigator.new()
var _party := Party.new()
var _crest := Crest.new()
var _tempo: Dictionary = {}
var _editing := -1
var _routes: Array = []
var _selected := 0
var _active := -1
var _pending := false
var _closing := false
var _message := ""


func _ready() -> void:
	_party.hide()
	add_child(_party)
	_party.requested.connect(party_requested.emit)
	_party.closed.connect(_return_from_party)
	_style(%Company, false)
	%Company.pressed.connect(_open_party)
	%Company.add_child(_crest)
	_crest.position = Vector2(8, 10)
	%Company.hide()
	for i in _rates.size():
		var button := _rates[i]
		_style(button, false)
		for speed in [1, 2, 4]:
			button.add_item("×%d" % speed, speed)
		button.item_selected.connect(_change_tempo.bind(i))
	for i in _cards.size():
		_bind_card(i)
	$Page.add_child(_nav)
	_nav.selected.connect(_navigate)
	_nav.observe.connect(_observe)
	_nav.hide()
	_style(_back, false)
	_style(_depart, true)
	$Page.add_child(_background)
	_background.position = Vector2(1088, 628)
	_background.size = Vector2(152, 58)
	_background.text = "В фон ×2"
	_background.tooltip_text = "Начать поход и вернуться во двор. Наблюдение можно открыть в любой момент."
	_background.pressed.connect(_confirm.bind(true))
	_style(_background, false)
	_background.hide()
	_style(%LootBack, false)
	_style(%ChooseGoal, false)
	_sheet.goal_changed.connect(_mark_goal)
	_style(_loot, false)
	_loot.add_theme_stylebox_override(&"normal", _box(Color("#1b4c4a"), Color("#91d8c8")))
	_loot.add_theme_stylebox_override(&"hover", _box(Color("#26605a"), Color("#c6f7e5")))
	_loot.pressed.connect(_open_loot)
	_sheet.dismissed.connect(_return_to_map)
	_depart.pressed.connect(_confirm)
	_back.pressed.connect(_close)
	_details.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_notice.get_v_scroll_bar().focus_mode = FOCUS_NONE
	visibility_changed.connect(_focus_selection)


func _bind_card(index: int) -> void:
	_cards[index].focus_entered.connect(_inspect.bind(index))
	_cards[index].pressed.connect(_pick.bind(index))
	_cards[index].hide()


func _navigate(index: int) -> void:
	if _pending or _closing or _party.visible or _sheet.visible:
		return
	_select(index)
	_focus_selection()


func _observe(id: String) -> void:
	if _pending or _closing or _party.visible or _sheet.visible:
		return
	_pending = true
	_refresh()
	party_requested.emit({"op":"observe", "run_id":id})


func refresh_live(home: Dictionary) -> void:
	var rows: Array = home.get("runs", [])
	_nav.show_runs(rows)
	if rows.size() < _run_count:
		_stale = true
		%Company.tooltip_text = "Поход завершён. Откройте отряд, чтобы обновить список свободных героев."
	_run_count = rows.size()


func _refresh_before(panel: String) -> bool:
	if not _stale:
		return false
	_reopen = panel
	_pending = true
	_refresh()
	party_requested.emit({"op":"map"})
	return true


func _change_tempo(_index: int, which: int) -> void:
	if _pending or _closing or _sheet.visible or _tempo.is_empty():
		return
	_editing = which
	_pending = true
	_refresh()
	tempo_requested.emit({"op":"set_tempo", "key":_tempo.key,
		"new_speed":_rates[0].get_selected_id(), "cleared_speed":_rates[1].get_selected_id()})


func _restore_rates() -> void:
	$Page/Tempo.visible = not _tempo.is_empty()
	if not _tempo.is_empty():
		_rates[0].select(_rates[0].get_item_index(int(_tempo.new_speed)))
		_rates[1].select(_rates[1].get_item_index(int(_tempo.cleared_speed)))


func selection() -> Vector2i:
	return Navigator.pair(_routes[_selected]) if not _routes.is_empty() else Vector2i(-1, -1)


func discard() -> void:
	_reopen = ""
	_stale = false
	_run_count = 0
	_goal = {}
	_party.discard()
	_sheet.hide()
	$Page.show()
	_editing = -1
	_pending = false
	_closing = false
	_routes = []
	_selected = 0


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	var restore := _editing if not _closing else -1
	var panel := _reopen
	_reopen = ""
	_stale = false
	_run_count = 0
	var keep := restore >= 0 or _party.visible or not panel.is_empty()
	if not keep:
		_goal = {}
	var selected := Vector2i(int(view.get("selected", 0)), int(view.get("selected_difficulty", 0)))
	if keep:
		selected = Navigator.pair(_routes[_selected])
	var scroll := _details.scroll_vertical
	_editing = -1
	_tempo = view.get("tempo", {})
	_restore_rates()
	_sheet.hide()
	_pending = false
	_closing = false
	_active = -1
	_live = view.has("runs")
	refresh_live(view)
	_message = view.get("message", "")
	_routes = view.get("routes", []).duplicate(true)
	var choice := 0
	while _cards.size() < _routes.size():
		var card := RouteCard.instantiate() as Card
		$Page.add_child(card)
		_cards.append(card)
		_bind_card(_cards.size() - 1)
	$Page.move_child(_nav, -1)
	for i in _routes.size():
		var route: Dictionary = _routes[i]
		if Navigator.pair(route) == selected:
			choice = i
		if route.active and not _live:
			_active = i
		var picture := Atlas.preview(int(route.get("scene_id", route.id)))
		_cards[i].configure(route, picture, $Page/Title.get_theme_font(&"font"))
	%Company.visible = view.get("company") is Dictionary
	if %Company.visible:
		_party.configure(view, _active, keep)
		_show_party()
	_select(choice)
	if not panel.is_empty():
		_details.scroll_vertical = scroll
		if panel == "party":
			_open_party()
		elif not _loot.disabled:
			_open_loot()
		else:
			_focus_selection()
	elif _party.visible:
		_details.scroll_vertical = scroll
	elif restore >= 0:
		_details.scroll_vertical = scroll
		_rates[restore].grab_focus()
	else:
		_focus_selection()


func _show_party() -> void:
	var ids := _party.members()
	_crest.present(ids)
	%Company.text = "Выбрать отряд" if ids.is_empty() else "                  Отряд  %d / 3" % ids.size()
	%Company.tooltip_text = "Приём героев, расстановка, наборы и обмен вещами"


func _open_party() -> void:
	if _pending or _closing or _sheet.visible or not %Company.visible:
		return
	if _refresh_before("party"):
		return
	$Page.hide()
	_party.open()


func _return_from_party() -> void:
	$Page.show()
	_show_party()
	_refresh()
	%Company.grab_focus()


func show_error(text: String) -> void:
	_reopen = ""
	if _party.visible:
		_party.show_error(text)
		return
	if not is_node_ready():
		await ready
	_sheet.hide()
	var restore := _editing
	_editing = -1
	_restore_rates()
	var retry := _pending
	_pending = false
	_closing = false
	_refresh()
	_status(text, true)
	if restore >= 0 and is_visible_in_tree():
		_rates[restore].grab_focus()
	elif retry and is_visible_in_tree() and not _depart.disabled:
		_depart.grab_focus()
	else:
		_focus_selection()


func _select(index: int) -> void:
	_selected = index
	_nav.present(_routes, index)
	var start := index - index % 3
	var count := mini(3, _routes.size() - start)
	for i in _cards.size():
		_cards[i].visible = i >= start and i < start + count
		if _cards[i].visible:
			_cards[i].position = Vector2(40 + (3 - count) * 204 + (i - start) * 408, 86)
	var route: Dictionary = _routes[index] if not _routes.is_empty() else {}
	if not _tempo.is_empty() and not route.is_empty():
		var kind := "Пройденное" if route.cleared else "Новое"
		if not _live and route.active and route.get("run") is Dictionary:
			var status := "Пауза · затем" if route.run.paused else "В пути"
			$Page/Tempo/Summary.text = "%s ×%d" % [status, int(route.run.speed)]
		else:
			$Page/Tempo/Summary.text = "%s · старт ×%d" % [kind, int(route.start_speed)]
	%Goal.text = route.get("goal", "")
	if not str(route.get("locked_reason", "")).is_empty():
		%Goal.text = route.locked_reason
	elif route.has("repeat_reason"):
		%Goal.text += "\nПовтор · " + ("доступен" if route.repeat_reason.is_empty() else route.repeat_reason)
	%Reward.text = route.get("reward", "")
	%Danger.text = route.get("danger", "")
	%LootNote.text = route.get("loot_note", "")
	var marked := _goal_index(route)
	if marked >= 0:
		var item: Dictionary = route.loot[marked]
		%LootNote.text = "Защита от авторазбора · %s · %s" % [item.name, item.chance]
	elif route.get("run") is Dictionary and route.run.get("goal_selected", false):
		%LootNote.text = "Цель похода защищена от авторазбора."
	%LootNote.visible = not %LootNote.text.is_empty()
	_details.scroll_vertical = 0
	_refresh()
	_status(_message)


func _status(text: String, error: bool = false) -> void:
	%Message.text = text
	%Message.visible = not text.is_empty()
	%Message.add_theme_color_override(&"font_color", Color("#ffb299") if error else Color("#dee9df"))
	$Page/Notice/Lines.move_child(%Message, 0 if error else 1)
	_notice.scroll_vertical = 0


func _mark_goal(index: int) -> void:
	var route: Dictionary = _routes[_selected]
	_goal = {} if index < 0 else _identity(route, index)
	_select(_selected)


func _identity(route: Dictionary, index: int) -> Dictionary:
	# Ключ живёт только до следующего ответа карты. Не переносим его в цель.
	var item: Dictionary = route.loot[index].duplicate()
	item.erase("goal_key")
	return {"route":Navigator.pair(route), "version":route.get("grant_version", 1),
		"index":index, "item":item}


func _goal_index(route: Dictionary) -> int:
	if _goal.is_empty() or _active >= 0 or _goal.index >= route.get("loot", []).size():
		return -1
	var index: int = _goal.index
	if str(route.loot[index].get("goal_key", "")).is_empty():
		return -1
	return index if _goal == _identity(route, index) else -1


func _open_loot() -> void:
	if not is_visible_in_tree() or _sheet.visible or _loot.disabled:
		return
	if _refresh_before("loot"):
		return
	_sheet.open(_routes[_selected], _goal_index(_routes[_selected]))
	_refresh()


func _return_to_map() -> void:
	_sheet.hide()
	_refresh()
	if is_visible_in_tree():
		_loot.grab_focus()


func _can_depart() -> bool:
	if _party.visible or _sheet.visible or _pending or _closing or _routes.is_empty():
		return false
	var route: Dictionary = _routes[_selected]
	if %Company.visible and _active < 0 and _party.slots.size() == 5 and _party.members().is_empty():
		return false
	return route.unlocked and not route.key.is_empty() and (_active < 0 or _active == _selected)


func _refresh() -> void:
	var order: Array[Button] = []
	var blocked := _pending or _closing or _sheet.visible or _party.visible
	for i in _cards.size():
		var card := _cards[i]
		card.mark(i == _selected)
		card.disabled = blocked
		if i == _selected and card.visible and not card.disabled:
			order.append(card)
	_loot.disabled = blocked or _routes.is_empty() or _routes[_selected].get("loot", []).is_empty()
	_loot.mouse_default_cursor_shape = CURSOR_ARROW if _loot.disabled else CURSOR_POINTING_HAND
	_depart.text = "Продолжить" if _active == _selected else "Отправиться"
	_background.visible = _live and _active < 0
	_depart.position.x = 874 if _background.visible else 976
	_depart.size.x = 202 if _background.visible else 264
	_notice.size.x = 370 if _background.visible else 468
	if _background.visible and not _routes.is_empty():
		_depart.text = "Наблюдать ×%d" % int(_routes[_selected].start_speed)
	_depart.disabled = not _can_depart()
	_background.disabled = _depart.disabled or not _background.visible
	_depart.mouse_default_cursor_shape = CURSOR_ARROW if _depart.disabled else CURSOR_POINTING_HAND
	_back.disabled = _closing or _sheet.visible
	order.append_array(_nav.controls(blocked))
	%Company.disabled = blocked
	if %Company.visible and not blocked:
		order.append(%Company)
	if not _loot.disabled:
		order.append(_loot)
	for button in _rates:
		button.disabled = blocked or _tempo.is_empty()
		if not button.disabled:
			order.append(button)
	if not _depart.disabled:
		order.append(_depart)
	if not _background.disabled:
		order.append(_background)
	if not _back.disabled:
		order.append(_back)
	for i in order.size():
		order[i].focus_next = order[i].get_path_to(order[(i + 1) % order.size()])
		order[i].focus_previous = order[i].get_path_to(order[i - 1])


func _focus_selection() -> void:
	if not is_visible_in_tree() or _closing or _pending or _party.visible:
		return
	if _sheet.visible:
		_sheet.focus_current()
	elif _routes.is_empty():
		_back.grab_focus()
	else:
		_cards[_selected].grab_focus()


func _inspect(index: int) -> void:
	if not _sheet.visible and not _pending and not _closing and index != _selected and index < _routes.size():
		_select(index)


func _pick(index: int) -> void:
	if _sheet.visible or _pending or _closing or index >= _routes.size():
		return
	_inspect(index)
	if not _depart.disabled:
		_depart.grab_focus()
	elif not _loot.disabled:
		_loot.grab_focus()
	else:
		_focus_selection()


func _confirm(background := false) -> void:
	if not is_visible_in_tree() or not _can_depart() or (background and _background.disabled):
		return
	var route: Dictionary = _routes[_selected]
	var index := _goal_index(route)
	var key: String = route.key if index < 0 else route.loot[index].goal_key
	_pending = true
	_refresh()
	if %Company.visible and _active < 0 and _party.slots.size() == 5:
		var command := {"op":"depart", "key":key, "slots":_party.slots.duplicate()}
		if background:
			command.background = true
		party_requested.emit(command)
	else:
		depart_requested.emit(key)


func _close() -> void:
	if _sheet.visible or _closing or not is_visible_in_tree():
		return
	_closing = true
	_refresh()
	close_requested.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey:
		return
	if _party.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_party.leave()
		return
	if _sheet.visible:
		_sheet.handle_key(event)
		return
	var owner_control := get_viewport().gui_get_focus_owner()
	if _nav.handles(event, owner_control):
		return
	if owner_control in _rates and event.keycode != KEY_ESCAPE:
		return
	for button in _rates:
		if button.get_popup().visible:
			return
	match event.keycode:
		KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN:
			get_viewport().set_input_as_handled()
		_:
			return
	if _closing or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		_close()
		return
	if _pending:
		return
	match event.keycode:
		KEY_LEFT, KEY_RIGHT:
			if not _routes.is_empty():
				var step := 1 if event.keycode == KEY_RIGHT else -1
				_navigate(posmod(_selected + step, _routes.size()))
		KEY_UP:
			_focus_selection()
		KEY_DOWN:
			if not _loot.disabled and owner_control in _cards:
				_loot.grab_focus()
			elif not _depart.disabled:
				_depart.grab_focus()
			else:
				_back.grab_focus()
		KEY_ENTER, KEY_KP_ENTER:
			if owner_control == _back:
				_close()
			elif owner_control == %Company:
				_open_party()
			elif owner_control == _loot:
				_open_loot()
			elif owner_control == _background:
				_confirm(true)
			elif owner_control == _depart:
				_confirm()
			elif owner_control in _cards:
				_pick(_cards.find(owner_control))
			else:
				_focus_selection()
		KEY_PAGEUP, KEY_PAGEDOWN:
			var pane := _notice if event.shift_pressed else _details
			pane.scroll_vertical += 72 if event.keycode == KEY_PAGEDOWN else -72


func _style(button: Button, primary: bool) -> void:
	var ink := Color("#281c11") if primary else Color("#f8ecd5")
	for state in [&"font_color", &"font_hover_color", &"font_focus_color", &"font_pressed_color"]:
		button.add_theme_color_override(state, ink)
	var base := Color("#ebc58a") if primary else Color("#1c333d")
	var edge := Color("#ffe4ac") if primary else Color("#718c94")
	button.add_theme_stylebox_override(&"normal", _box(base, edge))
	button.add_theme_stylebox_override(&"hover", _box(base.lightened(0.16), Color("#ffe4ac")))
	button.add_theme_stylebox_override(&"pressed", _box(base.darkened(0.16), edge))
	button.add_theme_stylebox_override(&"disabled", _box(Color("#1b2b34"), Color("#495e67")))
	var ring := _box(Color.TRANSPARENT, Color("#e3ffff"))
	ring.draw_center = false
	ring.set_border_width_all(2)
	ring.set_expand_margin_all(4)
	button.add_theme_stylebox_override(&"focus", ring)


func _box(fill: Color, edge: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1)
	box.corner_radius_top_left = 5
	box.corner_radius_bottom_right = 5
	return box
