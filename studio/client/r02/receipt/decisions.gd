extends RefCounted

const THREATS := {"pressure":"давление", "flank":"обход", "heavy":"тяжёлый удар"}


static func personal(row: Dictionary, won: bool) -> PackedStringArray:
	var lines := PackedStringArray()
	if row.get("pair") in ["guard", "tempo"] and row.has("pair_spent"):
		var guard: bool = row.pair == "guard"
		var label := "Связка «Защита»" if guard else "Связка «Темп»"
		if not row.pair_spent:
			lines.append(label + " · не израсходована")
		elif guard:
			var amount := int(row.get("pair_blocked", 0))
			lines.append(label + " · израсходована. " + ("Поглощено %d (уже в блоке)." % amount if amount > 0 else "Урон не уменьшился."))
		else:
			var saved := int(row.get("pair_ticks", 0))
			lines.append(label + " · израсходована. " + ("Откат короче на %d шагов." % saved if saved > 0 else "Откат не сократился."))
	var leaders := PackedStringArray()
	for key in row.get("leading_threats", []):
		if THREATS.has(key):
			leaders.append(THREATS[key])
	if not leaders.is_empty():
		lines.append("Наибольшие потери здоровья · " + ", ".join(leaders))
	if not row.get("facts") is Dictionary:
		return lines
	var f: Dictionary = row.facts
	lines.append("Нанесено урона здоровью %d · снято щита %d" % [f.hp_dealt, f.shield_removed])
	if f.simultaneous_loss > 0:
		lines.append("Потери от одновременных ударов · %d" % f.simultaneous_loss)
	if f.rear_loss > 0:
		lines.append("Потери от обходов в тылу · %d" % f.rear_loss)
	if f.shielded_followups > 0:
		lines.append("Повторные удары, после которых остался щит · %d" % f.shielded_followups)
	if won or int(row.hero_hp) > 0:
		return lines
	for hint in row.get("decision_hints", []):
		match hint:
			"rear_support":
				if f.rear_loss > 0:
					lines.append("Проверьте поддержку заднего ряда.")
			"guard_victim":
				if f.simultaneous_loss > 0 and f.get("guard_equipped") == false:
					lines.append("Сравните набор с защитой строя для этого героя.")
			"compare_sunder":
				if f.shielded_followups > 0 and f.shield_left > 0 and f.get("sunder_equipped") == false:
					lines.append("Сравните набор с пробоем щита.")
	return lines


static func comparison(view: Dictionary, index: int) -> String:
	if not view.get("previous") is Dictionary:
		return ""
	var prior: Dictionary = view.previous
	if not prior.get("battle") is Dictionary or not prior.get("members") is Array:
		return ""
	for field in ["route_id", "difficulty", "grant_version"]:
		if not view.has(field) or view[field] != prior.get(field):
			return ""
	if view.battle.room != prior.battle.room or view.members.size() != prior.members.size():
		return ""
	for i in view.members.size():
		if view.members[i].hero_id != prior.members[i].hero_id:
			return ""
	var now: Dictionary = view.members[index]
	var old: Dictionary = prior.members[index]
	return "Прошлая попытка → эта · тот же зал и состав\nПотери здоровья %d → %d · блок %d → %d · прерывания %d → %d" % [
		old.damage_taken, now.damage_taken, old.blocked, now.blocked, old.interrupted, now.interrupted]
