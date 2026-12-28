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
