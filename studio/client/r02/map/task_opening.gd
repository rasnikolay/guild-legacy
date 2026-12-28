extends RefCounted


static func _count(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= 4294967295 and value == int(value)


# Предзаполненные строки принадлежат своей дороге. Ответ отдельного
# opening дополнительно содержит пару дороги и всегда стоит перед ними.
static func forecast(route: Dictionary, slots: Array) -> Dictionary:
	if (slots.size() != 5 or route.get("unlocked") != true or not route.get("openings") is Array
			or not _count(route.get("id")) or not _count(route.get("difficulty"))):
		return {}
	var ids := []
	for id in slots:
		if not id is String or id in ids:
			return {}
		if not id.is_empty():
			ids.append(id)
	if ids.is_empty():
		return {}
	for entry in route.openings:
		if not entry is Dictionary or entry.get("slots") != slots:
			continue
		if (entry.get("route_id", route.id) != route.id or entry.get("difficulty", route.difficulty) != route.difficulty
				or entry.get("hero_ids") != ids or not entry.get("opening") is Array):
			return {}
		var first := {}
		for room in entry.opening:
			if not room is Dictionary or room.get("room") != 1:
				continue
			if not first.is_empty():
				return {}
			first = room
		return _threat(first)
	return {}


static func _threat(room: Dictionary) -> Dictionary:
	var risk: Variant = room.get("risk")
	var first: Variant = room.get("first_threat")
	if not risk is Dictionary or not first is Dictionary:
		return {}
	var result := {"room":1}
	# Направления включают все первые замахи. В один такт попадёт лишь часть.
	for key in ["front", "back", "heavy"]:
		if not _count(risk.get(key)):
			return {}
		result[key] = int(risk[key])
	for key in ["contact_tick", "hits", "raw_damage"]:
		if not _count(first.get(key)) or first[key] == 0:
			return {}
		result[key] = int(first[key])
	if result.raw_damage > result.front + result.back + result.heavy:
		return {}
	return result


# Общий заголовок колонки задаёт зал и условие «до защиты».
static func lines(forecast: Dictionary) -> PackedStringArray:
	if forecast.get("room") != 1:
		return PackedStringArray()
	for key in ["front", "back", "heavy", "contact_tick", "hits", "raw_damage"]:
		if not forecast.get(key) is int:
			return PackedStringArray()
	var directions := "Фронт %d · тыл %d · тяжёлые %d" % [forecast.front, forecast.back, forecast.heavy]
	var first := "Шаг %d · ударов %d · урон %d" % [forecast.contact_tick, forecast.hits, forecast.raw_damage]
	if directions.length() > 32 or first.length() > 32:
		return PackedStringArray()
	return PackedStringArray([directions, first])
