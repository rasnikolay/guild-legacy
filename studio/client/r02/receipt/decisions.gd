extends RefCounted

const THREATS := {"pressure":"давление", "flank":"обход", "heavy":"тяжёлый удар"}


const ATTACKS := {"power_strike":"Мощный удар", "sweep":"Размах", "basic":"Обычный удар",
	"brace_hit":"Защитный удар", "sunder":"Пробой", "cover":"Прикрытие"}


static func _recipient(members: Array, hit: Dictionary) -> Dictionary:
	var id: Variant = hit.get("victim_id")
	if id is String and not id.is_empty():
		for member in members:
			if member.hero_id == id:
				return member
	return {}


static func _linked(hit: Dictionary, ticks: int) -> bool:
	var tick := int(hit.get("tick", -1))
	return (tick >= 16 and tick < ticks and int(hit.get("action_id", 0)) > 0
			and int(hit.get("by_action_id", 0)) > 0 and hit.action_id != hit.by_action_id)


static func _stagger(member: Dictionary, members: Array, ticks: int) -> String:
	var hit: Variant = member.facts.get("heavy_stagger")
	if not hit is Dictionary or not ATTACKS.has(hit.get("by_attack")) or not _linked(hit, ticks):
		return ""
	var tick := int(hit.tick)
	var due := int(hit.get("contact_tick", -1))
	if int(member.get("interrupted", 0)) <= 0 or due <= tick or due - tick >= 28:
		return ""
	# Only the interruption happened. The planned strike can lie beyond this room.
	var victim := _recipient(members, hit)
	var target := " по герою %s" % victim.name if not victim.is_empty() else ""
	return "Шаг %d · %s · %s срывает тяжёлый удар%s, намеченный на шаг %d" % [
		tick, member.name, ATTACKS[hit.by_attack], target, due]


static func personal(row: Dictionary, won: bool, members: Array = [], ticks := 0) -> PackedStringArray:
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
	var stagger := _stagger(row, members, ticks)
	if not stagger.is_empty():
		lines.append(stagger)
	lines.append("Нанесено урона здоровью %d · снято щита %d" % [f.hp_dealt, f.shield_removed])
	var moves := {"sweep":"Размах", "brace_hit":"Защитный удар", "cover":"Прикрытие", "sunder":"Пробой", "mend":"Лечение"}
	for slot in ["secondary", "reserve"]:
		var id: Variant = f.get(slot)
		if not moves.has(id):
			continue
		var label := "Основной приём" if slot == "secondary" else "Резерв"
		var count: Variant = row.get("useful", {}).get(id)
		var uses := " · полезных применений %d" % int(count) if count != null else ""
		lines.append("%s · %s%s" % [label, moves[id], uses])
	if f.get("shield_contacts") != null:
		lines.append("Попаданий с уроном по щиту · %d" % f.shield_contacts)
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


static func moment(view: Dictionary) -> Dictionary:
	if not view.get("battle") is Dictionary:
		return {}
	var hit: Variant = view.battle.get("moment")
	if not hit is Dictionary or int(hit.tick) < 0 or int(hit.tick) >= int(view.get("steps", 0)):
		return {}
	if view.battle.has("ticks") and int(hit.tick) >= int(view.battle.ticks):
		return {}
	for row in view.get("members", []):
		if row.hero_id != hit.hero_id:
			continue
		var text := "Зал %d · шаг %d · " % [view.battle.room, hit.tick]
		if hit.attack == "counter":
			text += "%s по герою %s · блок %d · потеря здоровья %d · осталось %d" % [
				THREATS.get(hit.threat, "удар"), row.name, hit.blocked, hit.damage, hit.hp]
		else:
			text += "%s · %s по врагу №%d · урон %d · осталось здоровья %d" % [
				row.name, ATTACKS.get(hit.attack, "Удар"), hit.victim_id, hit.damage, hit.hp]
			if hit.shield_loss > 0 or hit.shield > 0:
				text += " · щит %d → %d" % [hit.shield + hit.shield_loss, hit.shield]
		return {"hero":row.hero_id, "text":text}
	return {}


static func comparison(view: Dictionary, index: int) -> String:
	if not view.get("comparable", false):
		var reason: String = view.get("compare_reason", "")
		return "Без сравнения · " + (reason if not reason.is_empty() else "нет подтверждённой пары попыток.")
	var prior: Variant = view.get("previous")
	if not prior is Dictionary or not prior.get("battle") is Dictionary or not prior.get("members") is Array:
		return "Нет сохранённого итога для сравнения."
	if view.get("retry_attempt_id") and view.retry_attempt_id != prior.get("attempt_id"):
		return "Исходная попытка №%s недоступна для сравнения." % view.retry_attempt_id
	for field in ["route_id", "difficulty", "grant_version"]:
		if not view.has(field) or view[field] != prior.get(field):
			return "Изменился маршрут, сложность или таблица наград."
	if view.battle.room != prior.battle.room or not view.battle.has("rules_version") or view.battle.rules_version != prior.battle.get("rules_version"):
		return "Разные залы или правила боя."
	var now: Dictionary = view.members[index]
	var old := {}
	for member in prior.members:
		if member.hero_id == now.hero_id:
			old = member
			break
	if old.is_empty() or now.hero_id not in prior.get("slots", []) or now.hero_id not in view.get("slots", []):
		return "Нет двух записей этого героя в строю."
	var lines := PackedStringArray()
	lines.append("Попытки №%s → №%s · %s → %s · шаги за поход %s → %s" % [
		prior.attempt_id, view.attempt_id, "победа" if prior.won else "поражение",
		"победа" if view.won else "поражение", prior.steps, view.steps])
	lines.append("%s · зал %d · место %d → %d · здоровье в конце %d → %d" % [
		now.name, view.battle.room, prior.slots.find(now.hero_id) + 1, view.slots.find(now.hero_id) + 1, old.hero_hp, now.hero_hp])
	lines.append("Потери здоровья %d → %d · блок %d → %d · прерывания %d → %d" % [
		old.damage_taken, now.damage_taken, old.blocked, now.blocked, old.interrupted, now.interrupted])
	if old.get("facts") is Dictionary and now.get("facts") is Dictionary:
		lines.append("Урон здоровью %d → %d · снято щита %d → %d" % [
			old.facts.hp_dealt, now.facts.hp_dealt, old.facts.shield_removed, now.facts.shield_removed])
		if old.facts.get("shield_contacts") != null and now.facts.get("shield_contacts") != null:
			lines.append("Попадания по щиту %d → %d" % [old.facts.shield_contacts, now.facts.shield_contacts])
	return "\n".join(lines)
