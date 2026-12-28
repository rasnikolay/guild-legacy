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


# Карточка двора не хранит ключей. На каждом ответе сверяем обе стороны выбора.
static func help_review(origin: Dictionary, home: Dictionary, view: Dictionary) -> Dictionary:
	if (preload("res://studio/briefing.gd").help_origin(home) != origin.address
			or view.get("hero_id") != origin.address.hero_id or view.get("busy_reason","") != "" or view.get("support_enabled") != true
			or not view.get("skills") is Dictionary or not view.skills.get("actions") is Array):
		return {}
	var skills: Dictionary = view.skills
	var state := {}
	for field in ["secondary","passive","branch","reserve","reaction"]:
		if not skills.get(field) is String:
			return {}
		state[field] = skills[field]
	if (state.secondary if state.secondary in ["cover","mend"] else "") != origin.address.selected:
		return {}
	var rows := {}
	for action: Dictionary in skills.actions:
		if action.get("id") not in ["cover","mend"]:
			continue
		var active: bool = action.id == state.secondary
		if (rows.has(action.id) or action.get("category") != "secondary" or action.get("selected") != active
				or action.get("busy_reason") != "" or action.get("gold") != 0 or action.get("metal") != 0
				or (not active and (action.get("available") != true or not free_choice(action)))):
			return {}
		rows[action.id] = action
	if rows.size() != 2 or origin.id not in origin.address.action_ids:
		return {}
	var row: Dictionary = rows[origin.id]
	if not row.get("effect") is String or not row.get("title") is String:
		return {}
	state.title = row.title
	state.effect = row.effect
	var offer: Variant = view.get("skill_offer")
	if origin.has("state"):
		if (state != origin.state or not offer is Dictionary or not free_choice(offer)
				or offer.get("hero_id") != view.hero_id or offer.get("id") != origin.id
				or offer.get("effect") != state.effect or offer.get("title") != state.title):
			return {}
		return {"key":offer.key,"state":state}
	return {} if offer != null else {"key":row.key,"state":state}


static func help_applied(origin: Dictionary, home: Dictionary, view: Dictionary) -> bool:
	var address := preload("res://studio/briefing.gd").help_origin(home)
	if (address.get("selected") != origin.id or address.get("campaign_id") != origin.address.campaign_id
			or address.hero_id != origin.address.hero_id or address.revision != str(int(origin.address.revision) + 1)
			or view.get("hero_id") != address.hero_id or view.get("skill_offer") != null
			or not view.get("skills") is Dictionary or not view.skills.get("actions") is Array):
		return false
	var skills: Dictionary = view.skills
	var chosen: Array = skills.actions.filter(func(row): return row.get("category") == "secondary" and row.get("selected") == true)
	return (chosen.size() == 1 and chosen[0].get("id") == origin.id and skills.get("secondary") == origin.id
		and skills.get("passive") == origin.state.passive and skills.get("branch") == origin.state.branch
		and skills.get("reserve") == "none" and skills.get("reaction") == "none")
