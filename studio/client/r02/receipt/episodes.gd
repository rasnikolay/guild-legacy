extends RefCounted

const Sweep := preload("res://r02/insignia/sweep_preview.gd")


static func _belongs(source: Dictionary, record: Variant) -> bool:
	var run: Variant = source.get("run_id", source.get("id"))
	var attempt: Variant = source.get("attempt_id")
	return (record is Dictionary and run is String and not run.is_empty()
			and attempt is String and not attempt.is_empty()
			and record.get("run_id") == run and record.get("attempt_id") == attempt)


static func rooms(source: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var current := int(source.get("room", 0))
	for key in ["watched_room", "last_room"]:
		var entry: Variant = source.get(key)
		if not _belongs(source, entry) or not entry.get("battle") is Dictionary or not entry.get("members") is Array:
			continue
		if not entry.has("cycle") or entry.cycle != source.get("cycle", entry.cycle):
			continue
		var battle: Dictionary = entry.battle
		var room := int(battle.get("room", 0))
		if room < 1 or room >= current or int(battle.get("ticks", 0)) <= 0:
			continue
		if not result.is_empty() and result[0].battle.room == room:
			continue
		if key == "watched_room" and Sweep.report(battle, entry.members, entry.attempt_id).is_empty():
			continue
		if key == "last_room" and (not battle.get("volley_hits") is Array or battle.volley_hits.is_empty()):
			continue
		result.append(entry)
	return result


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


static func personal(source: Dictionary, hero: Dictionary) -> String:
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
		return ""
	var actor := int(hero.actor_id)
	if _participant(source.members, hero.hero_id, actor).is_empty():
		return ""
	var entries: Array[Dictionary] = [source]
	entries.append_array(rooms(source))
	for entry in entries:
		var battle: Dictionary = entry.battle
		var member := _participant(entry.members, hero.hero_id, actor)
		if (member.get("room") != battle.room or not _count(battle.get("ticks"))
				or battle.ticks == 0 or not _count(battle.room)):
			continue
		var pair: Variant = battle.get("sweep_pair")
		if (pair is Dictionary and pair.get("attempt_id") == source.attempt_id
				and Sweep.recorded(pair, member, int(battle.room), int(battle.ticks))
				and member.get("useful") is Dictionary and member.get("mastery") is Dictionary):
			var uses: Variant = member.useful.get("sweep")
			var gain: Variant = member.mastery.get("sweep")
			if _count(uses) and _count(gain) and gain > 0 and gain <= uses:
				return "Зал %d · 2 цели за Размах · мастерство за зал +%d" % [battle.room, gain]
		# В последнем зале эти счётчики уже показаны в личном разборе.
		# Предыдущий зал подтверждает зачёт, но не имя получателя или число блоков.
		if (battle.room < source.room and member.get("useful") is Dictionary
				and member.get("mastery") is Dictionary):
			var covers: Variant = member.useful.get("cover")
			var earned: Variant = member.mastery.get("cover")
			if _count(covers) and _count(earned) and earned > 0 and earned <= covers:
				return "Зал %d · Прикрытие · мастерство за зал +%d" % [battle.room, earned]
		# Включает защиту, переданную союзником. Это часть общего блока
		# получателя, а не свидетельство ещё одного личного действия.
		var saved: Variant = member.get("brace_blocked")
		if _count(saved) and saved > 0 and _count(member.get("blocked")) and saved <= member.blocked:
			return "Зал %d · защита поглотила %d урона по герою" % [battle.room, saved]
	return ""
