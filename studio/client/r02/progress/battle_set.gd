extends Control

signal closed()
signal submitted(slots: Array)

const UI := preload("res://studio/design/ui.gd")
const Mastery := preload("res://studio/design/mastery.gd")
const Art := preload("res://r02/progress/personal_art.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const Card := preload("res://r02/progress/battle_set_card.gd")
const Book := preload("res://r02/progress/battle_set_book.gd")
const PLACES := 5

var _skills := {}
var _original: Array = []
var _draft: Array = []
var _place := 0
var _choice := ""
var _locked := ""
var _reserve := ""
var _reaction := false
var _pending := false
var _error := ""
var _zoom := 1.0
var _left := 0.0

var _heading := UI.label("Боевой набор", "page")
var _active := UI.label("", "control", UI.GOLD)
var _passive := UI.label("", "control", UI.GOOD)
var _portrait := Art.new()
var _name := UI.label("", "page")
var _basic := UI.label("Обычный удар", "item")
var _always := UI.label("Всегда доступен", "text", UI.MUTED)
var _section := UI.label("В наборе", "item")
var _count := UI.label("", "key", UI.GOLD)
var _clear := UI.button("Освободить место", "plain")
var _slots: Array[Card] = []
var _book := Book.new()
var _before := RichTextLabel.new()
var _after := RichTextLabel.new()
var _back := UI.button("Назад")
var _notice := UI.paragraph("", "text", UI.MUTED)
var _replace := UI.button("Заменить", "selected")
var _confirm := UI.button("Подтвердить набор", "primary")


func _init() -> void:
	hide()
	theme = UI.theme_for()
	clip_contents = true
	mouse_filter = MOUSE_FILTER_STOP


func _ready() -> void:
	for node in [_heading, _active, _passive, _portrait, _name, _basic, _always, _section,
			_count, _clear, _book, _before, _after, _back, _notice, _replace, _confirm]:
		add_child(node)
	for i in PLACES:
		var card := Card.new(i + 1)
		card.pressed.connect(_select_place.bind(i))
		add_child(card)
		_slots.append(card)
	for label in [_active, _passive]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for label in [_name, _notice]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.mouse_filter = MOUSE_FILTER_PASS
	_notice.add_theme_constant_override("line_spacing", 1)
	for detail in [_before, _after]:
		detail.focus_mode = FOCUS_ALL
		detail.add_theme_font_override("normal_font", UI.face("text"))
		detail.add_theme_color_override("default_color", UI.INK)
		detail.add_theme_stylebox_override("focus", UI.ring())
		detail.add_theme_constant_override("paragraph_separation", 4)
		detail.gui_input.connect(_scroll_detail.bind(detail))
	_book.picked.connect(_choose)
	_book.inspected.connect(_compare)
	_book.filtered.connect(_filtered)
	_clear.pressed.connect(_clear_place)
	_replace.pressed.connect(_replace_place)
	_confirm.pressed.connect(_submit)
	_back.pressed.connect(cancel)
	get_parent().resized.connect(_arrange)
	visibility_changed.connect(_arrange)


func present(data: Dictionary) -> void:
	if not is_node_ready():
		await ready
	_skills.clear()
	for skill in data.skills:
		if skill.id not in ["", "basic"] and not _skills.has(skill.id):
			_skills[skill.id] = skill.duplicate()
	_locked = data.locked
	_reserve = data.get("reserve", "")
	_reaction = data.get("reaction", false)
	_original = data.slots.duplicate()
	if data.hero.is_empty() or not _valid(_original):
		_locked = "Данные героя изменились. Откройте набор заново."
		_original = ["", "", "", "", ""]
	_draft = _original.duplicate()
	_name.text = data.name
	_name.tooltip_text = data.name
	_portrait.present(data.hero, data.name)
	_place = 0
	_choice = ""
	_pending = false
	_error = ""
	var reduced: bool = data.get("reduced_motion", false) == true
	for slot in _slots:
		slot.reduced_motion = reduced
	_book.reduced_motion = reduced
	_book.present(_skills, _draft, true)
	show()
	_refresh(true)
	_slots[_place].grab_focus()


func _valid(slots: Array) -> bool:
	if slots.size() != PLACES: return false
	for id in slots:
		if id != "" and (not _skills.has(id) or slots.count(id) != 1):
			return false
	return true


func leave() -> void:
	hide()
	_choice = ""
	_pending = false
	_draft.clear()


func cancel() -> void:
	if not visible or _pending: return
	if not _choice.is_empty():
		_select_place(_place)
		return
	leave()
	closed.emit()


func show_error(message: String) -> void:
	if not visible: return
	_pending = false
	_error = message
	_refresh()
	if not _confirm.disabled:
		_confirm.grab_focus()
	else:
		_slots[_place].grab_focus()


func _select_place(index: int) -> void:
	if not is_visible_in_tree() or _pending: return
	_place = index
	_choice = ""
	_refresh()
	_slots[_place].grab_focus()


func _choose(id: String) -> void:
	if not is_visible_in_tree() or _pending or id in _draft or not _skills.has(id): return
	_choice = id
	_refresh()
	if not _replace.disabled:
		_replace.grab_focus()


func _clear_place() -> void:
	if _clear.disabled: return
	_write("")


func _replace_place() -> void:
	if _replace.disabled or _choice.is_empty() or _choice in _draft: return
	_write(_choice)


func _write(id: String) -> void:
	if not is_visible_in_tree() or _pending or not _locked.is_empty(): return
	if _draft[_place] == id: return
	_draft[_place] = id
	_error = ""
	_choice = ""
	_book.present(_skills, _draft, false)
	_select_place(_place)
	_slots[_place].changed_place()


func _submit() -> void:
	if not is_visible_in_tree() or _pending or _confirm.disabled or not _valid(_draft): return
	_pending = true
	_error = ""
	_refresh()
	# Обработчик может сразу закрыть экран или вернуть отказ.
	submitted.emit(_draft.duplicate())


func _filtered() -> void:
	_compare()
	_link()


# Как в Selection.with_slots и Loadouts.set_selection, порядок важен для
# первого активного приёма. Мощный удар в этой паре не участвует.
func _first_active(slots: Array) -> String:
	for id in slots:
		if id not in ["", "power_strike"] and not _skills[id].passive:
			return id
	return ""


func _warning() -> String:
	var changed := _first_active(_draft) != _first_active(_original)
	var reserve := not _reserve.is_empty() and (changed or "" not in _draft or _reserve in _draft)
	if _reaction and changed:
		return "Отключатся резерв и реакция." if reserve else "Отключится реакция."
	return "Отключится резерв." if reserve else ""


func _refresh(reset := false) -> void:
	var passive := 0
	for i in PLACES:
		var skill: Dictionary = _skills.get(_draft[i], {})
		if skill.get("passive", false): passive += 1
		_slots[i].disabled = _pending
		_slots[i].present(skill, i == _place, reset)
	var filled := PLACES - _draft.count("")
	_active.text = "Активные   %d" % (filled - passive)
	_passive.text = "Пассивные   %d" % passive
	_count.text = "%d из %d мест" % [filled, PLACES]
	_book.select(_choice, _pending)
	var choosing := not _choice.is_empty()
	var changed := _draft != _original
	var blocked := _pending or not _locked.is_empty()
	_clear.disabled = blocked or choosing or _draft[_place] == ""
	_replace.visible = choosing
	_replace.disabled = blocked or not choosing
	_replace.text = "Добавить" if _draft[_place] == "" else "Заменить"
	_confirm.disabled = blocked or choosing or not changed
	_back.disabled = _pending
	_back.text = "Снять выбор" if choosing else "Отмена" if changed else "Назад"
	_back.tooltip_text = _back.text + " · Esc"
	var warning := _warning() if not _confirm.disabled else ""
	var alert := not (_locked + _error + warning).is_empty()
	_notice.add_theme_color_override("font_color", UI.WARN if alert else UI.MUTED)
	if _pending:
		_notice.text = "Сохраняем набор…"
	elif not _locked.is_empty():
		_notice.text = _locked
	elif not warning.is_empty():
		_notice.text = warning if _error.is_empty() else warning + "\n" + _error
	elif not _error.is_empty():
		_notice.text = _error
	elif choosing:
		_notice.text = "Выбранное место   ·   %d" % (_place + 1)
	elif changed:
		_notice.text = "Изменения вступят в силу после подтверждения."
	elif _book.cards.is_empty():
		_notice.text = "Выберите место, чтобы освободить его."
	else:
		_notice.text = "Выберите место, затем навык на замену."
	_notice.tooltip_text = _notice.text
	_arrange()
	_link()


func _compare(inspect := "") -> void:
	if not is_visible_in_tree() or _draft.is_empty(): return
	var current: String = _draft[_place]
	var alternative: String = _choice if not _choice.is_empty() else inspect
	var caption := "Место %d" % (_place + 1)
	if _skills.has(alternative):
		_detail(_before, caption, current)
		_detail(_after, "После выбора", alternative)
	elif current != _original[_place]:
		_detail(_before, "Было", _original[_place])
		_detail(_after, caption, current)
	else:
		_detail(_before, caption, current)
		var help := "Сочетайте активные и пассивные навыки в любом соотношении. Места можно оставить пустыми."
		if _book.cards.is_empty() and not current.is_empty():
			help = "Чтобы перенести навык, освободите его место, затем выберите другое."
		_detail(_after, "Пять общих мест", "", help)


func _detail(box: RichTextLabel, caption: String, id: String, help := "") -> void:
	var skill: Dictionary = _skills.get(id, {})
	var title := caption
	if help.is_empty():
		title += "   ·   " + skill.get("title", "Свободно")
	var school: String = skill.get("school", "")
	if not school.is_empty(): title += "   ·   " + school
	box.clear()
	box.push_font(UI.face("item"), roundi(22 * _zoom))
	box.push_color(UI.TITLE if box == _before else UI.GOOD)
	box.add_text(title + "\n")
	box.pop()
	box.pop()
	if not skill.is_empty():
		box.push_color(UI.GOLD)
		box.add_text(skill.condition + "\n")
		box.pop()
		box.add_text(skill.effect)
	else:
		box.add_text("Навык не назначен." if help.is_empty() else help)
	box.accessibility_name = box.get_parsed_text()
	box.scroll_to_line(0)


func _scroll_detail(event: InputEvent, detail: RichTextLabel) -> void:
	if not event is InputEventKey or not event.pressed: return
	var bar := detail.get_v_scroll_bar()
	match event.keycode:
		KEY_HOME: bar.value = 0
		KEY_END: bar.value = bar.max_value
		KEY_PAGEUP: bar.value -= bar.page
		KEY_PAGEDOWN: bar.value += bar.page
		_: return
	detail.accept_event()


func _link() -> void:
	if not is_visible_in_tree() or _draft.is_empty(): return
	var order: Array[Control] = []
	if not _pending:
		order.append_array(_slots)
		if not _clear.disabled: order.append(_clear)
		order.append_array(_book.focus_order())
	order.append_array([_before, _after])
	for button in [_replace, _confirm, _back]:
		if button.visible and not button.disabled: order.append(button)
	for i in order.size():
		var node := order[i]
		node.focus_previous = node.get_path_to(order[i - 1])
		node.focus_next = node.get_path_to(order[(i + 1) % order.size()])
		node.focus_neighbor_left = node.focus_previous
		node.focus_neighbor_right = node.focus_next
		node.focus_neighbor_top = node.focus_previous
		node.focus_neighbor_bottom = node.focus_next
	if _pending:
		_before.grab_focus()
		return
	var cards := _book.cards
	for i in PLACES:
		var slot := _slots[i]
		slot.focus_neighbor_bottom = slot.get_path_to(_before if cards.is_empty() else cards[mini(i, cards.size() - 1)])
	for i in cards.size():
		var card := cards[i]
		var above := _slots[i] if i < PLACES else cards[i - PLACES]
		card.focus_neighbor_top = card.get_path_to(above)
		card.focus_neighbor_bottom = card.get_path_to(cards[i + PLACES] if i + PLACES < cards.size() else _after)


func _place_node(node: Control, rect: Rect2, font := 0) -> void:
	if font > 0:
		node.add_theme_font_size_override("font_size", roundi(font * _zoom))
	node.position = rect.position
	node.size = rect.size


func _arrange() -> void:
	if not is_visible_in_tree() or _draft.is_empty(): return
	var area: Vector2 = get_parent().size
	if area.x <= 0 or area.y <= 0: return
	var w := roundf(720.0 * area.x / area.y)
	size = Vector2(w, 720)
	scale = Vector2.ONE * minf(area.x / w, area.y / 720)
	position = (area - size * scale.x) / 2
	_zoom = clampf(1.0 / scale.x, 1.0, 1.25)
	_left = roundf(w * 0.22)
	_place_node(_heading, Rect2(86, 6, w - 550, 54), 32)
	_place_node(_active, Rect2(w - 454, 8, 201, 50), 17)
	_place_node(_passive, Rect2(w - 228, 8, 200, 50), 17)
	_place_node(_portrait, Rect2(0, 67, _left - 1, 299))
	_place_node(_name, Rect2(10, 290, _left - 20, 54), 30)
	Mastery.fit(_basic, Rect2(66, 389, _left - 71, 34), roundi(19 * _zoom))
	Mastery.fit(_always, Rect2(66, 425, _left - 71, 28), roundi(15 * _zoom))
	var x := _left + 20
	_place_node(_section, Rect2(x, 68, 166, 52), 24)
	_place_node(_count, Rect2(x + 170, 68, 180, 52), 16)
	_place_node(_clear, Rect2(w - 255, 70, 235, 48), 16)
	var step := (w - x - 10) / PLACES
	for i in PLACES:
		_slots[i].arrange(Rect2(x + i * step, 124, step - 10, 114), _zoom)
	_book.arrange(Rect2(x - 5, 249, w - x - 10, 234), _zoom)
	for i in 2:
		var detail: RichTextLabel = [_before, _after][i]
		detail.add_theme_font_size_override("normal_font_size", roundi(16 * _zoom))
		_place_node(detail, Rect2(26 + w / 2 * i, 503, w / 2 - 52, 130))
	_place_node(_back, Rect2(24, 657, 182, 50), 16)
	_place_node(_notice, Rect2(222, 650, w - (704 if _replace.visible else 505), 64), 16)
	_place_node(_replace, Rect2(w - 462, 657, 184, 50), 17)
	_place_node(_confirm, Rect2(w - 263, 657, 239, 50), 16)
	_compare()
	queue_redraw()


func _draw() -> void:
	var w := size.x
	draw_rect(Rect2(Vector2.ZERO, size), UI.DARK)
	draw_rect(Rect2(0, 0, w, 66), Color("102633"))
	draw_rect(Rect2(_left, 67, w - _left, 182), Color("102631"))
	draw_rect(Rect2(_left, 249, w - _left, 242), Color("0d212d"))
	draw_rect(Rect2(0, 491, w, 155), UI.PANEL)
	Art.glow(self, Vector2(_left + 170, 143), 520, Color("39827f36"))
	draw_texture_rect(Art.SEAL, Rect2(23, 8, 50, 50), false)
	draw_texture_rect(Marks.texture("basic"), Rect2(10, 395, 50, 50), false)
	for y in [66, 491]:
		draw_line(Vector2(0, y), Vector2(w, y), UI.BRONZE)
	draw_line(Vector2(_left, 66), Vector2(_left, 491), UI.BRONZE)
	draw_line(Vector2(w - 234, 21), Vector2(w - 234, 45), UI.RULE)
	draw_line(Vector2(_left + 355, 94), Vector2(w - 270, 94), UI.RULE)
	draw_line(Vector2(_left, 249), Vector2(w, 249), UI.RULE)
	draw_line(Vector2(w / 2, 509), Vector2(w / 2, 627), UI.RULE)
	draw_line(Vector2(0, 646), Vector2(w, 646), UI.RULE)
