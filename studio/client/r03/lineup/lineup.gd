extends Control

signal close_requested()
signal apply_requested(keys: Array)

const Board := preload("res://r03/lineup/board.gd")
const Token := preload("res://r03/lineup/token.gd")
const EMPTY := [null, null, null, null, null]
const ERROR := Color("#ffb298")

@onready var _board: Board = $Board
@onready var _notice: ScrollContainer = $Board/Notice
@onready var _text: Label = $Board/Notice/Text

var _members: Array[Token] = []
var _places: Array[Token] = []
var _home: Button
var _back: Button
var _reset: Button
var _apply: Button
var _keys: Array[String] = []
var _roles: Array[String] = []
var _initial: Array = EMPTY.duplicate()
var _draft: Array = EMPTY.duplicate()
var _limit := 0
var _selected := ""
var _locked := true
var _pending := false
var _closing := false
var _reason := ""
var _error := ""


func _ready() -> void:
	for i in 2:
		var member := Token.new()
		_setup(member, Rect2(52, 164 + i * 100, 320, 86), _choose.bind(i))
		_members.append(member)
	for i in Board.PLACES.size():
		var place := Token.new()
		_setup(place, Board.BOXES[i], _place.bind(i))
		_places.append(place)
	_home = _action("Оставить дома", Rect2(52, 364, 320, 48), _remove)
	_back = _action("Назад", Rect2(32, 632, 160, 56), _close)
	_reset = _action("Сбросить", Rect2(800, 632, 188, 56), _restore)
	_apply = _action("Подтвердить", Rect2(1004, 632, 244, 56), _confirm, true)
	_notice.get_v_scroll_bar().focus_mode = FOCUS_NONE
	visibility_changed.connect(_focus_first)
	_refresh()
	_focus_first()


func present(view: Dictionary) -> void:
	if not is_node_ready():
		await ready
	_closing = false
	_pending = false
	_selected = ""
	_locked = true
	_reason = ""
	_limit = 0
	_keys.clear()
	_roles.clear()
	_initial = EMPTY.duplicate()
	_error = _read(view)
	if not _error.is_empty():
		_keys.clear()
		_roles.clear()
		_limit = 0
	_draft = _initial.duplicate()
	_refresh()
	_focus_first()


func show_error(text: String) -> void:
	if not is_node_ready():
		await ready
	if _closing:
		return
	_pending = false
	_error = text if not text.strip_edges().is_empty() else "Не удалось подтвердить строй."
	_refresh()
	_focus_first()


func _read(view: Dictionary) -> String:
	if view.is_empty():
		return ""
	var available: Variant = view.get("available")
	var slots: Variant = view.get("slots")
	var limit: Variant = view.get("limit")
	var locked: Variant = view.get("locked")
	if not available is Array or available.size() > 2 or not locked is bool:
		return "Не удалось проверить доступность участников."
	if not (limit is int or limit is float) or (limit != 1 and limit != 2):
		return "Неверное ограничение размера отряда."
	if not slots is Array or slots.size() != Board.PLACES.size():
		return "В строю должно быть ровно пять мест."
	_limit = int(limit)
	for entry in available:
		if not entry is Dictionary:
			return "Не удалось прочитать список участников."
		var key: Variant = entry.get("key")
		var role: Variant = entry.get("role")
		if not key is String or key.strip_edges().is_empty() or key != key.strip_edges():
			return "Не удалось определить участника."
		if key in _keys:
			return "Участник указан в списке дважды."
		if not role is String or role.strip_edges().is_empty():
			return "Не указана роль участника."
		_keys.append(key)
		_roles.append(role.strip_edges())
	var problem := _issue(slots, true)
	if not problem.is_empty():
		return problem
	for i in slots.size():
		_initial[i] = slots[i]
	_locked = locked or _keys.is_empty()
	var reason: Variant = view.get("reason")
	if _locked and reason is String:
		_reason = reason.strip_edges()
	return ""


func _issue(slots: Array, allow_empty: bool = false) -> String:
	var seen: Array[String] = []
	for key in slots:
		if key == null:
			continue
		if not key is String or key not in _keys:
			return "В строю есть недоступный участник."
		if key in seen:
			return "Один участник не может занять два места."
		seen.append(key)
	if seen.is_empty() and not allow_empty:
		return "Выберите хотя бы одного участника."
	if seen.size() > _limit:
		return "Превышено допустимое число участников."
	return ""


func _editable() -> bool:
	return not (_locked or _pending or _closing)


func _choose(index: int) -> void:
	if not _editable() or index < 0 or index >= _keys.size():
		return
	_error = ""
	_selected = "" if _selected == _keys[index] else _keys[index]
	_refresh()
	if _selected.is_empty():
		_members[index].grab_focus()
		return
	var current := _draft.find(_selected)
	if current >= 0:
		_places[current].grab_focus()
		return
	var free := _draft.find(null)
	if free >= 0 and not _places[free].disabled:
		_places[free].grab_focus()
		return
	for place in _places:
		if not place.disabled:
			place.grab_focus()
			break


func _place(index: int) -> void:
	if not _editable() or _places[index].disabled:
		return
	if _selected.is_empty():
		if _draft[index] != null:
			_choose(_keys.find(_draft[index]))
		return
	var proposed := _draft.duplicate()
	var source := proposed.find(_selected)
	if source >= 0:
		proposed[source] = proposed[index]
	proposed[index] = _selected
	_error = _issue(proposed)
	if _error.is_empty():
		_draft = proposed
		_selected = ""
	_refresh()
	_places[index].grab_focus()


func _remove() -> void:
	if not _editable() or _selected.is_empty():
		return
	var source := _draft.find(_selected)
	if source < 0:
		return
	var member := _keys.find(_selected)
	_draft[source] = null
	_selected = ""
	_error = ""
	_refresh()
	_members[member].grab_focus()


func _restore() -> void:
	if not _editable():
		return
	_draft = _initial.duplicate()
	_error = ""
	_selected = ""
	_refresh()
	_focus_first()


func _confirm() -> void:
	if not _editable() or not _selected.is_empty() or _draft == _initial or not _issue(_draft).is_empty():
		return
	_pending = true
	_error = ""
	_refresh()
	_focus_first()
	apply_requested.emit(_draft.duplicate())


func _close() -> void:
	if _closing:
		return
	_closing = true
	_refresh()
	close_requested.emit()


func _refresh() -> void:
	var editable := _editable()
	var moving := not _selected.is_empty()
	var source := _draft.find(_selected)
	var count := _draft.size() - _draft.count(null)
	var changed := _draft != _initial
	var original := PackedStringArray()
	for i in _members.size():
		var button := _members[i]
		button.visible = i < _keys.size()
		_enable(button, editable and button.visible)
		if button.visible:
			var slot := _draft.find(_keys[i])
			var title: String = "Дома" if slot < 0 else "В строю  ·  %s" % Board.PLACES[slot]
			var chosen := _keys[i] == _selected
			var action := "Снять выбор" if chosen else "Выбрать участника"
			button.configure(i + 1, _roles[i], "Выбран  ·  " + title if chosen else title,
				chosen, action if editable else "")
	for i in _places.size():
		var before := _keys.find(_initial[i]) if _initial[i] != null else -1
		original.append("—" if before < 0 else "%02d" % (before + 1))
		var who := _keys.find(_draft[i]) if _draft[i] != null else -1
		var can_fill := moving and (source >= 0 or count < _limit)
		var place := _places[i]
		_enable(place, editable and (who >= 0 or can_fill))
		var caption: String = Board.PLACES[i]
		var action := "Выбрать участника"
		if moving:
			if i == source:
				caption += "  ·  Выбран"
				action = "Снять выбор"
			elif who < 0:
				action = "Поставить сюда"
			else:
				action = "Поменять местами" if source >= 0 else "Заменить участника"
		place.configure(who + 1, _roles[who] if who >= 0 else "", caption,
			i == source, action if not place.disabled else "")
	_enable(_home, editable and source >= 0)
	_enable(_reset, editable and (changed or moving))
	_enable(_apply, editable and changed and not moving and _issue(_draft).is_empty())
	_enable(_back, not _closing)
	var state := "Предпросмотр" if changed else "Без изменений"
	if _locked:
		state = "Только просмотр"
	elif _pending:
		state = "Ожидаем ответ…"
	var counter: String = "%d из %d" % [count, _limit] if _limit > 0 else "—"
	_board.update_board(original, counter, state, _keys.is_empty())
	_message(source, count, changed)
	_link_focus()


func _message(source: int, count: int, changed: bool) -> void:
	var line := "Выберите участника в списке или на поле, затем укажите место."
	if not _error.is_empty():
		line = _error
	elif _pending:
		line = "Запрос отправлен. Выход не отменит его."
	elif _locked:
		line = "Строй сейчас нельзя изменить." if not _keys.is_empty() else "Список участников пуст."
		if not _reason.is_empty():
			line = _reason
	elif source >= 0:
		line = "Выберите свободное место, занятое для обмена или «Оставить дома». Esc снимает выбор."
	elif not _selected.is_empty():
		line = "Выберите свободное место или замените участника. При замене прежний останется дома."
		if count == _limit:
			line = "Свободных мест в отряде нет. Выберите участника на поле для замены."
	elif count == 0:
		line = "Выберите хотя бы одного участника и укажите место на поле."
	elif changed:
		line = "Проверьте расстановку и подтвердите строй. При выходе без подтверждения изменения пропадут."
	_text.text = line
	_text.tooltip_text = line
	_text.add_theme_color_override(&"font_color", ERROR if not _error.is_empty() else Board.PAPER)
	_notice.scroll_vertical = 0


func _style(bg: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_border_width_all(1)
	style.border_color = edge
	style.set_corner_radius_all(3)
	return style


func _setup(button: Button, box: Rect2, callback: Callable, primary: bool = false) -> void:
	_board.add_child(button)
	button.position = box.position
	button.size = box.size
	button.pressed.connect(callback)
	var focus := _style(Color.TRANSPARENT, Color("#ffedbd"))
	focus.set_expand_margin_all(4)
	focus.set_border_width_all(2)
	focus.draw_center = false
	button.add_theme_stylebox_override(&"focus", focus)
	button.add_theme_stylebox_override(&"normal", _style(
		Board.GOLD if primary else Color("#192931ed"), Board.PAPER if primary else Color("#69818a")))
	button.add_theme_stylebox_override(&"hover", _style(
		Color("#f9d99d") if primary else Color("#344a55"), Board.GOLD))
	button.add_theme_stylebox_override(&"pressed", _style(
		Color("#c89955") if primary else Board.INK, Board.PAPER))
	button.add_theme_stylebox_override(&"disabled", _style(Color("#0c1a21ce"), Color("#405961")))
	button.add_theme_color_override(&"font_disabled_color", Color("#93a8af"))
	for state in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		button.add_theme_color_override(state, Color("#24190e") if primary else Board.PAPER)


func _action(title: String, box: Rect2, callback: Callable, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = title
	button.accessibility_name = title
	button.add_theme_font_size_override(&"font_size", 20)
	_setup(button, box, callback, primary)
	return button


func _enable(button: Button, enabled: bool) -> void:
	button.disabled = not enabled
	button.focus_mode = FOCUS_ALL if enabled else FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND if enabled else CURSOR_ARROW


func _link_focus() -> void:
	var order: Array[Button] = []
	for button: Button in [_members[0], _members[1], _places[0], _places[1], _places[2],
			_places[3], _places[4], _home, _apply, _reset, _back]:
		if not button.disabled:
			order.append(button)
	for i in order.size():
		var button := order[i]
		button.focus_previous = button.get_path_to(order[i - 1])
		button.focus_next = button.get_path_to(order[(i + 1) % order.size()])


func _focus_first() -> void:
	if not is_visible_in_tree() or _closing:
		return
	if _editable():
		_members[0].grab_focus()
	else:
		_back.grab_focus()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _closing or not event is InputEventKey or not event.pressed:
		return
	match event.keycode:
		KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			if not event.echo:
				if _selected.is_empty():
					_close()
				else:
					_choose(_keys.find(_selected))
		KEY_PAGEUP, KEY_PAGEDOWN:
			get_viewport().set_input_as_handled()
			_notice.scroll_vertical += 48 if event.keycode == KEY_PAGEDOWN else -48
