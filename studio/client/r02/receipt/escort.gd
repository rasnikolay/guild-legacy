extends RefCounted

const Amount := preload("res://r02/insignia/goal_strip.gd")


# Факт завершённого заказа. Доступность следующего проверяется на карте.
static func protected_name(view: Dictionary) -> String:
	if (view.get("order") != "escort" or view.get("won") != true or view.get("secured") != true
			or not view.get("escort_failed") is bool or view.get("bonus_pending") != false
			or view.get("alloy") != ("0" if view.escort_failed else "1")
			or Amount._amount(view, "route_id") != 7 or Amount._amount(view, "difficulty") != 0
			or Amount._amount(view, "grant_version") != 4):
		return ""
	var home: Variant = view.get("receipt_home")
	if not home is Dictionary:
		return ""
	for field in ["campaign_id", "revision"]:
		if not home.get(field) is String or home[field].is_empty():
			return ""
	for field in ["run_id", "attempt_id", "find_id", "protected_hero_id"]:
		if Amount._credited(view, field) in ["", "0"]:
			return ""
	if (view.get("assignment_id") != view.run_id or view.get("id", view.run_id) != view.run_id
			or not view.get("slots") is Array or view.slots.size() != 5 or not view.get("members") is Array):
		return ""
	var index := 0
	var who := ""
	for id in view.slots:
		if id == "":
			continue
		if index >= view.members.size() or view.slots.count(id) != 1:
			return ""
		var member: Variant = view.members[index]
		if not member is Dictionary or Amount._credited(member, "hero_id") in ["", "0"] or member.hero_id != id:
			return ""
		if id == view.protected_hero_id and member.get("name") is String:
			who = member.name.strip_edges()
		index += 1
	return who if index == view.members.size() and "\n" not in who and "\r" not in who else ""


# После разбора в списке отчётов find_id пуст. Номер выдачи даёт полный
# итог этой попытки, даже если в сумке осталась другая такая же вещь.
static func origin(view: Dictionary, home: Dictionary) -> Dictionary:
	if protected_name(view).is_empty() or view.get("bonus", false) or not home.get("reports") is Array:
		return {}
	for field in ["campaign_id", "revision"]:
		if home.get(field) != view.receipt_home[field]:
			return {}
	var found := false
	for row in home.reports:
		if not row is Dictionary or row.get("id") != view.run_id:
			continue
		if found:
			return {}
		for field in ["assignment_id", "attempt_id", "slots", "order", "protected_hero_id",
				"won", "secured", "escort_failed", "alloy", "bonus_pending"]:
			if row.get(field) != view[field]:
				return {}
		if row.get("find_id", "") not in ["", view.find_id]:
			return {}
		found = true
	if not found:
		return {}
	return {"campaign_id":home.campaign_id, "revision":home.revision, "run_id":view.run_id,
		"attempt_id":view.attempt_id, "route_id":view.route_id, "difficulty":view.difficulty,
		"grant_version":view.grant_version, "slots":view.slots.duplicate(),
		"protected_hero_id":view.protected_hero_id, "escort_failed":view.escort_failed, "find_id":view.find_id}
