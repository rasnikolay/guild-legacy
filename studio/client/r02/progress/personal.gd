extends RefCounted

const TITLES := {"rally":"Воодушевление", "relay":"Эстафета", "medic":"Медик",
	"assault":"Натиск", "defense":"Оборона", "warden":"Страж", "breaker":"Пробойник"}


static func paths(root: Dictionary) -> Array:
	var result := [root]
	for row in root.get("alternatives", []):
		if row.hero_id == root.hero_id and TITLES.has(row.id):
			result.append(row)
	return result


static func choose(root: Dictionary, id: String) -> Dictionary:
	for row in paths(root):
		if row.id == id:
			return row
	return root


static func title(row: Dictionary) -> String:
	return row.get("title", TITLES.get(row.id, row.id))
