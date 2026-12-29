extends VBoxContainer

signal selected(pair: Vector2i)

const Income := preload("res://r02/receipt/income.gd")
const Sweep := preload("res://r02/insignia/sweep_preview.gd")
const Episodes := preload("res://r02/receipt/episodes.gd")
const Decisions := preload("res://r02/receipt/decisions.gd")
const PartyIntent := preload("res://r02/insignia/party_intent.gd")
const Interface := preload("res://r02/insignia/interface.gd")
var _sign := preload("res://r02/insignia/moment.gd").new()
var _event := Label.new()
var _personal := Label.new()
var _pair_width := 0.0
var _series := Label.new()
var _reward := Label.new()
var goal_strip := preload("res://r02/insignia/goal_strip.gd").new()
var _chapter_caption := ""
var _chapter := Label.new()
var _routes := Label.new()
var _choices := HBoxContainer.new()
var links: Dictionary[Button, Vector2i] = {}
var _error := Label.new()
var jump := Button.new()
var participant := -1
var participant_id := ""


func _init() -> void:
	name = "Overview"
	# Ширина нижнего ряда без полей по 32 пикселя.
	size_flags_horizontal = SIZE_SHRINK_CENTER
	custom_minimum_size.x = 752
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 8)
	_line(self, _personal, "title", 1)
	_personal.draw.connect(_draw_pair)
	var contact := HBoxContainer.new()
	contact.add_theme_constant_override("separation", 14)
	add_child(contact)
	contact.add_child(_sign)
	_line(contact, _event, "body", 3)
	_line(self, _series, "body", 1)
	_series.add_theme_color_override("font_color", Color("9ce5d2"))
	_line(self, _reward, "body", 2)
	_reward.add_theme_color_override("font_color", Color("ffda95"))
	add_child(HSeparator.new())
	_line(self, _chapter, "body", 1)
	goal_strip.custom_minimum_size = Vector2(752, 58)
	goal_strip.size_flags_horizontal = SIZE_SHRINK_CENTER
	add_child(goal_strip)
	_line(self, _routes, "note", 2)
	add_child(_choices)
	_choices.add_theme_constant_override("separation", 12)
	for i in 2:
		var button := Button.new()
		button.name = "Route%d" % i
		button.custom_minimum_size.y = 52
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.clip_text = true
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		Interface.button(button, "secondary")
		button.pressed.connect(_select.bind(button))
		_choices.add_child(button)
	_line(self, _error, "body", 2)
	_error.add_theme_color_override("font_color", Color("ffad94"))
	jump.custom_minimum_size.y = 52
	jump.clip_text = true
	Interface.button(jump, "secondary")
	add_child(jump)


func _select(button: Button) -> void:
	if button.is_visible_in_tree() and links.has(button):
		selected.emit(links[button])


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
	_choices.hide()
	links.clear()
	_chapter.hide()
	_routes.hide()
	_show_line(_error, message)


# Только личная строка завершённого зала. Позицию берём из архива,
# даже если к моменту просмотра герой уже сменил строй или снаряжение.
static func solo_loss(view: Dictionary) -> Dictionary:
	if (view.get("won") != false or view.get("bonus", false) or view.get("order", "") != ""
			or not view.get("battle") is Dictionary or not view.get("members") is Array
			or view.members.size() != 1 or not view.members[0] is Dictionary
			or not view.get("slots") is Array or view.slots.size() != 5):
		return {}
	var row: Dictionary = view.members[0]
	if (not row.get("hero_id") is String or row.hero_id.is_empty() or row.get("hero_hp") != 0
			or view.slots.count("") != 4 or view.slots.count(row.hero_id) != 1
			or typeof(view.get("room")) not in [TYPE_INT, TYPE_FLOAT]
			or view.room != view.battle.get("room") or row.get("room") != view.room
			or view.room < 1 or view.room > 3):
		return {}
	return row


func _loss_event(view: Dictionary, row: Dictionary) -> String:
	_sign.hide()
	var report: Variant = row.get("threat_report")
	var fatal: Variant = report.get("fatal") if report is Dictionary else null
	var fallback := "Герой выбыл. Подробности последнего удара не сохранились."
	if not fatal is Dictionary or not Decisions.THREATS.has(fatal.get("threat")):
		return fallback
	for key in ["actor_id", "action_id", "tick"]:
		var value: Variant = fatal.get(key)
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value != int(value) or value <= 0:
			return fallback
	var ticks: Variant = view.battle.get("ticks")
	if (fatal.actor_id > 5 or fatal.tick < 16 or fatal.get("hero_id", row.hero_id) != row.hero_id
			or (ticks != null and (typeof(ticks) not in [TYPE_INT, TYPE_FLOAT] or fatal.tick >= ticks))):
		return fallback
	var line := "Враг №%d · %s · шаг %d" % [fatal.actor_id, Decisions.THREATS[fatal.threat], fatal.tick]
	var hit: Variant = view.battle.get("moment")
	if (not hit is Dictionary or hit.get("attack") != "counter" or hit.get("hp") != 0
			or hit.get("hero_id") != row.hero_id or hit.get("victim_id") != row.get("actor_id")):
		return line
	for key in ["actor_id", "action_id", "tick", "threat"]:
		if hit.get(key) != fatal[key]:
			return line
	if ticks != null and _sign.present(view, row.hero_id):
		line += "\nБлок %d · потеря здоровья %d" % [hit.blocked, hit.damage]
	return line


# Сначала совпавшая примерка, затем выбранный герой и автор события финала.
func _beneficiary(view: Dictionary) -> int:
	if not view.get("members") is Array:
		return -1
	var watched := ""
	for entry in Episodes.rooms(view):
		if not Sweep.report(entry.battle, entry.members, entry.attempt_id).is_empty() and entry.battle.sweep_pair.get("same_plan") == true:
			watched = entry.battle.sweep_pair.hero_id
			break
	var best := -1
	var priority := -1
	for i in view.members.size():
		var member: Dictionary = view.members[i]
		if Episodes.personal(view, member, true).is_empty():
			continue
		var rank := int(i == participant)
		if member.hero_id == view.get("review_hero"):
			rank = 2
		if member.hero_id == watched:
			return i
		if rank > priority:
			best = i
			priority = rank
	return best


# The personal counters describe the whole room, not battle.moment. Only
# two pressure contacts and no other contacts identify the pictured pair.
static func _pressure_pair(view: Dictionary, member: Dictionary) -> bool:
	if (not view.get("won") is bool or not Decisions._recorded(view, member)
			or not view.get("run_id") is String or view.run_id.is_empty()
			or view.get("id", view.run_id) != view.run_id or view.get("room") != member.room):
		return false
	var ids: Array = view.slots.filter(func(id): return id != "")
	if ids != view.members.map(func(row): return row.get("hero_id")):
		return false
	var loss: int = Decisions.counter(member.get("facts"), "simultaneous_loss")
	var report: Variant = member.get("threat_report")
	return (loss > 0 and loss == Decisions.counter(member, "damage_taken")
			and report is Dictionary and Decisions.counter(report.get("pressure"), "contacts") == 2
			and Decisions.counter(report.pressure, "hp_loss") == loss
			and Decisions.counter(report.get("flank"), "contacts") == 0
			and Decisions.counter(report.get("heavy"), "contacts") == 0)


func _draw_pair() -> void:
	if _pair_width > 0.0 and _personal.size.x >= _pair_width + 48:
		var left: float = (_personal.size.x - _pair_width) * 0.5
		PartyIntent.draw_mark(_personal, Vector2(left - 15, _personal.size.y * 0.5), "pair", 1.0)


func present(view: Dictionary, moment: Dictionary, can_open := false) -> void:
	_error.hide()
	jump.hide()
	participant = -1
	participant_id = ""
	var briefing: Dictionary = view.briefing if view.get("briefing") is Dictionary else {}
	var event := ""
	if _sign.present(view, moment.get("hero", "")):
		event = moment.brief
		for i in view.members.size():
			if view.members[i].hero_id == moment.hero:
				participant = i
				break
	elif view.get("battle") is Dictionary:
		event = view.battle.get("reason", "")
	if event.is_empty() and view.get("attempt_id") is String and not view.attempt_id.is_empty():
		event = briefing.get("outcome_text", "")
	var personal := ""
	var loss := solo_loss(view)
	var author := _beneficiary(view) if loss.is_empty() else -1
	if author >= 0:
		if participant >= 0:
			event = "Зал %d · №%s · %s" % [view.room, moment.hero, event]
		participant = author
	if participant >= 0:
		participant_id = view.members[participant].hero_id
	if not loss.is_empty():
		var seat: int = view.slots.find(loss.hero_id)
		var place := "Перед %d" % (seat + 1) if seat < 2 else "Тыл %d" % (seat - 1)
		personal = "№%s %s · %s · здоровье 0" % [loss.hero_id, loss.name, place]
		event = _loss_event(view, loss)
	elif participant >= 0:
		var member: Dictionary = view.members[participant]
		var action := Episodes.personal(view, member)
		if not action.is_empty():
			personal = "№%s %s   ·   %s" % [member.hero_id, member.name, action]
		elif int(member.get("interrupted", 0)) > 0:
			personal = "№%s %s   ·   сорвано атак за зал %d" % [member.hero_id, member.name, member.interrupted]
		elif typeof(member.get("hero_hp")) in [TYPE_INT, TYPE_FLOAT] and member.hero_hp >= 0:
			personal = "№%s %s   ·   здоровье в конце зала %d" % [member.hero_id, member.name, member.hero_hp]
	_pair_width = 0.0
	var owner: Dictionary = loss if not loss.is_empty() else (view.members[participant] if participant >= 0 else {})
	if not personal.is_empty() and _pressure_pair(view, owner):
		var line: String = "%s · удары по герою совпали в зале %d" % [personal, owner.room]
		var font: Font = _personal.get_theme_font("font")
		var width: float = font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		if width + 48 <= custom_minimum_size.x:
			_pair_width = width
			personal = line
	_personal.add_theme_font_size_override("font_size", 17 if _pair_width > 0 or personal.length() > 52 else 21)
	_show_line(_personal, personal)
	_personal.accessibility_name = personal
	_personal.queue_redraw()
	_show_line(_event, event if not event.is_empty() else view.get("message", ""))
	var progress := Income.series_progress(view)
	_show_line(_series, progress)
	var reward := _earned(view)
	var credit := Income.credited(view)
	if not credit.is_empty():
		var last := PackedStringArray()
		if view.won:
			for key in ["gold", "metal"]:
				if view.get(key) is String and not view[key].is_empty():
					last.append(view[key])
			var issued := _issued(view)
			if not issued.is_empty():
				last.append(issued)
			var goal := loot_outcome(view)
			if not goal.is_empty():
				last.append(goal)
		reward = credit
		if not last.is_empty():
			reward += "\nПоследний поход · " + " · ".join(last)
	elif not progress.is_empty() and not reward.is_empty():
		reward = "Последний поход · " + reward
	# Даже в архиве глава и открытые пути отражают состояние двора сейчас.
	var title: String = briefing.get("title", "")
	_chapter_caption = "Двор сейчас · " + title if not title.is_empty() else ""
	refresh_focus(view.focus if view.get("focus") is Dictionary else {})
	if goal_strip.visible and view.get("income") == null and not reward.is_empty():
		reward = "Зачислено отрядом · " + reward
	_reward.max_lines_visible = 3 if view.get("goal_name") is String and view.get("goal_selected") == true else 2
	_show_line(_reward, reward)
	if not credit.is_empty() and view.won:
		_reward.tooltip_text = credit + "\nПоследний поход · " + _earned(view)
	var paths := PackedStringArray()
	var routes: Variant = briefing.get("routes")
	if routes is Array:
		for route in routes:
			if route is Dictionary and route.get("title") is String and not route.title.is_empty():
				paths.append(route.title)
	_show_line(_routes, "На карте · " + "   /   ".join(paths) if not paths.is_empty() else briefing.get("text", ""))
	_choices.hide()
	links.clear()
	if not can_open or not routes is Array or paths.size() != routes.size() or paths.size() not in [1, 2]:
		return
	if briefing.get("stage") not in ["vaults", "pass", "promises", "eyes"]:
		return
	var pairs: Array[Vector2i] = []
	for route in routes:
		for key in ["route_id", "difficulty"]:
			var value: Variant = route.get(key)
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value < 0 or value > 255 or int(value) != value:
				return
		var pair := Vector2i(int(route.route_id), int(route.difficulty))
		if pair in pairs:
			return
		pairs.append(pair)
	for i in _choices.get_child_count():
		var button: Button = _choices.get_child(i)
		button.visible = i < pairs.size()
		if button.visible:
			button.text = "На карту · " + paths[i]
			button.tooltip_text = paths[i] + "\nВыбрать отряд. Отправка отдельно."
			links[button] = pairs[i]
	_routes.hide()
	_choices.show()


func refresh_focus(focus: Dictionary) -> void:
	goal_strip.size = Vector2(752, 58)
	var caption := _chapter_caption
	if goal_strip.present(focus):
		caption += ("    /    " if not caption.is_empty() else "") + "Сейчас в казне"
	_show_line(_chapter, caption)


# Выданный экземпляр до любых последующих изменений в кузнице.
static func _issued(view: Dictionary) -> String:
	var title: String = view.get("title", "")
	var id: Variant = view.get("find_id")
	if title.is_empty() or not id is String or id.is_empty():
		return title
	return "№%s %s" % [id, title]


static func loot_outcome(view: Dictionary) -> String:
	if view.get("goal_selected") != true or not view.get("goal_met") is bool:
		return ""
	var label := "Цель получена" if view.goal_met else "Цель не выпала"
	var goal: Variant = view.get("goal_name")
	if goal is String and not goal.is_empty():
		return label + " · " + goal
	return label


static func _earned(view: Dictionary) -> String:
	if not view.get("won", false):
		return ""
	var amounts := PackedStringArray()
	for key in ["gold", "experience", "metal", "fame"]:
		if not str(view.get(key, "")).is_empty():
			var amount := str(view[key])
			if key == "metal" and int(view.get("circle_metal", "0")) > 0:
				amount += " (из них от круга %s)" % view.circle_metal
			amounts.append(amount)
	var item := _issued(view)
	if not item.is_empty() and view.get("description") is String and not view.description.is_empty():
		item += " · " + view.description
	if not str(view.get("auto_metal", "")).is_empty():
		item += " · авторазбор +%s металла" % view.auto_metal
	if not item.is_empty():
		amounts.append(item)
	var goal := loot_outcome(view)
	if not goal.is_empty():
		amounts.append(goal)
	return "   ·   ".join(amounts)
