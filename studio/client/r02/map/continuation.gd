extends RefCounted


static func same_source(old: Dictionary, retry: Dictionary, pair: Vector2i, slots: Array) -> bool:
	if not retry.get("continuation") is Dictionary or slots.size() != 5:
		return false
	var row: Dictionary = retry.continuation
	if old.get("assignment_id", "") == "" or old.get("attempt_id", "") == "":
		return false
	for field in ["assignment_id", "attempt_id", "route_id", "difficulty", "slots"]:
		if old.get(field) != row.get(field) or (field != "assignment_id" and retry.get(field) != row.get(field)):
			return false
	if row.slots != slots or Vector2i(int(row.route_id), int(row.difficulty)) != pair:
		return false
	for kind in ["personal", "loot", "focus"]:
		if (old.get(kind) == null) != (row.get(kind) == null):
			return false
		if row.get(kind) != null:
			for field in ["id", "hero_id", "preset", "previous_id"]:
				if old[kind].get(field) != row[kind].get(field):
					return false
	return true


static func choices(retry: Dictionary, route: Dictionary, marks: Array) -> Array:
	var row: Dictionary = retry.continuation
	var result := []
	var key: String = retry.get("goal_key", "")
	var protected_goal: bool = not key.is_empty() and route.loot.any(func(item): return item.goal_key == key)
	if row.get("personal") is Dictionary and not row.personal.reached:
		var p: Dictionary = row.personal
		var goal := {"hero_id":p.hero_id, "id":p.id}
		var reason: String = p.reason
		var caption := "Личный рубеж"
		var warning := ""
		for mark in marks:
			if mark.goal == goal and p.hero_id in row.slots:
				caption = mark.caption
				warning = mark.warning
				if reason.is_empty():
					reason = mark.reason
				break
		if caption == "Личный рубеж" or not p.available or (p.keep_target and not protected_goal):
			if reason.is_empty():
				reason = "Обновите состав и цель."
		var detail := "Осталось уровней · %d, зачётов · %d." % [int(p.missing_level), int(p.missing_uses)]
		detail += " Находка набора защищена и не остановит серию." if p.keep_target else " Без цели вещи."
		result.append({"caption":caption, "goal":goal, "reason":reason, "key":key if p.keep_target else route.key,
			"warning":detail + ("\n" + warning if not warning.is_empty() else "")})
	if row.get("loot") is Dictionary and not row.loot.reached:
		var reason: String = row.loot.reason
		if reason.is_empty() and (not row.loot.available or not protected_goal):
			reason = "Прежняя цель недоступна."
		result.append({"caption":"До находки · " + row.loot.name, "goal":{}, "key":key, "reason":reason,
			"warning":"Первая находка защищена и остановит повтор. Личный рубеж не выбран."})
	return result


static func matches_target(target: Dictionary, retry: Dictionary) -> bool:
	var loot: Dictionary = retry.continuation.loot
	if retry.get("reason") != "" or target.get("reason") != "" or target.get("id") != "" or loot.get("found_id") != "":
		return false
	if not target.get("previous_id") is String or not target.get("hero_id") is String or target.hero_id.is_empty() or not target.get("stop") is bool:
		return false
	if not (target.get("preset") is int or target.get("preset") is float) or (target.preset != 0 and target.preset != 1):
		return false
	for field in ["route_id","difficulty","goal_key"]:
		if target.get(field) != retry.get(field):
			return false
	for field in ["hero_id","preset","previous_id","stop"]:
		if not target.has(field) or target[field] != loot.get(field):
			return false
	return not retry.goal_key.is_empty()


static func departure(row: Dictionary, choice: Dictionary, away: bool) -> Dictionary:
	if choice.is_empty() or not choice.reason.is_empty() or choice.key.is_empty():
		return {}
	var command := {"op":"depart", "key":choice.key, "slots":row.slots.duplicate(),
		"continuation_id":row.assignment_id, "background":true, "repeat":true, "away":away}
	if choice.has("revision"):
		command.erase("continuation_id")
		command.revision = choice.revision
	elif not choice.goal.is_empty():
		command.until_personal = choice.goal
	return command
