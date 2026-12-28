extends RefCounted

# Строковые номера не проходят через float, в том числе при объединении серий.
static func sources(groups: Array, retain_single := false) -> Array:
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
			entries.append({"assignment_id":group.assignment_id, "caption":caption, "ids":ids.keys()})
	if entries.is_empty() or (entries.size() < 2 and not retain_single):
		return []
	entries.push_front({"assignment_id":"", "caption":"Последние из серий", "ids":union.keys()})
	return entries


static func update_for(source: Dictionary, latest: Array) -> Dictionary:
	for entry in latest:
		if entry.assignment_id == source.assignment_id:
			var added := PackedStringArray()
			for id in entry.ids:
				if id not in source.ids:
					added.append("№" + id)
			if not added.is_empty():
				return {"entry":entry, "text":"Новые · " + ", ".join(added)}
			return {}
	return {"text":"Серия вне списка · прежние номера"}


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
