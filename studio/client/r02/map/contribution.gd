extends RefCounted

var key := ""
var id := ""
var index := -1
var group := {}


static func snapshot(plan: Dictionary) -> Dictionary:
	var result := plan.duplicate(true)
	for row in result.get("groups", []):
		row.erase("group_key")
	return result


static func totals(data: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("План за две победы · %s золота" % data.expected_gold)
	if data.gold != null and data.metal != null:
		lines.append("Подтверждено · золото %s · металл %s" % [data.gold, data.metal])
	for i in data.groups.size():
		var row: Dictionary = data.groups[i]
		var prefix := "Отряд %d" % (i + 1)
		if row.status == "unstarted":
			lines.append(prefix + " · не отправлен")
			continue
		prefix += (" · серия №" if row.series else " · поход №") + str(row.assignment_id)
		if row.status not in ["running", "done"] or row.gold == null or row.metal == null:
			lines.append(prefix + " · нет подтверждённых данных")
			continue
		lines.append("%s · %s · побед %s · поражений %s · золото %s · металл %s" % [
			prefix, "в пути" if row.status == "running" else "завершён", row.wins, row.losses, row.gold, row.metal])
	if not data.reason.is_empty():
		lines.append(data.reason)
	return lines


func clear() -> void:
	key = ""
	id = ""
	index = -1
	group = {}


func choose(goal: Dictionary, row: Dictionary) -> void:
	id = goal.id
	index = goal.group
	group = row.duplicate(true)
	key = group.get("group_key", "")
	group.erase("group_key")


func matches(pair: Vector2i, slots: Array) -> bool:
	if group.is_empty() or slots.size() != 5 or pair != Vector2i(int(group.route_id), int(group.difficulty)):
		return false
	var pending: Array = group.slots.duplicate()
	for hero in slots:
		if hero not in pending:
			return false
		pending.erase(hero)
	return pending.is_empty()


func refresh(view: Dictionary) -> bool:
	var focus: Variant = view.get("focus")
	if not view.get("contribution_enabled", false) or not focus is Dictionary or focus.id != id:
		return false
	var rows: Array = focus.get("distribution", {}).get("groups", [])
	if index < 0 or index >= rows.size():
		return false
	var row: Dictionary = rows[index]
	if row.get("group_key", "").is_empty() or not matches(Vector2i(int(row.route_id), int(row.difficulty)), row.slots):
		return false
	key = row.group_key
	return true
