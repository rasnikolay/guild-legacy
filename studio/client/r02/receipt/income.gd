extends VBoxContainer

const Amount := preload("res://r02/insignia/goal_strip.gd")
const Personal := preload("res://r02/progress/personal.gd")

const SKILLS := {"basic":"Обычный удар", "power_strike":"Мощный удар", "sweep":"Размах",
	"brace_hit":"Защитный удар", "cover":"Прикрытие", "sunder":"Пробой"}

# Личная цель серии фиксируется при отправке. Сегодняшний набор мог измениться.
const GOAL_SKILL := {"rally":"cover", "warden":"cover", "assault":"sweep", "defense":"brace_hit",
	"breaker":"sunder", "relay":"sunder", "medic":"mend"}

var remaining := Button.new()
var _goal := Label.new()
var personal_path := {}
var finds := Button.new()
var returns := Button.new()
var recent: Array = []
var _totals := Label.new()
var _people := Label.new()
var _last := Label.new()


func _ready() -> void:
	custom_minimum_size.x = 720
	size_flags_horizontal = SIZE_SHRINK_CENTER
	add_theme_constant_override("separation", 12)
	_line(_totals, Color("#ffda99"))
	_line(_goal, Color("#cee2e7"))
	add_child(remaining)
	remaining.custom_minimum_size.y = 46
	remaining.clip_text = true
	remaining.add_theme_font_size_override("font_size", 17)
	var actions := HBoxContainer.new()
	add_child(actions)
	actions.add_theme_constant_override("separation", 12)
	for button in [finds, returns]:
		actions.add_child(button)
		button.custom_minimum_size.y = 46
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 17)
	finds.text = "Находки"
	returns.text = "Авторазбор и возврат"
	_line(_people, Color("#cee2e7"))
	_line(_last, Color("#ffda99"))


func _line(label: Label, tint: Color) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 17)
	label.add_theme_color_override("font_color", tint)
	add_child(label)


static func duration(seconds: String) -> String:
	var elapsed := int(seconds)
	return "%d ч %02d мин %02d с" % [elapsed / 3600, (elapsed / 60) % 60, elapsed % 60]


static func healing_line(member: Dictionary) -> String:
	if not member.get("healing") is Dictionary:
		return ""
	var h: Dictionary = member.healing
	return "Лечение · восстановлено %s, получено %s · применений %s · мастерство +%s" % [
		h.given, h.received, h.uses, h.mastery]


static func _counter(value: Variant) -> bool:
	return value is String and value.is_valid_int() and int(value) >= 0 and str(int(value)) == value


static func _same_assignment(view: Dictionary) -> bool:
	var run: Variant = view.get("run_id")
	return (run is String and not run.is_empty() and view.get("assignment_id") == run
			and view.get("id") == run and view.get("attempt_id") is String and not view.attempt_id.is_empty())


# В секунде 240 единиц. Округляем общую сумму один раз, до десятых.
static func _clock(units: int) -> String:
	var tenths := units / 24 + int(units % 24 >= 12)
	if tenths == 0:
		return "менее 0,1 с"
	if tenths < 600:
		return "%d,%d с" % [tenths / 10, tenths % 10]
	var minutes := tenths / 600
	var prefix := "%d ч %02d мин" % [minutes / 60, minutes % 60] if minutes >= 60 else "%d мин" % minutes
	return "%s %02d,%d с" % [prefix, (tenths / 10) % 60, tenths % 10]


# Сеанс сверяет попытку с наблюдением. Время общего окна может расти
# после завершения этого отряда, поэтому читаем только его active_units.
static func combat_time(view: Dictionary) -> String:
	var timing: Variant = view.get("timing")
	if (not timing is Dictionary or not _same_assignment(view) or not view.get("won") is bool
			or not _counter(view.get("steps")) or view.steps == "0"):
		return ""
	for field in ["steps", "cycles", "active_units"]:
		if not _counter(timing.get(field)) or timing[field] == "0":
			return ""
	var steps := int(timing.steps)
	var units := int(timing.active_units)
	var cycles := int(timing.cycles)
	# Каждый шаг на доступных скоростях занимает от 1 до 4 единиц.
	if units < steps or (units - 1) / 4 >= steps or steps - int(view.steps) < cycles - 1:
		return ""
	if cycles == 1 and timing.steps != view.steps:
		return ""
	var activity: Variant = timing.get("activity")
	if activity != null and (not activity is Dictionary or activity.get("active_units") != timing.active_units):
		return ""
	var report: Variant = view.get("income")
	if report == null:
		return "В бою " + _clock(units) if cycles == 1 else ""
	if (not report is Dictionary or report.get("cycles") != timing.cycles
			or not _counter(report.get("wins")) or not _counter(report.get("losses"))
			or cycles - int(report.wins) != int(report.losses)
			or int(report.losses) != int(not view.won)):
		return ""
	return "Серия · в бою " + _clock(units)


# Доход одной группы по завершённому назначению. Вклад в цель гильдии
# может включать другие группы и не участвует в этом расчёте.
static func credited(view: Dictionary) -> String:
	var report: Variant = view.get("income")
	if (not report is Dictionary or not _same_assignment(view)
			or not _counter(report.get("cycles")) or report.cycles == "0"
			or not _counter(report.get("gold")) or not _counter(report.get("metal"))):
		return ""
	return "Зачислено отрядом за серию · золото +%s · металл +%s" % [report.gold, report.metal]


static func series_progress(view: Dictionary) -> String:
	var goal: Variant = view.get("until_personal")
	var income: Variant = view.get("income")
	if (not goal is Dictionary or not GOAL_SKILL.has(goal.get("id"))
			or not goal.get("hero_id") is String or goal.hero_id.is_empty()
			or not income is Dictionary or not income.get("members") is Array):
		return ""
	var member := {}
	for row in income.members:
		if row is Dictionary and row.get("hero_id") == goal.hero_id:
			if not member.is_empty():
				return ""
			member = row
	if not _counter(member.get("xp")) or not member.get("mastery") is Dictionary:
		return ""
	var key: String = GOAL_SKILL[goal.id]
	var gain: Variant = member.mastery.get(key)
	if not _counter(gain):
		return ""
	var change: String = "без зачёта" if gain == "0" else "+" + str(gain)
	var skill: String = "Лечение" if key == "mend" else SKILLS[key]
	return "За серию · №%s · %s %s · опыт +%s" % [goal.hero_id, skill, change, member.xp]


static func progress(members: Array) -> String:
	var lines := PackedStringArray()
	for member in members:
		lines.append("%s №%s · опыт +%s" % [member.name, member.hero_id, member.xp])
		var healing := healing_line(member)
		if not healing.is_empty():
			lines.append(healing)
		elif member.get("mastery") is Dictionary and member.mastery.get("mend") != null:
			lines.append("Лечение · мастерство +%s" % member.mastery.mend)
		if not member.get("mastery") is Dictionary:
			lines.append("Прирост мастерства не записан.")
			continue
		var gains := PackedStringArray()
		for key in SKILLS:
			var value: Variant = member.mastery.get(key)
			if _counter(value) and value != "0":
				gains.append("%s +%s" % [SKILLS[key], value])
		if not gains.is_empty():
			lines.append("Мастерство · " + ", ".join(gains))
		elif SKILLS.keys().all(func(key): return member.mastery.get(key) == "0") and member.mastery.get("mend") == "0":
			lines.append("Мастерство · без изменений")
	return "\n".join(lines)


func _remainder(view: Dictionary, stop: Dictionary) -> void:
	for member in view.get("members", []):
		if member.hero_id != stop.hero_id or not member.get("path") is Dictionary:
			continue
		var path := Personal.choose(member.path, stop.id)
		if path.hero_id != stop.hero_id or path.id != stop.id:
			continue
		for mark in path.milestones:
			if mark.id != stop.id:
				continue
			var lines := PackedStringArray()
			if mark.reached:
				lines.append("Сейчас · личный рубеж достигнут.")
			else:
				var missing := PackedStringArray()
				if mark.missing_level > 0:
					missing.append("уровней %d" % mark.missing_level)
				if mark.missing_uses > 0:
					missing.append("зачётов «%s» %d" % [path.get("skill_title", "Прикрытие"), mark.missing_uses])
				lines.append("Сейчас осталось · " + ", ".join(missing))
			var target := Personal.return_path(member, stop.id)
			if not target.is_empty() and (not mark.reached or target.has("return_step")):
				for key in ["change_hint", "resume_hint"]:
					if not path.get(key, "").is_empty():
						lines.append(path[key])
				personal_path = {"hero_id":path.hero_id, "id":path.id}
				remaining.text = Personal.caption(target) + " · " + member.name
				remaining.tooltip_text = "Пересчитать путь героя. Отправка и покупка только вручную."
				remaining.show()
			if view.get("set_target") is Dictionary:
				var item: Dictionary = view.set_target
				if item.id.is_empty():
					lines.append("Цель набора не найдена. «Ещё раз» откроет карту для ручного поиска.")
				else:
					lines.append("Первая находка №%s уже получена." % item.id)
			_goal.text = "\n".join(lines)
			_goal.show()
			return


# Условие закреплено за серией. selected означает оплату, отметка дерева
# показывается отдельно в обзоре. О причине остановки сообщает только stop_reason.
static func _series_goal(view: Dictionary) -> String:
	var goal: Variant = view.get("series_focus")
	if (not goal is Dictionary or not goal.get("id") is String or goal.id.is_empty()
			or goal.id != view.get("until_focus") or not goal.get("title") is String
			or goal.title.strip_edges().is_empty() or not goal.get("selected") is bool
			or not goal.get("funded") is bool or (goal.selected and goal.funded)):
		return ""
	var gold := Amount._amount(goal.get("missing"), "gold")
	var metal := Amount._amount(goal.get("missing"), "metal")
	if gold < 0 or metal < 0 or ((goal.selected or goal.funded) and (gold > 0 or metal > 0)):
		return ""
	var state := "Сейчас средств хватает"
	if goal.selected:
		state = "Уже оплачено"
	elif gold > 0 or metal > 0:
		var missing := PackedStringArray()
		if gold > 0:
			missing.append("%d золота" % gold)
		if metal > 0:
			missing.append("%d металла" % metal)
		state = "Сейчас не хватает " + " и ".join(missing)
	elif not goal.funded:
		state = "Сейчас оплата недоступна"
	return "Условие серии · накопить на «%s»\n%s" % [goal.title, state]


# Активная сводка приходит из home.runs. У неё id назначения вместо run_id.
# Счётчики относятся ко всей серии, без снимка до перерыва разность неизвестна.
static func _current_run(view: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var id: Variant = view.get("id")
	if (not _counter(id) or id == "0" or id != view.get("assignment_id")
			or not _counter(view.get("attempt_id")) or view.attempt_id == "0"
			or view.has("won") or not view.get("income") is Dictionary
			or not view.get("paused") is bool or not view.get("away") is bool
			or not view.get("repeat") is bool or typeof(view.get("speed")) not in [TYPE_INT, TYPE_FLOAT]
			or view.speed != int(view.speed) or int(view.speed) not in [1, 2, 4]):
		return lines
	var tally: Dictionary = view.income
	if not view.get("slots") is Array or view.slots.size() != 5:
		return lines
	var party := PackedStringArray()
	for member in tally.members:
		if not _counter(member.hero_id) or view.slots.count(member.hero_id) != 1:
			return lines
		party.append("№" + member.hero_id)
	if party.is_empty() or party.size() != 5 - view.slots.count(""):
		return lines
	var current := "В строю %s · поход №%s" % [", ".join(party), view.attempt_id]
	if (view.get("cycle") == 1 and tally.get("cycles") == "0"
			and tally.get("wins") == "0" and tally.get("losses") == "0"):
		current += " · первый поход ещё не завершён"
	lines.append(current)
	if view.get("goal_selected") == true and view.get("goal_name") is String and not view.goal_name.is_empty():
		lines.append("Цель · " + view.goal_name)
	if not view.repeat:
		lines.append("Текущий поход ещё идёт. Следующий сам не начнётся." if not view.paused else "Поход на паузе. Следующий сам не начнётся.")
	if view.paused:
		lines.append("Чтобы продолжить, во дворе выберите «Смотреть» → «▶ ×%d»." % int(view.speed))
	if not view.away:
		lines.append("После закрытия игры этот отряд не продвинется.")
	elif view.paused:
		lines.append("Пока стоит пауза, АФК тоже ждёт.")
	elif view.repeat:
		lines.append("АФК с повтором включён и после закрытия игры.")
	else:
		lines.append("АФК действует только до конца этого похода.")
	return lines


func present(view: Dictionary, active: bool) -> void:
	remaining.hide()
	_goal.hide()
	personal_path = {}
	recent = []
	var income: Variant = view.get("income")
	var reason: String = view.get("stop_reason", "")
	var seconds: String = view.away_seconds if _counter(view.get("away_seconds")) else "0"
	var last: String = view.last_away_seconds if not view.has("last_away_units") and _counter(view.get("last_away_seconds")) else "0"
	var units: int = int(view.last_away_units) if _counter(view.get("last_away_units")) else 0
	var personal: Variant = view.get("until_personal")
	visible = personal is Dictionary or income is Dictionary or not reason.is_empty() or int(seconds) > 0 or units > 0 or int(last) > 0
	if not visible:
		return
	var lines := PackedStringArray()
	var interval: Variant = view.get("break_text")
	if interval is String and not interval.is_empty() and income is Dictionary:
		lines.append(interval)
	if income is Dictionary and personal == null:
		var condition := _series_goal(view)
		if not condition.is_empty():
			lines.append(condition)
	if not reason.is_empty():
		lines.append(reason)
	if personal is Dictionary:
		if not active:
			_remainder(view, personal)
		var who := "Герой №" + str(personal.hero_id)
		var people: Array = income.members if income is Dictionary else view.get("members", [])
		for member in people:
			if member.hero_id == personal.hero_id:
				who = "№%s %s" % [personal.hero_id, member.name]
		lines.append("Условие серии · %s · %s" % [who, Personal.title(personal)])
	if (0 < units and units <= 8 * 3600 * 240) or (0 < int(last) and int(last) <= 8 * 3600):
		var elapsed := duration(str(units / 240) if units > 0 else last)
		if units % 240 != 0:
			elapsed += " + %d/240 с" % (units % 240)
		lines.append("Последний перерыв · " + elapsed)
	if active:
		lines.append_array(_current_run(view))
	if int(seconds) > 0:
		lines.append("Все перерывы серии · " + duration(seconds))
	_people.text = ""
	returns.hide()
	if income is Dictionary:
		lines.append("За все циклы   %s     ·     Побед  %s     ·     Поражений  %s" % [income.cycles, income.wins, income.losses])
		lines.append("Золото +%s     Металл +%s, в том числе за разбор +%s" % [income.gold, income.metal, income.auto_metal])
		if int(income.get("circle_metal", "0")) > 0:
			lines.append("Из общего металла от круга гильдии  +%s" % income.circle_metal)
		if int(income.get("alloy", "0")) > 0:
			lines.append("Сплав за серию · +" + str(income.alloy))
		lines.append("Вещей %s   ·   оставлено %s   ·   разобрано %s   ·   целей получено %s" % [
			income.loot, income.kept, income.salvaged, income.targets])
		_people.text = progress(income.members)
		recent = income.recent_ids.duplicate()
		returns.visible = income.salvaged != "0"
		if returns.visible:
			lines.append("Проверьте возврат до следующей отправки.")
	_totals.text = "\n".join(lines)
	finds.visible = not recent.is_empty()
	finds.text = "Находки · последние %d" % recent.size()
	_last.visible = not active
	_last.text = "Последний поход · награды и разбор боя"
