extends Control

signal requested(request: Dictionary)
signal travel(destination: String, goal: Dictionary)
signal closed()
signal catalog_requested()
signal drill_requested()
signal bonuses_requested()
signal pairs_requested()
signal pair_review(preset: int, id: String)
const Personal := preload("res://r02/progress/personal.gd")
const REACTIONS := ["reaction_defense","reaction_none"]
var _reaction := {}
var _view := {}
const FollowUp := preload("res://r02/progress/follow_up.gd")
const Interface := preload("res://r02/insignia/interface.gd")
var _badge := preload("res://r02/insignia/role.gd").new()
var _role: Label
var _membership: Label
var _follow := ScrollContainer.new()
var _steps := HBoxContainer.new()
var _anchor := ""
var _hero_id := ""
const Specialties := preload("res://r02/forge/specialties.gd")
var pairs_button: Button

const Research := preload("res://r02/progress/research.gd")
var _tree := Research.new()
var _account := {}
var _direct := false
var _group_origin := ""
var _reviewed := {}
var _hidden: Array[Control] = []
var _overview: Button
var _pin: Button
var _focus := {}
const Contribution := preload("res://r02/map/contribution.gd")
const Share := preload("res://r02/insignia/share.gd")
var _tracking := false
var _signs: Array[Share] = []
var _groups_on_map: Array[Button] = []
var _enabled := false
var _suggested := ""
var _previous_node := ""
const HeroPicker := preload("res://r02/hero_picker.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const ORDER := ["training", "guild_drill", "watch", "breach", "sweep", "brace_hit", "cover", "sunder",
	"momentum", "vigor", "formation_guard", "focus", "assault", "defense", "warden", "breaker"]
const CATEGORIES := ["guild", "secondary", "passive", "branch", "study", "reserve", "reaction"]
const GROUPS := ["Гильдия", "Приём", "Пассивное", "Ветвь", "Наука", "Резерв", "Реакция"]
const BRANCHES := {"sweep":"Натиск", "brace_hit":"Оборона", "cover":"Страж", "sunder":"Пробойник", "mend":"Медик"}
const BASE_MOVE := {"assault":"sweep", "defense":"brace_hit", "warden":"cover", "breaker":"sunder", "medic":"mend"}
const GOLD := Color("#ffda99")
const PALE := Color("#cee2e7")

var heroes := HeroPicker.new()
var selected := "training"
var _actions := {}
var _choices: Array[Button] = []
var _marks: Array[TextureRect] = []
var _offer := {}
var _pending := false
var _refresh := false
var _pairs_enabled := false
var _who := ""
var _current := {}
var _balance: Label
var _mastery: Label
var _drill_link: Button
var _tabs: Array[Button] = []
var _arrows: Array[Button] = []
var _comparisons: Array[RichTextLabel] = []
var _groups := {}
var _category := 0
var _detail := RichTextLabel.new()
var _notice: Label
var _preview: Button
var _commit: Button
var _back: Button
var _map: Button
var _sets: Button
var _destination := "К развитию"
var _study := preload("res://r02/progress/study_card.gd").new()
var _live_scroll := 0.0


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	var background := ColorRect.new()
	background.color = Color("#101e26")
	_place(background, Rect2(0, 0, 1280, 720))
	add_child(_study)
	_study.hide()
	_study.catalog.pressed.connect(catalog_requested.emit)
	var heading := _label("Умения", Rect2(40, 16, 158, 52), 26, GOLD)
	Interface.label(heading,"title")
	heroes.mount(self, Rect2(202, 20, 370, 46), "progress")
	heroes.requested.connect(_send)
	_place(_badge,Rect2(590,21,42,42))
	_role = _label("",Rect2(640,16,215,26),18,GOLD)
	_membership = _label("",Rect2(640,42,215,24),15,PALE)
	_balance = _label("", Rect2(866, 20, 310, 44), 17, PALE)
	_balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_back = _button("", Rect2(1192, 20, 48, 44), leave)
	Interface.button(_back,"back")
	_arrows.append(_button("‹", Rect2(40, 84, 40, 46), _turn.bind(-1)))
	_arrows.append(_button("›", Rect2(574, 84, 40, 46), _turn.bind(1)))
	for i in GROUPS.size():
		var tab := _button(GROUPS[i], Rect2(85 + i % 4 * 122, 74 + (i >> 2) * 36, 118, 34), _open.bind(i))
		tab.toggle_mode = true
		tab.add_theme_font_size_override("font_size", 15)
		_tabs.append(tab)
	for i in 5:
		var button := _button("", Rect2(40 + i % 2 * 290, 150 + (i >> 1) * 54, 284, 50), _choose.bind(i))
		button.toggle_mode = true
		button.add_theme_font_size_override("font_size", 17)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		var mark := TextureRect.new()
		button.add_child(mark)
		mark.position = Vector2(9, 6)
		mark.size = Vector2(40, 40)
		_marks.append(mark)
		_choices.append(button)
	_mastery = _label("", Rect2(40, 313, 574, 93), 15, PALE, true)
	_drill_link = _button("Ветвь Размаха", Rect2(40,358,574,44), drill_requested.emit)
	var sets_heading := _label("Сохранённые наборы", Rect2(40, 408, 278, 30), 18, GOLD)
	pairs_button = _button("Связки наборов", Rect2(330, 406, 284, 34), pairs_requested.emit)
	for i in 2:
		var panel := RichTextLabel.new()
		_place(panel, Rect2(40 + i * 290, 442, 284, 168))
		panel.add_theme_font_size_override("normal_font_size", 16)
		panel.add_theme_color_override("default_color", PALE)
		panel.focus_mode = FOCUS_ALL
		_comparisons.append(panel)
	_place(_detail, Rect2(636, 94, 604, 408))
	_detail.add_theme_font_size_override("normal_font_size", 19)
	_detail.add_theme_color_override("default_color", PALE)
	_detail.focus_mode = FOCUS_ALL
	_notice = _label("", Rect2(636, 508, 604, 100), 18, GOLD, true)
	_preview = _button("Посмотреть выбор", Rect2(636, 630, 286, 58), _review)
	_commit = _button("Подтвердить", Rect2(950, 630, 290, 58), _confirm)
	Interface.button(_commit,"primary")
	_map = _button("", Rect2(40, 630, 268, 58), _source)
	_sets = _button("Сохранить / сменить набор", Rect2(318, 630, 304, 58), _travel.bind("gear"))

	_overview = _button("Древо гильдии", Rect2(330, 258, 284, 50), _open_tree)
	_pin = _button("", Rect2(950, 630, 290, 58), _set_focus)
	# Обе кнопки занимают место действия из школ. Продолжение щелчка
	# по переходу не должно изменить цель или подтвердить оплату.
	for button in [_pin, _commit]:
		button.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.pressed and event.double_click:
				button.accept_event())
	for i in 2:
		var draft := _button("Собрать отряд %d на карте" % (i + 1), Rect2(636 + i * 310, 448, 294, 52), _draft_group.bind(i))
		var sign := Share.new()
		draft.add_child(sign)
		sign.position = Vector2(10, 12)
		_signs.append(sign)
		draft.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		draft.hide()
		_groups_on_map.append(draft)
	_place(_follow, Rect2(636, 552, 604, 66))
	_follow.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_follow.follow_focus = true
	_follow.add_child(_steps)
	_tree.hide()
	add_child(_tree)
	_tree.picked.connect(_show_card)
	_tree.closed.connect(_leave_guild_tree)
	_tree.intent.connect(_guild_action)
	_study.setup(self, [heading, sets_heading, _sets, _overview, pairs_button] + _arrows + _tabs + _comparisons)


func _place(node: Control, rect: Rect2) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size


func _label(caption: String, rect: Rect2, font_size: int, tint: Color, wrap := false) -> Label:
	var label := Label.new()
	_place(label, rect)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.text = caption
	return label


func _button(caption: String, rect: Rect2, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(callback)
	_place(button, rect)
	return button


static func category_for(view: Dictionary, action: Dictionary) -> String:
	var index := ORDER.find(action.id)
	var category: String
	if action.get("category") in ["reserve", "reaction"]:
		category = action.category
		if not view.get("options_enabled", false) or not view.get(category + "s_enabled", false):
			return ""
	elif action.id == "pair_study":
		if not view.get("pairs_enabled", false):
			return ""
		category = "study"
	elif action.id in ["rescue_study", "finish_study", "joint_study"]:
		if not view.get("specialties_enabled", false):
			return ""
		category = "study"
	elif action.id in ["infirmary", "mend", "medic"]:
		if not view.get("support_enabled", false):
			return ""
		category = action.category
	elif index >= 0:
		category = action.get("category", CATEGORIES[index >> 2])
	else:
		return ""
	return category if category in CATEGORIES else ""


func begin_refresh() -> void:
	_live_scroll = _detail.get_v_scroll_bar().value
	_pending = true
	_offer = {}
	_render("Обновляем условия…")
	_detail.get_v_scroll_bar().value = _live_scroll


func refresh_live(home: Dictionary, view: Dictionary) -> void:
	var previous := _previous_node
	var offsets := _comparisons.map(func(panel): return panel.get_v_scroll_bar().value)
	present(view, home, selected, _destination, _study.visible)
	if _actions.has(previous):
		_previous_node = previous
		_render(view.get("message",""))
	_detail.get_v_scroll_bar().value = _live_scroll
	for i in _comparisons.size():
		_comparisons[i].get_v_scroll_bar().value = offsets[i]


func present(view: Dictionary, account: Dictionary, target: String, destination := "К развитию", study := false) -> void:
	_restore_controls()
	_study.set_active(study)
	_destination = destination
	_direct = false
	_group_origin = ""
	_view = view
	_account = account
	_drill_link.tooltip_text = ""
	_pending = false
	_refresh = false
	_who = view.get("hero_name", account.get("hero_name", ""))
	_current = view.skills
	_tree.hide()
	_enabled = view.get("focus_enabled", false)
	_tracking = view.get("contribution_enabled", false)
	_focus = view.focus if _enabled and view.get("focus") is Dictionary else {}
	_suggested = str(view.skills.get("suggested_id") if view.skills.get("suggested_id") != null else "")
	_previous_node = ""
	heroes.present(account)
	if not heroes.current.is_empty() and heroes.current.id == view.get("hero_id"):
		_who = heroes.Portrait.display_name(heroes.current, account.heroes)
	var role: Variant = heroes.current.get("role") if view.get("hero_id") == heroes.current.get("id") else null
	_badge.present(role.get("id") if role is Dictionary else null)
	_role.text = role.get("title","") if role is Dictionary else ""
	_membership.text = role.get("guild_role","") if role is Dictionary else ""
	_actions.clear()
	_groups.clear()
	for category in CATEGORIES:
		_groups[category] = []
	for action in view.skills.actions:
		var category := category_for(view, action)
		if category.is_empty():
			continue
		_actions[action.id] = action
		_groups[category].append(action.id)
	selected = target if _actions.has(target) else "training"
	_offer = view.skill_offer if view.get("skill_offer") is Dictionary else {}
	var rejected := false
	if _offer.is_empty():
		_reaction = {}
	elif selected in REACTIONS or not _reaction.is_empty() or _offer.get("id") in REACTIONS:
		if not reaction_matches(account):
			_offer = {}
			_reaction = {}
			view.erase("skill_offer")
			rejected = true
			_refresh = true
	_prepare_follow_up(view)
	if view.get("follow_up") is Dictionary and view.follow_up.hero_id == _hero_id and not view.follow_up.reason.is_empty():
		view.message = view.get("message", "") + " " + view.follow_up.reason
	_balance.text = "Золото  %s     •     Металл  %s" % [account.gold, account.metal]
	_balance.tooltip_text = _balance.text
	_category = _group_of(selected)
	_pairs_enabled = Specialties.available(view)
	pairs_button.visible = _pairs_enabled
	var sets: Array = view.get("loadouts", [])
	for i in _comparisons.size():
		var lines := PackedStringArray()
		if i < sets.size():
			var preset: Dictionary = sets[i]
			lines.append("%d · %s" % [i + 1, preset.name])
			if not preset.skills.is_empty():
				lines.append(preset.skills)
			if pairs_button.visible:
				lines.append(Specialties.caption(preset.get("pair", "none")))
			if view.get("specialties_enabled", false):
				lines.append(preset.get("specialization", ""))
			for item in preset.items:
				if item not in ["", "—"]:
					lines.append(item)
		_comparisons[i].text = "\n".join(lines)
		_comparisons[i].scroll_to_line(0)
	var m: Dictionary = view.skills.mastery
	var limit := "до +3 за приём" if view.get("reserves_enabled", false) else "до +3 за зал"
	_mastery.text = "Владение · %s     Обычный удар %s    Мощный %s" % [limit,m.basic,m.power_strike]
	show()
	_render("Герой или реакция изменились. Обновите выбор." if rejected else view.get("message", ""))
	if _offer.is_empty():
		_choices[_groups[CATEGORIES[_category]].find(selected)].grab_focus()
	else:
		_preview.grab_focus()


func _prepare_follow_up(view: Dictionary) -> void:
	_anchor = selected
	_hero_id = view.get("hero_id", "")
	for button in _steps.get_children():
		_steps.remove_child(button)
		button.queue_free()
	_follow.scroll_horizontal = 0
	if _hero_id.is_empty() or not _offer.is_empty():
		return
	for row in FollowUp.rows(view, _actions):
		var button := Button.new()
		button.text = row.title
		button.custom_minimum_size = Vector2(294, 44)
		button.add_theme_font_size_override("font_size", 16)
		if row.kind == "save":
			button.tooltip_text = row.save.name + " · " + row.save.before_skills + " → " + row.save.after_skills
		button.pressed.connect(_follow_action.bind(button, row))
		_steps.add_child(button)


func _follow_action(button: Button, row: Dictionary) -> void:
	if _pending or _refresh or not button.is_visible_in_tree() or selected != _anchor:
		return
	if row.kind == "skill":
		var action: Dictionary = _actions[row.id]
		if action.available and not action.selected and not action.key.is_empty():
			selected = row.id
			_category = _group_of(selected)
			_send({"op":"skill_preview", "key":action.key})
	elif row.kind == "pair":
		pair_review.emit(row.preset, row.id)
	else:
		_pending = true
		_render("")
		open_follow_up(_hero_id,selected,row)


func open_follow_up(hero: String, action: String, row: Dictionary) -> void:
	var goal := {"hero_id":hero, "id":action, "title":row.title, "selected":true,
		"context":{"preset":row.preset}, "item_id":"", "kind":"specialize" if row.kind == "specialization" else "save",
		"follow":row}
	if row.kind == "specialization":
		goal.path_id = row.id
	travel.emit("gear" if row.kind == "save" else "forge", goal)


func _option_lines(action: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var category: String = action.get("category", "")
	if category in ["reserve", "reaction"]:
		var active_id := category + "_" + str(_current.get(category, "none"))
		if _actions.has(active_id):
			lines.append("Сейчас · " + _actions[active_id].title)
		if category == "reserve" and selected != "reserve_none":
			lines.append("Сначала проверяются мощный и основной приёмы. Резерв заменяет обычный удар раз за зал. Отмена замаха не возвращает резерв. Полезный резервный приём даёт до +1 владения отдельно.")
		elif selected == "reaction_assault":
			lines.append("Нужны хотя бы три живые цели при выборе. Из оставшихся противников герой выбирает цель с наименьшим здоровьем.")
		elif selected == "reaction_defense":
			lines.append("При обходе союзника нужен оставшийся заряд. Он расходуется на фактическую защиту, дополнительного заряда нет.")
		lines.append("Выбор относится к герою. Чтобы сохранить его в одном из двух наборов, выберите «Сохранить / сменить набор».")
	return lines


func _render(message: String) -> void:
	pairs_button.visible = _pairs_enabled
	var reviewing := not _offer.is_empty()
	for i in _tabs.size():
		_tabs[i].visible = not _groups[CATEGORIES[i]].is_empty()
		_tabs[i].set_pressed_no_signal(_category == i)
		_tabs[i].disabled = reviewing or _pending
	for arrow in _arrows:
		arrow.disabled = reviewing or _pending
	var ids: Array = _groups[CATEGORIES[_category]]
	for i in _choices.size():
		var choice := _choices[i]
		choice.visible = i < ids.size()
		if not choice.visible:
			continue
		var entry: Dictionary = _actions[ids[i]]
		var available: bool = entry.selected or not entry.key.is_empty()
		Marks.show_in(_marks[i], entry.id, available)
		choice.text = "            " + ("✓ " if entry.selected else "") + entry.title
		choice.tooltip_text = entry.title + "\n" + (entry.reason if not available else entry.effect)
		choice.disabled = reviewing or _pending
		choice.set_pressed_no_signal(selected == entry.id)
		choice.modulate = GOLD if selected == entry.id else Color.WHITE
	var action: Dictionary = _actions[selected]
	_mastery.text = _mastery.text.get_slice("\n",0)
	var move: String = BASE_MOVE.get(selected, selected)
	_drill_link.visible = move == "sweep" and _current.get("secondary") == "sweep" and _current.get("training") == true and (
		_current.get("guild_drill") is bool and _actions.has_all(["guild_drill","assault","brace_hit","sweep"]) and heroes.current.get("id") == _hero_id)
	_drill_link.disabled = reviewing or _pending or _refresh
	_mastery.size.y = 42 if _drill_link.visible else 93
	if _drill_link.visible:
		_drill_link.text = "Ветвь Размаха" + (" · владение " + _current.mastery.sweep if _current.mastery.get("sweep") is String else "")
	elif BRANCHES.has(move) and _actions.has(move) and _current.mastery.has(move):
		_mastery.text += "\n%s  %s / 12    →    %s" % [_actions[move].title, _current.mastery[move], BRANCHES[move]]
	var shown: Dictionary = _offer if reviewing else action
	var cost := "Бесплатно" if int(shown.gold) + int(shown.metal) == 0 else (
		"Золото  %d     Металл  %d" % [int(shown.gold), int(shown.metal)])
	var lines := PackedStringArray([shown.title])
	if not _who.is_empty():
		lines[0] = _who + " · " + lines[0]
	if reviewing and _offer.get("id") in ["cover","mend"] and _offer.id == selected and _offer.get("hero_id") == _hero_id:
		var old: String = _current.get("secondary","")
		if _actions.has(old) and old != selected:
			lines.append("Основной приём · %s → %s" % [_actions[old].title, shown.title])
		for field in ["reserve","reaction"]:
			var option: String = _current.get(field,"none")
			var key: String = field + "_" + option
			if option != "none" and _actions.has(key):
				lines.append(("Снимется резерв · " if field == "reserve" else "Снимется реакция · ") + _actions[key].title)
	var resource: Dictionary = action.get("resource_source", {})
	var show_source: bool = not reviewing and not action.selected and not _refresh
	var detailed_source: bool = show_source and resource.get("missing_after") is Dictionary
	if detailed_source:
		lines.append("Цена    " + cost)
		lines.append(preload("res://r02/progress/path_panel.gd").source_summary(resource))
	lines.append(action.condition)
	lines.append(shown.effect)
	if not detailed_source:
		lines.append("Цена    " + cost)
	lines.append_array(_option_lines(action))
	if selected == "defense" and action.selected and not Personal.defense_choice(_view).is_empty():
		lines.append("Сейчас оба заряда остаются герою." if _current.reaction == "none"
			else "Раз за зал один оставшийся заряд может защитить союзника от обхода. В одиночку оба остаются герою.")
	if _enabled:
		var needs := Research.links(action, _actions)
		var unlocks := Research.opens(selected, _actions)
		if not needs.is_empty() and not action.condition.to_lower().contains(needs.to_lower()):
			lines.append("Условия · " + needs)
		if not unlocks.is_empty():
			lines.append("Открывает путь к · " + unlocks)
		if not _focus.is_empty():
			lines.insert(0, "◆ Цель · %s · %s" % [_focus.title, Research.caption(_focus)])
		elif _suggested == selected:
			lines.insert(0, "Доступно для текущего набора")
	if BRANCHES.has(selected) and not _current.mastery.has(selected):
		lines.append("Следующая ветвь    " + BRANCHES[selected])
	if int(action.missing_gold) + int(action.missing_metal) > 0:
		lines.append("Не хватает    золото %d    металл %d" % [int(action.missing_gold), int(action.missing_metal)])
	if show_source:
		if not resource.get("missing_after") is Dictionary and not action.condition.contains(action.source):
			lines.append("Источник    " + action.source)
		var loot := PackedStringArray()
		for item in resource.get("loot", []):
			loot.append("%s · %s%%" % [item.name, item.percent])
		if not loot.is_empty():
			lines.append("За победу · " + ", ".join(loot))
	_distribution(lines, reviewing)
	var compact := detailed_source or _groups_on_map[0].visible
	_detail.text = ("\n" if compact else "\n\n").join(lines)
	_detail.scroll_to_line(0)
	_follow.visible = selected == _anchor and _steps.get_child_count() > 0 and not reviewing and not _pending and not _refresh
	_notice.size.y = 42 if _follow.visible else 100
	_notice.text = message if not message.is_empty() else str(action.reason)
	if reviewing:
		_notice.text = "Применить этот выбор?" if int(shown.gold) == 0 else "Списать указанную цену из казны гильдии?"
		if action.has("founder_line"):
			_notice.text = action.founder_line + "\n" + _notice.text
			if action.get("role_after") is Dictionary:
				_badge.present(action.role_after.id)
				_role.text = action.role_after.title
				_membership.text = "Примерка"
	_map.text = "Повторить путь → Карта" if action.selected else "Источник → Карта"
	var source: Dictionary = action.get("resource_source", {})
	if _enabled:
		match source.get("kind"):
			"node": _map.text = "Перейти к условию"
			"salvage": _map.text = "Проверить разбор"
			"none": _map.text = "Карта"
	_overview.visible = _enabled
	_overview.disabled = reviewing or _pending
	_pin.visible = _enabled and not reviewing and (action.get("focusable", false) or selected == _focus.get("id"))
	_pin.disabled = _pending
	_pin.text = "Снять цель" if selected == _focus.get("id") else ("Заменить цель" if not _focus.is_empty() else "Выбрать целью")
	heroes.disabled = reviewing or _pending
	_map.disabled = reviewing or _pending
	_sets.disabled = reviewing or _pending
	pairs_button.disabled = reviewing or _pending
	_back.disabled = _pending
	_back.visible = not reviewing
	var destination := _destination
	if not _previous_node.is_empty():
		destination = "К предыдущему умению"
	elif not _group_origin.is_empty():
		destination = "К узлу гильдии"
	_back.tooltip_text = destination + " · Esc"
	_back.accessibility_name = _back.tooltip_text
	_preview.text = "Отмена · Esc" if reviewing else "Проверить выбор"
	_commit.text = "Открыть первые умения" if selected == "training" else "Подтвердить"
	if _refresh:
		_preview.text = "Обновить выбор"
	_preview.disabled = _pending or (not reviewing and not _refresh and action.key.is_empty())
	if not reviewing and not _refresh:
		var next := Personal.defense_choice(_view) if selected == "defense" and action.selected else ""
		if not next.is_empty() and not Personal.reaction_address(_view,_account,next).is_empty():
			_preview.text = "Оба себе · бесплатно" if next == "reaction_none" else "Реакция · бесплатно"
			_preview.disabled = _pending
		elif selected in REACTIONS and Personal.reaction_address(_view,_account,selected).is_empty():
			_preview.disabled = true
	_commit.visible = reviewing
	_commit.disabled = _pending or not reviewing
	if _study.visible:
		_study.present(self, cost)
		arrange_study()


func arrange_study() -> void:
	if not _study.visible or not is_visible_in_tree() or _actions.is_empty():
		return
	var area: Vector2 = get_parent().size
	if area.x <= 0 or area.y <= 0:
		return
	var width := clampf(roundf(720.0 * area.x / area.y), 740, 1280)
	pivot_offset = size / 2
	scale = Vector2.ONE * minf(area.x / width, area.y / 720)
	_study.arrange(self, width, clampf(1.0 / scale.x, 1.0, 1.25))


func _distribution(lines: PackedStringArray, reviewing: bool) -> void:
	for sign in _signs:
		sign.clear()
	for button in _groups_on_map:
		button.hide()
	_detail.size.y = 408
	if reviewing or selected != _focus.get("id") or not _focus.get("distribution") is Dictionary:
		return
	var plan: Dictionary = _focus.distribution
	if _tracking and _focus.get("contribution") is Dictionary:
		lines.insert(1, "\n".join(Contribution.totals(_focus.contribution)))
	if plan.groups.size() != 2:
		if not plan.reason.is_empty() and not _focus.get("funded", false):
			lines.append("Два отряда · " + plan.reason)
		return
	_detail.size.y = 342
	var description := PackedStringArray(["Два отряда · отправка по одному",plan.text])
	for i in 2:
		var group: Dictionary = plan.groups[i]
		var ready: bool = not _tracking or not group.get("group_key", "").is_empty()
		var sign := _signs[i]
		var seats := PackedStringArray()
		for place in group.slots.size():
			if group.slots[place] != "":
				seats.append("место %d · №%s" % [place + 1,group.slots[place]])
		var caption := "%d. %s · %s" % [i + 1, preload("res://r02/map/navigator.gd").titled(group), ", ".join(seats)]
		if ready and sign.preview(group):
			caption += " · " + sign.caption
		if ready and group.get("danger") is String and not group.danger.is_empty():
			caption += "\n" + group.danger
		if not group.repeat_reason.is_empty():
			caption += "\n" + ("Повтор · " if ready else "") + group.repeat_reason
		description.append(caption)
		var button := _groups_on_map[i]
		button.text = "Отряд %d → карта" % (i + 1) if ready else "Отряд %d недоступен" % (i + 1)
		button.tooltip_text = caption + "\n" + ", ".join(group.names) + ". Отправка отдельно."
		button.accessibility_description = button.tooltip_text
		button.disabled = _pending or _refresh or not ready
		button.show()
	description.append("Пути подобраны по нехватке золота. Силу отрядов проверьте на карте.")
	if _tracking:
		description.append("При отправке с тем же составом и маршрутом учтём вклад в цель. Места можно поменять.")
	lines.insert(1, "\n".join(description))


func _draft_group(index: int) -> void:
	if _pending or not _groups_on_map[index].is_visible_in_tree() or _groups_on_map[index].disabled:
		return
	if _refresh or (_tracking and (not Research.has_pair(_focus,selected) or _focus.distribution.groups[index].get("group_key","").is_empty())):
		return
	var group: Dictionary = _focus.distribution.groups[index]
	var context := {}
	if _group_origin == selected:
		context = {"guild_hero":_hero_id,"direct_entry":_direct,"group_index":index}
	_pending = true
	_render("")
	travel.emit("map", {"context":context,"id":selected, "title":_focus.title, "gold":int(_focus.cost.gold),
		"metal":int(_focus.cost.metal), "selected":false, "source_route":group.route_id,
		"source_difficulty":group.difficulty, "distribution":Contribution.snapshot(_focus.distribution), "group":index, "track_group":_tracking})


func _open_tree(direct := false, message := "") -> void:
	if _pending or not _enabled:
		return
	_group_origin = ""
	_direct = direct
	for node in get_children():
		if node != _tree and node is Control and node.visible:
			_hidden.append(node)
			node.hide()
	_tree.open(_actions, _focus, selected, _account, not _offer.is_empty(),message)
	if _refresh or (not _offer.is_empty() and not _matches_review()):
		_tree.invalidate("Условия изменились. Обновите выбор.")


func _restore_controls() -> void:
	_tree.hide()
	for node in _hidden:
		node.show()
	_hidden.clear()


func _show_card(id: String, preferred := 0) -> void:
	_restore_controls()
	_category = _group_of(id)
	_group_origin = id if preferred in [0,1] and _tracking and Research.has_pair(_focus,id) else ""
	_select(id)
	if not _group_origin.is_empty():
		for index in [preferred,1-preferred]:
			var button := _groups_on_map[index]
			if button.visible and not button.disabled:
				button.grab_focus()
				return
	_choices[_groups[CATEGORIES[_category]].find(id)].grab_focus()


func _leave_guild_tree(id: String) -> void:
	if _direct:
		_restore_controls()
		hide()
		closed.emit()
	else:
		_show_card(id,-1)


func matches_card(view: Dictionary, account: Dictionary) -> bool:
	var offer: Dictionary = view.skill_offer
	if not _pending or view.get("hero_id") != _hero_id or account.get("hero_id") != _hero_id \
			or offer.get("hero_id", _hero_id) != _hero_id or offer.get("id", selected) != selected \
			or offer.get("key","").is_empty() or account.get("campaign_id") != _account.get("campaign_id") \
			or account.get("revision") != _account.get("revision") or [account.gold,account.metal] != [_account.gold,_account.metal]:
		return false
	for row in view.skills.actions:
		if row.id != selected:
			continue
		for field in ["title","gold","metal","effect"]:
			if offer.get(field) != row.get(field) or offer.get(field) != _actions[selected].get(field):
				return false
		return row.available and not row.selected and row.reason.is_empty() and not row.key.is_empty()
	return false


func _matches_review() -> bool:
	if _reviewed.get("id") != selected or _reviewed.get("hero") != _hero_id or _account.get("hero_id") != _hero_id:
		return false
	if _reviewed.get("campaign") != _account.get("campaign_id") or _reviewed.get("revision") != _account.get("revision"):
		return false
	if _reviewed.have != [_account.gold,_account.metal] or _offer.get("key","").is_empty():
		return false
	var action: Dictionary = _actions[selected]
	for field in ["title","gold","metal","effect"]:
		if _offer.get(field) != _reviewed.row.get(field) or _offer.get(field) != action.get(field):
			return false
	return action.available and not action.selected and action.reason.is_empty() and not action.key.is_empty()


func _guild_action(id: String, kind: String) -> void:
	if _pending or not _actions.has(id):
		return
	selected = id
	var row: Dictionary = _actions[id]
	var source := Research.source_for(row,_focus)
	var context := {"guild_hero":_hero_id, "direct_entry":_direct}
	var command := {"op":"progress"}
	match kind:
		"bonus":
			_restore_controls()
			hide()
			bonuses_requested.emit()
			return
		"pin":
			command = {"op":"set_focus","id":"" if _focus.get("id") == id else id}
		"skill_preview":
			if row.available and not row.selected and row.reason.is_empty() and not row.key.is_empty():
				_reviewed = {"id":id,"hero":_hero_id,"campaign":_account.get("campaign_id"),
					"revision":_account.get("revision"),"have":[_account.gold,_account.metal],"row":row.duplicate(true)}
				command = {"op":"skill_preview","key":row.key}
		"confirm":
			if not _matches_review():
				_tree.invalidate("Изменились герой или цена. Обновите выбор.")
				return
			command = {"op":"confirm","key":_offer.key}
			_reviewed = {}
		"salvage":
			_pending = true
			travel.emit("salvage",{"id":id,"item_id":source.item_id,"metal":int(source.metal),"direct":true,
				"have":{"gold":_account.gold,"metal":_account.metal},"context":context})
			return
		"map":
			_pending = true
			travel.emit("map",{"id":id,"title":row.title,"gold":int(row.gold),"metal":int(row.metal),
				"selected":row.selected,"source_route":source.route_id,"source_difficulty":source.difficulty,"context":context})
			return
	if kind != "skill_preview":
		_reviewed = {}
	_pending = true
	requested.emit(command)


func _jump(id: String) -> void:
	for node in get_children():
		if node != _tree and node != _study and node is Control:
			node.show()
	heroes.visible = not heroes.current.is_empty()
	_category = _group_of(id)
	_select(id)
	_choices[_groups[CATEGORIES[_category]].find(id)].grab_focus()


func _set_focus() -> void:
	if _pin.visible and not _pending:
		_send({"op":"set_focus", "id":"" if _focus.get("id") == selected else selected})


func _source() -> void:
	var source: Dictionary = _actions[selected].get("resource_source", {})
	if _enabled and source.get("kind") == "node" and _actions.has(source.id):
		_previous_node = selected
		_jump(source.id)
	elif _enabled and source.get("kind") == "salvage":
		_pending = true
		_render("")
		travel.emit("salvage", {"id":selected, "item_id":source.item_id})
	else:
		_travel("map")


func _group_of(id: String) -> int:
	for i in CATEGORIES.size():
		if id in _groups[CATEGORIES[i]]:
			return i
	return 0


func _turn(step: int) -> void:
	for distance in range(1, CATEGORIES.size() + 1):
		var next := posmod(_category + step * distance, CATEGORIES.size())
		if not _groups[CATEGORIES[next]].is_empty():
			_open(next)
			return


func _open(index: int) -> void:
	if _pending or not _offer.is_empty():
		return
	if index == _category:
		_tabs[index].set_pressed_no_signal(true)
		return
	_category = index
	var ids: Array = _groups[CATEGORIES[index]]
	for id in ids:
		if _actions[id].selected:
			_select(id)
			return
	_select(ids[0])


func _choose(index: int) -> void:
	_select(_groups[CATEGORIES[_category]][index])


func _select(id: String) -> void:
	if not _pending and _offer.is_empty():
		if id != _group_origin:
			_group_origin = ""
		selected = id
		_render("")


func accepts_request(request: Dictionary, account: Dictionary) -> bool:
	if not visible or selected not in REACTIONS:
		return true
	if not _pending or _reaction.is_empty() or _reaction != Personal.reaction_address(_view,account,selected):
		return false
	if request.op == "confirm":
		return reaction_matches(account) and request.key == _offer.key
	return _offer.is_empty() and request.key == _actions[selected].key


func reaction_matches(account: Dictionary) -> bool:
	return (not _reaction.is_empty() and _reaction == Personal.reaction_address(_view,account,selected)
		and _offer.get("id") == selected and _offer.get("hero_id") == _reaction.hero_id
		and _offer.get("title") == _reaction.title and _offer.get("effect") == _reaction.effect
		and Personal.free_choice(_offer))


func _review() -> void:
	if _pending or _preview.disabled:
		return
	if _refresh:
		_send({"op":"progress"})
	elif not _offer.is_empty():
		leave()
	else:
		if selected == "defense" and _actions[selected].selected:
			var next := Personal.defense_choice(_view)
			if next.is_empty() or Personal.reaction_address(_view,_account,next).is_empty():
				return
			_category = _group_of(next)
			selected = next
		if selected in REACTIONS:
			_reaction = Personal.reaction_address(_view,_account,selected)
			if _reaction.is_empty():
				show_error("Условия изменились. Обновите выбор.")
				return
		_send({"op":"skill_preview", "key":_actions[selected].key})


func _confirm() -> void:
	if _pending or _commit.disabled:
		return
	if selected in REACTIONS and not reaction_matches(_account):
		show_error("Условия изменились. Обновите выбор.")
		return
	if not _offer.is_empty():
		_send({"op":"confirm", "key":_offer.key})


func _send(request: Dictionary) -> void:
	if _pending:
		return
	_pending = true
	_render("")
	requested.emit(request)


func _travel(destination: String) -> void:
	if _pending or not _offer.is_empty():
		return
	_pending = true
	_render("")
	var action: Dictionary = _actions[selected]
	travel.emit(destination, {"id":selected, "title":action.title, "gold":int(action.gold),
		"metal":int(action.metal), "selected":action.selected,
		"source_route":action.get("source_route"), "source_difficulty":action.get("source_difficulty")})


func leave() -> void:
	if _tree.visible:
		_tree.leave()
		return
	if _pending:
		return
	if _offer.is_empty() and not _previous_node.is_empty():
		var id := _previous_node
		_previous_node = ""
		_jump(id)
	elif _offer.is_empty() and not _group_origin.is_empty():
		_group_origin = ""
		_open_tree(_direct)
		if _tree._card.visible:
			_tree._card.grab_focus()
	elif _offer.is_empty():
		hide()
		closed.emit()
	else:
		_send({"op":"progress"})


func show_error(message: String) -> void:
	_reaction = {}
	_pending = false
	_offer = {}
	_refresh = true
	_actions[selected].key = ""
	if _tree.visible:
		_tree.invalidate(message)
		return
	_render(message)
	_back.grab_focus()
