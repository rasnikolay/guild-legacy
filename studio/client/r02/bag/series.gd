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


# Номер назначения переживает смену попытки. Снимок списка принадлежит моменту выбора.
static func report(row: Dictionary) -> Dictionary:
	var id: String = row.get("id", "")
	var slots: Array = row.get("slots", [])
	if id.is_empty() or slots.size() != 5 or slots.any(func(slot): return not slot is String) or row.get("assignment_id", id) != id:
		return {}
	var income: Variant = row.get("income")
	var attempt: String = row.get("attempt_id", "")
	if attempt.is_empty() or not row.has("assignment_id") or (row.has("won") and not row.has("cycles")):
		return {}
	var item: String = row.get("find_id", "")
	var ids := []
	if income is Dictionary:
		if not income.get("recent_ids") is Array or income.recent_ids.is_empty() or income.recent_ids.size() > 12:
			return {}
		for number in income.recent_ids:
			if not number is String or number.is_empty() or number in ids:
				return {}
			ids.append(number)
		if income.get("cycles", "") == "" or row.get("cycles", income.cycles) != income.cycles:
			return {}
		if not item.is_empty() and item != ids.back():
			return {}
		item = ids.back()
	elif not row.get("won", false) or item.is_empty():
		return {}
	return {"assignment_id":id, "attempt_id":attempt, "slots":slots.duplicate(), "item":item, "ids":ids,
		"cycles":income.cycles if income is Dictionary else row.cycles, "title":row.title,
		"total":income.wins if income is Dictionary else "1"}


static func current_report(saved: Dictionary, home: Dictionary) -> Dictionary:
	var current := {}
	for row in home.get("reports", []) + home.get("runs", []):
		if row.id == saved.assignment_id:
			if not current.is_empty():
				return {}
			current = report(row)
	if current.is_empty() or current.slots != saved.slots or current.ids.is_empty() != saved.ids.is_empty():
		return {}
	if saved.ids.is_empty():
		return current if current.attempt_id == saved.attempt_id and current.item == saved.item else {}
	var extra := int(current.total) - int(saved.total)
	var elapsed := int(current.cycles) - int(saved.cycles)
	if extra < 0 or elapsed < extra or (elapsed == 0 and current.attempt_id != saved.attempt_id):
		return {}
	var shared := mini(saved.ids.size(), 12 - extra)
	if shared <= 0 or current.ids.size() != shared + extra or current.ids.slice(0, shared) != saved.ids.slice(saved.ids.size() - shared):
		return {}
	return current


static func resolve(saved: Dictionary, home: Dictionary, groups: Array) -> Dictionary:
	var current := current_report(saved, home)
	if current.is_empty() or saved.ids.is_empty():
		return current
	for group in groups:
		if group.assignment_id == saved.assignment_id:
			if group.get("attempt_id") != current.attempt_id or group.get("slots") != saved.slots or group.get("cycles") != current.cycles or group.total != current.total or group.recent_ids != current.ids:
				return {}
			return current
	return {}
