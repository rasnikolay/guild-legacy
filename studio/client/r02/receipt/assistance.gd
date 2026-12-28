extends RefCounted

const Amount := preload("res://r02/insignia/goal_strip.gd")
const CAPTIONS := {
	"cover":"Здесь нарисую щит. Прикрыли товарища",
	"heal":"А здесь нарисую перевязь. Помогли раненому",
	"mutual":"У этой стрелки два острия. Они помогли друг другу"
}


static func _action(hit: Variant, ticks: int) -> bool:
	var tick := Amount._amount(hit, "tick")
	return tick >= 76 and tick < ticks and Amount._amount(hit, "action_id") > 0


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
		var target := _cover(row.hero_id, facts.get("best_guard"), names, ticks)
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
