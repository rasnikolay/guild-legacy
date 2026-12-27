extends Control

signal close_requested()
signal action_requested(action: Dictionary)

const Desk := preload("res://r03/exchange/desk.gd")
const PAGE_SIZE := 6

@onready var _desk: Desk = $Desk
var _members: Array[Button] = []
var _items: Array[Button] = []
var _prev: Button
var _next: Button
var _back: Button
var _confirm: Button
var _counter: Label
var _heroes: Array = []
var _rows: Array = []
var _preview: Dictionary = {}
var _page := 1
var _pages := 1
var _selected := -1
var _row := 0
var _pending := false
var _closing := false
var _order: Array[Button] = []


func _ready() -> void:
	for i in 2:
		var member := _desk.button("", Rect2(50 + i * 210, 165, 198, 68), _choose.bind(i))
		member.draw.connect(_desk.draw_hero.bind(member, i))
		_members.append(member)
	for i in PAGE_SIZE:
		var item := _desk.button("", Rect2(510, 166 + i * 72, 720, 60), _inspect.bind(i))
		item.draw.connect(_desk.draw_item.bind(item, i))
		item.focus_entered.connect(_desk.mark_row.bind(i))
		item.focus_exited.connect(_desk.mark_row.bind(-1))
		_items.append(item)
	_prev = _desk.button("«", Rect2(1014, 105, 46, 40), _turn.bind(-1))
	_prev.tooltip_text = "Предыдущая страница · PgUp"
	_next = _desk.button("»", Rect2(1184, 105, 46, 40), _turn.bind(1))
	_next.tooltip_text = "Следующая страница · PgDn"
	_counter = Label.new()
	_counter.position = Vector2(1068, 105)
	_counter.size = Vector2(108, 40)
	_counter.clip_text = true
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_counter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_counter.add_theme_font_size_override(&"font_size", 18)
	_counter.add_theme_color_override(&"font_color", Desk.Art.PAPER)
	_desk.add_child(_counter)
	_back = _desk.button("Назад · Esc", Rect2(32, 632, 168, 56), _leave)
	_confirm = _desk.button("Подтвердить", Rect2(984, 632, 264, 56), _accept, true)
	visibility_changed.connect(_focus)
	_refresh()


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	var returning := not _preview.is_empty()
	_pending = false
	_closing = false
	_heroes = view.get("heroes", []).duplicate(true)
	_preview = view.get("preview", {}).duplicate(true)
	_pages = maxi(1, int(view.get("pages", 1)))
	_page = clampi(int(view.get("page", 1)), 1, _pages)
	_selected = -1
	for i in mini(_heroes.size(), _members.size()):
		if _heroes[i].selected:
			_selected = i
			break
	_rows.clear()
	if _selected >= 0:
		# Адаптер делит общий список на страницы. Не меняем порядок внутри групп.
		var storage := []
		for item: Dictionary in view.get("rows", []):
			if not item.equipped:
				storage.append(item.duplicate())
			elif item.owner != _heroes[_selected].name:
				_rows.append(item.duplicate())
		_rows.append_array(storage)
	_row = clampi(_row, 0, PAGE_SIZE - 1) if returning else 0
	_row = mini(_row, maxi(0, _rows.size() - 1))
	_refresh()
	var hint := "Выберите получателя и вещь. Перед передачей вы увидите, что изменится."
	if not _preview.is_empty():
		hint = "Проверьте владельцев и подтвердите передачу или отмените её."
	elif _selected < 0:
		hint = "Выберите получателя."
	var message: String = view.get("message", "")
	_desk.message(hint if message.is_empty() else message)
	_focus()


func show_error(text: String) -> void:
	if not is_node_ready():
		await ready
	_pending = false
	_closing = false
	_refresh()
	_desk.message(text if not text.is_empty() else "Передача не выполнена.", true)
	_focus()


func _refresh() -> void:
	var browsing := _preview.is_empty()
	for i in _members.size():
		var member := _members[i]
		member.visible = i < _heroes.size()
		if member.visible:
			_desk.show_hero(member, _heroes[i])
	for i in _items.size():
		_items[i].visible = browsing and i < _rows.size()
		if _items[i].visible:
			_desk.show_item(_items[i], _rows[i])
	_counter.visible = browsing
	_counter.text = "%d / %d" % [_page, _pages]
	_prev.visible = browsing
	_next.visible = browsing
	_confirm.visible = not browsing
	_back.text = "Назад · Esc" if browsing else "Отмена · Esc"
	_desk.display(_heroes, _selected, _rows, _preview)
	_actions()


func _enable(button: Button, allowed: bool) -> void:
	var can_leave: bool = button == _back and _preview.is_empty()
	var active: bool = button.visible and allowed and not _closing and (not _pending or can_leave)
	button.disabled = not active
	button.focus_mode = FOCUS_ALL if active else FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND if active else CURSOR_ARROW
	if active:
		_order.append(button)


func _actions() -> void:
	_order.clear()
	var browsing := _preview.is_empty()
	for i in _items.size():
		_enable(_items[i], browsing and i < _rows.size() and _rows[i].key != "")
	for i in _members.size():
		_enable(_members[i], browsing and i != _selected and i < _heroes.size() and _heroes[i].key != "")
	_enable(_prev, browsing and _page > 1)
	_enable(_next, browsing and _page < _pages)
	_enable(_back, true)
	_enable(_confirm, not browsing and _preview.get("token", "") != "")


func _focus() -> void:
	if not is_visible_in_tree() or _order.is_empty():
		return
	if _row < _items.size() and _items[_row] in _order:
		_items[_row].grab_focus()
		_desk.mark_row(_row)
	else:
		_order[0].grab_focus()


func _send(action: Dictionary) -> void:
	# Ответ может прийти прямо из обработчика сигнала.
	_pending = true
	_actions()
	_desk.message("Ожидаем ответ…")
	action_requested.emit(action)


func _can_press(button: Button) -> bool:
	if not button.is_visible_in_tree() or button.disabled or button not in _order:
		return false
	if not _preview.is_empty():
		return button == _back or button == _confirm
	return button != _confirm


func _choose(i: int) -> void:
	if _can_press(_members[i]):
		var key: String = _heroes[i].key
		_heroes[i].key = ""
		_send({"hero": key})


func _inspect(i: int) -> void:
	if _can_press(_items[i]):
		_row = i
		var key: String = _rows[i].key
		_rows[i].key = ""
		_send({"item": key})


func _turn(step: int) -> void:
	var button := _next if step > 0 else _prev
	if _can_press(button):
		_send({"page": _page + step})


func _accept() -> void:
	if _can_press(_confirm):
		var token: String = _preview.token
		_preview.token = ""
		_send({"confirm": token})


func _leave() -> void:
	if not _can_press(_back):
		return
	if not _preview.is_empty():
		_send({"cancel": true})
	else:
		_closing = true
		_actions()
		close_requested.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed:
		return
	if event.keycode not in [KEY_ESCAPE, KEY_TAB, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE,
			KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_PAGEUP, KEY_PAGEDOWN]:
		return
	get_viewport().set_input_as_handled()
	if event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		var step: int = 1 if event.keycode == KEY_PAGEDOWN else -1
		if event.shift_pressed:
			_desk.notice.scroll_vertical += step * 50
		elif not _preview.is_empty():
			_desk.review.scroll_vertical += step * 310
		elif not event.echo:
			_turn(step)
		return
	if _order.is_empty():
		return
	var focused := get_viewport().gui_get_focus_owner() as Button
	var index := _order.find(focused)
	if _preview.is_empty() and event.keycode == KEY_LEFT and focused in _items:
		for member in _members:
			if member in _order:
				_row = _items.find(focused)
				member.grab_focus()
				return
	if _preview.is_empty() and event.keycode == KEY_RIGHT and focused in _members and _can_press(_items[_row]):
		_items[_row].grab_focus()
		return
	match event.keycode:
		KEY_ESCAPE:
			if not event.echo:
				_leave()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if not event.echo and index >= 0 and _can_press(focused):
				focused.pressed.emit()
		KEY_TAB, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT:
			var reverse: bool = event.keycode in [KEY_LEFT, KEY_UP] or (
				event.keycode == KEY_TAB and event.shift_pressed)
			_order[posmod(index + (-1 if reverse else 1), _order.size())].grab_focus()
