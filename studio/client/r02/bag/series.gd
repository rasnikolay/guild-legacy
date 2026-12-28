extends RefCounted

# Строковые номера не проходят через float, в том числе при объединении серий.
static func sources(groups: Array) -> Array:
	var entries := []
	var union := {}
	for group in groups:
		var ids := {}
		for id in group.recent_ids:
			if id is String and not id.is_empty():
				ids[id] = true
				union[id] = true
		if not ids.is_empty():
			var caption := "%s №%s · последние %d из %s" % [group.title, group.assignment_id, ids.size(), group.total]
			entries.append({"caption":caption, "ids":ids.keys()})
	if entries.size() < 2:
		return []
	entries.push_front({"caption":"Последние из серий", "ids":union.keys()})
	return entries


static func counts(ids: Array, rows: Dictionary, history: Array) -> String:
	var left := 0
	var receipts := {}
	for id in ids:
		if rows.has(id):
			left += 1
	for entry in history:
		if entry.id in ids and not entry.returned and not rows.has(entry.id):
			receipts[entry.id] = true
	return "Вещей %d · квитанций %d · возврат до следующей отправки" % [left, receipts.size()]
