extends RefCounted

const Navigator := preload("res://r02/map/navigator.gd")


# Порядок участников и пустые места влияют на остаток после залпа.
static func exact(route: Dictionary, slots: Array, members: Array) -> Dictionary:
	for entry in route.get("openings", []):
		if entry.get("slots") == slots and entry.get("hero_ids") == members:
			return entry
	return {}


static func targets(entry: Dictionary) -> Array:
	var rows: Variant = entry.get("opening")
	if not rows is Array or rows.size() != 3:
		return []
	var counts := []
	for i in 3:
		var row: Variant = rows[i]
		if not row is Dictionary or row.get("room") != i + 1:
			return []
		var n: Variant = row.get("targets")
		if not (n is int or n is float) or n < 0 or n != int(n):
			return []
		counts.append(int(n))
	return counts


static func choices(routes: Array, selected: int, slots: Array, members: Array, goal: Dictionary, query: bool) -> Array:
	if slots.size() != 5 or goal.get("hero_id") not in members or goal.get("id", "").is_empty():
		return []
	var origin: Dictionary = routes[selected]
	var entry := exact(origin, slots, members)
	var counts := targets(entry)
	if counts.is_empty() or counts.max() >= 2:
		return []
	var warning := {}
	for row in entry.get("personal_warnings", []):
		if row.hero_id == goal.hero_id and row.id == goal.id and row.get("skill") in ["cover","sweep"] and row.get("missing_uses",0) > 0 and not row.get("warning","").is_empty():
			warning = row
			break
	if warning.is_empty():
		return []
	var known := []
	var unknown := []
	for i in routes.size():
		var route: Dictionary = routes[i]
		if not route.get("unlocked",false) or not route.get("cleared",false) or route.get("key","").is_empty() or route.get("repeat_reason") != "" or Navigator.pair(route) == Navigator.pair(origin):
			continue
		var candidate := exact(route,slots,members)
		var rooms := targets(candidate)
		var option := {"index":i, "pair":Navigator.pair(route), "key":route.key, "origin":origin.key,
			"condition":route.get("repeat_condition",""), "best":route.get("best",""),
			"goal":goal.duplicate(), "warning":warning.duplicate(), "slots":slots.duplicate(), "rooms":rooms,
			"title":Navigator.titled(route),"payout":route.get("payout")}
		if candidate.is_empty() and query:
			unknown.append(option)
		elif not rooms.is_empty() and rooms.max() >= 2:
			known.append(option)
	return known + unknown
