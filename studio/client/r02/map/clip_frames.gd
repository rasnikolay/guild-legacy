extends RefCounted

const LAST := 87


# Строки, которые не изменились, разделяют данные с предыдущим кадром.
# При передаче в Field объединяем только события ещё не показанных шагов.
static func interval(frames: Array, previous: int, current: int) -> Dictionary:
	var end := mini(current,frames.size()-1)
	if previous >= end:
		return {}
	var frame: Dictionary = frames[end].duplicate()
	var events := []
	for i in range(previous + 1,end + 1):
		events.append_array(frames[i].events)
	frame.events = events
	return frame


static func _patch(before: Dictionary, delta: Dictionary) -> Dictionary:
	var result := before.duplicate()
	for key in delta:
		if delta[key] == null:
			result.erase(key)
		else:
			result[key] = delta[key]
	return result


static func _rows(before: Array, delta: Variant, id: String) -> Array:
	if not delta is Array or delta.size() != before.size():
		return []
	var result := []
	for i in before.size():
		if not delta[i] is Dictionary or delta[i].get(id) != before[i][id]:
			return []
		result.append(_patch(before[i],delta[i]))
	return result


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= 9007199254740991 and int(value) == value


static func _valid(frame: Dictionary, slots: Array) -> bool:
	if not frame.get("heroes") is Array or not frame.get("targets") is Array or frame.targets.size() not in range(1,6):
		return false
	var seen := []
	var actors := []
	for hero in frame.heroes:
		if not hero is Dictionary or not hero.has_all(["slot","actor_id","hero_id","hp","max_hp","equipment"]):
			return false
		if not _number(hero.slot) or hero.slot >= 5 or slots[int(hero.slot)] != hero.hero_id or hero.hero_id == "" or hero.hero_id in seen:
			return false
		if not _number(hero.actor_id) or hero.actor_id in actors or not hero.equipment is Dictionary or not _number(hero.hp) or not _number(hero.max_hp):
			return false
		seen.append(hero.hero_id)
		actors.append(hero.actor_id)
	if seen.size() != 5 - slots.count("") or not actors.any(func(id): return id == 0):
		return false
	for target in frame.targets:
		if not target is Dictionary or not target.has_all(["id","hp","max_hp","shield","max_shield"]) or target.id in actors:
			return false
		for field in ["id","hp","max_hp","shield","max_shield"]:
			if not _number(target[field]):
				return false
		actors.append(target.id)
	return frame.finished or _number(frame.get("selected"))


static func _expand(stream: Variant, slots: Array, room: int, pair: Vector2i) -> Array:
	if not stream is Array or stream.size() < 2 or stream.size() > LAST + 1:
		return []
	var frames := []
	var frame := {}
	for tick in stream.size():
		var delta: Variant = stream[tick]
		if not delta is Dictionary or delta.get("tick") != tick or not delta.get("finished") is bool or not delta.get("events") is Array:
			return []
		if (tick == 0 and not delta.events.is_empty()) or frame.get("finished",false):
			return []
		for event in delta.events:
			if not event is Dictionary or not event.get("kind") is String:
				return []
			if event.kind in ["started","contact","heal","interrupted"] and (event.get("tick") != tick - 1 or not event.has_all(["actor_id","victim_id","action_id","attack"])):
				return []
		var next := _patch(frame,delta)
		if tick > 0:
			for field in ["room","route_id","difficulty","scene_id","rules_version","battle_id","grant_version"]:
				if next.get(field) != frame.get(field):
					return []
			for field in ["heroes","targets"]:
				if delta.has(field):
					next[field] = _rows(frame[field],delta[field],"actor_id" if field == "heroes" else "id")
		if next.get("room") != room or next.get("route_id") != pair.x or next.get("difficulty") != pair.y or next.has("run") or not _valid(next,slots):
			return []
		frames.append(next)
		frame = next
	if not frame.finished and frame.tick != LAST:
		return []
	return frames


static func read(view: Dictionary, request: Dictionary, pair: Vector2i) -> Array:
	var clip: Variant = view.get("clip")
	if not clip is Dictionary or request.has("watch_preset") or request.key.is_empty() or clip.get("key") != request.key:
		return []
	if clip.get("room") != request.room or request.slots.size() != 5 or clip.get("slots") != request.slots or request.hero_id not in request.slots:
		return []
	var result := []
	for i in 2:
		var row: Dictionary = view.sets[i]
		if row.get("preset") != i or row.get("reason") != "" or not row.get("preview") is Dictionary:
			return []
		var frames := _expand(clip.get("left" if i == 0 else "right"),request.slots,request.room,pair)
		if frames.is_empty():
			return []
		result.append(frames)
	var left: Dictionary = result[0][0]
	var right: Dictionary = result[1][0]
	for i in left.heroes.size():
		if left.heroes[i].actor_id != right.heroes[i].actor_id or left.heroes[i].hero_id != right.heroes[i].hero_id:
			return []
	for field in ["scene_id","battle_id","rules_version","grant_version"]:
		if result[0][0].get(field) != result[1][0].get(field):
			return []
	return result
