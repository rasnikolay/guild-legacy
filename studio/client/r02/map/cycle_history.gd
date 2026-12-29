extends RefCounted

const Income := preload("res://r02/receipt/income.gd")


static func describe(view: Dictionary, fallback: String) -> String:
	# Совпадение общего интервала и снимков проверяет сессия. Одинаковая
	# длительность сама по себе не доказывает совпадение начала и конца.
	var rows: Array = view.get("groups", [])
	if not view.get("matched", false) or rows.is_empty():
		var reason: String = view.get("reason", "")
		return ("Нет сопоставимых полных циклов." if reason.is_empty() else reason) + "\n\n" + fallback
	var units := _units(rows.front().get("elapsed_units"))
	for row in rows:
		if units <= 0 or _units(row.get("elapsed_units")) != units or int(row.get("cycles", "0")) <= 0:
			return "Нет общего окна для полных циклов.\n\n" + fallback
	var heading := "Полные циклы · общий интервал с паузами · "
	if rows.size() == 1:
		heading = "Только этот отряд · Интервал отряда с паузами · "
	var lines := PackedStringArray([heading + _duration(units),
		"Фактические выплаты и личные зачёты. Неполные циклы не учитываются."])
	for row in rows:
		lines.append("\n%s · циклов %s · побед %s · поражений %s" % [_formation(row), row.cycles, row.wins, row.losses])
		var active := _units(row.get("active_units"))
		if active >= 0 and active <= units:
			lines.append("Активное время отряда · " + _duration(active))
		var steps := str(row.get("steps", ""))
		if steps.is_valid_int() and int(steps) > 0:
			lines.append("Шагов за полные циклы · " + steps)
		lines.append(_breakdown(row.get("activity"), active, units))
		lines.append("Всему отряду · золото +%s · металл +%s · вещей %s" % [row.gold, row.metal, row.loot])
		lines.append(Income.progress(row.members))
	return "\n".join(lines)


static func _units(value: Variant) -> int:
	# Reject a truncated or overflowing wire value before comparing intervals.
	if not value is String or not value.is_valid_int():
		return -1
	var count := int(value)
	return count if count >= 0 and str(count) == value else -1


static func _breakdown(activity: Variant, active: int, elapsed: int) -> String:
	var unknown := "Личная пауза и прочее время · нет раздельных данных"
	if not activity is Dictionary or active < 0 or active > elapsed or _units(activity.get("active_units")) != active:
		return unknown
	var paused := _units(activity.get("paused_units"))
	var other := _units(activity.get("other_units"))
	# Only validate the recorded partition. Never infer pause from elapsed time.
	if paused < 0 or paused > elapsed - active or other != elapsed - active - paused:
		return unknown
	return "Личная пауза · %s    Прочее время · %s" % [_duration(paused), _duration(other)]


static func _formation(row: Dictionary) -> String:
	# History can predate recorded seats. Never infer them from the editor.
	var slots = row.get("slots")
	if not slots is Array or slots.size() != 5:
		return row.title
	var names := {}
	for member in row.members:
		names[member.hero_id] = member.name
	var places := PackedStringArray()
	for i: int in slots.size():
		var id = slots[i]
		if id == null or id == "":
			continue
		if not names.has(id):
			return row.title
		var place := "Перед %d" % (i + 1) if i < 2 else "Тыл %d" % (i - 1)
		places.append("%s — %s" % [place, names[id]])
		names.erase(id)
	if not names.is_empty() or places.is_empty():
		return row.title
	return " · ".join(places)


static func _duration(units: int) -> String:
	var elapsed := "%d с" % (units / 240)
	if units % 240 != 0:
		elapsed += " + %d/240 с" % (units % 240)
	return elapsed
