extends VBoxContainer

const Personal := preload("res://r02/progress/personal.gd")

const SKILLS := {"basic":"Обычный удар", "power_strike":"Мощный удар", "sweep":"Размах",
	"brace_hit":"Защитный удар", "cover":"Прикрытие", "sunder":"Пробой"}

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
			var value: String = member.mastery.get(key, "0")
			if value != "0":
				gains.append("%s +%s" % [SKILLS[key], value])
		lines.append("Мастерство · " + (", ".join(gains) if not gains.is_empty() else "без изменений"))
	return "\n".join(lines)


func present(view: Dictionary, active: bool) -> void:
	recent = []
	var income: Variant = view.get("income")
	var reason: String = view.get("stop_reason", "")
	var seconds: String = view.get("away_seconds", "0")
	var last: String = view.get("last_away_seconds", "0")
	var units := int(view.get("last_away_units", "0"))
	var personal: Variant = view.get("until_personal")
	visible = personal is Dictionary or income is Dictionary or not reason.is_empty() or int(seconds) > 0 or units > 0 or int(last) > 0
	if not visible:
		return
	var lines := PackedStringArray()
	if not reason.is_empty():
		lines.append(reason)
	if personal is Dictionary:
		var who := "Герой №" + str(personal.hero_id)
		var people: Array = income.members if income is Dictionary else view.get("members", [])
		for member in people:
			if member.hero_id == personal.hero_id:
				who = member.name
		lines.append("Условие серии · %s · %s" % [who, Personal.title(personal)])
	if units > 0 or int(last) > 0:
		var elapsed := duration(last)
		if units % 240 != 0:
			elapsed += " + %d/240 с" % (units % 240)
		lines.append("Последний перерыв · " + elapsed)
	if int(seconds) > 0:
		lines.append("Все перерывы серии · " + duration(seconds))
	_people.text = ""
	returns.hide()
	if income is Dictionary:
		lines.append("За все циклы   %s     ·     Побед  %s     ·     Поражений  %s" % [income.cycles, income.wins, income.losses])
		lines.append("Золото +%s     Металл +%s, в том числе за разбор +%s" % [income.gold, income.metal, income.auto_metal])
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
