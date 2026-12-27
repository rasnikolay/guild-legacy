extends Control

signal close_requested()
signal depart_requested(key: String)

const Card := preload("res://r02/map/card.gd")
const LootSheet := preload("res://r02/map/loot.gd")
const LANDSCAPES := [
	"res://features/dungeon/stone.png",
	"res://r02/landscapes/high.png",
	"res://r02/landscapes/grove.png",
]

@onready var _cards: Array[Card] = [$Page/Route0, $Page/Route1, $Page/Route2]
@onready var _depart: Button = %Depart
@onready var _loot: Button = %Loot
@onready var _sheet: LootSheet = %LootSheet
@onready var _back: Button = $Page/Back
@onready var _details: ScrollContainer = $Page/Details
@onready var _notice: ScrollContainer = $Page/Notice

var _routes: Array = []
var _selected := 0
var _active := -1
var _pending := false
var _closing := false
var _message := ""


func _ready() -> void:
	for i in _cards.size():
		_cards[i].focus_entered.connect(_inspect.bind(i))
		_cards[i].pressed.connect(_pick.bind(i))
		_cards[i].hide()
	_style(_back, false)
	_style(_depart, true)
	_style(%LootBack, false)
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


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	_sheet.hide()
	_pending = false
	_closing = false
	_active = -1
	_message = view.get("message", "")
	_routes = view.get("routes", []).duplicate(true)
	var choice := 0
	for i in _cards.size():
		var card := _cards[i]
		card.visible = i < _routes.size()
		if not card.visible:
			continue
		var route: Dictionary = _routes[i]
		var id := int(route.id)
		if id == int(view.get("selected", 0)):
			choice = i
		if route.active:
			_active = i
		var picture: Texture2D
		if id >= 0 and id < LANDSCAPES.size():
			var path: String = LANDSCAPES[id]
			if ResourceLoader.exists(path):
				picture = load(path) as Texture2D
		card.configure(route, picture, $Page/Title.get_theme_font(&"font"))
	_select(choice)
	_focus_selection()


func show_error(text: String) -> void:
	if not is_node_ready():
		await ready
	_sheet.hide()
	var retry := _pending
	_pending = false
	_closing = false
	_refresh()
	_status(text, true)
	if retry and is_visible_in_tree() and not _depart.disabled:
		_depart.grab_focus()
	else:
		_focus_selection()


func _select(index: int) -> void:
	_selected = index
	var route: Dictionary = _routes[index] if not _routes.is_empty() else {}
	%Goal.text = route.get("goal", "")
	%Reward.text = route.get("reward", "")
	%Danger.text = route.get("danger", "")
	%LootNote.text = route.get("loot_note", "")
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


func _open_loot() -> void:
	if not is_visible_in_tree() or _sheet.visible or _loot.disabled:
		return
	_sheet.open(_routes[_selected])
	_refresh()


func _return_to_map() -> void:
	_sheet.hide()
	_refresh()
	if is_visible_in_tree():
		_loot.grab_focus()


func _can_depart() -> bool:
	if _sheet.visible or _pending or _closing or _routes.is_empty():
		return false
	var route: Dictionary = _routes[_selected]
	return route.unlocked and not route.key.is_empty() and (_active < 0 or _active == _selected)


func _refresh() -> void:
	var order: Array[Button] = []
	var blocked := _pending or _closing or _sheet.visible
	for i in _cards.size():
		var card := _cards[i]
		card.mark(i == _selected)
		card.disabled = blocked
		if i == _selected and card.visible and not card.disabled:
			order.append(card)
	_loot.disabled = blocked or _routes.is_empty() or _routes[_selected].get("loot", []).is_empty()
	_loot.mouse_default_cursor_shape = CURSOR_ARROW if _loot.disabled else CURSOR_POINTING_HAND
	_depart.text = "Продолжить" if _active == _selected else "Отправиться"
	_depart.disabled = not _can_depart()
	_depart.mouse_default_cursor_shape = CURSOR_ARROW if _depart.disabled else CURSOR_POINTING_HAND
	_back.disabled = _closing or _sheet.visible
	if not _loot.disabled:
		order.append(_loot)
	if not _depart.disabled:
		order.append(_depart)
	if not _back.disabled:
		order.append(_back)
	for i in order.size():
		order[i].focus_next = order[i].get_path_to(order[(i + 1) % order.size()])
		order[i].focus_previous = order[i].get_path_to(order[i - 1])


func _focus_selection() -> void:
	if not is_visible_in_tree() or _closing or _pending:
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


func _confirm() -> void:
	if not is_visible_in_tree() or not _can_depart():
		return
	var key: String = _routes[_selected].key
	_pending = true
	_refresh()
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
	if _sheet.visible:
		_sheet.handle_key(event)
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
	var owner_control := get_viewport().gui_get_focus_owner()
	if _pending:
		return
	match event.keycode:
		KEY_LEFT, KEY_RIGHT:
			if not _routes.is_empty():
				var step := 1 if event.keycode == KEY_RIGHT else -1
				_cards[posmod(_selected + step, _routes.size())].grab_focus()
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
			elif owner_control == _loot:
				_open_loot()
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
