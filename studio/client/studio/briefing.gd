extends ColorRect

signal dismissed()
signal route_requested(pair: Vector2i)
signal lesson_requested(id: String)

const LESSONS := {"training":"Тренировка", "watch":"Школа Стража", "infirmary":"Лазарет"}

const GuildUI := preload("res://r02/insignia/interface.gd")
var other := Button.new()
var back := Button.new()
var route := Button.new()
var body := RichTextLabel.new()
var heading := Label.new()
var _links := {}
var _panel := Panel.new()
var _has_text := false


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("#030912df")
	add_child(_panel)
	_panel.position = Vector2(188, 36)
	_panel.size = Vector2(904, 638)
	var background := StyleBoxFlat.new()
	background.bg_color = Color("#0c1c25")
	background.border_color = Color("#718c94")
	background.set_border_width_all(1)
	background.set_corner_radius_all(8)
	_panel.add_theme_stylebox_override("panel", background)
	mouse_filter = MOUSE_FILTER_STOP
	for node: Control in [back, heading, body, route, other]:
		add_child(node)
	back.position = Vector2(220, 65)
	back.size = Vector2(48, 44)
	back.text = "←"
	back.accessibility_name = "Вернуться во двор"
	back.tooltip_text = "Во двор · Esc"
	back.pressed.connect(close)
	heading.position = Vector2(290, 61)
	heading.size = Vector2(770, 52)
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.clip_text = true
	heading.mouse_filter = MOUSE_FILTER_PASS
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.position = Vector2(220, 146)
	body.size = Vector2(840, 412)
	body.focus_mode = FOCUS_ALL
	body.add_theme_font_size_override("normal_font_size", 20)
	body.add_theme_constant_override("line_separation", 6)
	route.position = Vector2(220, 586)
	route.size = Vector2(840, 58)
	route.text = "Показать цель на карте"
	route.tooltip_text = "Проверить маршрут и выбрать отряд. Отправка отдельно."
	other.position = Vector2(646, 586)
	other.size = Vector2(414, 58)
	for button: Button in [route, other]:
		button.clip_text = true
		button.pressed.connect(_visit.bind(button))
	GuildUI.button(back, "back")
	GuildUI.label(heading, "title")
	GuildUI.button(other, "secondary")
	hide()


func _section(caption: String, description: String, inline := false) -> void:
	if description.is_empty():
		return
	if _has_text:
		body.add_text("\n\n")
	_has_text = true
	body.push_color(Color("#ffda99"))
	body.add_text(caption + (" · " if inline else "\n"))
	body.pop()
	body.add_text(description)


static func contribution(row: Dictionary) -> String:
	if not row.has_all(["assignment_id", "attempt_id", "room"]):
		return ""
	var lines := PackedStringArray()
	var stats := {"damage_dealt":"Урон", "damage_taken":"Получено", "blocked":"Заблокировано"}
	for key in stats:
		if row.get(key) != null:
			lines.append("%s %d" % [stats[key], int(row[key])])
	var text := ""
	if not lines.is_empty():
		text = "Зал %d · " % int(row.room) + "   ·   ".join(lines)
	if row.get("healing_given") != null:
		text += ("\n" if not text.is_empty() else "") + "За весь поход восстановлено здоровья · %d" % int(row.healing_given)
	return text


static func lessons(chapter: Dictionary) -> Array:
	var result := []
	if chapter.get("stage") != "complete" or not chapter.get("lesson") is Dictionary:
		return result
	var lesson: Dictionary = chapter.lesson
	for id in lesson.get("action_ids", []):
		if not LESSONS.has(id) or lesson.get(id) != false or id in result:
			continue
		if id == "training" or lesson.get("training") == true:
			result.append(id)
	return result


static func fresh_lesson(id: String, home: Dictionary, view: Dictionary) -> bool:
	if not home.get("briefing") is Dictionary or id not in lessons(home.briefing):
		return false
	if not view.get("skills") is Dictionary or view.get("skill_offer") is Dictionary:
		return false
	if id == "infirmary" and not view.get("support_enabled", false):
		return false
	for action in view.skills.get("actions", []):
		if action.get("id") == id and action.get("selected") == false:
			return true
	return false


func open(name_text: String, person: Dictionary, chapter: Dictionary, available: bool) -> void:
	heading.text = "%s · уровень %s" % [name_text, person.level]
	heading.tooltip_text = heading.text
	body.clear()
	_has_text = false
	if person.get("role") is Dictionary:
		var role: Dictionary = person.role
		var text: String = role.effect
		if not role.active_specialty.is_empty():
			text += "\nСпециализация · " + role.active_specialty
		_section(role.guild_role + "   /   " + role.title, text)
	_section("Оружие", person.get("weapon", ""), true)
	_section("Занятость", person.get("busy_reason", ""), true)
	if person.get("last_contribution") is Dictionary:
		var last: Dictionary = person.last_contribution
		_section("Последний поход №" + str(last.get("assignment_id", "")), contribution(last))
	if not chapter.is_empty():
		var story: String = chapter.text.replace(" у ворот", " у\u00a0ворот")
		if chapter.stage == "vaults":
			story = story.replace(". Пройдите три зала", ".\n\nПройдите три зала")
		_section(chapter.title, story)
	_links.clear()
	var paths: Array = chapter.get("routes", [])
	var actions := lessons(chapter)
	var dual := actions.size() == 2 if not actions.is_empty() else paths.size() == 2
	route.size.x = 414 if dual else 840
	GuildUI.button(route, "secondary" if dual else "primary")
	if available and not actions.is_empty():
		for i in actions.size():
			var button: Button = [route, other][i]
			button.text = "К уроку · " + LESSONS[actions[i]]
			_links[button] = actions[i]
	elif available and dual:
		for i in 2:
			var button: Button = [route, other][i]
			var path: Dictionary = paths[i]
			button.text = path.title
			_links[button] = Vector2i(int(path.route_id), int(path.difficulty))
	elif available and chapter.get("next_route_id") != null:
		route.text = "Показать цель на карте"
		_links[route] = Vector2i(int(chapter.next_route_id), int(chapter.difficulty))
	for button: Button in [route, other]:
		button.visible = _links.has(button)
		button.tooltip_text = button.text + (" · Проверить условия и цену" if _links.get(button) is String else " · Только просмотр маршрута и отряда")
	show()
	body.size.y = 416 if route.visible else 496
	body.scroll_to_line(0)
	_arrange()
	_arrange.call_deferred()
	back.grab_focus()


func _arrange() -> void:
	if not visible:
		return
	var limit := 416 if route.visible else 496
	var height := clampi(body.get_content_height(), 32, limit)
	body.size.y = height
	route.position.y = body.position.y + height + 24
	other.position.y = route.position.y
	_panel.size.y = (route.position.y + route.size.y if route.visible else body.position.y + height) + 32 - _panel.position.y
	preload("res://studio/navigation.gd").link([[back], [body], [route, other]])


func _visit(button: Button) -> void:
	if button.is_visible_in_tree() and _links.has(button):
		hide()
		if _links[button] is String:
			lesson_requested.emit(_links[button])
		else:
			route_requested.emit(_links[button])


func close() -> void:
	if visible:
		hide()
		dismissed.emit()
