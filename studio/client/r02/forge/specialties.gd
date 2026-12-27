extends ColorRect

signal requested(request: Dictionary)
signal closed()

const Marks := preload("res://r02/insignia/marks.gd")
var _hero := ""
var _sets: Array = []
var _tabs: Array[Button] = []
var _choices: Array[Button] = []
var _detail := RichTextLabel.new()
var _back: Button
var _apply: Button
var _preset := 0
var _choice := 0
var _offer := {}
var _pending := false
var _refresh_error := ""


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	color = Color("#101e26")
	for i in 2:
		_tabs.append(_button(Rect2(40 + i * 608, 36, 592, 62), _pick_set.bind(i)))
	for i in 5:
		_choices.append(_button(Rect2(40, 138 + i * 88, 384, 68), _pick.bind(i)))
	add_child(_detail)
	_detail.position = Vector2(464, 138)
	_detail.size = Vector2(776, 440)
	_detail.add_theme_font_size_override("normal_font_size", 20)
	_detail.focus_mode = FOCUS_ALL
	_back = _button(Rect2(40, 624, 384, 56), leave)
	_apply = _button(Rect2(736, 624, 504, 56), _submit)


func _button(box: Rect2, callback: Callable) -> Button:
	var button := Button.new()
	add_child(button)
	button.position = box.position
	button.size = box.size
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 19)
	button.add_theme_constant_override("icon_max_width", 36)
	button.pressed.connect(callback)
	return button


func present(view: Dictionary, fresh: bool) -> void:
	_hero = view.get("hero_name", "")
	_sets = view.specializations
	_offer = view.skill_offer if view.get("skill_offer") is Dictionary else {}
	_pending = false
	show()
	if fresh:
		_pick_set(0)
	else:
		_render(_refresh_error if not _refresh_error.is_empty() else view.get("message", ""))
	_refresh_error = ""
	_back.grab_focus()


func _pick_set(index: int) -> void:
	_preset = index
	var rows: Array = _sets[index].choices
	_choice = 0
	for i in rows.size():
		if rows[i].selected:
			_choice = i
	_render()


func _pick(index: int) -> void:
	_choice = index
	_render()


func _render(message := "") -> void:
	var reviewing := not _offer.is_empty()
	var order: Array[Control] = []
	for i in _tabs.size():
		var pair: Dictionary = _sets[i]
		var tab := _tabs[i]
		var current := ""
		for mode in pair.choices:
			if mode.selected:
				current = mode.title
		tab.text = "%d · %s · %s%s" % [i + 1, pair.name, current, " · действует" if pair.get("active", false) else ""]
		tab.tooltip_text = tab.text
		tab.icon = Marks.texture("preset")
		tab.modulate = Color("#ffda99") if i == _preset else Color.WHITE
		tab.disabled = reviewing or _pending
		if not tab.disabled:
			order.append(tab)
	var group: Dictionary = _sets[_preset]
	for i in _choices.size():
		var row: Dictionary = group.choices[i]
		var button := _choices[i]
		button.text = ("✓ " if row.selected else "") + row.title
		button.icon = Marks.texture(row.id) if row.id != "normal" else null
		button.disabled = reviewing or _pending
		button.modulate = Color("#ffda99") if i == _choice else Color.WHITE
		if not button.disabled:
			order.append(button)
	var item: Dictionary = group.choices[_choice]
	var lines := PackedStringArray(["Специализация · " + group.name, item.condition,
		"Сейчас · " + item.before, "После выбора · " + item.after])
	if reviewing:
		lines.append("%s · золото %s, металл %s\n%s" % [_offer.title, _offer.gold, _offer.metal, _offer.effect])
	elif not item.reason.is_empty():
		lines.append(item.reason)
	lines.append("Примените набор в снаряжении. С несовместимыми вещами действует обычный режим.")
	if not _hero.is_empty():
		lines.insert(0, "Настройки героя · " + _hero)
	if not message.is_empty():
		lines.insert(0, message)
	_detail.text = "\n\n".join(lines)
	_detail.scroll_to_line(0)
	_back.text = "Отменить   Esc" if reviewing else "К кузнице   Esc"
	_back.disabled = _pending
	_apply.text = "Подтвердить для набора %d" % (_preset + 1) if reviewing else "Проверить выбор"
	_apply.disabled = _pending or (not reviewing and (item.key.is_empty() or item.selected))
	order.append(_detail)
	order.append(_back)
	if not _apply.disabled:
		order.append(_apply)
	for i in order.size():
		var control := order[i]
		control.focus_previous = control.get_path_to(order[i - 1])
		control.focus_next = control.get_path_to(order[(i + 1) % order.size()])
		control.focus_neighbor_left = control.focus_previous
		control.focus_neighbor_top = control.focus_previous
		control.focus_neighbor_right = control.focus_next
		control.focus_neighbor_bottom = control.focus_next


func _submit() -> void:
	if _pending or _apply.disabled:
		return
	if _offer.is_empty():
		_send({"op":"skill_preview", "key":_sets[_preset].choices[_choice].key})
	else:
		_send({"op":"confirm", "key":_offer.key})


func _send(request: Dictionary) -> void:
	_pending = true
	_render()
	requested.emit(request)


func leave() -> void:
	if _pending:
		return
	if not _offer.is_empty():
		_send({"op":"cancel_skill"})
	else:
		hide()
		closed.emit()


func show_error(message: String) -> void:
	var refresh := not _offer.is_empty() and _refresh_error.is_empty()
	_offer = {}
	if refresh:
		_refresh_error = message
		_send({"op":"cancel_skill"})
		return
	_refresh_error = ""
	_pending = false
	_render(message)
	_back.grab_focus()
