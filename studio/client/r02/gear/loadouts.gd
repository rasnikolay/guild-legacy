extends Control

signal requested(request: Dictionary)
signal closed()

const GuildUI := preload("res://r02/insignia/interface.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const Nav := preload("res://studio/navigation.gd")
const Impact := preload("res://r02/gear/impact.gd")
const Board := preload("res://r02/gear/board.gd")
const Art := preload("res://r02/gear/art.gd")

const Specialties := preload("res://r02/forge/specialties.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
var account := {}
var hero_id := ""
var hero_name := ""
var _portrait := Portrait.new()
var _expected_hero := ""
var _saving := false
var _refresh := false
var pairs_enabled := false
var _pairs: Button
var _pair_change := preload("res://r02/insignia/pair_change.gd").new()
var _direct_pair := false
var from_skills := false
var from_receipt := false
var _rows: Array = []
var _tabs: Array[Button] = []
var _index := 0
var _name := LineEdit.new()
var _apply: Button
var _save: Button
var _back: Button
var _confirm: Button
var _full: Button
var _expanded := false
var _heading: Label
var _reason: Label
var _current := RichTextLabel.new()
var _next := RichTextLabel.new()
var _offer: Dictionary = {}
var _pending := false
var _draft := ""
var _choices: Array = []
var _reference := {}
var _committing := false
var _renewing := false


func _ready() -> void:
	GuildUI.apply(self)
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	_label("Наборы снаряжения", Rect2(112, 24, 514, 54), 26)
	_place(_pair_change, Rect2(638,18,594,64))
	visibility_changed.connect(_clear_pair)
	_pairs = _button("Связка набора", Rect2(942, 26, 290, 50), _open_pairs)
	_back = _button("К снаряжению    Esc", Rect2(48, 28, 48, 44), leave)
	_place(_portrait, Rect2(48, 96, 340, 450))
	for i in 2:
		_tabs.append(_button("", Rect2(406 + 422 * i, 96, 404, 52), _pick.bind(i)))
	_heading = _label("", Rect2(406, 154, 826, 44), 20)
	_heading.mouse_filter = MOUSE_FILTER_STOP
	for i in 2:
		var list: RichTextLabel = [_current, _next][i]
		_place(list, Rect2(406 + 422 * i, 204, 404, 342))
		list.add_theme_font_size_override("normal_font_size", 17)
		list.add_theme_stylebox_override("normal", _style(Color("10212b"), Color("546b70")))
		list.focus_mode = FOCUS_ALL
	_name.placeholder_text = "Имя набора, от 1 до 40 символов"
	_name.accessibility_name = "Имя для сохранения набора"
	_name.add_theme_font_size_override("font_size", 19)
	_name.text_changed.connect(_validate_name)
	_place(_name, Rect2(48, 562, 528, 54))
	_save = _button("Сохранить надетое", Rect2(594, 562, 302, 54), _preview.bind(true))
	_apply = _button("Проверить набор", Rect2(914, 562, 318, 54), _preview.bind(false), true)
	_confirm = _button("", Rect2(48, 562, 528, 54), _commit, true)
	_full = _button("Весь набор", Rect2(594, 562, 302, 54), _toggle_full)
	_reason = _label("", Rect2(48, 628, 1184, 78), 18)
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason.vertical_alignment = VERTICAL_ALIGNMENT_TOP


func _place(node: Control, box: Rect2) -> void:
	add_child(node)
	node.position = box.position
	node.size = box.size


func _style(bg: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	return style


func _button(title: String, box: Rect2, action: Callable, primary := false) -> Button:
	var button := Button.new()
	button.text = title
	button.clip_text = true
	GuildUI.button(button, "primary" if primary else "secondary")
	button.pressed.connect(action)
	_place(button, box)
	return button


func _label(text: String, box: Rect2, points: int) -> Label:
	var label := Label.new()
	GuildUI.label(label, "title" if points >= 26 else "body")
	label.text = text
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", Art.GOLD)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	_place(label, box)
	return label


func _clear_pair() -> void:
	if not is_visible_in_tree():
		_direct_pair = false
		_pair_change.present({})


func present_trial(view: Dictionary) -> void:
	_direct_pair = true
	_saving = false
	present(view)


func open(rows: Array, preset := 0, choices: Array = [], renew := false) -> void:
	_direct_pair = false
	_choices = choices.duplicate(true)
	_reference = {}
	_committing = false
	_renewing = renew and not _choices.is_empty()
	_expanded = false
	_rows = rows
	_expected_hero = hero_id
	_refresh = false
	_offer = {}
	_pending = false
	show()
	_select(clampi(preset, 0, rows.size() - 1))


func _pick(index: int) -> void:
	if _choices.is_empty():
		_select(index)
	elif not _pending and _offer.is_empty():
		_index = index
		var link: Dictionary = _choices[index]
		_choices = []
		preview_reference(link, _renewing)


func _select(index: int) -> void:
	if _pending or not _offer.is_empty():
		return
	_index = index
	_name.text = _rows[index].name
	_draft = _name.text
	_render()
	if _choices.is_empty():
		_tabs[index].grab_focus()
	else:
		_back.grab_focus()


func _changed_protection(panel: RichTextLabel) -> void:
	if not _offer.get("save", false) or not _offer.get("impact") is Dictionary:
		return
	for entry: Dictionary in _offer.impact.get("items", []):
		var old_count: int = entry.sets_before.size()
		var new_count: int = entry.sets_after.size()
		if old_count <= new_count:
			continue
		var consequence := "Защита наборами исчезнет" if new_count == 0 else "Защита другим набором останется"
		panel.push_color(Color("ffb092"))
		panel.add_text("№%s · ссылок %d → %d\n%s\n" % [entry.id, old_count, new_count, consequence])
		panel.pop()


func _list(panel: RichTextLabel, caption: String, items: Array, skills: String, before: Array = [], role: Variant = null) -> void:
	panel.clear()
	panel.push_color(Art.GOLD)
	panel.add_text(caption + "\n")
	panel.pop()
	if panel == _next:
		_changed_protection(panel)
	if role is Dictionary:
		panel.push_color(Color("99ebc7"))
		panel.add_text(role.title + " · " + role.effect + "\n")
		panel.pop()
		if not role.get("active_specialty", "").is_empty():
			panel.add_text(role.active_specialty + "\n")
	if not skills.is_empty():
		panel.push_color(Art.SOFT)
		panel.add_text(skills + "\n")
		panel.pop()
	for i in mini(Board.SLOTS.size(), items.size()):
		if _full.visible and not _expanded and _offer.before[i] == _offer.after[i]:
			continue
		var changed: bool = not before.is_empty() and items[i] != before[i]
		panel.push_color(Color("99ebc7") if changed else Art.PAPER)
		panel.add_text("%s   ·   %s\n" % [Board.SLOTS[i], items[i]])
		panel.pop()
	panel.scroll_to_line(0)


func _open_pairs() -> void:
	if not _pending and _offer.is_empty() and pairs_enabled:
		_draft = _name.text
		_send({"op":"progress"})


func _summary(row: Dictionary) -> String:
	var text: String = row.get("skills", "")
	if pairs_enabled:
		text += "\n" + Specialties.caption(row.get("pair", "none"))
	return text


func _choice_title(row: Dictionary) -> String:
	var role: Variant = row.get("role")
	if not role is Dictionary or account.get("hero_id") != hero_id:
		return "Выберите набор для примерки или записи. Оба действия бесплатны."
	for person: Dictionary in account.get("heroes", []):
		if person.get("id") != hero_id or not person.get("role") is Dictionary:
			continue
		var current: String = person.role.get("title", "")
		if current.is_empty():
			continue
		if row.get("matches_current", false):
			return "Сейчас · %s    ·    Набор №%d уже надет" % [current, _index + 1]
		if _refresh or row.apply_key.is_empty():
			return "Сейчас · %s    ·    В наборе №%d · %s" % [current, _index + 1, role.title]
		if current == role.title:
			return "Роль останется прежней · %s    ·    Надеть №%d бесплатно" % [current, _index + 1]
		return "Сейчас · %s    →    Если надеть №%d · %s    ·    Бесплатно" % [current, _index + 1, role.title]
	return "Проверьте состав набора перед подтверждением."


func _toggle_full() -> void:
	if _pending or _reference.is_empty() or _offer.is_empty():
		return
	_expanded = not _expanded
	_render()
	_full.grab_focus()


func _render() -> void:
	_pair_change.present({})
	var reviewing := not _offer.is_empty()
	var row: Dictionary = _rows[_index]
	_portrait.present(account, hero_id)
	var caption := "Отмена    Esc" if reviewing else ("К развитию    Esc" if from_skills else "К снаряжению    Esc")
	for i in 2:
		var tab := _tabs[i]
		var mark: String = "Надето · " if _rows[i].get("matches_current", false) else ""
		tab.text = ("›  " if i == _index else "") + "№%d   ·   %s%s" % [i + 1, mark, _rows[i].name]
		if not _choices.is_empty():
			tab.text = "Проверить №%d · %s" % [i + 1, _rows[i].name]
		tab.accessibility_name = ("Выбран · " if i == _index and _choices.is_empty() else "") + tab.text
		tab.tooltip_text = tab.text
		tab.disabled = reviewing
		tab.add_theme_stylebox_override("normal", _style(Color("293e45"), Art.GOLD if i == _index and _choices.is_empty() else Art.STEEL))
	if from_receipt and not reviewing:
		caption = "К итогу    Esc"
	ItemUI.back(_back, caption)
	_pairs.visible = pairs_enabled and not reviewing
	_name.visible = not reviewing
	_save.visible = not reviewing
	_apply.visible = not reviewing
	_confirm.visible = reviewing
	_confirm.disabled = false
	_full.disabled = false
	_full.visible = reviewing and not _reference.is_empty()
	_full.text = "Только замена" if _expanded else "Весь набор"
	if reviewing:
		_heading.text = ("Сохранить в №%d «%s»?" if _offer.save else "Примерка №%d «%s»") % [_index + 1, _offer.name]
		if not _portrait.visible and not hero_name.is_empty():
			_heading.text = hero_name + " · " + _heading.text
		_heading.tooltip_text = (hero_name + " · " if _portrait.visible else "") + _heading.text
		var current_title := "Сейчас · как на портрете" if _portrait.visible else "Сейчас"
		_list(_current, "В наборе сейчас" if _offer.save else current_title, _offer.before, _offer.get("before_skills", ""), [], _offer.get("role_before"))
		_list(_next, "Будет сохранено" if _offer.save else "После подтверждения", _offer.after, _offer.get("after_skills", ""), _offer.before, _offer.get("role_after"))
		if (not _offer.save and _offer.get("preset") == _index and _offer.get("name") == row.name
				and _offer.get("pair_after") is Dictionary and _offer.pair_after.get("id") == row.get("pair")
				and _pair_change.present(_offer)):
			_current.add_text("\n" + _offer.pair_before.title + " · " + _offer.pair_before.effect)
			_next.add_text("\n" + _offer.pair_after.title + " · " + _offer.pair_after.effect)
		_confirm.text = ("Подтвердить запись в №%d" if _offer.save else "Подтвердить и надеть №%d") % (_index + 1)
		if _offer.save:
			_reason.text = "Бесплатная запись в №%d. Герой сохранит свою роль и снаряжение. Владельцы вещей останутся прежними." % (_index + 1)
		else:
			_reason.text = "Бесплатно. Изученные умения останутся. "
			_reason.text += "Вещи и владельцы прежние." if _offer.before == _offer.after else "Снятые вещи вернутся на склад."
		if (not _full.visible or _expanded) and _offer.get("impact") is Dictionary and not _offer.impact.items.is_empty():
			_current.add_text("\nВладельцы и наборы сейчас\n" + Impact.side(_offer.impact, false))
			_next.add_text("\nПосле подтверждения\n" + Impact.side(_offer.impact, true))
			_reason.text += "\nПрокрутите списки, чтобы проверить номера вещей, владельцев и защиту наборами."
		if not _reference.is_empty():
			_heading.text = "Заменить №%s на №%s в наборе %d?" % [_reference.item_id, _reference.new_id, _index + 1]
			_heading.tooltip_text = _heading.text
			_reason.text = _replacement_notice()
	else:
		_heading.text = _choice_title(row)
		if not _portrait.visible and not hero_name.is_empty():
			_heading.text = hero_name + " · " + _heading.text
		_heading.tooltip_text = (hero_name + " · " if _portrait.visible else "") + _heading.text
		for i in 2:
			var option: Dictionary = _rows[i]
			var panel: RichTextLabel = _current if i == 0 else _next
			_list(panel, option.name, option.items, _summary(option), [], option.get("role"))
		if not _choices.is_empty():
			_heading.text = "В каком наборе заменить №%s на №%s?" % [_choices[0].item_id, _choices[0].new_id]
			_heading.tooltip_text = _heading.text
			_reason.text = "Выберите набор сверху. После подтверждения изменится только одна ссылка."
			for node in [_pairs,_name,_save,_apply]:
				node.hide()
			_navigation()
			return
		_apply.disabled = not _refresh and row.apply_key.is_empty()
		_apply.text = "Обновить наборы" if _refresh else "Проверить набор №%d" % (_index + 1)
		_name.editable = not _refresh and not row.save_key.is_empty()
		_validate_name(_name.text)
		return
	_navigation()


func _navigation() -> void:
	Nav.link([[_back, _pairs], _tabs, [_current, _next], [_name, _save, _apply, _confirm, _full]])


func _shared_item() -> String:
	# Ссылки содержат исходные строковые номера, даже если названия совпадают.
	for first: Dictionary in _rows[0].get("replacements", []):
		var id: String = first.get("item_id", "")
		if id.is_empty() or first.get("hero_id") != hero_id:
			continue
		for second: Dictionary in _rows[1].get("replacements", []):
			if second.get("hero_id") == hero_id and second.get("item_id") == id:
				return id
	return ""


func _validate_name(text: String) -> void:
	var row: Dictionary = _rows[_index]
	var hint: String = row.save_reason
	var value := text.strip_edges()
	if hint.is_empty() and (value.is_empty() or value.length() > 40):
		hint = "Введите имя от 1 до 40 символов."
	if hint.is_empty() and value == _rows[1 - _index].name.strip_edges():
		hint = "У другого набора уже есть такое имя."
	_save.disabled = _refresh or row.save_key.is_empty() or not hint.is_empty()
	_navigation()
	_reason.text = hint
	if not row.reason.is_empty() and row.reason != hint:
		_reason.text += ("\n" if not hint.is_empty() else "") + "Применение · " + row.reason
	if _reason.text.is_empty():
		_reason.text = "Запись обновит только набор. Для надевания потребуется подтверждение."
		if row.get("role") is Dictionary and not row.apply_key.is_empty():
			_reason.text = "№%d · %s\n" % [_index + 1, row.role.effect] + _reason.text
		var shared := _shared_item()
		if not shared.is_empty():
			_reason.text += "\nЗаточка №%s изменит эту вещь в обоих наборах." % shared


# Ключ существует, только если обычный план записи меняет одну ссылку.
static func replacement(rows: Array, hero: String, old: String, worn: String) -> Dictionary:
	if rows.size() != 2 or old.is_empty() or worn.is_empty() or old == worn:
		return {}
	var choices: Array = []
	for i in 2:
		var row: Dictionary = rows[i]
		if not row.has_all(["mode_change", "replacements"]):
			return {}
		for link: Dictionary in row.replacements:
			if link.hero_id != hero or link.preset != ("first" if i == 0 else "second"):
				return {}
			if link.new_id != worn or link.key.is_empty():
				continue
			if (not choices.is_empty() and choices[0].index == i) or row.mode_change or link.item_id != old or not link.reason.is_empty():
				return {}
			var result := link.duplicate()
			result.index = i
			result.name = row.name
			result.items = row.items.duplicate()
			result.skills = row.skills
			result.ids = row.replacements.map(func(entry): return entry.item_id)
			choices.append(result)
	if choices.size() == 2:
		return {"choices":choices} if choices[0].key != choices[1].key else {}
	return {} if choices.is_empty() else choices[0]


func preview_reference(link: Dictionary, renew := false) -> void:
	if _pending or not _offer.is_empty() or link.index != _index or link.hero_id != hero_id:
		return
	_reference = link.duplicate(true)
	_saving = true
	_renewing = renew
	if renew:
		_send({"op":"gear"})
	else:
		_send({"op":"loadout_preview", "key":link.key})


func _same_reference(fresh: Dictionary) -> bool:
	if fresh.get("key", "").is_empty() or _reference.is_empty():
		return false
	var original := _reference.duplicate()
	original.erase("key")
	var next: Dictionary = fresh.duplicate()
	next.erase("key")
	return next == original


func _verified(fresh: Dictionary) -> bool:
	var original := _reference
	if not _same_reference(fresh) or not _offer.get("replacement", false) or not _offer.get("save", false) or _offer.get("key", "").is_empty():
		return false
	var impact: Dictionary = _offer.get("impact", {})
	if impact.get("hero_id") != hero_id or impact.get("preset") != original.preset or impact.get("name") != original.name:
		return false
	if _offer.name != original.name or _offer.before != original.items or _offer.before_skills != original.skills or _offer.after_skills != original.skills:
		return false
	var ids := {}
	var expected: Array = original.items.duplicate()
	for entry: Dictionary in impact.get("items", []):
		if entry.id != original.new_id and not original.ids.has(entry.id):
			return false
		if ids.has(entry.id) or entry.owner_before != entry.owner_after:
			return false
		ids[entry.id] = entry
		if entry.id == original.item_id:
			if entry.owner_before != "Склад" or entry.sets_before.size() != entry.sets_after.size() + 1:
				return false
		elif entry.id == original.new_id:
			if entry.owner_before != impact.hero_name or entry.sets_after.size() != entry.sets_before.size() + 1:
				return false
		elif entry.sets_before != entry.sets_after:
			return false
	if not ids.has_all(original.ids) or not ids.has(original.new_id) or ids.size() != original.ids.size() + 1:
		return false
	var index: int = expected.find(ids[original.item_id].title)
	if index < 0:
		return false
	expected[index] = ids[original.new_id].title
	return expected == _offer.after


func _replacement_notice() -> String:
	for entry: Dictionary in _offer.impact.items:
		if entry.id == _reference.item_id:
			var protection: String = "потеряет защиту набора" if entry.sets_after.is_empty() else "сохранит защиту другого набора"
			return "№%s останется на складе и %s. №%s уже надет.\nБесплатно. Умения и остальные вещи не изменятся." % [entry.id, protection, _reference.new_id]
	return ""


func _preview(save: bool) -> void:
	if _pending or not _choices.is_empty() or not _offer.is_empty() or (_save.disabled if save else _apply.disabled):
		return
	if _refresh:
		_draft = _name.text
		_send({"op":"gear"})
		return
	var row: Dictionary = _rows[_index]
	_draft = _name.text
	_expected_hero = hero_id
	_saving = save
	var request := {"op":"loadout_preview", "key":row.save_key if save else row.apply_key}
	if save:
		request.name = _draft.strip_edges()
	_send(request)


func invalidate_reference() -> void:
	if not _choices.is_empty():
		_renewing = true
	if _pending or _reference.is_empty() or _offer.is_empty():
		return
	_confirm.disabled = true
	_full.disabled = true
	_reason.text = "Зал завершён. Вернитесь по Esc и заново проверьте замену."
	_navigation()
	_back.grab_focus()


func _commit() -> void:
	if not _pending and not _confirm.disabled and not _offer.is_empty():
		_committing = true
		_send({"op":"confirm", "key":_offer.key})


func leave() -> void:
	if _pending:
		return
	if _offer.is_empty():
		hide()
		closed.emit()
	else:
		_send({"op":"progress" if _direct_pair else "gear"})


func _send(request: Dictionary) -> void:
	_pair_change.present({})
	_pending = true
	process_mode = PROCESS_MODE_DISABLED
	requested.emit(request)


func present(view: Dictionary, fresh := {}) -> void:
	process_mode = PROCESS_MODE_INHERIT
	_pending = false
	_refresh = false
	_rows = view.loadouts
	_offer = view.get("loadout_offer", {})
	if hero_id != _expected_hero:
		_offer = {}
		_expected_hero = hero_id
		_select(0)
		show_error("Герой изменился. Выберите его набор заново.")
		return
	if fresh.has("choices"):
		fresh = fresh.choices[_index]
	if _renewing:
		_renewing = false
		if _committing or not _offer.is_empty() or not _same_reference(fresh):
			show_error("Вещи или набор изменились. Сверьте полный состав.")
			return
		preview_reference(fresh)
		return
	if not _reference.is_empty():
		if not _offer.is_empty():
			if not _verified(fresh):
				show_error("Проверьте полный состав набора заново.")
				return
		elif _committing or _same_reference(fresh):
			var row: Dictionary = _rows[_index]
			if _committing and (not row.get("matches_current", false) or row.name != _reference.name or row.skills != _reference.skills or not row.replacements.any(
					func(link): return link.hero_id == hero_id and link.preset == _reference.preset and link.item_id == _reference.new_id)):
				show_error("Проверьте сохранённый набор.")
				return
			hide()
			closed.emit()
			_reference = {}
			return
		else:
			show_error("Состав изменился. Проверьте набор заново.")
			return
	if not _offer.is_empty():
		var impact: Dictionary = _offer.get("impact", {})
		var preset := "first" if _index == 0 else "second"
		var wrong_target: bool = not hero_id.is_empty() and (impact.get("hero_id") != hero_id or impact.get("preset") != preset)
		if wrong_target or _offer.save != _saving or _offer.get("replacement", false) != (not _reference.is_empty()):
			show_error("Герой или набор изменился.")
			return
	_name.text = _draft if view.get("message", "").is_empty() else _rows[_index].name
	_render()
	if not _offer.is_empty():
		_back.grab_focus()
	else:
		_tabs[_index].grab_focus()
		if not view.get("message", "").is_empty():
			_reason.text = view.message


func show_error(message: String) -> void:
	_direct_pair = false
	_choices = []
	_reference = {}
	_committing = false
	_renewing = false
	process_mode = PROCESS_MODE_INHERIT
	_pending = false
	_offer = {}
	_refresh = true
	_render()
	_reason.text = message + "\nПеред повторной проверкой обновите оба набора."
	_apply.grab_focus()
