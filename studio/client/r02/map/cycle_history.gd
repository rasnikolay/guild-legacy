extends RefCounted

const Income := preload("res://r02/receipt/income.gd")


static func describe(view: Dictionary, fallback: String) -> String:
	# Совпадение общего интервала и снимков проверяет сессия. Одинаковая
	# длительность сама по себе не доказывает совпадение начала и конца.
	var rows: Array = view.get("groups", [])
	if not view.get("matched", false) or rows.is_empty():
		var reason: String = view.get("reason", "")
		return ("Нет сопоставимых полных циклов." if reason.is_empty() else reason) + "\n\n" + fallback
	var units := int(rows.front().get("elapsed_units", "0"))
	for row in rows:
		if units <= 0 or int(row.get("elapsed_units", "0")) != units or int(row.get("cycles", "0")) <= 0:
			return "Нет общего окна для полных циклов.\n\n" + fallback
	var lines := PackedStringArray(["Полные циклы · общий интервал с паузами · " + _duration(units),
		"Фактические выплаты и личные зачёты. Неполные циклы не учитываются."])
	for row in rows:
		lines.append("\n%s · циклов %s · побед %s · поражений %s" % [row.title, row.cycles, row.wins, row.losses])
		if row.get("active_units") != null and str(row.active_units).is_valid_int():
			var active := int(row.active_units)
			if active >= 0 and active <= units:
				lines.append("Активное время отряда · " + _duration(active))
		var steps := str(row.get("steps", ""))
		if steps.is_valid_int() and int(steps) > 0:
			lines.append("Шагов за полные циклы · " + steps)
		lines.append("Всему отряду · золото +%s · металл +%s · вещей %s" % [row.gold, row.metal, row.loot])
		lines.append(Income.progress(row.members))
	return "\n".join(lines)


static func _duration(units: int) -> String:
	var elapsed := "%d с" % (units / 240)
	if units % 240 != 0:
		elapsed += " + %d/240 с" % (units % 240)
	return elapsed
