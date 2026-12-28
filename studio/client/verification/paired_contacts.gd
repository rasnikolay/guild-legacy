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
