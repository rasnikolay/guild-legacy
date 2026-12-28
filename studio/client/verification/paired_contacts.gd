extends RefCounted

const Impacts := preload("res://r02/field/impacts.gd")
const AFTER := ["", "1", "3", "", "2"]


# Вызвать на первом кадре после такта 40, передав предыдущий снимок Fight.
# Используем уже показанные данные. Команд игре и дополнительных шагов нет.
static func check(fight, before: Dictionary) -> String:
	var frame: Dictionary = fight._view
	var field = fight._field
	var contacts: Node2D = field._contacts
	var run: Dictionary = frame.run
	if (fight._speed != 4 or run.slots != AFTER or run.route_id != 9 or run.difficulty != 0
			or run.room != 1 or before.tick > 40 or frame.tick <= 40 or frame.tick - before.tick != 4
			or field._last_snapshot != frame.tick):
		return "Нужны соседние пакеты ×4 на границе первого удара"
	for key in ["id", "attempt_id", "cycle", "slots", "room", "route_id", "difficulty"]:
		if run.get(key) != before.run.get(key):
			return "Изменились условия наблюдения"
	var victim := -1
	var initial := {}
	for hero in before.heroes:
		if hero.hero_id == "1" and hero.slot == 1:
			victim = int(hero.actor_id)
			initial = hero
	if victim < 0 or not field._members.has(victim) or field._members[victim].hero_id != "1":
		return "Получатель должен соответствовать П2 после перестановки"
	var pending := {}
	for intent in before.windups:
		if intent.attack == "counter" and intent.contact_tick == 40 and intent.victim_id == victim:
			pending[int(intent.action_id)] = intent
	if pending.size() != 2 or Impacts.pressure_pairs(before, contacts).get(victim) != false:
		return "До контакта нужны два разных замаха и только контур"
	# При срыве одного замаха он исчезает из windups. Подтверждённый
	# контакт не должен появляться из оставшегося намерения.
	var cancelled := before.duplicate(true)
	cancelled.windups.erase(pending.values()[0])
	if Impacts.pressure_pairs(cancelled, contacts).has(victim):
		return "Один оставшийся замах не должен давать двойной знак"
	var damage := 0
	var blocked := 0
	var raw := 0
	var hits := contacts.get_children()
	var marks: Array[Vector2] = []
	for event in frame.events:
		if event.kind != "contact" or event.attack != "counter" or event.tick != 40:
			continue
		var action := int(event.action_id)
		var start: Dictionary = pending.get(action, {})
		if (start.is_empty() or event.victim_id != victim or event.actor_id != start.actor_id
				or event.contact_tick != start.contact_tick or event.start_tick != start.tick
				or event.threat != "pressure" or event.raw_damage != start.raw_damage):
			return "Удар не совпал с объявленным действием"
		pending.erase(action)
		raw += int(event.raw_damage)
		damage += int(event.damage)
		blocked += int(event.blocked)
		var guard: int = int(event.get("formation_blocked", 0))
		var found := 0
		for hit in hits:
			if hit.action_id != action or hit.actor_id != event.actor_id:
				continue
			found += 1
			var arc: bool = hit.school != null and hit.school._formation
			if (hit.tick != 40 or hit.victim_id != victim or hit.response != 1.0 or hit.facet != marks.size()
					or hit.hp_loss != event.damage or arc != (guard == 1) or guard > event.blocked):
				return "Грань и поглощение должны принадлежать своему удару"
			marks.append(hit.position)
		if found != 1:
			return "Каждый удар должен создать ровно один контакт"
	if (not pending.is_empty() or raw != 8 or marks.size() != 2 or marks[0] == marks[1]
			or fight._party_hud._pairs.get(victim) != true):
		return "Два раздельных контакта должны заполнить знак у получателя"
	var current: Dictionary = {}
	for hero in frame.heroes:
		if hero.actor_id == victim and hero.hero_id == "1":
			current = hero
	if current.is_empty() or current.blocked - initial.blocked != blocked or initial.hp - current.hp != damage:
		return "Показанные потери и блок должны совпадать с изменением состояния героя"
	var paused := frame.duplicate(true)
	paused.run.paused = true
	field.present(paused)
	field.present(frame)
	if hits != contacts.get_children() or Impacts.pressure_pairs(frame, contacts).get(victim) != true:
		return "Пауза и повтор пакета не должны создавать контакты"
	return ""


# На уже подключённом поле после check. Только сохранённые пакеты,
# без команд адаптеру. В конце восстанавливаем наблюдение после удара.
static func gesture(field, before: Dictionary, frame: Dictionary) -> String:
	if (before.tick != 40 or frame.tick != 44 or before.run.slots != AFTER
			or before.run.route_id != 9 or before.run.difficulty != 0 or before.room != 1):
		return "Для жеста нужны сохранённые снимки 40 и 44 после перестановки"
	for key in ["id", "attempt_id", "cycle", "slots", "room", "route_id", "difficulty"]:
		if frame.run.get(key) != before.run.get(key):
			return "Изменился исходный поход"
	var indices := []
	for i in before.windups.size():
		var event: Dictionary = before.windups[i]
		if event.attack == "counter" and event.contact_tick == 40 and event.threat == "pressure":
			indices.append(i)
	if indices.size() != 2:
		return "Нужны два замаха на шаге 40"
	var actors := []
	var solo := []
	for i in 2:
		var actor := int(before.windups[indices[i]].actor_id)
		actors.append(actor)
		var single := before.duplicate(true)
		single.windups.remove_at(indices[1 - i])
		field.start(1, single, {})
		if not _neutral(field, before.windups, indices):
			return "После срыва одного замаха не должно быть парной позы"
		solo.append(_plate(field._targets[actor]))
	for key in ["actor_id", "action_id", "victim_id", "contact_tick", "threat"]:
		var other := before.duplicate(true)
		var changed: Dictionary = other.windups[indices[1]]
		match key:
			"actor_id", "action_id":
				changed[key] = other.windups[indices[0]][key]
			"victim_id":
				changed.victim_id = before.heroes[1].actor_id
			"contact_tick":
				changed.contact_tick += 1
			"threat":
				changed.threat = "heavy"
		field.start(1, other, {})
		if not _neutral(field, before.windups, indices):
			return "Подмена не должна сохранять жест · " + key
	# Снимок со вторым замахом, но без его контакта.
	var partial := frame.duplicate(true)
	var missing: Dictionary = before.windups[indices[1]]
	partial.events = partial.events.filter(func(event): return not (event.kind == "contact"
		and event.actor_id == missing.actor_id and event.action_id == missing.action_id))
	field.start(1, before, {})
	field.present(partial)
	if not _neutral(field, before.windups, indices):
		return "Одно попадание не должно сохранить парный жест"
	field.start(1, before, {})
	var upper: int = 0 if field._targets[actors[0]].home.y < field._targets[actors[1]].home.y else 1
	var angles := []
	for i in 2:
		var fighter = field._targets[actors[i]]
		var side := -1.0 if i == upper else 1.0
		var delta := _plate(fighter) - float(solo[i])
		if fighter._model.pair_side != side or fighter._model._action != "windup" or absf(delta) < deg_to_rad(15.0):
			return "До удара каждая пластина должна отклониться от одиночной позы минимум на 15°"
		angles.append(delta)
	if angles[0] * angles[1] >= 0.0 or not _steady(field, before, actors):
		return "Пластины должны расходиться в разные стороны и сохранять позу на паузе"
	field.present(frame)
	for i in 2:
		var model = field._targets[actors[i]]._model
		if model._action != "strike" or model.pair_side != (-1.0 if i == upper else 1.0):
			return "При контакте должны сохраниться обе стороны"
	var points := {}
	for hit in field._contacts.get_children():
		if hit.actor_id in actors and hit.tick == 40:
			points[hit.actor_id] = hit.position
	if points.size() != 2 or points[actors[1 - upper]] - points[actors[upper]] != Vector2(0, 30):
		return "Контакты должны остаться на прежних высотах по обе стороны от центра"
	if not _steady(field, frame, actors):
		return "Повтор пакета изменил пик удара"
	field.start(1, frame, {})
	if not _neutral(field, before.windups, indices) or field._contacts.get_child_count() != 0:
		return "После возврата из фона нельзя воспроизводить прошедшие контакты"
	return ""


static func _plate(fighter) -> float:
	var motion = fighter._model._motion()
	return motion.turn + motion.vane_angle


static func _neutral(field, windups: Array, indices: Array) -> bool:
	for i in indices:
		if field._targets[int(windups[i].actor_id)]._model.pair_side != 0.0:
			return false
	return true


static func _pose(field, actors: Array) -> Array:
	var result := []
	for id in actors:
		var fighter = field._targets[id]
		result.append([fighter.position, fighter._model.pair_side, fighter._model._phase, _plate(fighter)])
	for hit in field._contacts.get_children():
		result.append([hit, hit.position, hit.response])
	return result


static func _steady(field, snapshot: Dictionary, actors: Array) -> bool:
	var original := _pose(field, actors)
	var paused := snapshot.duplicate(true)
	paused.run.paused = true
	field.present(paused)
	if _pose(field, actors) != original:
		return false
	field.present(snapshot)
	return _pose(field, actors) == original
