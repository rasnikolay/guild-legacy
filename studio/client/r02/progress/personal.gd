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


static func defense_choice(view: Dictionary) -> String:
	var skills: Dictionary = view.get("skills", {})
	if skills.get("secondary") != "brace_hit" or skills.get("branch") != "defense":
		return ""
	match skills.get("reaction"):
		"none": return "reaction_defense"
		"defense": return "reaction_none"
	return ""


static func free_choice(row: Dictionary) -> bool:
	return (row.get("gold") == 0 and row.get("metal") == 0
		and row.get("key") is String and not row.key.is_empty())


static func reaction_address(view: Dictionary, account: Dictionary, id: String) -> Dictionary:
	var skills: Dictionary = view.get("skills", {})
	if (view.get("options_enabled") != true or view.get("reactions_enabled") != true
			or view.get("hero_id") != account.get("hero_id") or not account.get("heroes") is Array):
		return {}
	for field in ["campaign_id","revision","hero_id"]:
		if not account.get(field) is String or account[field].is_empty():
			return {}
	var people: Array = account.heroes.filter(func(h): return h.get("id") == account.hero_id)
	if people.size() != 1 or people[0].get("busy_reason") != "":
		return {}
	if (id not in ["reaction_none","reaction_defense"] or (id != defense_choice(view)
			and not (id == "reaction_none" and skills.get("reaction") == "assault"
			and skills.get("secondary") == "sweep" and skills.get("branch") == "assault"))):
		return {}
	var rows := {}
	for row: Dictionary in skills.get("actions",[]):
		if rows.has(row.id):
			return {}
		rows[row.id] = row
	var action: Dictionary = rows.get(id,{})
	var active: String = "reaction_" + skills.reaction
	if (not free_choice(action) or action.get("selected") != false or action.get("available") != true
			or action.get("busy_reason","") != "" or action.get("category") != "reaction" or rows.get(active,{}).get("selected") != true
			or rows.get(skills.secondary,{}).get("selected") != true or rows.get(skills.branch,{}).get("selected") != true):
		return {}
	return {"campaign_id":account.campaign_id,"revision":account.revision,"hero_id":account.hero_id,
		"id":id,"secondary":skills.secondary,"branch":skills.branch,"reaction":skills.reaction,
		"title":action.title,"effect":action.effect}
