extends RefCounted


static func _count(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= 4294967295 and value == int(value)


# У отдельного opening нет собственного ключа или ревизии. Их задаёт
# показ карты, который выдал обе дороги, и запрос с ключом своей дороги.
static func source(routes: Array, home: Dictionary) -> Dictionary:
	for field in ["campaign_id","revision"]:
		if not home.get(field) is String or home[field].is_empty():
			return {}
	var keys := {}
	for row: Dictionary in routes:
		if (row.get("id") != 8 and row.get("id") != 9) or row.get("difficulty") != 0:
			continue
		if (row.get("unlocked") != true or row.get("grant_version") != 5 or row.get("location_id") != 14
				or not row.get("key") is String or row.key.is_empty() or keys.has(int(row.id)) or row.key in keys.values()
				or not row.get("tasks") is Array):
			return {}
		var partner := 9 if row.id == 8 else 8
		if not row.tasks.any(func(link): return link is Dictionary and link.get("route_id") == partner and link.get("difficulty") == 0):
			return {}
		keys[int(row.id)] = row.key
	return {"campaign_id":home.campaign_id,"revision":home.revision,"routes":keys} if keys.size() == 2 else {}


# Предзаполненные строки принадлежат своей дороге. Ответ отдельного
# opening дополнительно содержит пару дороги и всегда стоит перед ними.
static func forecast(route: Dictionary, slots: Array, with_target := false) -> Dictionary:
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
		var result := _threat(first)
		if (with_target and not result.is_empty() and entry.get("route_id") == route.id
				and entry.get("difficulty") == route.difficulty and entry.get("key",route.key) == route.key
				and entry.get("grant_version",route.grant_version) == route.grant_version):
			var target: Variant = first.get("first_target")
			if (target is Dictionary and _count(target.get("slot")) and target.slot < slots.size()
					and target.get("hero_id") is String and not target.hero_id.is_empty()
					and target.hero_id == slots[int(target.slot)] and target.hero_id.is_valid_int()
					and target.hero_id.left(1) not in ["0","+","-"] and _count(first.get("targets")) and _count(first.get("shield"))):
				result.first_target = target
		return result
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
