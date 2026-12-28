extends VBoxContainer

const Interface := preload("res://r02/insignia/interface.gd")
var _sign := preload("res://r02/insignia/moment.gd").new()
var _event := Label.new()
var _reward := Label.new()
var _chapter := Label.new()
var _routes := Label.new()
var _error := Label.new()
var jump := Button.new()
var participant := -1


func _init() -> void:
	name = "Overview"
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 8)
	var contact := HBoxContainer.new()
	contact.add_theme_constant_override("separation", 14)
	add_child(contact)
	contact.add_child(_sign)
	_line(contact, _event, "body", 3)
	_line(self, _reward, "body", 2)
	_reward.add_theme_color_override("font_color", Color("ffda95"))
	add_child(HSeparator.new())
	_line(self, _chapter, "body", 1)
	_line(self, _routes, "note", 2)
	_line(self, _error, "body", 2)
	_error.add_theme_color_override("font_color", Color("ffad94"))
	jump.custom_minimum_size.y = 44
	jump.clip_text = true
	Interface.button(jump, "secondary")
	add_child(jump)


func _line(parent: Control, line: Label, role: String, rows: int) -> void:
	parent.add_child(line)
	Interface.label(line, role)
	line.size_flags_horizontal = SIZE_EXPAND_FILL
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.max_lines_visible = rows
	line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.mouse_filter = MOUSE_FILTER_PASS


func _show_line(line: Label, value: String) -> void:
	line.text = value
	line.tooltip_text = value
	line.visible = not value.is_empty()


func show_error(message: String) -> void:
	_chapter.hide()
	_routes.hide()
	_show_line(_error, message)


func present(view: Dictionary, moment: Dictionary) -> void:
	_error.hide()
	jump.hide()
	participant = -1
	var briefing: Dictionary = view.briefing if view.get("briefing") is Dictionary else {}
	var event := ""
	if _sign.present(view, moment.get("hero", "")):
		event = moment.text
		for i in view.members.size():
			if view.members[i].hero_id == moment.hero:
				participant = i
				break
	elif view.get("battle") is Dictionary:
		event = view.battle.get("reason", "")
	if event.is_empty() and view.get("attempt_id") is String and not view.attempt_id.is_empty():
		event = briefing.get("outcome_text", "")
	_show_line(_event, event if not event.is_empty() else view.get("message", ""))
	_show_line(_reward, _earned(view))
	# Даже в архиве глава и открытые пути отражают состояние двора сейчас.
	var title: String = briefing.get("title", "")
	_show_line(_chapter, "Двор сейчас · " + title if not title.is_empty() else "")
	var paths := PackedStringArray()
	for route in briefing.get("routes", []):
		if route is Dictionary and not str(route.get("title", "")).is_empty():
			paths.append(route.title)
	_show_line(_routes, "На карте · " + "   /   ".join(paths) if not paths.is_empty() else briefing.get("text", ""))


static func _earned(view: Dictionary) -> String:
	if not view.get("won", false):
		return ""
	var amounts := PackedStringArray()
	for key in ["gold", "experience", "metal", "fame"]:
		if not str(view.get(key, "")).is_empty():
			amounts.append(view[key])
	var item: String = view.get("title", "")
	if not str(view.get("auto_metal", "")).is_empty():
		item += " · авторазбор +%s металла" % view.auto_metal
	if not item.is_empty():
		amounts.append(item)
	if view.get("goal_selected", false):
		amounts.append("Цель получена" if view.goal_met else "Цель не выпала")
	return "   ·   ".join(amounts)
