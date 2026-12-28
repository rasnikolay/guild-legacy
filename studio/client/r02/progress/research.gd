extends ColorRect

signal picked(id: String)
signal closed(id: String)
signal intent(id: String, kind: String)
const Marks := preload("res://r02/insignia/marks.gd")
const Interface := preload("res://r02/insignia/interface.gd")
const GuildHall := preload("res://r02/insignia/guild_hall.gd")
const BOXES := {
	"training":Rect2(40,188,240,76), "pair_study":Rect2(40,364,240,76),
	"watch":Rect2(330,100,248,76), "guild_drill":Rect2(330,188,248,76),
	"breach":Rect2(330,276,248,76), "infirmary":Rect2(330,364,248,76),
	"rescue_study":Rect2(636,100,250,76), "finish_study":Rect2(636,276,250,76),
	"joint_study":Rect2(964,232,276,76),
}
var _buttons: Array[Button] = []
var _ids := []
var _current := ""
var _origin := ""
var _rows := {}
var _goal := {}
var _kind := ""
var _locked := false
var _review := false
var _stale := false
var _lines := Node2D.new()
var _back: Button
var _bonus: Button
var _card: Button
var _pin: Button
var _go: Button
var _title: Label
var _effect: Label
var _needs: Label
var _price: Label
var _status: Label
var _pinned: Label
var _balance := ""


func _button(box: Rect2, text: String, callback: Callable, role := "secondary") -> Button:
	var b := Button.new()
	add_child(b)
	b.position = box.position
	b.size = box.size
	b.clip_text = true
	b.text = text
	Interface.button(b,role)
	b.pressed.connect(callback)
	return b


func _label(box: Rect2, kind := "body") -> Label:
	var label := Label.new()
	add_child(label)
	label.position = box.position
	label.size = box.size
	Interface.label(label,kind)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	return label


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(GuildHall.new())
	add_child(_lines)
	_lines.draw.connect(_connections)
	_back = _button(Rect2(40,24,48,44),"Назад",leave,"back")
	_label(Rect2(108,24,205,48),"title").text = "Гильдия"
	_pinned = _label(Rect2(317,20,702,56))
	_bonus = _button(Rect2(1036,24,204,48),"Бонусы",_act.bind("bonus"))
	for i in BOXES.size():
		var b := _button(Rect2(0,0,240,76),"",_pick.bind(i))
		b.add_theme_constant_override("icon_max_width",36)
		b.focus_entered.connect(_inspect.bind(i))
		b.mouse_entered.connect(_inspect.bind(i))
		_buttons.append(b)
	_title = _label(Rect2(40,456,746,38),"title")
	_effect = _label(Rect2(40,496,746,70))
	_needs = _label(Rect2(40,568,746,52),"note")
	_price = _label(Rect2(810,456,430,66))
	_status = _label(Rect2(810,524,430,96))
	_card = _button(Rect2(40,636,286,56),"Карточка умения",_act.bind("card"))
	_pin = _button(Rect2(342,636,324,56),"",_toggle)
	_go = _button(Rect2(682,636,558,56),"",_activate,"primary")


static func links(row: Dictionary, actions: Dictionary) -> String:
	var requirements := PackedStringArray()
	if not row.get("wins_any", []).is_empty():
		requirements.append(row.condition)
	if row.get("first_win", false):
		requirements.append("первая победа")
	for field in ["all_of", "any_of"]:
		var names := PackedStringArray()
		for id in row.get(field, []):
			if actions.has(id):
				names.append(("✓ " if actions[id].selected else "") + actions[id].title)
		if not names.is_empty():
			var group := (" или " if field == "any_of" else " + ").join(names)
			requirements.append("(" + group + ")" if field == "any_of" and names.size() > 1 else group)
	return " · ".join(requirements)


static func opens(id: String, actions: Dictionary) -> String:
	var result := PackedStringArray()
	var moves := {}
	for row in actions.values():
		if id not in row.get("all_of", []) and id not in row.get("any_of", []):
			continue
		if row.get("category") in ["secondary","reserve"]:
			if not moves.has(row.title):
				moves[row.title] = {}
			moves[row.title][row.category] = true
		else:
			result.append(row.title)
	var lines := PackedStringArray()
	if not result.is_empty():
		lines.append(", ".join(result))
	for kinds in [["secondary","reserve"],["secondary"],["reserve"]]:
		var names := PackedStringArray()
		for title in moves:
			if moves[title].size() == kinds.size() and moves[title].has_all(kinds):
				names.append(title)
		if not names.is_empty():
			var group := "Основной и резервный приём" if kinds.size() == 2 else ("Резерв" if kinds[0] == "reserve" else "Основной приём")
			lines.append(group + " · " + ", ".join(names))
	return "\n".join(lines)


static func caption(goal: Dictionary) -> String:
	var parts := PackedStringArray()
	if int(goal.missing.gold) > 0:
		parts.append("золото %s" % goal.missing.gold)
	if int(goal.missing.metal) > 0:
		parts.append("металл %s" % goal.missing.metal)
	if int(goal.missing.gold) == 0 and int(goal.missing.metal) == 1:
		return "Нужен 1 металл"
	if not parts.is_empty():
		return "Не хватает · " + ", ".join(parts)
	if not goal.ready:
		return goal.source.text
	if not goal.busy_reason.is_empty():
		return goal.busy_reason
	return "Можно изучить" if goal.available else goal.reason


static func _path(id: String, actions: Dictionary, path: Dictionary) -> void:
	if path.has(id) or not actions.has(id):
		return
	path[id] = true
	var row: Dictionary = actions[id]
	for parent in row.get("all_of",[]):
		_path(parent, actions, path)
	var fulfilled: bool = row.get("any_of",[]).any(func(other): return actions.has(other) and actions[other].selected)
	for parent in row.get("any_of",[]):
		if not fulfilled or (actions.has(parent) and actions[parent].selected):
			_path(parent, actions, path)


func open(actions: Dictionary, goal: Dictionary, current: String, account := {}, review := false, message := "") -> void:
	_rows = actions
	_goal = goal
	_origin = current
	_locked = false
	_stale = false
	_review = review
	_ids.clear()
	for id in BOXES:
		if actions.has(id) and actions[id].get("category") == "guild":
			_ids.append(id)
	_current = current if current in _ids else goal.get("id","")
	if _current not in _ids:
		_current = _ids.front() if not _ids.is_empty() else ""
	_pinned.text = "Цель  ·  " + goal.title if goal.has("title") else "Цель не закреплена"
	_back.visible = not review
	_bonus.visible = not review
	_card.visible = not review
	_balance = "Казна   ·   %s золота   ·   %s металла" % [account.get("gold","—"),account.get("metal","—")]
	for i in _buttons.size():
		var b := _buttons[i]
		b.visible = i < _ids.size()
		b.disabled = review
		if b.visible:
			var row: Dictionary = actions[_ids[i]]
			var box: Rect2 = BOXES[row.id]
			b.position = box.position
			b.size = box.size
			b.icon = Marks.texture(row.id)
			var caption: String = row.title
			if caption.length() > 16 and caption.contains(" "):
				caption = caption.left(caption.find(" ")) + "\n" + caption.substr(caption.find(" ") + 1)
			b.text = ("✓  " if row.selected else ("◆  " if row.id == goal.get("id") else "")) + caption
			b.accessibility_name = row.title + (" · изучено" if row.selected else "") + (" · цель" if row.id == goal.get("id") else "")
			b.tooltip_text = row.effect
	show()
	if _current.is_empty():
		leave()
		return
	_display()
	if not message.is_empty() and not review:
		_status.text = message
	if review:
		_pin.grab_focus()
	else:
		_buttons[_ids.find(_current)].grab_focus()


func _inspect(index: int) -> void:
	if _locked or _review or _stale or index >= _ids.size() or _current == _ids[index]:
		return
	_current = _ids[index]
	_display()


static func has_pair(goal: Dictionary, id: String) -> bool:
	if goal.get("id") != id or goal.get("funded",false) or goal.get("selected",false) or not goal.get("distribution") is Dictionary:
		return false
	if not goal.get("missing") is Dictionary or int(goal.missing.get("gold",0)) <= 0:
		return false
	var groups: Variant = goal.distribution.get("groups")
	if not groups is Array or groups.size() != 2:
		return false
	var ids := []
	for group in groups:
		if not group is Dictionary or not group.has_all(["route_id","difficulty","slots","names","gold","title","repeat_reason"]):
			return false
		if not group.slots is Array or group.slots.size() != 5 or group.slots.count("") == 5:
			return false
		for hero in group.slots:
			if hero == "":
				continue
			if not hero is String or hero in ids:
				return false
			ids.append(hero)
	return groups[0].route_id != groups[1].route_id and groups.any(func(group): return not group.get("group_key","").is_empty())


static func source_for(row: Dictionary, goal: Dictionary) -> Dictionary:
	if row.id == goal.get("id") and goal.get("source") is Dictionary and goal.source.get("kind") in ["salvage","route"]:
		return goal.source
	return row.resource_source if row.get("resource_source") is Dictionary else {}


func _display() -> void:
	var row: Dictionary = _rows[_current]
	var pair := not _review and has_pair(_goal,_current)
	_card.text = "Два отряда" if pair else "Карточка умения"
	_card.tooltip_text = "Сравнить два предложения. Каждый отряд отправляется отдельно." if pair else "Все умения и наборы"
	var path := {}
	_path(_current,_rows,path)
	for i in _ids.size():
		var b := _buttons[i]
		var item: Dictionary = _rows[_ids[i]]
		b.add_theme_color_override("font_color",Color("ffda99") if item.id == _current else Interface.IVORY)
		GuildHall.frame(b,item.selected,item.id == _goal.get("id"),path.has(item.id))
		b.modulate = Color.WHITE
	_lines.queue_redraw()
	_title.text = row.title + "  ·  для всей гильдии"
	_effect.text = row.effect
	var needs := links(row,_rows)
	_needs.text = "Условия   ·   " + needs if not needs.is_empty() else row.condition
	if row.has("founder_line"):
		_needs.text += "\n" + row.founder_line
	_price.text = _balance + "\n" + ("Уже изучено" if row.selected else
		"Цена   ·   %s золота   ·   %s металла" % [row.gold,row.metal])
	_pin.visible = _review or row.get("focusable",false) or _current == _goal.get("id")
	_pin.text = "Отмена · Esc" if _review else ("Снять цель" if _current == _goal.get("id") else ("Закрепить цель" if _goal.is_empty() else "Заменить цель"))
	var source := source_for(row,_goal)
	_status.text = row.reason
	_kind = ""
	if _review:
		_kind = "confirm"
		_go.text = "Оплатить"
		_status.text = "Списать цену из казны гильдии?"
	elif row.selected:
		var next := opens(_current,_rows)
		_status.text = "Открывает   ·   " + next if not next.is_empty() else "Действует для всей гильдии"
	elif row.available and not row.key.is_empty() and row.reason.is_empty():
		_kind = "skill_preview"
		_go.text = "Проверить цену"
		_status.text = "Средств достаточно"
	elif source.get("kind") == "node" and source.get("id") in _ids:
		_kind = "node"
		_go.text = "К условию · " + _rows[source.id].title
	elif (source.get("kind") == "salvage" and source.get("item_id") is String and not source.item_id.is_empty()
			and int(source.get("metal",0)) > 0 and row.get("ready") == true and row.get("busy_reason") == ""
			and row.get("missing_gold") == 0 and int(row.get("missing_metal",0)) > 0):
		_kind = "salvage"
		_go.text = "Проверить разбор №%s  ·  +%s металла" % [source.item_id,source.metal]
	elif source.get("kind") == "route" and source.has_all(["route_id","difficulty"]):
		_kind = "map"
		_go.text = "Выбрать путь на карте"
		_status.text = source.text
	_go.visible = not _kind.is_empty()
	_status.tooltip_text = _status.text
	_navigation()


func _navigation() -> void:
	var order: Array[Button] = []
	for b in [_back,_bonus] + _buttons + [_card,_pin,_go]:
		if b.visible and not b.disabled:
			order.append(b)
	for i in order.size():
		var b := order[i]
		b.focus_previous = b.get_path_to(order[maxi(0,i-1)])
		b.focus_next = b.get_path_to(order[mini(order.size()-1,i+1)])
		if b in [_pin,_go,_card]:
			b.focus_neighbor_left = b.focus_previous
			b.focus_neighbor_right = b.focus_next
			b.focus_neighbor_top = b.get_path_to(_buttons[_ids.find(_current)]) if not _review else b.focus_previous


func _pick(index: int) -> void:
	if _review or _locked or _stale or index >= _ids.size():
		return
	_inspect(index)
	(_go if _go.visible else _card).grab_focus()


func _toggle() -> void:
	_act("cancel" if _review else "pin")


func _activate() -> void:
	if _locked:
		return
	if _kind == "node":
		_buttons[_ids.find(_rows[_current].resource_source.id)].grab_focus()
	elif not _kind.is_empty():
		_act(_kind)


func _act(kind: String) -> void:
	if _locked or not is_visible_in_tree() or (_stale and kind != "progress"):
		return
	if _review and kind not in ["cancel","confirm"]:
		return
	if kind == "card":
		hide()
		picked.emit(_current)
		return
	_locked = true
	intent.emit(_current,kind)


func invalidate(message: String) -> void:
	_stale = true
	_locked = false
	_review = false
	_kind = "progress"
	_status.text = message
	_back.show()
	_pin.hide()
	_card.hide()
	_bonus.hide()
	for b in _buttons:
		b.disabled = true
	_go.show()
	_go.text = "Обновить условия"
	_navigation()
	_go.grab_focus()


func leave() -> void:
	if _locked:
		return
	if _review or _stale:
		_act("cancel" if _review else "progress")
	else:
		hide()
		closed.emit(_origin)


func _connections() -> void:
	var path := {}
	_path(_current,_rows,path)
	var either := false
	for id in _ids:
		for field in ["all_of","any_of"]:
			for parent in _rows[id].get(field,[]):
				if parent not in _ids:
					continue
				var a: Rect2 = BOXES[parent]
				var b: Rect2 = BOXES[id]
				var start := Vector2(a.end.x,a.get_center().y)
				var end := Vector2(b.position.x,b.get_center().y)
				var mid := (start.x + end.x) / 2
				if field == "any_of":
					mid = 925
					end.y += 14
					either = _rows[id].any_of.filter(func(key): return key in _ids).size() > 1
				elif id == "joint_study":
					mid = 893
					end.y -= 18
				var points := PackedVector2Array([start,Vector2(mid,start.y),Vector2(mid,end.y),end])
				_lines.draw_polyline(points,Color("06141e"),7,true)
				var tone := Color("ffd481") if path.has(id) and path.has(parent) else Color("98c5c6")
				_lines.draw_polyline(points,tone,3,true)
	if either:
		_lines.draw_rect(Rect2(901,236,48,26),Color("06141e"))
		_lines.draw_string(get_theme_default_font(),Vector2(901,255),"или",HORIZONTAL_ALIGNMENT_CENTER,48,16,Color.WHITE)
