extends RefCounted

var key := ""
var id := ""
var index := -1
var group := {}
var _cost := {}


static func snapshot(plan: Dictionary) -> Dictionary:
	var result := plan.duplicate(true)
	for row in result.get("groups", []):
		row.erase("group_key")
	return result


static func _amounts(row: Dictionary) -> String:
	var metal: Variant = row.get("metal")
	var amount: String = metal if metal is String and not metal.is_empty() else "неизвестен"
	return "золото %s · металл %s" % [row.gold, amount]


static func totals(data: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("План за две победы · %s золота" % data.expected_gold)
	if data.get("gold") is String and not data.gold.is_empty():
		lines.append("Подтверждено · " + _amounts(data))
	for i in data.groups.size():
		var row: Dictionary = data.groups[i]
		var prefix := "Отряд %d" % (i + 1)
		if row.status == "unstarted":
			lines.append(prefix + " · не отправлен")
			continue
		prefix += (" · серия №" if row.series else " · поход №") + str(row.assignment_id)
		if row.status not in ["running", "done"] or not row.get("gold") is String or row.gold.is_empty():
			lines.append(prefix + " · нет подтверждённых данных")
			continue
		lines.append("%s · %s · побед %s · поражений %s · %s" % [
			prefix, "в пути" if row.status == "running" else "завершён", row.wins, row.losses, _amounts(row)])
	if not data.reason.is_empty():
		lines.append(data.reason)
	return lines


func clear() -> void:
	key = ""
	id = ""
	index = -1
	group = {}
	_cost = {}


func choose(goal: Dictionary, row: Dictionary) -> void:
	id = goal.id
	index = goal.group
	_cost = {"gold":goal.gold,"metal":goal.metal} if goal.has_all(["gold","metal"]) else {}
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
	if not focus.get("distribution") is Dictionary or focus.get("funded",false) or focus.get("selected",false):
		return false
	if not _cost.is_empty() and (not focus.get("cost") is Dictionary or focus.cost.get("gold") != _cost.gold or
		focus.cost.get("metal") != _cost.metal or not focus.get("missing") is Dictionary or focus.missing.get("gold",0) <= 0):
		return false
	var rows: Array = focus.distribution.get("groups", [])
	if index < 0 or index >= rows.size():
		return false
	var row: Dictionary = rows[index]
	if row.get("group_key", "").is_empty() or not matches(Vector2i(int(row.route_id), int(row.difficulty)), row.slots):
		return false
	var current := row.duplicate(true)
	current.erase("group_key")
	if current != group:
		return false
	key = row.group_key
	return true
