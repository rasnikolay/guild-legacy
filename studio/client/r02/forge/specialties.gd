extends ColorRect

signal requested(request: Dictionary)
signal closed()
signal trial_requested(trial: Dictionary)
signal alloy_requested(item_id: String)
signal sharpen_requested(item_id: String)
signal search_requested(preset: int, id: String, slot: int)

const GuildUI := preload("res://r02/insignia/interface.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const Nav := preload("res://studio/navigation.gd")
const Marks := preload("res://r02/insignia/marks.gd")
var _hero := ""
var _switch: Button
var _view := {}
var _pairs := false
var _progress := false
var _return_text := ""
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
var _stale := false
var _linked := {}
var trial_home := {}
var _checks: Array[Button] = []
var _prices := []
var _ids := PackedStringArray()


func _ready() -> void:
	GuildUI.apply(self)
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	color = Color("#101e26")
	for i in 2:
		_tabs.append(_button(Rect2(108 + i * 574, 36, 558, 62), _pick_set.bind(i)))
	for i in 5:
		_choices.append(_button(Rect2(40, 138 + i * 88, 384, 68), _pick.bind(i)))
	for i in 2:
		var y := 402 + i * 88
		_checks.append(_button(Rect2(40, y, 384, 68), _check_part.bind(i)))
		var price := preload("res://r02/insignia/pair_step.gd").new()
		add_child(price)
		price.position = Vector2(464, y)
		price.size = Vector2(776, 68)
		_prices.append(price)
	_clear_steps()
	visibility_changed.connect(_clear_hidden)
	add_child(_detail)
	_detail.position = Vector2(464, 138)
	_detail.size = Vector2(776, 440)
	_detail.add_theme_font_size_override("normal_font_size", 20)
	_detail.focus_mode = FOCUS_ALL
	_back = _button(Rect2(40, 44, 48, 44), leave)
	_switch = _button(Rect2(440, 624, 280, 56), _toggle)
	_apply = _button(Rect2(736, 624, 504, 56), _submit, true)


func _button(box: Rect2, callback: Callable, primary := false) -> Button:
	var button := Button.new()
	add_child(button)
	button.position = box.position
	button.size = box.size
	button.clip_text = true
	GuildUI.button(button, "primary" if primary else "secondary")
	button.add_theme_constant_override("icon_max_width", 36)
	button.pressed.connect(callback)
	return button


static func available(view: Dictionary) -> bool:
	return view.get("pairs_enabled", false) and view.get("pairs") is Array and view.pairs.size() == 2


static func caption(id: String) -> String:
	return {"guard":"Защита", "tempo":"Темп"}.get(id, "Без связки")


func _toggle() -> void:
	if _pending or not _offer.is_empty():
		return
	_pairs = not _pairs
	_sets = _view.pairs if _pairs else _view.specializations
	_pick_set(_preset)
	_choices[_choice].grab_focus()


func present(view: Dictionary, fresh: bool, back_text := "", preset := 0) -> void:
	_linked = {}
	_view = view
	_stale = false
	_progress = not back_text.is_empty()
	_return_text = back_text if _progress else "К кузнице"
	var modes: bool = not _progress and view.get("specialties_enabled", false) and view.get("specializations", []).size() == 2
	_switch.visible = modes and available(view)
	if fresh:
		_pairs = not modes
		_refresh_error = ""
	if not available(view):
		_pairs = false
	if not modes and not available(view):
		hide()
		return
	_hero = view.get("hero_name", "")
	_sets = view.pairs if _pairs else view.specializations
	_offer = view.skill_offer if view.get("skill_offer") is Dictionary else {}
	_pending = false
	show()
	if fresh:
		_pick_set(preset)
	else:
		_render(_refresh_error if not _refresh_error.is_empty() else view.get("message", ""))
	_refresh_error = ""
	_back.grab_focus()


func _pick_set(index: int) -> void:
	_linked = {}
	_preset = index
	var rows: Array = _sets[index].choices
	_choice = 0
	for i in rows.size():
		if rows[i].selected:
			_choice = i
	_render()


func highlight_mode(id: String) -> void:
	if _pairs or not visible or not _offer.is_empty() or id.is_empty():
		return
	for i in _sets[_preset].choices.size():
		if _sets[_preset].choices[i].id == id:
			_pick(i)
			_choices[i].grab_focus()
			return


static func linked(group: Dictionary, item: Dictionary, origin: Dictionary) -> bool:
	if (group.get("name") != origin.name or group.get("preset") != origin.preset or item.get("id") != origin.id
			or not item.get("slots") is Array or not item.get("item_ids") is Array):
		return false
	var slots: Array = item.slots
	var ids: Array = item.item_ids
	if (slots.size() != 2 or ids.size() != 2 or slots[0] == slots[1] or ids[0] == ids[1]
			or not ids[0] is String or not ids[1] is String or ids[0].is_empty() or ids[1].is_empty()):
		return false
	for i in 2:
		if slots[i] == origin.slot:
			return ids[i] == origin.linked_id
	return false


func _pick(index: int, link := {}) -> void:
	_linked = link
	_choice = index
	_render()


func _search_slot(item: Dictionary) -> int:
	if (not _progress or not _pairs or not _offer.is_empty() or not item.key.is_empty()
			or not _view.get("targets_enabled",false) or _view.get("loadouts",[]).size() != 2
			or _sets[_preset].get("preset") != _preset or _view.get("hero_id","").is_empty()):
		return -1
	var slot: Variant = item.get("missing_slot")
	if not (slot is int or slot is float) or slot < 0 or slot > 3 or slot != int(slot):
		return -1
	for row in _view.loadouts[_preset].get("targets",[]):
		if (row.get("slot") == slot and row.get("hero_id") == _view.hero_id and row.get("preset") == _preset
				and row.get("previous_id") == "" and not row.get("key","").is_empty() and row.get("reason") == ""):
			return int(slot)
	return -1


func _first_sharpen(item: Dictionary) -> String:
	if _linked.is_empty() or not _offer.is_empty() or not item.get("sharpen") is Dictionary:
		return ""
	var needed: Array = item.sharpen.get("item_ids",[])
	if needed.is_empty() or needed.size() > 2 or not linked(_sets[_preset],item,_linked):
		return ""
	for number in needed:
		if number not in item.item_ids or needed.count(number) != 1:
			return ""
	return _linked.linked_id if _linked.linked_id in needed else needed[0]


func _clear_hidden() -> void:
	if not is_visible_in_tree():
		_clear_steps()


func _clear_steps() -> void:
	_ids.clear()
	for i in _checks.size():
		_checks[i].hide()
		_prices[i].present({})


func _check_part(i: int) -> void:
	if i < _ids.size() and _checks[i].is_visible_in_tree() and not _pending and not _stale:
		alloy_requested.emit(_ids[i])


func restore_part(id: String) -> void:
	var i := _ids.find(id)
	if i >= 0:
		_checks[i].grab_focus()
	else:
		_choices[_choice].grab_focus()


func _show_steps(item: Dictionary, lines: PackedStringArray) -> void:
	_clear_steps()
	_detail.size.y = 440
	if (not _progress or not _pairs or _pending or _stale or not _offer.is_empty()
			or not _linked.is_empty() or not _view.get("pair_steps") is Dictionary):
		return
	var steps: Dictionary = _view.pair_steps
	if steps.preset != _preset or steps.pair != item.id or steps.choices.is_empty():
		return
	_detail.size.y = 246
	for row in steps.choices:
		var i := _ids.size()
		var pos: int = item.item_ids.find(row.item_id)
		var label: String = item.items[pos].get_slice(" №",0)
		var button := _checks[i]
		button.text = "Проверить №%s · %s" % [row.item_id,label]
		button.tooltip_text = button.text
		button.show()
		_ids.append(row.item_id)
		var shown: Dictionary = row.duplicate()
		if item.get("slots") is Array and pos < item.slots.size():
			shown.slot = item.slots[pos]
		if row.focus is Dictionary and _view.get("focus") is Dictionary and row.focus.id == _view.focus.id:
			shown.focus_title = _view.focus.get("title","")
		if not _prices[i].present(shown):
			lines.insert(0,"№%s · золото, металл, сплав · цена %d/%d/%d · останется %s/%s/%s" % [
				row.item_id,row.gold,row.metal,row.alloy,row.remaining.gold,row.remaining.metal,row.remaining.alloy])


func _trial(item: Dictionary) -> Dictionary:
	if (not _progress or not _pairs or _pending or _stale or not _offer.is_empty()
			or not _linked.is_empty() or not item.selected or item.id == "none"):
		return {}
	return preload("res://r02/gear/pair_trial.gd").capture(trial_home,_view,_preset)


func _render(message := "") -> void:
	var reviewing := not _offer.is_empty()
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
	var group: Dictionary = _sets[_preset]
	for i in _choices.size():
		var button := _choices[i]
		button.visible = i < group.choices.size()
		if not button.visible:
			continue
		var row: Dictionary = group.choices[i]
		button.text = ("✓ " if row.selected else "") + row.title
		button.icon = Marks.texture(row.id) if row.id not in ["normal", "none"] else null
		button.disabled = reviewing or _pending
		button.modulate = Color("#ffda99") if i == _choice else Color.WHITE
	var item: Dictionary = group.choices[_choice]
	var next_item := _first_sharpen(item)
	var trial := _trial(item)
	var lines := PackedStringArray([("Связка · " if _pairs else "Специализация · ") + group.name, item.condition,
		"Сейчас · " + item.before, "После выбора · " + item.after])
	if _pairs and item.id != "none":
		var parts := PackedStringArray()
		for part in item.get("items", []):
			parts.append(str(part) if part != null else "Нет вещи")
		lines.insert(2, " · ".join(parts))
		if not _linked.is_empty():
			var source: String = " · " + _linked.issued.source if not _linked.issued.source.is_empty() else ""
			lines.insert(1, "Находка №%s записана в набор %d «%s»%s." % [_linked.linked_id,_preset+1,group.name,source])
		if item.get("sharpen") is Dictionary:
			var price: Dictionary = item.sharpen
			if not next_item.is_empty():
				var cost := "До +1 · %d шт. · %d золота, %d металла." % [price.item_ids.size(),price.gold,price.metal]
				if price.missing_gold or price.missing_metal:
					var missing := PackedStringArray()
					if price.missing_gold:
						missing.append("%d золота" % price.missing_gold)
					if price.missing_metal:
						missing.append("%d металла" % price.missing_metal)
					cost += " Не хватает " + ", ".join(missing) + "."
				else:
					cost += " Средств хватает."
				lines.insert(2,cost + "\nПроверьте заточку №%s в кузнице. Оплата отдельно." % next_item)
			elif price.gold or price.metal:
				lines.append("Отдельная заточка имеющихся вещей · золото %d, металл %d. Не хватает %d и %d." % [price.gold, price.metal, price.missing_gold, price.missing_metal])
	if reviewing:
		lines.append("%s · золото %s, металл %s\n%s" % [_offer.title, _offer.gold, _offer.metal, _offer.effect])
	elif not trial.is_empty():
		lines.append("Связка выбрана. Сравните с надетым набором перед подтверждением.")
	elif not item.reason.is_empty():
		lines.append(item.reason)
	lines.append("Примените набор в снаряжении. С несовместимыми вещами эффект не действует.")
	_switch.text = "Специализации" if _pairs else "Связки"
	_switch.disabled = reviewing or _pending
	if not _hero.is_empty():
		lines.insert(0, "Настройки героя · " + _hero)
	if not message.is_empty():
		lines.insert(0, message)
	_show_steps(item,lines)
	_detail.text = "\n\n".join(lines)
	_detail.scroll_to_line(0)
	ItemUI.back(_back, "Отмена · Esc" if reviewing else _return_text + " · Esc")
	_apply.position.x = 40 if reviewing else 736
	_switch.position.x = 960 if reviewing else 440
	_back.disabled = _pending
	_apply.text = "Подтвердить для набора %d" % (_preset + 1) if reviewing else "Проверить выбор"
	_apply.disabled = _pending or _stale or (not reviewing and (item.key.is_empty() or item.selected))
	var slot := _search_slot(item)
	if not trial.is_empty():
		_apply.text = "Примерить набор №%d" % (_preset + 1)
		_apply.disabled = false
	elif not next_item.is_empty():
		_apply.text = "К заточке №%s" % next_item
		_apply.disabled = _pending or _stale
	elif slot >= 0:
		_apply.text = "Найти " + ["клинок","броню","перчатки","обувь"][slot]
		_apply.disabled = _pending or _stale
	var rows := [[_back, _tabs[0], _tabs[1]]]
	for choice in _choices:
		rows.append([choice])
	for button in _checks:
		if button.visible:
			rows.append([button])
	rows.append([_detail])
	rows.append([_switch, _apply])
	Nav.link(rows)


func _submit() -> void:
	if _pending or _apply.disabled:
		return
	if _offer.is_empty():
		var item: Dictionary = _sets[_preset].choices[_choice]
		var slot := _search_slot(item)
		var next_item := _first_sharpen(item)
		var trial := _trial(item)
		if not trial.is_empty():
			trial_requested.emit(trial)
		elif not next_item.is_empty():
			sharpen_requested.emit(next_item)
		elif slot >= 0:
			search_requested.emit(_preset,item.id,slot)
		elif not item.key.is_empty() and not item.selected:
			_send({"op":"skill_preview", "key":item.key})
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
		_send({"op":"progress" if _progress else "cancel_skill"})
	else:
		hide()
		closed.emit()


func show_error(message: String) -> void:
	_linked = {}
	_offer = {}
	_view.erase("skill_offer")
	for field in ["pairs", "specializations"]:
		if not _view.get(field) is Array:
			continue
		for group in _view[field]:
			for row in group.choices:
				row.key = ""
	if not _stale:
		_stale = true
		_refresh_error = message
		_send({"op":"progress" if _progress else "cancel_skill"})
		return
	_refresh_error = ""
	_pending = false
	_render(message)
	_back.grab_focus()
