extends ColorRect

signal picked(id: String)
const Marks := preload("res://r02/insignia/marks.gd")
var _buttons: Array[Button] = []
var _links: Array[Label] = []
var _ids := []
var _back := Button.new()
var _current := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("#101e26")
	var title := Label.new()
	add_child(title)
	title.position = Vector2(40, 24)
	title.size = Vector2(900, 48)
	title.add_theme_font_size_override("font_size", 23)
	title.text = "Древо гильдии    ·    ✓ изучено    ◆ цель    → ближайшее условие"
	add_child(_back)
	_back.position = Vector2(974, 24)
	_back.size = Vector2(264, 48)
	_back.text = "К карточке   Esc"
	_back.pressed.connect(leave)
	for i in 9:
		var y := 88 + 68 * i
		var button := Button.new()
		add_child(button)
		button.position = Vector2(40, y)
		button.size = Vector2(372, 62)
		button.clip_text = true
		button.add_theme_font_size_override("font_size", 18)
		button.add_theme_constant_override("icon_max_width", 36)
		button.pressed.connect(_pick.bind(i))
		_buttons.append(button)
		var label := Label.new()
		add_child(label)
		label.position = Vector2(434, y)
		label.size = Vector2(806, 64)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 16)
		_links.append(label)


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
			requirements.append((" или " if field == "any_of" else " + ").join(names))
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
	for parent in row.all_of:
		_path(parent, actions, path)
	var fulfilled: bool = row.any_of.any(func(other): return actions.has(other) and actions[other].selected)
	for parent in row.any_of:
		if not fulfilled or (actions.has(parent) and actions[parent].selected):
			_path(parent, actions, path)


func open(actions: Dictionary, goal: Dictionary, current: String) -> void:
	_current = current
	_ids.clear()
	for row in actions.values():
		if row.category == "guild" and _ids.size() < _buttons.size():
			_ids.append(row.id)
	var next: String = goal.get("source", {}).get("id", "")
	var path_ids := {}
	_path(goal.get("id", ""), actions, path_ids)
	var preferred := _back
	for i in _buttons.size():
		var button := _buttons[i]
		var label := _links[i]
		button.visible = i < _ids.size()
		label.visible = button.visible
		if not button.visible:
			continue
		var row: Dictionary = actions[_ids[i]]
		var prefix := "✓ " if row.selected else ""
		if row.id == goal.get("id"):
			prefix = "◆ "
		elif row.id == next:
			prefix = "→ "
		button.text = prefix + row.title
		button.icon = Marks.texture(row.id)
		button.tooltip_text = row.effect
		button.modulate = Color("#ffda99") if row.id == goal.get("id") or row.id == next else Color.WHITE
		label.modulate = Color("#99dfcd") if path_ids.has(row.id) else Color.WHITE
		var path := links(row, actions)
		var status := "Изучено" if row.selected else "Золото %s · металл %s" % [row.gold, row.metal]
		label.text = status + ("    ·    Нужно " + path if not path.is_empty() else "")
		if row.id == current:
			preferred = button
	show()
	preferred.grab_focus()


func _pick(index: int) -> void:
	hide()
	picked.emit(_ids[index])


func leave() -> void:
	hide()
	picked.emit(_current)
