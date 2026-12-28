extends RefCounted

const Episodes := preload("res://r02/receipt/episodes.gd")
const THREATS := {"pressure":"давление", "flank":"обход", "heavy":"тяжёлый удар"}


const ATTACKS := {"power_strike":"Мощный удар", "sweep":"Размах", "basic":"Обычный удар",
	"brace_hit":"Защитный удар", "sunder":"Пробой", "cover":"Прикрытие"}


static func _recipient(members: Array, hit: Dictionary) -> Dictionary:
	var id: Variant = hit.get("victim_id")
	if not id is String or id.is_empty():
		return {}
	var found := {}
	for member in members:
		if member.hero_id == id:
			if not found.is_empty():
				return {}
			found = member
	return found


static func _linked(hit: Dictionary, ticks: int) -> bool:
	for key in ["tick", "action_id", "by_action_id"]:
		if typeof(hit.get(key)) not in [TYPE_INT, TYPE_FLOAT] or int(hit[key]) != hit[key]:
			return false
	var tick := int(hit.get("tick", -1))
	return (tick >= 16 and tick < ticks and int(hit.get("action_id", 0)) > 0
			and int(hit.get("by_action_id", 0)) > 0 and hit.action_id != hit.by_action_id)


static func _stagger(member: Dictionary, members: Array, ticks: int) -> String:
	var hit: Variant = member.facts.get("heavy_stagger")
	if not hit is Dictionary or not ATTACKS.has(hit.get("by_attack")) or not _linked(hit, ticks):
		return ""
	var tick := int(hit.tick)
	if typeof(hit.get("contact_tick")) not in [TYPE_INT, TYPE_FLOAT]:
		return ""
	var due := int(hit.contact_tick)
	if due != hit.contact_tick or int(member.get("interrupted", 0)) <= 0 or due <= tick or due - tick >= 28:
		return ""
	# Only the interruption happened. The planned strike can lie beyond this room.
	var victim := _recipient(members, hit)
	var target := " по герою %s" % victim.name if not victim.is_empty() else ""
	return "Шаг %d · %s · %s срывает тяжёлый удар%s, намеченный на шаг %d" % [
		tick, member.name, ATTACKS[hit.by_attack], target, due]


static func _guard_target(row: Dictionary, members: Array, ticks: int) -> Dictionary:
	if not row.get("facts") is Dictionary:
		return {}
	var hit: Variant = row.facts.get("best_guard")
	if (not hit is Dictionary or not _linked(hit, ticks) or hit.tick < 76
			or hit.get("by_attack") not in ["cover", "brace_hit"]):
		return {}
	# Старые записи без счётчика оставляют прежнюю строку автора.
	if hit.by_attack == "brace_hit" and counter(row.get("useful"), "brace_hit") >= 0:
		return _recipient(members, hit) if Episodes.shared_brace(row, members, ticks) else {}
	var victim := _recipient(members, hit)
	if victim.is_empty() or victim.hero_id == row.hero_id:
		return {}
	for key in ["absorbed", "blocked", "hp_loss"]:
		if typeof(hit.get(key)) not in [TYPE_INT, TYPE_FLOAT] or int(hit[key]) != hit[key]:
			return {}
	var absorbed := int(hit.get("absorbed", -1))
	var blocked := int(hit.get("blocked", -1))
	var loss := int(hit.get("hp_loss", -1))
	if absorbed not in [1, 2] or blocked < absorbed or loss < 0:
		return {}
	if hit.by_attack == "cover":
		# Запуск и список зарядов не подтверждают расход по союзнику.
		var room := counter(row, "room")
		if (row.facts.get("secondary") != "cover" or counter(row.get("useful"), "cover") <= 0
				or room < 1 or counter(victim, "room") != room
				or counter(victim, "blocked") < blocked or counter(victim, "damage_taken") < loss
				or _recipient(members, {"victim_id":row.hero_id}).is_empty()):
			return {}
	return victim


static func _guard(row: Dictionary, members: Array, ticks: int) -> String:
	var victim := _guard_target(row, members, ticks)
	if victim.is_empty():
		return ""
	var hit: Dictionary = row.facts.best_guard
	if hit.by_attack == "cover" or counter(row.get("useful"), "brace_hit") > 0:
		return "Зал %d · шаг %d · %s · %s №%s → %s №%s. Блок %d, из него %d от приёма. Потеря здоровья %d." % [
			row.room, hit.tick, ATTACKS[hit.by_attack], row.name, row.hero_id, victim.name, victim.hero_id, hit.blocked, hit.absorbed, hit.hp_loss]
	return "Шаг %d · %s защищает героя %s. Блок %d, из него %d — %s. Потеря здоровья %d." % [
		hit.tick, row.name, victim.name, hit.blocked, hit.absorbed, ATTACKS[hit.by_attack], hit.hp_loss]


# Знак всегда направлен от автора к получателю. На вкладке получателя
# кнопка возвращает к автору, без повторного зачёта.
static func cover_links(hero_id: String, members: Array, ticks: int, links: Array[Dictionary], earlier := false) -> void:
	for author in members:
		var victim := _guard_target(author, members, ticks)
		if victim.is_empty() or (author.facts.best_guard.by_attack != "cover"
				and counter(author.get("useful"), "brace_hit") <= 0):
			continue
		var received: bool = victim.hero_id == hero_id
		if not received and (not earlier or hero_id != author.hero_id):
			continue
		var hit: Dictionary = author.facts.best_guard
		var text := "Зал %d · шаг %d · %s от %s №%s · поглощено %d из %d ед. блока" % [
			author.room, hit.tick, ATTACKS[hit.by_attack], author.name, author.hero_id, hit.absorbed, hit.blocked]
		if not received:
			text = _guard(author, members, ticks)
		links.append({"text":text, "hero_id":victim.hero_id, "name":victim.name, "kind":"best_guard",
			"author_id":author.hero_id, "author_name":author.name, "previous_room":int(author.room) if earlier else 0})


static func _reply(facts: Dictionary, ticks: int) -> String:
	var hit: Variant = facts.get("rear_reply")
	if not hit is Dictionary or not Episodes.valid_reply(hit) or facts.get("rear_loss") == null:
		return ""
	var due := int(hit.get("contact_tick", -1))
	var hp := int(hit.get("hp", -1))
	var loss := int(hit.get("rear_loss", -1))
	if hit.tick >= ticks or loss > int(facts.rear_loss) or (hp > 0 and due >= ticks):
		return ""
	var line := "Шаг %d · ответ врагу №%d · урон %d. " % [hit.tick, hit.actor_id, hit.damage]
	if hp == 0:
		return line + "Враг выбыл, обход на шаге %d отменён." % due
	return line + "У врага осталось %d здоровья. Шаг %d · потеря от обхода %d." % [hp, due, loss]


const MOVES := {"sweep":"Размах", "brace_hit":"Защитный удар", "cover":"Прикрытие",
	"sunder":"Пробой", "mend":"Лечение"}


static func counter(values: Variant, key: String) -> int:
	if not values is Dictionary:
		return -1
	var n: Variant = values.get(key)
	if typeof(n) not in [TYPE_INT, TYPE_FLOAT] or n < 0 or n > 4294967295 or n != int(n):
		return -1
	return int(n)


# В старом отчёте отсутствие поля не доказывает пустую ячейку.
# У резерва допустима только пара Размах / Защитный удар.
static func _paired(main: Variant, reserve: Variant) -> bool:
	return (main == "sweep" and reserve == "brace_hit") or (main == "brace_hit" and reserve == "sweep")


static func skill_note(row: Dictionary, goal: String) -> String:
	var f: Variant = row.get("facts")
	if not f is Dictionary:
		return ""
	var main: Variant = f.get("secondary")
	var reserve: Variant = f.get("reserve")
	if (main != null and not MOVES.has(main)) or (reserve != null and not _paired(main, reserve)):
		return ""
	if f.has("sunder_equipped") and main != null and f.sunder_equipped != (main == "sunder"):
		return ""
	var key: String = goal if not goal.is_empty() else str(main)
	if goal.is_empty() and reserve != null and counter(row.get("useful"), key) > 0:
		key = reserve
	if not MOVES.has(key) or counter(row.get("useful"), key) != 0:
		return ""
	if counter(row.get("mastery"), key) != 0:
		return ""
	if key != main and key != reserve:
		if main == null or _paired(main, key):
			return ""
		return "Для цели нужен приём «%s». В этом зале он не был выбран." % MOVES[key]
	var slot := "Резерв" if key == reserve else "Основной приём"
	var note := "%s «%s» · полезных применений нет." % [slot, MOVES[key]]
	if row.get("mastery_reason") is Dictionary:
		var reason: Variant = row.mastery_reason.get(key)
		if reason == "single_target" and key in ["sweep", "cover"]:
			return note + " После залпа осталась одна цель."
		if reason == "volley_end":
			return note + " Зал завершился залпом."
	return note


static func personal(row: Dictionary, won: bool, members: Array = [], ticks := 0,
		links: Variant = null) -> PackedStringArray:
	var lines := PackedStringArray()
	var f: Dictionary = row.facts if row.get("facts") is Dictionary else {}
	var reply := _reply(f, ticks)
	if not reply.is_empty():
		lines.append(reply)
	if not f.is_empty():
		# A validated line has one owner: the linked row or the plain summary.
		# Never guess the recipient of an older interruption from formation order.
		for key in ["best_guard", "heavy_stagger"]:
			var line := _guard(row, members, ticks) if key == "best_guard" else _stagger(row, members, ticks)
			if line.is_empty():
				continue
			var victim := _recipient(members, f[key])
			if links is Array and not victim.is_empty() and victim.hero_id != row.hero_id:
				links.append({"text":line, "hero_id":victim.hero_id, "name":victim.name, "kind":key})
			else:
				lines.append(line)
	var leaders := PackedStringArray()
	for key in row.get("leading_threats", []):
		if THREATS.has(key):
			leaders.append(THREATS[key])
	if not leaders.is_empty():
		lines.append("Наибольшие потери здоровья · " + ", ".join(leaders))
	if f.is_empty():
		return lines
	if counter(f, "hp_dealt") >= 0 and counter(f, "shield_removed") >= 0:
		lines.append("Нанесено урона здоровью %d · снято щита %d" % [f.hp_dealt, f.shield_removed])
	for slot in ["secondary", "reserve"]:
		var id: Variant = f.get(slot)
		if not MOVES.has(id) or (slot == "reserve" and not _paired(f.get("secondary"), id)):
			continue
		var label := "Основной приём" if slot == "secondary" else "Резерв"
		lines.append("%s в этом зале · %s" % [label, MOVES[id]])
	if f.get("shield_contacts") != null:
		lines.append("Попаданий с уроном по щиту · %d" % f.shield_contacts)
	if counter(f, "simultaneous_loss") > 0:
		lines.append("Потери от одновременных ударов · %d" % f.simultaneous_loss)
	var rear := _rear_loss(row)
	if rear > 0 and (reply.is_empty() or rear != int(f.rear_reply.rear_loss)):
		lines.append("От обходов в тылу за весь зал · %d" % rear)
	if counter(f, "shielded_followups") > 0:
		lines.append("Повторные удары, после которых остался щит · %d" % f.shielded_followups)
	if won or int(row.hero_hp) > 0:
		return lines
	for hint in row.get("decision_hints", []):
		match hint:
			"rear_support":
				if rear > 0:
					lines.append("Проверьте поддержку заднего ряда.")
			"guard_victim":
				if counter(f, "simultaneous_loss") > 0 and f.get("guard_equipped") == false:
					lines.append("Сравните набор с защитой строя для этого героя.")
			"compare_sunder":
				if (counter(f, "shielded_followups") > 0 and counter(f, "shield_left") > 0 and f.get("sunder_equipped") == false
						and f.get("secondary") != "sunder" and f.get("reserve") != "sunder"
						and counter(row.get("useful"), "sunder") == 0):
					lines.append("Пробой не был выбран. Проверьте приёмы в наборах.")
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
		var text := ""
		if hit.attack == "counter":
			text += "%s по герою %s · блок %d · потеря здоровья %d · осталось %d" % [
				THREATS.get(hit.threat, "удар"), row.name, hit.blocked, hit.damage, hit.hp]
		else:
			text += "%s · %s по врагу №%d · урон %d · осталось здоровья %d" % [
				row.name, ATTACKS.get(hit.attack, "Удар"), hit.victim_id, hit.damage, hit.hp]
			if hit.shield_loss > 0 or hit.shield > 0:
				text += " · щит %d → %d" % [hit.shield + hit.shield_loss, hit.shield]
		return {"hero":row.hero_id, "brief":text,
			"text":"Зал %d · шаг %d · %s" % [view.battle.room, hit.tick, text]}
	return {}


static func _rear_loss(member: Dictionary) -> int:
	if not member.get("facts") is Dictionary or member.facts.get("rear_loss") == null:
		return -1
	return int(member.facts.rear_loss)


static func _rear_seat(attempt: Dictionary, seat: int) -> String:
	var id: Variant = attempt.slots[seat]
	if id == null or id == "":
		return "свободно"
	for member in attempt.members:
		if member.hero_id == id:
			var loss := _rear_loss(member)
			return "%s · %s" % [member.get("name", "№" + str(id)), str(loss) if loss >= 0 else "нет данных"]
	return "нет данных"


static func _recorded(view: Dictionary, member: Dictionary) -> bool:
	var id: Variant = member.get("hero_id")
	var room := counter(member, "room")
	if (not id is String or id.is_empty() or room not in [1, 2, 3]
			or not view.get("attempt_id") is String or view.attempt_id.is_empty()
			or counter(view.get("battle"), "room") != room or view.get("room", room) != room
			or not view.get("slots") is Array or view.slots.size() != 5 or view.slots.count(id) != 1
			or not view.get("members") is Array or member not in view.members):
		return false
	var owners := 0
	for other in view.members:
		if not other is Dictionary:
			return false
		if other.get("hero_id") == id:
			owners += 1
	return owners == 1


# pair_results относится к последнему залу. Ни выбор пассивной защиты
# строя, ни best_guard союзника не дают числа поглощения связки владельца.
static func _guard_effect(view: Dictionary, member: Dictionary) -> String:
	var amount := counter(member, "pair_blocked")
	var total := counter(member, "blocked")
	var report: Variant = member.get("threat_report")
	if (not report is Dictionary or amount < 0 or amount > 3 or amount > total
			or member.get("attempt_id", view.attempt_id) != view.attempt_id
			or view.battle.get("attempt_id", view.attempt_id) != view.attempt_id):
		return ""
	var incoming := counter(report.get("flank"), "contacts")
	var blocked := counter(report.get("flank"), "blocked")
	if (incoming < 0 or blocked < amount or blocked > total
			or (member.has("pair_ticks") and counter(member, "pair_ticks") != 0)
			or counter(member, "brace_blocked") > total - amount):
		return ""
	var label := "№%s · зал %d · связка «Защита»" % [member.hero_id, member.room]
	if not member.pair_spent:
		return label + " не израсходована." if amount == 0 else ""
	if incoming == 0:
		return ""
	if amount == 0:
		return label + " · первый обход дошёл, дополнительного поглощения нет."
	# Проверяем только известные части блока за зал. Лучшее прикрытие
	# могло прийтись на другой удар. Помощь через brace уже в brace_blocked.
	var remaining := total - amount - maxi(0, counter(member, "brace_blocked"))
	for author in view.members:
		var victim := _guard_target(author, view.members, counter(view.battle, "ticks"))
		if victim == member and author.facts.best_guard.by_attack == "cover":
			remaining -= int(author.facts.best_guard.absorbed)
	if remaining < 0:
		return ""
	return label + " · первый обход · поглощено %d из %d ед. общего блока за зал (1 пластина в бою = 1 ед.)." % [amount, total]


# heavy_stagger хранит первый срыв автора. Только первый срыв в зале
# расходует «Темп», поэтому при подтверждённом расходе это один эпизод.
static func _tempo_step(view: Dictionary, member: Dictionary) -> String:
	if not member.get("facts") is Dictionary or _stagger(member, view.members, counter(view.battle, "ticks")).is_empty():
		return ""
	var hit: Dictionary = member.facts.heavy_stagger
	var target := _recipient(view.members, hit)
	if (target.is_empty() or target.get("room") != member.room or view.slots.count(target.hero_id) != 1
			or target.get("attempt_id", view.attempt_id) != view.attempt_id
			or hit.get("attempt_id", view.attempt_id) != view.attempt_id or hit.get("room", member.room) != member.room
			or not target.get("threat_report") is Dictionary or counter(target.threat_report.get("heavy"), "interrupted") <= 0):
		return ""
	for other in view.members:
		if other.get("hero_id") == member.hero_id or not other.get("facts") is Dictionary:
			continue
		var earlier: Variant = other.facts.get("heavy_stagger")
		if earlier is Dictionary and (counter(earlier, "tick") <= hit.tick or earlier.get("action_id") == hit.action_id):
			return ""
	return " · шаг %d" % hit.tick


static func pair_effect(view: Dictionary, member: Dictionary) -> String:
	if not member.get("pair_spent") is bool or not _recorded(view, member):
		return ""
	if member.get("pair") == "guard":
		for key in ["id", "assignment_id"]:
			if view.has(key) and view[key] != view.get("run_id"):
				return ""
		return _guard_effect(view, member)
	if (member.get("pair") != "tempo" or member.get("attempt_id", view.attempt_id) != view.attempt_id
			or view.battle.get("attempt_id", view.attempt_id) != view.attempt_id
			or (member.has("pair_blocked") and counter(member, "pair_blocked") != 0)):
		return ""
	var id: String = member.hero_id
	var room := int(member.room)
	for other in view.members:
		if other.get("hero_id") != id and member.pair_spent and other.get("pair") == "tempo" and other.get("pair_spent") == true:
			return ""
	var saved := counter(member, "pair_ticks")
	if saved > 30 or (member.has("pair_ticks") and saved < 0):
		return ""
	var label := "№%s · зал %d · связка «Темп»" % [id, room]
	if not member.pair_spent:
		return label + " не израсходована." if saved <= 0 else ""
	if counter(member, "interrupted") <= 0:
		return ""
	label += _tempo_step(view, member)
	if saved < 0:
		return label + " израсходована. Изменение отката неизвестно."
	if saved == 0:
		return label + " · тяжёлый удар сорван, откат второго приёма не сократился."
	var unit := "шагов"
	if saved in [1, 21]:
		unit = "шаг"
	elif saved in [2, 3, 4, 22, 23, 24]:
		unit = "шага"
	return label + " · срыв тяжёлого удара сократил откат второго приёма на %d %s. Кольцо в бою показывает долю от максимума." % [saved, unit]


# Счётчик относится к приёму за зал, даже если изменилось его место.
static func _move_changes(old: Dictionary, now: Dictionary) -> PackedStringArray:
	var changes := PackedStringArray()
	for row in [old, now]:
		var f: Variant = row.get("facts")
		if not f is Dictionary or not MOVES.has(f.get("secondary")):
			return changes
		if f.get("reserve") != null and not _paired(f.secondary, f.reserve):
			return changes
	for slot in ["secondary", "reserve"]:
		var left: Variant = old.facts.get(slot)
		var right: Variant = now.facts.get(slot)
		if left == null or right == null or left == right:
			continue
		var label := "Основной приём" if slot == "secondary" else "Резерв"
		var line := "%s · %s → %s" % [label, MOVES[left], MOVES[right]]
		var a := counter(old.get("useful"), left)
		var b := counter(now.get("useful"), right)
		if a >= 0 and b >= 0:
			line += " · полезных применений %d → %d" % [a, b]
		changes.append(line)
	return changes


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
	var before: int = prior.slots.find(now.hero_id)
	var after: int = view.slots.find(now.hero_id)
	var linked: bool = _recorded(view, now) and _recorded(prior, old) and prior.attempt_id != view.get("attempt_id")
	var title := "Повтор" if linked and view.get("retry_attempt_id") == prior.attempt_id else "Попытки"
	lines.append("%s №%s → №%s · %s → %s · шаги за поход %s → %s" % [title,
		prior.attempt_id, view.attempt_id, "победа" if prior.won else "поражение",
		"победа" if view.won else "поражение", prior.steps, view.steps])
	lines.append("%s · зал %d · место %d → %d · здоровье в конце %d → %d" % [
		now.name, view.battle.room, before + 1, after + 1, old.hero_hp, now.hero_hp])
	if (linked and view.get("comparable") == true and view.battle.get("focused_power") is bool
			and prior.battle.get("focused_power") == view.battle.focused_power):
		lines.append_array(_move_changes(old, now))
	lines.append("Потери здоровья %d → %d · блок %d → %d · прерывания %d → %d" % [
		old.damage_taken, now.damage_taken, old.blocked, now.blocked, old.interrupted, now.interrupted])
	var a := _rear_loss(old)
	var b := _rear_loss(now)
	if (before >= 2 or after >= 2) and (a >= 0 or b >= 0):
		lines.append("От обходов в тылу за зал · %s · %s → %s" % [
			now.name, str(a) if a >= 0 else "нет данных", str(b) if b >= 0 else "нет данных"])
		if before != after and prior.slots.size() == 5 and view.slots.size() == 5:
			var seat := after if after >= 2 else before
			lines.append("Заднее место %d · потери от обходов · %s → %s" % [
				seat - 1, _rear_seat(prior, seat), _rear_seat(view, seat)])
	if (counter(old.get("facts"), "hp_dealt") >= 0 and counter(old.facts, "shield_removed") >= 0
			and counter(now.get("facts"), "hp_dealt") >= 0 and counter(now.facts, "shield_removed") >= 0):
		lines.append("Урон здоровью %d → %d · снято щита %d → %d" % [
			old.facts.hp_dealt, now.facts.hp_dealt, old.facts.shield_removed, now.facts.shield_removed])
		if old.facts.get("shield_contacts") != null and now.facts.get("shield_contacts") != null:
			lines.append("Попадания по щиту %d → %d" % [old.facts.shield_contacts, now.facts.shield_contacts])
	# Колонки относятся к попыткам. Нынешние наборы могли поменяться.
	if (view.get("comparable") == true and prior.attempt_id != view.get("attempt_id")
			and view.battle.get("focused_power") is bool
			and prior.battle.get("focused_power") == view.battle.focused_power
			and old.get("pair") == now.get("pair") and not pair_effect(view, now).is_empty()):
		var previous := pair_effect(prior, old)
		if not previous.is_empty():
			lines.append("Попытка №%s · %s" % [prior.attempt_id, previous])
	return "\n".join(lines)
