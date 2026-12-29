extends Control

const UI := preload("res://studio/design/ui.gd")

signal requested(request: Dictionary)
signal closed()
signal details()
signal schools_requested()
signal guild_requested()
signal battle_requested()
signal circle_requested()
signal tree(id: String)
signal save_requested(hero: String, action: String, row: Dictionary)

const Interface := preload("res://r02/insignia/interface.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
const Personal := preload("res://r02/progress/personal.gd")
const Badge := preload("res://r02/insignia/role.gd")
const FollowUp := preload("res://r02/progress/follow_up.gd")
const IDS := ["sweep","brace_hit"]
const MOVES := [preload("res://r02/insignia/sweep.svg"),preload("res://r02/insignia/brace_hit.svg")]
var heroes := preload("res://r02/hero_picker.gd").new()
var _portrait := Portrait.new(false,true)
var _cards: Array[Button] = []
var _badges: Array[Control] = []
var _titles: Array[Label] = []
var _effects: Array[Label] = []
var _states: Array[Label] = []
var _heading: Label
var _role_line: Label
var _narrow := false
var _zoom := 1.0
var _mission: Label
var _cash: Label
var _note: Label
var _cost: Label
var _apply: Button
var _cancel: Button
var _all: Button
var _other: Button
var _schools: Button
var schools_enabled := false
var _guild: Button
var _battle: Button
var _circle: Button
var _back: Button
var _save: Button
var _hero := ""
var _account := {}
var _actions := {}
var _offer := {}
var _record := {}
var _saved_move := ""
var _branch := ""
var _selected := ""
var _pending := false
var _stale := false
var _training := false
var _busy := ""
var _preview_id := ""
var _drill := preload("res://r02/insignia/drill.gd").new()
var _branch_link: Button
var _view := {}
var _studying := false
var _paid := false
var _return_move := ""
var _return_skill := ""
var _preview_balance := []
var _follow_missing := false


func _ready() -> void:
	_back = _button("Назад", leave, "back")
	_heading = _label("Развитие", "title")
	heroes.mount(self, Rect2(), "progress")
	heroes.requested.connect(_send)
	_cash = _label("", "body")
	_role_line = _label("", "body")
	_role_line.add_theme_color_override("font_color", UI.GOLD)
	add_child(_portrait)
	_mission = _label("", "title")
	for i in 2:
		var b := _button("", _choose.bind(i))
		b.toggle_mode = true
		b.draw.connect(_card_face.bind(i))
		_cards.append(b)
		var badge := Badge.new()
		add_child(badge)
		_badges.append(badge)
		_titles.append(_label("", "title"))
		_effects.append(_label("", "body"))
		_effects[i].vertical_alignment = VERTICAL_ALIGNMENT_TOP
		_states.append(_label("", "note"))
		_states[i].vertical_alignment = VERTICAL_ALIGNMENT_TOP
	add_child(_drill)
	_drill.inspected.connect(_inspect)
	_drill.requested.connect(_review_node)
	_branch_link = _button("Ветвь Размаха", open_drill)
	_cost = _label("", "body")
	_note = _label("", "body")
	_other = _button("Герой", details.emit)
	_other.icon = preload("res://r02/progress/seal.svg")
	_other.expand_icon = true
	_other.add_theme_constant_override("icon_max_width", 32)
	_other.add_theme_color_override("font_color", UI.GOLD)
	_other.tooltip_text = "Уровень, опыт и личный бонус героя"
	_schools = _button("Школы", schools_requested.emit)
	_schools.tooltip_text = "Условия открытия и умения героя"
	_guild = _button("Гильдия", guild_requested.emit)
	_battle = _button("Боевой набор", battle_requested.emit, "selected")
	_circle = _button("Круг гильдии", circle_requested.emit, "selected")
	_all = _button("Все умения", _open_tree)
	_save = _button("", _save_second, "primary")
	_cancel = _button("Отмена · Esc", leave)
	_apply = _button("", _proceed, "primary")
	_apply.gui_input.connect(_protect_confirmation)


func _place(node: Control, x: float, y: float, w: float, h: float, px := 0) -> void:
	if px > 0:
		var points := roundi(px * _zoom)
		if node is Button and not node is OptionButton:
			var face := node.get_theme_font("font")
			var room := w - 16 - (36 if node.icon != null else 0)
			while points > 16 and face.get_string_size(node.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > room:
				points -= 1
		elif node == _cost:
			var face := node.get_theme_font("font")
			while points > 16 and face.get_multiline_string_size(_cost.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > w:
				points -= 1
		node.add_theme_font_size_override("font_size", points)
	node.position = Vector2(x, y)
	node.size = Vector2(w, h)


func arrange() -> void:
	if not is_visible_in_tree() or not is_node_ready():
		return
	var area: Vector2 = get_parent().size
	if area.x <= 0 or area.y <= 0:
		return
	var w := clampf(roundf(720.0 * area.x / area.y), 740, 1280)
	_narrow = w < 1150
	size = Vector2(w, 720)
	scale = Vector2.ONE * minf(area.x / w, area.y / 720)
	position = (area - size * scale.x) / 2
	_zoom = clampf(1.0 / scale.x, 1.0, 1.25)
	var pad := 20 if _narrow else 32
	_place(_back, pad, 14, 48, 48)
	_place(_heading, pad + 62, 12, 164, 52, 24)
	_place(_other, pad + 224, 13, 144, 50, 18)
	var menu_end := w - pad if _narrow else w - (254 if _circle.visible else 458)
	_place(_schools, pad + 380, 13, 110, 50, 18)
	var picker_left := pad + (502 if _schools.visible else 382)
	var circle_space := 180 if _circle.visible else 0
	_place(heroes, picker_left, 14, menu_end - picker_left - circle_space, 48, 16)
	if _circle.visible:
		_place(_circle, menu_end - 168, 13, 168, 50, 17)
	_cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _narrow else HORIZONTAL_ALIGNMENT_RIGHT
	_portrait.visible = not (_narrow and _studying)
	_role_line.visible = _narrow and not _studying and not _portrait._role.text.is_empty()
	_role_line.text = _portrait._current.text + "   ·   " + _portrait._role.text
	_portrait.size.y = 286 if _narrow else 450
	_portrait.scale = Vector2.ONE * (0.44 if _narrow else 1.0)
	_portrait.position = Vector2(pad, 88)
	_drill.position = Vector2((w - 704) / 2 if _narrow else w - 736, 76)
	var cash_left := pad if _studying else 248
	var cash_width := w - pad - cash_left if _narrow else w - pad - menu_end - 10
	var two_lines := _balance(cash_width)
	if _narrow:
		_place(_cash, cash_left, 454 if _studying else 78, cash_width, 52 if two_lines else 30, 16)
		_place(_mission, 248, 130 if two_lines else 108, w - 248 - pad, 60 if two_lines else 74, 18 if two_lines else 21)
		_place(_role_line, 248, 190 if two_lines else 182, w - 248 - pad, 28 if two_lines else 34, 16)
	else:
		_place(_cash, menu_end + 10, 12, cash_width, 52, 16)
		_place(_mission, 528, 82, w - 560, 82, 23)
	_cards_layout(w, pad)
	var cost_left := pad if _narrow else 528
	_place(_cost, cost_left, 486, w - pad - cost_left, 56, 17)
	_place(_note, pad, 542, w - 2*pad, 80, 16)
	_footer(w, pad)
	queue_redraw()


func _balance(width: float) -> bool:
	if not _account.has_all(["gold", "metal"]):
		return false
	var amounts := [_account.gold, _account.metal]
	var text := "В казне   ·   %s золота   ·   %s металла" % amounts
	var font := _cash.get_theme_font("font")
	var wrap := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(16 * _zoom)).x > width
	if wrap and _narrow and _studying:
		_cash.text = "Золото %s · Металл %s" % amounts
		return false
	_cash.text = "Золото  %s\nМеталл  %s" % amounts if wrap else text
	return wrap


func _cards_layout(w: float, pad: int) -> void:
	var left := pad if _narrow else 528
	var row := 222 if _narrow else 168
	var height := 478 - row
	var width := floorf((w - left - pad - 16) / 2)
	var title := 58 if _narrow else 74
	for i in 2:
		var x := left + i * (width + 16)
		_place(_cards[i], x, row, width, height)
		_place(_badges[i], x + 12, row + 9, title - 16, title - 16)
		_place(_titles[i], x + title + 6, row + 4, width - title - 16, title - 6, 20)
		_place(_effects[i], x + 14, row + title + 6, width - 28, height - title - 80, 16)
		_place(_states[i], x + 14, row + height - 68, width - 28, 64, 14)
		_cards[i].queue_redraw()


func _footer(w: float, pad: int) -> void:
	var end := w - pad
	var action := 269 if _narrow else 436
	for node in [_apply, _save]:
		_place(node, end - action, 646, action, 54, 18)
	_place(_cancel, pad, 646, 220, 54, 17)
	var x := pad
	var links := [_branch_link, _guild, _all, _battle]
	var space := w - 2 * pad - action
	var remaining := links.filter(func(node): return node.visible).size()
	for node in links:
		if not node.visible:
			continue
		var width := 116 if node == _guild else (156 if node == _all else 178)
		var available := space - (x - pad) - 10 * remaining
		var preferred := 0
		for other in links.slice(links.find(node)):
			if other.visible:
				preferred += 116 if other == _guild else (156 if other == _all else 178)
		width += mini(54, floori((available - preferred) / remaining))
		remaining -= 1
		_place(node, x, 646, width, 54, 16)
		x += width + 10


func _protect_confirmation(event: InputEvent) -> void:
	# Ответ с ценой может прийти между нажатиями одного двойного щелчка.
	if not _offer.is_empty() and event is InputEventMouseButton and event.pressed and event.double_click:
		_apply.accept_event()


func _card_face(i: int) -> void:
	var card := _cards[i]
	var selected: bool = _training and _selected == IDS[i] and not _stale and (_allowed(_actions[_selected]) or _recording())
	var tone := Color("78dabc") if i == 0 else Color("94ccee")
	var trim := Portrait.GOLD if selected else tone
	var w := card.size.x
	var h := card.size.y
	var top := 58 if _narrow else 74
	var bottom := h - 72
	card.draw_polygon(PackedVector2Array([Vector2(4,12),Vector2(w-5,4),Vector2(w-5,top),Vector2(4,top)]),
		PackedColorArray([Color(trim,0.27),Color(trim,0.04),Color(trim,0.01),Color(trim,0.13)]))
	for y in [top,bottom]:
		card.draw_line(Vector2(15,y),Vector2(w-15,y),Color(trim,0.55),1)
	if not _badges[i].visible:
		card.draw_texture_rect(MOVES[i],Rect2(12,9,top-16,top-16),false)
	if selected:
		card.draw_rect(Rect2(6,6,w-12,h-12),trim,false,2)


func _draw() -> void:
	var w := size.x
	draw_rect(Rect2(Vector2.ZERO, size), UI.DARK)
	draw_polygon(PackedVector2Array([Vector2(0,76),Vector2(w,76),Vector2(w,542),Vector2(0,542)]),
		PackedColorArray([Color("29414a"),UI.PANEL,UI.FIELD,UI.PANEL]))
	draw_line(Vector2(20,76),Vector2(w-20,76),UI.BRONZE,1)
	draw_line(Vector2(20,629),Vector2(w-20,629),UI.RULE,1)


func _button(caption: String, callback: Callable, kind := "secondary") -> Button:
	var b := Button.new()
	b.text = caption
	b.pressed.connect(callback)
	Interface.button(b,kind)
	add_child(b)
	return b


func _label(text: String, kind: String) -> Label:
	var label := Label.new()
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_text = true
	label.mouse_filter = MOUSE_FILTER_IGNORE
	Interface.label(label,kind)
	label.text = text
	add_child(label)
	return label


func clear() -> void:
	hide()
	_portrait.present({},"")
	_drill.present({})
	_view = {}
	_studying = false
	_return_skill = ""
	_preview_balance = []
	_follow_missing = false
	_hero = ""
	_account = {}
	_offer = {}
	_actions = {}
	_record = {}
	_saved_move = ""
	_preview_id = ""
	_selected = ""
	_pending = false


func present(view: Dictionary, account: Dictionary, training_entry := false) -> bool:
	var id: String = view.get("hero_id","")
	if id.is_empty() or account.get("hero_id") != id or not view.get("skills") is Dictionary:
		clear()
		return false
	var actions := {}
	for row in view.skills.get("actions",[]):
		actions[row.id] = row
	if not actions.has_all(["training","sweep","brace_hit"]) or not view.skills.get("training") is bool:
		clear()
		return false
	# Номер тёзки должен быть виден и в меню, и после Esc. Снимок двора не меняем.
	var picker := account.duplicate()
	var roster: Array = account.get("heroes",[])
	picker.heroes = []
	for person: Dictionary in roster:
		var option := person.duplicate()
		option.name = Portrait.display_name(person,roster)
		picker.heroes.append(option)
	heroes.present(picker)
	if heroes.current.is_empty():
		clear()
		return false
	var just_paid: bool = _hero == id and _studying and not _paid and view.skills.get("guild_drill") == true
	if _hero != id:
		_studying = false
		_return_skill = ""
		_preview_balance = []
		_follow_missing = false
		_drill.present({})
		_selected = ""
		_preview_id = ""
	_hero = id
	_account = account
	_view = view
	_paid = view.skills.get("guild_drill") == true
	_actions = actions
	_training = view.skills.training
	_busy = heroes.current.get("busy_reason","")
	_pending = false
	_stale = false
	_record = {}
	_saved_move = view.skills.get("secondary","")
	var branch: Dictionary = actions.get(view.skills.get("branch",""),{})
	_branch = branch.title if branch.get("category") == "branch" and branch.get("selected") == true else ""
	_offer = {}
	var follow: Variant = view.get("follow_up")
	var choices := []
	var branch_ready := false
	if follow is Dictionary and follow.get("hero_id") == id:
		for row in FollowUp.rows(view,actions):
			if row.kind == "skill" and row.id == "assault" and follow.research_id == "guild_drill":
				branch_ready = true
			elif row.kind == "skill" and row.id in IDS:
				choices.append(row.id)
			elif row.kind == "save" and row.preset == 1 and _saved_move in IDS and actions[_saved_move].selected:
				_record = row
		if follow.get("research_id") == "training":
			for move in IDS:
				if move not in choices:
					_actions[move] = actions[move].duplicate()
					_actions[move].key = ""
	if _studying and not _has_drill():
		_studying = false
		_drill.present({})
	var following: bool = just_paid or (follow is Dictionary and follow.get("research_id") == "guild_drill")
	_follow_missing = following and not branch_ready
	if _studying:
		if following:
			_selected = "assault"
		_drill.present(view)
	elif not _training:
		_selected = "training"
	elif not choices.is_empty():
		_selected = choices[0]
	elif not _record.is_empty() and _busy.is_empty():
		_selected = _saved_move
	elif _selected not in IDS or _actions[_selected].selected:
		_selected = "brace_hit" if actions.sweep.selected else "sweep"
	if view.get("skill_offer") is Dictionary:
		# Вход из итога уже проходит через skill_preview в Studio.
		var direct: bool = training_entry and _selected == "training" and _preview_id.is_empty()
		var exact := not _studying or (_preview_balance == [account.gold,account.metal] and _can_review(_selected))
		if exact and (direct or _preview_id == _selected) and _matches(view.skill_offer,actions[_selected]):
			_offer = view.skill_offer
		else:
			_stale = true
	_preview_id = ""
	if _offer.is_empty():
		_preview_balance = []
	show()
	_render(view.get("message",""))
	focus_first()
	return true


func _matches(offer: Dictionary, action: Dictionary) -> bool:
	if not _allowed(action) or not offer.get("key") is String or offer.key.is_empty():
		return false
	for field in ["title","effect","gold","metal"]:
		if not offer.has(field) or offer[field] != action.get(field):
			return false
	return true


func _allowed(row: Dictionary) -> bool:
	return _busy.is_empty() and row.available and not row.selected and not row.key.is_empty()


func _recording() -> bool:
	return _training and not _record.is_empty() and _selected == _saved_move and _busy.is_empty() \
		and not _pending and not _stale and _offer.is_empty()


func _price(action: Dictionary) -> String:
	var gold := int(action.gold)
	var metal := int(action.metal)
	if gold == 0 and metal == 0:
		return "Смена бесплатна" if _training else "Бесплатно"
	var price := "Цена   ·   %d золота   ·   %d металла" % [gold,metal]
	if _stale or not _allowed(action):
		return price
	var purse := _remaining(str(_account.get("gold","")), gold)
	var stock := _remaining(str(_account.get("metal","")), metal)
	if purse.is_empty() or stock.is_empty():
		return price
	return price + "\nОстанется   ·   %s золота   ·   %s металла" % [purse, stock]


# Остаток u64 приходит десятичной строкой. Полное число может не поместиться в int Godot.
static func _remaining(amount: String, cost: int) -> String:
	if amount.is_empty() or amount.length() > 20 or cost < 0 or (amount.length() > 1 and amount[0] == "0"):
		return ""
	var result := ""
	for i in range(amount.length() - 1, -1, -1):
		var digit := amount.unicode_at(i) - 48
		if digit < 0 or digit > 9:
			return ""
		digit -= cost % 10
		@warning_ignore("integer_division")
		cost /= 10
		if digit < 0:
			digit += 10
			cost += 1
		result = str(digit) + result
	if cost > 0:
		return ""
	result = result.lstrip("0")
	return "0" if result.is_empty() else result


func _comparison() -> String:
	if not _training:
		return "Откроются два приёма и два пассивных умения.\nОплата один раз для всей гильдии. Для каждого героя\nможно бесплатно составить свой набор из пяти умений."
	var before: Dictionary = _actions.get(_saved_move,{})
	var change := "Займёт место в боевом наборе"
	if before.get("selected") == true and before.get("category") == "secondary":
		change = "Заменит приём «%s»" % before.title
	return change + ". Запись в набор — отдельное действие."


func _has_drill() -> bool:
	return _training and _actions.has_all(["guild_drill","assault"]) \
		and _view.skills.get("guild_drill") is bool and Personal.has_sweep(_view.skills)


func open_drill(source := "") -> void:
	if _pending or _stale or _studying or not _offer.is_empty() or not _has_drill():
		return
	_return_skill = source
	_return_move = _selected
	_studying = true
	_selected = "assault" if _paid else "guild_drill"
	_drill.present(_view)
	_render("")
	focus_first()


func _inspect(id: String) -> void:
	if not _studying or _pending or _stale or not _offer.is_empty() or id == _selected:
		return
	_selected = id
	_render("")


func _can_review(id: String) -> bool:
	if id != ("assault" if _paid else "guild_drill") or (_paid and _follow_missing):
		return false
	var action: Dictionary = _actions[id]
	return _allowed(action) and action.get("reason","").is_empty() and (
		not _paid or (action.gold == 0 and action.metal == 0 and _view.skills.get("branch") != "assault"))


func _review_node(id: String) -> void:
	if not _studying or _pending or _stale or not _offer.is_empty() or not _can_review(id):
		return
	_inspect(id)
	_proceed()


func _render_drill(message: String, reviewing: bool, locked: bool) -> void:
	var action: Dictionary = _actions[_selected]
	var guild := _selected == "guild_drill"
	var examining := _selected == "sweep"
	var allowed := _can_review(_selected)
	for node in [_drill.guild,_drill.mastery,_drill.result]:
		node.disabled = locked
	_cost.text = _price(action)
	_note.text = action.effect
	if examining:
		_cost.text = _drill.mastery.accessibility_name
		_note.text = _actions.assault.condition
	elif guild and _paid:
		_cost.text = "Учения уже оплачены для всей гильдии"
	elif not guild and not _paid:
		_cost.text = "Сначала нужны учения гильдии"
	elif not guild and action.selected:
		_cost.text = "Натиск уже выбран"
	if _stale:
		_note.text = message if not message.is_empty() else "Условия изменились. Обновите выбор."
	elif not reviewing:
		if not message.is_empty():
			_note.text = message
		elif not _busy.is_empty():
			_note.text = _busy
		elif not examining and not allowed and not action.reason.is_empty():
			_note.text = action.reason
	_note.tooltip_text = _note.text
	_apply.visible = true
	_save.hide()
	_apply.disabled = _pending or (not _stale and not allowed)
	_apply.text = "Проверить цену" if guild else "Проверить Натиск"
	if reviewing:
		_apply.text = "Оплатить учения" if guild else "Выбрать Натиск бесплатно"
	elif _stale:
		_apply.text = "Обновить"
	elif examining or not allowed:
		_apply.hide()


func _render(message: String) -> void:
	var reviewing := not _offer.is_empty()
	var action: Dictionary = _actions[_selected]
	if _studying and _follow_missing and _paid and _allowed(_actions.assault):
		_stale = true
	var locked := reviewing or _pending or _stale
	_mission.visible = not _studying
	_branch_link.visible = not _studying and not reviewing and _has_drill()
	_branch_link.disabled = locked
	_mission.text = "Открыть первые умения"
	if _training:
		_mission.text = "На время восстановления мощного удара"
	if not _stale:
		if not _training and action.has("founder_line"):
			_mission.text += "\n" + action.founder_line
		elif reviewing and action.has("founder_line"):
			_mission.text = action.founder_line
		elif not reviewing and _view.has("founder_line"):
			_mission.text = _view.founder_line
	_portrait.present(_account,_hero,action.get("role_after") if reviewing else null,_branch)
	for i in 2:
		var row: Dictionary = _actions[IDS[i]]
		var role: Dictionary = row.role_after if row.get("role_after") is Dictionary else {}
		if row.selected and row.id == _saved_move and heroes.current.get("role") is Dictionary:
			role = heroes.current.role
		_badges[i].present(null if _studying else role.get("id"))
		for node in [_cards[i],_titles[i],_effects[i],_states[i]]:
			node.visible = not _studying
		_titles[i].text = row.title
		_effects[i].text = row.effect
		var state := "Только против группы" if i == 0 else "Защита после попадания"
		if row.selected:
			state = "Сейчас у героя   ·   " + state
		elif _selected == row.id and _allowed(row):
			state = ("Примерка" if reviewing else "К примерке") + "   ·   " + state
		_states[i].text = state
		_cards[i].accessibility_name = _titles[i].text + ". " + _effects[i].text + ". " + state
		var applied: bool = row.id == _saved_move and not _record.is_empty() and _busy.is_empty()
		_cards[i].disabled = locked or not _training or (not _allowed(row) and not applied)
		_cards[i].set_pressed_no_signal(row.id == _selected)
		_cards[i].queue_redraw()
	_apply.text = "Примерить приём" if _training else "Проверить стоимость"
	if reviewing:
		_apply.text = "Выбрать " + action.title if _training else "Открыть первые умения"
	_cost.text = _price(action)
	_note.tooltip_text = ""
	_note.text = message
	if _note.text.is_empty():
		_note.text = _comparison() if _training else "После первой полной победы · оплата один раз для гильдии."
	if not _allowed(action):
		_note.text = _busy if not _busy.is_empty() else action.reason
	if not _training and not reviewing and message.is_empty() and _busy.is_empty():
		_note.text += "\nОпыт дают походы, владение — полезное применение приёма.\nПробный бой проходит без наград."
	if reviewing:
		_note.text = _comparison()
	if _stale:
		_apply.text = "Обновить"
		_note.text = message if not message.is_empty() else "Условия изменились. Обновите выбор."
	_back.disabled = _pending
	_back.visible = not reviewing
	_cancel.visible = reviewing
	_cancel.disabled = _pending
	_other.visible = not reviewing
	_schools.visible = schools_enabled and not reviewing and not _studying
	_schools.disabled = locked
	_battle.visible = not reviewing and not _studying and _view.get("battle_set") is Dictionary \
			and _view.battle_set.get("hero") == _view.get("hero_id")
	_battle.disabled = locked
	_circle.visible = not reviewing and not _studying and _view.get("circle_enabled", false)
	_circle.disabled = locked
	_circle.tooltip_text = "Усиления для гильдии · Очков %d" % int(_view.get("circle_points",0))
	_guild.visible = not reviewing and _view.get("focus_enabled",false)
	_all.visible = not reviewing
	_apply.disabled = _pending or (not _stale and not _allowed(action))
	heroes.disabled = locked
	_other.disabled = locked
	_guild.disabled = locked
	_all.disabled = locked
	if _studying:
		_render_drill(message,reviewing,locked)
		_link()
		return
	_save.visible = _recording()
	_apply.visible = not _save.visible and not (_pending and _selected == _saved_move)
	_save.tooltip_text = _record.get("title","")
	if _save.visible:
		_mission.text = "Запись действующего приёма"
		_cost.text = _save.tooltip_text
		_note.text = "В набор войдёт текущая экипировка героя. Чтобы примерить другой приём, выберите его карточку."
		_save.text = "В набор №2 · " + action.title
		_save.accessibility_name = _save.text
	_link()


func _link() -> void:
	arrange()
	var chain: Array[Control] = []
	for b in [_back,_other,_schools,heroes,_circle,_cards[0],_cards[1],_drill.guild,_drill.mastery,_drill.result,_branch_link,_guild,_all,_battle,_save,_cancel,_apply]:
		if b.get_parent() == _drill and not _drill.visible:
			continue
		if b.visible and not b.disabled:
			chain.append(b)
	for i in chain.size():
		var b := chain[i]
		b.focus_previous = b.get_path_to(chain[i-1])
		b.focus_next = b.get_path_to(chain[(i+1) % chain.size()])
		if b.get_parent() == _drill:
			continue
		b.focus_neighbor_left = b.focus_previous
		b.focus_neighbor_right = b.focus_next
		b.focus_neighbor_bottom = b.get_path_to(_save) if _save.visible else (b.get_path_to(_apply) if not _apply.disabled else b.focus_next)
		b.focus_neighbor_top = b.get_path_to(_back) if b == _apply and _back.visible else b.focus_previous
	if _studying and not _pending and _offer.is_empty() and not _stale:
		_drill.guild.focus_neighbor_top = _drill.guild.get_path_to(_back)
		_drill.guild.focus_neighbor_left = _drill.guild.get_path_to(_back)
		_drill.mastery.focus_neighbor_left = _drill.mastery.get_path_to(_guild if _guild.visible else _all)
		_drill.result.focus_neighbor_right = _drill.result.get_path_to(_drill.result)
		_drill.mastery.focus_neighbor_bottom = _drill.mastery.get_path_to(_all)
		_drill.result.focus_neighbor_bottom = _drill.result.get_path_to(_apply if _apply.visible else _all)
		_drill.result.focus_neighbor_top = _drill.result.get_path_to(heroes)
		_apply.focus_neighbor_top = _apply.get_path_to(_drill.result if _paid else _drill.guild)
		_all.focus_neighbor_top = _all.get_path_to(_drill.mastery)
	elif _save.visible:
		_save.focus_neighbor_top = _save.get_path_to(_cards[IDS.find(_saved_move)])
	elif not _pending and not _apply.disabled and _offer.is_empty() and _selected in IDS:
		var card := _cards[IDS.find(_selected)]
		if not card.disabled:
			_apply.focus_neighbor_top = _apply.get_path_to(card)


func focus_first() -> void:
	if visible and not _pending:
		if _cancel.visible and not _cancel.disabled:
			_cancel.grab_focus()
		elif _studying and not _pending and not _stale:
			(_drill.result if _selected == "assault" else _drill.guild).grab_focus()
		elif _save.visible:
			_save.grab_focus()
		elif _branch_link.visible and not _branch_link.disabled:
			_branch_link.grab_focus()
		elif not _apply.disabled:
			_apply.grab_focus()
		else:
			_all.grab_focus()


func _choose(index: int) -> void:
	if not _studying and not _cards[index].disabled:
		_selected = IDS[index]
		_render("")


func _open_tree() -> void:
	if not _all.disabled:
		tree.emit(_selected)


func _save_second() -> void:
	if _save.visible and _recording():
		var row := _record
		_pending = true
		_render("")
		save_requested.emit(_hero,_saved_move,row)


func _proceed() -> void:
	if _pending or _apply.disabled or not _apply.visible:
		return
	if _stale:
		_send({"op":"progress"})
	elif _offer.is_empty():
		if _studying:
			if not _can_review(_selected):
				return
			_preview_balance = [_account.gold,_account.metal]
		_preview_id = _selected
		_send({"op":"skill_preview","key":_actions[_selected].key})
	elif _studying and (_hero != _account.get("hero_id") or _preview_balance != [_account.gold,_account.metal]
			or not _can_review(_selected) or not _matches(_offer,_actions[_selected])):
		show_error("Герой или условия изменились. Проверьте выбор заново.")
	else:
		_send({"op":"confirm","key":_offer.key})


func _send(request: Dictionary) -> void:
	if _pending:
		return
	_pending = true
	_render("")
	requested.emit(request)


func leave() -> void:
	if _pending:
		return
	if not _offer.is_empty() or _stale:
		_send({"op":"progress"})
	elif _studying:
		_studying = false
		_drill.present({})
		_selected = _return_move
		if not _return_skill.is_empty():
			tree.emit(_return_skill)
			return
		_render("")
		_branch_link.grab_focus()
	else:
		closed.emit()


func show_error(message: String) -> void:
	_pending = false
	_preview_id = ""
	_stale = true
	_offer = {}
	_render(message)
	focus_first()


func invalidate() -> void:
	if visible and not _pending and not _stale:
		show_error("Изменились условия похода. Обновите выбор героя.")
