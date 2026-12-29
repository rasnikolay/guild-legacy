extends ColorRect

signal dismissed()
signal route_requested(pair: Vector2i)
signal help_requested(origin: Dictionary)
signal lesson_requested(id: String)

const HELP := {"cover":"К прикрытию","mend":"К лечению"}
const LESSONS := {"training":"Тренировка", "watch":"Школа Стража", "infirmary":"Лазарет"}

const GuildUI := preload("res://r02/insignia/interface.gd")
var other := Button.new()
var back := Button.new()
var rename_founder := Button.new()
var route := Button.new()
var body := RichTextLabel.new()
var heading := Label.new()
var _links := {}
var _held := {}
var _hero_id := ""
var _portrait := preload("res://r02/progress/portrait.gd").new(true, false, true)
var _badge := preload("res://r02/insignia/role.gd").new()
var _title := Label.new()
var _rank := Label.new()
var _roles := PackedStringArray()
var _hint := Label.new()
var _panel := Panel.new()
var _has_text := false


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("#030912f7")
	add_child(_panel)
	var background := StyleBoxFlat.new()
	background.bg_color = Color("#0c1c25")
	background.border_color = Color("#718c94")
	background.set_border_width_all(1)
	background.set_corner_radius_all(8)
	_panel.add_theme_stylebox_override("panel", background)
	mouse_filter = MOUSE_FILTER_STOP
	for node: Control in [back, _title, _portrait, heading, _badge, _rank, body, route, other, _hint, rename_founder]:
		add_child(node)
	_title.text = "Герой и цель"
	GuildUI.label(_title, "title")
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for label: Label in [_rank, _hint]:
		GuildUI.label(label, "body")
		label.clip_text = true
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", Color("#e6c488"))
	back.text = "←"
	back.accessibility_name = "Вернуться во двор"
	back.tooltip_text = "Во двор · Esc"
	back.pressed.connect(close)
	rename_founder.text = "Сменить имя основателя"
	GuildUI.button(rename_founder, "secondary")
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.clip_text = true
	heading.mouse_filter = MOUSE_FILTER_PASS
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.focus_mode = FOCUS_ALL
	route.text = "Показать цель на карте"
	route.tooltip_text = "Проверить маршрут и выбрать отряд. Отправка отдельно."
	for button: Button in [route, other]:
		button.clip_text = true
		button.button_down.connect(_remember.bind(button))
		button.pressed.connect(_visit.bind(button))
	GuildUI.button(back, "back")
	GuildUI.label(heading, "title")
	GuildUI.button(other, "secondary")
	get_viewport().size_changed.connect(_arrange, CONNECT_DEFERRED)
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


static func yard_story(chapter: Variant) -> Dictionary:
	if not chapter is Dictionary or chapter.get("stage") != "complete":
		return {}
	if not chapter.get("lesson") is Dictionary or chapter.lesson.get("training") != true:
		return {}
	var story: Variant = chapter.get("signal")
	if not story is Dictionary or not story.get("ready") is bool:
		return {}
	if not story.get("sweep_ids") is Array or not story.get("brace_hit_ids") is Array:
		return {}
	return story


static func used_moves(story: Dictionary, hero_id: String) -> Dictionary:
	var moves := {}
	if not hero_id.is_empty():
		if hero_id in story.get("sweep_ids", []):
			moves["sweep"] = "Размах"
		if hero_id in story.get("brace_hit_ids", []):
			moves["brace_hit"] = "Защитный удар"
	return moves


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


static func help_origin(home: Dictionary, allow_completed := false) -> Dictionary:
	for field in ["campaign_id","revision","hero_id"]:
		if not home.get(field) is String or home[field].is_empty():
			return {}
	var chapter: Variant = home.get("briefing")
	if (home.get("storage_hold",false) or not home.get("heroes") is Array
			or not chapter is Dictionary or chapter.get("stage") != "complete"
			or not chapter.get("lesson") is Dictionary):
		return {}
	for id in LESSONS:
		if chapter.lesson.get(id) != true:
			return {}
	var roster: Array = home.heroes.filter(func(row): return row.get("id") == home.hero_id)
	if roster.size() != 1 or roster[0].get("busy_reason") != "":
		return {}
	var absent: bool = not chapter.has("help")
	if not absent and (not chapter.help is Dictionary or not chapter.help.get("heroes") is Dictionary
			or not chapter.help.get("text") is String or chapter.help.text.strip_edges().is_empty()):
		return {}
	# Без оставшихся вариантов есть только адрес возврата. Кнопки его не получают.
	if absent or not chapter.help.heroes.has(home.hero_id):
		if not allow_completed:
			return {}
		return {"hero_id":home.hero_id,"revision":home.revision,"campaign_id":home.campaign_id,
			"selected":"","action_ids":[]}
	var row: Variant = chapter.help.heroes.get(home.hero_id)
	if not row is Dictionary or row.get("selected") not in ["","cover","mend"] or not row.get("action_ids") is Array:
		return {}
	var ids := HELP.keys()
	ids.erase(row.selected)
	if row.action_ids.size() != ids.size() or not ids.all(func(id): return id in row.action_ids):
		return {}
	return {"hero_id":home.hero_id,"revision":home.revision,"campaign_id":home.campaign_id,
		"selected":row.selected,"action_ids":ids}


func restore_help(id: String, message: String) -> void:
	if not message.is_empty():
		_hint.text = message
		_hint.show()
		_arrange()
	var button := route if id == "cover" else other
	(button if _links.get(button) is Dictionary and not button.disabled else back).grab_focus()


func open(name_text: String, person: Dictionary, chapter: Dictionary, available: bool, account: Dictionary = {}) -> void:
	var previous: Control = get_viewport().gui_get_focus_owner() if visible else null
	var choice: Variant = _links.get(previous) if previous != null else null
	var scroll := body.get_v_scroll_bar().value if visible else 0.0
	var changed_hero: bool = visible and _hero_id != person.get("id", "")
	_hero_id = person.get("id", "")
	if not visible:
		_held.clear()
	var origin := help_origin(account) if available and chapter == account.get("briefing") and _hero_id == account.get("hero_id") else {}
	_portrait.present(account, _hero_id)
	_badge.present(null)
	_roles.clear()
	rename_founder.visible = available and account.has_all(["founder", "founder_id", "campaign_id", "revision"]) \
		and not account.get("storage_hold", false) and not account.get("away_pending", false)
	if rename_founder.visible:
		rename_founder.tooltip_text = "Основатель №%s · %s" % [account.founder_id, account.founder]
		rename_founder.accessibility_description = rename_founder.tooltip_text
	if not _hero_id.is_empty() and person.has("name"):
		name_text = preload("res://r02/progress/portrait.gd").display_name(person, account.get("heroes", []))
	heading.text = "%s · уровень %s" % [name_text, person.level]
	heading.tooltip_text = heading.text
	body.clear()
	_has_text = false
	if not chapter.is_empty():
		var story: String = (chapter.text if origin.is_empty() else chapter.help.text).replace(" у ворот", " у\u00a0ворот")
		if chapter.stage == "vaults":
			story = story.replace(". Пройдите три зала", ".\n\nПройдите три зала")
		_section(chapter.title, story)
		var episode := yard_story(chapter)
		_section(episode.get("title", "Во дворе"), episode.get("text", ""))
		var moves := used_moves(episode, _hero_id)
		if not moves.is_empty():
			_section("Герой уже применял", ", ".join(moves.values()) + " (включая резерв)", true)
	if person.get("role") is Dictionary:
		var role: Dictionary = person.role
		_badge.present(role.get("id"))
		_roles = PackedStringArray([role.guild_role, role.title])
		var text: String = role.effect
		if not role.active_specialty.is_empty():
			text += "\nСпециализация · " + role.active_specialty
		_section(role.title, text)
	_section("Оружие", person.get("weapon", ""), true)
	_section("Занятость", person.get("busy_reason", ""), true)
	if person.get("last_contribution") is Dictionary:
		var last: Dictionary = person.last_contribution
		_section("Последний поход №" + str(last.get("assignment_id", "")), contribution(last))
	_links.clear()
	var paths: Array = chapter.get("routes", [])
	var actions := lessons(chapter)
	var dual := not origin.is_empty() or (actions.size() == 2 if not actions.is_empty() else paths.size() == 2)
	GuildUI.button(route, "secondary" if dual else "primary")
	if not origin.is_empty():
		for id in HELP:
			var button := route if id == "cover" else other
			button.text = HELP[id] + (" · Выбрано" if origin.selected == id else "")
			_links[button] = origin.merged({"id":id})
	elif available and not actions.is_empty():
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
		button.disabled = not origin.is_empty() and origin.selected == _links[button].id
		if not origin.is_empty():
			button.tooltip_text = button.text if button.disabled else button.text + " · Проверить бесплатную смену"
			continue
		button.tooltip_text = button.text + (" · Проверить условия и цену" if _links.get(button) is String else " · Только просмотр маршрута и отряда")
	show()
	_hint.visible = route.visible
	_hint.text = "Сначала условия и цена. Оплата отдельно." if not actions.is_empty() else "На карте выберете отряд. Отправка отдельно."
	if not origin.is_empty():
		_hint.text = "Бесплатная смена только для героя №%s. Подтверждение отдельно." % _hero_id
	_arrange()
	_arrange.call_deferred()
	body.get_v_scroll_bar().value = 0.0 if changed_hero else scroll
	if changed_hero or (choice != null and not _links.values().has(choice)):
		_hint.text = "Цель изменилась. Проверьте поручение."
		_hint.show()
		_arrange()
		back.grab_focus()
	elif choice != null:
		var retained: Button = _links.find_key(choice)
		retained.grab_focus()
	elif previous == rename_founder and rename_founder.visible:
		rename_founder.grab_focus()
	elif previous != body:
		back.grab_focus()


func _place(node: Control, rect: Rect2, points := 0) -> void:
	if points > 0:
		node.add_theme_font_size_override("normal_font_size" if node is RichTextLabel else "font_size", points)
	node.position = rect.position
	node.size = rect.size


func _identity(small: bool, points: int) -> void:
	_title.visible = small
	if small:
		_place(_title, Rect2(124, 18, 352, 76), points + 4)
	_place(back, Rect2(24, 18, 80, 76) if small else Rect2(48, 36, 48, 44))
	_portrait.position = Vector2(62, 108) if small else Vector2(60, 126)
	_portrait.scale = Vector2.ONE * (1.1 if small else 1.2)
	var y := (434 if small else 484) if _portrait.visible else 304
	_place(heading, Rect2(24, y, 452, 56) if small else Rect2(60, y, 408, 52), points + 2 if small else 26)
	_rank.text = ("\n" if small else "   ·   ").join(_roles)
	_place(_badge, Rect2(24, y+80, 60, 60) if small else Rect2(60, y+58, 40, 40))
	_place(_rank, Rect2(98, y+60, 378, 102) if small else Rect2(112, y+58, 356, 40), points)
	_place(rename_founder, Rect2(24, 610, 452, 86) if small else Rect2(60, 606, 408, 76), points if small else 26)


func _arrange() -> void:
	if not is_visible_in_tree():
		return
	# Размеры двора остаются 1280 × 720, даже когда окно вписывает их в 740 × 416.
	var pixel := get_viewport().get_final_transform().get_scale().y
	var small := pixel < 1.0
	var zoom := clampf(get_window().content_scale_factor, 1.0, 1.25)
	var points := ceili(lerpf(16, 18, (zoom - 1) * 4) / maxf(pixel, 416.0 / 720.0)) if small else 17
	_identity(small, points)
	var x := 526 if small else 540
	var top := 46 if small else 108
	var width := 708 if small else 660
	var button_height := 80 if small else 58
	var button_font := points if small or other.visible else 21
	var split := (width - 12) / 2.0
	var stack := false
	for button: Button in [route, other]:
		button.add_theme_font_size_override("font_size", button_font)
		if other.visible:
			var length := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT,-1, button_font).x
			stack = stack or length + button.get_theme_stylebox("normal").get_minimum_size().x > split
	_place(_hint, Rect2(x, 0, width, 0), points)
	var lines := _hint.get_line_count()
	_hint.size.y = maxf(32, lines * _hint.get_line_height() + (lines - 1) * _hint.get_theme_constant("line_spacing"))
	var actions := button_height + (button_height + 12 if stack else 0)
	var limit := 628 if small else (526 if route.visible else 496)
	if route.visible or _hint.visible:
		limit -= 24
	if route.visible:
		limit -= actions + 10
	if _hint.visible:
		limit -= int(_hint.size.y)
	body.add_theme_constant_override("line_separation", 4 if small else 6)
	_place(body, Rect2(x, top, width, limit), maxi(points, 20))
	var height := clampi(body.get_content_height() + 2, 32, limit)
	body.tooltip_text = "Page Up / Page Down · прокрутить" if body.get_content_height() > height else ""
	body.size.y = height
	var next_y := top + height + 24
	var button_width := split if other.visible and not stack else float(width)
	_place(route, Rect2(x, next_y, button_width, button_height))
	var offset := Vector2(0, button_height + 12) if stack else Vector2(split + 12, 0)
	_place(other, Rect2(route.position + offset, route.size))
	_hint.position.y = next_y + (actions + 10 if route.visible else 0)
	var bottom: float = _hint.get_rect().end.y if _hint.visible else top + height
	_panel.position = Vector2(504, 22) if small else Vector2(508, 76)
	_panel.size = Vector2(752 if small else 724, bottom + 24 - _panel.position.y)
	preload("res://studio/navigation.gd").link([[back], [body], [route, other], [rename_founder]])


func _remember(button: Button) -> void:
	_held[button] = [_hero_id, _links.get(button)]


func _visit(button: Button) -> void:
	if _held.has(button):
		var expected: Array = _held[button]
		_held.erase(button)
		if expected != [_hero_id, _links.get(button)]:
			back.grab_focus()
			return
	if button.is_visible_in_tree() and not button.disabled and _links.has(button):
		hide()
		if _links[button] is Dictionary:
			help_requested.emit(_links[button])
		elif _links[button] is String:
			lesson_requested.emit(_links[button])
		else:
			route_requested.emit(_links[button])


func close() -> void:
	if visible:
		hide()
		dismissed.emit()
