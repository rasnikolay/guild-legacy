extends RefCounted

const Selection := preload("res://r02/receipt/selection.gd")
const Volley := preload("res://r02/map/volley.gd")
const Sweep := preload("res://r02/insignia/sweep_preview.gd")


static func _belongs(source: Dictionary, record: Variant) -> bool:
	var run: Variant = source.get("run_id", source.get("id"))
	var attempt: Variant = source.get("attempt_id")
	return (record is Dictionary and run is String and not run.is_empty()
			and attempt is String and not attempt.is_empty()
			and record.get("run_id") == run and record.get("attempt_id") == attempt)


static func rooms(source: Dictionary, for_cover := false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var current := int(source.get("room", 0))
	var seen := {}
	for key in ["watched_room", "last_room", "action_room"]:
		var entry: Variant = source.get(key)
		if not _belongs(source, entry) or not entry.get("battle") is Dictionary or not entry.get("members") is Array:
			continue
		if not entry.has("cycle") or entry.cycle != source.get("cycle", entry.cycle):
			continue
		var battle: Dictionary = entry.battle
		var room := int(battle.get("room", 0))
		if room < 1 or room >= current or int(battle.get("ticks", 0)) <= 0:
			continue
		if seen.has(room) or (key == "action_room" and (room != 1 or current != 3)):
			continue
		if for_cover:
			if not _same_party(source, entry):
				continue
		elif key == "watched_room" and Sweep.report(battle, entry.members, entry.attempt_id).is_empty():
			continue
		elif key != "watched_room" and (not battle.get("volley_hits") is Array or battle.volley_hits.is_empty()):
			continue
		seen[room] = true
		result.append(entry)
	return result


# У прикрытия нет зависимости от залпа. Проверяем тот же цикл и строй.
static func _same_party(source: Dictionary, entry: Dictionary) -> bool:
	var run: Variant = source.get("run_id", source.get("id"))
	if (source.get("id", run) != run or source.get("assignment_id", run) != run
			or not _count(source.get("cycle")) or source.cycle <= 0 or not source.get("members") is Array
			or source.members.size() != entry.members.size() or not _count(entry.battle.room)
			or not _count(entry.battle.ticks) or not source.get("battle") is Dictionary
			or source.get("room") != source.battle.get("room")):
		return false
	for i in entry.members.size():
		var member: Variant = entry.members[i]
		var current: Variant = source.members[i]
		if (not member is Dictionary or not current is Dictionary or member.get("room") != entry.battle.room
				or current.get("room") != source.room or not member.get("hero_id") is String
				or member.hero_id != current.get("hero_id") or not _count(member.get("actor_id"))
				or member.actor_id != current.get("actor_id")):
			return false
	return true


# Получатель из best_guard, а не из текущего строя. Для подписи о помощи
# достаточно самого контакта, для перехода нужен и личный зачёт.
static func guard_target(author: Dictionary, members: Array, ticks: int, credit := true) -> Dictionary:
	var facts: Variant = author.get("facts")
	if not facts is Dictionary or not Selection.valid(facts):
		return {}
	var hit: Variant = facts.get("best_guard")
	if (not hit is Dictionary or hit.get("by_attack") not in ["cover","brace_hit"]
			or not hit.get("victim_id") is String or hit.victim_id.is_empty() or hit.victim_id == author.hero_id
			or not Selection.selected(facts, hit.by_attack)):
		return {}
	if credit:
		var uses: Variant = author.get("useful")
		if (not uses is Dictionary or not _count(uses.get(hit.by_attack))
				or uses[hit.by_attack] == 0 or uses[hit.by_attack] > 4294967295):
			return {}
	for key in ["tick", "action_id", "by_action_id", "absorbed", "blocked", "hp_loss"]:
		if not _count(hit.get(key)):
			return {}
	var first := 17 if facts.has("belt") else 76
	if (hit.tick < first or hit.tick >= ticks or hit.action_id == 0 or hit.by_action_id == 0
			or hit.action_id == hit.by_action_id or hit.absorbed < 1 or hit.absorbed > 2
			or hit.absorbed > hit.blocked or hit.blocked > 4294967295 or hit.hp_loss > 4294967295 - hit.blocked):
		return {}
	var victim := {}
	var authors := 0
	for row in members:
		if row.hero_id == author.hero_id:
			authors += 1
		if row.hero_id == hit.victim_id:
			if not victim.is_empty():
				return {}
			victim = row
	if (authors != 1 or not _count(author.get("room")) or author.room == 0 or victim.get("room") != author.room
			or not _count(victim.get("blocked")) or victim.blocked < hit.blocked or victim.blocked > 4294967295
			or not _count(victim.get("damage_taken")) or victim.damage_taken < hit.hp_loss or victim.damage_taken > 4294967295):
		return {}
	if hit.by_attack == "brace_hit" and (not _count(victim.get("brace_blocked"))
			or victim.brace_blocked < hit.absorbed or victim.brace_blocked > victim.blocked):
		return {}
	return victim


# Для обратного перехода важен тот же удар в том же зале, даже если
# участники и номера действий повторились в соседнем зале.
static func cover_contact(source: Dictionary, room: int, author: String) -> Dictionary:
	for entry in rooms(source, true):
		if entry.battle.room != room:
			continue
		for member in entry.members:
			if member.hero_id != author or not member.get("facts") is Dictionary:
				continue
			var hit: Variant = member.facts.get("best_guard")
			if guard_target(member, entry.members, int(entry.battle.ticks)).is_empty():
				return {}
			return {"run_id":entry.run_id, "attempt_id":entry.attempt_id, "cycle":entry.cycle,
				"room":room, "author":author, "hit":hit.duplicate(true)}
	return {}


static func valid_reply(hit: Dictionary) -> bool:
	for key in ["tick", "contact_tick", "actor_id", "action_id", "by_action_id", "damage", "hp", "rear_loss"]:
		var value: Variant = hit.get(key)
		if not (value is int or value is float) or int(value) != value or value < 0:
			return false
	return not (hit.actor_id < 1 or hit.actor_id > 5 or hit.action_id == 0 or hit.by_action_id == 0
			or hit.action_id == hit.by_action_id or hit.damage == 0 or hit.tick < 16
			or hit.contact_tick <= hit.tick or hit.contact_tick - hit.tick >= 20
			or (hit.hp == 0) != (hit.rear_loss == 0))


static func rear(source: Dictionary) -> Dictionary:
	var window: Variant = source.get("rear_window")
	if not _belongs(source, window) or not window.get("reply") is Dictionary:
		return {}
	if (not window.get("hero_id") is String or window.hero_id.is_empty() or not window.get("reply_in_window") is bool
			or typeof(window.get("hero_actor_id")) not in [TYPE_INT, TYPE_FLOAT] or not valid_reply(window.reply)):
		return {}
	var hit: Dictionary = window.reply
	var resolved := int(hit.tick if hit.hp == 0 else hit.contact_tick)
	if window.get("resolved_tick") != resolved or (hit.hp == 0 and not window.reply_in_window):
		return {}
	var room := int(window.get("room", 0))
	var slots: Array = source.get("slots", [])
	if room <= 0 or slots.size() != 5 or slots.find(window.hero_id) < 2:
		return {}
	if source.get("battle") is Dictionary:
		if source.battle.room != room or resolved >= int(source.battle.get("ticks", 0)):
			return {}
		for member in source.get("members", []):
			if (member.hero_id == window.hero_id and member.get("actor_id") == window.get("hero_actor_id")
					and member.get("facts") is Dictionary and member.facts.get("rear_reply") == hit):
				return window
		return {}
	if room == source.get("room") and resolved < int(source.get("tick", 0)):
		return window
	for entry in rooms(source):
		if entry.battle.room == room and resolved < entry.battle.ticks:
			for member in entry.members:
				if member.hero_id == window.hero_id and member.actor_id == window.get("hero_actor_id"):
					return window
	return {}


static func caption(window: Dictionary) -> String:
	var hit: Dictionary = window.reply
	var context := "Ответ" if window.reply_in_window else "Ответ ранее"
	var outcome := "обход отменён" if hit.hp == 0 else "потеря здоровья %d" % hit.rear_loss
	return "Зал %d · герой №%s · %s на шаге %d · шаг %d · %s" % [
		window.room, window.hero_id, context, hit.tick, window.resolved_tick, outcome]


# Номер героя устойчив между залами. Номер действующего лица проверяем
# отдельно, имя для сопоставления не используется.
static func _participant(rows: Array, id: String, actor: int) -> Dictionary:
	var found := {}
	for row in rows:
		if not row is Dictionary:
			return {}
		if row.get("hero_id") != id and row.get("actor_id") != actor:
			continue
		if row.get("hero_id") != id or row.get("actor_id") != actor or not found.is_empty():
			return {}
		found = row
	return found


static func _count(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and value >= 0 and value == int(value)


static func _guard(source: Dictionary, owner: Dictionary) -> String:
	var entry: Variant = owner.get("first_brace")
	if (not _belongs(source, entry) or entry.get("cycle") != source.cycle
			or entry.get("hero_id") != owner.hero_id or not entry.get("block") is Dictionary
			or not _count(entry.get("room")) or entry.room < 1 or entry.room > source.room
			or not _count(entry.get("ticks"))
			or (entry.room == source.room and entry.ticks != source.battle.get("ticks"))):
		return ""
	var hit: Dictionary = entry.block
	for key in ["tick", "action_id", "counter_id", "blocked_at", "absorbed"]:
		if not _count(hit.get(key)) or hit[key] == 0:
			return ""
	if (hit.get("actor_id") != owner.actor_id or hit.action_id == hit.counter_id
			or hit.tick < 16 or hit.blocked_at < hit.tick or hit.blocked_at >= entry.ticks
			or hit.absorbed > 2 or not hit.get("victim_id") is String or hit.victim_id.is_empty()):
		return ""
	for row in source.members:
		if row.get("hero_id") == hit.victim_id and _count(row.get("actor_id")):
			if _participant(source.members, row.hero_id, int(row.actor_id)).is_empty():
				return ""
			return "Зал %d · Защитный удар ×1 · шаг %d → %d · блок %d для №%s" % [
				entry.room, hit.tick, hit.blocked_at, hit.absorbed, hit.victim_id]
	return ""


static func personal(source: Dictionary, hero: Dictionary, contact_only := false) -> String:
	var result := fact(source, hero, contact_only)
	return result.get("brief", result.get("line", ""))


static func fact(source: Dictionary, hero: Dictionary, contact_only := false) -> Dictionary:
	if (not source.get("won") is bool or not source.get("battle") is Dictionary
			or not source.get("members") is Array
			or not source.get("run_id") is String or source.run_id.is_empty()
			or source.get("id", source.run_id) != source.run_id
			or not source.get("attempt_id") is String or source.attempt_id.is_empty()
			or not _count(source.get("cycle")) or source.cycle == 0
			or not _count(source.get("room")) or source.room < 1 or source.room > 4
			or source.room != source.battle.get("room") or source.room != hero.get("room")
			or not hero.get("hero_id") is String or hero.hero_id.is_empty()
			or not _count(hero.get("actor_id")) or int(hero.actor_id) not in [0, 101, 102]):
		return {}
	var actor := int(hero.actor_id)
	var owner := _participant(source.members, hero.hero_id, actor)
	if owner.is_empty() or owner.get("room") != source.room:
		return {}
	var entries := rooms(source)
	entries.append(source)
	var fallback := ""
	var guard := _guard(source, owner)
	var guarded := {}
	var shield := {}
	for entry in entries:
		var battle: Dictionary = entry.battle
		var member := _participant(entry.members, hero.hero_id, actor)
		if (member.get("room") != battle.room or not _count(battle.get("ticks"))
				or battle.ticks == 0 or not _count(battle.room)):
			continue
		if (not guard.is_empty() and owner.first_brace.room == battle.room
				and owner.first_brace.ticks == battle.ticks):
			guarded = {"line":guard, "entry":entry, "member":member}
		var pair: Variant = battle.get("sweep_pair")
		if (pair is Dictionary and pair.get("attempt_id") == source.attempt_id
				and Sweep.recorded(pair, member, int(battle.room), int(battle.ticks))
				and member.get("useful") is Dictionary and member.get("mastery") is Dictionary):
			var uses: Variant = member.useful.get("sweep")
			var gain: Variant = member.mastery.get("sweep")
			if _count(uses) and _count(gain) and gain > 0 and gain <= uses:
				var first: Dictionary = pair.hits[0]
				var second: Dictionary = pair.hits[1]
				var label := "Зал %d · шаг %d · Размах ×1" % [battle.room, first.tick]
				if first.shield_loss == 0 and second.shield_loss == 0:
					label += " · две цели −%d и −%d ОЗ (всего %d)" % [
						first.damage, second.damage, first.damage + second.damage]
				else:
					label += " · две цели · −%d и −%d ОЗ · щит −%d и −%d" % [
						first.damage, second.damage, first.shield_loss, second.shield_loss]
				# В разборе есть место для пояснения. Счётчики относятся
				# ко всему залу, даже если записан лишь первый двойной удар.
				var detail := label
				if _same_party(source, entry):
					if uses == 1 and gain == 1:
						detail += "\n«Один взмах — две отметины» · мастерство Размаха +1"
					else:
						detail += "\nРазмах за весь зал · полезных применений %d · мастерство +%d" % [uses, gain]
				return {"line":detail, "brief":label, "entry":entry, "member":member}
		for hit in Volley.shield_hits(battle, actor):
			if not shield.is_empty() and hit.shield > 0:
				continue
			var result := "щит разбит" if hit.shield == 0 else "щит −%d" % hit.shield_loss
			var caption_text := "Зал %d · шаг %d · залп по цели №%d · %s" % [
				battle.room, hit.tick, hit.victim_id, result]
			shield = {"entry":entry, "member":member, "line":caption_text}
		if contact_only:
			continue
		# В последнем зале эти счётчики уже показаны в личном разборе.
		# Предыдущий зал подтверждает зачёт, но не имя получателя или число блоков.
		if (battle.room < source.room and member.get("useful") is Dictionary
				and member.get("mastery") is Dictionary):
			var covers: Variant = member.useful.get("cover")
			var earned: Variant = member.mastery.get("cover")
			if _count(covers) and _count(earned) and earned > 0 and earned <= covers:
				fallback = "Зал %d · Прикрытие · мастерство за зал +%d" % [battle.room, earned]
		# Включает защиту, переданную союзником. Это часть общего блока
		# получателя, а не свидетельство ещё одного личного действия.
		var saved: Variant = member.get("brace_blocked")
		if _count(saved) and saved > 0 and _count(member.get("blocked")) and saved <= member.blocked:
			fallback = "Зал %d · «Защитный удар» · в блоке героя %d" % [battle.room, saved]
	if not guarded.is_empty():
		return guarded
	if not shield.is_empty() and guard.is_empty():
		return shield
	return {"line":fallback if guard.is_empty() else guard}
