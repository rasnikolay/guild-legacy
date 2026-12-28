extends RefCounted

# Семь кадров активного показа при 60 Гц. Повторный снимок и пауза
# не расходуют время. Возраст следа клинка по-прежнему измеряется в тактах.
const FRAMES := 7


static func _natural(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and value >= 0 and value == int(value)


# Field уже сверил попытку, цикл, зал и состав. Возвращаем копии только
# для этого пакета, исходные контакты нужны без изменений для HUD и звука.
static func collect(events: Array, previous: int, end: int, members: Dictionary, targets: Dictionary) -> Dictionary:
	var actions := {}
	var incoming := {}
	var strikes := {}
	var breaks := {}
	var result := {}
	for i in events.size():
		var hit: Dictionary = events[i]
		if hit.get("kind") != "contact" or not _natural(hit.get("tick")) or hit.tick < previous or hit.tick >= end:
			continue
		if (not _natural(hit.get("actor_id")) or not _natural(hit.get("victim_id"))
				or not _natural(hit.get("action_id")) or hit.action_id == 0
				or hit.get("contact_tick", hit.tick) != hit.tick):
			continue
		if not hit.get("attack") is String or not _natural(hit.get("damage", 0)) or not _natural(hit.get("shield_loss", 0)) or not _natural(hit.get("blocked", 0)):
			continue
		var source := int(hit.actor_id)
		var victim := int(hit.victim_id)
		var counter: bool = hit.get("attack") == "counter"
		if counter:
			if not targets.has(source) or not members.has(victim):
				continue
		elif not members.has(source) or not targets.has(victim):
			continue
		var key := [int(hit.tick), source, int(hit.action_id)]
		var identity := key + [victim]
		if strikes.has(identity):
			continue
		strikes[identity] = true
		var row := hit.duplicate()
		result[i] = row
		row.facet = -1
		row.wide = false
		row.split = false
		row.covered = (counter and _natural(hit.get("cover_blocked")) and hit.cover_blocked > 0
			and _natural(hit.get("raw_damage")) and hit.cover_blocked <= hit.get("blocked", 0) and hit.blocked <= hit.get("raw_damage", 0)
			and _natural(hit.get("cover_actor_id")) and members.has(int(hit.cover_actor_id))
			and hit.cover_actor_id != victim and _natural(hit.get("cover_action_id"))
			and hit.cover_action_id > 0 and hit.cover_action_id != hit.action_id)
		# Защита строя расходует ровно одну единицу из общего блока.
		# Обычное снижение урона при совпадении ударов не даёт её дуг.
		if row.has("formation_blocked") and (not counter or row.formation_blocked != 1
				or not _natural(row.get("raw_damage")) or not _natural(row.get("blocked"))
				or not _natural(row.get("cover_blocked", 0)) or not _natural(row.get("brace_blocked", 0))
				or row.get("cover_blocked", 0) + row.get("brace_blocked", 0) + 1 > row.blocked
				or row.blocked + row.get("damage", 0) > row.raw_damage):
			row.erase("formation_blocked")
		if not row.covered:
			row.erase("cover_blocked")
		row.active = hit.get("damage", 0) > 0 or hit.get("shield_loss", 0) > 0 or hit.get("blocked", 0) > 0
		if not row.active:
			continue
		if not counter and hit.attack in ["sweep", "power_strike"]:
			if actions.has(key):
				actions[key].wide = true
				row.wide = true
			else:
				actions[key] = row
		var point := [int(hit.tick), victim]
		if incoming.has(point):
			incoming[point].facet = 0
			row.facet = 1
		else:
			incoming[point] = row
		# В пакете хранится остаток сразу после каждого удара.
		if not counter and hit.get("shield_loss", 0) > 0 and hit.get("shield") == 0 and not breaks.has(point):
			breaks[point] = true
			row.split = true
	return result


# Снимок такта N ещё не содержит удар на N. Контур живёт только в
# текущих замахах, заполнение — в принятых полем контактах данного зала.
static func _pressure_groups(view: Dictionary, contacts: Node2D) -> Dictionary:
	var run: Dictionary = view.get("run", {})
	if (not run.get("attempt_id") is String or run.attempt_id.is_empty()
			or not _natural(view.get("tick")) or not _natural(run.get("room"))
			or run.room != view.get("room")):
		return {}
	var enemies := {}
	for target in view.get("targets", []):
		if _natural(target.get("id")):
			enemies[int(target.id)] = true
	var groups := {}
	for intent in view.get("windups", []):
		if (intent.get("kind") != "started" or intent.get("attack") != "counter"
				or not _natural(intent.get("contact_tick")) or intent.contact_tick < view.tick
				or not _natural(intent.get("tick")) or intent.tick > view.tick
				or not _natural(intent.get("victim_id")) or not _natural(intent.get("actor_id"))
				or not _natural(intent.get("action_id")) or intent.action_id == 0):
			continue
		var point := [int(intent.contact_tick), int(intent.victim_id)]
		if not groups.has(point):
			groups[point] = []
		groups[point].append([int(intent.actor_id), int(intent.action_id), intent.get("threat")])
	for hit in contacts.get_children():
		if hit._move != "counter" or hit.response <= 0.0 or hit.tick >= view.tick:
			continue
		var point := [hit.tick, hit.victim_id]
		if not groups.has(point):
			groups[point] = []
		groups[point].append([hit.actor_id, hit.action_id, hit._threat])
	var result := {}
	for point in groups:
		var pair: Array = groups[point]
		if (pair.size() != 2 or pair[0][2] != "pressure" or pair[1][2] != "pressure"
				or pair[0][0] == pair[1][0] or pair[0][1] == pair[1][1]
				or not enemies.has(pair[0][0]) or not enemies.has(pair[1][0])):
			continue
		result[point] = pair
	return result


static func pressure_pairs(view: Dictionary, contacts: Node2D) -> Dictionary:
	var result := {}
	for point in _pressure_groups(view, contacts):
		result[point[1]] = point[0] < view.tick or result.get(point[1], false)
	return result


# Встречный жест принадлежит обеим действующим позам. После прерывания
# одного участника оставшийся продолжает обычный замах в своей полосе.
static func pressure_sides(view: Dictionary, contacts: Node2D, motions: Dictionary, targets: Dictionary) -> Dictionary:
	var result := {}
	var groups := _pressure_groups(view, contacts)
	for point in groups:
		var pair: Array = groups[point]
		var actors := []
		for part in pair:
			var id: int = part[0]
			if not targets.has(id) or not motions.has(id) or targets[id].is_heavy():
				break
			var motion = motions[id]
			if (motion.id != part[1] or motion.attack != "counter" or motion.threat != "pressure"
					or motion.due != point[0] or motion.aim != point[1] or motion.struck != (point[0] < view.tick)):
				break
			actors.append(id)
		if actors.size() != 2:
			continue
		var side := signf(targets[actors[0]].home.y - targets[actors[1]].home.y)
		if side != 0.0:
			result[actors[0]] = side
			result[actors[1]] = -side
	return result


# Только первое объявленное действие из scenarios::clock. Само совпадение
# времени не создаёт ни замаха, ни отпечатка.
const TRACK_STEPS := 28


static func _opening(route: int, actor: int, move) -> bool:
	if move.attack != "counter" or move.id <= 0:
		return false
	if route == 9:
		return actor in [1, 4] and move.threat == "pressure" and move.start == 24 and move.due == 40
	if route == 8:
		return ((actor == 3 and move.threat == "flank" and move.start == 26 and move.due == 46)
			or (actor == 1 and move.threat == "pressure" and move.start == 38 and move.due == 54))
	return false


# Вызывается после расстановки фигур, только на новом снимке. Сохраняем
# след на земле независимо от короткой жизни клинка и от фокуса игрока.
static func opening_tracks(previous: Dictionary, route: int, tick: int, steps: int, motions: Dictionary,
		targets: Dictionary, members: Dictionary, contacts: Node2D) -> Dictionary:
	var result := {}
	for id in previous:
		var row: Dictionary = previous[id]
		if not row.landed:
			continue
		var left := roundi(row.strength * TRACK_STEPS) - steps
		if left > 0:
			result[id] = row.duplicate()
			result[id].strength = float(left) / TRACK_STEPS
	for id in targets:
		var source = targets[id]
		var move = motions.get(id)
		if move == null or not _opening(route, id, move):
			continue
		var victim: int = move.aim
		if move.struck:
			# Только новый принятый контакт. Полный блок тоже оставляет след.
			var confirmed := false
			for hit in contacts.get_children():
				if (hit.actor_id == id and hit.action_id == move.id and hit.tick == move.due
						and hit.tick > tick - steps and hit.tick <= tick and hit._move == "counter"
						and hit._threat == move.threat and (hit.hp_loss > 0 or hit.guarded)):
					victim = hit.victim_id
					confirmed = true
					break
			if not confirmed:
				continue
		elif (source.down or not members.has(victim) or members[victim].down
				or tick < move.start or tick >= move.due):
			continue
		if not members.has(victim):
			continue
		result[id] = {"actor_id":id, "action_id":move.id, "victim_id":victim,
			"origin":source.position, "target":members[victim].position, "radius":source._radius,
			"threat":move.threat, "light":source._light, "landed":move.struck, "strength":1.0,
			"phase":1.0 if move.struck else float(tick - move.start) / (move.due - move.start)}
	return result
