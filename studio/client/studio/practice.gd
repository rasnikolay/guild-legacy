extends RefCounted

const Personal := preload("res://r02/progress/personal.gd")
const EFFECTS := {
	"assault":"усиление второго удара по паре",
	"defense":"два заряда защиты",
	"medic":"остаток лечения второму раненому",
	"warden":"прикрытие ещё одного участника",
	"breaker":"больше урона по щиту"
}


static func lines(data: Dictionary, person: Dictionary) -> PackedStringArray:
	var result := PackedStringArray()
	if data.get("storage_hold",false) or not data.get("practice") is Dictionary:
		return result
	var p: Dictionary = data.practice
	var step: Dictionary = p.get("return_step",{})
	if (p.get("hero_id","").is_empty() or p.hero_id != data.get("hero_id")
			or p.hero_id != person.get("id") or p.hero_id != step.get("hero_id")
			or not EFFECTS.has(step.get("id")) or not person.get("role") is Dictionary):
		return result
	result.append("Сейчас · №%s · %s · %s/%d" % [p.hero_id,p.skill_title,p.uses,p.required_uses])
	var branch: String = Personal.TITLES[step.id]
	var done: bool = step.status == "done"
	result.append("%s «%s» · %s" % ["Активно" if done else "Ветвь",branch,EFFECTS[step.id]])
	if done:
		result.append("Ветвь выбрана · Развитие ›")
	elif step.status == "busy" or not person.get("busy_reason","").is_empty():
		result.append("Герой занят · Посмотреть путь ›")
	elif step.kind == "skill" and p.get("cost") is Dictionary:
		var price := "%d зол. · %d мет." % [p.cost.gold,p.cost.metal]
		if p.cost.gold == 0 and p.cost.metal == 0:
			price = "бесплатно"
		result.append("%s · %s · %s ›" % [step.title,price,"Проверить" if step.status == "ready" else "Условия"])
	else:
		var need := PackedStringArray()
		if p.missing_level > 0:
			need.append("%d ур." % p.missing_level)
		if p.missing_xp > 0:
			need.append("%d опыта" % p.missing_xp)
		if p.missing_uses > 0:
			need.append("зачётов %d" % p.missing_uses)
		result.append(("Осталось · " + " · ".join(need) + " · " if not need.is_empty() else "") + "Развитие ›")
	return result


# Двор задаёт адрес и показанную цену. Ключ остаётся на странице развития.
static func destination(origin: Dictionary, account: Dictionary, view: Dictionary) -> String:
	var p: Dictionary = origin.practice
	var step: Dictionary = p.return_step
	if (origin.revision.is_empty() or account.get("revision") != origin.revision
			or account.get("hero_id") != p.hero_id or view.get("hero_id") != p.hero_id
			or not view.get("path") is Dictionary or view.path.get("hero_id") != p.hero_id
			or not view.get("skills") is Dictionary or view.get("skill_offer") is Dictionary):
		return ""
	var path := Personal.choose(view.path,step.id)
	if (path.id != step.id or path.get("return_step") != step or path.get("hero_id") != p.hero_id
			or path.get("skill") != view.skills.get("secondary") or path.get("effect") != p.effect):
		return ""
	if step.status != "ready":
		return "personal"
	if (step.kind != "skill" or not path.get("busy_reason","").is_empty()
			or not p.get("cost") is Dictionary or not path.next.get("cost") is Dictionary
			or path.next.cost.gold != p.cost.gold or path.next.cost.metal != p.cost.metal
			or not path.next.get("available",false) or path.next.id != step.action_id):
		return ""
	for person in account.get("heroes",[]):
		if person.id != p.hero_id or not person.get("busy_reason","").is_empty():
			continue
		for action in view.skills.actions:
			if (action.id == step.action_id and action.available and not action.key.is_empty()
					and action.gold == p.cost.gold and action.metal == p.cost.metal):
				return action.id
	return ""
