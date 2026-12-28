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


# Данные итога задают только адрес перехода. Ключ действия выдаёт свежая карточка.
static func return_path(member: Dictionary, id: String) -> Dictionary:
	if not member.get("path") is Dictionary or member.path.hero_id != member.hero_id:
		return {}
	var path := choose(member.path, id)
	if not id.is_empty() and path.id != id:
		return {}
	if not path.has("return_step"):
		return path
	var step: Variant = path.return_step
	if not step is Dictionary or step.get("hero_id") != member.hero_id or step.get("id") != path.id:
		return {}
	if step.get("status") not in ["busy", "ready", "pending"]:
		return {}
	return path


static func caption(path: Dictionary) -> String:
	var step: Dictionary = path.get("return_step", {})
	match step.get("status", ""):
		"busy":
			return "Герой занят · посмотреть путь"
		"ready":
			return "Выбрать · " + str(step.title)
	return "К рубежу «%s»" % title(path)
