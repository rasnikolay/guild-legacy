extends RefCounted

const Paths := preload("res://r02/map/repeat_paths.gd")
const Income := preload("res://r02/receipt/income.gd")


# Карта передаёт свежие ответы opening первыми. Пустые rooms означают,
# что для примерки ещё нужен ответ на тех же условиях с предложенными местами.
static func preview(route: Dictionary, slots: Array, goal: Dictionary) -> Dictionary:
	var skill: String = Income.GOAL_SKILL.get(goal.get("id"), "")
	if skill not in ["sweep", "cover"] or slots.size() != 5 or not route.get("openings") is Array:
		return {}
	var members := []
	for id in slots:
		if id == "":
			continue
		if not id is String or not id.is_valid_int() or int(id) <= 0 or str(int(id)) != id or id in members:
			return {}
		members.append(id)
	if members.size() != 3 or goal.get("hero_id") not in members:
		return {}
	var source := _entry(route, slots, members)
	var before := Paths.targets(source)
	if before.is_empty() or before.max() >= 2:
		return {}
	var warnings := _matching(source, goal)
	if warnings.size() != 1:
		return {}
	var row: Dictionary = warnings[0]
	var missing: Variant = row.get("missing_uses")
	if (row.get("skill") != skill or row.get("slot") not in ["secondary", "reserve"]
			or typeof(missing) not in [TYPE_INT, TYPE_FLOAT] or missing <= 0 or missing != int(missing)):
		return {}
	# Один пример по порядку мест, без оценки силы напарников.
	members.erase(goal.hero_id)
	var pair := [goal.hero_id, members[0], "", "", ""]
	var result := {"slots":pair, "home_id":members[1], "skill":skill,
		"missing_uses":int(missing), "before":before, "rooms":[]}
	var candidate := _entry(route, pair, pair.slice(0, 2))
	if candidate.is_empty():
		return result
	var rooms := Paths.targets(candidate)
	if rooms.is_empty() or rooms.max() < 2 or not _matching(candidate, goal).is_empty():
		return {}
	result.rooms = rooms
	return result


static func _entry(route: Dictionary, slots: Array, members: Array) -> Dictionary:
	for entry in route.openings:
		if not entry is Dictionary:
			return {}
		if entry.get("slots") != slots:
			continue
		if (not route.has("id") or not route.has("difficulty") or entry.get("route_id") != route.id
				or entry.get("difficulty") != route.difficulty or entry.get("hero_ids") != members
				or not entry.get("personal_warnings") is Array):
			return {}
		for warning in entry.personal_warnings:
			if not warning is Dictionary or warning.get("hero_id") not in members or not warning.get("id") is String:
				return {}
		return entry
	return {}


static func _matching(entry: Dictionary, goal: Dictionary) -> Array:
	return entry.personal_warnings.filter(func(row): return row.hero_id == goal.hero_id and row.id == goal.id)
