extends RefCounted

const Episodes := preload("res://r02/receipt/episodes.gd")
const Amount := preload("res://r02/insignia/goal_strip.gd")
const CAPTIONS := {
	"cover":"Здесь нарисую щит. Прикрыли товарища",
	"heal":"А здесь нарисую перевязь. Помогли раненому",
	"mutual":"У этой стрелки два острия. Они помогли друг другу"
}


# Только полный открытый итог. Остальные залы и текущие умения сюда
# не входят. После загрузки номер цикла остаётся в списке итогов.
static func note(view: Dictionary) -> Dictionary:
	var chapter: Variant = view.get("briefing")
	if not chapter is Dictionary or chapter.get("stage") != "complete" or not chapter.get("lesson") is Dictionary:
		return {}
	for key in ["training", "watch", "infirmary"]:
		if chapter.lesson.get(key) != true:
			return {}
	var home: Variant = view.get("receipt_home")
	if (Amount._credited(home, "campaign_id") in ["", "0"] or not home.get("reports") is Array
			or Amount._credited(view, "run_id") in ["", "0"] or Amount._credited(view, "attempt_id") in ["", "0"]
			or view.get("assignment_id") != view.run_id or view.get("id", view.run_id) != view.run_id
			or not view.get("won") is bool or view.get("bonus", false)
			or not view.get("slots") is Array or view.slots.size() != 5 or not view.get("members") is Array
			or Amount._amount(view, "room") not in [1, 2, 3] or Amount._amount(view.get("battle"), "room") != view.room):
		return {}
	var cycles := "1" if view.get("income") == null else Amount._credited(view.income, "cycles")
	if cycles in ["", "0"] or not _listed(view, home, cycles):
		return {}
	var names := {}
	for id in view.slots:
		if id == "":
			continue
		if names.has(id) or names.size() >= view.members.size():
			return {}
		var row: Variant = view.members[names.size()]
		if (Amount._credited(row, "hero_id") in ["", "0"] or row.hero_id != id or row.get("room") != view.room
				or not row.get("name") is String or row.name.strip_edges().is_empty()
				or "\n" in row.name or "\r" in row.name or not _same(row, view, home, cycles)):
			return {}
		names[id] = row.name.strip_edges()
		var facts: Variant = row.get("facts")
		if facts is Dictionary:
			for record in [facts, facts.get("best_heal"), facts.get("best_guard")]:
				if record is Dictionary and not _same(record, view, home, cycles):
					return {}
	if names.size() != view.members.size() or names.size() not in [2, 3]:
		return {}
	return _choose(view.members, Amount._amount(view.battle, "ticks"), names)


static func _same(row: Dictionary, view: Dictionary, home: Dictionary, cycles: String) -> bool:
	for key in ["assignment_id", "run_id", "attempt_id", "room"]:
		if row.has(key) and row[key] != view[key]:
			return false
	return (row.get("campaign_id", home.campaign_id) == home.campaign_id
		and (not row.has("cycle") or str(Amount._amount(row, "cycle")) == cycles))


static func _listed(view: Dictionary, home: Dictionary, cycles: String) -> bool:
	if not _same(view, view, home, cycles) or not _same(view.battle, view, home, cycles):
		return false
	var found := false
	for row in home.reports:
		if not row is Dictionary or (row.get("assignment_id") != view.run_id and row.get("attempt_id") != view.attempt_id):
			continue
		if found or row.get("id", view.run_id) != view.run_id or row.get("cycles") != cycles or not _same(row, view, home, cycles):
			return false
		for field in ["assignment_id", "attempt_id", "room", "slots", "won"]:
			if row.get(field) != view[field]:
				return false
		found = true
	return found


static func _action(hit: Variant, ticks: int) -> bool:
	var tick := Amount._amount(hit, "tick")
	return tick >= 76 and tick < ticks and Amount._amount(hit, "action_id") > 0


# best_guard подтверждает поглощение даже без личного зачёта useful.cover.
# Для перехода к зачтённому приёму Decisions проверяет счётчик отдельно.
static func _cover(author: String, hit: Variant, names: Dictionary, ticks: int) -> String:
	if not _action(hit, ticks) or hit.get("by_attack") != "cover":
		return ""
	var target := Amount._credited(hit, "victim_id")
	var amount := Amount._amount(hit, "absorbed")
	if (target == author or not names.has(target) or amount not in [1, 2]
			or Amount._amount(hit, "by_action_id") <= 0 or hit.by_action_id == hit.action_id
			or Amount._amount(hit, "blocked") < amount or Amount._amount(hit, "hp_loss") < 0):
		return ""
	return target


static func _healed(author: String, hit: Variant, names: Dictionary, ticks: int) -> Array[String]:
	var recipients: Array[String] = []
	if not _action(hit, ticks):
		return recipients
	var primary := Amount._credited(hit.get("primary"), "hero_id")
	for key in ["primary", "extra"]:
		if key == "extra" and not hit.has(key):
			continue
		var id := Amount._credited(hit.get(key), "hero_id")
		if (not names.has(id) or (key == "extra" and id == primary)
				or Amount._amount(hit.get(key), "restored") <= 0):
			return []
		if id != author:
			recipients.append(id)
	return recipients


static func _note(kind: String, author: String, target: String, names: Dictionary) -> Dictionary:
	return {"kind":kind, "from_id":author, "to_id":target, "from_name":names[author],
		"to_name":names[target], "text":CAPTIONS[kind]}


# Порядок мест нужен только для выбора одной подписи. Последовательность
# действий, причины победы и оставшийся блок по нему не восстанавливаем.
static func _choose(members: Array, ticks: int, names: Dictionary) -> Dictionary:
	var guards := {}
	var heals := {}
	for row in members:
		var facts: Variant = row.get("facts")
		if not facts is Dictionary:
			continue
		var target := ""
		if facts.has("belt"):
			var hit: Variant = facts.get("best_guard")
			if hit is Dictionary and hit.get("by_attack") == "cover":
				target = Episodes.guard_target(row, members, ticks, false).get("hero_id", "")
		else:
			target = _cover(row.hero_id, facts.get("best_guard"), names, ticks)
		if not target.is_empty():
			guards[row.hero_id] = target
		var recipients := _healed(row.hero_id, facts.get("best_heal"), names, ticks)
		if not recipients.is_empty():
			heals[row.hero_id] = recipients
	for author in guards:
		if author in heals.get(guards[author], []):
			return _note("mutual", author, guards[author], names)
	for author in guards:
		return _note("cover", author, guards[author], names)
	for author in heals:
		return _note("heal", author, heals[author][0], names)
	return {}
