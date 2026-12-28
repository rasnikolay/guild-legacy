extends Control

signal requested(request: Dictionary)
signal closed()
signal details()
signal tree(id: String)
signal save_requested(hero: String, action: String, row: Dictionary)

const Interface := preload("res://r02/insignia/interface.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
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
var _mission: Label
var _cash: Label
var _note: Label
var _cost: Label
var _apply: Button
var _cancel: Button
var _all: Button
var _other: Button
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


func _ready() -> void:
	size = Vector2(1280,720)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER,Control.PRESET_MODE_KEEP_SIZE)
	_back = _button("Назад",Rect2(36,24,48,44),leave,"back")
	_label("Развитие",Rect2(104,22,280,48),"title")
	heroes.mount(self,Rect2(398,22,400,48),"progress")
	heroes.requested.connect(_send)
	_cash = _label("",Rect2(810,22,430,48),"body")
	_cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_portrait.position = Vector2(36,94)
	add_child(_portrait)
	_mission = _label("",Rect2(536,94,704,84),"title")
	for i in 2:
		var x := 536 + i*362
		var b := _button("",Rect2(x,194,342,292),_choose.bind(i))
		b.toggle_mode = true
		b.draw.connect(_card_face.bind(i))
		_cards.append(b)
		var badge := Badge.new()
		badge.position = Vector2(x+16,212)
		badge.size = Vector2(54,54)
		add_child(badge)
		_badges.append(badge)
		_titles.append(_label("",Rect2(x+80,211,254,58),"title"))
		_effects.append(_label("",Rect2(x+18,284,306,122),"body"))
		_effects[i].vertical_alignment = VERTICAL_ALIGNMENT_TOP
		_states.append(_label("",Rect2(x+18,421,306,56),"note"))
		_states[i].vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_cost = _label("",Rect2(536,494,704,56),"body")
	_note = _label("",Rect2(40,553,1200,66),"body")
	_other = _button("Гильдия и бонусы",Rect2(36,636,252,54),details.emit)
	_all = _button("Все умения",Rect2(304,636,208,54),_open_tree)
	_save = _button("",Rect2(804,636,436,54),_save_second,"primary")
	_cancel = _button("Отмена · Esc",Rect2(528,636,260,54),leave)
	_apply = _button("",Rect2(804,636,436,54),_proceed,"primary")


func _card_face(i: int) -> void:
	var card := _cards[i]
	var selected: bool = _training and _selected == IDS[i] and not _stale and (_allowed(_actions[_selected]) or _recording())
	var tone := Color("78dabc") if i == 0 else Color("94ccee")
	var trim := Portrait.GOLD if selected else tone
	card.draw_polygon(PackedVector2Array([Vector2(4,12),Vector2(337,4),Vector2(337,81),Vector2(4,81)]),
		PackedColorArray([Color(trim,0.27),Color(trim,0.04),Color(trim,0.01),Color(trim,0.13)]))
	card.draw_line(Vector2(15,81),Vector2(327,81),Color(trim,0.55),1)
	card.draw_line(Vector2(15,214),Vector2(327,214),Color(trim,0.32),1)
	if not _badges[i].visible:
		card.draw_texture_rect(MOVES[i],Rect2(16,19,52,52),false)
	if selected:
		card.draw_polyline(PackedVector2Array([Vector2(7,28),Vector2(7,13),Vector2(13,7),
			Vector2(334,7),Vector2(334,278),Vector2(328,284),Vector2(7,284),Vector2(7,28)]),trim,2,true)


func _draw() -> void:
	draw_rect(Rect2(0,0,1280,720),Color("091922"))
	draw_polygon(PackedVector2Array([Vector2(0,80),Vector2(1280,80),Vector2(1280,548),Vector2(0,548)]),
		PackedColorArray([Color("344a53"),Color("142b33"),Color("0c1c25"),Color("11212c")]))
	draw_line(Vector2(36,80),Vector2(1240,80),Color("a78a5b"),1)
	draw_line(Vector2(36,623),Vector2(1240,623),Color("526b71"),1)


func _button(caption: String, box: Rect2, callback: Callable, kind := "secondary") -> Button:
	var b := Button.new()
	b.text = caption
	b.position = box.position
	b.size = box.size
	b.pressed.connect(callback)
	Interface.button(b,kind)
	add_child(b)
	return b


func _label(text: String, box: Rect2, kind: String) -> Label:
	var label := Label.new()
	label.position = box.position
	label.size = box.size
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = MOUSE_FILTER_IGNORE
	Interface.label(label,kind)
	label.text = text
	add_child(label)
	return label


func clear() -> void:
	hide()
	_portrait.present({},"")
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
	if _hero != id:
		_selected = ""
		_preview_id = ""
	_hero = id
	_account = account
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
	if follow is Dictionary and follow.get("hero_id") == id:
		for row in FollowUp.rows(view,actions):
			if row.kind == "skill" and row.id in IDS:
				choices.append(row.id)
			elif row.kind == "save" and row.preset == 1 and _saved_move in IDS and actions[_saved_move].selected:
				_record = row
		if follow.get("research_id") == "training":
			for move in IDS:
				if move not in choices:
					_actions[move] = actions[move].duplicate()
					_actions[move].key = ""
	if not _training:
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
		if (direct or _preview_id == _selected) and _matches(view.skill_offer,actions[_selected]):
			_offer = view.skill_offer
		else:
			_stale = true
	_preview_id = ""
	_cash.text = "В казне   ·   %s золота   ·   %s металла" % [account.gold,account.metal]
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
	var purse := str(_account.get("gold",""))
	var stock := str(_account.get("metal",""))
	if not purse.is_valid_int() or not stock.is_valid_int():
		return price
	if str(int(purse)) != purse or str(int(stock)) != stock or int(purse) < gold or int(stock) < metal:
		return price
	return price + "\nОстанется   ·   %d золота   ·   %d металла" % [int(purse)-gold,int(stock)-metal]


func _comparison(action: Dictionary) -> String:
	if not _training:
		return "Откроются два приёма и два пассивных умения. Роль героя сохранится.\nПосле оплаты можно бесплатно примерить и выбрать приём."
	var before: Dictionary = _actions.get(_saved_move,{})
	var change: String = "Выбран приём · " + action.title
	if before.get("selected") == true and before.get("category") == "secondary":
		change = "%s → %s" % [before.title,action.title]
	elif _saved_move.is_empty() and heroes.current.get("role") is Dictionary and heroes.current.role.get("id") == "swordsman":
		change = "Без второго приёма → " + action.title
	var benefit: String = action.role_after.get("effect","") if action.get("role_after") is Dictionary else ""
	return change + ("   ·   " + benefit if not benefit.is_empty() else "") + "\nЗапись в набор — отдельное действие."


func _render(message: String) -> void:
	var reviewing := not _offer.is_empty()
	var action: Dictionary = _actions[_selected]
	var locked := reviewing or _pending or _stale
	_mission.text = "Тренировка · Для всей гильдии"
	if _training:
		_mission.text = "Примерка · " + action.title if reviewing else "Приём на время восстановления мощного удара"
	_portrait.present(_account,_hero,action.get("role_after") if reviewing else null,_branch)
	for i in 2:
		var row: Dictionary = _actions[IDS[i]]
		var role: Dictionary = row.role_after if row.get("role_after") is Dictionary else {}
		if row.selected and row.id == _saved_move and heroes.current.get("role") is Dictionary:
			role = heroes.current.role
		_badges[i].present(role.get("id"))
		_titles[i].text = row.title
		if _badges[i].visible:
			_titles[i].text = role.title
		_effects[i].text = (row.title + "\n" if _badges[i].visible else "") + row.effect
		var state := "Против одного не применяется" if i == 0 else "Защита действует после попадания по врагу"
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
		_apply.text = "Сменить приём" if _training else "Оплатить тренировку"
	_cost.position = Vector2(40,635) if reviewing else Vector2(536,494)
	_cost.size = Vector2(470,56) if reviewing else Vector2(704,56)
	_cost.text = _price(action)
	_note.text = message
	if _note.text.is_empty():
		_note.text = _comparison(action) if _training else action.condition + " " + action.effect
	if not _allowed(action):
		_note.text = _busy if not _busy.is_empty() else action.reason
	if reviewing:
		_note.text = _comparison(action)
	if _stale:
		_apply.text = "Обновить"
		_note.text = message if not message.is_empty() else "Условия изменились. Обновите выбор."
	_back.disabled = _pending
	_back.visible = not reviewing
	_cancel.visible = reviewing
	_cancel.disabled = _pending
	_other.visible = not reviewing
	_all.visible = not reviewing
	_apply.disabled = _pending or (not _stale and not _allowed(action))
	heroes.disabled = locked
	_other.disabled = locked
	_all.disabled = locked
	_save.visible = _recording()
	_apply.visible = not _save.visible
	_save.tooltip_text = _record.get("title","")
	if _save.visible:
		_mission.text = "Действующий приём · " + action.title
		_cost.text = _save.tooltip_text
		_note.text = "В набор войдёт текущая экипировка героя. Чтобы примерить другой приём, выберите его карточку."
		_save.text = "В набор №2 · " + action.title
		_save.accessibility_name = _save.text
	_link()


func _link() -> void:
	var chain: Array[Control] = []
	for b in [_back,heroes,_cards[0],_cards[1],_other,_all,_save,_cancel,_apply]:
		if b.visible and not b.disabled:
			chain.append(b)
	for i in chain.size():
		var b := chain[i]
		b.focus_previous = b.get_path_to(chain[maxi(0,i-1)])
		b.focus_next = b.get_path_to(chain[mini(chain.size()-1,i+1)])
		b.focus_neighbor_left = b.focus_previous
		b.focus_neighbor_right = b.focus_next
		b.focus_neighbor_bottom = b.get_path_to(_save) if _save.visible else (b.get_path_to(_apply) if not _apply.disabled else b.focus_next)
		b.focus_neighbor_top = b.get_path_to(_back) if b == _apply and _back.visible else b.focus_previous
	if _save.visible:
		_save.focus_neighbor_top = _save.get_path_to(_cards[IDS.find(_saved_move)])
	elif not _pending and not _apply.disabled and _offer.is_empty() and _selected in IDS:
		var card := _cards[IDS.find(_selected)]
		if not card.disabled:
			_apply.focus_neighbor_top = _apply.get_path_to(card)


func focus_first() -> void:
	if visible:
		if _cancel.visible and not _cancel.disabled:
			_cancel.grab_focus()
		elif _save.visible:
			_save.grab_focus()
		elif not _apply.disabled:
			_apply.grab_focus()
		else:
			_all.grab_focus()


func _choose(index: int) -> void:
	if not _cards[index].disabled:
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
	if _pending or _apply.disabled:
		return
	if _stale:
		_send({"op":"progress"})
	elif _offer.is_empty():
		_preview_id = _selected
		_send({"op":"skill_preview","key":_actions[_selected].key})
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
