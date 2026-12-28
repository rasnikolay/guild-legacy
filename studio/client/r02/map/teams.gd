extends ColorRect

signal requested(command: Dictionary)
signal chosen(slots: Array, refresh: bool)

const Income := preload("res://r02/receipt/income.gd")
const Navigator := preload("res://r02/map/navigator.gd")
const Interface := preload("res://r02/insignia/interface.gd")
const Navigation := preload("res://studio/navigation.gd")
const GearBoard := preload("res://r02/gear/board.gd")
const TeamPicture := preload("res://r02/insignia/teams.gd")
var _picture := TeamPicture.new()
var _title := Label.new()
var _status := Label.new()
var _back := Button.new()
var _pick: Array[Button] = []
var _start := Button.new()
var _details: Array[RichTextLabel] = []
var _route := {}
var _roads: Array[Dictionary] = []
var _road := OptionButton.new()
var goals_enabled := false
var _goals: Array[OptionButton] = []
var _selected: Array[int] = [0, 0]
var _goal_focus := -1
var _second_road := -1
var _student := OptionButton.new()
var _past: Variant
var _teams := []
var _original := []
var _waiting := ""
var _index := 0
var _reviewed := false
var _token := ""
var _reason := ""
var _stale := false
var focus := {}
var personal := {}
var preview_only := false
var _options: Array[Button] = []
var _outcome := RichTextLabel.new()
var _people := {}


func _place(node: Control, rect: Rect2, size: int) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size
	node.add_theme_font_size_override("font_size", size)


func _ready() -> void:
	Interface.apply(self)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("#101f29")
	_place(_title, Rect2(60, 20, 842, 50), 25)
	_title.clip_text = true
	_place(_back, Rect2(920, 20, 300, 50), 18)
	_place(_road, Rect2(478, 20, 422, 50), 17)
	_road.fit_to_longest_item = false
	_road.clip_text = true
	Interface.button(_road, "secondary")
	_road.item_selected.connect(_change_road)
	_back.text = "Отмена · вернуть А   Esc"
	_back.pressed.connect(cancel)
	_place(_picture, Rect2(60, 87, 1160, 150), 17)
	for i in 2:
		var column := RichTextLabel.new()
		_place(column, Rect2(60 + 590 * i, 252, 570, 168), 18)
		column.add_theme_font_size_override("normal_font_size", 18)
		column.focus_mode = FOCUS_ALL
		_details.append(column)
		var menu := OptionButton.new()
		_place(menu, Rect2(60 + 590 * i, 374, 570, 44), 17)
		menu.fit_to_longest_item = false
		menu.clip_text = true
		menu.accessibility_name = "Цель отряда " + ("А" if i == 0 else "Б")
		menu.item_selected.connect(_change_goal.bind(i))
		Interface.button(menu, "secondary")
		_goals.append(menu)
		menu.hide()
		var button := Button.new()
		_place(button, Rect2(60 + 325 * i, 618, 310, 60), 19)
		button.text = "Оставить строй " + ("А" if i == 0 else "Б")
		button.pressed.connect(_choose.bind(i))
		_pick.append(button)
		var option := Button.new()
		_place(option, Rect2(60, 426 + i * 48, 218, 42), 16)
		option.text = "Если победит " + ("А" if i == 0 else "Б")
		option.pressed.connect(_show_outcome.bind(i))
		_options.append(option)
	_place(_outcome, Rect2(298, 425, 922, 96), 17)
	_outcome.add_theme_font_size_override("normal_font_size", 17)
	_outcome.focus_mode = FOCUS_ALL
	_place(_status, Rect2(60, 526, 1160, 86), 18)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_place(_student, Rect2(518, 618, 188, 60), 17)
	_student.fit_to_longest_item = false
	_student.clip_text = true
	_student.accessibility_name = "Чей опыт сравнить"
	_student.tooltip_text = "Осмотр опыта. Места и личная цель сохранятся."
	_student.item_selected.connect(_inspect_student)
	Interface.button(_student, "secondary")
	_student.hide()
	_place(_start, Rect2(720, 618, 500, 60), 20)
	_start.pressed.connect(_confirm)
	Interface.label(_title, "title")
	Interface.button(_start, "primary")
	for button: Button in [_back] + _pick + _options:
		Interface.button(button, "secondary")


func reset() -> void:
	hide()
	_status.text = ""
	_status.tooltip_text = ""
	_picture.clear()
	_people.clear()
	_outcome.hide()
	for button in _options:
		button.hide()
	_waiting = ""
	_token = ""
	_route = {}
	_roads.clear()
	_road.clear()
	_second_road = -1
	_clear_goals()
	_student.clear()
	_student.hide()
	_past = null
	_road.hide()
	_teams = []
	_original = []
	_stale = false
	_reviewed = false


func open(route: Dictionary, drafts: Array, people: Array, reason: String, original: Array = [], alternatives: Array = []) -> void:
	reset()
	_original = original.duplicate()
	_back.text = "Отмена · вернуть А   Esc" if original.is_empty() else "Вернуть тройку   Esc"
	_route = route.duplicate(true)
	_roads.append(_route)
	if reason.is_empty() and not preview_only and route.get("cleared", false) and route.get("unlocked", false):
		for other in alternatives:
			if not other is Dictionary or not other.has_all(["id", "difficulty", "title", "key"]):
				continue
			if other.get("cleared") != true or other.get("unlocked") != true or not other.key is String or other.key.is_empty():
				continue
			if _roads.any(func(row): return row.key == other.key or Navigator.pair(row) == Navigator.pair(other)):
				continue
			_roads.append(other.duplicate(true))
	_reason = reason
	for hero in people:
		if hero.has("items"):
			_people[hero.id] = hero
	_index = 0
	for slots in drafts:
		var heroes := []
		for person in people:
			if person.id in slots:
				heroes.append({"hero_id":person.id, "name":"№%s %s" % [person.id, person.name]})
		_teams.append({"slots":slots.duplicate(), "heroes":heroes, "reason":""})
	_title.text = "%s · %s · %s" % [route.title, Navigator.condition(route),
		"два строя" if original.is_empty() else "пара и одиночка на одном пути"]
	_title.size.x = 408 if _roads.size() > 1 else 842
	if _roads.size() > 1:
		_title.text = "А · " + _caption(_route)
		for road in _roads:
			_road.add_item("Б · " + _caption(road))
		_road.select(0)
		_second_road = 0
		_road.show()
	_title.tooltip_text = _title.text
	for i in 2:
		_offer_goals(i)
	_start.text = "Оба в фон ×2"
	_start.visible = reason.is_empty()
	_picture.present(_teams)
	for column in _details:
		column.text = ""
	show()
	_next()


func choosing_option() -> bool:
	return (_road.get_popup().visible or _student.get_popup().visible
			or _goals[0].get_popup().visible or _goals[1].get_popup().visible)


func _clear_goals() -> void:
	_goal_focus = -1
	_start.tooltip_text = ""
	_start.accessibility_description = ""
	for i in 2:
		_selected[i] = 0
		_goals[i].clear()
		_goals[i].hide()
		_details[i].size.y = 168


func _offer_goals(i: int) -> void:
	var road := _path(i)
	var menu := _goals[i]
	menu.clear()
	menu.hide()
	_selected[i] = 0
	_details[i].size.y = 168
	if (not goals_enabled or preview_only or not _reason.is_empty()
			or road.get("cleared") != true or road.get("unlocked") != true
			or typeof(road.get("grant_version")) not in [TYPE_INT, TYPE_FLOAT]
			or not road.get("loot") is Array or road.loot.is_empty()):
		return
	var side := "А" if i == 0 else "Б"
	menu.add_item(side + " · Искать… (без цели)")
	var available := false
	for item in road.loot:
		if (not item is Dictionary or not item.has_all(["slot", "quality", "stat", "chance"])
				or typeof(item.slot) not in [TYPE_INT, TYPE_FLOAT] or item.slot != int(item.slot)
				or item.slot < 0 or item.slot >= GearBoard.SLOTS.size()):
			menu.clear()
			return
		var index := menu.item_count
		# Отделка будущего экземпляра зависит от порядка выдачи двух групп.
		var goal: Variant = item.get("goal_name")
		if not goal is String or goal.is_empty():
			goal = "%s · %s" % [GearBoard.SLOTS[int(item.slot)], item.stat]
		menu.add_item("%s · Искать %s · %s · %s" % [side, goal, item.quality, item.chance])
		menu.get_popup().set_item_tooltip(index, item.get("detail", ""))
		if item.get("goal_key") is String and not item.goal_key.is_empty():
			available = true
		else:
			menu.set_item_disabled(index, true)
	if available:
		menu.select(0)
		menu.show()
		_details[i].size.y = 116


func _change_goal(index: int, i: int) -> void:
	var menu := _goals[i]
	if not menu.is_visible_in_tree() or menu.disabled or _selected[i] == index:
		return
	if _road.selected != _second_road or index != menu.selected or index < 0 or index >= menu.item_count or menu.is_item_disabled(index):
		invalidate()
		return
	_selected[i] = index
	_goal_focus = i
	_token = ""
	_next()


func _matches_goal(row: Dictionary, i: int) -> bool:
	var menu := _goals[i]
	if menu.visible and (not goals_enabled or preview_only or menu.selected != _selected[i]):
		return false
	if _selected[i] == 0:
		return not row.has("goal_index")
	var road := _path(i)
	return (menu.visible and row.get("route_id") == road.id and row.get("difficulty") == road.difficulty
			and row.get("grant_version") == road.grant_version and row.get("goal_index") == _selected[i] - 1)


func _caption(route: Dictionary) -> String:
	return "%s · %s" % [route.title, "Укрепление" if int(route.difficulty) == 1 else "Базовая"]


func _path(index: int) -> Dictionary:
	return _roads[_road.selected] if index == 1 and _road.visible else _route


func _change_road(index: int) -> void:
	if not _road.is_visible_in_tree() or _stale or not _waiting.is_empty():
		return
	if index < 0 or index >= _roads.size() or index != _road.selected:
		invalidate()
		return
	_token = ""
	_second_road = index
	_index = 1
	_offer_goals(1)
	_teams[1].erase("opening")
	_teams[1].erase("rooms")
	for i in 2:
		_teams[i].erase("if_won")
		_teams[i].reason = ""
		_show_forecast(i)
		_options[i].hide()
	_details[1].text = ""
	_outcome.hide()
	_picture.present(_teams)
	_next()


func _next() -> void:
	if _index < 2:
		_waiting = "opening"
		_controls("Сверяем пять мест и прогноз каждого зала…")
		requested.emit({"op":"opening", "key":_path(_index).key, "slots":_teams[_index].slots.duplicate()})
	elif _reason.is_empty() or preview_only:
		_waiting = "teams_preview"
		_reviewed = true
		_controls("Проверяем героев и вещи обоих отрядов…")
		var request := {"op":"teams_preview", "key":_route.key, "slots":[_teams[0].slots.duplicate(), _teams[1].slots.duplicate()]}
		if _path(1).key != _route.key:
			request.second_key = _path(1).key
		for i in 2:
			if _selected[i] > 0:
				request["goal_key" if i == 0 else "second_goal_key"] = _path(i).loot[_selected[i] - 1].goal_key
		requested.emit(request)
	else:
		_controls(_reason)


func receive(op: String, data: Dictionary) -> void:
	if not visible or op != _waiting:
		return
	_waiting = ""
	if _road.selected != _second_road:
		invalidate()
		return
	var route := _path(_index if op == "opening" else 0)
	if _stale or Vector2i(int(data.get("route_id", -1)), int(data.get("difficulty", -1))) != Navigator.pair(route):
		invalidate()
		return
	if op == "opening":
		var team: Dictionary = _teams[_index]
		var ids: Array = team.slots.filter(func(id): return id != "")
		if data.get("slots") != team.slots or data.get("hero_ids") != ids or not Navigator.matches_team(route, data.hero_ids, ids):
			invalidate()
			return
		team.rooms = data.get("opening", [])
		for room in team.rooms:
			if int(room.room) == 1:
				team.opening = room
				break
		_show_forecast(_index)
		_picture.present(_teams)
		_index += 1
		_next()
		return
	if not data.get("teams") is Array or data.teams.size() != 2:
		invalidate()
		return
	for i in 2:
		var row: Variant = data.teams[i]
		if not row is Dictionary or row.get("slots") != _teams[i].slots or not row.get("reason") is String or not _matches_goal(row, i):
			invalidate()
			return
		if _road.visible and Vector2i(int(row.get("route_id", -1)), int(row.get("difficulty", -1))) != Navigator.pair(_path(i)):
			invalidate()
			return
		_teams[i].reason = row.reason
		_show_forecast(i)
		_teams[i].if_won = row.get("if_won")
		_options[i].visible = _teams[i].if_won is Dictionary
	if _options[0].visible or _options[1].visible:
		_show_outcome(0 if _options[0].visible else 1)
	_picture.present(_teams)
	var reason: String = data.get("reason", "")
	if preview_only:
		reason = _reason
	elif reason.is_empty():
		for team in _teams:
			if not team.reason.is_empty():
				reason = team.reason
				break
		if reason.is_empty() and data.get("allowed") == true and data.get("key") is String:
			_token = data.key
	if _token.is_empty() and reason.is_empty():
		reason = "Нет ключа общей отправки."
	if reason.is_empty() and not _token.is_empty():
		var student := _split_student()
		_past = data.get("last_split")
		reason = _last_split(_past, student)
		if not student.is_empty():
			var forecast := _experience_choice(student)
			if not forecast.is_empty():
				if _student.item_count == 0:
					for id in _original:
						if id == "":
							continue
						var i := _student.item_count
						_student.add_item("Опыт №" + id)
						_student.set_item_metadata(i, id)
						if id == student:
							_student.select(i)
				_student.show()
				_controls(reason, forecast)
				return
	_controls(reason)


func _inspect_student(index: int) -> void:
	if (_stale or _token.is_empty() or not _student.is_visible_in_tree() or not _waiting.is_empty()
			or index < 0 or index >= _student.item_count or index != _student.selected):
		return
	var id: String = _student.get_item_metadata(index)
	_status_lines(_last_split(_past, id), _experience_choice(id))


func _show_outcome(index: int) -> void:
	if _stale or not _options[index].visible:
		return
	var team: Dictionary = _teams[index]
	var win: Dictionary = team.if_won
	var lines := PackedStringArray(["Если победит только %s · зачёты зависят от боя" % ("А" if index == 0 else "Б")])
	var path := {}
	var student: Dictionary = _people.get(personal.get("hero_id", ""), {})
	if not student.is_empty() and student.id in team.slots and student.get("path") is Dictionary and student.path.hero_id == student.id:
		path = preload("res://r02/progress/personal.gd").choose(student.path, personal.id)
		if path.id != personal.id:
			path = {}
	var valid := personal.is_empty() or not path.is_empty()
	if valid and win.get("focus") is Dictionary and win.focus.id == focus.get("id"):
		var missing: Dictionary = win.focus.missing_after
		lines.append("+%s золота · казна %s/%s · до «%s» не хватает %s золота и %s металла" % [
			win.gold, win.have_after.gold, win.have_after.metal, focus.title, missing.gold, missing.metal])
	elif valid and win.get("focus") == null and focus.is_empty():
		lines.append("+%s золота · в казне %s золота и %s металла" % [win.gold, win.have_after.gold, win.have_after.metal])
	for row in win.members:
		if row.hero_id not in team.slots or not _people.has(row.hero_id):
			continue
		var hero: Dictionary = _people[row.hero_id]
		var line := "№%s %s · опыт %s + %s → %s" % [row.hero_id, hero.name, row.xp_before, row.xp, row.xp_after]
		if not path.is_empty() and path.hero_id == hero.id:
			line += " · " + preload("res://r02/progress/personal.gd").title(path)
		lines.append(line)
	_outcome.text = "\n".join(lines)
	_outcome.scroll_to_line(0)
	_outcome.show()
	for i in 2:
		_options[i].modulate = Color("#ffda99") if i == index else Color.WHITE


func _show_forecast(index: int) -> void:
	var team: Dictionary = _teams[index]
	if not team.has("rooms"):
		return
	var lines := PackedStringArray()
	for room in team.rooms:
		# При отказе сверху вместо первого зала будет причина. Длинная
		# строка тоже должна остаться доступной в прокручиваемой колонке.
		if (room == team.get("opening") and team.reason.is_empty()
				and not room.get("remaining", []).is_empty()
				and _picture.get_theme_default_font().get_string_size(TeamPicture._detail(team),
						HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x <= 1096):
			continue
		var remains := PackedStringArray()
		for victim in room.get("remaining", []):
			remains.append("№%d  %d / %d" % [victim.id, victim.hp, victim.shield])
		var line := "Зал %d · в строю %d" % [room.room, room.targets]
		if not remains.is_empty():
			line += "     " + "    ".join(remains)
		lines.append(line)
	if team.rooms.is_empty():
		lines.append("Нет прогноза для этих мест.")
	if not lines.is_empty():
		lines.insert(0, "%s · Прогноз · враги после залпа · здоровье / щит" % ("А" if index == 0 else "Б"))
	var text := "\n".join(lines)
	if _details[index].text != text:
		_details[index].text = text
		_details[index].scroll_to_line(0)


# В режиме 2+1 Б — выбранный одиночка. При входе из личной цели
# следим за её владельцем, даже если его оставили в паре.
func _split_student() -> String:
	if _original.size() != 5 or _teams.size() != 2 or _teams[0].slots.size() != 5 or _teams[1].slots.size() != 5:
		return ""
	var solo := ""
	var count := 0
	for i in 5:
		var a: String = _teams[0].slots[i]
		var b: String = _teams[1].slots[i]
		var id: String = _original[i]
		if id.is_empty():
			if not a.is_empty() or not b.is_empty():
				return ""
			continue
		if _original.count(id) != 1 or not _people.has(id):
			return ""
		count += 1
		if b == id and a.is_empty() and solo.is_empty():
			solo = id
		elif a != id or not b.is_empty():
			return ""
	if count != 3 or solo.is_empty():
		return ""
	if _student.selected >= 0:
		return _student.get_item_metadata(_student.selected)
	var hero: Variant = personal.get("hero_id", solo)
	return hero if hero is String and not hero.is_empty() and hero in _original else ""


# За победу каждый участник получает одинаковую награду пути.
# Только в варианте двух последовательных побед тройкой герой участвует дважды.
func _experience_choice(student: String) -> String:
	var each: Array[int] = []
	var before := ""
	var after := ""
	var side := ""
	for i in 2:
		var team: Dictionary = _teams[i]
		var win: Variant = team.get("if_won")
		if not win is Dictionary or not win.get("members") is Array:
			return ""
		var ids: Array = team.slots.filter(func(id): return id != "")
		var reward := -1
		for member in win.members:
			if not member is Dictionary or member.get("hero_id") not in ids:
				return ""
			ids.erase(member.hero_id)
			for key in ["xp_before", "xp", "xp_after"]:
				if not Income._counter(member.get(key)):
					return ""
			var amount := int(member.xp)
			if ((reward >= 0 and reward != amount) or int(member.xp_after) - int(member.xp_before) != amount
					or member.xp_before != _people[member.hero_id].get("experience")):
				return ""
			reward = amount
			if member.hero_id == student:
				before = member.xp_before
				after = member.xp_after
				side = "А" if i == 0 else "Б"
		if not ids.is_empty() or reward < 0:
			return ""
		each.append(reward)
	if Navigator.pair(_path(0)) == Navigator.pair(_path(1)):
		if each[0] != each[1]:
			return ""
		return "№%s · опыт за одну победу тройкой или в группе %s · %s → %s" % [student, side, before, after]
	var total := int(before) + each[0] + each[1]
	if total < int(after):
		return ""
	return "№%s · опыт %s · за две победы тройкой на А и Б → %d · за победу в группе %s → %s" % [
		student, before, total, side, after]


# Строка живёт только в ответе на текущий выбор. Общее время окна
# включает паузы и не заменяет время каждого отряда в бою.
func _last_split(rows: Variant, student := "") -> String:
	if not rows is Array or rows.size() != 2:
		return ""
	var parts := PackedStringArray(["Прошлый выход"])
	for i in 2:
		var row: Variant = rows[i]
		var route := _path(i)
		if (not row is Dictionary or row.get("slots") != _teams[i].slots
				or row.get("route_id") != route.id or row.get("difficulty") != route.difficulty
				or route.get("grant_version") == null or row.get("grant_version") != route.grant_version
				or not row.get("won") is bool or typeof(row.get("room")) not in [TYPE_INT, TYPE_FLOAT]
				or row.room != int(row.room) or int(row.room) not in [1, 2, 3]):
			return ""
		for field in ["active_units", "xp"]:
			if not Income._counter(row.get(field)):
				return ""
		if row.active_units == "0" or (row.won and row.room != 3) or (not row.won and row.xp != "0"):
			return ""
		var ids: Array = _teams[i].slots.filter(func(id): return id != "")
		var side := "А" if i == 0 else "Б"
		var result := "победил"
		if not row.won:
			result = "выбыл в зале %d" % int(row.room)
			if ids.size() == 1:
				result = "№%s один %s" % [ids[0], result]
			if ids.size() == 1 or student not in ids:
				result += ", опыт +" + str(row.xp)
		var line := "%s %s · в бою %s" % [side, result, Income._clock(int(row.active_units))]
		if student in ids and (row.won or ids.size() > 1):
			line += " · №%s опыт +%s" % [student, row.xp]
		parts.append(line)
	return " · ".join(parts)


func _status_lines(message: String, forecast: String) -> void:
	_status.text = message + "\nВыбор А или Б меняет только строй на карте. Прогноз не гарантирует победу."
	if not forecast.is_empty():
		_status.text = (message + "\n" if not message.is_empty() else "") + forecast
		_status.text += "\nВыбор А или Б меняет только строй. «Оба в фон» отправит оба отряда разово без заказа."
	elif not _token.is_empty():
		_status.text += "\n«Оба в фон» отправит два отряда одновременно, по одному походу без заказа и повтора."
	_status.tooltip_text = _status.text
	_student.accessibility_description = _status.text


func _controls(message: String, forecast := "") -> void:
	if _road.visible:
		_road.tooltip_text = "Сменить дорогу Б · " + _caption(_path(1))
	if forecast.is_empty():
		_student.hide()
		_past = null
	for i in 2:
		_pick[i].size.x = 216 if _student.visible else 310
		_pick[i].position.x = 60 + (229 if _student.visible else 325) * i
	_status_lines(message, forecast)
	_back.disabled = not _waiting.is_empty()
	_road.disabled = _back.disabled or _stale
	var labels := PackedStringArray()
	for menu in _goals:
		menu.disabled = _road.disabled
		if menu.visible:
			menu.tooltip_text = menu.text
			if menu.selected > 0:
				menu.tooltip_text += "\n" + menu.get_popup().get_item_tooltip(menu.selected)
			labels.append(menu.tooltip_text)
	_start.tooltip_text = "\n".join(labels)
	_start.accessibility_description = _start.tooltip_text
	for button in _pick:
		button.disabled = _back.disabled or _stale
	_start.disabled = _back.disabled or _stale or _token.is_empty()
	if not _back.disabled:
		Navigation.link([[_road, _back], _details, _goals, [_options[0], _outcome], [_options[1]], [_pick[0], _pick[1], _student, _start]])
		if _goal_focus >= 0:
			_goals[_goal_focus].grab_focus()
			_goal_focus = -1
		else:
			_back.grab_focus()


func invalidate(message := "Состав или условия изменились. Вернитесь к отряду.") -> void:
	_stale = true
	_clear_goals()
	_token = ""
	_picture.clear()
	_people.clear()
	_outcome.hide()
	for button in _options:
		button.hide()
	for column in _details:
		column.text = ""
	_controls(message)


func failed(message: String) -> void:
	_waiting = ""
	invalidate(message)


func _confirm() -> void:
	if not is_visible_in_tree() or _start.disabled or _token.is_empty() or not _waiting.is_empty():
		return
	if _road.selected != _second_road:
		invalidate()
		return
	for i in 2:
		if _goals[i].visible and (_goals[i].selected != _selected[i] or not goals_enabled or preview_only):
			invalidate()
			return
	var key := _token
	_token = ""
	_waiting = "confirm"
	_controls("Проверяем общую отправку…")
	requested.emit({"op":"confirm", "key":key})


func confirming() -> bool:
	return visible and _waiting == "confirm"


func cancel() -> void:
	if visible and _waiting.is_empty():
		_finish(-1 if not _original.is_empty() else 0)


func _choose(index: int) -> void:
	if visible and not _pick[index].disabled:
		_finish(index)


func _finish(index: int) -> void:
	var result: Array = _original.duplicate() if index < 0 else _teams[index].slots.duplicate()
	var refresh := _reviewed or _stale
	reset()
	chosen.emit(result, refresh)
