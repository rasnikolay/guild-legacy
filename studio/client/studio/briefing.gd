extends ColorRect

signal dismissed()
signal route_requested(pair: Vector2i)

const GuildUI := preload("res://r02/insignia/interface.gd")
var other := Button.new()
var back := Button.new()
var route := Button.new()
var body := RichTextLabel.new()
var heading := Label.new()
var _links := {}


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("#07121ced")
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
	heading.clip_text = true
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


func _section(caption: String, description: String) -> void:
	if description.is_empty():
		return
	body.push_color(Color("#ffda99"))
	body.add_text(caption + "\n")
	body.pop()
	body.add_text(description + "\n\n")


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


func open(name_text: String, person: Dictionary, chapter: Dictionary, available: bool) -> void:
	heading.text = "%s · уровень %s" % [name_text, person.level]
	heading.tooltip_text = heading.text
	body.clear()
	if person.get("role") is Dictionary:
		var role: Dictionary = person.role
		var text: String = role.effect
		if not role.active_specialty.is_empty():
			text += "\nСпециализация · " + role.active_specialty
		_section(role.guild_role + "   /   " + role.title, text)
	_section("Оружие", person.get("weapon", ""))
	_section("Занятость", person.get("busy_reason", ""))
	if person.get("last_contribution") is Dictionary:
		var last: Dictionary = person.last_contribution
		_section("Последний поход №" + str(last.get("assignment_id", "")), contribution(last))
	if not chapter.is_empty():
		_section(chapter.title, chapter.text)
	_links.clear()
	var paths: Array = chapter.get("routes", [])
	var dual := paths.size() == 2
	route.size.x = 414 if dual else 840
	GuildUI.button(route, "secondary" if dual else "primary")
	if available and dual:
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
		button.tooltip_text = button.text + " · Только просмотр маршрута и отряда"
	show()
	body.scroll_to_line(0)
	preload("res://studio/navigation.gd").link([[back], [body], [route, other]])
	back.grab_focus()


func _visit(button: Button) -> void:
	if button.is_visible_in_tree() and _links.has(button):
		hide()
		route_requested.emit(_links[button])


func close() -> void:
	if visible:
		hide()
		dismissed.emit()
