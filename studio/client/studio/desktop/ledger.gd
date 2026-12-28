extends RefCounted

## Одна проекция ответа home. Между снимками ничего не начисляется.
const NAMES := {"gold":"Золото", "metal":"Металл", "alloy":"Сплав"}
var stocks := {}
var rates := {}
var series := PackedStringArray()
var people := PackedStringArray()
var founder_line := ""
var free := 0
var busy := 0
var counted := false


func _init(home: Dictionary) -> void:
	var yard: Dictionary = home.get("yard", {})
	var flows: Dictionary = yard.get("flows", {})
	for key: String in NAMES:
		if key == "alloy" and (not yard.get("workshop", false) or not home.has(key)):
			continue
		stocks[key] = home.get(key, "")
		rates[key] = _rate(flows.get(key))
	_roster(home, yard)
	_receipts(home)


static func exact(value: String) -> String:
	if value.is_empty():
		return "—"
	var first := 1 if value[0] in ["+", "-"] else 0
	for i in range(value.length() - 3, first, -3):
		value = value.insert(i, " ")
	return value


static func _signed(amount: int) -> String:
	return ("+" if amount > 0 else "") + str(amount)


# Пустой список подтверждает отсутствие источников. Пропущенная или
# неполная строка не даёт основания объявить нулевой либо частичный итог.
static func _rate(rows: Variant) -> Dictionary:
	if not rows is Array:
		return {}
	var sources := {}
	var total := 0
	for row in rows:
		if not row is Dictionary or not row.get("per_minute") is String \
				or not row.get("title") is String or row.title.is_empty() \
				or not row.get("id") is String or row.id.is_empty() or sources.has(row.id):
			return {}
		var raw: String = row.per_minute.trim_prefix("+")
		if not raw.is_valid_int() or str(raw.to_int()) != raw or row.per_minute.begins_with("+-"):
			return {}
		var amount := raw.to_int()
		var next := total + amount
		if (amount > 0 and next < total) or (amount < 0 and next > total):
			return {}
		total = next
		var text := "%s  %s/мин" % [row.title, exact(_signed(amount))]
		if not str(row.get("reason", "")).is_empty():
			text += " · " + str(row.reason)
		sources[row.id] = text
	return {"net":_signed(total), "sources":sources.values()}


func _roster(home: Dictionary, yard: Dictionary) -> void:
	var founder: String = home.get("founder_id", "")
	var available := {}
	for row in yard.get("heroes", []):
		var id: String = row.get("hero_id", "")
		if not id.is_empty() and row.get("free") is bool:
			available[id] = available.get(id, true) and row.free
	var tasks := {}
	for run in home.get("runs", []):
		for slot in run.get("slots", []):
			if not str(slot).is_empty() and not str(run.get("title", "")).is_empty():
				tasks[slot] = ("Поход на паузе · " if run.get("paused") else "В походе · ") + run.title
	var seen := {}
	var line: Variant = yard.get("line")
	for hero in home.get("heroes", []):
		var id: String = hero.get("id", "")
		if id.is_empty() or seen.has(id):
			continue
		seen[id] = true
		var name := "%s №%s" % [hero.name, id]
		var status := "Занятость неизвестна"
		if available.has(id):
			if available[id]:
				status = "Свободен"
				if id != founder:
					free += 1
			else:
				status = tasks.get(id, hero.get("busy_reason", ""))
				if status.is_empty():
					status = "Занят"
				if id != founder:
					busy += 1
		if line is Array:
			name += " · " + ("В строю" if id in line else "Резерв")
		if id == founder:
			founder_line = name + " · " + status
		else:
			people.append(name + " · " + status)
	counted = seen.has(founder) and available.size() == seen.size() and free + busy == seen.size() - 1


func _receipts(home: Dictionary) -> void:
	var seen := {}
	for row in home.get("runs", []) + home.get("reports", []):
		var id: String = row.get("assignment_id", "")
		var income: Variant = row.get("income")
		if id.is_empty() or seen.has(id) or not income is Dictionary \
				or not income.get("cycles") is String or income.cycles == "0":
			continue
		# income.metal уже включает автоматический разбор. В журнале и пути
		# одно назначение может присутствовать одновременно.
		var amounts := PackedStringArray()
		for key: String in stocks:
			if income.get(key) is String and income[key] != "0":
				var amount: String = NAMES[key] + " +" + exact(income[key])
				if key == "metal" and income.get("auto_metal", "0") != "0":
					amount += " (из них за разбор %s)" % exact(income.auto_metal)
				amounts.append(amount)
		if not amounts.is_empty():
			seen[id] = true
			series.append("%s №%s · завершено вылазок %s\n%s" % [
				row.get("title", "Серия"), id, exact(income.cycles), "   ·   ".join(amounts)])


func count_text() -> String:
	return "Свободно %d · Занято %d" % [free, busy] if counted else "Занятость неизвестна"


func rate_text(key: String) -> String:
	var rate: Dictionary = rates[key]
	if rate.is_empty():
		return "Темп неизвестен"
	if rate.sources.is_empty():
		return "Нет постоянного потока"
	return exact(rate.net) + "/мин"
